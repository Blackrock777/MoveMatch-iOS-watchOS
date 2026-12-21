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
        let legacySnapshot = try JSONDecoder().decode(WorkoutSnapshot.self, from: snapshot)
        XCTAssertNil(legacySnapshot.setProgress)
        XCTAssertNil(legacySnapshot.activeEnergy)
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
    func testCheckpointRestoresRepsAndAStableRestAfterRelaunch() throws {
        let start = Date(timeIntervalSinceReferenceDate: 100)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WorkoutCheckpointStore(file: directory.appendingPathComponent("active.json"))
        var run = WorkoutRun(startedAt: start, uptime: 80, blocks: [.init(sets: 2, reps: 1)])
        XCTAssertTrue(run.recordRep(at: 100))
        XCTAssertTrue(run.finishSet(at: 100))
        let poses = WorkoutPoses(bottom: .init(1, 0, 0), top: .init(0, 1, 0))
        try store.save(.init(run: run, poses: poses, uptime: 110))
        let previousUpdate = run.snapshot(at: start, uptime: 111, heartRate: nil)

        guard case .active(var restored, let restoredPoses) = try XCTUnwrap(store.load()) else {
            return XCTFail("Expected an active workout")
        }
        XCTAssertEqual(restored.id, run.id)
        XCTAssertEqual(restored.reps, 1)
        XCTAssertEqual(restored.status, .paused)
        XCTAssertEqual(restored.remainingRest(at: 1), 50)
        XCTAssertEqual(restored.elapsed(at: 1), 30)
        XCTAssertEqual(restoredPoses?.top, poses.top)
        XCTAssertTrue(restored.snapshot(at: start, uptime: 1, heartRate: nil).supersedes(previousUpdate))
        restored.resume(at: 2)
        XCTAssertEqual(restored.remainingRest(at: 7), 45)
        restored.skipRest()
        restored.beginNextSet()
        restored.finish(at: start.addingTimeInterval(35), uptime: 7)
        XCTAssertEqual(restored.complete(averageHeartRate: nil, activeEnergy: nil)?.recordedSets.first?.reps, 1)
    }

    func testCheckpointRecoversAnInterruptedSaveWithoutDuplicatingHistory() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WorkoutCheckpointStore(file: directory.appendingPathComponent("active.json"))
        let archiveFile = directory.appendingPathComponent("workouts.json")
        var run = WorkoutRun(startedAt: .now, uptime: 0, targetReps: 1)
        XCTAssertTrue(run.recordRep(at: 4))
        run.finish(at: .now, uptime: 5)
        try store.save(.init(run: run, poses: nil, uptime: 5))
        guard case .active(var restoring, _) = try XCTUnwrap(store.load()) else {
            return XCTFail("Expected a pending finalization")
        }
        XCTAssertEqual(restoring.status, .finishing)
        let summary = try XCTUnwrap(restoring.complete(averageHeartRate: nil, activeEnergy: nil))
        try store.save(.completed(summary))
        var archive = try WorkoutArchive(file: archiveFile)
        XCTAssertTrue(try archive.insert(summary, enqueue: true))
        guard case .completed(let pending) = try XCTUnwrap(store.load()) else {
            return XCTFail("Expected a pending summary")
        }
        XCTAssertFalse(try archive.insert(pending, enqueue: true))
        XCTAssertEqual(archive.pending.map(\.id), [run.id])
        try store.clear()
        XCTAssertNil(try store.load())
    }

    func testFinishingDuringRecalibrationKeepsAnAlreadyStartedSet() {
        var run = WorkoutRun(startedAt: .now, uptime: 0, targetReps: 10)
        XCTAssertFalse(run.recordRep(at: 1))
        run.requireCalibration()
        run.finish(at: .now, uptime: 2)
        XCTAssertEqual(run.complete(averageHeartRate: nil, activeEnergy: nil)?.recordedSets.map(\.reps), [1])
    }

    func testRecalibratingAnActiveSetKeepsBothLoggedAndDetectedReps() throws {
        var run = WorkoutRun(startedAt: .now, uptime: 0, blocks: [.init(exercise: .lateralRaise, reps: 6)])
        XCTAssertFalse(run.recordRep())
        XCTAssertFalse(run.adjustReps(by: 1))
        run.requireCalibration()
        XCTAssertEqual(run.phase, .preparing)
        XCTAssertFalse(run.recordRep())
        XCTAssertEqual(run.reps, 2)
        run.finishCalibration()
        XCTAssertFalse(run.recordRep())
        run.finish(at: .now, uptime: 6)
        let set = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: nil)?.recordedSets.first)
        XCTAssertEqual(set.reps, 3)
        XCTAssertEqual(set.sensorReps, 2)
    }

    func testLoadCarriesAcrossMatchingSetsAndUsesTheNextExplicitPlan() throws {
        let planned = WorkoutLoad(amount: 8, unit: .kilograms, basis: .perHand)
        let changed = WorkoutLoad(amount: 9.25, unit: .kilograms, basis: .perHand)
        let nextPlan = WorkoutLoad(amount: 22.5, unit: .pounds, basis: .perHand)
        var run = WorkoutRun(startedAt: .now, uptime: 0, blocks: [
            .init(sets: 2, reps: 1, restSeconds: 0, load: planned),
            .init(reps: 1, load: nextPlan)
        ])
        XCTAssertEqual(run.load, planned)
        run.setLoad(changed)
        run.setLoad(.init(amount: -.infinity, unit: .kilograms))
        XCTAssertEqual(run.nextLoad, changed)
        XCTAssertTrue(run.recordRep(at: 1))
        XCTAssertTrue(run.finishSet(at: 1))
        run.beginNextSet()
        XCTAssertEqual(run.load, changed)
        XCTAssertTrue(run.recordRep(at: 2))
        XCTAssertTrue(run.finishSet(at: 2))
        run.beginNextSet()
        XCTAssertEqual(run.load, nextPlan)

        guard case .active(var restored, _) = WorkoutCheckpoint(run: run, poses: nil, uptime: 2) else {
            return XCTFail("Expected a recoverable workout")
        }
        XCTAssertEqual(restored.snapshot(at: .now, uptime: 0, heartRate: nil).load, nextPlan)
        restored.finish(at: .now, uptime: 0)
        let summary = try XCTUnwrap(restored.complete(averageHeartRate: nil, activeEnergy: nil))
        XCTAssertEqual(summary.recordedSets.map(\.load), [changed, changed, nextPlan])
        XCTAssertEqual(try JSONDecoder().decode(WorkoutSummary.self, from: JSONEncoder().encode(summary)), summary)
        XCTAssertNil(try JSONDecoder().decode(WorkoutBlock.self, from: Data(
            #"{"exercise":"bicepCurl","sets":1,"reps":10,"restSeconds":60}"#.utf8
        )).load)
    }

    func testLastComparableSetIgnoresUnloggedWeightAndDifferentExercises() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var archive = try WorkoutArchive(file: directory.appendingPathComponent("workouts.json"))
        let perHand = WorkoutLoad(amount: 8, unit: .kilograms, basis: .perHand)
        let total = WorkoutLoad(amount: 20, unit: .pounds)
        let expected = RecordedWorkoutSet(position: 1, exercise: .bicepCurl, targetReps: 10, reps: 9, load: perHand)
        let start = Date(timeIntervalSinceReferenceDate: 100)
        let sets = [
            expected,
            .init(position: 2, exercise: .bicepCurl, targetReps: 10, reps: 10, load: total),
            .init(position: 3, exercise: .bicepCurl, targetReps: 10, reps: 0, load: perHand),
            .init(position: 4, exercise: .lateralRaise, targetReps: 10, reps: 10, load: perHand),
            .init(position: 5, exercise: .bicepCurl, targetReps: 10, reps: 10)
        ]
        try archive.insert(.init(id: UUID(), startedAt: start, endedAt: start.addingTimeInterval(30),
                                 duration: 30, targetReps: 50, reps: 39, completion: .belowGoal, sets: sets))
        XCTAssertEqual(archive.lastLoadedSet(for: .bicepCurl, basis: .perHand), expected)
        XCTAssertEqual(archive.lastLoadedSet(for: .bicepCurl)?.load, total)
        XCTAssertNil(archive.lastLoadedSet(for: .bodyweightSquat))
    }

    func testGoalKeepsCountingAndOnlyDoneSetStartsRest() throws {
        let start = Date(timeIntervalSinceReferenceDate: 100)
        var run = WorkoutRun(startedAt: start, uptime: 10, blocks: [.init(sets: 2, reps: 2, restSeconds: 30)])
        XCTAssertFalse(run.recordRep(at: 11))
        XCTAssertTrue(run.recordRep(at: 12))
        XCTAssertEqual(run.phase, .lifting)
        XCTAssertFalse(run.recordRep(at: 13))
        XCTAssertEqual(run.reps, 3)
        XCTAssertTrue(run.finishSet(at: 13))
        XCTAssertEqual(run.phase, .resting)
        XCTAssertFalse(run.finishSet(at: 14))
        XCTAssertFalse(run.recordRep(at: 14))
        XCTAssertEqual(run.reps, 3)
        XCTAssertEqual(run.remainingRest(at: 14), 29)
        XCTAssertFalse(run.tick(at: 42))
        XCTAssertTrue(run.tick(at: 43))
        XCTAssertFalse(run.tick(at: 44))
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
        XCTAssertEqual(result.recordedSets.map(\.reps), [3, 3])
        XCTAssertEqual(result.reps, 6)
        XCTAssertEqual(result.targetReps, 4)
        XCTAssertEqual(result.completion, .goalReached)
    }

    func testPauseFreezesCountdownAndExtendUpdatesSnapshotDeadline() {
        let start = Date(timeIntervalSinceReferenceDate: 100)
        var run = WorkoutRun(startedAt: start, uptime: 0, blocks: [.init(sets: 2, reps: 1, restSeconds: 20)])
        XCTAssertTrue(run.recordRep(at: 3))
        XCTAssertTrue(run.finishSet(at: 3))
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

    func testCorrectingDuringRestKeepsSetClosedUntilExplicitlyReopened() {
        var run = WorkoutRun(startedAt: .now, uptime: 0, blocks: [.init(sets: 3, reps: 1, restSeconds: 0)])
        XCTAssertFalse(run.adjustReps(by: -1, at: 1))
        XCTAssertEqual(run.reps, 0)
        XCTAssertTrue(run.adjustReps(by: 1, at: 2))
        XCTAssertTrue(run.finishSet(at: 2))
        XCTAssertEqual(run.phase, .ready)
        XCTAssertFalse(run.adjustReps(by: -1, at: 3))
        XCTAssertEqual(run.phase, .ready)
        XCTAssertTrue(run.reopenSet())
        XCTAssertEqual(run.phase, .lifting)
        XCTAssertFalse(run.recordRep(at: 4))
        XCTAssertTrue(run.finishSet(at: 4))
        XCTAssertEqual(run.phase, .ready)
        run.beginNextSet()
        XCTAssertTrue(run.recordRep(at: 5))
        run.finish(at: .now, uptime: 6)
        let summary = run.complete(averageHeartRate: nil, activeEnergy: nil)
        XCTAssertEqual(summary?.completion, .belowGoal)
        XCTAssertEqual(summary?.recordedSets.map(\.reps), [1, 1])
        XCTAssertEqual(summary?.plannedSetCount, 3)
    }

    func testBelowTargetSetAndNextWeightSurviveRecoveryIndependently() throws {
        let current = WorkoutLoad(amount: 8, unit: .kilograms)
        let next = WorkoutLoad(amount: 10, unit: .kilograms)
        var run = WorkoutRun(startedAt: .now, uptime: 0, blocks: [.init(sets: 3, reps: 12, restSeconds: 30, load: current)])
        XCTAssertFalse(run.finishSet(at: 0))
        for _ in 0..<9 { XCTAssertFalse(run.recordRep()) }
        XCTAssertTrue(run.finishSet(at: 10))
        run.setLoad(next)
        run.setNextLoad(next)
        XCTAssertEqual(run.load, current)
        XCTAssertEqual(run.nextLoad, next)
        let data = try JSONEncoder().encode(WorkoutCheckpoint(run: run, poses: nil, uptime: 12))
        guard case .active(var restored, _) = try JSONDecoder().decode(WorkoutCheckpoint.self, from: data) else {
            return XCTFail("Expected an active workout")
        }
        XCTAssertEqual(restored.nextLoad, next)
        restored.resume(at: 100)
        restored.skipRest()
        restored.beginNextSet()
        XCTAssertEqual(restored.reps, 0)
        XCTAssertEqual(restored.load, next)
        XCTAssertFalse(restored.recordRep())
        XCTAssertTrue(restored.finishSet(at: 102))
        restored.setNextLoad(nil)
        XCTAssertNil(restored.nextLoad)
        restored.skipRest()
        restored.beginNextSet()
        XCTAssertNil(restored.load)
        XCTAssertFalse(restored.recordRep())
        restored.finish(at: .now, uptime: 105)
        let summary = try XCTUnwrap(restored.complete(averageHeartRate: nil, activeEnergy: nil))
        XCTAssertEqual(summary.recordedSets.map(\.reps), [9, 1, 1])
        XCTAssertEqual(summary.recordedSets.map(\.load), [current, next, nil])
    }

    func testRepeatUsesActualSetLoadsAndRetainsTargetsAndUnstartedSets() throws {
        let start = Date(timeIntervalSinceReferenceDate: 100)
        let first = WorkoutLoad(amount: 8, unit: .kilograms, basis: .perHand)
        let second = WorkoutLoad(amount: 10, unit: .kilograms, basis: .perHand)
        let originalPlan = [
            WorkoutBlock(sets: 2, reps: 12, restSeconds: 45, load: first),
            WorkoutBlock(exercise: .bodyweightSquat, reps: 15, restSeconds: 25)
        ]
        var run = WorkoutRun(startedAt: start, uptime: 0, blocks: originalPlan, routineName: "Home Dumbbells")
        for _ in 0..<9 { XCTAssertFalse(run.recordRep()) }
        XCTAssertTrue(run.finishSet(at: 20))
        run.setNextLoad(second)
        run.skipRest()
        run.beginNextSet()
        XCTAssertFalse(run.recordRep())
        run.finish(at: start.addingTimeInterval(30), uptime: 30)
        let summary = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: nil))
        let restored = try JSONDecoder().decode(WorkoutSummary.self, from: JSONEncoder().encode(summary))
        XCTAssertEqual(restored.repeatBlocks, [
            .init(reps: 12, restSeconds: 45, load: first),
            .init(reps: 12, restSeconds: 45, load: second),
            originalPlan[1]
        ])
        XCTAssertEqual(restored.referenceSet(at: 1, exercise: .bicepCurl, basis: .perHand)?.reps, 9)
        XCTAssertEqual(restored.referenceSet(at: 2, exercise: .bicepCurl, basis: .perHand)?.load, second)
        XCTAssertNil(restored.referenceSet(at: 1, exercise: .bicepCurl, basis: .total))
        XCTAssertNil(restored.referenceSet(at: 2, exercise: .bodyweightSquat, basis: nil))
        XCTAssertNil(restored.referenceSet(at: 3, exercise: .bodyweightSquat, basis: nil))

        var repeatRun = WorkoutRun(startedAt: start, uptime: 0, blocks: restored.repeatBlocks,
                                   routineName: restored.routineName, referenceWorkoutID: restored.id)
        XCTAssertEqual(repeatRun.setCount, 3)
        XCTAssertEqual(repeatRun.load, first)
        XCTAssertEqual(repeatRun.nextLoad, second)
        repeatRun.pause(at: 1)
        let checkpoint = WorkoutCheckpoint(run: repeatRun, poses: nil, uptime: 1)
        guard case .active(let recovered, _) = try JSONDecoder().decode(
            WorkoutCheckpoint.self, from: JSONEncoder().encode(checkpoint)
        ) else { return XCTFail("Expected an active workout") }
        XCTAssertEqual(recovered.referenceWorkoutID, restored.id)
    }

    func testRepeatSupportsLegacyWorkoutsAndGroupsMatchingSets() throws {
        let start = Date(timeIntervalSinceReferenceDate: 100)
        let legacy = WorkoutSummary(id: UUID(), startedAt: start, endedAt: start.addingTimeInterval(30),
                                    duration: 30, targetReps: 10, reps: 8, completion: .belowGoal)
        XCTAssertEqual(legacy.repeatBlocks, [.init(reps: 10)])

        let load = WorkoutLoad(amount: 8, unit: .kilograms)
        let sets = (1...11).map {
            RecordedWorkoutSet(position: $0, exercise: .bicepCurl, targetReps: 10, reps: 8, load: load)
        }
        let long = WorkoutSummary(id: UUID(), startedAt: start, endedAt: start.addingTimeInterval(300), duration: 300,
                                  targetReps: 110, reps: 88, completion: .belowGoal, sets: sets)
        XCTAssertEqual(long.repeatBlocks, [.init(sets: 10, load: load), .init(load: load)])
        let noReps = WorkoutSummary(id: UUID(), startedAt: start, endedAt: start, duration: 0,
                                    targetReps: 10, reps: 0, completion: .belowGoal)
        XCTAssertTrue(noReps.repeatBlocks.isEmpty)
    }

    func testRepeatPrefersLastFinishedWorkoutAndUsesSyncedHistoryCorrections() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var archive = try WorkoutArchive(file: directory.appendingPathComponent("workouts.json"))
        let date = Date(timeIntervalSinceReferenceDate: 100)
        let oldLoad = WorkoutLoad(amount: 8, unit: .kilograms)
        let correctedLoad = WorkoutLoad(amount: 10, unit: .kilograms)
        var run = WorkoutRun(startedAt: date, uptime: 1, blocks: [.init(reps: 3, restSeconds: 20, load: oldLoad)])
        XCTAssertFalse(run.recordRep())
        run.finish(at: date.addingTimeInterval(5), uptime: 6)
        let realWorkout = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: nil))
        try archive.insert(realWorkout)
        try archive.insert(.init(id: UUID(), startedAt: date, endedAt: date.addingTimeInterval(6),
                                 duration: 6, targetReps: 10, reps: 2, completion: .interrupted))
        try archive.insert(.init(id: UUID(), startedAt: date, endedAt: date.addingTimeInterval(7),
                                 duration: 7, targetReps: 10, reps: 0, completion: .belowGoal))
        XCTAssertTrue(try archive.correctSet(workoutID: realWorkout.id, position: 1, reps: 2, load: correctedLoad))
        let latest = try XCTUnwrap(archive.latestRepeatableWorkout)
        XCTAssertEqual(latest.id, realWorkout.id)
        XCTAssertEqual(latest.repeatBlocks, [.init(reps: 3, restSeconds: 20, load: correctedLoad)])
        XCTAssertEqual(latest.referenceSet(at: 1, exercise: .bicepCurl, basis: .total)?.reps, 2)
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

extension WorkoutSetTests {
    func testOnePairDraftUsesActualDumbbellCountAndRoundTrips() throws {
        for unit in WorkoutLoad.Unit.allCases {
            let routine = try XCTUnwrap(WorkoutRoutine.onePair(amount: 7.5, unit: unit, sets: 2))
            XCTAssertEqual(routine.blocks.map(\.exercise), [.gobletSquat, .dumbbellFloorPress, .bentOverRow])
            XCTAssertEqual(routine.blocks.compactMap { $0.load?.basis }, [.total, .perHand, .perHand])
            XCTAssertTrue(routine.blocks.allSatisfy { $0.load?.amount == 7.5 && $0.load?.unit == unit })
            let catalog = RoutineCatalog(routines: [routine])
            XCTAssertEqual(try JSONDecoder().decode(RoutineCatalog.self, from: JSONEncoder().encode(catalog)), catalog)
        }
        XCTAssertNil(WorkoutRoutine.onePair(amount: 0, unit: .kilograms, sets: 2))
        XCTAssertNil(WorkoutRoutine.onePair(amount: .infinity, unit: .kilograms, sets: 2))
        XCTAssertNil(WorkoutRoutine.onePair(amount: 5, unit: .pounds, sets: 11))
    }

    func testOnePairFullWorkoutAllowsCorrectionsAndNeverInventsSensorReps() throws {
        let routine = try XCTUnwrap(WorkoutRoutine.onePair(amount: 5, unit: .kilograms, sets: 2))
        var run = WorkoutRun(startedAt: .now, uptime: 0, blocks: routine.blocks)
        XCTAssertEqual(run.setCount, 6)
        for index in 0..<6 {
            XCTAssertFalse(run.countsWithMotion)
            XCTAssertFalse(run.recordRep())
            XCTAssertTrue(run.logManualTarget())
            XCTAssertFalse(run.logManualTarget())
            XCTAssertEqual(run.reps, 8)
            if index == 1 { run.adjustReps(by: -1) }
            if !run.isFinalSet {
                XCTAssertTrue(run.finishSet(at: Double(index)))
                XCTAssertFalse(run.logManualTarget())
                run.skipRest()
                run.beginNextSet()
            }
        }
        run.finish(at: .now, uptime: 80)
        let summary = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: nil))
        XCTAssertEqual(summary.reps, 47)
        XCTAssertEqual(summary.completion, .belowGoal)
        XCTAssertTrue(summary.recordedSets.allSatisfy { $0.sensorReps == nil })
        XCTAssertEqual(summary.repeatBlocks, routine.blocks)
    }

    func testManualEntryRespectsModePauseAndPartialCount() {
        var run = WorkoutRun(startedAt: .now, uptime: 0, targetReps: 10)
        XCTAssertFalse(run.logManualTarget())
        XCTAssertTrue(run.useManualCounting())
        run.pause(at: 1)
        XCTAssertFalse(run.logManualTarget())
        run.resume(at: 2)
        run.adjustReps(by: 1)
        XCTAssertFalse(run.logManualTarget())
        XCTAssertEqual(run.reps, 1)
    }

    func testSameWeightMatchesOrdinalAcrossReorderedSessions() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var archive = try WorkoutArchive(file: directory.appendingPathComponent("history.json"))
        let weight = WorkoutLoad(amount: 10, unit: .kilograms, basis: .perHand)
        func add(_ offset: Double, _ load: WorkoutLoad, interrupted: Bool = false) throws {
            let date = Date(timeIntervalSince1970: offset)
            let count = Int(offset)
            try archive.insert(.init(id: UUID(), exercise: .bodyweightSquat, startedAt: date, endedAt: date,
                                     duration: 0, targetReps: 24, reps: 15 + count,
                                     completion: interrupted ? .interrupted : .belowGoal, sets: [
                .init(position: 1, exercise: .bodyweightSquat, targetReps: 8, reps: 8),
                .init(position: 2, exercise: .bentOverRow, targetReps: 8, reps: count, load: load),
                .init(position: 3, exercise: .bentOverRow, targetReps: 8, reps: 7, load: load)
            ]))
        }
        try add(9, weight)
        try add(6, weight)
        try add(10, weight, interrupted: true)
        try add(11, .init(amount: 10, unit: .kilograms, basis: .total))
        try add(12, .init(amount: 15, unit: .kilograms, basis: .perHand))
        var run = WorkoutRun(startedAt: .now, uptime: 0, blocks: [
            .init(exercise: .bentOverRow, sets: 2, load: weight)
        ])
        XCTAssertEqual(run.comparableSet(in: archive)?.reps, 9)
        XCTAssertEqual(run.comparableSet(in: archive, next: true)?.reps, 7)
        run.setLoad(nil)
        XCTAssertNil(run.comparableSet(in: archive))
    }
}

final class FixedWeightProgressionTests: XCTestCase {
    private let load = WorkoutLoad(amount: 5, unit: .kilograms, basis: .perHand)
    private var block: WorkoutBlock { .init(exercise: .bentOverRow, sets: 2, reps: 8, load: load) }

    private func session(_ time: Double, reps: [Int] = [8, 8], target: WorkoutBlock? = nil,
                         interrupted: Bool = false) throws -> WorkoutSummary {
        let start = Date(timeIntervalSince1970: time)
        var run = WorkoutRun(startedAt: start, uptime: 0, blocks: [target ?? block])
        for (index, count) in reps.enumerated() {
            if index > 0 {
                XCTAssertTrue(run.finishSet(at: 1))
                run.skipRest()
                run.beginNextSet()
            }
            for _ in 0..<count { run.adjustReps(by: 1) }
        }
        run.finish(at: start.addingTimeInterval(10), uptime: 10, interrupted: interrupted)
        return try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: nil))
    }

    private func review(_ workouts: [WorkoutSummary]) throws -> FixedWeightProgression {
        let plan = WorkoutRoutine(name: "Rows", blocks: [block])
        return try XCTUnwrap(FixedWeightProgression.review(plan, history: workouts).first)
    }

    func testTwoDistinctSuccessesOfferIndependentChangesAtSameLoad() throws {
        let result = try review([session(1), session(2, reps: [9, 8])])
        XCTAssertTrue(result.ready)
        XCTAssertEqual(result.latest, [9, 8])
        XCTAssertEqual(result.previous, [8, 8])
        XCTAssertEqual(result.applying(.addRep).reps, 9)
        XCTAssertEqual(result.applying(.addSet).sets, 3)
        XCTAssertEqual(result.applying(.controlled).tempo, .controlled)
        XCTAssertEqual(result.applying(.paused).tempo, .paused)
        for option in result.options {
            XCTAssertEqual(result.applying(option).load, load)
            XCTAssertEqual(result.applying(option).restSeconds, block.restSeconds)
        }
    }

    func testMissesBlockProgressionEvenWhenTotalRepsMeetTarget() throws {
        let result = try review([session(2), session(3, reps: [10, 6]), session(1)])
        XCTAssertEqual(result.options, [.repeatPlan])
        XCTAssertEqual(result.applying(.addRep), block)
    }

    func testExcludeDuplicateInterruptedIncompleteAndZeroSets() throws {
        let good = try session(1)
        let result = try review([good, good, session(2, interrupted: true), session(3, reps: [8]), session(4, reps: [8, 0])])
        XCTAssertFalse(result.ready)
        XCTAssertTrue(result.previous.isEmpty)
    }

    func testChangedBasisMassRestTempoAndTargetAreSeparate() throws {
        var variants = Array(repeating: block, count: 5)
        variants[0].load?.basis = .total
        variants[1].load?.unit = .pounds
        variants[2].restSeconds = 15
        variants[3].tempo = .controlled
        variants[4].reps = 7
        let result = try review(variants.map { try session(1, target: $0) })
        XCTAssertTrue(result.latest.isEmpty)
        var pounds = block
        pounds.load = .init(amount: load.amount(in: .pounds), unit: .pounds, basis: .perHand)
        XCTAssertTrue(try review([session(1), session(2, target: pounds)]).ready)
    }

    func testTempoPersistsThroughRepeatArchiveAndWatchTransition() throws {
        var slow = block
        slow.sets = 1
        slow.tempo = .controlled
        var paused = slow
        paused.tempo = .paused
        let blocks = [slow, paused]
        var run = WorkoutRun(startedAt: .now, uptime: 0, blocks: blocks)
        XCTAssertEqual(run.tempo, .controlled)
        XCTAssertEqual(run.nextTempo, .paused)
        XCTAssertTrue(run.logManualTarget())
        XCTAssertTrue(run.finishSet(at: 1))
        run.skipRest()
        run.beginNextSet()
        XCTAssertEqual(run.tempo, .paused)
        XCTAssertNil(run.nextTempo)
        XCTAssertTrue(run.logManualTarget())
        run.finish(at: .now, uptime: 100)
        let summary = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: nil))
        let decoded = try JSONDecoder().decode(WorkoutSummary.self, from: JSONEncoder().encode(summary))
        XCTAssertEqual(decoded.repeatBlocks, blocks)
        let legacy = Data(#"{"exercise":"bentOverRow","sets":2,"reps":8,"restSeconds":60}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(WorkoutBlock.self, from: legacy).tempo)
    }

    func testWatchDoesNotCompareDifferentTempoPlans() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var archive = try WorkoutArchive(file: folder.appendingPathComponent("history.json"))
        var slow = block
        slow.tempo = .controlled
        try archive.insert(session(1, target: slow))
        let ordinary = WorkoutRun(startedAt: .now, uptime: 0, blocks: [block])
        let controlled = WorkoutRun(startedAt: .now, uptime: 0, blocks: [slow])
        XCTAssertNil(ordinary.comparableSet(in: archive))
        XCTAssertEqual(controlled.comparableSet(in: archive)?.reps, 8)
    }

    func testRepeatedExerciseAndPlanLimits() throws {
        let duplicate = WorkoutRoutine(name: "Rows", blocks: [block, block])
        XCTAssertTrue(try FixedWeightProgression.review(duplicate, history: [session(1), session(2)]).allSatisfy { !$0.ready })
        var maxed = block
        maxed.sets = 10
        maxed.reps = 50
        maxed.tempo = .controlled
        let plan = WorkoutRoutine(name: "Limit", blocks: [maxed])
        let history = try [1.0, 2.0].map { try session($0, reps: Array(repeating: 50, count: 10), target: maxed) }
        let result = try XCTUnwrap(FixedWeightProgression.review(plan, history: history).first)
        XCTAssertTrue(result.ready)
        XCTAssertEqual(result.options, [.repeatPlan])
    }
}
