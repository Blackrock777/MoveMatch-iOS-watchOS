import MoveMatchCore
import XCTest

final class ExerciseLibraryTests: XCTestCase {
    func testNewArmProfilesCountFullArcsOnEitherWrist() throws {
        for exercise in [Exercise.frontRaise, .tricepsKickback] {
            for sign in [-1.0, 1.0] {
                var trace = try ArcTrace(exercise: exercise, sign: sign)
                trace.rep()
                trace.rep()
                XCTAssertEqual(trace.reps, 2, exercise.name)
            }
        }
    }

    func testNewArmProfilesRejectPartialAndUncorroboratedMotion() throws {
        for exercise in [Exercise.frontRaise, .tricepsKickback] {
            var trace = try ArcTrace(exercise: exercise, sign: 1)
            trace.rep(peak: 0.53)
            trace.rep(gyro: false)
            trace.rep(offPlane: 0.72)
            XCTAssertEqual(trace.reps, 0, exercise.name)
            trace.rep()
            XCTAssertEqual(trace.reps, 1, exercise.name)
        }
    }

    func testManualSquatsSkipCalibrationAndCannotIngestSensorReps() throws {
        XCTAssertNil(MovementCalibration(exercise: .bodyweightSquat, bottom: .init(1, 0, 0), top: .init(0, 1, 0)))
        var run = WorkoutRun(startedAt: .now, uptime: 0, blocks: [
            .init(exercise: .frontRaise, reps: 1, restSeconds: 0),
            .init(exercise: .bodyweightSquat, reps: 1, restSeconds: 0),
            .init(exercise: .tricepsKickback, reps: 1, restSeconds: 0)
        ])
        XCTAssertTrue(run.recordRep(at: 1))
        XCTAssertTrue(run.finishSet(at: 1))
        run.beginNextSet()
        XCTAssertEqual(run.phase, .lifting)
        XCTAssertFalse(run.recordRep(at: 2))
        XCTAssertEqual(run.reps, 0)
        XCTAssertTrue(run.adjustReps(by: 1, at: 2))
        XCTAssertTrue(run.finishSet(at: 2))
        run.beginNextSet()
        XCTAssertEqual(run.phase, .preparing)
        run.finishCalibration()
        XCTAssertTrue(run.recordRep(at: 3))
        run.finish(at: .now, uptime: 4)
        let record = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: nil))
        XCTAssertEqual(record.recordedSets.map(\.sensorReps), [1, nil, 1])
        XCTAssertEqual(record.recordedSets.map(\.reps), [1, 1, 1])
    }

    func testSensorCountIsIndependentFromCorrectionsAndPersistsInSummary() throws {
        var run = WorkoutRun(startedAt: .now, uptime: 0, targetReps: 10)
        _ = run.recordRep(at: 2)
        _ = run.recordRep(at: 4)
        run.adjustReps(by: -1, at: 5)
        run.finish(at: .now, uptime: 6)
        let record = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: nil))
        let copy = try JSONDecoder().decode(WorkoutSummary.self, from: JSONEncoder().encode(record))
        let set = try XCTUnwrap(copy.recordedSets.first)
        XCTAssertEqual(set.sensorReps, 2)
        XCTAssertEqual(set.reps, 1)
    }

    func testSwitchToManualKeepsLoggedCountAndSkipsMotionForFollowingSets() throws {
        var run = WorkoutRun(startedAt: .now, uptime: 0, blocks: [
            .init(exercise: .frontRaise, sets: 2, reps: 2, restSeconds: 0),
            .init(exercise: .bicepCurl, reps: 1)
        ])
        XCTAssertFalse(run.recordRep(at: 1))
        XCTAssertTrue(run.useManualCounting())
        XCTAssertEqual(run.reps, 1)
        XCTAssertFalse(run.recordRep(at: 2))
        XCTAssertEqual(run.reps, 1)
        XCTAssertTrue(run.adjustReps(by: 1, at: 2))
        XCTAssertTrue(run.finishSet(at: 2))
        run.beginNextSet()
        XCTAssertFalse(run.countsWithMotion)
        XCTAssertEqual(run.phase, .lifting)
        XCTAssertFalse(run.adjustReps(by: 1, at: 3))
        XCTAssertTrue(run.adjustReps(by: 1, at: 4))
        XCTAssertTrue(run.finishSet(at: 4))
        run.beginNextSet()
        XCTAssertTrue(run.countsWithMotion)
        XCTAssertEqual(run.phase, .preparing)
        run.finishCalibration()
        XCTAssertTrue(run.recordRep(at: 5))
        run.finish(at: .now, uptime: 6)
        let summary = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: nil))
        XCTAssertEqual(summary.recordedSets.map(\.reps), [2, 2, 1])
        XCTAssertEqual(summary.recordedSets.map(\.sensorReps), [nil, nil, 1])
    }

    func testManualCountingCanBypassAnInitialOrLaterCalibrationEvenWhenPaused() {
        var run = WorkoutRun(startedAt: .now, uptime: 0, blocks: [
            .init(exercise: .frontRaise, reps: 1, restSeconds: 0),
            .init(exercise: .lateralRaise, reps: 1)
        ], manualCounting: true)
        XCTAssertFalse(run.countsWithMotion)
        XCTAssertTrue(run.adjustReps(by: 1, at: 1))
        XCTAssertTrue(run.finishSet(at: 1))
        run.beginNextSet()
        XCTAssertEqual(run.phase, .preparing)
        run.pause(at: 2)
        XCTAssertTrue(run.useManualCounting())
        XCTAssertEqual(run.status, .paused)
        XCTAssertEqual(run.phase, .lifting)
        run.resume(at: 3)
        XCTAssertTrue(run.adjustReps(by: 1, at: 4))
    }

    func testNewManualExercisesRoundTripInRoutinesAndWorkoutHistory() throws {
        for exercise in [Exercise.dumbbellShoulderPress, .singleArmDumbbellRow] {
            let block = WorkoutBlock(exercise: exercise, reps: 1)
            XCTAssertEqual(try JSONDecoder().decode(WorkoutBlock.self, from: JSONEncoder().encode(block)), block)
            XCTAssertNil(MovementCalibration(exercise: exercise, bottom: .init(1, 0, 0), top: .init(0, 1, 0)))
            var run = WorkoutRun(startedAt: .now, uptime: 0, blocks: [block])
            XCTAssertFalse(run.countsWithMotion)
            XCTAssertFalse(run.recordRep(at: 1))
            XCTAssertTrue(run.adjustReps(by: 1, at: 2))
            run.finish(at: .now, uptime: 3)
            let summary = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: nil))
            let decoded = try JSONDecoder().decode(WorkoutSummary.self, from: JSONEncoder().encode(summary))
            XCTAssertEqual(decoded.exercises, [exercise])
            XCTAssertEqual(decoded.reps, 1)
            XCTAssertNil(decoded.recordedSets.first?.sensorReps)
        }
    }

    func testDebugTraceRoundTripsAndReplaysUsingTheSameDetector() throws {
        var fixture = try ArmPathFixture(sign: -1, hz: 40)
        fixture.feed(position: 0, speed: 0)
        fixture.rep(duration: 1.8, peak: 0.53)
        fixture.rep(duration: 1.8, peak: 0.91, wristTurn: 0.28)
        let log = "Unrelated output\n[Xcode] " + fixture.recording.serialized()
        let recordings = try MotionTrace.read(from: log + "\n" + log)
        XCTAssertEqual(recordings.count, 2)
        let trace = try XCTUnwrap(recordings.first)
        XCTAssertEqual(trace.exercise, .frontRaise)
        XCTAssertEqual(trace.samples.count, fixture.recording.samples.count)
        XCTAssertEqual(trace.samples.first?.time, 0)
        XCTAssertEqual(trace.samples.last?.gravity, fixture.recording.samples.last?.gravity)
        XCTAssertEqual(try trace.replay().count, 1)
        XCTAssertEqual(try trace.replay().count, fixture.reps)
        XCTAssertThrowsError(try MotionTrace.read(from: log.replacingOccurrences(of: "MMTRACE,end,complete", with: "")))
    }

    func testDebugTraceLabelsCaptureLimit() throws {
        var trace = MotionTrace(exercise: .frontRaise, bottom: .init(1, 0, 0), top: .init(0, 1, 0))
        for index in 0..<4_501 {
            trace.append(.init(time: Double(index) / 40, gravity: .init(1, 0, 0)))
        }
        let decoded = try XCTUnwrap(MotionTrace.read(from: trace.serialized()).first)
        XCTAssertTrue(decoded.truncated)
        XCTAssertEqual(decoded.samples.count, 4_500)
        XCTAssertTrue(try decoded.replay().isEmpty)
    }
}

private struct ArcTrace {
    let sign: Double
    let arc: Double
    var detector: MovementDetector
    var reps = 0
    var time = 0.0
    var position = 0.0

    init(exercise: Exercise, sign: Double) throws {
        self.sign = sign
        arc = exercise == .tricepsKickback ? .pi / 3 : .pi / 2
        let calibration = try XCTUnwrap(MovementCalibration(
            exercise: exercise, bottom: .init(1, 0, 0),
            top: .init(cos(arc), sign * sin(arc), 0)
        ))
        detector = calibration.detector()
    }

    mutating func rep(peak: Double = 1, gyro: Bool = true, offPlane: Double = 0) {
        move(to: 0, duration: 0.35)
        move(to: peak, duration: 1, gyro: gyro, offPlane: offPlane)
        move(to: peak, duration: 0.36, offPlane: offPlane)
        move(to: 0, duration: 1, gyro: gyro, offPlane: offPlane)
        move(to: 0, duration: 0.4)
    }

    mutating func move(to end: Double, duration: Double, gyro: Bool = true, offPlane: Double = 0) {
        let steps = Int((40 * duration).rounded())
        let velocity = gyro ? -(end - position) / duration * sign * arc : 0
        for step in 1...steps {
            time += duration / Double(steps)
            let angle = (position + Double(step) / Double(steps) * (end - position)) * arc
            if detector.ingest(.init(time: time, gravity: .init(cos(angle), sign * sin(angle), offPlane),
                                     rotation: .init(0, 0, velocity))) {
                reps += 1
            }
        }
        position = end
    }
}

extension ExerciseLibraryTests {
    func testFrontRaiseCountsCurvedTravelBetweenBothCalibratedPoses() throws {
        for sign in [-1.0, 1.0] {
            for hz in [25.0, 40.0, 50.0] {
                var trace = try ArmPathFixture(sign: sign, hz: hz)
                trace.feed(position: 0, speed: 0)
                for _ in 0..<3 {
                    trace.curvedRep(duration: 2.6, tilt: 0.95)
                }
                XCTAssertEqual(trace.reps, 3, "Wrist \(sign), rate \(hz) Hz")
            }
        }
    }

    func testLateralRaiseCountsACurvedPathAndSkipsAnIsolatedJolt() throws {
        for sign in [-1.0, 1.0] {
            var trace = try ArmPathFixture(sign: sign, hz: 40, exercise: .lateralRaise)
            trace.feed(position: 0, speed: 0)
            trace.curvedRep(duration: 2.5, tilt: 0.75, peak: 0.60)
            XCTAssertEqual(trace.reps, 0)
            trace.curvedRep(duration: 2.5, tilt: 0.75)
            trace.curvedRep(duration: 2.5, tilt: 0.75, impact: true)
            XCTAssertEqual(trace.reps, 2, "Wrist \(sign)")
        }
    }

    func testKickbackRequiresBothPosesButToleratesACurvedForearmPath() throws {
        for sign in [-1.0, 1.0] {
            for hz in [25.0, 50.0] {
                var trace = try ArmPathFixture(sign: sign, hz: hz, exercise: .tricepsKickback)
                trace.feed(position: 0, speed: 0)
                trace.curvedRep(duration: 2.65, tilt: 0.70, peak: 0.63)
                XCTAssertEqual(trace.reps, 0)
                for _ in 0..<3 {
                    trace.curvedRep(duration: 2.65, tilt: 0.70)
                }
                XCTAssertEqual(trace.reps, 3, "Wrist \(sign), rate \(hz) Hz")
            }
        }
    }

    func testKickbackDoesNotCompleteAcrossALossOfMotionSamples() throws {
        var trace = try ArmPathFixture(sign: 1, hz: 40, exercise: .tricepsKickback)
        trace.feed(position: 0, speed: 0)
        for step in 1...40 {
            trace.feed(position: Double(step) / 40, speed: trace.arc)
        }
        trace.time += 0.45
        for step in (0..<40).reversed() {
            trace.feed(position: Double(step) / 40, speed: -trace.arc)
        }
        XCTAssertEqual(trace.reps, 0)
        trace.curvedRep(duration: 2.65, tilt: 0.70)
        XCTAssertEqual(trace.reps, 1)
    }

    func testTenContinuousLateralRaisesAndKickbacksAcrossRatesAndWrists() throws {
        for exercise in [Exercise.lateralRaise, .tricepsKickback] {
            for sign in [-1.0, 1.0] {
                for hz in [25.0, 40.0, 50.0] {
                    var trace = try ArmPathFixture(sign: sign, hz: hz, exercise: exercise)
                    trace.feed(position: 0, speed: 0)
                    for index in 0..<10 {
                        trace.rep(duration: [1.65, 2.10, 3.0][index % 3], peak: 0.97, wristTurn: 0.18)
                    }
                    XCTAssertEqual(trace.reps, 10, "\(exercise.name), wrist \(sign), \(hz) Hz")
                }
            }
        }
    }

    func testFrontRaiseRejectsUnrelatedGyroAxisAndWrongSign() throws {
        var trace = try ArmPathFixture(sign: 1, hz: 40)
        trace.feed(position: 0, speed: 0)
        trace.rep(duration: 1.8, peak: 1, gyroAxis: .init(1, 0, 0))
        trace.rep(duration: 1.8, peak: 1, gyroAxis: .init(0, 0, -1))
        XCTAssertEqual(trace.reps, 0)
        trace.rep(duration: 1.8, peak: 1, wristTurn: 0.25)
        XCTAssertEqual(trace.reps, 1)
    }

    func testTenContinuousFrontRaisesCountWithoutPausingAtEitherEnd() throws {
        for sign in [-1.0, 1.0] {
            for hz in [25.0, 40.0, 50.0] {
                var trace = try ArmPathFixture(sign: sign, hz: hz)
                trace.feed(position: 0, speed: 0)
                for index in 0..<10 {
                    trace.rep(duration: [1.50, 1.85, 2.45][index % 3], peak: 0.91, wristTurn: 0.39)
                }
                XCTAssertEqual(trace.reps, 10, "Wrist \(sign), rate \(hz) Hz")
            }
        }
    }

    func testFrontRaiseRejectsAJumpInSignalAndPartialRaises() throws {
        var trace = try ArmPathFixture(sign: 1, hz: 40)
        trace.feed(position: 0, speed: 0)
        trace.rep(duration: 1.8, peak: 0.55)
        trace.feed(position: 1, speed: 6.5)
        trace.feed(position: 0, speed: 0)
        XCTAssertEqual(trace.reps, 0)
        trace.rep(duration: 1.75, peak: 1, wristTurn: 0.2)
        XCTAssertEqual(trace.reps, 1)
    }

    func testFrontRaiseDiscardsInterruptedCycleAndRecovers() throws {
        var trace = try ArmPathFixture(sign: 1, hz: 40)
        trace.feed(position: 0, speed: 0)
        for step in 1...40 {
            trace.feed(position: Double(step) / 40, speed: .pi / 2)
        }
        trace.time += 0.42
        for step in (0..<40).reversed() {
            trace.feed(position: Double(step) / 40, speed: -.pi / 2)
        }
        XCTAssertEqual(trace.reps, 0)
        trace.rep(duration: 1.8, peak: 0.88)
        XCTAssertEqual(trace.reps, 1)
    }

    func testSingleUncorroboratedGravityJumpCannotTurnPartialArcIntoRep() throws {
        let cases: [(Exercise, Double)] = [(.lateralRaise, 0.81), (.frontRaise, 0.67), (.tricepsKickback, 0.76)]
        for (exercise, peak) in cases {
            for hz in [25.0, 40.0, 50.0] {
                var trace = try ArmPathFixture(sign: 1, hz: hz, exercise: exercise)
                trace.feed(position: 0, speed: 0)
                trace.move(from: 0, to: peak)
                for _ in 0..<10 { trace.feed(position: peak, speed: 0) }
                trace.feed(position: 1, speed: 0)
                trace.move(from: peak, to: 0)
                XCTAssertEqual(trace.reps, 0, "\(exercise.name), \(hz) Hz")
                trace.rep(duration: 2.4, peak: 1)
                XCTAssertEqual(trace.reps, 1, "\(exercise.name) should still count the next full rep.")
            }
        }
    }

    func testSingleGravityJumpDoesNotCompleteAnUnfinishedReturn() throws {
        let cases: [(Exercise, Double)] = [(.lateralRaise, 0.25), (.frontRaise, 0.30), (.tricepsKickback, 0.28)]
        for (exercise, position) in cases {
            var trace = try ArmPathFixture(sign: -1, hz: 40, exercise: exercise)
            trace.feed(position: 0, speed: 0)
            trace.move(from: 0, to: 1)
            trace.move(from: 1, to: position)
            for _ in 0..<12 { trace.feed(position: position, speed: 0) }
            trace.feed(position: 0, speed: 0)
            XCTAssertEqual(trace.reps, 0, exercise.name)
            trace.move(from: position, to: 0)
            XCTAssertEqual(trace.reps, 1, exercise.name)
        }
    }

    func testFullContinuousArmRepsAcrossCalibrationRanges() throws {
        let cases: [(Exercise, [Double])] = [
            (.lateralRaise, [52, 83, 106]), (.frontRaise, [48, 82, 113]), (.tricepsKickback, [55, 78, 105])
        ]
        for (exercise, angles) in cases {
            for angle in angles {
                for sign in [-1.0, 1.0] {
                    for hz in [25.0, 50.0] {
                        var trace = try ArmPathFixture(sign: sign, hz: hz, exercise: exercise, calibrationDegrees: angle)
                        trace.feed(position: 0, speed: 0)
                        trace.curvedRep(duration: 2.45, tilt: 0.45)
                        trace.curvedRep(duration: 3.3, tilt: 0.55)
                        XCTAssertEqual(trace.reps, 2, "\(exercise.name), \(angle)°, wrist \(sign), \(hz) Hz")
                    }
                }
            }
        }
    }
}

private struct ArmPathFixture {
    let sign: Double
    let hz: Double
    let arc: Double
    var time = 0.0
    var detector: MovementDetector
    var recording: MotionTrace
    var reps = 0

    init(sign: Double, hz: Double, exercise: Exercise = .frontRaise, calibrationDegrees: Double? = nil) throws {
        self.sign = sign
        self.hz = hz
        let degrees = calibrationDegrees ?? (exercise == .tricepsKickback ? 60 : 90)
        arc = degrees * .pi / 180
        let calibration = try XCTUnwrap(MovementCalibration(
            exercise: exercise, bottom: .init(1, 0, 0), top: .init(cos(arc), sign * sin(arc), 0)
        ))
        detector = calibration.detector()
        recording = .init(exercise: exercise, bottom: .init(1, 0, 0), top: .init(cos(arc), sign * sin(arc), 0))
    }

    mutating func rep(duration: Double, peak: Double, wristTurn: Double = 0, gyroAxis: Vector3? = nil) {
        let steps = Int(duration * hz)
        for step in 1...steps {
            let phase = Double(step) / Double(steps) * 2 * .pi
            let position = peak * (1 - cos(phase)) / 2
            let speed = peak * arc * .pi / duration * sin(phase)
            feed(position: position, speed: speed, tilt: wristTurn * sin(phase / 2), gyroAxis: gyroAxis)
        }
    }

    mutating func move(from start: Double, to end: Double) {
        let steps = Int(hz)
        for step in 1...steps {
            let phase = Double(step) / Double(steps) * .pi
            let position = start + (end - start) * (1 - cos(phase)) / 2
            let speed = (end - start) * arc * .pi / 2 * sin(phase)
            feed(position: position, speed: speed)
        }
    }

    /// Generates a curved gravity path and a gyroscope consistent with its derivative.
    mutating func curvedRep(duration: Double, tilt: Double, peak: Double = 1, impact: Bool = false) {
        let steps = Int(duration * hz)
        let phaseRate = 2 * Double.pi * hz / Double(steps)
        for step in 1...steps {
            let phase = Double(step) * phaseRate / hz
            let angle = peak * arc * (1 - cos(phase)) / 2
            let rate = peak * arc * sin(phase) * phaseRate / 2
            let roll = tilt * pow(sin(phase), 2)
            let rollRate = tilt * sin(2 * phase) * phaseRate
            let gravity = Vector3(cos(roll) * cos(angle), sign * cos(roll) * sin(angle), sin(roll))
            let change = Vector3(
                -sin(roll) * rollRate * cos(angle) - cos(roll) * sin(angle) * rate,
                sign * (-sin(roll) * rollRate * sin(angle) + cos(roll) * cos(angle) * rate),
                cos(roll) * rollRate
            )
            let rotation = Vector3(
                change.y * gravity.z - change.z * gravity.y,
                change.z * gravity.x - change.x * gravity.z,
                change.x * gravity.y - change.y * gravity.x
            )
            let acceleration = impact && step == steps / 3 ? Vector3(1.3, 0, 0) : .zero
            ingest(gravity: gravity, rotation: rotation, acceleration: acceleration)
        }
    }

    mutating func feed(position: Double, speed: Double, tilt: Double = 0, gyroAxis: Vector3? = nil) {
        let angle = position * arc
        let inPlane = sqrt(1 - tilt * tilt)
        let gravity = Vector3(inPlane * cos(angle), sign * inPlane * sin(angle), tilt)
        let rotation = gyroAxis.map { Vector3(speed * $0.x, speed * $0.y, -sign * speed * $0.z) }
            ?? Vector3(speed * tilt, 0, -sign * speed * inPlane)
        ingest(gravity: gravity, rotation: rotation)
    }

    private mutating func ingest(gravity: Vector3, rotation: Vector3, acceleration: Vector3 = .zero) {
        time += 1 / hz
        let sample = MotionSample(time: time, gravity: gravity, acceleration: acceleration, rotation: rotation)
        recording.append(sample)
        if detector.ingest(sample) { reps += 1 }
    }
}
