import Foundation
import MoveMatchCore
import XCTest

final class WorkoutAnalyticsTests: XCTestCase {
    func testExerciseTotalsUseRecordedSetsAndCountMixedSessionOnce() {
        let date = Date(timeIntervalSinceReferenceDate: 3_000)
        let mixed = sample(date, reps: 26, duration: 180, sets: [
            .init(position: 1, exercise: .bicepCurl, targetReps: 10, reps: 10),
            .init(position: 2, exercise: .lateralRaise, targetReps: 10, reps: 8),
            .init(position: 3, exercise: .lateralRaise, targetReps: 10, reps: 8)
        ])
        let legacy = sample(date, reps: 11, duration: 60)
        let total = WorkoutAnalytics.summarize([mixed, legacy])
        XCTAssertEqual(total.sessions, 2)
        XCTAssertEqual(total.reps, 37)
        XCTAssertEqual(total.averageDuration, 120)
        XCTAssertEqual(WorkoutAnalytics.summarize([mixed, legacy], exercise: .bicepCurl).reps, 21)
        let raises = WorkoutAnalytics.summarize([mixed, legacy], exercise: .lateralRaise)
        XCTAssertEqual(raises.sessions, 1)
        XCTAssertEqual(raises.reps, 16)
        XCTAssertEqual(raises.averageDuration, 180)
        XCTAssertNil(WorkoutAnalytics.summarize([legacy], exercise: .lateralRaise).averageDuration)
    }

    func testCalendarBucketsIncludeZeroDaysAndHandleDaylightSaving() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Rome"))
        calendar.firstWeekday = 2
        let now = try XCTUnwrap(calendar.date(from: .init(year: 2026, month: 3, day: 30, hour: 21)))
        let sunday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: now))
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: now))
        let sessions = [sample(sunday, reps: 11), sample(now, reps: 9), sample(tomorrow, reps: 50)]
        let daily = WorkoutAnalytics.buckets(sessions, period: .daily, through: now, calendar: calendar)
        XCTAssertEqual(daily.map(\.activity.reps), [0, 0, 0, 0, 0, 11, 9])
        XCTAssertEqual(daily.last?.start, calendar.startOfDay(for: now))
        XCTAssertEqual(daily[6].start.timeIntervalSince(daily[5].start), 23 * 3_600)
        let weekly = WorkoutAnalytics.buckets(sessions, period: .weekly, through: now, calendar: calendar)
        XCTAssertEqual(weekly.map(\.activity.reps), [0, 0, 0, 0, 0, 0, 11, 9])
    }

    func testLiveCountdownUsesTheDeadlineOnlyWhileFresh() {
        let now = Date.now
        let progress = WorkoutSetProgress(position: 1, totalSets: 3, phase: .resting, remainingRest: 20,
                                          restEndsAt: now.addingTimeInterval(20))
        XCTAssertEqual(progress.displayRest(at: now.addingTimeInterval(5), ticking: true), 15)
        XCTAssertEqual(progress.displayRest(at: now.addingTimeInterval(5), ticking: false), 20)
        XCTAssertEqual(progress.displayRest(at: now.addingTimeInterval(21), ticking: true), 0)
    }

    private func sample(_ date: Date, reps: Int, duration: TimeInterval = 30,
                        sets: [RecordedWorkoutSet]? = nil) -> WorkoutSummary {
        .init(id: UUID(), startedAt: date.addingTimeInterval(-duration), endedAt: date,
              duration: duration, targetReps: 10, reps: reps, completion: .goalReached, sets: sets)
    }
}
