import Foundation

public struct WorkoutLoad: Codable, Equatable, Sendable {
    public enum Unit: String, CaseIterable, Codable, Sendable {
        case kilograms, pounds

        public var symbol: String { self == .kilograms ? "kg" : "lb" }

        fileprivate var massUnit: UnitMass { self == .kilograms ? .kilograms : .pounds }
    }

    public enum Basis: String, CaseIterable, Codable, Sendable {
        case total, perHand
    }

    public static let amountRange = 0.25...1000.0
    public var amount: Double
    public var unit: Unit
    public var basis: Basis

    public init(amount: Double, unit: Unit, basis: Basis = .total) {
        self.amount = amount
        self.unit = unit
        self.basis = basis
    }

    public var isValid: Bool { Self.amountRange.contains(amount) }

    public func amount(in unit: Unit) -> Double {
        guard unit != self.unit else { return amount }
        return Measurement(value: amount, unit: self.unit.massUnit).converted(to: unit.massUnit).value
    }
}

public struct WorkoutBlock: Codable, Equatable, Sendable {
    public static let setRange = 1...10
    public static let repRange = 1...50
    public static let restRange = 0...300

    public var exercise: Exercise
    public var sets: Int
    public var reps: Int
    public var restSeconds: Int
    public var load: WorkoutLoad?
    public var tempo: RepTempo?

    public init(exercise: Exercise = .bicepCurl, sets: Int = 1, reps: Int = 10, restSeconds: Int = 60,
                load: WorkoutLoad? = nil, tempo: RepTempo? = nil) {
        self.exercise = exercise
        self.sets = sets
        self.reps = reps
        self.restSeconds = restSeconds
        self.load = load
        self.tempo = tempo
    }

    public var isValid: Bool {
        Self.setRange.contains(sets) && Self.repRange.contains(reps) && Self.restRange.contains(restSeconds)
            && (load?.isValid ?? true)
    }
}

public enum SetPhase: String, Codable, Equatable, Sendable {
    case preparing, lifting, resting, ready
}

public struct WorkoutSetProgress: Codable, Equatable, Sendable {
    public let position: Int
    public let totalSets: Int
    public let phase: SetPhase
    public let remainingRest: TimeInterval?
    public let restEndsAt: Date?

    public init(position: Int, totalSets: Int, phase: SetPhase,
                remainingRest: TimeInterval? = nil, restEndsAt: Date? = nil) {
        self.position = position
        self.totalSets = totalSets
        self.phase = phase
        self.remainingRest = remainingRest
        self.restEndsAt = restEndsAt
    }
}

public struct RecordedWorkoutSet: Codable, Equatable, Identifiable, Sendable {
    public let position: Int
    public let exercise: Exercise
    public let targetReps: Int
    public let reps: Int
    public let sensorReps: Int?
    public let movementAnalysis: MovementAnalysisSummary?
    public let load: WorkoutLoad?

    public var id: Int { position }
    public var reachedGoal: Bool { reps >= targetReps }

    public func acceptsCorrectedReps(_ count: Int) -> Bool { (0...max(reps, 999)).contains(count) }

    public init(position: Int, exercise: Exercise, targetReps: Int, reps: Int,
                movementAnalysis: MovementAnalysisSummary? = nil, sensorReps: Int? = nil, load: WorkoutLoad? = nil) {
        self.position = position
        self.exercise = exercise
        self.targetReps = targetReps
        self.reps = reps
        self.movementAnalysis = movementAnalysis
        self.sensorReps = sensorReps
        self.load = load
    }
}

public extension WorkoutSetProgress {
    /// Delayed snapshots and paused workouts keep showing the last Watch value.
    func displayRest(at date: Date, ticking: Bool) -> TimeInterval? {
        guard phase == .resting, let remainingRest else { return nil }
        guard ticking, let restEndsAt else { return remainingRest }
        return max(0, min(remainingRest, restEndsAt.timeIntervalSince(date)))
    }
}
