import Foundation

public extension WorkoutSummary {
    /// Repeat the original targets and rest, with the most recently logged load for each position.
    var repeatBlocks: [WorkoutBlock] {
        let recorded = recordedSets
        guard recorded.contains(where: { $0.reps > 0 }) else { return [] }

        let positions = Dictionary(recorded.map { ($0.position, $0) }, uniquingKeysWith: { first, _ in first })
        let maximumSets = WorkoutRoutine.maximumBlocks * WorkoutBlock.setRange.upperBound
        let sets: [WorkoutBlock]
        if let plannedBlocks, !plannedBlocks.isEmpty, plannedBlocks.count <= maximumSets,
           plannedBlocks.allSatisfy({ $0.isValid && $0.sets == 1 }) {
            sets = plannedBlocks.enumerated().map { index, planned in
                guard let logged = positions[index + 1], logged.exercise == planned.exercise, logged.reps > 0 else {
                    return planned
                }
                var block = planned
                block.load = logged.load.flatMap { $0.isValid ? $0 : nil }
                return block
            }
        } else {
            // Legacy sessions contain only the sets that were logged, with no rest setting.
            sets = recorded.sorted { $0.position < $1.position }.prefix(maximumSets).map { logged in
                let reps = min(WorkoutBlock.repRange.upperBound, max(WorkoutBlock.repRange.lowerBound, logged.targetReps))
                return .init(exercise: logged.exercise, reps: reps, load: logged.load.flatMap { $0.isValid ? $0 : nil })
            }
        }

        return sets.reduce(into: [WorkoutBlock]()) { blocks, set in
            if let last = blocks.last, last.exercise == set.exercise, last.reps == set.reps,
               last.restSeconds == set.restSeconds, last.load == set.load,
               last.tempo == set.tempo, last.sets < WorkoutBlock.setRange.upperBound {
                blocks[blocks.count - 1].sets += 1
            } else {
                blocks.append(set)
            }
        }
    }

    func referenceSet(at position: Int, exercise: Exercise, basis: WorkoutLoad.Basis?) -> RecordedWorkoutSet? {
        recordedSets.first { set in
            guard set.position == position, set.exercise == exercise, set.reps > 0 else { return false }
            return basis == nil || set.load?.basis == basis
        }
    }
}
