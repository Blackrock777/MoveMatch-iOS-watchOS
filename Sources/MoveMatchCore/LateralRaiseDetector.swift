import Foundation

public struct LateralRaiseCalibration: Sendable {
    private let bottom: Vector3
    private let lateral: Vector3
    private let normal: Vector3
    fileprivate let arc: Double

    public init?(bottom: Vector3, raised: Vector3) {
        guard let bottom = bottom.unit, let raised = raised.unit,
              let normal = bottom.cross(raised).unit else { return nil }
        let angle = acos(min(1, max(-1, bottom.dot(raised))))
        guard (45...112).contains(angle * 180 / .pi) else { return nil }
        self.bottom = bottom
        self.normal = normal
        self.lateral = normal.cross(bottom)
        self.arc = angle
    }

    fileprivate func measure(_ sample: MotionSample) -> (progress: Double, offPlane: Double, velocity: Double)? {
        guard let gravity = sample.gravity.unit else { return nil }
        let angle = atan2(gravity.dot(lateral), gravity.dot(bottom))
        // In wrist coordinates gravity rotates opposite the device's gyroscope.
        return (angle / arc, abs(gravity.dot(normal)), -sample.rotation.dot(normal))
    }
}

/// A controlled sideways raise needs a stable crest and matching gyro travel in both directions.
public struct LateralRaiseDetector: Sendable {
    public enum Phase: String, Sendable {
        case seekingBottom, atBottom, lifting, crest, lowering
    }

    private let calibration: LateralRaiseCalibration
    public private(set) var progress: Double?
    public private(set) var phase: Phase = .seekingBottom

    private var previousTime: TimeInterval?
    private var bottomSince: TimeInterval?
    private var crestSince: TimeInterval?
    private var leftBottomAt: TimeInterval?
    private var leftCrestAt: TimeInterval?
    private var outwardRotation = 0.0
    private var returnRotation = 0.0

    public init(calibration: LateralRaiseCalibration) {
        self.calibration = calibration
    }

    public mutating func ingest(_ sample: MotionSample) -> Bool {
        guard sample.time.isFinite else { return false }
        let delta = sample.time - (previousTime ?? sample.time)
        if previousTime != nil, delta <= 0 { return false }
        previousTime = sample.time
        if delta > 0.25 { resetCandidate() }

        guard let reading = calibration.measure(sample),
              (-0.35...1.40).contains(reading.progress), reading.offPlane < 0.42,
              sample.rotation.length < 4.5, sample.acceleration.length < 0.9 else {
            resetCandidate()
            return false
        }

        let alpha = 1 - exp(-delta / 0.10)
        let position = progress.map { $0 + alpha * (reading.progress - $0) } ?? reading.progress
        progress = position
        if let leftBottomAt, sample.time - leftBottomAt > 8 {
            resetCandidate()
            return false
        }

        if position <= 0.16 && abs(reading.velocity) < 0.9 {
            if bottomSince == nil { bottomSince = sample.time }
        } else {
            bottomSince = nil
        }
        let atBottom = bottomSince.map { sample.time - $0 >= 0.12 } ?? false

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
            } else {
                outwardRotation = max(0, outwardRotation + reading.velocity * delta)
                if position >= 0.80, abs(reading.velocity) <= 1.25, outwardRotation >= calibration.arc * 0.32 {
                    if crestSince == nil { crestSince = sample.time }
                    if let crestSince, sample.time - crestSince >= 0.12 { phase = .crest }
                } else {
                    crestSince = nil
                }
            }
        case .crest:
            if position <= 0.70 {
                leftCrestAt = sample.time
                phase = .lowering
            }
        case .lowering:
            returnRotation = max(0, returnRotation - reading.velocity * delta)
            if atBottom, let leftBottomAt, let leftCrestAt {
                let counted = sample.time - leftBottomAt >= 1.05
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
        bottomSince = nil
        crestSince = nil
        leftBottomAt = nil
        leftCrestAt = nil
        outwardRotation = 0
        returnRotation = 0
    }
}
