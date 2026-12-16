import MoveMatchCore
import XCTest

final class CurlDetectorTests: XCTestCase {
    private let arc = Double.pi * 0.6

    func testCountsFullRepetitionsAt25And50HertzInRotatedWatchCoordinates() throws {
        for rate in [25.0, 50.0] {
            var trace = try Trace(rate: rate, rotated: true)
            trace.rep()
            trace.rep()
            trace.rep()
            XCTAssertEqual(trace.count, 3, "Sample rate \(rate)")
        }
    }

    func testRejectsIncompleteMovementsAndRecovers() throws {
        var trace = try Trace()
        trace.hold(0, for: 0.4)
        trace.move(to: 0.58, over: 0.9)
        trace.hold(0.58, for: 0.4)
        trace.move(to: 0, over: 0.9)
        trace.hold(0, for: 0.3)
        trace.move(to: 1, over: 0.9)
        trace.hold(1, for: 0.3)
        trace.move(to: 0.4, over: 0.9)
        trace.hold(0.4, for: 0.3)
        XCTAssertEqual(trace.count, 0)
        trace.move(to: 0, over: 0.6)
        trace.hold(0, for: 0.4)
        XCTAssertEqual(trace.count, 1)
    }

    func testTenContinuousCurlsWithoutBottomHold() throws {
        for rate in [25.0, 50.0] {
            var trace = try Trace(rate: rate, rotated: true)
            trace.hold(0, for: 0.25)
            for _ in 0..<10 {
                trace.move(to: 1, over: 0.90)
                trace.move(to: 0, over: 0.90)
            }
            XCTAssertEqual(trace.count, 10, "Sample rate \(rate)")
        }
    }

    func testCountsThreeCurlsWithWristRotationAcrossWatchOrientations() throws {
        for rate in [25.0, 40.0, 50.0] {
            for rotated in [false, true] {
                var trace = try Trace(rate: rate, rotated: rotated)
                for _ in 0..<3 {
                    trace.curvedRep(tilt: 0.65)
                }
                XCTAssertEqual(trace.count, 3, "\(rate) Hz, rotated: \(rotated)")
            }
        }
    }

    func testCountsCurlWhenTwistCancelsGyroAlongTheCalibrationNormal() throws {
        var trace = try Trace()
        trace.hold(0, for: 0.3)
        trace.curvedRep(tilt: 0.45, cancelNormalRotation: true)
        XCTAssertEqual(trace.count, 1)
    }

    func testCountsCurvedPathsThatPassNearTheCalibrationPlaneNormal() throws {
        var trace = try Trace(rate: 40, rotated: true)
        for _ in 0..<3 {
            trace.curvedRep(tilt: 1.40, rollDuringTransition: true)
        }
        XCTAssertEqual(trace.count, 3)
    }

    func testIgnoresAnIsolatedAccelerationSpikeAndStillCountsTheRep() throws {
        var trace = try Trace()
        trace.hold(0, for: 0.3)
        trace.curvedRep(tilt: 0.26, impact: true)
        XCTAssertEqual(trace.count, 1)
    }

    func testRotationAroundGravityDoesNotConfirmACurl() throws {
        var detector = CurlDetector(calibration: try XCTUnwrap(
            CurlCalibration(bottom: .init(1, 0, 0), top: .init(cos(arc), sin(arc), 0))
        ))
        for tick in 0..<120 {
            let phase = Double(tick) * 2 * .pi / 120
            let angle = arc * (1 - cos(phase)) / 2
            let tilt = 0.4 * sin(phase / 2)
            let gravity = Vector3(cos(tilt) * cos(angle), cos(tilt) * sin(angle), sin(tilt))
            let spin = -4 * sin(phase)
            let rotation = Vector3(spin * gravity.x, spin * gravity.y, spin * gravity.z)
            XCTAssertFalse(detector.ingest(.init(time: Double(tick) / 40, gravity: gravity, rotation: rotation)))
        }
    }

    func testRejectsAnArcWithoutMatchingGyroOnEitherLeg() throws {
        var trace = try Trace()
        for (rise, fall) in [(0.0, 1.0), (1.0, -1.0)] {
            trace.hold(0, for: 0.3)
            trace.move(to: 1, over: 0.9, gyroScale: rise)
            trace.hold(1, for: 0.2)
            trace.move(to: 0, over: 0.9, gyroScale: fall)
            trace.hold(0, for: 0.3)
            XCTAssertEqual(trace.count, 0)
        }
        trace.rep()
        XCTAssertEqual(trace.count, 1)
    }

    func testRejectsOffPlaneAndOppositeDirectionMovements() throws {
        var trace = try Trace()
        trace.hold(0, for: 0.4)
        trace.move(to: -1, over: 0.8)
        trace.move(to: 0, over: 0.8)
        trace.hold(0, for: 0.3)
        trace.move(to: 1, over: 0.8, offPlane: 0.85)
        trace.move(to: 0, over: 0.8, offPlane: 0.85)
        trace.hold(0, for: 0.4)
        XCTAssertEqual(trace.count, 0)
        trace.rep()
        XCTAssertEqual(trace.count, 1)
    }

    func testNoiseAndThresholdBounceDoNotDoubleCount() throws {
        var trace = try Trace()
        trace.noise = 0.045
        trace.hold(0.13, for: 1.4)
        XCTAssertEqual(trace.count, 0)
        trace.hold(0, for: 0.4)
        trace.move(to: 1, over: 0.9)
        for _ in 0..<4 {
            trace.move(to: 0.66, over: 0.2)
            trace.move(to: 0.91, over: 0.2)
        }
        trace.move(to: 0, over: 0.9)
        trace.hold(0, for: 0.6)
        trace.hold(0.17, for: 0.5)
        trace.hold(0, for: 0.6)
        XCTAssertEqual(trace.count, 1)
    }

    func testRejectsFastAndTimedOutCandidates() throws {
        var trace = try Trace()
        trace.hold(0, for: 0.4)
        trace.move(to: 1, over: 0.05)
        trace.hold(1, for: 0.12)
        trace.move(to: 0, over: 0.05)
        trace.hold(0, for: 0.5)
        XCTAssertEqual(trace.count, 0)
        trace.move(to: 1, over: 0.8)
        trace.hold(1, for: 8.2)
        trace.move(to: 0, over: 0.8)
        trace.hold(0, for: 0.5)
        XCTAssertEqual(trace.count, 0)
        trace.rep()
        XCTAssertEqual(trace.count, 1)
    }

    func testTimestampGapDisarmsAnUnfinishedRep() throws {
        var trace = try Trace()
        trace.hold(0, for: 0.4)
        trace.move(to: 1, over: 0.8)
        trace.hold(1, for: 0.2)
        trace.time += 0.5
        trace.move(to: 0, over: 0.8)
        trace.hold(0, for: 0.5)
        XCTAssertEqual(trace.count, 0)
        trace.rep()
        XCTAssertEqual(trace.count, 1)
    }

    func testRepeatedAndOutOfOrderTimestampsAreIgnored() throws {
        var trace = try Trace()
        trace.hold(0, for: 0.4)
        let sample = MotionSample(time: trace.time - 1, gravity: .init(cos(arc), sin(arc), 0))
        for _ in 0..<20 {
            XCTAssertFalse(trace.detector.ingest(sample))
        }
        XCTAssertEqual(trace.detector.phase, .bottom)
        trace.rep()
        XCTAssertEqual(trace.count, 1)
    }

    func testCalibrationRejectsSmallAndAmbiguousArcs() throws {
        let bottom = Vector3(1, 0, 0)
        XCTAssertNil(CurlCalibration(bottom: bottom, top: .init(0.99, 0.05, 0)))
        XCTAssertNil(CurlCalibration(bottom: bottom, top: .init(-1, 0, 0)))
        XCTAssertNil(CurlCalibration(bottom: .zero, top: .init(0, 1, 0)))
        let calibration = try XCTUnwrap(CurlCalibration(bottom: bottom, top: .init(0, 1, 0)))
        XCTAssertEqual(calibration.rangeDegrees, 90, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(calibration.measurement(gravity: .init(0, 1, 0))).progress, 1, accuracy: 0.01)
    }

    func testPoseCaptureRequiresContinuousStillness() {
        var capture = PoseCapture()
        let gravity = Vector3(0, 1, 0)
        for tick in 0..<12 {
            _ = capture.ingest(.init(time: Double(tick) / 25, gravity: gravity))
        }
        XCTAssertEqual(capture.ingest(.init(time: 0.48, gravity: gravity, rotation: .init(0, 0, 1))), .collecting(0))
        for tick in 13..<32 {
            if case .captured = capture.ingest(.init(time: Double(tick) / 25, gravity: gravity)) {
                XCTFail("Captured too early after motion")
            }
        }
        XCTAssertEqual(capture.ingest(.init(time: 1.28, gravity: gravity)), .captured(gravity))
    }
}

private struct Trace {
    private let rate: Double
    private let rotated: Bool
    var detector: CurlDetector
    var count = 0
    var time: TimeInterval = 0
    var noise = 0.0
    private var value = 0.0

    init(rate: Double = 40, rotated: Bool = false) throws {
        self.rate = rate
        self.rotated = rotated
        let bottom = rotated ? Vector3(0, 0, 1) : Vector3(1, 0, 0)
        let top = rotated ? Vector3(0, sin(.pi * 0.6), cos(.pi * 0.6))
                          : Vector3(cos(.pi * 0.6), sin(.pi * 0.6), 0)
        detector = CurlDetector(calibration: try XCTUnwrap(CurlCalibration(bottom: bottom, top: top)))
    }

    mutating func rep() {
        hold(0, for: 0.32)
        move(to: 1, over: 0.9)
        hold(1, for: 0.17)
        move(to: 0, over: 0.9)
        hold(0, for: 0.3)
    }

    mutating func hold(_ target: Double, for duration: TimeInterval) {
        value = target
        move(to: target, over: duration)
    }

    mutating func move(to end: Double, over duration: TimeInterval, offPlane: Double = 0, gyroScale: Double = 1) {
        let steps = max(1, Int((duration * rate).rounded()))
        let velocity = (end - value) * .pi * 0.6 * gyroScale / (Double(steps) / rate)
        let rotation = rotated ? Vector3(velocity, 0, 0) : Vector3(0, 0, -velocity)
        for step in 1...steps {
            time += 1 / rate
            let progress = value + (end - value) * Double(step) / Double(steps)
            let angle = (progress + noise * sin(time * 154)) * .pi * 0.6
            let gravity = rotated ? Vector3(offPlane, sin(angle), cos(angle))
                                  : Vector3(cos(angle), sin(angle), offPlane)
            if detector.ingest(.init(time: time, gravity: gravity, rotation: rotation)) { count += 1 }
        }
        value = end
    }

    /// Smooth gravity trajectory with the gyroscope derived from the same
    /// physical rotation. Spin about gravity can change gyro axes independently.
    mutating func curvedRep(tilt: Double, cancelNormalRotation: Bool = false, impact: Bool = false,
                            rollDuringTransition: Bool = false) {
        let duration = 3.2
        let steps = Int(duration * rate)
        let phaseRate = 2 * Double.pi * rate / Double(steps)
        let range = 0.94 * Double.pi * 0.6
        for tick in 0..<steps {
            let phase = Double(tick) * phaseRate / rate
            let angle = range * (1 - cos(phase)) / 2
            let angleRate = range * sin(phase) * phaseRate / 2
            let roll = rollDuringTransition ? tilt * pow(sin(phase), 2) : tilt * sin(phase / 2)
            let rollRate = rollDuringTransition ? tilt * sin(2 * phase) * phaseRate : tilt * cos(phase / 2) * phaseRate / 2
            let gravity = Vector3(cos(roll) * cos(angle), cos(roll) * sin(angle), sin(roll))
            let change = Vector3(
                -sin(roll) * rollRate * cos(angle) - cos(roll) * sin(angle) * angleRate,
                -sin(roll) * rollRate * sin(angle) + cos(roll) * cos(angle) * angleRate,
                cos(roll) * rollRate
            )
            let spin = cancelNormalRotation && gravity.z >= 0.28
                ? (gravity.x * change.y - gravity.y * change.x) / gravity.z : 0
            let rotation = Vector3(
                gravity.z * change.y - gravity.y * change.z + spin * gravity.x,
                gravity.x * change.z - gravity.z * change.x + spin * gravity.y,
                gravity.y * change.x - gravity.x * change.y + spin * gravity.z
            )
            let acceleration = impact && tick == steps / 3 ? Vector3(1.4, 0, 0) : .zero
            time += 1 / rate
            let sample = MotionSample(time: time, gravity: orient(gravity), acceleration: acceleration,
                                      rotation: orient(rotation))
            if detector.ingest(sample) { count += 1 }
        }
    }

    private func orient(_ vector: Vector3) -> Vector3 {
        rotated ? .init(-vector.z, vector.y, vector.x) : vector
    }
}
