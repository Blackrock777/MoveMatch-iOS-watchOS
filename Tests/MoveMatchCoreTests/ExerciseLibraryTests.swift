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
        run.beginNextSet()
        XCTAssertEqual(run.phase, .lifting)
        XCTAssertFalse(run.recordRep(at: 2))
        XCTAssertEqual(run.reps, 0)
        XCTAssertTrue(run.adjustReps(by: 1, at: 2))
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
    func testTenContinuousFrontRaisesCountWithoutPausingAtEitherEnd() throws {
        for sign in [-1.0, 1.0] {
            for hz in [25.0, 40.0, 50.0] {
                var trace = try FrontRaiseTrace(sign: sign, hz: hz)
                trace.feed(position: 0, speed: 0)
                for index in 0..<10 {
                    trace.rep(duration: [1.50, 1.85, 2.45][index % 3], peak: 0.91, wristTurn: 0.39)
                }
                XCTAssertEqual(trace.reps, 10, "Wrist \(sign), rate \(hz) Hz")
            }
        }
    }

    func testFrontRaiseRejectsAJumpInSignalAndPartialRaises() throws {
        var trace = try FrontRaiseTrace(sign: 1, hz: 40)
        trace.feed(position: 0, speed: 0)
        trace.rep(duration: 1.8, peak: 0.55)
        trace.feed(position: 1, speed: 6.5)
        trace.feed(position: 0, speed: 0)
        XCTAssertEqual(trace.reps, 0)
        trace.rep(duration: 1.75, peak: 1, wristTurn: 0.2)
        XCTAssertEqual(trace.reps, 1)
    }

    func testFrontRaiseDiscardsInterruptedCycleAndRecovers() throws {
        var trace = try FrontRaiseTrace(sign: 1, hz: 40)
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
}

private struct FrontRaiseTrace {
    let sign: Double
    let hz: Double
    var time = 0.0
    var detector: MovementDetector
    var reps = 0

    init(sign: Double, hz: Double) throws {
        self.sign = sign
        self.hz = hz
        let calibration = try XCTUnwrap(MovementCalibration(
            exercise: .frontRaise, bottom: .init(1, 0, 0), top: .init(0, sign, 0)
        ))
        detector = calibration.detector()
    }

    mutating func rep(duration: Double, peak: Double, wristTurn: Double = 0) {
        let steps = Int(duration * hz)
        for step in 1...steps {
            let phase = Double(step) / Double(steps) * 2 * .pi
            let position = peak * (1 - cos(phase)) / 2
            let speed = peak * .pi * .pi / (2 * duration) * sin(phase)
            feed(position: position, speed: speed, tilt: wristTurn * sin(phase / 2))
        }
    }

    mutating func feed(position: Double, speed: Double, tilt: Double = 0) {
        time += 1 / hz
        let angle = position * .pi / 2
        let inPlane = sqrt(1 - tilt * tilt)
        let gravity = Vector3(inPlane * cos(angle), sign * inPlane * sin(angle), tilt)
        let rotation = Vector3(speed * tilt, 0, -sign * speed * inPlane)
        if detector.ingest(.init(time: time, gravity: gravity, rotation: rotation)) { reps += 1 }
    }
}
