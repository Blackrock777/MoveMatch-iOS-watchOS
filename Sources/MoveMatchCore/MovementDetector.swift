public enum MovementCalibration: Sendable {
    case curl(CurlCalibration)
    case frontRaise(ArmArcCalibration)
    case armArc(ArmArcCalibration)

    public init?(exercise: Exercise, bottom: Vector3, top: Vector3) {
        switch exercise {
        case .bicepCurl:
            guard let calibration = CurlCalibration(bottom: bottom, top: top) else { return nil }
            self = .curl(calibration)
        case .lateralRaise:
            self.init(style: .lateralRaise, bottom: bottom, top: top)
        case .frontRaise:
            guard let calibration = ArmArcCalibration(bottom: bottom, raised: top, style: .frontRaise) else { return nil }
            self = .frontRaise(calibration)
        case .tricepsKickback:
            self.init(style: .tricepsKickback, bottom: bottom, top: top)
        case .bodyweightSquat, .dumbbellShoulderPress, .singleArmDumbbellRow,
             .gobletSquat, .dumbbellFloorPress, .bentOverRow:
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
        case .frontRaise(let calibration): .frontRaise(.init(calibration: calibration))
        case .armArc(let calibration): .armArc(.init(calibration: calibration))
        }
    }
}

public enum MovementDetector: Sendable {
    public enum Cue: Equatable, Sendable {
        case waitingForSamples, returnToStart, lift, returnToCount, stayInArc
    }

    case curl(CurlDetector)
    case frontRaise(FrontRaiseDetector)
    case armArc(ArmArcDetector)

    public var progress: Double? {
        switch self {
        case .curl(let detector): detector.progress
        case .frontRaise(let detector): detector.progress
        case .armArc(let detector): detector.progress
        }
    }

    public var topThreshold: Double {
        switch self {
        case .curl(let detector): detector.tuning.topThreshold
        case .frontRaise(let detector): detector.topThreshold
        case .armArc(let detector): detector.topThreshold
        }
    }

    public var phaseDescription: String {
        switch self {
        case .curl(let detector): detector.phase.rawValue
        case .frontRaise(let detector): detector.cue.rawValue
        case .armArc(let detector): detector.phase.rawValue
        }
    }

    public var cue: Cue {
        switch self {
        case .curl(let detector):
            switch detector.phase {
            case .seekBottom: .returnToStart
            case .bottom, .rising: .lift
            case .raised, .falling: .returnToCount
            }
        case .frontRaise(let detector):
            switch detector.cue {
            case .waitingForSamples: .waitingForSamples
            case .returnToStart: .returnToStart
            case .liftForward: .lift
            case .lowerArm: .returnToCount
            case .stayInArc: .stayInArc
            }
        case .armArc(let detector):
            switch detector.phase {
            case .seekingBottom: .returnToStart
            case .atBottom, .lifting: .lift
            case .crest, .lowering: .returnToCount
            }
        }
    }

    public mutating func ingest(_ sample: MotionSample) -> Bool {
        switch self {
        case .curl(var detector):
            let counted = detector.ingest(sample)
            self = .curl(detector)
            return counted
        case .frontRaise(var detector):
            let counted = detector.ingest(sample)
            self = .frontRaise(detector)
            return counted
        case .armArc(var detector):
            let counted = detector.ingest(sample)
            self = .armArc(detector)
            return counted
        }
    }
}
