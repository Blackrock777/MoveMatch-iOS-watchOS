import Foundation

public struct WorkoutPoses: Codable, Sendable {
    public let bottom: Vector3
    public let top: Vector3

    public init(bottom: Vector3, top: Vector3) {
        self.bottom = bottom
        self.top = top
    }
}

public enum WorkoutCheckpoint: Codable, Sendable {
    case active(run: WorkoutRun, poses: WorkoutPoses?)
    case completed(WorkoutSummary)

    public static let reservedUpdates: UInt64 = 64

    public init(run: WorkoutRun, poses: WorkoutPoses?, uptime: TimeInterval) {
        self = .active(run: run.frozenForRecovery(at: uptime, reservingUpdates: Self.reservedUpdates), poses: poses)
    }

    public var id: UUID {
        switch self {
        case .active(let run, _): run.id
        case .completed(let summary): summary.id
        }
    }

    public var reservedSequence: UInt64? {
        guard case .active(let run, _) = self else { return nil }
        return run.sequence
    }
}

public struct WorkoutCheckpointStore {
    private let file: URL

    public init(file: URL) { self.file = file }

    public func load() throws -> WorkoutCheckpoint? {
        do {
            let checkpoint = try JSONDecoder().decode(WorkoutCheckpoint.self, from: Data(contentsOf: file))
            if case .active(let run, _) = checkpoint, !run.isRecoverable {
                throw CocoaError(.fileReadCorruptFile)
            }
            return checkpoint
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    public func save(_ checkpoint: WorkoutCheckpoint) throws {
        try LocalArchiveFile.write(checkpoint, to: file)
    }

    public func clear() throws {
        do { try FileManager.default.removeItem(at: file) }
        catch CocoaError.fileNoSuchFile { }
    }
}
