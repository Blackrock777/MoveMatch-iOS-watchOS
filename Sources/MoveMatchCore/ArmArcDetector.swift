import Foundation

public enum ArmArcStyle: Sendable {
    case lateralRaise, frontRaise, tricepsKickback

    fileprivate var settings: Settings {
        switch self {
        case .lateralRaise:
            .init(calibration: 45...112, startDistance: 0.20, crest: 0.84,
                  crestDistance: 0.24, minimumDuration: 0.75, minimumReturn: 0.25)
        case .frontRaise:
            .init(calibration: 42...120, startDistance: 0.24, crest: 0.72,
                  crestDistance: 0.34, minimumDuration: 0.31, minimumReturn: 0.19)
        case .tricepsKickback:
            .init(calibration: 50...115, startDistance: 0.22, crest: 0.79,
                  crestDistance: 0.30, minimumDuration: 0.70, minimumReturn: 0.22)
        }
    }

    fileprivate struct Settings: Sendable {
        let calibration: ClosedRange<Double>
        let startDistance: Double
        let crest: Double
        let crestDistance: Double
        let minimumDuration: TimeInterval
        let minimumReturn: TimeInterval
    }
}

public struct ArmArcCalibration: Sendable {
    let poses: CalibratedPoseArc
    fileprivate let settings: ArmArcStyle.Settings
    var crestThreshold: Double { settings.crest }
    var crestDistance: Double { min(settings.crestDistance, 32 / poses.degrees) }

    public init?(bottom: Vector3, raised: Vector3, style: ArmArcStyle = .lateralRaise) {
        let settings = style.settings
        guard let poses = CalibratedPoseArc(start: bottom, end: raised, degrees: settings.calibration) else { return nil }
        self.poses = poses
        self.settings = settings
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
    private var lastUsableTime: TimeInterval?
    private var filteredPoses: CalibratedPoseArc.Reading?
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
        let gap = sample.time - (lastUsableTime ?? sample.time)
        if gap > 0.20 { resetCandidate() }

        guard sample.rotation.length < 4.5, sample.acceleration.length < 0.9,
              let reading = calibration.poses.measure(sample), reading.follows(filteredPoses, after: gap) else {
            return false
        }

        let alpha = 1 - exp(-gap / 0.065)
        let filtered = reading.smoothed(from: filteredPoses, alpha: alpha)
        filteredPoses = filtered
        lastUsableTime = sample.time
        progress = filtered.progress
        if let leftBottomAt, sample.time - leftBottomAt > 8 {
            resetCandidate()
            return false
        }

        let bottom = calibration.settings.startDistance
        let atBottom = filtered.startDistance <= bottom
        let atCrest = filtered.progress >= topThreshold && filtered.endDistance <= calibration.crestDistance
        let rotation = reading.velocity * min(delta, 0.05)

        switch phase {
        case .seekingBottom:
            if atBottom { phase = .atBottom }
        case .atBottom:
            if filtered.startDistance >= bottom + 0.07 {
                leftBottomAt = sample.time
                outwardRotation = max(0, rotation)
                phase = .lifting
            }
        case .lifting:
            if atBottom {
                resetCandidate()
                phase = .atBottom
            } else {
                outwardRotation = max(0, outwardRotation + rotation)
                if atCrest, outwardRotation >= 0.32 {
                    phase = .crest
                }
            }
        case .crest:
            returnRotation = max(0, returnRotation - rotation)
            if filtered.progress <= topThreshold - 0.10 || filtered.endDistance >= calibration.crestDistance + 0.10 {
                leftCrestAt = sample.time
                phase = .lowering
            }
        case .lowering:
            returnRotation = max(0, returnRotation - rotation)
            if atBottom, let leftBottomAt, let leftCrestAt {
                let counted = sample.time - leftBottomAt >= calibration.settings.minimumDuration
                    && sample.time - leftCrestAt >= calibration.settings.minimumReturn
                    && returnRotation >= 0.30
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
        filteredPoses = nil
        lastUsableTime = nil
        leftBottomAt = nil
        leftCrestAt = nil
        outwardRotation = 0
        returnRotation = 0
    }
}
