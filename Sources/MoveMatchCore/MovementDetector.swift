public enum MovementCalibration: Sendable {
    case curl(CurlCalibration)
    case armArc(ArmArcCalibration)

    public init?(exercise: Exercise, bottom: Vector3, top: Vector3) {
        switch exercise {
        case .bicepCurl:
            guard let calibration = CurlCalibration(bottom: bottom, top: top) else { return nil }
            self = .curl(calibration)
        case .lateralRaise:
            self.init(style: .lateralRaise, bottom: bottom, top: top)
        case .frontRaise:
            self.init(style: .frontRaise, bottom: bottom, top: top)
        case .tricepsKickback:
            self.init(style: .tricepsKickback, bottom: bottom, top: top)
        case .bodyweightSquat:
            return nil
        }
    }

    private init?(style: ArmArcStyle, bottom: Vector3, top: Vector3) {
        guard let calibration = ArmArcCalibration(bottom: bottom, raised: top, style: style) else { return nil }
        self = .armArc(calibration)
    }

    public func detector(curlTuning: CurlTuning = .init()) -> MovementDetector {
        switch self {
        case .curl(let calibration): .curl(.init(calibration: calibration, tuning: curlTuning))
        case .armArc(let calibration): .armArc(.init(calibration: calibration))
        }
    }
}

public enum MovementDetector: Sendable {
    case curl(CurlDetector)
    case armArc(ArmArcDetector)

    public var progress: Double? {
        switch self {
        case .curl(let detector): detector.progress
        case .armArc(let detector): detector.progress
        }
    }

    public var topThreshold: Double {
        switch self {
        case .curl(let detector): detector.tuning.topThreshold
        case .armArc(let detector): detector.topThreshold
        }
    }

    public var phaseDescription: String {
        switch self {
        case .curl(let detector): detector.phase.rawValue
        case .armArc(let detector): detector.phase.rawValue
        }
    }

    public mutating func ingest(_ sample: MotionSample) -> Bool {
        switch self {
        case .curl(var detector):
            let counted = detector.ingest(sample)
            self = .curl(detector)
            return counted
        case .armArc(var detector):
            let counted = detector.ingest(sample)
            self = .armArc(detector)
            return counted
        }
    }
}
