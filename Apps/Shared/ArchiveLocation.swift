import Foundation

enum ArchiveLocation {
    static func workouts() throws -> URL {
        try directory().appendingPathComponent("workouts.json")
    }

    static func routines() throws -> URL {
        try directory().appendingPathComponent("routines.json")
    }

    private static func directory() throws -> URL {
        try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        ).appendingPathComponent("MoveMatch", isDirectory: true)
    }
}
