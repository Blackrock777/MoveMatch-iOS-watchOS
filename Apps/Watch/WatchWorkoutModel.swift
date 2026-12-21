import Foundation
import HealthKit
import MoveMatchCore
import Observation
import WatchKit

@MainActor @Observable
final class WatchWorkoutModel {
    enum Screen { case home, calibration, live, summary }

    enum CalibrationStep {
        case bottom, raised, ready

        func title(for exercise: Exercise) -> String {
            switch self {
            case .bottom: exercise.guide.startPose
            case .raised: exercise.guide.endPose
            case .ready: "Ready"
            }
        }

        func instruction(for exercise: Exercise) -> String {
            switch self {
            case .bottom: exercise.guide.setup + " Tap Capture, then hold still."
            case .raised: exercise.guide.movement + " Tap Capture, then hold still."
            case .ready: "Return to the starting position. Tap Begin when you’re ready."
            }
        }

        var action: String { self == .ready ? "Begin" : "Capture Position" }
    }

    var manualBlock = WorkoutBlock()
    var selectedRoutineID: UUID?
    var includeMotionInsights = false
    var sampleRate = 40.0
    var tuning = CurlTuning() {
        didSet {
            if exercise == .bicepCurl {
                analyzer?.setTopThreshold(tuning.topThreshold)
                if detector != nil { detector = calibration?.detector(curlTuning: tuning) }
                #if DEBUG
                motion.finishTrace()
                #endif
            }
        }
    }

    private(set) var screen = Screen.home
    private(set) var calibrationStep = CalibrationStep.bottom
    private(set) var capturing = false
    private(set) var poseProgress = 0.0
    private(set) var busy = false
    private(set) var simulated = false
    private(set) var elapsed: TimeInterval = 0
    private(set) var restRemaining: TimeInterval = 0
    private(set) var movementCue: MovementDetector.Cue?
    private(set) var heartRate: Double?
    private(set) var activeEnergy: Double?
    private(set) var heartRateAlertLimit: Int?
    private(set) var heartRateAlertActive = false
    private(set) var connection = WatchLink.connecting
    private(set) var summary: WorkoutSummary?
    private(set) var saveNeedsRetry = false
    private(set) var recoveredWorkout = false
    var notice: String? { storageNotice ?? checkpointNotice ?? workoutNotice ?? routineNotice }

    private var run: WorkoutRun?
    private var workoutNotice: String?
    private var storageNotice: String?
    private var checkpointNotice: String?
    private var checkpointStore: WorkoutCheckpointStore?
    private var needsHealthRecovery = false
    private var healthRecoveryInProgress = false
    private var reservedSequence: UInt64 = 0
    private var lastCheckpointAt: TimeInterval = 0
    private var capture = PoseCapture()
    private var bottom: Vector3?
    private var calibration: MovementCalibration?
    private var calibrationPoses: WorkoutPoses?
    private var detector: MovementDetector?
    @ObservationIgnored private var analyzer: MovementAnalyzer?
    private var useHealth = false
    private var receivedMetrics = WorkoutHealthService.Metrics()
    @ObservationIgnored private var heartRateAlert = WorkoutHeartRateAlert()
    private static let heartRateAlertLimitKey = "trainingHeartRateAlertLimit"
    private var archive: WorkoutArchive?
    private var routineNotice: String?
    private var routineLibrary: RoutineLibrary?
    private var pendingCatalog: RoutineCatalog?
    private var preparedBlocks: [WorkoutBlock] = []
    private var preparedRoutineName: String?
    private var preparedReferenceID: UUID?
    private let motion = MotionService()
    private let health = WorkoutHealthService()
    private let transport = WorkoutConnectivity()
    private var ticker: Task<Void, Never>?
    private var captureTimeout: Task<Void, Never>?
    private var lastPublished: TimeInterval = 0

    #if DEBUG
    private var diagnostics = false
    private var lastDebugUpdate: TimeInterval = 0
    private(set) var debugSample: MotionSample?
    private(set) var debugProgress: Double?
    private(set) var debugPhase: String?
    #endif

    static let shared = WatchWorkoutModel()

    init() {
        let storedLimit = UserDefaults.standard.integer(forKey: Self.heartRateAlertLimitKey)
        heartRateAlertLimit = WorkoutHeartRateAlert.acceptsLimit(storedLimit) ? storedLimit : nil
        loadArchive()
        loadRoutines()
        transport.onLink = { [weak self] in self?.linkChanged() }
        transport.onRoutineCatalog = { [weak self] catalog in self?.receiveRoutines(catalog) }
        transport.onReceipt = { [weak self] id in self?.recordReceipt(id) }
        transport.onCorrection = { [weak self] workout in self?.receiveCorrection(workout) }
        health.onMetrics = { [weak self] metrics in self?.updateHealthMetrics(metrics) }
        health.onState = { [weak self] state, previous in self?.healthStateChanged(state, from: previous) }
        health.onFinish = { [weak self] metrics, error in self?.complete(with: metrics, error: error) }
        health.onFailure = { [weak self] error in self?.healthFailed(error) }
        restoreCheckpoint()
        transport.start()
    }

    var routines: [WorkoutRoutine] { routineLibrary?.catalog.routines ?? [] }
    var selectedRoutine: WorkoutRoutine? { routines.first { $0.id == selectedRoutineID } }
    var exercise: Exercise {
        if let run { return run.exercise }
        if screen == .calibration, let first = preparedBlocks.first { return first.exercise }
        return selectedRoutine?.blocks.first?.exercise ?? manualBlock.exercise
    }
    var isCalibratingWorkout: Bool { run != nil && setPhase == .preparing }
    var reps: Int { run?.reps ?? 0 }
    var tempo: RepTempo? { run?.tempo }
    var nextTempo: RepTempo? { run?.nextTempo }
    var activeGoal: Int { run?.targetReps ?? manualBlock.reps }
    var setPosition: Int { run?.setPosition ?? 1 }
    var setCount: Int { run?.setCount ?? manualBlock.sets }
    var setPhase: SetPhase? { run?.phase }
    var nextExercise: Exercise? { run?.nextExercise }
    var nextTargetReps: Int? { run?.nextTargetReps }
    var nextLoad: WorkoutLoad? { run?.nextLoad }
    var load: WorkoutLoad? { run?.load }
    var status: WorkoutStatus? { run?.status }
    var countsWithMotion: Bool { run?.countsWithMotion ?? exercise.usesMotion }
    var lastWorkoutToRepeat: WorkoutSummary? { archive?.latestRepeatableWorkout }

    var previousSet: RecordedWorkoutSet? {
        guard let run else { return nil }
        return referenceSet(position: run.setPosition, exercise: run.exercise, basis: run.load?.basis)
    }

    var previousNextSet: RecordedWorkoutSet? {
        guard let run, let exercise = run.nextExercise else { return nil }
        return referenceSet(position: run.setPosition + 1, exercise: exercise, basis: run.nextLoad?.basis)
    }

    private func referenceSet(position: Int, exercise: Exercise, basis: WorkoutLoad.Basis?) -> RecordedWorkoutSet? {
        guard let run else { return nil }
        guard let id = run.referenceWorkoutID else {
            guard let archive else { return nil }
            return run.comparableSet(in: archive, next: position > run.setPosition)
        }
        return archive?.workout(id)?.referenceSet(at: position, exercise: exercise, basis: basis)
    }

    func setHeartRateAlertLimit(_ limit: Int?) {
        guard screen == .home else { return }
        if let limit {
            guard WorkoutHeartRateAlert.acceptsLimit(limit) else { return }
            UserDefaults.standard.set(limit, forKey: Self.heartRateAlertLimitKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.heartRateAlertLimitKey)
        }
        heartRateAlertLimit = limit
        resetHeartRateAlert()
    }

    func lastLoadedSet(for exercise: Exercise, basis: WorkoutLoad.Basis? = nil) -> RecordedWorkoutSet? {
        archive?.lastLoadedSet(for: exercise, basis: basis)
    }

    func setLoad(_ load: WorkoutLoad?) {
        guard !busy else { return }
        run?.setLoad(load)
        persistCheckpoint()
        publish(force: true)
    }

    func setNextLoad(_ load: WorkoutLoad?) {
        guard !busy else { return }
        run?.setNextLoad(load)
        persistCheckpoint()
    }

    var summarySyncStatus: String {
        guard let id = summary?.id, !saveNeedsRetry else { return "Save on Watch pending" }
        return archive?.isPending(id) == true ? "Saved on Watch · iPhone sync pending" : "Synced to iPhone"
    }

    func prepare() {
        prepare(blocks: selectedRoutine?.blocks ?? [manualBlock], routineName: selectedRoutine?.name)
    }

    func repeatLastWorkout() {
        guard let previous = lastWorkoutToRepeat else { return }
        prepare(blocks: previous.repeatBlocks, routineName: previous.routineName, referenceID: previous.id)
    }

    private func prepare(blocks: [WorkoutBlock], routineName: String?, referenceID: UUID? = nil) {
        guard screen == .home, !busy, !blocks.isEmpty else { return }
        busy = true
        workoutNotice = nil
        simulated = false
        preparedBlocks = blocks
        preparedRoutineName = routineName
        preparedReferenceID = referenceID
        Task { @MainActor in
            do {
                useHealth = try await health.authorize()
                if !useHealth { workoutNotice = "Apple Health is unavailable. Keep MoveMatch open for motion tracking." }
            } catch {
                useHealth = false
                workoutNotice = "Apple Health couldn’t open. Motion tracking is available while MoveMatch is open."
            }
            busy = false
            if preparedBlocks.first?.exercise.usesMotion == false {
                startWorkout()
            } else {
                showCalibration()
            }
        }
    }

    private func showCalibration() {
        bottom = nil
        calibration = nil
        calibrationPoses = nil
        calibrationStep = .bottom
        poseProgress = 0
        screen = .calibration
    }

    func calibrationAction() {
        guard !busy, !capturing, status != .paused else { return }
        if calibrationStep == .ready {
            if isCalibratingWorkout {
                run?.finishCalibration()
                screen = .live
                beginTracking()
            } else {
                startWorkout()
            }
            return
        }
        capture = PoseCapture()
        poseProgress = 0
        capturing = true
        do {
            try startMotion()
            captureTimeout = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(12)) } catch { return }
                guard let self, capturing else { return }
                stopCapture()
                workoutNotice = "Position wasn’t steady. Tap Capture and hold your wrist still."
            }
        } catch {
            motionFailed(error)
        }
    }

    func cancelCalibration() {
        guard screen == .calibration, !busy, run == nil else { return }
        stopCapture()
        returnHome()
    }

    private func stopCapture() {
        captureTimeout?.cancel()
        captureTimeout = nil
        capturing = false
        motion.stop()
    }

    private func acceptPose(_ pose: Vector3) {
        stopCapture()
        if useHealth { workoutNotice = nil }
        switch calibrationStep {
        case .bottom:
            bottom = pose
            calibrationStep = .raised
        case .raised:
            guard let bottom, let calibration = MovementCalibration(exercise: exercise, bottom: bottom, top: pose) else {
                workoutNotice = "The two positions are too close or too far apart. Hold a steady wrist and try the end pose again."
                return
            }
            self.calibration = calibration
            calibrationPoses = .init(bottom: bottom, top: pose)
            calibrationStep = .ready
            if !useHealth { workoutNotice = "Motion only · Keep MoveMatch open." }
        case .ready: break
        }
    }

    func useManualCounting() {
        guard !busy else { return }
        if run == nil {
            guard screen == .calibration else { return }
            stopCapture()
            workoutNotice = useHealth ? nil : "Apple Health is unavailable. Keep MoveMatch open."
            startWorkout(manualCounting: true)
        } else if run?.useManualCounting() == true {
            stopCapture()
            detector = nil
            analyzer = nil
            movementCue = nil
            workoutNotice = useHealth ? nil : "Apple Health is unavailable. Keep MoveMatch open."
            screen = .live
            persistCheckpoint()
            publish(force: true)
        }
    }

    func recalibrateCurrentSet() {
        guard screen == .live, status == .running, setPhase == .lifting, countsWithMotion, !busy else { return }
        stopCapture()
        detector = nil
        analyzer = nil
        run?.updateMovementAnalysis(nil)
        run?.requireCalibration()
        showCalibration()
        persistCheckpoint()
        publish(force: true)
    }

    private func startWorkout(manualCounting: Bool = false) {
        guard !busy, manualCounting || calibration != nil || preparedBlocks.first?.exercise.usesMotion == false else { return }
        busy = true
        resetMetrics()
        let date = Date()
        let start = uptime
        Task { @MainActor in
            if useHealth {
                do { try await health.start(at: date) }
                catch {
                    useHealth = false
                    workoutNotice = "Apple Health couldn’t start. Keep MoveMatch open for motion tracking."
                }
            }
            run = WorkoutRun(startedAt: date, uptime: start, blocks: preparedBlocks, routineName: preparedRoutineName,
                             manualCounting: manualCounting, referenceWorkoutID: preparedReferenceID)
            screen = .live
            busy = false
            startTicker()
            beginTracking()
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    func startDemo(shortRestDemo: Bool = false) {
        guard screen == .home, !busy else { return }
        stopCapture()
        resetMetrics()
        workoutNotice = nil
        simulated = true
        useHealth = false
        calibration = MovementCalibration(exercise: .bicepCurl, bottom: .init(1, 0, 0),
                                          top: .init(cos(.pi * 0.6), sin(.pi * 0.6), 0))
        var demo = shortRestDemo ? WorkoutBlock(sets: 2, reps: 1, restSeconds: 5) : manualBlock
        demo.exercise = .bicepCurl
        run = WorkoutRun(startedAt: .now, uptime: uptime, blocks: [demo])
        screen = .live
        startTicker()
        beginTracking()
    }
    #endif

    func pause() {
        guard status == .running else { return }
        setPaused()
        if useHealth { health.pause() }
    }

    func resume() {
        guard status == .paused, !busy else { return }
        if !useHealth || health.resume() { resumeTracking() }
    }

    private func resumeTracking() {
        resetHeartRateAlert()
        run?.resume(at: uptime)
        if recoveredWorkout {
            recoveredWorkout = false
            workoutNotice = useHealth ? nil : "Keep MoveMatch open for motion tracking."
        }
        if setPhase == .preparing || (setPhase == .lifting && countsWithMotion && calibration == nil) {
            run?.requireCalibration()
            if screen != .calibration { showCalibration() }
            persistCheckpoint()
            publish(force: true)
        } else {
            beginTracking()
        }
    }

    var comparisonTitle: String { run?.referenceWorkoutID == nil ? "Same weight" : "Last time" }

    func logManualTarget() {
        guard !busy, let reachedGoal = run?.logManualTarget() else { return }
        didChangeReps(reachedGoal: reachedGoal)
    }

    func correctReps(by change: Int) {
        let reachedGoal = run?.adjustReps(by: change) == true
        didChangeReps(reachedGoal: reachedGoal)
    }

    func finishSet() {
        guard run?.finishSet(at: uptime) == true else { return }
        motion.stop()
        detector = nil
        analyzer?.discardCandidate()
        persistCheckpoint()
        updateTimers()
        publish(force: true)
    }

    func reopenSet() {
        guard run?.reopenSet() == true else { return }
        beginTracking()
    }

    func skipRest() {
        run?.skipRest()
        persistCheckpoint()
        updateTimers()
        publish(force: true)
    }

    func extendRest() {
        run?.extendRest(at: uptime)
        persistCheckpoint()
        updateTimers()
        publish(force: true)
    }

    func beginNextSet() {
        guard setPhase == .ready, status == .running else { return }
        run?.beginNextSet()
        analyzer = nil
        if setPhase == .preparing {
            showCalibration()
            persistCheckpoint()
            publish(force: true)
        } else {
            beginTracking()
        }
    }

    func finish() {
        guard !busy, beginFinish(interrupted: false) else { return }
        if useHealth, let end = run?.endedAt { health.stop(at: end) }
        else { complete(with: receivedMetrics, error: nil) }
    }

    func retrySave() {
        guard let summary, !simulated else { return }
        loadArchive()
        do {
            guard archive != nil else { return }
            try archive?.insert(summary, enqueue: true)
            storageNotice = nil
            if let checkpointStore {
                try? checkpointStore.clear()
                checkpointNotice = nil
            }
            saveNeedsRetry = false
            publish(force: true)
            queuePending()
        } catch {
            storageNotice = "The Watch couldn’t save this workout. Retry before closing MoveMatch."
        }
    }

    func returnHome() {
        guard !saveNeedsRetry else { return }
        stopCapture()
        ticker?.cancel()
        ticker = nil
        run = nil
        summary = nil
        simulated = false
        recoveredWorkout = false
        workoutNotice = nil
        screen = .home
        refreshConnection()
    }

    func refreshConnection() {
        if archive == nil { loadArchive() }
        loadRoutines()
        transport.refresh()
        syncRoutines()
        queuePending()
        publish(force: true)
    }

    func enteredBackground() {
        if screen == .calibration, capturing {
            stopCapture()
            workoutNotice = "Capture paused. Hold the position and try again."
        }
        if !useHealth, !simulated, status == .running {
            pause()
            workoutNotice = "Tracking paused in the background. Resume with MoveMatch open."
        }
        persistCheckpoint()
        #if DEBUG
        if screen == .home, diagnostics { motion.stop() }
        #endif
    }

    func handleBackgroundDelivery() async {
        await transport.finishBackgroundDelivery()
        syncRoutines()
    }

    func recoverWorkout(reportedByHealthKit: Bool = false) async {
        guard !healthRecoveryInProgress,
              needsHealthRecovery || (reportedByHealthKit && run == nil && !busy) else { return }
        healthRecoveryInProgress = true
        let restoring = needsHealthRecovery
        let recovery = await health.recover(startedAt: restoring ? run?.startedAt : nil)
        healthRecoveryInProgress = false
        needsHealthRecovery = false
        if restoring {
            busy = false
            useHealth = recovery == .attached
            if status == .finishing {
                if useHealth, let end = run?.endedAt { health.stop(at: end) }
                else { complete(with: receivedMetrics, error: nil) }
            } else if useHealth && health.hasStopped {
                if beginFinish(interrupted: true), let end = run?.endedAt { health.stop(at: end) }
            } else {
                if useHealth { health.pause() }
                else { workoutNotice = "Workout recovered. Keep MoveMatch open if you resume." }
                updateTimers()
                publish(force: true)
                startTicker()
            }
        } else if recovery == .orphanEnded {
            workoutNotice = "The previous workout was interrupted before its results could be saved."
        }
    }

    private func restoreCheckpoint() {
        do {
            let store = WorkoutCheckpointStore(file: try ArchiveLocation.workoutCheckpoint())
            let checkpoint = try store.load()
            checkpointStore = store
            guard let checkpoint else { return }
            if archive?.contains(checkpoint.id) == true {
                try? store.clear()
                return
            }
            switch checkpoint {
            case .active(let run, let poses):
                self.run = run
                reservedSequence = run.sequence
                calibrationPoses = poses
                if let poses {
                    calibration = MovementCalibration(exercise: run.exercise, bottom: poses.bottom, top: poses.top)
                }
                screen = .live
                busy = true
                recoveredWorkout = true
                needsHealthRecovery = true
                workoutNotice = "Workout recovered. Resume or finish when ready."
                updateTimers()
            case .completed(let summary):
                self.summary = summary
                screen = .summary
                saveNeedsRetry = true
                retrySave()
            }
        } catch {
            checkpointNotice = "Workout recovery storage couldn’t open."
        }
    }

    private func persistCheckpoint() {
        guard !simulated, let checkpointStore, let run, !run.status.isTerminal, !needsHealthRecovery else { return }
        let now = uptime
        lastCheckpointAt = now
        let checkpoint = WorkoutCheckpoint(run: run, poses: calibrationPoses, uptime: now)
        do {
            try checkpointStore.save(checkpoint)
            reservedSequence = checkpoint.reservedSequence ?? 0
            checkpointNotice = nil
        } catch {
            checkpointNotice = "Recent progress couldn’t be saved for recovery."
        }
    }

    #if DEBUG
    func beginDiagnostics() {
        diagnostics = true
        if screen == .home {
            do { try startMotion() } catch { motionFailed(error) }
        }
    }

    func endDiagnostics() {
        diagnostics = false
        debugSample = nil
        if screen == .home { motion.stop() }
    }
    #endif

    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func resetMetrics() {
        ticker?.cancel()
        elapsed = 0
        restRemaining = 0
        analyzer = nil
        heartRate = nil
        activeEnergy = nil
        receivedMetrics = .init()
        resetHeartRateAlert()
        summary = nil
        saveNeedsRetry = false
        lastPublished = 0
        reservedSequence = 0
    }

    private func startMotion() throws {
        #if DEBUG && targetEnvironment(simulator)
        if simulated {
            motion.startDemo(rate: sampleRate) { [weak self] in self?.ingest($0) }
            return
        }
        #endif
        try motion.start(rate: sampleRate, onSample: { [weak self] in self?.ingest($0) },
                         onError: { [weak self] in self?.motionFailed($0) })
    }

    private func ingest(_ sample: MotionSample) {
        if capturing {
            switch capture.ingest(sample) {
            case .collecting(let progress):
                if abs(progress - poseProgress) > 0.04 || progress == 0 { poseProgress = progress }
            case .captured(let pose): acceptPose(pose)
            }
        } else if status == .running, setPhase == .lifting {
            let counted = detector?.ingest(sample) == true
            let cue = detector?.cue
            if movementCue != cue { movementCue = cue }
            if analyzer?.ingest(time: sample.time, progress: detector?.progress, counted: counted) == true {
                run?.updateMovementAnalysis(analyzer?.summary)
            }
            if counted {
                let reachedGoal = run?.recordRep() == true
                didChangeReps(reachedGoal: reachedGoal)
            }
        }

        #if DEBUG
        if diagnostics, sample.time - lastDebugUpdate > 0.22 {
            lastDebugUpdate = sample.time
            debugSample = sample
            debugProgress = detector?.progress
            debugPhase = detector?.phaseDescription
        }
        #endif
    }

    private func didChangeReps(reachedGoal: Bool) {
        persistCheckpoint()
        if reachedGoal, !simulated { WKInterfaceDevice.current().play(.success) }
        if reachedGoal { publish(force: true) }
    }

    private func motionFailed(_ error: Error) {
        stopCapture()
        if status == .running { pause() }
        workoutNotice = error.localizedDescription
    }

    private func beginTracking() {
        if setPhase == .lifting, countsWithMotion, let calibration {
            let movement = calibration.detector(curlTuning: tuning)
            detector = movement
            movementCue = .waitingForSamples
            if includeMotionInsights, analyzer == nil {
                analyzer = MovementAnalyzer(topThreshold: movement.topThreshold)
            }
            do {
                try startMotion()
                #if DEBUG
                if !simulated, let poses = calibrationPoses, exercise != .bicepCurl || tuning == .init() {
                    motion.beginTrace(exercise: exercise, bottom: poses.bottom, top: poses.top)
                }
                #endif
            } catch {
                motionFailed(error)
            }
        }
        persistCheckpoint()
        updateTimers()
        publish(force: true)
    }

    private func setPaused() {
        run?.pause(at: uptime)
        resetHeartRateAlert()
        stopCapture()
        detector = nil
        analyzer?.discardCandidate()
        persistCheckpoint()
        updateTimers()
        publish(force: true)
    }

    private func healthStateChanged(_ state: HKWorkoutSessionState, from previous: HKWorkoutSessionState) {
        switch state {
        case .paused:
            if status == .running { setPaused() }
        case .running:
            if status == .paused, previous == .paused {
                resumeTracking()
            }
        case .stopped:
            if beginFinish(interrupted: true) { workoutNotice = "Apple Health stopped this workout." }
        default: break
        }
    }

    private func healthFailed(_ error: Error) {
        workoutNotice = error.localizedDescription
        guard beginFinish(interrupted: true) else { return }
        complete(with: receivedMetrics, error: error)
    }

    @discardableResult
    private func beginFinish(interrupted: Bool) -> Bool {
        guard status == .running || status == .paused else { return false }
        run?.finish(at: .now, uptime: uptime, interrupted: interrupted)
        resetHeartRateAlert()
        persistCheckpoint()
        stopCapture()
        screen = .live
        updateTimers()
        publish(force: true)
        return true
    }

    private func complete(with metrics: WorkoutHealthService.Metrics, error: Error?) {
        guard let result = run?.complete(averageHeartRate: metrics.averageHeartRate, activeEnergy: metrics.activeEnergy) else { return }
        ticker?.cancel()
        ticker = nil
        summary = result
        if let error { workoutNotice = "Workout couldn’t be saved to Apple Health. \(error.localizedDescription)" }
        screen = .summary
        if !simulated {
            saveNeedsRetry = true
            try? checkpointStore?.save(.completed(result))
            retrySave()
        }
    }

    private func startTicker() {
        ticker = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, run != nil else { return }
                let restEnded = run?.tick(at: uptime) == true
                if restEnded || (status == .running && uptime - lastCheckpointAt >= 15) {
                    persistCheckpoint()
                }
                if restEnded, !simulated { WKInterfaceDevice.current().play(.notification) }
                refreshHeartRate(at: .now)
                updateTimers()
                publish(force: restEnded)
            }
        }
    }

    private func updateHealthMetrics(_ metrics: WorkoutHealthService.Metrics) {
        receivedMetrics = metrics
        activeEnergy = metrics.activeEnergy
        let now = Date()
        if status == .running, let limit = heartRateAlertLimit, let bpm = metrics.heartRate,
           let measuredAt = metrics.heartRateMeasuredAt {
            heartRateAlert.ingest(bpm, measuredAt: measuredAt, at: now, limit: limit)
        }
        refreshHeartRate(at: now)
    }

    private func refreshHeartRate(at now: Date) {
        let isFresh = receivedMetrics.heartRateMeasuredAt.map { WorkoutHeartRateAlert.isFresh($0, at: now) } ?? false
        let current = isFresh ? receivedMetrics.heartRate : nil
        if heartRate != current { heartRate = current }
        heartRateAlert.expire(at: now)
        if heartRateAlertActive != heartRateAlert.isActive { heartRateAlertActive = heartRateAlert.isActive }
    }

    private func resetHeartRateAlert() {
        heartRateAlert.reset(at: .now)
        heartRateAlertActive = false
    }

    private func updateTimers() {
        let now = uptime
        elapsed = run?.elapsed(at: now) ?? elapsed
        restRemaining = run?.remainingRest(at: now) ?? 0
    }

    private func publish(force: Bool = false) {
        guard !simulated, !needsHealthRecovery else { return }
        if let status, !status.isTerminal {
            guard force || uptime - lastPublished >= (connection == .reachable ? 0.9 : 4.9) else { return }
            if let run, run.sequence >= reservedSequence {
                persistCheckpoint()
                if reservedSequence != 0 && run.sequence >= reservedSequence { return }
            }
            if let snapshot = run?.snapshot(at: .now, uptime: uptime, heartRate: heartRate, activeEnergy: activeEnergy) {
                lastPublished = uptime
                transport.publish(snapshot)
            }
        } else if force, !saveNeedsRetry {
            // The archive is also the source of the terminal state after a relaunch.
            if let completed = summary ?? archive?.workouts.first {
                transport.publish(completed.terminalSnapshot)
            }
        }
    }

    private func loadArchive() {
        if archive != nil { return }
        do {
            archive = try WorkoutArchive(file: ArchiveLocation.workouts())
            storageNotice = nil
        } catch {
            storageNotice = "Workout storage is unavailable. MoveMatch will retry when reopened."
        }
    }

    private func loadRoutines() {
        guard routineLibrary == nil else { return }
        do {
            routineLibrary = try RoutineLibrary(file: ArchiveLocation.routines())
            routineNotice = nil
        } catch {
            routineNotice = "Downloaded routines couldn’t open. Quick Workout is available."
        }
    }

    private func receiveRoutines(_ catalog: RoutineCatalog) {
        guard catalog.isValid, catalog.updatedAt > (pendingCatalog?.updatedAt ?? .distantPast) else {
            syncRoutines()
            return
        }
        pendingCatalog = catalog
        syncRoutines()
    }

    private func syncRoutines() {
        loadRoutines()
        guard routineLibrary != nil else { return }
        if let pendingCatalog {
            do {
                try routineLibrary?.receive(pendingCatalog)
                self.pendingCatalog = nil
                routineNotice = nil
                if selectedRoutine == nil { selectedRoutineID = nil }
            } catch {
                routineNotice = "Couldn’t save the downloaded routines. MoveMatch will retry."
                return
            }
        }
        if let revision = routineLibrary?.catalog.updatedAt, revision != .distantPast {
            transport.acknowledgeRoutines(revision)
        }
    }

    private func linkChanged() {
        guard connection != transport.link else { return }
        connection = transport.link
        syncRoutines()
        queuePending()
        publish(force: true)
    }

    private func queuePending() {
        for workout in archive?.pending ?? [] { transport.enqueue(workout) }
    }

    private func receiveCorrection(_ workout: WorkoutSummary) {
        guard let revision = workout.correctionRevision, revision > 0 else { return }
        loadArchive()
        guard archive != nil else { return }
        do {
            try archive?.applyCorrection(workout)
            if summary?.id == workout.id { summary = archive?.workout(workout.id) }
            transport.acknowledgeCorrection(workout.id, revision: revision)
        } catch {
            storageNotice = "The iPhone workout correction couldn’t be saved on Watch."
        }
    }

    private func recordReceipt(_ id: UUID) {
        do { try archive?.acknowledge(id) }
        catch { storageNotice = "The iPhone receipt couldn’t be saved. MoveMatch will retry syncing." }
    }
}
