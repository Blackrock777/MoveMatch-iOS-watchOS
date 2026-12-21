import Foundation

/// Shared orientation geometry. Each exercise decides which distances, travel and timing count.
struct CalibratedPoseArc: Sendable {
    struct Reading: Sendable {
        let startDistance: Double
        let endDistance: Double
        let velocity: Double
        let gravity: Vector3
        let tiltRate: Double

        var progress: Double { (1 + startDistance - endDistance) / 2 }

        func smoothed(from previous: Self?, alpha: Double) -> Self {
            guard let previous else { return self }
            return .init(
                startDistance: previous.startDistance + alpha * (startDistance - previous.startDistance),
                endDistance: previous.endDistance + alpha * (endDistance - previous.endDistance),
                velocity: velocity, gravity: gravity, tiltRate: tiltRate
            )
        }

        func follows(_ previous: Self?, after interval: TimeInterval) -> Bool {
            guard let previous else { return true }
            // A gravity change needs corresponding wrist rotation. Leave room for sensor
            // noise and changes in speed between the two gyroscope samples.
            let maximumChange = max(previous.tiltRate, tiltRate) * interval + 0.12
            return gravity.dot(previous.gravity) >= cos(min(.pi, maximumChange))
        }
    }

    let start: Vector3
    let end: Vector3
    let range: Double
    var degrees: Double { range * 180 / .pi }

    init?(start: Vector3, end: Vector3, degrees: ClosedRange<Double>) {
        guard let start = start.unit, let end = end.unit else { return nil }
        let angle = acos(min(1, max(-1, start.dot(end))))
        guard degrees.contains(angle * 180 / .pi) else { return nil }
        self.start = start
        self.end = end
        range = angle
    }

    func measure(_ sample: MotionSample) -> Reading? {
        guard let gravity = sample.gravity.unit else { return nil }
        // Rotation around gravity cancels out when estimating changes in orientation.
        let change = gravity.cross(sample.rotation)
        let fromStart = distance(to: start, gravity: gravity, change: change)
        let fromEnd = distance(to: end, gravity: gravity, change: change)
        return .init(startDistance: fromStart.angle / range, endDistance: fromEnd.angle / range,
                     velocity: (fromStart.rate - fromEnd.rate) / (2 * range),
                     gravity: gravity, tiltRate: change.length)
    }

    private func distance(to pose: Vector3, gravity: Vector3, change: Vector3) -> (angle: Double, rate: Double) {
        let cosine = min(1, max(-1, gravity.dot(pose)))
        let sine = sqrt(1 - cosine * cosine)
        return (acos(cosine), sine > 0.01 ? -change.dot(pose) / sine : 0)
    }
}
