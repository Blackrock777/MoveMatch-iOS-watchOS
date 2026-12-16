import Foundation

/// A debug capture of one uninterrupted tracking segment. There is no health or wall-clock data.
public struct MotionTrace: Sendable {
    public enum Failure: LocalizedError {
        case invalidTrace, missingTrace, invalidCalibration

        public var errorDescription: String? {
            switch self {
            case .invalidTrace: "A motion trace is incomplete or contains invalid values."
            case .missingTrace: "No MoveMatch motion trace was found."
            case .invalidCalibration: "The recorded poses could not calibrate this exercise."
            }
        }
    }

    public let exercise: Exercise
    public let bottom: Vector3
    public let top: Vector3
    public private(set) var samples: [MotionSample] = []
    public private(set) var truncated = false
    private static let limit = 4_500
    private static let prefix = "MMTRACE,"

    public init(exercise: Exercise, bottom: Vector3, top: Vector3) {
        self.exercise = exercise
        self.bottom = bottom
        self.top = top
    }

    public mutating func append(_ sample: MotionSample) {
        guard samples.count < Self.limit else {
            truncated = true
            return
        }
        samples.append(sample)
    }

    public func serialized() -> String {
        let poses = (Self.values(bottom) + Self.values(top)).map { String($0) }.joined(separator: ",")
        var rows = ["\(Self.prefix)begin-v1,\(exercise.rawValue),\(poses)"]
        let start = samples.first?.time ?? 0
        rows += samples.map { sample in
            let values = [sample.time - start] + Self.values(sample.gravity)
                + Self.values(sample.acceleration) + Self.values(sample.rotation)
            return Self.prefix + "sample," + values.map { String($0) }.joined(separator: ",")
        }
        rows.append("\(Self.prefix)end,\(truncated ? "partial" : "complete")")
        return rows.joined(separator: "\n")
    }

    /// Xcode console output may contain unrelated lines or prefixes.
    public static func read(from console: String) throws -> [Self] {
        var traces: [Self] = []
        var trace: Self?
        for line in console.split(whereSeparator: \.isNewline) {
            guard let marker = line.range(of: prefix) else { continue }
            let fields = line[marker.upperBound...].split(separator: ",", omittingEmptySubsequences: false)
            switch fields.first {
            case "begin-v1":
                guard trace == nil, fields.count == 8,
                      let exercise = Exercise(rawValue: String(fields[1])) else { throw Failure.invalidTrace }
                let values = try numbers(fields.dropFirst(2))
                trace = Self(exercise: exercise, bottom: vector(values, at: 0), top: vector(values, at: 3))
            case "sample":
                guard trace != nil, fields.count == 11 else { throw Failure.invalidTrace }
                let values = try numbers(fields.dropFirst())
                trace?.append(.init(time: values[0], gravity: vector(values, at: 1),
                                    acceleration: vector(values, at: 4), rotation: vector(values, at: 7)))
            case "end":
                guard var finished = trace, !finished.samples.isEmpty, fields.count == 2,
                      fields[1] == "complete" || fields[1] == "partial" else { throw Failure.invalidTrace }
                finished.truncated = finished.truncated || fields[1] == "partial"
                traces.append(finished)
                trace = nil
            default:
                throw Failure.invalidTrace
            }
        }
        guard trace == nil else { throw Failure.invalidTrace }
        guard !traces.isEmpty else { throw Failure.missingTrace }
        return traces
    }

    /// Returns detection times in seconds relative to the first recorded sample.
    public func replay() throws -> [TimeInterval] {
        guard var detector = MovementCalibration(exercise: exercise, bottom: bottom, top: top)?.detector() else {
            throw Failure.invalidCalibration
        }
        guard let start = samples.first?.time else { return [] }
        return samples.compactMap { detector.ingest($0) ? $0.time - start : nil }
    }

    private static func values(_ vector: Vector3) -> [Double] { [vector.x, vector.y, vector.z] }

    private static func vector(_ values: [Double], at start: Int) -> Vector3 {
        .init(values[start], values[start + 1], values[start + 2])
    }

    private static func numbers(_ fields: ArraySlice<Substring>) throws -> [Double] {
        try fields.map {
            guard let number = Double($0), number.isFinite else { throw Failure.invalidTrace }
            return number
        }
    }
}
