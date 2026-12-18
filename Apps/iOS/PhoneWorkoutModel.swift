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
    private(set) var routineNotice: String?
    private(set) var routineLibrary: RoutineLibrary?
    private var watchRoutineRevision = Date.distantPast

    private var archive: WorkoutArchive?
    private var unsaved: [UUID: WorkoutSummary] = [:]
    private let transport = WorkoutConnectivity()

    init() {
        loadArchive()
        loadRoutines()
        transport.onLink = { [weak self] in
            guard let self else { return }
            link = transport.link
            publishRoutines()
            queueCorrections()
        }
        transport.onRoutineReceipt = { [weak self] revision in
            guard let self else { return }
            watchRoutineRevision = revision == .distantPast ? revision : max(watchRoutineRevision, revision)
        }
        transport.onSnapshot = { [weak self] in self?.receive($0) }
        transport.onWorkout = { [weak self] in self?.receive($0) }
        transport.onCorrectionReceipt = { [weak self] id, revision in self?.receiveCorrectionReceipt(id, revision: revision) }
        transport.start()
    }

    var latest: WorkoutSummary? { workouts.first }

    func correctionIsPending(for id: UUID) -> Bool { archive?.isPending(id) == true }

    func correctSet(workoutID: UUID, position: Int, reps: Int, load: WorkoutLoad?) -> Bool {
        loadArchive()
        do {
            guard try archive?.correctSet(workoutID: workoutID, position: position, reps: reps, load: load) == true,
                  let archive, let corrected = archive.workout(workoutID) else { return false }
            workouts = archive.workouts
            if live?.id == workoutID { live = corrected.terminalSnapshot }
            queueCorrections()
            return true
        } catch {
            return false
        }
    }

    private func queueCorrections() {
        for workout in archive?.pending ?? [] { transport.enqueue(workout) }
    }

    private func receiveCorrectionReceipt(_ id: UUID, revision: Int) {
        do { try archive?.acknowledgeCorrection(id, revision: revision) }
        catch { storageNotice = "The Watch receipt couldn’t be saved. MoveMatch will retry syncing." }
    }

    func refresh() {
        loadArchive()
        loadRoutines()
        for workout in Array(unsaved.values) { receive(workout) }
        transport.refresh()
    }

    var routines: [WorkoutRoutine] { routineLibrary?.catalog.routines ?? [] }

    var routinesSyncStatus: String? {
        guard let catalog = routineLibrary?.catalog, catalog.updatedAt != .distantPast else { return nil }
        return watchRoutineRevision == catalog.updatedAt ? "Available on Apple Watch" : "Waiting for Apple Watch"
    }

    @discardableResult
    func saveRoutine(_ routine: WorkoutRoutine) -> Bool {
        loadRoutines()
        guard routineLibrary != nil else { return false }
        do {
            try routineLibrary?.save(routine)
            routineNotice = nil
            publishRoutines()
            return true
        } catch {
            routineNotice = "Couldn’t save the routine. Check storage and try again."
            return false
        }
    }

    func deleteRoutine(_ id: UUID) {
        do {
            try routineLibrary?.delete(id)
            routineNotice = nil
            publishRoutines()
        } catch {
            routineNotice = "Couldn’t delete the routine. Try again."
        }
    }

    private func loadRoutines() {
        guard routineLibrary == nil else { return }
        do {
            routineLibrary = try RoutineLibrary(file: ArchiveLocation.routines())
            routineNotice = nil
        } catch {
            routineNotice = "Routine storage couldn’t open. Reopen MoveMatch and try again."
        }
    }

    private func publishRoutines() {
        guard let catalog = routineLibrary?.catalog, catalog.updatedAt != .distantPast else { return }
        transport.publishRoutines(catalog)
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
            let terminal = archive?.workout(summary.id)?.terminalSnapshot ?? summary.terminalSnapshot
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
