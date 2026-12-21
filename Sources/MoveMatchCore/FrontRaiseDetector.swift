import Foundation

/// A front raise can reverse smoothly at both ends. Count a full traversal of
/// the calibrated arc without requiring a hold or a fixed Watch axis.
public struct FrontRaiseDetector: Sendable {
    public enum Cue: String, Sendable {
        case waitingForSamples, returnToStart, liftForward, lowerArm, stayInArc
    }

    private struct Rise: Sendable {
        let start: TimeInterval
        var rotation: Double = 0
    }

    private struct Descent: Sendable {
        let start: TimeInterval
        var rotation: Double = 0
    }

    private enum Phase: Sendable {
        case seekingStart, ready, raising(Rise), returning(Descent)
    }

    private let calibration: ArmArcCalibration
    public var topThreshold: Double { calibration.crestThreshold }
    public private(set) var progress: Double?
    public private(set) var cue = Cue.waitingForSamples

    private var phase = Phase.seekingStart
    private var previousTime: TimeInterval?
    private var lastUsableTime: TimeInterval?
    private var filteredPoses: CalibratedPoseArc.Reading?

    private static let startZone = 0.24
    private static let departure = 0.33

    init(calibration: ArmArcCalibration) {
        self.calibration = calibration
    }

    public mutating func ingest(_ sample: MotionSample) -> Bool {
        guard sample.time.isFinite else { return false }
        let delta = sample.time - (previousTime ?? sample.time)
        if previousTime != nil, delta <= 0 { return false }
        previousTime = sample.time

        let gap = sample.time - (lastUsableTime ?? sample.time)
        if gap > 0.20 { reset() }
        guard sample.rotation.length < 5.2, sample.acceleration.length < 1.1,
              let reading = calibration.poses.measure(sample), reading.follows(filteredPoses, after: gap) else {
            cue = .stayInArc
            return false
        }

        let alpha = 1 - exp(-gap / 0.045)
        let filtered = reading.smoothed(from: filteredPoses, alpha: alpha)
        let atStart = filtered.startDistance <= Self.startZone
        let atTop = filtered.progress >= topThreshold && filtered.endDistance <= calibration.crestDistance
        filteredPoses = filtered
        lastUsableTime = sample.time
        progress = filtered.progress

        let rotation = reading.velocity * calibration.poses.range * min(delta, 0.05)
        switch phase {
        case .seekingStart:
            if atStart { phase = .ready }
        case .ready:
            if filtered.startDistance >= Self.departure {
                phase = .raising(.init(start: sample.time, rotation: rotation))
            }
        case .raising(var rise):
            if atStart {
                phase = .ready
            } else if sample.time - rise.start > 8 {
                phase = .seekingStart
            } else {
                rise.rotation = max(0, rise.rotation + rotation)
                if atTop, sample.time - rise.start >= 0.12, rise.rotation >= 0.16 {
                    phase = .returning(.init(start: sample.time))
                } else {
                    phase = .raising(rise)
                }
            }
        case .returning(var lowering):
            if sample.time - lowering.start > 8 {
                phase = atStart ? .ready : .seekingStart
            } else {
                lowering.rotation = max(0, lowering.rotation - rotation)
                if atStart {
                    phase = .ready
                    cue = .liftForward
                    return sample.time - lowering.start >= 0.19 && lowering.rotation >= 0.20
                }
                phase = .returning(lowering)
            }
        }
        switch phase {
        case .seekingStart: cue = .returnToStart
        case .ready, .raising: cue = .liftForward
        case .returning: cue = .lowerArm
        }
        return false
    }

    private mutating func reset() {
        phase = .seekingStart
        progress = nil
        filteredPoses = nil
        lastUsableTime = nil
    }
}
