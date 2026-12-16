import Foundation

public struct Vector3: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let z: Double
    public static let zero = Self(0, 0, 0)

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    public var length: Double { sqrt(dot(self)) }

    func dot(_ other: Self) -> Double { x * other.x + y * other.y + z * other.z }
    func cross(_ other: Self) -> Self {
        Self(y * other.z - z * other.y, z * other.x - x * other.z, x * other.y - y * other.x)
    }

    var unit: Self? {
        let magnitude = length
        guard magnitude.isFinite, magnitude > 0.0001 else { return nil }
        return self * (1 / magnitude)
    }

    static func + (left: Self, right: Self) -> Self {
        Self(left.x + right.x, left.y + right.y, left.z + right.z)
    }

    static func * (vector: Self, factor: Double) -> Self {
        Self(vector.x * factor, vector.y * factor, vector.z * factor)
    }
}

public struct MotionSample: Sendable {
    public let time: TimeInterval
    public let gravity: Vector3
    public let acceleration: Vector3
    public let rotation: Vector3
    public let attitude: Vector3

    public init(
        time: TimeInterval, gravity: Vector3, acceleration: Vector3 = .zero,
        rotation: Vector3 = .zero, attitude: Vector3 = .zero
    ) {
        self.time = time
        self.gravity = gravity
        self.acceleration = acceleration
        self.rotation = rotation
        self.attitude = attitude
    }
}

public struct PoseCapture: Sendable {
    public enum Result: Equatable {
        case collecting(Double)
        case captured(Vector3)
    }

    private var start: TimeInterval?
    private var lastTime: TimeInterval?
    private var anchor: Vector3?
    private var sum = Vector3.zero
    public init() {}

    public mutating func ingest(_ sample: MotionSample) -> Result {
        guard sample.time.isFinite, let gravity = sample.gravity.unit,
              sample.acceleration.length < 0.11, sample.rotation.length < 0.24 else {
            self = Self()
            return .collecting(0)
        }

        if let lastTime, sample.time <= lastTime { return .collecting(0) }
        if let lastTime, sample.time - lastTime > 0.25 { self = Self() }
        // Reject slow drift as well as fast movement.
        if let anchor, anchor.dot(gravity) < cos(8 * .pi / 180) { self = Self() }
        if start == nil {
            start = sample.time
            anchor = gravity
        }
        lastTime = sample.time
        sum = sum + gravity
        let progress = (sample.time - (start ?? sample.time)) / 0.75
        if progress >= 1, let pose = sum.unit { return .captured(pose) }
        return .collecting(progress)
    }
}

public struct CurlCalibration: Sendable {
    private let bottom: Vector3
    private let tangent: Vector3
    private let normal: Vector3
    public let rangeDegrees: Double

    public init?(bottom: Vector3, top: Vector3) {
        guard let bottom = bottom.unit, let top = top.unit,
              let normal = bottom.cross(top).unit else { return nil }
        let angle = acos(min(1, max(-1, bottom.dot(top))))
        let degrees = angle * 180 / .pi
        guard (50...165).contains(degrees) else { return nil }
        self.bottom = bottom
        self.normal = normal
        self.tangent = normal.cross(bottom)
        self.rangeDegrees = degrees
    }

    public func measurement(gravity: Vector3) -> (progress: Double, offPlane: Double)? {
        guard let reading = measurement(gravity: gravity, rotation: .zero) else { return nil }
        return (reading.progress, reading.offPlane)
    }

    func measurement(gravity: Vector3, rotation: Vector3) -> (progress: Double, offPlane: Double, velocity: Double)? {
        guard let unit = gravity.unit else { return nil }
        let x = unit.dot(bottom)
        let y = unit.dot(tangent)
        let radiusSquared = x * x + y * y
        guard radiusSquared > 0.001 else { return nil }
        let degrees = atan2(y, x) * 180 / .pi
        // Differentiate the projected gravity angle in the rotating Watch frame.
        // Rotation about gravity cancels out even when the wrist leaves the calibrated plane.
        let change = unit.cross(rotation)
        let velocity = (x * change.dot(tangent) - y * change.dot(bottom)) / radiusSquared
        return (degrees / rangeDegrees, abs(unit.dot(normal)), velocity)
    }
}

public struct CurlTuning: Equatable, Sendable {
    public var bottomThreshold = 0.16
    public var topThreshold = 0.78
    public var hysteresis = 0.09
    public var minimumDuration: TimeInterval = 0.65
    public var maximumDuration: TimeInterval = 8
    public var smoothingTime: TimeInterval = 0.075
    public var maximumOffPlane = 0.64

    public init() {}
}

public struct CurlDetector: Sendable {
    public enum Phase: String, Sendable {
        case seekBottom, bottom, rising, raised, falling
    }

    public let calibration: CurlCalibration
    public let tuning: CurlTuning
    public private(set) var phase: Phase = .seekBottom
    public private(set) var progress: Double?
    private var previousTime: TimeInterval?
    private var lastUsableTime: TimeInterval?
    private var startedAt: TimeInterval?
    private var raisedAt: TimeInterval?
    private var bottomSince: TimeInterval?
    private var lastRepAt: TimeInterval?
    private var riseTravel = 0.0
    private var returnTravel = 0.0

    public init(calibration: CurlCalibration, tuning: CurlTuning = .init()) {
        self.calibration = calibration
        self.tuning = tuning
    }

    /// Returns true only on the confirmed return to the bottom.
    public mutating func ingest(_ sample: MotionSample) -> Bool {
        guard sample.time.isFinite else { return false }
        let delta = sample.time - (previousTime ?? sample.time)
        if previousTime != nil, delta <= 0 { return false }
        previousTime = sample.time
        let gap = sample.time - (lastUsableTime ?? sample.time)
        if gap > 0.20 { disarm() }

        guard let reading = calibration.measurement(gravity: sample.gravity, rotation: sample.rotation),
              reading.offPlane <= tuning.maximumOffPlane,
              reading.progress >= -0.5, reading.progress <= 1.65,
              sample.rotation.length < 6, sample.acceleration.length < 1.2 else {
            // A brief jolt should not discard a full curl. The gap check still
            // breaks the candidate if usable motion does not resume promptly.
            bottomSince = nil
            return false
        }
        lastUsableTime = sample.time

        // A time-based low-pass filter behaves similarly at 25 Hz and 50 Hz.
        let alpha = 1 - exp(-gap / max(0.001, tuning.smoothingTime))
        let filtered = progress.map { $0 + alpha * (reading.progress - $0) } ?? reading.progress
        progress = filtered

        if let startedAt, sample.time - startedAt > tuning.maximumDuration {
            disarm()
            return false
        }

        if filtered <= tuning.bottomThreshold {
            if bottomSince == nil { bottomSince = sample.time }
        } else {
            bottomSince = nil
        }
        let settled = bottomSince.map { sample.time - $0 >= 0.10 } ?? false
        let rotation = reading.velocity * min(delta, 0.05)
        let requiredTravel = calibration.rangeDegrees * .pi / 180 * 0.20

        switch phase {
        case .seekBottom:
            if settled { phase = .bottom }
        case .bottom:
            if filtered >= tuning.bottomThreshold + tuning.hysteresis {
                startedAt = sample.time
                riseTravel = max(0, rotation)
                returnTravel = 0
                phase = .rising
            }
        case .rising:
            riseTravel = max(0, riseTravel + rotation)
            if filtered <= tuning.bottomThreshold {
                startedAt = nil
                phase = .bottom
            } else if filtered >= tuning.topThreshold, riseTravel >= requiredTravel {
                raisedAt = sample.time
                phase = .raised
            }
        case .raised:
            returnTravel = max(0, returnTravel - rotation)
            if filtered <= tuning.topThreshold - tuning.hysteresis { phase = .falling }
        case .falling:
            returnTravel = max(0, returnTravel - rotation)
            if filtered <= tuning.bottomThreshold, let startedAt, let raisedAt {
                let elapsed = sample.time - startedAt
                let enoughTime = elapsed >= tuning.minimumDuration
                    && raisedAt - startedAt >= 0.16 && sample.time - raisedAt >= 0.20
                let cooledDown = lastRepAt.map { sample.time - $0 >= 0.35 } ?? true
                self.startedAt = nil
                self.raisedAt = nil
                phase = .bottom
                if enoughTime && cooledDown && returnTravel >= requiredTravel {
                    lastRepAt = sample.time
                    return true
                }
            } else if filtered >= tuning.topThreshold {
                phase = .raised
            }
        }
        return false
    }

    private mutating func disarm() {
        phase = .seekBottom
        progress = nil
        startedAt = nil
        raisedAt = nil
        bottomSince = nil
        lastUsableTime = nil
    }
}
