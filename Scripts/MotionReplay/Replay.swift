import Foundation
import MoveMatchCore

@main
struct Replay {
    static func main() {
        guard CommandLine.arguments.count == 2 else {
            print("Usage: swift run MoveMatchReplay <path-to-Xcode-console-log>")
            exit(2)
        }
        do {
            try replay(URL(fileURLWithPath: CommandLine.arguments[1]))
        } catch {
            FileHandle.standardError.write(Data("MoveMatchReplay: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    private static func replay(_ source: URL) throws {
        let traces = try MotionTrace.read(from: String(contentsOf: source, encoding: .utf8))
        for (index, trace) in traces.enumerated() {
            let reps = try trace.replay()
            let qualifier = trace.truncated ? " (partial capture)" : ""
            print("Segment \(index + 1) · \(trace.exercise.name) · \(reps.count) detections · \(trace.samples.count) samples\(qualifier)")
            if !reps.isEmpty {
                let times = reps.map { $0.formatted(.number.precision(.fractionLength(2))) }
                print("Detection seconds: \(times.joined(separator: ", "))")
            }
        }
    }
}
