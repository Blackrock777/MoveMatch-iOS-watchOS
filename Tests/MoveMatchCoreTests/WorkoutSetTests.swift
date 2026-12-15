import Foundation
import MoveMatchCore
import XCTest

final class WorkoutSetTests: XCTestCase {
    func testLegacySummaryAndSnapshotDecodeWithoutSetFields() throws {
        let id = "32A85915-54CE-4387-8FF9-DFF802FF4788"
        let workout = Data("""
        {"id":"\(id)","exercise":"bicepCurl","startedAt":10,"endedAt":50,"duration":40,
         "targetReps":10,"reps":8,"completion":"belowGoal"}
        """.utf8)
        let summary = try JSONDecoder().decode(WorkoutSummary.self, from: workout)
        XCTAssertEqual(summary.recordedSets, [.init(position: 1, exercise: .bicepCurl, targetReps: 10, reps: 8)])
        XCTAssertEqual(summary.displayName, "Bicep Curl")
        XCTAssertNil(summary.plannedSetCount)
        XCTAssertNil(summary.averageHeartRate)

        let snapshot = Data("""
        {"id":"\(id)","exercise":"bicepCurl","startedAt":10,"updatedAt":20,"elapsed":10,
         "sequence":2,"targetReps":10,"reps":1,"state":"running"}
        """.utf8)
        XCTAssertNil(try JSONDecoder().decode(WorkoutSnapshot.self, from: snapshot).setProgress)
    }

    func testSetDetailsAndProgressRoundTrip() throws {
        let date = Date(timeIntervalSinceReferenceDate: 25)
        let summary = WorkoutSummary(
            id: UUID(), startedAt: date, endedAt: date, duration: 0, targetReps: 24, reps: 12,
            completion: .belowGoal, sets: [.init(position: 1, exercise: .bicepCurl, targetReps: 12, reps: 12)],
            plannedSetCount: 2, routineName: "Upper Body"
        )
        let snapshot = WorkoutSnapshot(
            id: summary.id, startedAt: date, sequence: 2, updatedAt: date, targetReps: 12,
            reps: 12, heartRate: 100, elapsed: 3, state: .running,
            setProgress: .init(position: 1, totalSets: 2, phase: .resting, remainingRest: 45,
                               restEndsAt: date.addingTimeInterval(45))
        )
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        XCTAssertEqual(try decoder.decode(WorkoutSummary.self, from: encoder.encode(summary)), summary)
        XCTAssertEqual(try decoder.decode(WorkoutSnapshot.self, from: encoder.encode(snapshot)), snapshot)
        XCTAssertEqual(try decoder.decode(WorkoutSnapshot.self, from: encoder.encode(summary.terminalSnapshot)),
                       summary.terminalSnapshot)
    }
}

extension WorkoutSetTests {
    func testGoalStartsRestAndExpiryOnlyMakesTheNextSetReadyOnce() throws {
        let start = Date(timeIntervalSinceReferenceDate: 100)
        var run = WorkoutRun(startedAt: start, uptime: 10, blocks: [.init(sets: 2, reps: 2, restSeconds: 30)])
        XCTAssertFalse(run.recordRep(at: 11))
        XCTAssertTrue(run.recordRep(at: 12))
        XCTAssertEqual(run.phase, .resting)
        XCTAssertFalse(run.recordRep(at: 13))
        XCTAssertEqual(run.reps, 2)
        XCTAssertEqual(run.remainingRest(at: 13), 29)
        XCTAssertFalse(run.tick(at: 41))
        XCTAssertTrue(run.tick(at: 42))
        XCTAssertFalse(run.tick(at: 43))
        XCTAssertEqual(run.phase, .ready)
        XCTAssertEqual(run.setPosition, 1)
        run.beginNextSet()
        XCTAssertEqual(run.setPosition, 2)
        XCTAssertEqual(run.reps, 0)
        XCTAssertEqual(run.phase, .lifting)
        XCTAssertFalse(run.recordRep(at: 45))
        XCTAssertTrue(run.recordRep(at: 46))
        XCTAssertFalse(run.recordRep(at: 47))
        XCTAssertEqual(run.phase, .lifting)
        run.finish(at: start.addingTimeInterval(38), uptime: 48)
        let result = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: nil))
        XCTAssertEqual(result.recordedSets.map(\.reps), [2, 3])
        XCTAssertEqual(result.reps, 5)
        XCTAssertEqual(result.targetReps, 4)
        XCTAssertEqual(result.completion, .goalReached)
    }

    func testPauseFreezesCountdownAndExtendUpdatesSnapshotDeadline() {
        let start = Date(timeIntervalSinceReferenceDate: 100)
        var run = WorkoutRun(startedAt: start, uptime: 0, blocks: [.init(sets: 2, reps: 1, restSeconds: 20)])
        XCTAssertTrue(run.recordRep(at: 3))
        run.extendRest(at: 8)
        XCTAssertEqual(run.remainingRest(at: 8), 30)
        run.pause(at: 10)
        XCTAssertFalse(run.tick(at: 700))
        XCTAssertEqual(run.remainingRest(at: 700), 28)
        XCTAssertEqual(run.elapsed(at: 700), 10)
        XCTAssertNil(run.snapshot(at: start, uptime: 700, heartRate: nil).setProgress?.restEndsAt)
        run.resume(at: 701)
        XCTAssertEqual(run.snapshot(at: start, uptime: 702, heartRate: nil).setProgress?.restEndsAt,
                       start.addingTimeInterval(27))
        run.skipRest()
        XCTAssertNil(run.remainingRest(at: 703))
        XCTAssertEqual(run.phase, .ready)
    }

    func testCorrectionCanReopenTheSetWithoutRepeatingGoalHaptic() {
        var run = WorkoutRun(startedAt: .now, uptime: 0, blocks: [.init(sets: 3, reps: 1, restSeconds: 0)])
        XCTAssertFalse(run.adjustReps(by: -1, at: 1))
        XCTAssertEqual(run.reps, 0)
        XCTAssertTrue(run.adjustReps(by: 1, at: 2))
        XCTAssertEqual(run.phase, .ready)
        XCTAssertFalse(run.adjustReps(by: -1, at: 3))
        XCTAssertEqual(run.phase, .lifting)
        XCTAssertFalse(run.recordRep(at: 4))
        XCTAssertEqual(run.phase, .ready)
        run.beginNextSet()
        XCTAssertTrue(run.recordRep(at: 5))
        run.finish(at: .now, uptime: 6)
        let summary = run.complete(averageHeartRate: nil, activeEnergy: nil)
        XCTAssertEqual(summary?.completion, .belowGoal)
        XCTAssertEqual(summary?.recordedSets.map(\.reps), [1, 1])
        XCTAssertEqual(summary?.plannedSetCount, 3)
    }
}

extension WorkoutSetTests {
    func testUpgradedArchiveKeepsLegacyWorkoutAndPendingDelivery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("workouts.json")
        let oldID = try XCTUnwrap(UUID(uuidString: "32A85915-54CE-4387-8FF9-DFF802FF4788"))
        try Data("""
        {"workouts":[{"id":"\(oldID.uuidString)","exercise":"bicepCurl","startedAt":10,"endedAt":50,
          "duration":40,"targetReps":10,"reps":8,"completion":"belowGoal"}],
         "pending":["\(oldID.uuidString)"]}
        """.utf8).write(to: file)
        var archive = try WorkoutArchive(file: file)
        XCTAssertEqual(archive.pending.first?.id, oldID)
        var run = WorkoutRun(startedAt: .now, uptime: 0, blocks: [.init(exercise: .lateralRaise, reps: 1)])
        XCTAssertTrue(run.recordRep(at: 1))
        run.finish(at: .now, uptime: 2)
        let newWorkout = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: nil))
        try archive.insert(newWorkout, enqueue: true)
        let reopened = try WorkoutArchive(file: file)
        XCTAssertEqual(reopened.workouts.map(\.id), [newWorkout.id, oldID])
        XCTAssertEqual(reopened.workouts.last?.recordedSets.first?.reps, 8)
        XCTAssertEqual(reopened.pending.count, 2)
    }
}
