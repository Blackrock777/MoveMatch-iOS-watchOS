import Foundation
import HealthKit

@MainActor
final class WorkoutHealthService: NSObject {
    enum Recovery { case attached, orphanEnded, unavailable }

    struct Metrics {
        var heartRate: Double?
        var heartRateMeasuredAt: Date?
        var averageHeartRate: Double?
        var activeEnergy: Double?
    }

    private enum Failure: LocalizedError {
        case beginCollection, endCollection, save, unexpectedEnd
        var errorDescription: String? {
            switch self {
            case .beginCollection: "Apple Health couldn’t start collecting workout data."
            case .endCollection: "Apple Health couldn’t finish collecting workout data."
            case .save: "Apple Health couldn’t save this workout."
            case .unexpectedEnd: "The Apple Health workout ended unexpectedly."
            }
        }
    }

    private let store = HKHealthStore()
    private let heartType = HKQuantityType(.heartRate)
    private let energyType = HKQuantityType(.activeEnergyBurned)
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var finalizing = false
    private var requestedStop = false

    private(set) var metrics = Metrics()
    var onMetrics: ((Metrics) -> Void)?
    var onState: ((HKWorkoutSessionState, HKWorkoutSessionState) -> Void)?
    var onFinish: ((Metrics, Error?) -> Void)?
    var onFailure: ((Error) -> Void)?

    func authorize() async throws -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        let workout = HKObjectType.workoutType()
        try await store.requestAuthorization(toShare: [workout], read: [heartType, energyType])
        // HealthKit exposes write authorization. Read-denied looks like missing samples.
        return store.authorizationStatus(for: workout) == .sharingAuthorized
    }

    func start(at date: Date) async throws {
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        let session = try HKWorkoutSession(healthStore: store, configuration: config)
        let builder = attach(session)
        session.startActivity(with: date)

        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                builder.beginCollection(withStart: date) { success, error in
                    if success { continuation.resume() }
                    else { continuation.resume(throwing: error ?? Failure.beginCollection) }
                }
            }
            guard self.session === session, session.state != .ended, session.state != .stopped else {
                throw Failure.unexpectedEnd
            }
        } catch {
            if self.session === session { abandon() }
            throw error
        }
    }

    func pause() { session?.pause() }
    func resume() -> Bool {
        if session?.state == .running { return true }
        session?.resume()
        return false
    }

    var hasStopped: Bool { session?.state == .stopped }

    func stop(at date: Date) {
        guard let session, !requestedStop, !finalizing else { return }
        requestedStop = true
        switch session.state {
        case .stopped: finalize(at: session.endDate ?? date)
        case .ended: failed(Failure.unexpectedEnd)
        default: session.stopActivity(with: date)
        }
    }

    func recover(startedAt: Date?) async -> Recovery {
        guard session == nil, HKHealthStore.isHealthDataAvailable(),
              let recovered = try? await store.recoverActiveWorkoutSession(),
              session == nil else { return .unavailable }
        if let startedAt, let healthStart = recovered.startDate,
           abs(healthStart.timeIntervalSince(startedAt)) < 1,
           recovered.state == .running || recovered.state == .paused || recovered.state == .stopped {
            let builder = attach(recovered)
            updateMetrics(builder)
            return .attached
        }
        // A session without a matching MoveMatch checkpoint cannot be resumed safely.
        recovered.end()
        recovered.associatedWorkoutBuilder().discardWorkout()
        return .orphanEnded
    }

    private func attach(_ session: HKWorkoutSession) -> HKLiveWorkoutBuilder {
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: session.workoutConfiguration)
        session.delegate = self
        builder.delegate = self
        self.session = session
        self.builder = builder
        metrics = .init()
        finalizing = false
        requestedStop = false
        return builder
    }

    private func finalize(at date: Date) {
        guard let session, let builder, !finalizing else { return }
        finalizing = true
        Task { @MainActor in
            var failure: Error?
            var collectionEnded = false
            do {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    builder.endCollection(withEnd: date) { success, error in
                        if success { continuation.resume() }
                        else { continuation.resume(throwing: error ?? Failure.endCollection) }
                    }
                }
                collectionEnded = true
                updateMetrics(builder)
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    builder.finishWorkout { workout, error in
                        if workout != nil { continuation.resume() }
                        else { continuation.resume(throwing: error ?? Failure.save) }
                    }
                }
            } catch {
                failure = error
                if !collectionEnded { builder.discardWorkout() }
            }
            session.end()
            self.session = nil
            self.builder = nil
            onFinish?(metrics, failure)
        }
    }

    private func abandon() {
        let oldSession = session
        let oldBuilder = builder
        session = nil
        builder = nil
        oldSession?.end()
        oldBuilder?.discardWorkout()
    }

    private func failed(_ error: Error) {
        guard session != nil, !finalizing else { return }
        abandon()
        if requestedStop { onFinish?(metrics, error) }
        else { onFailure?(error) }
    }

    private func updateMetrics(_ builder: HKLiveWorkoutBuilder) {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let statistics = builder.statistics(for: heartType)
        metrics.heartRate = statistics?.mostRecentQuantity()?.doubleValue(for: bpm)
        metrics.heartRateMeasuredAt = statistics?.mostRecentQuantityDateInterval()?.end
        metrics.averageHeartRate = statistics?.averageQuantity()?.doubleValue(for: bpm)
        metrics.activeEnergy = builder.statistics(for: energyType)?.sumQuantity()?.doubleValue(for: .kilocalorie())
        onMetrics?(metrics)
    }
}

extension WorkoutHealthService: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState, date: Date
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.session === workoutSession else { return }
            if toState == .stopped {
                if !requestedStop { onState?(.stopped, fromState) }
                finalize(at: date)
            } else if toState == .ended {
                failed(Failure.unexpectedEnd)
            } else {
                onState?(toState, fromState)
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.session === workoutSession else { return }
            failed(error)
        }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.builder === workoutBuilder,
                  collectedTypes.contains(heartType) || collectedTypes.contains(energyType) else { return }
            updateMetrics(workoutBuilder)
        }
    }
}
