import Foundation
import MoveMatchCore
import XCTest

final class MovementAnalysisTests: XCTestCase {
    func testMeasuresDurationTempoAndCalibratedRangeSpread() throws {
        var analyzer = MovementAnalyzer(topThreshold: 0.78)
        feedRep(to: &analyzer, start: 0, peak: 0.90)
        feedRep(to: &analyzer, start: 4, peak: 1.10)
        let result = try XCTUnwrap(analyzer.summary)
        XCTAssertEqual(result.measuredReps, 2)
        XCTAssertEqual(result.partialArcs, 0)
        XCTAssertEqual(try XCTUnwrap(result.averageDuration), 1.7, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(result.averageRise), 0.7, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(result.averageLowering), 1, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(result.averageRelativeRange), 1, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(result.relativeRangeSpread), 0.2, accuracy: 0.001)
    }

    func testPartialArcCountsOnceAndGapOrNoiseProducesNoEstimate() {
        var analyzer = MovementAnalyzer(topThreshold: 0.80)
        for (index, progress) in [0.0, 0.3, 0.42, 0.36, 0.14, 0.10, 0.08, 0.02].enumerated() {
            analyzer.ingest(time: Double(index) * 0.1, progress: progress, counted: false)
        }
        XCTAssertEqual(analyzer.summary?.partialArcs, 1)
        XCTAssertNil(analyzer.summary?.averageDuration)
        analyzer.ingest(time: 0.8, progress: 0.3, counted: false)
        analyzer.ingest(time: 0.9, progress: 0.52, counted: false)
        analyzer.ingest(time: 1.8, progress: 0.02, counted: false)
        analyzer.ingest(time: 1.9, progress: 0.31, counted: false)
        analyzer.ingest(time: 2, progress: 0.02, counted: false)
        analyzer.ingest(time: 2.2, progress: 0.01, counted: false)
        XCTAssertEqual(analyzer.summary?.partialArcs, 1)
        XCTAssertEqual(analyzer.summary?.measuredReps, 0)
    }

    func testSensorMetricsRemainSeparateFromCorrectedRepCountAndRoundTrip() throws {
        var analyzer = MovementAnalyzer(topThreshold: 0.78)
        feedRep(to: &analyzer, start: 0, peak: 1)
        var run = WorkoutRun(startedAt: .now, uptime: 0, targetReps: 10)
        run.updateMovementAnalysis(analyzer.summary)
        _ = run.recordRep(at: 2)
        run.adjustReps(by: -1, at: 2.1)
        run.finish(at: .now, uptime: 3)
        let summary = try XCTUnwrap(run.complete(averageHeartRate: nil, activeEnergy: nil))
        XCTAssertEqual(summary.reps, 0)
        XCTAssertEqual(summary.recordedSets.first?.movementAnalysis?.measuredReps, 1)
        let copy = try JSONDecoder().decode(WorkoutSummary.self, from: JSONEncoder().encode(summary))
        XCTAssertEqual(copy, summary)
    }

    private func feedRep(to analyzer: inout MovementAnalyzer, start: TimeInterval, peak: Double) {
        let progress = [0.0, 0.1, 0.22, 0.26, 0.30, 0.40, 0.55, 0.70, 0.75, 0.8, peak,
                        0.80, 0.70, 0.60, 0.50, 0.40, 0.30, 0.25, 0.15, 0.10]
        for (index, value) in progress.enumerated() {
            analyzer.ingest(time: start + Double(index) * 0.1, progress: value, counted: false)
        }
        analyzer.ingest(time: start + 2.0, progress: nil, counted: true)
    }
}
