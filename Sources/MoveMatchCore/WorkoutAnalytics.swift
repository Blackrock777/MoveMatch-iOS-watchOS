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

    private static func repetitions(in workout: WorkoutSummary, for exercise: Exercise?) -> Int? {
        guard let exercise else { return workout.reps }
        let matching = workout.recordedSets.filter { $0.exercise == exercise }
        return matching.isEmpty ? nil : matching.reduce(0) { $0 + $1.reps }
    }
}
