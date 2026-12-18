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

    func testStrengthProgressMatchesExerciseRepCountAndWeightBasis() throws {
        let date = Date(timeIntervalSinceReferenceDate: 3_000)
        let older = sample(date, reps: 26, sets: [
            weightedSet(10, weight: 10, basis: .perHand),
            weightedSet(6, weight: 15, basis: .perHand, position: 2),
            weightedSet(10, weight: 20, basis: .total, position: 3)
        ])
        let unrelated = sample(date.addingTimeInterval(60), reps: 10, sets: [
            weightedSet(10, weight: 9, exercise: .lateralRaise, basis: .perHand)
        ])
        let latest = sample(date.addingTimeInterval(120), reps: 20, sets: [
            weightedSet(10, weight: 12, basis: .perHand),
            weightedSet(10, weight: 11, basis: .perHand, position: 2)
        ])

        let progress = try XCTUnwrap(WorkoutAnalytics.strengthProgress([unrelated, latest, older]))
        XCTAssertEqual(progress.exercise, .bicepCurl)
        XCTAssertEqual(progress.reps, 10)
        XCTAssertEqual(progress.latest.id, latest.id)
        XCTAssertEqual(progress.latest.load.amount, 12, "Use the heaviest matching set within the session.")
        XCTAssertEqual(progress.previous.map(\.id), [older.id])
        XCTAssertEqual(progress.previous.first?.load.amount, 10)

        let raises = try XCTUnwrap(WorkoutAnalytics.strengthProgress([unrelated, latest, older], exercise: .lateralRaise))
        XCTAssertEqual(raises.latest.id, unrelated.id)
        XCTAssertTrue(raises.previous.isEmpty)
    }

    func testStrengthProgressComparesKilogramsAndPoundsAcrossSessions() throws {
        let date = Date(timeIntervalSinceReferenceDate: 3_000)
        let older = sample(date, reps: 20, sets: [
            weightedSet(10, weight: 20, unit: .pounds),
            weightedSet(10, weight: 10, position: 2)
        ])
        let latest = sample(date.addingTimeInterval(60), reps: 10, sets: [
            weightedSet(10, weight: 25, unit: .pounds)
        ])
        let progress = try XCTUnwrap(WorkoutAnalytics.strengthProgress([latest, older]))
        let previous = try XCTUnwrap(progress.previous.first)
        XCTAssertEqual(previous.load.amount, 10)
        XCTAssertEqual(previous.load.unit, .kilograms)
        XCTAssertEqual(previous.load.amount(in: .pounds), 22.0462, accuracy: 0.0001)
        XCTAssertEqual(progress.latest.load.amount(in: .kilograms), 11.3398, accuracy: 0.0001)
    }

    func testStrengthProgressIgnoresUnweightedLegacyZeroRepAndInvalidSets() throws {
        let date = Date(timeIntervalSinceReferenceDate: 3_000)
        let legacy = sample(date, reps: 12)
        let zero = sample(date, reps: 0, sets: [weightedSet(0, weight: 18)])
        let invalid = sample(date, reps: 10, sets: [weightedSet(10, weight: -10)])
        XCTAssertNil(WorkoutAnalytics.strengthProgress([legacy, zero, invalid]))

        let weighted = sample(date.addingTimeInterval(-60), reps: 10, sets: [weightedSet(10, weight: 10)])
        let progress = try XCTUnwrap(WorkoutAnalytics.strengthProgress([legacy, weighted, zero, invalid]))
        XCTAssertEqual(progress.latest.id, weighted.id)
        XCTAssertTrue(progress.previous.isEmpty)
    }

    func testStrengthProgressLimitsHistoryToEightMatchingSessions() throws {
        let date = Date(timeIntervalSinceReferenceDate: 3_000)
        let workouts = (1...10).map { day in
            sample(date.addingTimeInterval(Double(day) * 86_400), reps: 10, sets: [
                weightedSet(10, weight: Double(day))
            ])
        }
        let progress = try XCTUnwrap(WorkoutAnalytics.strengthProgress(workouts))
        XCTAssertEqual(progress.latest.id, workouts[9].id)
        XCTAssertEqual(progress.previous.map(\.id), workouts[2...8].reversed().map(\.id))
    }

    func testDropSetDoesNotHideComparableHeavierSetAndRepCountCanBeSelected() throws {
        let date = Date(timeIntervalSinceReferenceDate: 3_000)
        let older = sample(date, reps: 10, sets: [weightedSet(10, weight: 10)])
        let latest = sample(date.addingTimeInterval(60), reps: 25, sets: [
            weightedSet(10, weight: 12),
            weightedSet(15, weight: 8, position: 2)
        ])
        let bestMatch = try XCTUnwrap(WorkoutAnalytics.strengthProgress([older, latest]))
        XCTAssertEqual(bestMatch.reps, 10)
        XCTAssertEqual(bestMatch.repOptions, [10, 15])
        XCTAssertEqual(bestMatch.previous.first?.load.amount, 10)
        XCTAssertEqual(bestMatch.latest.load.amount, 12)
        let dropSet = try XCTUnwrap(WorkoutAnalytics.strengthProgress([older, latest], reps: 15))
        XCTAssertEqual(dropSet.latest.load.amount, 8)
        XCTAssertTrue(dropSet.previous.isEmpty)
    }

    func testStrengthProgressFindsMoreRepsAtSameWeight() throws {
        let date = Date(timeIntervalSinceReferenceDate: 3_000)
        let older = sample(date, reps: 10, sets: [weightedSet(10, weight: 8, basis: .perHand)])
        let mismatched = sample(date.addingTimeInterval(30), reps: 8, sets: [weightedSet(8, weight: 8, basis: .total)])
        let latest = sample(date.addingTimeInterval(60), reps: 12, sets: [weightedSet(12, weight: 8, basis: .perHand)])
        let progress = try XCTUnwrap(WorkoutAnalytics.strengthProgress([latest, mismatched, older]))
        XCTAssertTrue(progress.previous.isEmpty)
        XCTAssertEqual(progress.sameWeight?.previous, 10)
        XCTAssertEqual(progress.sameWeight?.latest, 12)
        XCTAssertEqual(progress.sameWeight?.previousDate, older.endedAt)
    }

    private func weightedSet(
        _ reps: Int, weight: Double, exercise: Exercise = .bicepCurl, unit: WorkoutLoad.Unit = .kilograms,
        basis: WorkoutLoad.Basis = .total, position: Int = 1
    ) -> RecordedWorkoutSet {
        .init(position: position, exercise: exercise, targetReps: 10, reps: reps,
              load: .init(amount: weight, unit: unit, basis: basis))
    }

    private func sample(_ date: Date, reps: Int, duration: TimeInterval = 30,
                        sets: [RecordedWorkoutSet]? = nil) -> WorkoutSummary {
        .init(id: UUID(), startedAt: date.addingTimeInterval(-duration), endedAt: date,
              duration: duration, targetReps: 10, reps: reps, completion: .goalReached, sets: sets)
    }
}
