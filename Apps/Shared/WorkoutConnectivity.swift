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
    }

    private let session: WCSession? = WCSession.isSupported() ? .default : nil
    private let logger = Logger(subsystem: "MoveMatch", category: "Connectivity")
    private var recentAttempts: [UUID: TimeInterval] = [:]
    private var lastContext: WorkoutSnapshot?
    private var lastContextTime: TimeInterval = 0
    private var started = false
    private(set) var link: WatchLink = .connecting
    var onLink: (() -> Void)?
    var onSnapshot: ((WorkoutSnapshot) -> Void)?
    var onWorkout: ((WorkoutSummary) -> Void)?
    var onReceipt: ((UUID) -> Void)?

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
                try session.updateApplicationContext(payload)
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

    func enqueue(_ workout: WorkoutSummary) {
        guard let session, session.activationState == .activated,
              link == .reachable || link == .offline else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let last = recentAttempts[workout.id], now - last < 45 { return }
        let alreadyQueued = session.outstandingUserInfoTransfers.contains {
            ($0.userInfo[Key.workout] as? Data)
                .flatMap { try? JSONDecoder().decode(WorkoutSummary.self, from: $0) }?.id == workout.id
        }
        guard !alreadyQueued, let data = try? JSONEncoder().encode(workout) else { return }
        recentAttempts[workout.id] = now
        session.transferUserInfo([Key.workout: data])
    }

    func acknowledge(_ id: UUID) {
        guard let session, session.activationState == .activated else { return }
        guard !session.outstandingUserInfoTransfers.contains(where: {
            ($0.userInfo[Key.receipt] as? String) == id.uuidString
        }) else { return }
        session.transferUserInfo([Key.receipt: id.uuidString])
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
        let snapshot = (payload[Key.snapshot] as? Data)
            .flatMap { try? JSONDecoder().decode(WorkoutSnapshot.self, from: $0) }
        let workout = (payload[Key.workout] as? Data)
            .flatMap { try? JSONDecoder().decode(WorkoutSummary.self, from: $0) }
        let receipt = (payload[Key.receipt] as? String).flatMap(UUID.init(uuidString:))
        DispatchQueue.main.async { [weak self] in
            #if os(iOS)
            if let snapshot { self?.onSnapshot?(snapshot) }
            if let workout { self?.onWorkout?(workout) }
            #else
            if let receipt {
                self?.recentAttempts[receipt] = nil
                self?.onReceipt?(receipt)
            }
            #endif
        }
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
        DispatchQueue.main.async { [weak self] in self?.refresh() }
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
