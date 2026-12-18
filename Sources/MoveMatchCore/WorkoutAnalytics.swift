import Foundation

public struct WorkoutActivity: Equatable, Sendable {
    public private(set) var sessions = 0
    public private(set) var reps = 0
    public private(set) var totalDuration: TimeInterval = 0

    public var averageDuration: TimeInterval? { sessions > 0 ? totalDuration / Double(sessions) : nil }

    fileprivate mutating func add(reps: Int, duration: TimeInterval) {
        self.sessions += 1
        self.reps += reps
        self.totalDuration += duration
    }
}

public enum WorkoutAnalytics {
    public enum Period: CaseIterable, Sendable {
        case daily, weekly

        fileprivate var component: Calendar.Component {
            self == .daily ? .day : .weekOfYear
        }

        fileprivate var count: Int { self == .daily ? 7 : 8 }
    }

    public struct Bucket: Equatable, Identifiable, Sendable {
        public let start: Date
        public let activity: WorkoutActivity
        public var id: Date { start }
    }

    public struct StrengthProgress: Equatable, Sendable {
        public struct Session: Equatable, Identifiable, Sendable {
            public let id: UUID
            public let endedAt: Date
            public let load: WorkoutLoad
        }

        public struct RepComparison: Equatable, Sendable {
            public let latest: Int
            public let previous: Int
            public let previousDate: Date
        }

        public let exercise: Exercise
        public let reps: Int
        public let latest: Session
        /// Previous matching sessions, newest first.
        public let previous: [Session]
        public let repOptions: [Int]
        public let sameWeight: RepComparison?
    }

    private struct StrengthKey: Hashable {
        let exercise: Exercise
        let reps: Int
        let basis: WorkoutLoad.Basis
    }

    public static func summarize(
        _ workouts: [WorkoutSummary], exercise: Exercise? = nil, dates: Range<Date>? = nil
    ) -> WorkoutActivity {
        workouts.reduce(into: WorkoutActivity()) { result, workout in
            if let dates, !dates.contains(workout.endedAt) { return }
            if let reps = repetitions(in: workout, for: exercise) {
                result.add(reps: reps, duration: workout.duration)
            }
        }
    }

    public static func buckets(
        _ workouts: [WorkoutSummary], period: Period, exercise: Exercise? = nil,
        through date: Date, calendar: Calendar = .current
    ) -> [Bucket] {
        let component = period.component
        guard let interval = calendar.dateInterval(of: component, for: date),
              let first = calendar.date(byAdding: component, value: 1 - period.count, to: interval.start) else { return [] }
        var totals: [Date: WorkoutActivity] = [:]
        for workout in workouts where workout.endedAt >= first && workout.endedAt <= date {
            guard let start = calendar.dateInterval(of: component, for: workout.endedAt)?.start,
                  let reps = repetitions(in: workout, for: exercise) else { continue }
            totals[start, default: .init()].add(reps: reps, duration: workout.duration)
        }
        return (0..<period.count).compactMap { offset in
            guard let start = calendar.date(byAdding: component, value: offset, to: first) else { return nil }
            return Bucket(start: start, activity: totals[start, default: .init()])
        }
    }

    public static func strengthProgress(
        _ workouts: [WorkoutSummary], exercise: Exercise? = nil, reps: Int? = nil
    ) -> StrengthProgress? {
        let sorted = workouts.sorted {
            if $0.endedAt != $1.endedAt { return $0.endedAt > $1.endedAt }
            if $0.startedAt != $1.startedAt { return $0.startedAt > $1.startedAt }
            return $0.id.uuidString < $1.id.uuidString
        }

        let weighted = sorted.compactMap { workout -> (workout: WorkoutSummary, sets: [RecordedWorkoutSet])? in
            let sets = workout.recordedSets.filter {
                (exercise == nil || $0.exercise == exercise) && $0.reps > 0 && $0.load?.isValid == true
            }
            return sets.isEmpty ? nil : (workout, sets)
        }
        guard let lastExercise = weighted.first?.sets.last?.exercise else { return nil }
        let repOptions = Set(weighted.flatMap { $0.sets.filter { $0.exercise == lastExercise }.map(\.reps) }).sorted()
        guard let latestIndex = weighted.firstIndex(where: { entry in
            entry.sets.contains { $0.exercise == lastExercise && (reps == nil || $0.reps == reps) }
        }) else { return nil }
        let latestSets = weighted[latestIndex].sets.filter { $0.exercise == lastExercise && (reps == nil || $0.reps == reps) }
        let priorKeys = Set(weighted.dropFirst(latestIndex + 1).flatMap { entry in
            entry.sets.compactMap { set in
                set.load.map { StrengthKey(exercise: set.exercise, reps: set.reps, basis: $0.basis) }
            }
        })
        // Prefer a comparable set in the latest session when it ends with a different rep range.
        let anchor = latestSets.last { set in
            guard let load = set.load else { return false }
            return priorKeys.contains(.init(exercise: set.exercise, reps: set.reps, basis: load.basis))
        } ?? latestSets.last
        guard let anchor, let anchorLoad = anchor.load else { return nil }

        let matches = weighted.lazy.compactMap { workout, sets -> StrengthProgress.Session? in
            let best = sets.lazy.filter { set in
                set.exercise == anchor.exercise && set.reps == anchor.reps
            }.compactMap(\.load).filter { $0.basis == anchorLoad.basis && $0.isValid }
                .max { $0.amount(in: anchorLoad.unit) < $1.amount(in: anchorLoad.unit) }
            guard let best else { return nil }
            return .init(id: workout.id, endedAt: workout.endedAt, load: best)
        }
        let sessions = Array(matches.prefix(8))
        guard let latest = sessions.first else { return nil }
        let sameWeight = sameWeightReps(weighted[latestIndex...], exercise: anchor.exercise, load: latest.load)
        return .init(exercise: anchor.exercise, reps: anchor.reps, latest: latest, previous: Array(sessions.dropFirst()),
                     repOptions: repOptions, sameWeight: sameWeight)
    }

    private static func sameWeightReps(
        _ workouts: ArraySlice<(workout: WorkoutSummary, sets: [RecordedWorkoutSet])>, exercise: Exercise, load: WorkoutLoad
    ) -> StrengthProgress.RepComparison? {
        func bestReps(_ sets: [RecordedWorkoutSet]) -> Int? {
            sets.lazy.filter { set in
                guard set.exercise == exercise, let other = set.load, other.basis == load.basis else { return false }
                return abs(other.amount(in: .kilograms) - load.amount(in: .kilograms)) < 0.005
            }.map(\.reps).max()
        }
        guard let current = workouts.first, let currentReps = bestReps(current.sets) else { return nil }
        for previous in workouts.dropFirst() {
            if let previousReps = bestReps(previous.sets) {
                return .init(latest: currentReps, previous: previousReps, previousDate: previous.workout.endedAt)
            }
        }
        return nil
    }

    private static func repetitions(in workout: WorkoutSummary, for exercise: Exercise?) -> Int? {
        guard let exercise else { return workout.reps }
        let matching = workout.recordedSets.filter { $0.exercise == exercise }
        return matching.isEmpty ? nil : matching.reduce(0) { $0 + $1.reps }
    }
}
