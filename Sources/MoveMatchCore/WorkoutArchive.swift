import Foundation

/// A single transaction stores the summary and its pending delivery ID.
public struct WorkoutArchive {
    private struct Contents: Codable {
        var workouts: [WorkoutSummary] = []
        var pending: Set<UUID> = []
    }

    private let file: URL
    private var contents: Contents

    public init(file: URL) throws {
        self.file = file
        do {
            contents = try JSONDecoder().decode(Contents.self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            contents = .init()
        }
    }

    public var workouts: [WorkoutSummary] { contents.workouts.sorted { $0.endedAt > $1.endedAt } }
    public var pending: [WorkoutSummary] { workouts.filter { contents.pending.contains($0.id) } }
    public var latestRepeatableWorkout: WorkoutSummary? {
        workouts.first { $0.completion != .interrupted && $0.recordedSets.contains { $0.reps > 0 } }
    }

    public func contains(_ id: UUID) -> Bool { contents.workouts.contains { $0.id == id } }
    public func workout(_ id: UUID) -> WorkoutSummary? { contents.workouts.first { $0.id == id } }
    public func isPending(_ id: UUID) -> Bool { contents.pending.contains(id) }

    public func lastLoadedSet(for exercise: Exercise, basis: WorkoutLoad.Basis? = nil) -> RecordedWorkoutSet? {
        for workout in workouts {
            if let set = workout.recordedSets.last(where: { set in
                guard set.exercise == exercise, set.reps > 0, let load = set.load, load.isValid else { return false }
                return basis == nil || load.basis == basis
            }) {
                return set
            }
        }
        return nil
    }

    @discardableResult
    public mutating func insert(_ workout: WorkoutSummary, enqueue: Bool = false) throws -> Bool {
        guard !contains(workout.id) else { return false }
        var next = contents
        next.workouts.append(workout)
        if enqueue { next.pending.insert(workout.id) }
        try commit(next)
        return true
    }

    public mutating func acknowledge(_ id: UUID) throws {
        var next = contents
        guard next.pending.remove(id) != nil else { return }
        try commit(next)
    }

    @discardableResult
    public mutating func correctSet(workoutID: UUID, position: Int, reps: Int, load: WorkoutLoad?) throws -> Bool {
        guard let index = contents.workouts.firstIndex(where: { $0.id == workoutID }),
              let corrected = contents.workouts[index].correctingSet(position: position, reps: reps, load: load) else {
            return false
        }
        var next = contents
        next.workouts[index] = corrected
        next.pending.insert(workoutID)
        try commit(next)
        return true
    }

    /// The phone owns edits to completed workouts. A correction proves the original reached the phone.
    @discardableResult
    public mutating func applyCorrection(_ workout: WorkoutSummary) throws -> Bool {
        guard let revision = workout.correctionRevision, revision > 0 else { return false }
        var next = contents
        if let index = next.workouts.firstIndex(where: { $0.id == workout.id }) {
            guard revision > (next.workouts[index].correctionRevision ?? 0) else { return false }
            next.workouts[index] = workout
        } else {
            next.workouts.append(workout)
        }
        next.pending.remove(workout.id)
        try commit(next)
        return true
    }

    public mutating func acknowledgeCorrection(_ id: UUID, revision: Int) throws {
        guard workout(id)?.correctionRevision == revision else { return }
        try acknowledge(id)
    }

    private mutating func commit(_ next: Contents) throws {
        try LocalArchiveFile.write(next, to: file)
        contents = next
    }
}
