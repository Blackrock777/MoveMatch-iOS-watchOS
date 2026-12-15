import Foundation
import MoveMatchCore
import Observation

@MainActor @Observable
final class PhoneWorkoutModel {
    private(set) var workouts: [WorkoutSummary] = []
    private(set) var live: WorkoutSnapshot?
    private(set) var lastReceived: Date?
    private(set) var link = WatchLink.connecting
    private(set) var storageNotice: String?

    private var archive: WorkoutArchive?
    private var unsaved: [UUID: WorkoutSummary] = [:]
    private let transport = WorkoutConnectivity()

    init() {
        loadArchive()
        transport.onLink = { [weak self] in
            guard let self else { return }
            link = transport.link
        }
        transport.onSnapshot = { [weak self] in self?.receive($0) }
        transport.onWorkout = { [weak self] in self?.receive($0) }
        transport.start()
    }

    var latest: WorkoutSummary? { workouts.first }

    func refresh() {
        loadArchive()
        for workout in Array(unsaved.values) { receive(workout) }
        transport.refresh()
    }

    func isFresh(at date: Date) -> Bool {
        guard let live, let lastReceived, !live.state.isTerminal else { return false }
        return abs(date.timeIntervalSince(live.updatedAt)) < 8 && date.timeIntervalSince(lastReceived) < 8
    }

    private func receive(_ snapshot: WorkoutSnapshot) {
        guard archive?.contains(snapshot.id) != true,
              snapshot.supersedes(live) else { return }
        live = snapshot
        lastReceived = .now
    }

    private func receive(_ summary: WorkoutSummary) {
        loadArchive()
        guard archive != nil else {
            unsaved[summary.id] = summary
            return
        }
        do {
            try archive?.insert(summary)
            unsaved[summary.id] = nil
            if unsaved.isEmpty { storageNotice = nil }
            workouts = archive?.workouts ?? []
            let terminal = summary.terminalSnapshot
            if live == nil || live?.id == terminal.id || terminal.supersedes(live) {
                live = terminal
                lastReceived = .now
            }
            transport.acknowledge(summary.id)
        } catch {
            unsaved[summary.id] = summary
            storageNotice = "Workout history couldn’t be updated. Retry saving on this iPhone."
        }
    }

    private func loadArchive() {
        guard archive == nil else { return }
        do {
            archive = try WorkoutArchive(file: ArchiveLocation.workouts())
            workouts = archive?.workouts ?? []
            storageNotice = nil
        } catch {
            storageNotice = "Workout history couldn’t open. MoveMatch will retry when you reopen the app."
        }
    }
}
