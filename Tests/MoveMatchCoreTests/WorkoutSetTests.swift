import Foundation
import MoveMatchCore
import XCTest

final class WorkoutSetTests: XCTestCase {
    func testLegacySummaryAndSnapshotDecodeWithoutSetFields() throws {
        let id = "32A85915-54CE-4387-8FF9-DFF802FF4788"
        let workout = Data("""
        {"id":"\(id)","exercise":"bicepCurl","startedAt":10,"endedAt":50,"duration":40,
         "targetReps":10,"reps":8,"completion":"belowGoal"}
        """.utf8)
        let summary = try JSONDecoder().decode(WorkoutSummary.self, from: workout)
        XCTAssertEqual(summary.recordedSets, [.init(position: 1, exercise: .bicepCurl, targetReps: 10, reps: 8)])
        XCTAssertEqual(summary.displayName, "Bicep Curl")
        XCTAssertNil(summary.plannedSetCount)
        XCTAssertNil(summary.averageHeartRate)

        let snapshot = Data("""
        {"id":"\(id)","exercise":"bicepCurl","startedAt":10,"updatedAt":20,"elapsed":10,
         "sequence":2,"targetReps":10,"reps":1,"state":"running"}
        """.utf8)
        XCTAssertNil(try JSONDecoder().decode(WorkoutSnapshot.self, from: snapshot).setProgress)
    }

    func testSetDetailsAndProgressRoundTrip() throws {
        let date = Date(timeIntervalSinceReferenceDate: 25)
        let summary = WorkoutSummary(
            id: UUID(), startedAt: date, endedAt: date, duration: 0, targetReps: 24, reps: 12,
            completion: .belowGoal, sets: [.init(position: 1, exercise: .bicepCurl, targetReps: 12, reps: 12)],
            plannedSetCount: 2, routineName: "Upper Body"
        )
        let snapshot = WorkoutSnapshot(
            id: summary.id, startedAt: date, sequence: 2, updatedAt: date, targetReps: 12,
            reps: 12, heartRate: 100, elapsed: 3, state: .running,
            setProgress: .init(position: 1, totalSets: 2, phase: .resting, remainingRest: 45,
                               restEndsAt: date.addingTimeInterval(45))
        )
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        XCTAssertEqual(try decoder.decode(WorkoutSummary.self, from: encoder.encode(summary)), summary)
        XCTAssertEqual(try decoder.decode(WorkoutSnapshot.self, from: encoder.encode(snapshot)), snapshot)
        XCTAssertEqual(try decoder.decode(WorkoutSnapshot.self, from: encoder.encode(summary.terminalSnapshot)),
                       summary.terminalSnapshot)
    }
}
