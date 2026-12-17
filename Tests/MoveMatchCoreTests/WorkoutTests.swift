import Foundation
import MoveMatchCore
import XCTest

final class WorkoutTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testPauseResumeAndFinishOnlyOnce() throws {
        var run = WorkoutRun(startedAt: start, uptime: 400, targetReps: 2)
        XCTAssertFalse(run.recordRep())
        run.pause(at: 412)
        run.pause(at: 420)
        XCTAssertEqual(run.status, .paused)
        XCTAssertFalse(run.recordRep())
        XCTAssertEqual(run.elapsed(at: 500), 12)
        run.resume(at: 500)
        XCTAssertTrue(run.recordRep())
        XCTAssertFalse(run.recordRep())
        run.finish(at: start.addingTimeInterval(105), uptime: 505)
        run.finish(at: start.addingTimeInterval(110), uptime: 510)
        XCTAssertEqual(run.status, .finishing)
        XCTAssertFalse(run.recordRep())
        let result = try XCTUnwrap(run.complete(averageHeartRate: 109, activeEnergy: 14))
        XCTAssertEqual(run.status, .finished)
        XCTAssertEqual(result.duration, 17)
        XCTAssertEqual(result.reps, 3)
        XCTAssertEqual(result.completion, .goalReached)
        XCTAssertNil(run.complete(averageHeartRate: 111, activeEnergy: nil))
    }

    func testFinishingPausedAndInterruptedRuns() throws {
        var run = WorkoutRun(startedAt: start, uptime: 10, targetReps: 10)
        run.pause(at: 18)
        run.finish(at: start.addingTimeInterval(20), uptime: 30, interrupted: true)
        run.resume(at: 40)
        let summary = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: nil))
        XCTAssertEqual(summary.duration, 8)
        XCTAssertEqual(summary.completion, .interrupted)
        XCTAssertEqual(run.status, .interrupted)
        XCTAssertNil(summary.averageHeartRate)
        XCTAssertNil(summary.activeEnergy)
    }

    func testSummaryAndSnapshotSerializationPreserveMissingMeasurements() throws {
        var run = WorkoutRun(startedAt: start, uptime: 1, targetReps: 10)
        let snapshot = run.snapshot(at: start, uptime: 2, heartRate: nil)
        XCTAssertEqual(try roundTrip(snapshot), snapshot)
        XCTAssertNil(snapshot.activeEnergy)
        run.finish(at: start.addingTimeInterval(8), uptime: 8)
        let summary = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: 4.5))
        XCTAssertEqual(try roundTrip(summary), summary)
        XCTAssertEqual(summary.completion, .belowGoal)
        XCTAssertNil(summary.averageHeartRate)
    }

    func testLiveAndFinishedEnergyAreWorkoutTotalsFromHealthKit() throws {
        var run = WorkoutRun(startedAt: start, uptime: 0, targetReps: 10)
        let live = run.snapshot(at: start.addingTimeInterval(10), uptime: 10, heartRate: nil, activeEnergy: 2.5)
        XCTAssertEqual(live.activeEnergy, 2.5)
        XCTAssertEqual(try roundTrip(live), live)
        run.finish(at: start.addingTimeInterval(20), uptime: 20)
        let summary = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: 4.5))
        XCTAssertEqual(summary.terminalSnapshot.activeEnergy, 4.5)
    }

    func testHeartRateAlertRequiresSustainedHighReadingsAndRearmsBelowLimit() {
        var alert = WorkoutHeartRateAlert()
        func read(_ bpm: Double, at offset: TimeInterval) {
            let date = start.addingTimeInterval(offset)
            alert.ingest(bpm, measuredAt: date, at: date, limit: 150)
        }
        read(157, at: 0)
        read(158, at: 4)
        XCTAssertFalse(alert.isActive)
        read(156, at: 8)
        XCTAssertTrue(alert.isActive)
        read(148, at: 12)
        XCTAssertTrue(alert.isActive, "Slight changes near the limit should not retrigger the alert.")
        read(145, at: 16)
        XCTAssertFalse(alert.isActive)
        read(155, at: 20)
        XCTAssertFalse(alert.isActive)
        read(156, at: 28)
        XCTAssertTrue(alert.isActive)
    }

    func testHeartRateAlertIgnoresRepeatedOutOfOrderAndInvalidReadings() {
        var alert = WorkoutHeartRateAlert()
        alert.ingest(157, measuredAt: start, at: start, limit: 150)
        let later = start.addingTimeInterval(8)
        alert.ingest(157, measuredAt: start, at: later, limit: 150)
        alert.ingest(157, measuredAt: start.addingTimeInterval(-1), at: later, limit: 150)
        alert.ingest(.infinity, measuredAt: later, at: later, limit: 150)
        alert.ingest(160, measuredAt: later.addingTimeInterval(1), at: later, limit: 150)
        XCTAssertFalse(alert.isActive)
        alert.ingest(150, measuredAt: later, at: later, limit: 150)
        let next = start.addingTimeInterval(12)
        alert.ingest(157, measuredAt: next, at: next, limit: 150)
        XCTAssertFalse(alert.isActive, "A reading back at the limit breaks the high sequence.")
    }

    func testHeartRateAlertClearsWhenReadingsStopAndRejectsPrePauseSamples() {
        var alert = WorkoutHeartRateAlert()
        let high = start.addingTimeInterval(8)
        let stale = start.addingTimeInterval(29)
        alert.ingest(157, measuredAt: start, at: start, limit: 150)
        alert.ingest(157, measuredAt: high, at: high, limit: 150)
        XCTAssertTrue(alert.isActive)
        alert.expire(at: stale)
        XCTAssertFalse(alert.isActive)
        alert.ingest(157, measuredAt: high, at: stale, limit: 150)
        alert.ingest(157, measuredAt: stale, at: stale, limit: 150)
        XCTAssertFalse(alert.isActive)
        let resume = stale.addingTimeInterval(5)
        alert.reset(at: resume)
        alert.ingest(157, measuredAt: stale, at: resume, limit: 150)
        let fresh = stale.addingTimeInterval(8)
        alert.ingest(157, measuredAt: fresh, at: fresh, limit: 150)
        XCTAssertFalse(alert.isActive)
    }

    func testDelayedMessagesCannotReplaceNewerStateOrReopenCompletedWorkout() throws {
        var run = WorkoutRun(startedAt: start, uptime: 0, targetReps: 10)
        let old = run.snapshot(at: start, uptime: 1, heartRate: 90)
        let new = run.snapshot(at: start.addingTimeInterval(2), uptime: 2, heartRate: 95)
        XCTAssertTrue(new.supersedes(old))
        XCTAssertFalse(old.supersedes(new))
        XCTAssertFalse(new.supersedes(new))
        run.finish(at: start.addingTimeInterval(5), uptime: 5)
        let summary = try XCTUnwrap(run.complete(averageHeartRate: 92, activeEnergy: nil))
        XCTAssertTrue(summary.terminalSnapshot.supersedes(new))
        XCTAssertFalse(new.supersedes(summary.terminalSnapshot))
        var next = WorkoutRun(startedAt: start.addingTimeInterval(60), uptime: 60, targetReps: 10)
        let nextSnapshot = next.snapshot(at: start.addingTimeInterval(60), uptime: 60, heartRate: nil)
        XCTAssertTrue(nextSnapshot.supersedes(summary.terminalSnapshot))
        XCTAssertFalse(summary.terminalSnapshot.supersedes(nextSnapshot))
    }

    func testQueuedDeliveryAndDuplicateMessagesPersistOneRecordAcrossRelaunch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let watchFile = directory.appendingPathComponent("Watch/workouts.json")
        let phoneFile = directory.appendingPathComponent("Phone/workouts.json")
        var watch = try WorkoutArchive(file: watchFile)
        var phone = try WorkoutArchive(file: phoneFile)
        let summary = sampleSummary()
        XCTAssertTrue(try watch.insert(summary, enqueue: true))
        watch = try WorkoutArchive(file: watchFile)
        let queued = try XCTUnwrap(watch.pending.first)
        XCTAssertTrue(try phone.insert(roundTrip(queued)))
        XCTAssertFalse(try phone.insert(roundTrip(queued)))
        XCTAssertEqual(try WorkoutArchive(file: phoneFile).workouts, [summary])
        XCTAssertTrue(watch.isPending(summary.id))
        try watch.acknowledge(summary.id)
        try watch.acknowledge(summary.id)
        watch = try WorkoutArchive(file: watchFile)
        XCTAssertEqual(watch.workouts, [summary])
        XCTAssertTrue(watch.pending.isEmpty)
    }

    func testFailedWriteKeepsTheInMemoryArchiveUnchanged() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("workouts.json")
        var archive = try WorkoutArchive(file: file)
        try Data().write(to: directory)
        XCTAssertThrowsError(try archive.insert(sampleSummary(), enqueue: true))
        XCTAssertTrue(archive.workouts.isEmpty)
        XCTAssertTrue(archive.pending.isEmpty)
    }

    func testCorruptArchiveIsPreservedForRecovery() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let original = Data("invalid JSON".utf8)
        try original.write(to: file)
        XCTAssertThrowsError(try WorkoutArchive(file: file))
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    private func sampleSummary() -> WorkoutSummary {
        .init(id: UUID(), startedAt: start, endedAt: start.addingTimeInterval(30), duration: 30,
              targetReps: 10, reps: 10, averageHeartRate: 105, activeEnergy: 2, completion: .goalReached)
    }

    private func roundTrip<T: Codable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
    }
}
