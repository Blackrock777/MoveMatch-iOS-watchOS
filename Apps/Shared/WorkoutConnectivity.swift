import Foundation
import WatchConnectivity
import MoveMatchCore
import OSLog

enum WatchLink: Equatable {
    case unavailable, connecting, notInstalled, offline, reachable

    var title: String {
        switch self {
        case .unavailable: "Watch link unavailable"
        case .connecting: "Connecting…"
        case .notInstalled: "Companion app unavailable"
        case .offline: "Companion out of reach"
        case .reachable: "Companion reachable"
        }
    }

    var icon: String {
        switch self {
        case .reachable: "applewatch.radiowaves.left.and.right"
        case .connecting: "arrow.clockwise"
        default: "applewatch.slash"
        }
    }
}

@MainActor
final class WorkoutConnectivity: NSObject {
    private enum Key {
        static let snapshot = "snapshot.v1"
        static let workout = "workout.v1"
        static let receipt = "receipt.v1"
        static let correction = "workout.correction.v1"
        static let correctionReceipt = "workout.correction.receipt.v1"
        static let routineCatalog = "routines.v1"
        static let routineReceipt = "routines.receipt.v1"
    }

    private struct CorrectionReceipt: Codable, Sendable {
        let id: UUID
        let revision: Int
    }

    private let session: WCSession? = WCSession.isSupported() ? .default : nil
    private let logger = Logger(subsystem: "MoveMatch", category: "Connectivity")
    private var recentAttempts: [UUID: (revision: Int?, uptime: TimeInterval)] = [:]
    private var lastContext: WorkoutSnapshot?
    private var lastContextTime: TimeInterval = 0
    private var started = false
    private(set) var link: WatchLink = .connecting
    var onLink: (() -> Void)?
    var onSnapshot: ((WorkoutSnapshot) -> Void)?
    var onWorkout: ((WorkoutSummary) -> Void)?
    var onReceipt: ((UUID) -> Void)?
    var onCorrection: ((WorkoutSummary) -> Void)?
    var onCorrectionReceipt: ((UUID, Int) -> Void)?
    var onRoutineCatalog: ((RoutineCatalog) -> Void)?
    var onRoutineReceipt: ((Date) -> Void)?

    func start() {
        guard !started else { return }
        started = true
        guard let session else {
            refresh()
            return
        }
        session.delegate = self
        session.activate()
    }

    func refresh() {
        if let session {
            if session.activationState != .activated {
                link = .connecting
            } else {
                #if os(iOS)
                let installed = session.isPaired && session.isWatchAppInstalled
                #else
                let installed = session.isCompanionAppInstalled
                #endif
                link = installed ? (session.isReachable ? .reachable : .offline) : .notInstalled
            }
        } else {
            link = .unavailable
        }
        onLink?()
    }

    func publish(_ snapshot: WorkoutSnapshot) {
        guard let session, session.activationState == .activated,
              let data = try? JSONEncoder().encode(snapshot) else { return }
        let payload = [Key.snapshot: data]
        let now = ProcessInfo.processInfo.systemUptime
        let changed = lastContext?.id != snapshot.id || lastContext?.state != snapshot.state
            || lastContext?.reps != snapshot.reps
            || lastContext?.load != snapshot.load
            || lastContext?.setProgress?.position != snapshot.setProgress?.position
            || lastContext?.setProgress?.phase != snapshot.setProgress?.phase
        let restDeadlineChanged: Bool
        if let old = lastContext?.setProgress?.restEndsAt, let new = snapshot.setProgress?.restEndsAt {
            restDeadlineChanged = abs(new.timeIntervalSince(old)) > 1
        } else {
            restDeadlineChanged = false
        }
        if changed || restDeadlineChanged || (!snapshot.state.isTerminal && now - lastContextTime >= 5) {
            do {
                try updateContext(data, key: Key.snapshot, on: session)
                lastContext = snapshot
                lastContextTime = now
            } catch {
                logger.debug("Latest workout context is temporarily unavailable.")
            }
        }
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil) { [weak self] _ in
                DispatchQueue.main.async { self?.refresh() }
            }
        }
    }

    func publishRoutines(_ catalog: RoutineCatalog) {
        publishContext(catalog, key: Key.routineCatalog)
    }

    func acknowledgeRoutines(_ revision: Date) {
        publishContext(revision, key: Key.routineReceipt)
    }

    private func publishContext<Value: Encodable>(_ value: Value, key: String) {
        guard let session, session.activationState == .activated,
              let data = try? JSONEncoder().encode(value) else { return }
        do {
            try updateContext(data, key: key, on: session)
        } catch {
            logger.debug("Routine sync is waiting for the companion.")
        }
    }

    private func updateContext(_ value: Data, key: String, on session: WCSession) throws {
        // WatchConnectivity replaces the whole context. Preserve the other fields.
        var context = session.applicationContext
        guard context[key] as? Data != value else { return }
        context[key] = value
        try session.updateApplicationContext(context)
    }

    func enqueue(_ workout: WorkoutSummary) {
        guard let session, session.activationState == .activated,
              link == .reachable || link == .offline else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let revision = workout.correctionRevision
        let key = revision == nil ? Key.workout : Key.correction
        if let last = recentAttempts[workout.id], last.revision == revision, now - last.uptime < 45 { return }
        let alreadyQueued = session.outstandingUserInfoTransfers.contains {
            // Each revision must be eligible even while another revision is in transit.
            guard let data = $0.userInfo[key] as? Data,
                  let previous = try? JSONDecoder().decode(WorkoutSummary.self, from: data) else { return false }
            return previous.id == workout.id && previous.correctionRevision == revision
        }
        guard !alreadyQueued, let data = try? JSONEncoder().encode(workout) else { return }
        recentAttempts[workout.id] = (revision, now)
        session.transferUserInfo([key: data])
    }

    func acknowledge(_ id: UUID) {
        guard let session, session.activationState == .activated else { return }
        guard !session.outstandingUserInfoTransfers.contains(where: {
            ($0.userInfo[Key.receipt] as? String) == id.uuidString
        }) else { return }
        session.transferUserInfo([Key.receipt: id.uuidString])
    }

    func acknowledgeCorrection(_ id: UUID, revision: Int) {
        guard let session, session.activationState == .activated,
              let data = try? JSONEncoder().encode(CorrectionReceipt(id: id, revision: revision)),
              !session.outstandingUserInfoTransfers.contains(where: {
                  guard let data = $0.userInfo[Key.correctionReceipt] as? Data,
                        let receipt = try? JSONDecoder().decode(CorrectionReceipt.self, from: data) else { return false }
                  return receipt.id == id && receipt.revision == revision
              }) else { return }
        session.transferUserInfo([Key.correctionReceipt: data])
    }

    #if os(watchOS)
    func finishBackgroundDelivery() async {
        start()
        // Give the delegate time to persist queued acknowledgements before suspension.
        for _ in 0..<40 {
            guard !Task.isCancelled, let session,
                  session.activationState != .activated || session.hasContentPending else { break }
            try? await Task.sleep(for: .milliseconds(150))
        }
        await Task.yield()
    }
    #endif

    nonisolated private func receive(_ payload: [String: Any]) {
        #if os(iOS)
        let snapshot = (payload[Key.snapshot] as? Data)
            .flatMap { try? JSONDecoder().decode(WorkoutSnapshot.self, from: $0) }
        let workout = (payload[Key.workout] as? Data)
            .flatMap { try? JSONDecoder().decode(WorkoutSummary.self, from: $0) }
        let routineReceipt = (payload[Key.routineReceipt] as? Data)
            .flatMap { try? JSONDecoder().decode(Date.self, from: $0) }
        let correctionReceipt = (payload[Key.correctionReceipt] as? Data)
            .flatMap { try? JSONDecoder().decode(CorrectionReceipt.self, from: $0) }
        DispatchQueue.main.async { [weak self] in
            if let snapshot { self?.onSnapshot?(snapshot) }
            if let workout { self?.onWorkout?(workout) }
            if let routineReceipt { self?.onRoutineReceipt?(routineReceipt) }
            if let correctionReceipt {
                if self?.recentAttempts[correctionReceipt.id]?.revision == correctionReceipt.revision {
                    self?.recentAttempts[correctionReceipt.id] = nil
                }
                self?.onCorrectionReceipt?(correctionReceipt.id, correctionReceipt.revision)
            }
        }
        #else
        let receipt = (payload[Key.receipt] as? String).flatMap(UUID.init(uuidString:))
        let catalog = (payload[Key.routineCatalog] as? Data)
            .flatMap { try? JSONDecoder().decode(RoutineCatalog.self, from: $0) }
        let correction = (payload[Key.correction] as? Data)
            .flatMap { try? JSONDecoder().decode(WorkoutSummary.self, from: $0) }
        DispatchQueue.main.async { [weak self] in
            if let receipt {
                self?.recentAttempts[receipt] = nil
                self?.onReceipt?(receipt)
            }
            if let catalog { self?.onRoutineCatalog?(catalog) }
            if let correction { self?.onCorrection?(correction) }
        }
        #endif
    }
}

extension WorkoutConnectivity: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        if state == .activated { receive(session.receivedApplicationContext) }
        DispatchQueue.main.async { [weak self] in
            self?.lastContext = nil
            self?.refresh()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receive(message)
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        receive(userInfo)
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        DispatchQueue.main.async { [weak self] in
            self?.onRoutineReceipt?(.distantPast)
            self?.refresh()
        }
    }

    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }
    #else
    nonisolated func sessionCompanionAppInstalledDidChange(_ session: WCSession) {
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }
    #endif
}
