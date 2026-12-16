import CoreMotion
import MoveMatchCore
import Foundation

@MainActor
final class MotionService {
    enum Failure: LocalizedError {
        case unavailable
        var errorDescription: String? { "Device motion is unavailable on this Apple Watch." }
    }

    private let manager = CMMotionManager()
    private var generation = UUID()
    #if DEBUG
    private let traceFile: URL?
    private var trace: MotionTrace?
    private var recordedSegment = false
    #endif
    #if DEBUG && targetEnvironment(simulator)
    private var demoTask: Task<Void, Never>?
    #endif

    init() {
        #if DEBUG
        let process = ProcessInfo.processInfo
        let enabled = process.arguments.contains("--record-motion-trace")
            || process.environment["MOVEMATCH_RECORD_MOTION"] == "1"
        traceFile = enabled ? FileManager.default.temporaryDirectory.appendingPathComponent("MoveMatch.motiontrace") : nil
        writeTraceFile("Armed. No tracking segment started.\n")
        #endif
    }

    func start(
        rate: Double,
        onSample: @escaping @MainActor (MotionSample) -> Void,
        onError: @escaping @MainActor (Error) -> Void
    ) throws {
        stop()
        guard manager.isDeviceMotionAvailable else { throw Failure.unavailable }
        let token = generation
        manager.deviceMotionUpdateInterval = 1 / min(50, max(25, rate))
        // Gravity is referenced to vertical. The detector supplies its own curl plane.
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] data, error in
            MainActor.assumeIsolated {
                guard self?.generation == token else { return }
                if let error {
                    self?.stop()
                    onError(error)
                } else if let data {
                    let g = data.gravity
                    let a = data.userAcceleration
                    let r = data.rotationRate
                    let sample = MotionSample(
                        time: data.timestamp, gravity: .init(g.x, g.y, g.z),
                        acceleration: .init(a.x, a.y, a.z), rotation: .init(r.x, r.y, r.z),
                        attitude: .init(data.attitude.roll, data.attitude.pitch, data.attitude.yaw)
                    )
                    #if DEBUG
                    self?.trace?.append(sample)
                    #endif
                    onSample(sample)
                }
            }
        }
    }

    func stop() {
        generation = UUID()
        manager.stopDeviceMotionUpdates()
        #if DEBUG
        finishTrace()
        #endif
        #if DEBUG && targetEnvironment(simulator)
        demoTask?.cancel()
        demoTask = nil
        #endif
    }

    #if DEBUG
    func beginTrace(exercise: Exercise, bottom: Vector3, top: Vector3) {
        guard traceFile != nil, !recordedSegment else { return }
        trace = .init(exercise: exercise, bottom: bottom, top: top)
        writeTraceFile("Tracking started. Finish or pause to complete capture.\n")
    }

    func finishTrace() {
        guard let trace else { return }
        self.trace = nil
        recordedSegment = true
        guard !trace.samples.isEmpty else {
            writeTraceFile("Tracking stopped without receiving a motion sample.\n")
            return
        }
        let contents = trace.serialized() + "\n"
        writeTraceFile(contents)
        try? FileHandle.standardOutput.write(contentsOf: Data(contents.utf8))
    }

    private func writeTraceFile(_ contents: String) {
        if let traceFile {
            try? contents.write(to: traceFile, atomically: true, encoding: .utf8)
        }
    }
    #endif

    #if DEBUG && targetEnvironment(simulator)
    func startDemo(rate: Double, onSample: @escaping @MainActor (MotionSample) -> Void) {
        stop()
        let interval = 1 / min(50, max(25, rate))
        demoTask = Task { @MainActor in
            let start = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                let time = ProcessInfo.processInfo.systemUptime
                let cycle = (time - start).truncatingRemainder(dividingBy: 2.8)
                let progress: Double
                let velocity: Double
                switch cycle {
                case ..<0.45: (progress, velocity) = (0, 0)
                case ..<1.35: (progress, velocity) = ((cycle - 0.45) / 0.9, 1 / 0.9)
                case ..<1.60: (progress, velocity) = (1, 0)
                case ..<2.50: (progress, velocity) = (1 - (cycle - 1.60) / 0.9, -1 / 0.9)
                default: (progress, velocity) = (0, 0)
                }
                let arc = Double.pi * 0.6
                let angle = progress * arc
                onSample(.init(time: time, gravity: .init(cos(angle), sin(angle), 0),
                               rotation: .init(0, 0, -velocity * arc)))
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }
    #endif
}
