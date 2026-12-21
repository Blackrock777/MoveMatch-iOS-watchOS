import Foundation

/// The Watch owns the workout. Uptime drives both timers independently of wall-clock changes.
public struct WorkoutRun: Codable, Sendable {
    private enum NextLoadOverride: Codable, Sendable {
        case weight(WorkoutLoad), cleared
    }

    public let id: UUID
    public let startedAt: Date
    public let routineName: String?
    public let referenceWorkoutID: UUID?
    private let plan: [WorkoutBlock]

    public private(set) var reps = 0
    public private(set) var status = WorkoutStatus.running
    public private(set) var phase = SetPhase.lifting
    public private(set) var endedAt: Date?
    public private(set) var countsWithMotion: Bool
    public private(set) var load: WorkoutLoad?
    private var nextLoadOverride: NextLoadOverride?
    private var setIndex = 0
    private var pastSets: [RecordedWorkoutSet] = []
    private var sensorReps = 0
    private var celebratedGoal = false
    private var movementAnalysis: MovementAnalysisSummary?
    private var restDeadline: TimeInterval?
    private var pausedRest: TimeInterval?
    private var runningSince: TimeInterval?
    private var accumulated: TimeInterval = 0
    public private(set) var sequence: UInt64 = 0
    private var wasInterrupted = false

    public var exercise: Exercise { plan[setIndex].exercise }
    public var tempo: RepTempo? { plan[setIndex].tempo }
    public var nextTempo: RepTempo? { isFinalSet ? nil : plan[setIndex + 1].tempo }
    public var targetReps: Int { plan[setIndex].reps }
    public var setPosition: Int { setIndex + 1 }
    public var setCount: Int { plan.count }
    public var isFinalSet: Bool { setPosition == setCount }
    public var nextExercise: Exercise? { isFinalSet ? nil : plan[setIndex + 1].exercise }
    public var nextTargetReps: Int? { isFinalSet ? nil : plan[setIndex + 1].reps }
    public var nextLoad: WorkoutLoad? {
        guard !isFinalSet else { return nil }
        switch nextLoadOverride {
        case .weight(let load): return load
        case .cleared: return nil
        case nil: break
        }
        let next = plan[setIndex + 1]
        if next.exercise == exercise, next.load == plan[setIndex].load { return load }
        return next.load
    }

    public init(id: UUID = UUID(), startedAt: Date, uptime: TimeInterval, targetReps: Int) {
        self.init(id: id, startedAt: startedAt, uptime: uptime,
                  blocks: [.init(reps: min(50, max(1, targetReps)))])
    }

    public init(id: UUID = UUID(), startedAt: Date, uptime: TimeInterval,
                blocks: [WorkoutBlock], routineName: String? = nil, manualCounting: Bool = false,
                referenceWorkoutID: UUID? = nil) {
        self.id = id
        self.startedAt = startedAt
        self.runningSince = uptime
        self.routineName = routineName
        self.referenceWorkoutID = referenceWorkoutID
        let valid = blocks.filter(\.isValid)
        let plan = valid.isEmpty ? [WorkoutBlock()] : valid.flatMap { Array(repeating: $0, count: $0.sets) }
        self.plan = plan
        self.countsWithMotion = plan[0].exercise.usesMotion && !manualCounting
        self.load = plan[0].load
    }

    public func elapsed(at uptime: TimeInterval) -> TimeInterval {
        accumulated + (runningSince.map { max(0, uptime - $0) } ?? 0)
    }

    public func remainingRest(at uptime: TimeInterval) -> TimeInterval? {
        guard phase == .resting else { return nil }
        return restDeadline.map { max(0, $0 - uptime) } ?? pausedRest
    }

    /// Persist frozen durations so the checkpoint also works after a device restart.
    func frozenForRecovery(at uptime: TimeInterval, reservingUpdates: UInt64) -> Self {
        var copy = self
        copy.pause(at: uptime)
        // A restored run must supersede any snapshots sent since the last disk write.
        copy.sequence += reservingUpdates
        return copy
    }

    var isRecoverable: Bool {
        plan.indices.contains(setIndex) && plan.allSatisfy(\.isValid)
            && (status == .paused || (status == .finishing && endedAt != nil))
            && runningSince == nil && restDeadline == nil
            && sequence < UInt64.max - 64
    }

    /// Manual entry is explicit and never overwrites a partial count.
    public mutating func logManualTarget() -> Bool {
        guard status == .running, phase == .lifting, !countsWithMotion, reps == 0 else { return false }
        reps = targetReps
        let firstCrossing = !celebratedGoal
        celebratedGoal = true
        return firstCrossing
    }

    /// Match by exercise ordinal, even if the lifter rearranged the routine.
    public func comparableSet(in archive: WorkoutArchive, next: Bool = false) -> RecordedWorkoutSet? {
        let index = setIndex + (next ? 1 : 0)
        guard plan.indices.contains(index), let weight = next ? nextLoad : load else { return nil }
        let movement = plan[index].exercise
        let ordinal = plan.prefix(index).filter { $0.exercise == movement }.count
        return archive.comparableSet(exercise: movement, ordinal: ordinal, load: weight, tempo: plan[index].tempo)
    }

    /// True only on the first goal crossing in each set, for haptic feedback.
    public mutating func recordRep(at _: TimeInterval = 0) -> Bool {
        guard status == .running, phase == .lifting, countsWithMotion else { return false }
        sensorReps += 1
        return adjustReps(by: 1)
    }

    @discardableResult
    public mutating func adjustReps(by change: Int, at _: TimeInterval = 0) -> Bool {
        guard status == .running, phase != .preparing, change == 1 || change == -1 else { return false }
        reps = max(0, reps + change)
        guard phase == .lifting, reps >= targetReps, !celebratedGoal else { return false }
        celebratedGoal = true
        return true
    }

    @discardableResult
    public mutating func finishSet(at uptime: TimeInterval) -> Bool {
        guard status == .running, phase == .lifting, !isFinalSet, reps > 0 else { return false }
        let duration = plan[setIndex].restSeconds
        phase = duration == 0 ? .ready : .resting
        if duration > 0 { restDeadline = uptime + Double(duration) }
        return true
    }

    @discardableResult
    public mutating func reopenSet() -> Bool {
        guard status == .running, phase == .resting || phase == .ready else { return false }
        clearRest()
        phase = .lifting
        return true
    }

    /// Returns true once when a natural countdown expiry makes the next set ready.
    public mutating func tick(at uptime: TimeInterval) -> Bool {
        guard status == .running, phase == .resting,
              let restDeadline, restDeadline <= uptime else { return false }
        skipRest()
        return true
    }

    public mutating func skipRest() {
        guard status == .running, phase == .resting else { return }
        clearRest()
        phase = .ready
    }

    public mutating func extendRest(at uptime: TimeInterval) {
        guard status == .running, phase == .resting, let restDeadline else { return }
        self.restDeadline = min(uptime + 300, max(uptime, restDeadline) + 15)
    }

    public mutating func beginNextSet() {
        guard status == .running, phase == .ready, let nextExercise else { return }
        pastSets.append(currentSet)
        load = nextLoad
        nextLoadOverride = nil
        let changingExercise = exercise != nextExercise
        if changingExercise { countsWithMotion = nextExercise.usesMotion }
        phase = changingExercise && countsWithMotion ? .preparing : .lifting
        setIndex += 1
        reps = 0
        sensorReps = 0
        celebratedGoal = false
        movementAnalysis = nil
    }

    public mutating func setLoad(_ load: WorkoutLoad?) {
        guard status == .running || status == .paused, phase == .lifting,
              load?.isValid ?? true else { return }
        self.load = load
    }

    public mutating func setNextLoad(_ load: WorkoutLoad?) {
        guard status == .running || status == .paused, !isFinalSet,
              phase == .resting || phase == .ready, load?.isValid ?? true else { return }
        nextLoadOverride = load.map(NextLoadOverride.weight) ?? .cleared
    }

    public mutating func updateMovementAnalysis(_ result: MovementAnalysisSummary?) {
        guard status == .running, phase == .lifting, countsWithMotion else { return }
        movementAnalysis = result
    }

    public mutating func finishCalibration() {
        guard status == .running, phase == .preparing else { return }
        phase = .lifting
    }

    public mutating func requireCalibration() {
        guard phase == .lifting, countsWithMotion else { return }
        phase = .preparing
    }

    @discardableResult
    public mutating func useManualCounting() -> Bool {
        guard countsWithMotion, status == .running || status == .paused,
              phase == .lifting || phase == .preparing else { return false }
        countsWithMotion = false
        phase = .lifting
        movementAnalysis = nil
        return true
    }

    public mutating func pause(at uptime: TimeInterval) {
        guard status == .running else { return }
        pausedRest = remainingRest(at: uptime)
        restDeadline = nil
        freezeClock(at: uptime)
        status = .paused
    }

    public mutating func resume(at uptime: TimeInterval) {
        guard status == .paused else { return }
        if let pausedRest { restDeadline = uptime + pausedRest }
        pausedRest = nil
        runningSince = uptime
        status = .running
    }

    public mutating func finish(at date: Date, uptime: TimeInterval, interrupted: Bool = false) {
        guard status == .running || status == .paused else { return }
        freezeClock(at: uptime)
        clearRest()
        status = .finishing
        endedAt = max(startedAt, date)
        wasInterrupted = interrupted
    }

    public mutating func complete(averageHeartRate: Double?, activeEnergy: Double?) -> WorkoutSummary? {
        guard status == .finishing, let endedAt else { return nil }
        status = wasInterrupted ? .interrupted : .finished
        let unstartedSet = phase == .preparing && reps == 0 && sensorReps == 0
        let performed = unstartedSet ? pastSets : pastSets + [currentSet]
        let reachedGoal = performed.count == setCount && performed.allSatisfy(\.reachedGoal)
        let completion: WorkoutCompletion = wasInterrupted ? .interrupted : (reachedGoal ? .goalReached : .belowGoal)
        return .init(
            id: id, exercise: plan[0].exercise, startedAt: startedAt, endedAt: endedAt, duration: accumulated,
            targetReps: plan.reduce(0) { $0 + $1.reps }, reps: performed.reduce(0) { $0 + $1.reps },
            averageHeartRate: averageHeartRate, activeEnergy: activeEnergy, completion: completion,
            sets: performed, plannedSetCount: setCount, routineName: routineName,
            plannedBlocks: plan.map { block in
                .init(exercise: block.exercise, sets: 1, reps: block.reps, restSeconds: block.restSeconds,
                      load: block.load, tempo: block.tempo)
            }
        )
    }

    public mutating func snapshot(
        at date: Date, uptime: TimeInterval, heartRate: Double?, activeEnergy: Double? = nil
    ) -> WorkoutSnapshot {
        sequence += 1
        let rest = remainingRest(at: uptime)
        let deadline = restDeadline == nil ? nil : rest.map { date.addingTimeInterval($0) }
        return .init(
            id: id, exercise: exercise, startedAt: startedAt, sequence: sequence, updatedAt: date,
            targetReps: targetReps, reps: reps, heartRate: heartRate, elapsed: elapsed(at: uptime), state: status,
            setProgress: .init(position: setPosition, totalSets: setCount, phase: phase,
                               remainingRest: rest, restEndsAt: deadline),
            routineName: routineName, load: load, activeEnergy: activeEnergy
        )
    }

    private var currentSet: RecordedWorkoutSet {
        .init(position: setPosition, exercise: exercise, targetReps: targetReps, reps: reps,
              movementAnalysis: movementAnalysis, sensorReps: countsWithMotion ? sensorReps : nil, load: load)
    }

    private mutating func clearRest() {
        restDeadline = nil
        pausedRest = nil
    }

    private mutating func freezeClock(at uptime: TimeInterval) {
        accumulated = elapsed(at: uptime)
        runningSince = nil
    }
}
