import Foundation
import MoveMatchCore
import XCTest

final class RoutineLibraryTests: XCTestCase {
    func testLatestCatalogSurvivesRelaunchAndCanRunOffline() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let watchFile = directory.appendingPathComponent("Watch/routines.json")
        var phone = try RoutineLibrary(file: directory.appendingPathComponent("Phone/routines.json"))
        var watch = try RoutineLibrary(file: watchFile)
        let routine = WorkoutRoutine(name: "  Upper Body  ", blocks: [
            .init(exercise: .bicepCurl, sets: 2, reps: 12),
            .init(exercise: .lateralRaise, sets: 3, reps: 10, restSeconds: 30)
        ])
        try phone.save(routine)
        let payload = try JSONEncoder().encode(phone.catalog)
        let download = try JSONDecoder().decode(RoutineCatalog.self, from: payload)
        XCTAssertTrue(try watch.receive(download))
        XCTAssertFalse(try watch.receive(download))
        let offlineWatch = try RoutineLibrary(file: watchFile)
        let saved = try XCTUnwrap(offlineWatch.catalog.routines.first)
        let run = WorkoutRun(startedAt: .now, uptime: 0, blocks: saved.blocks, routineName: saved.name)
        XCTAssertEqual(run.setCount, 5)
        XCTAssertEqual(run.targetReps, 12)
        XCTAssertEqual(run.routineName, "Upper Body")
    }

    func testRevisionsOrderUpdatesAndDeletionsEvenIfClockMovesBack() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var phone = try RoutineLibrary(file: directory.appendingPathComponent("Phone/routines.json"))
        var watch = try RoutineLibrary(file: directory.appendingPathComponent("Watch/routines.json"))
        let versionOne = WorkoutRoutine(name: "Upper Body", blocks: [.init()])
        let firstDate = Date(timeIntervalSinceReferenceDate: 100)
        try phone.save(versionOne, at: firstDate)
        let stale = phone.catalog
        let changed = WorkoutRoutine(id: versionOne.id, name: "Arms", blocks: [.init(sets: 3)])
        try phone.save(changed, at: firstDate.addingTimeInterval(-50))
        XCTAssertGreaterThan(phone.catalog.updatedAt, stale.updatedAt)
        XCTAssertTrue(try watch.receive(phone.catalog))
        XCTAssertFalse(try watch.receive(stale))
        XCTAssertEqual(watch.catalog.routines, [changed])
        try phone.delete(changed.id, at: firstDate)
        XCTAssertTrue(try watch.receive(phone.catalog))
        XCTAssertTrue(watch.catalog.routines.isEmpty)
        XCTAssertFalse(try watch.receive(stale))
    }

    func testInvalidIncomingCatalogLeavesExistingRoutinesIntact() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var library = try RoutineLibrary(file: directory.appendingPathComponent("routines.json"))
        let valid = WorkoutRoutine(name: "Arms", blocks: [.init()])
        try library.save(valid)
        let duplicate = RoutineCatalog(updatedAt: .now.addingTimeInterval(10), routines: [valid, valid])
        XCTAssertThrowsError(try library.receive(duplicate))
        XCTAssertThrowsError(try library.save(.init(name: "Invalid", blocks: [.init(sets: 100)])))
        XCTAssertEqual(library.catalog.routines, [valid])
    }
}
