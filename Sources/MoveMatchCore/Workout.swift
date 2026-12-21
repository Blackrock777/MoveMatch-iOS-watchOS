import Foundation

public enum Exercise: String, CaseIterable, Codable, Sendable {
    case bicepCurl, lateralRaise, frontRaise, tricepsKickback, bodyweightSquat
    case dumbbellShoulderPress, singleArmDumbbellRow
    case gobletSquat, dumbbellFloorPress, bentOverRow

    public var name: String {
        switch self {
        case .bicepCurl: "Bicep Curl"
        case .lateralRaise: "Lateral Raise"
        case .frontRaise: "Front Raise"
        case .tricepsKickback: "Triceps Kickback"
        case .bodyweightSquat: "Bodyweight Squat"
        case .dumbbellShoulderPress: "Dumbbell Shoulder Press"
        case .singleArmDumbbellRow: "Single-Arm Dumbbell Row"
        case .gobletSquat: "Goblet Squat"
        case .dumbbellFloorPress: "Dumbbell Floor Press"
        case .bentOverRow: "Bent-Over Dumbbell Row"
        }
    }

    public var usesMotion: Bool {
        switch self {
        case .bicepCurl, .lateralRaise, .frontRaise, .tricepsKickback: true
        case .bodyweightSquat, .dumbbellShoulderPress, .singleArmDumbbellRow,
             .gobletSquat, .dumbbellFloorPress, .bentOverRow: false
        }
    }
    public var trackingLabel: String {
        usesMotion ? "Watch counting" : "Manual reps"
    }

    public var selectionTitle: String {
        usesMotion ? name : "\(name) (\(trackingLabel))"
    }
}

public enum WorkoutStatus: String, Codable, Sendable {
    case running, paused, finishing, finished, interrupted

    public var isTerminal: Bool { self == .finished || self == .interrupted }

    public var title: String {
        switch self {
        case .running: "In progress"
        case .paused: "Paused"
        case .finishing: "Saving workout"
        case .finished: "Finished"
        case .interrupted: "Interrupted"
        }
    }
}

public enum WorkoutCompletion: String, Codable, Sendable {
    case goalReached, belowGoal, interrupted

    public var title: String {
        switch self {
        case .goalReached: "Goal reached"
        case .belowGoal: "Finished below goal"
        case .interrupted: "Workout interrupted"
        }
    }
}

public struct WorkoutSummary: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let exercise: Exercise
    public let startedAt: Date
    public let endedAt: Date
    public let duration: TimeInterval
    public let targetReps: Int
    public let reps: Int
    public let averageHeartRate: Double?
    public let activeEnergy: Double?
    public let completion: WorkoutCompletion
    public let sets: [RecordedWorkoutSet]?
    public let plannedSetCount: Int?
    /// One block per planned set, captured at the start of the workout.
    public let plannedBlocks: [WorkoutBlock]?
    public let routineName: String?
    public let correctionRevision: Int?

    /// Older archives recorded only one exercise and one repetition count.
    public var recordedSets: [RecordedWorkoutSet] {
        sets ?? [.init(position: 1, exercise: exercise, targetReps: targetReps, reps: reps)]
    }

    public var exercises: [Exercise] {
        recordedSets.reduce(into: []) { result, set in
            if !result.contains(set.exercise) { result.append(set.exercise) }
        }
    }

    public var displayName: String {
        if let routineName { return routineName }
        return exercises.count > 1 ? "Strength Workout" : exercise.name
    }

    public init(
        id: UUID, exercise: Exercise = .bicepCurl, startedAt: Date, endedAt: Date,
        duration: TimeInterval, targetReps: Int, reps: Int,
        averageHeartRate: Double? = nil, activeEnergy: Double? = nil,
        completion: WorkoutCompletion, sets: [RecordedWorkoutSet]? = nil,
        plannedSetCount: Int? = nil, routineName: String? = nil, correctionRevision: Int? = nil,
        plannedBlocks: [WorkoutBlock]? = nil
    ) {
        self.id = id
        self.exercise = exercise
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.duration = duration
        self.targetReps = targetReps
        self.reps = reps
        self.averageHeartRate = averageHeartRate
        self.activeEnergy = activeEnergy
        self.completion = completion
        self.sets = sets
        self.plannedSetCount = plannedSetCount
        self.plannedBlocks = plannedBlocks
        self.routineName = routineName
        self.correctionRevision = correctionRevision
    }

    func correctingSet(position: Int, reps: Int, load: WorkoutLoad?) -> Self? {
        var sets = recordedSets
        guard let index = sets.firstIndex(where: { $0.position == position }),
              load?.isValid ?? true, (correctionRevision ?? 0) < Int.max else { return nil }
        let original = sets[index]
        guard original.acceptsCorrectedReps(reps), original.reps != reps || original.load != load else { return nil }
        sets[index] = .init(position: position, exercise: original.exercise, targetReps: original.targetReps,
                            reps: reps, movementAnalysis: original.movementAnalysis, sensorReps: original.sensorReps, load: load)
        let reachedGoal = sets.count == (plannedSetCount ?? sets.count) && sets.allSatisfy(\.reachedGoal)
        let result: WorkoutCompletion = completion == .interrupted ? .interrupted : (reachedGoal ? .goalReached : .belowGoal)
        return .init(id: id, exercise: exercise, startedAt: startedAt, endedAt: endedAt, duration: duration,
                     targetReps: targetReps, reps: sets.reduce(0) { $0 + $1.reps }, averageHeartRate: averageHeartRate,
                     activeEnergy: activeEnergy, completion: result, sets: sets, plannedSetCount: plannedSetCount,
                     routineName: routineName, correctionRevision: (correctionRevision ?? 0) + 1,
                     plannedBlocks: plannedBlocks)
    }
}

public struct WorkoutSnapshot: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let exercise: Exercise
    public let startedAt: Date
    public let sequence: UInt64
    public let updatedAt: Date
    public let targetReps: Int
    public let reps: Int
    public let heartRate: Double?
    public let activeEnergy: Double?
    public let elapsed: TimeInterval
    public let state: WorkoutStatus
    public let setProgress: WorkoutSetProgress?
    public let routineName: String?
    public let load: WorkoutLoad?

    public init(
        id: UUID, exercise: Exercise = .bicepCurl, startedAt: Date, sequence: UInt64,
        updatedAt: Date, targetReps: Int, reps: Int, heartRate: Double?,
        elapsed: TimeInterval, state: WorkoutStatus, setProgress: WorkoutSetProgress? = nil,
        routineName: String? = nil, load: WorkoutLoad? = nil, activeEnergy: Double? = nil
    ) {
        self.id = id
        self.exercise = exercise
        self.startedAt = startedAt
        self.sequence = sequence
        self.updatedAt = updatedAt
        self.targetReps = targetReps
        self.reps = reps
        self.heartRate = heartRate
        self.activeEnergy = activeEnergy
        self.elapsed = elapsed
        self.state = state
        self.setProgress = setProgress
        self.routineName = routineName
        self.load = load
    }

    public func supersedes(_ current: Self?) -> Bool {
        guard let current else { return true }
        if current.id == id {
            return sequence > current.sequence && (!current.state.isTerminal || state.isTerminal)
        }
        // Sequence numbers restart for each workout. Older transfers may arrive later.
        if startedAt != current.startedAt { return startedAt > current.startedAt }
        return id.uuidString > current.id.uuidString
    }
}

public extension WorkoutSummary {
    /// A persisted completion dominates any in-flight snapshots for its workout ID.
    var terminalSnapshot: WorkoutSnapshot {
        .init(
            id: id, exercise: exercise, startedAt: startedAt, sequence: .max,
            updatedAt: endedAt, targetReps: targetReps, reps: reps, heartRate: nil,
            elapsed: duration, state: completion == .interrupted ? .interrupted : .finished,
            routineName: routineName, activeEnergy: activeEnergy
        )
    }
}
