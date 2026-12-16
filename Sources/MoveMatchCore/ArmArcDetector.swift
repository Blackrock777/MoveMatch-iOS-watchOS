import Foundation

public enum ArmArcStyle: Sendable {
    case lateralRaise, frontRaise, tricepsKickback

    fileprivate var settings: Settings {
        switch self {
        case .lateralRaise:
            .init(calibration: 45...112, offPlane: 0.42, crest: 0.84, minimumDuration: 0.75)
        case .frontRaise:
            .init(calibration: 42...120, offPlane: 0.56, crest: 0.72, minimumDuration: 0.31)
        case .tricepsKickback:
            .init(calibration: 50...115, offPlane: 0.39, crest: 0.79, minimumDuration: 0.70)
        }
    }

    fileprivate struct Settings: Sendable {
        let calibration: ClosedRange<Double>
        let offPlane: Double
        let crest: Double
        let minimumDuration: TimeInterval
    }
}

public struct ArmArcCalibration: Sendable {
    private let bottom: Vector3
    private let tangent: Vector3
    private let normal: Vector3
    fileprivate let arc: Double
    fileprivate let settings: ArmArcStyle.Settings
    var crestThreshold: Double { settings.crest }
    var offPlaneThreshold: Double { settings.offPlane }

    public init?(bottom: Vector3, raised: Vector3, style: ArmArcStyle = .lateralRaise) {
        guard let bottom = bottom.unit, let raised = raised.unit,
              let normal = bottom.cross(raised).unit else { return nil }
        let angle = acos(min(1, max(-1, bottom.dot(raised))))
        let settings = style.settings
        guard settings.calibration.contains(angle * 180 / .pi) else { return nil }
        self.bottom = bottom
        self.normal = normal
        self.tangent = normal.cross(bottom)
        self.settings = settings
        self.arc = angle
    }

    func measure(_ sample: MotionSample) -> (progress: Double, offPlane: Double, velocity: Double)? {
        guard let gravity = sample.gravity.unit else { return nil }
        let angle = atan2(gravity.dot(tangent), gravity.dot(bottom))
        // In wrist coordinates gravity rotates opposite the device's gyroscope.
        return (angle / arc, abs(gravity.dot(normal)), -sample.rotation.dot(normal))
    }
}

/// Counts a continuous arm arc with signed rotation on the way out and back.
public struct ArmArcDetector: Sendable {
    public enum Phase: String, Sendable {
        case seekingBottom, atBottom, lifting, crest, lowering
    }

    private let calibration: ArmArcCalibration
    public var topThreshold: Double { calibration.settings.crest }
    public private(set) var progress: Double?
    public private(set) var phase: Phase = .seekingBottom

    private var previousTime: TimeInterval?
    private var leftBottomAt: TimeInterval?
    private var leftCrestAt: TimeInterval?
    private var outwardRotation = 0.0
    private var returnRotation = 0.0

    public init(calibration: ArmArcCalibration) {
        self.calibration = calibration
    }

    public mutating func ingest(_ sample: MotionSample) -> Bool {
        guard sample.time.isFinite else { return false }
        let delta = sample.time - (previousTime ?? sample.time)
        if previousTime != nil, delta <= 0 { return false }
        previousTime = sample.time
        if delta > 0.25 { resetCandidate() }

        guard let reading = calibration.measure(sample),
              (-0.35...1.40).contains(reading.progress), reading.offPlane < calibration.settings.offPlane,
              sample.rotation.length < 4.5, sample.acceleration.length < 0.9 else {
            resetCandidate()
            return false
        }

        let alpha = 1 - exp(-delta / 0.065)
        let position = progress.map { $0 + alpha * (reading.progress - $0) } ?? reading.progress
        progress = position
        if let leftBottomAt, sample.time - leftBottomAt > 8 {
            resetCandidate()
            return false
        }

        let atBottom = position <= 0.19

        switch phase {
        case .seekingBottom:
            if atBottom { phase = .atBottom }
        case .atBottom:
            if position >= 0.26 {
                leftBottomAt = sample.time
                phase = .lifting
            }
        case .lifting:
            if atBottom {
                resetCandidate()
                phase = .atBottom
            } else {
                outwardRotation = max(0, outwardRotation + reading.velocity * delta)
                if position >= topThreshold, outwardRotation >= calibration.arc * 0.32 {
                    phase = .crest
                }
            }
        case .crest:
            returnRotation = max(0, returnRotation - reading.velocity * delta)
            if position <= topThreshold - 0.10 {
                leftCrestAt = sample.time
                phase = .lowering
            }
        case .lowering:
            returnRotation = max(0, returnRotation - reading.velocity * delta)
            if atBottom, let leftBottomAt, let leftCrestAt {
                let counted = sample.time - leftBottomAt >= calibration.settings.minimumDuration
                    && sample.time - leftCrestAt >= 0.25
                    && returnRotation >= calibration.arc * 0.30
                resetCandidate()
                phase = .atBottom
                return counted
            }
        }
        return false
    }

    private mutating func resetCandidate() {
        phase = .seekingBottom
        progress = nil
        leftBottomAt = nil
        leftCrestAt = nil
        outwardRotation = 0
        returnRotation = 0
    }
}
