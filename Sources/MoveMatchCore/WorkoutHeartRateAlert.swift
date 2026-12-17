import Foundation

/// Debounces a user-selected training reminder using HealthKit sample times.
public struct WorkoutHeartRateAlert {
    private static let minimumHighDuration: TimeInterval = 8
    private static let maximumReadingAge: TimeInterval = 20
    private static let rearmMargin = 5.0

    public private(set) var isActive = false
    private var lastReadingAt: Date?
    private var highSince: Date?

    public init() {}

    public static func acceptsLimit(_ limit: Int) -> Bool { (1...300).contains(limit) }

    public static func isFresh(_ measuredAt: Date, at now: Date) -> Bool {
        (0..<maximumReadingAge).contains(now.timeIntervalSince(measuredAt))
    }

    public mutating func ingest(_ bpm: Double, measuredAt: Date, at now: Date, limit: Int) {
        expire(at: now)
        guard Self.acceptsLimit(limit), bpm.isFinite, bpm > 0,
              Self.isFresh(measuredAt, at: now), measuredAt > (lastReadingAt ?? .distantPast) else { return }
        lastReadingAt = measuredAt
        let threshold = Double(limit)
        if isActive {
            if bpm <= max(1, threshold - Self.rearmMargin) { clear() }
        } else if bpm > threshold {
            let firstHigh = highSince ?? measuredAt
            highSince = firstHigh
            isActive = measuredAt.timeIntervalSince(firstHigh) >= Self.minimumHighDuration
        } else {
            clear()
        }
    }

    public mutating func expire(at now: Date) {
        if let lastReadingAt, !Self.isFresh(lastReadingAt, at: now) { clear() }
    }

    /// Ignore cached samples from before a pause, resume or settings change.
    public mutating func reset(at date: Date) {
        lastReadingAt = date
        clear()
    }

    private mutating func clear() {
        highSince = nil
        isActive = false
    }
}
