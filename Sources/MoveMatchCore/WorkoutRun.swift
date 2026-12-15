import Foundation

/// The watch owns this state. Uptime keeps elapsed time independent of wall-clock changes.
public struct WorkoutRun: Sendable {
    public let id: UUID
    public let startedAt: Date
    public let targetReps: Int
    public private(set) var reps = 0
    public private(set) var status = WorkoutStatus.running
    public private(set) var endedAt: Date?
    private var runningSince: TimeInterval?
    private var accumulated: TimeInterval = 0
    private var sequence: UInt64 = 0
    private var wasInterrupted = false

    public init(id: UUID = UUID(), startedAt: Date, uptime: TimeInterval, targetReps: Int) {
        self.id = id
        self.startedAt = startedAt
        self.targetReps = max(1, targetReps)
        self.runningSince = uptime
    }

    public func elapsed(at uptime: TimeInterval) -> TimeInterval {
        accumulated + (runningSince.map { max(0, uptime - $0) } ?? 0)
    }

    /// True exactly once, when an accepted repetition first meets the goal.
    public mutating func recordRep() -> Bool {
        guard status == .running else { return false }
        reps += 1
        return reps == targetReps
    }

    public mutating func pause(at uptime: TimeInterval) {
        guard status == .running else { return }
        freezeClock(at: uptime)
        status = .paused
    }

    public mutating func resume(at uptime: TimeInterval) {
        guard status == .paused else { return }
        runningSince = uptime
        status = .running
    }

    public mutating func finish(at date: Date, uptime: TimeInterval, interrupted: Bool = false) {
        guard status == .running || status == .paused else { return }
        freezeClock(at: uptime)
        status = .finishing
        endedAt = max(startedAt, date)
        wasInterrupted = interrupted
    }

    public mutating func complete(averageHeartRate: Double?, activeEnergy: Double?) -> WorkoutSummary? {
        guard status == .finishing, let endedAt else { return nil }
        status = wasInterrupted ? .interrupted : .finished
        let completion: WorkoutCompletion = wasInterrupted ? .interrupted : (reps >= targetReps ? .goalReached : .belowGoal)
        return .init(
            id: id, startedAt: startedAt, endedAt: endedAt, duration: accumulated,
            targetReps: targetReps, reps: reps, averageHeartRate: averageHeartRate,
            activeEnergy: activeEnergy, completion: completion
        )
    }

    public mutating func snapshot(at date: Date, uptime: TimeInterval, heartRate: Double?) -> WorkoutSnapshot {
        sequence += 1
        return .init(
            id: id, startedAt: startedAt, sequence: sequence, updatedAt: date,
            targetReps: targetReps, reps: reps, heartRate: heartRate, elapsed: elapsed(at: uptime), state: status
        )
    }

    private mutating func freezeClock(at uptime: TimeInterval) {
        accumulated = elapsed(at: uptime)
        runningSince = nil
    }
}
