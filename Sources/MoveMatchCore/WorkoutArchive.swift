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

    public func contains(_ id: UUID) -> Bool { contents.workouts.contains { $0.id == id } }
    public func isPending(_ id: UUID) -> Bool { contents.pending.contains(id) }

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

    private mutating func commit(_ next: Contents) throws {
        var folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let data = try JSONEncoder().encode(next)
        #if os(iOS) || os(watchOS)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: file, options: .atomic)
        #endif
        contents = next
    }
}
