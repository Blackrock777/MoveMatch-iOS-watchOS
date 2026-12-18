import MoveMatchCore
import XCTest

final class LateralRaiseTests: XCTestCase {
    func testCountsControlledRaisesOnEitherSide() throws {
        for direction in [-1.0, 1.0] {
            var trace = try Trace(direction: direction)
            trace.rep()
            trace.rep()
            XCTAssertEqual(trace.count, 2)
        }
    }

    func testRejectsHalfRaisesAndAbruptReversals() throws {
        var trace = try Trace()
        trace.advance(to: 0, over: 0.3)
        trace.advance(to: 0.55, over: 0.9)
        trace.advance(to: 0, over: 0.9)
        trace.advance(to: 0, over: 0.4)
        XCTAssertEqual(trace.count, 0)
        trace.advance(to: 0.84, over: 0.8)
        trace.advance(to: 0, over: 0.8)
        trace.advance(to: 0, over: 0.4)
        XCTAssertEqual(trace.count, 0)
        trace.rep()
        XCTAssertEqual(trace.count, 1)
    }

    func testRejectsUncorroboratedGravityAndOffPlaneMovement() throws {
        var trace = try Trace()
        trace.rep(useGyro: false)
        trace.rep(offPlane: 0.8)
        XCTAssertEqual(trace.count, 0)
        trace.rep()
        XCTAssertEqual(trace.count, 1)
    }

    func testCalibrationExpectsASidewaysRaiseArc() {
        let bottom = Vector3(1, 0, 0)
        XCTAssertNil(ArmArcCalibration(bottom: bottom, raised: .init(0.94, 0.34, 0)))
        XCTAssertNil(ArmArcCalibration(bottom: bottom, raised: .init(-0.9, 0.44, 0)))
        XCTAssertNotNil(ArmArcCalibration(bottom: bottom, raised: .init(0, -1, 0)))
        XCTAssertNotNil(MovementCalibration(exercise: .bicepCurl, bottom: bottom, top: .init(-0.9, 0.44, 0)))
    }

    func testNewExerciseRequiresCalibrationAndOmitsUnstartedSetWhenFinishing() throws {
        var run = WorkoutRun(startedAt: .now, uptime: 0, blocks: [
            .init(exercise: .bicepCurl, reps: 1, restSeconds: 0),
            .init(exercise: .lateralRaise, reps: 1)
        ], routineName: "Upper Body")
        XCTAssertTrue(run.recordRep(at: 2))
        XCTAssertTrue(run.finishSet(at: 2))
        run.beginNextSet()
        XCTAssertEqual(run.exercise, .lateralRaise)
        XCTAssertEqual(run.phase, .preparing)
        XCTAssertFalse(run.recordRep(at: 3))
        var endedEarly = run
        endedEarly.finish(at: .now, uptime: 4)
        XCTAssertEqual(endedEarly.complete(averageHeartRate: nil, activeEnergy: nil)?.exercises, [.bicepCurl])
        run.finishCalibration()
        XCTAssertTrue(run.recordRep(at: 5))
        run.finish(at: .now, uptime: 6)
        let result = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: nil))
        XCTAssertEqual(result.exercises, [.bicepCurl, .lateralRaise])
        XCTAssertEqual(result.routineName, "Upper Body")
        XCTAssertEqual(result.completion, .goalReached)
    }
}

private struct Trace {
    private let arc = Double.pi * 0.47
    let direction: Double
    var time: TimeInterval = 0
    var progress = 0.0
    var detector: MovementDetector
    var count = 0

    init(direction: Double = 1) throws {
        self.direction = direction
        let calibration = try XCTUnwrap(MovementCalibration(
            exercise: .lateralRaise, bottom: .init(1, 0, 0),
            top: .init(cos(arc), direction * sin(arc), 0)
        ))
        detector = calibration.detector()
    }

    mutating func rep(useGyro: Bool = true, offPlane: Double = 0) {
        advance(to: 0, over: 0.36)
        advance(to: 1, over: 1, useGyro: useGyro, offPlane: offPlane)
        advance(to: 1, over: 0.3, useGyro: useGyro, offPlane: offPlane)
        advance(to: 0, over: 1, useGyro: useGyro, offPlane: offPlane)
        advance(to: 0, over: 0.4)
    }

    mutating func advance(to next: Double, over seconds: Double, useGyro: Bool = true, offPlane: Double = 0) {
        let steps = Int((seconds * 40).rounded())
        let rate = useGyro ? -(next - progress) / seconds * arc * direction : 0
        for step in 1...steps {
            time += seconds / Double(steps)
            let angle = (progress + (next - progress) * Double(step) / Double(steps)) * arc
            if detector.ingest(.init(time: time, gravity: .init(cos(angle), direction * sin(angle), offPlane),
                                     rotation: .init(0, 0, rate))) { count += 1 }
        }
        progress = next
    }
}
