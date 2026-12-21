import Foundation

/// A planned cue. The Watch does not infer that the lifter followed it.
public enum RepTempo: String, Codable, Sendable, CaseIterable {
    case controlled, paused

    public var cue: String {
        switch self {
        case .controlled: "Lower for 3 seconds"
        case .paused: "Pause 1 second at the bottom"
        }
    }
}

public struct FixedWeightProgression: Equatable, Sendable {
    public enum Option: Hashable, Sendable {
        case repeatPlan, addRep, addSet, controlled, paused
    }

    public let block: WorkoutBlock
    public let latest: [Int]
    public let previous: [Int]

    public var ready: Bool {
        [latest, previous].allSatisfy { counts in
            counts.count == block.sets && counts.allSatisfy { $0 >= block.reps }
        }
    }

    public var options: [Option] {
        var choices: [Option] = [.repeatPlan]
        guard ready else { return choices }
        if block.reps < WorkoutBlock.repRange.upperBound { choices.append(.addRep) }
        if block.sets < WorkoutBlock.setRange.upperBound { choices.append(.addSet) }
        if block.tempo == nil {
            choices.append(.controlled)
            choices.append(.paused)
        }
        return choices
    }

    public func applying(_ choice: Option) -> WorkoutBlock {
        var result = block
        guard options.contains(choice) else { return result }
        switch choice {
        case .repeatPlan: break
        case .addRep: result.reps += 1
        case .addSet: result.sets += 1
        case .controlled: result.tempo = .controlled
        case .paused: result.tempo = .paused
        }
        return result
    }

    /// One block per exercise keeps the comparison unambiguous across reorderings.
    public static func review(_ routine: WorkoutRoutine, history: [WorkoutSummary]) -> [Self] {
        let ordered = history.sorted { $0.endedAt > $1.endedAt }
        return routine.blocks.map { block in
            var matches: [[Int]] = []
            if routine.blocks.filter({ $0.exercise == block.exercise }).count == 1,
               let load = block.load, block.isValid {
                var seen = Set<UUID>()
                for workout in ordered where seen.insert(workout.id).inserted {
                    guard workout.completion != .interrupted,
                          let plan = workout.plannedBlocks, plan.count == workout.recordedSets.count,
                          workout.plannedSetCount == plan.count,
                          workout.recordedSets.allSatisfy({ $0.reps > 0 }) else { continue }
                    let entries = plan.enumerated().filter { $0.element.exercise == block.exercise }
                    guard entries.count == block.sets else { continue }
                    let counts = entries.compactMap { index, target -> Int? in
                        let set = workout.recordedSets[index]
                        guard target.sets == 1, target.reps == block.reps,
                              target.restSeconds == block.restSeconds, target.tempo == block.tempo,
                              set.position == index + 1, set.exercise == block.exercise,
                              set.targetReps == block.reps, let weight = set.load, weight.isValid,
                              weight.basis == load.basis,
                              abs(weight.amount(in: .kilograms) - load.amount(in: .kilograms)) < 0.001
                        else { return nil }
                        return set.reps
                    }
                    guard counts.count == block.sets else { continue }
                    matches.append(counts)
                    if matches.count == 2 { break }
                }
            }
            return Self(block: block, latest: matches.first ?? [], previous: matches.dropFirst().first ?? [])
        }
    }
}
