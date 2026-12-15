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
    #if DEBUG && targetEnvironment(simulator)
    private var demoTask: Task<Void, Never>?
    #endif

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
                    onSample(.init(
                        time: data.timestamp, gravity: .init(g.x, g.y, g.z),
                        acceleration: .init(a.x, a.y, a.z), rotation: .init(r.x, r.y, r.z),
                        attitude: .init(data.attitude.roll, data.attitude.pitch, data.attitude.yaw)
                    ))
                }
            }
        }
    }

    func stop() {
        generation = UUID()
        manager.stopDeviceMotionUpdates()
        #if DEBUG && targetEnvironment(simulator)
        demoTask?.cancel()
        demoTask = nil
        #endif
    }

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
                switch cycle {
                case ..<0.45: progress = 0
                case ..<1.35: progress = (cycle - 0.45) / 0.9
                case ..<1.60: progress = 1
                case ..<2.50: progress = 1 - (cycle - 1.60) / 0.9
                default: progress = 0
                }
                let angle = progress * .pi * 0.6
                onSample(.init(time: time, gravity: .init(cos(angle), sin(angle), 0)))
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }
    #endif
}
