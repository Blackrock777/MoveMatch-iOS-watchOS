import Foundation

public struct MovementAnalysisSummary: Codable, Equatable, Sendable {
    public let measuredReps: Int
    public let partialArcs: Int
    public let averageDuration: TimeInterval?
    public let averageRise: TimeInterval?
    public let averageLowering: TimeInterval?
    public let averageRelativeRange: Double?
    public let relativeRangeSpread: Double?
}

/// Observes the selected detector. It never changes whether the rep is accepted.
public struct MovementAnalyzer: Sendable {
    private struct Arc: Sendable {
        let start: TimeInterval
        var peakAt: TimeInterval
        var peak: Double
        var returnedAt: TimeInterval?
    }

    private var topThreshold: Double
    private var previousTime: TimeInterval?
    private var bottomSeen = false
    private var candidate: Arc?
    private var measuredReps = 0
    private var partialArcs = 0
    private var riseTotal: TimeInterval = 0
    private var lowerTotal: TimeInterval = 0
    private var rangeTotal = 0.0
    private var lowestRange = Double.infinity
    private var highestRange = 0.0

    public init(topThreshold: Double) {
        self.topThreshold = topThreshold
    }

    public var summary: MovementAnalysisSummary? {
        guard measuredReps > 0 || partialArcs > 0 else { return nil }
        let count = Double(measuredReps)
        return .init(
            measuredReps: measuredReps, partialArcs: partialArcs,
            averageDuration: count > 0 ? (riseTotal + lowerTotal) / count : nil,
            averageRise: count > 0 ? riseTotal / count : nil,
            averageLowering: count > 0 ? lowerTotal / count : nil,
            averageRelativeRange: count > 0 ? rangeTotal / count : nil,
            relativeRangeSpread: measuredReps > 1 ? highestRange - lowestRange : nil
        )
    }

    /// Returns true only when the set's aggregate changed.
    @discardableResult
    public mutating func ingest(time: TimeInterval, progress: Double?, counted: Bool) -> Bool {
        guard time.isFinite else { return false }
        if let previousTime {
            guard time > previousTime else { return false }
            if time - previousTime > 0.25 { discardCandidate() }
        }
        previousTime = time

        // The lateral detector can clear its progress on the exact sample that counts.
        if counted {
            defer {
                candidate = nil
                bottomSeen = true
            }
            guard let candidate, candidate.peakAt > candidate.start, time > candidate.peakAt else { return false }
            measuredReps += 1
            riseTotal += candidate.peakAt - candidate.start
            lowerTotal += time - candidate.peakAt
            rangeTotal += candidate.peak
            lowestRange = min(lowestRange, candidate.peak)
            highestRange = max(highestRange, candidate.peak)
            return true
        }

        guard let progress, progress.isFinite else {
            // A detector may clear its signal as it rejects a returned partial raise.
            if let candidate, let returnedAt = candidate.returnedAt, time - returnedAt <= 0.25 {
                return finishPartial(candidate)
            }
            discardCandidate()
            return false
        }

        if progress <= 0.16 { bottomSeen = true }
        if candidate == nil, bottomSeen, progress >= 0.24 {
            candidate = Arc(start: time, peakAt: time, peak: progress)
        }
        guard var arc = candidate else { return false }
        if time - arc.start > 8 {
            discardCandidate()
            return false
        }
        if progress > arc.peak {
            arc.peak = progress
            arc.peakAt = time
        }
        if progress <= 0.16 {
            if arc.returnedAt == nil { arc.returnedAt = time }
        } else {
            arc.returnedAt = nil
        }
        candidate = arc
        if let returnedAt = arc.returnedAt {
            let timeAtBottom = time - returnedAt
            if arc.peak < topThreshold, timeAtBottom >= 0.16 { return finishPartial(arc) }
            if timeAtBottom >= 0.28 { candidate = nil }
        }
        return false
    }

    public mutating func setTopThreshold(_ threshold: Double) {
        topThreshold = threshold
        discardCandidate()
    }

    public mutating func discardCandidate() {
        candidate = nil
        previousTime = nil
        bottomSeen = false
    }

    private mutating func finishPartial(_ arc: Arc) -> Bool {
        candidate = nil
        guard arc.peak >= 0.35, arc.peak < topThreshold else { return false }
        partialArcs += 1
        return true
    }
}
