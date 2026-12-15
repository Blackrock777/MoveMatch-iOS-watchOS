import Foundation

enum ArchiveLocation {
    static func workouts() throws -> URL {
        try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        ).appendingPathComponent("MoveMatch", isDirectory: true)
            .appendingPathComponent("workouts.json")
    }
}
