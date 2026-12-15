public enum MovementCalibration: Sendable {
    case curl(CurlCalibration)
    case lateralRaise(LateralRaiseCalibration)

    public init?(exercise: Exercise, bottom: Vector3, top: Vector3) {
        switch exercise {
        case .bicepCurl:
            guard let calibration = CurlCalibration(bottom: bottom, top: top) else { return nil }
            self = .curl(calibration)
        case .lateralRaise:
            guard let calibration = LateralRaiseCalibration(bottom: bottom, raised: top) else { return nil }
            self = .lateralRaise(calibration)
        }
    }

    public func detector(curlTuning: CurlTuning = .init()) -> MovementDetector {
        switch self {
        case .curl(let calibration): .curl(.init(calibration: calibration, tuning: curlTuning))
        case .lateralRaise(let calibration): .lateralRaise(.init(calibration: calibration))
        }
    }
}

public enum MovementDetector: Sendable {
    case curl(CurlDetector)
    case lateralRaise(LateralRaiseDetector)

    public var progress: Double? {
        switch self {
        case .curl(let detector): detector.progress
        case .lateralRaise(let detector): detector.progress
        }
    }

    public var phaseDescription: String {
        switch self {
        case .curl(let detector): detector.phase.rawValue
        case .lateralRaise(let detector): detector.phase.rawValue
        }
    }

    public mutating func ingest(_ sample: MotionSample) -> Bool {
        switch self {
        case .curl(var detector):
            let counted = detector.ingest(sample)
            self = .curl(detector)
            return counted
        case .lateralRaise(var detector):
            let counted = detector.ingest(sample)
            self = .lateralRaise(detector)
            return counted
        }
    }
}
