import Foundation

public struct WorkoutRoutine: Codable, Equatable, Identifiable, Sendable {
    public static let maximumBlocks = 8
    public static let maximumNameLength = 48

    public let id: UUID
    public let name: String
    public let blocks: [WorkoutBlock]

    public init(id: UUID = UUID(), name: String, blocks: [WorkoutBlock]) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.blocks = blocks
    }

    public var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && name.count <= Self.maximumNameLength
            && (1...Self.maximumBlocks).contains(blocks.count)
            && blocks.allSatisfy(\.isValid)
    }
}

/// A full replacement also carries deletions. The phone owns the catalog.
public struct RoutineCatalog: Codable, Equatable, Sendable {
    public static let maximumRoutines = 16
    public let updatedAt: Date
    public let routines: [WorkoutRoutine]

    public init(updatedAt: Date = .distantPast, routines: [WorkoutRoutine] = []) {
        self.updatedAt = updatedAt
        self.routines = routines
    }

    public var isValid: Bool {
        updatedAt.timeIntervalSinceReferenceDate.isFinite
            && routines.count <= Self.maximumRoutines
            && Set(routines.map(\.id)).count == routines.count
            && routines.allSatisfy(\.isValid)
    }
}

public struct RoutineLibrary {
    public enum Failure: LocalizedError {
        case invalid
        public var errorDescription: String? { "This routine library contains unsupported values." }
    }

    private let file: URL
    public private(set) var catalog: RoutineCatalog

    public init(file: URL) throws {
        self.file = file
        do {
            catalog = try JSONDecoder().decode(RoutineCatalog.self, from: Data(contentsOf: file))
            guard catalog.isValid else { throw Failure.invalid }
        } catch CocoaError.fileReadNoSuchFile {
            catalog = .init()
        }
    }

    public mutating func save(_ routine: WorkoutRoutine, at date: Date = .now) throws {
        var next = catalog.routines
        if let index = next.firstIndex(where: { $0.id == routine.id }) {
            next[index] = routine
        } else {
            next.append(routine)
        }
        try replace(next, at: date)
    }

    public mutating func delete(_ id: UUID, at date: Date = .now) throws {
        try replace(catalog.routines.filter { $0.id != id }, at: date)
    }

    /// The caller can acknowledge the stored version, including on an identical retry.
    @discardableResult
    public mutating func receive(_ replacement: RoutineCatalog) throws -> Bool {
        guard replacement.isValid else { throw Failure.invalid }
        guard replacement.updatedAt > catalog.updatedAt else { return false }
        try commit(replacement)
        return true
    }

    private mutating func replace(_ routines: [WorkoutRoutine], at date: Date) throws {
        guard routines != catalog.routines else { return }
        let revision = max(date, catalog.updatedAt.addingTimeInterval(0.001))
        try commit(.init(updatedAt: revision, routines: routines))
    }

    private mutating func commit(_ replacement: RoutineCatalog) throws {
        guard replacement.isValid else { throw Failure.invalid }
        try LocalArchiveFile.write(replacement, to: file)
        catalog = replacement
    }
}

public extension WorkoutRoutine {
    /// One physical dumbbell for the squat, two for the press and row.
    static func onePair(amount: Double, unit: WorkoutLoad.Unit, sets: Int) -> Self? {
        let single = WorkoutLoad(amount: amount, unit: unit, basis: .total)
        let pair = WorkoutLoad(amount: amount, unit: unit, basis: .perHand)
        let draft = Self(name: "One Pair", blocks: [
            .init(exercise: .gobletSquat, sets: sets, reps: 8, load: single),
            .init(exercise: .dumbbellFloorPress, sets: sets, reps: 8, load: pair),
            .init(exercise: .bentOverRow, sets: sets, reps: 8, load: pair)
        ])
        return draft.isValid ? draft : nil
    }
}
