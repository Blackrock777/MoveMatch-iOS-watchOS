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

        public let exercise: Exercise
        public let reps: Int
        public let latest: Session
        /// Previous matching sessions, newest first.
        public let previous: [Session]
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
        _ workouts: [WorkoutSummary], exercise: Exercise? = nil
    ) -> StrengthProgress? {
        let sorted = workouts.sorted {
            if $0.endedAt != $1.endedAt { return $0.endedAt > $1.endedAt }
            if $0.startedAt != $1.startedAt { return $0.startedAt > $1.startedAt }
            return $0.id.uuidString < $1.id.uuidString
        }

        // The latest weighted set establishes the exercise, rep count and way the weight was logged.
        let anchor = sorted.lazy.compactMap { workout in
            workout.recordedSets.last { set in
                (exercise == nil || set.exercise == exercise) && set.reps > 0 && set.load?.isValid == true
            }
        }.first
        guard let anchor, let anchorLoad = anchor.load else { return nil }

        let matches = sorted.lazy.compactMap { workout -> StrengthProgress.Session? in
            let best = workout.recordedSets.lazy.filter { set in
                set.exercise == anchor.exercise && set.reps == anchor.reps
            }.compactMap(\.load).filter { $0.basis == anchorLoad.basis && $0.isValid }
                .max { $0.amount(in: anchorLoad.unit) < $1.amount(in: anchorLoad.unit) }
            guard let best else { return nil }
            return .init(id: workout.id, endedAt: workout.endedAt, load: best)
        }
        let sessions = Array(matches.prefix(8))
        guard let latest = sessions.first else { return nil }
        return .init(exercise: anchor.exercise, reps: anchor.reps, latest: latest, previous: Array(sessions.dropFirst()))
    }

    private static func repetitions(in workout: WorkoutSummary, for exercise: Exercise?) -> Int? {
        guard let exercise else { return workout.reps }
        let matching = workout.recordedSets.filter { $0.exercise == exercise }
        return matching.isEmpty ? nil : matching.reduce(0) { $0 + $1.reps }
    }
}
