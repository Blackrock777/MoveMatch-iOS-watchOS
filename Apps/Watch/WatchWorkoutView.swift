import SwiftUI
import MoveMatchCore

struct WatchWorkoutView: View {
    private enum LoadSlot: String, Identifiable {
        case setup, current, next
        var id: String { rawValue }
    }

    @Bindable var model: WatchWorkoutModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var confirmFinish = false
    @State private var showGuide = false
    @State private var editLoad: LoadSlot?
    @State private var editHeartRateAlert = false
    #if DEBUG
    @State private var showDiagnostics = false
    #endif

    private var canLogTarget: Bool {
        !model.countsWithMotion && model.reps == 0
    }

    private var showsSetAction: Bool {
        model.screen == .live && model.status == .running && model.setPhase == .lifting && !model.heartRateAlertActive
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                switch model.screen {
                case .home: home
                case .calibration: calibration
                case .live: workout
                case .summary: summary
                }
                if let notice = model.notice {
                    Label(notice, systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                #if DEBUG
                if model.screen != .summary && !model.simulated {
                    Button("Sensor Debug", systemImage: "waveform.path") { showDiagnostics = true }
                        .buttonStyle(.borderless)
                        .font(.footnote)
                }
                #endif
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 8)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if model.heartRateAlertActive, let limit = model.heartRateAlertLimit {
                heartRateWarning(limit: limit)
            }
        }
        .sensoryFeedback(.warning, trigger: model.heartRateAlertActive) { wasActive, isActive in
            !wasActive && isActive
        }
        .onChange(of: model.heartRateAlertActive) { _, active in
            if active {
                AccessibilityNotification.Announcement("Heart rate above your alert limit. Pause Workout is available.").post()
            }
        }
        .navigationTitle(model.screen == .live ? "Workout" : "MoveMatch")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.status == .paused || (model.status == .running && (!showsSetAction || model.nextExercise != nil || canLogTarget)) {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Finish Workout", systemImage: "stop.circle") { confirmFinish = true }
                        .labelStyle(.iconOnly)
                        .disabled(model.busy)
                }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint(.cyan)
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { model.refreshConnection() }
            if phase == .background { model.enteredBackground() }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(45)) } catch { return }
                model.refreshConnection()
            }
        }
        #if DEBUG && targetEnvironment(simulator)
        .onAppear {
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--synthetic-gym-demo") {
                model.startDemo(shortRestDemo: true)
            } else if arguments.contains("--synthetic-demo") {
                model.startDemo()
            }
        }
        #endif
        .confirmationDialog("Finish this workout?", isPresented: $confirmFinish, titleVisibility: .visible) {
            Button("Finish Workout") { model.finish() }
            Button("Keep Going", role: .cancel) {}
        }
        .sheet(isPresented: $showGuide) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(model.exercise.name).font(.headline)
                    Text(model.exercise.guide.setup)
                    Text(model.exercise.guide.movement)
                    Text(model.exercise.guide.finish)
                }
                .font(.footnote)
                .padding()
            }
        }
        .sheet(item: $editLoad) { slot in
            let current = switch slot {
            case .setup: model.manualBlock.load
            case .current: model.load
            case .next: model.nextLoad
            }
            let exercise = slot == .next ? model.nextExercise ?? model.exercise : model.exercise
            let previous = model.lastLoadedSet(for: exercise, basis: current?.basis)?.load
            WatchLoadEditor(load: current, previous: previous, title: slot == .next ? "Next Set Weight" : "Weight") { load in
                switch slot {
                case .setup: model.manualBlock.load = load
                case .current: model.setLoad(load)
                case .next: model.setNextLoad(load)
                }
            }
        }
        .sheet(isPresented: $editHeartRateAlert) {
            WatchHeartRateAlertEditor(limit: model.heartRateAlertLimit, onSave: model.setHeartRateAlertLimit)
        }
        #if DEBUG
        .sheet(isPresented: $showDiagnostics) {
            WatchDiagnostics(model: model)
        }
        #endif
    }

    private var home: some View {
        Group {
            let previous = model.lastWorkoutToRepeat
            if let previous {
                repeatWorkoutButton(previous)
            }
            if !model.routines.isEmpty {
                Picker("Workout", selection: $model.selectedRoutineID) {
                    Text("Quick Workout").tag(nil as UUID?)
                    ForEach(model.routines) { routine in
                        Text(routine.name).tag(Optional(routine.id))
                    }
                }
                .disabled(model.busy)
            }
            if let routine = model.selectedRoutine {
                ForEach(Array(routine.blocks.enumerated()), id: \.offset) { _, block in
                    Text("\(block.exercise.selectionTitle) · \(block.sets) × \(block.reps)")
                        .font(.caption)
                    if let tempo = block.tempo { Text(tempo.cue).font(.caption2) }
                    if let load = block.load {
                        Text(WorkoutDisplay.load(load)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            } else {
                Picker("Exercise", selection: $model.manualBlock.exercise) {
                    ForEach(Exercise.allCases, id: \.self) { exercise in
                        Text(exercise.selectionTitle).tag(exercise)
                    }
                }
                .pickerStyle(.navigationLink)
                .onChange(of: model.manualBlock.exercise) { _, _ in
                    model.manualBlock.load = nil
                }
                .disabled(model.busy)
                quickWorkoutOptions
            }
            let start = Button("Start Workout", systemImage: "play.fill") { model.prepare() }.disabled(model.busy)
            if previous == nil {
                start.buttonStyle(.borderedProminent)
            } else {
                start
            }
            if model.busy { ProgressView("Preparing…") }
            Button("How to", systemImage: "book") { showGuide = true }
                .disabled(model.busy)
            Button {
                editHeartRateAlert = true
            } label: {
                Label {
                    VStack(alignment: .leading) {
                        Text("Heart Rate Alert")
                        Text(model.heartRateAlertLimit.map { "\($0) bpm" } ?? "Off")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "heart.circle")
                }
            }
            .disabled(model.busy)
            if model.exercise.usesMotion || model.selectedRoutine?.blocks.contains(where: { $0.exercise.usesMotion }) == true {
                Toggle("Motion Insights", isOn: $model.includeMotionInsights)
                    .font(.footnote)
                    .accessibilityHint("Estimates wrist range and tempo")
                    .disabled(model.busy)
                if model.includeMotionInsights {
                    Text("Estimates wrist range and tempo.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Label(model.connection.title, systemImage: model.connection.icon)
                .font(.footnote)
                .foregroundStyle(.secondary)
            #if DEBUG && targetEnvironment(simulator)
            Button("Synthetic Demo", systemImage: "play.rectangle") { model.startDemo() }
                .buttonStyle(.bordered)
                .disabled(model.busy)
            #endif
        }
    }

    private func repeatWorkoutButton(_ workout: WorkoutSummary) -> some View {
        let blocks = workout.repeatBlocks
        let setCount = blocks.reduce(0) { $0 + $1.sets }
        return VStack(alignment: .leading, spacing: 5) {
            Text(workout.displayName)
                .font(.headline)
                .lineLimit(1)
            Text(WorkoutDisplay.sets(setCount))
                .font(.caption2)
                .foregroundStyle(.secondary)
            if let load = blocks.first?.load {
                Text("First · \(WorkoutDisplay.load(load))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Button {
                model.repeatLastWorkout()
            } label: {
                Label("Repeat Workout", systemImage: "arrow.clockwise")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.black)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityHint("Repeat your last finished workout")
            .disabled(model.busy || setCount == 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var quickWorkoutOptions: some View {
        VStack(spacing: 8) {
            WatchValueControl(title: "Sets", value: $model.manualBlock.sets, range: WorkoutBlock.setRange)
            WatchValueControl(title: "Reps", value: $model.manualBlock.reps, range: WorkoutBlock.repRange)
            if model.manualBlock.sets > 1 {
                WatchValueControl(title: "Rest · seconds", value: $model.manualBlock.restSeconds,
                                  range: WorkoutBlock.restRange, step: 5)
            }
            weightButton(model.manualBlock.load, slot: .setup)
        }
        .disabled(model.busy)
    }

    private var calibration: some View {
        Group {
            Label("Calibrate", systemImage: "scope")
                .font(.headline)
                .foregroundStyle(.cyan)
            Text(model.exercise.selectionTitle).font(.caption).foregroundStyle(.secondary)
            Text(model.calibrationStep.title(for: model.exercise)).font(.headline)
            Text(model.calibrationStep.instruction(for: model.exercise)).font(.footnote)
            if model.capturing {
                ProgressView(value: model.poseProgress)
                    .accessibilityLabel("Hold your wrist still")
            }
            Button(model.calibrationStep.action) { model.calibrationAction() }
                .buttonStyle(.borderedProminent)
                .disabled(model.capturing || model.busy || model.status == .paused)
            Button("Count Manually", systemImage: "hand.tap") { model.useManualCounting() }
                .disabled(model.busy)
            if model.busy { ProgressView("Starting…") }
            if model.status == .paused {
                Button("Resume", systemImage: "play.fill") { model.resume() }
            }
            if model.isCalibratingWorkout {
                Button("Finish Workout") { confirmFinish = true }
            } else {
                Button("Cancel", role: .cancel) { model.cancelCalibration() }
                    .disabled(model.busy)
            }
        }
    }

    private var workout: some View {
        Group {
            if model.simulated { demoLabel }
            if model.recoveredWorkout {
                Label("Workout recovered", systemImage: "arrow.uturn.backward")
                    .font(.footnote.weight(.semibold))
            }
            Label(model.exercise.selectionTitle, systemImage: "dumbbell.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.cyan)
            if let status = model.status, status != .running {
                Text(status.title).font(.footnote.weight(.semibold))
            }
            if model.status != .finishing, model.setPhase == .resting || model.setPhase == .ready {
                restPanel
            } else {
                workoutCount
                if let tempo = model.tempo {
                    Label(tempo.cue, systemImage: "metronome").font(.caption).foregroundStyle(.cyan)
                }
                if let previous = model.previousSet {
                    lastSetLine(previous, title: model.comparisonTitle)
                }
                if model.countsWithMotion, model.status == .running, let cue = model.movementCue,
                   model.reps == 0 || cue == .waitingForSamples || cue == .returnToStart || cue == .stayInArc {
                    Text(movementInstruction(cue)).font(.caption).foregroundStyle(.secondary)
                }
                if !model.countsWithMotion, model.status == .running {
                    HStack {
                        Button("Subtract one rep", systemImage: "minus.circle") { model.correctReps(by: -1) }
                            .labelStyle(.iconOnly)
                            .disabled(model.reps == 0)
                        Button("Add Rep", systemImage: "plus") { model.correctReps(by: 1) }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            if model.status == .running, model.countsWithMotion || model.setPhase != .lifting {
                HStack(spacing: 12) {
                    Button("Subtract one rep", systemImage: "minus.circle") { model.correctReps(by: -1) }
                        .disabled(model.reps == 0)
                    Button("Add one rep", systemImage: "plus.circle") { model.correctReps(by: 1) }
                }
                .labelStyle(.iconOnly)
                .font(.headline)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) { liveMetrics }
                VStack(alignment: .leading, spacing: 8) { liveMetrics }
            }
            if model.status == .finishing {
                ProgressView("Saving…")
            } else {
                if model.setPhase == .lifting {
                    weightButton(model.load, slot: .current)
                        .disabled(model.busy)
                }
                if model.status == .paused {
                    Button("Resume", systemImage: "play.fill") { model.resume() }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.busy)
                } else {
                    Button("Pause", systemImage: "pause.fill") { model.pause() }
                }
                if model.countsWithMotion, model.setPhase == .lifting {
                    if model.status == .running {
                        Button("Recalibrate", systemImage: "arrow.clockwise") { model.recalibrateCurrentSet() }
                    }
                    Button("Count Manually", systemImage: "hand.tap") { model.useManualCounting() }
                }
            }
        }
    }

    private var workoutCount: some View {
        let stack = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
        return stack {
            RepRing(count: model.reps, goal: model.activeGoal, lineWidth: 5)
                .frame(width: typeSize.isAccessibilitySize ? 114 : 74)
            if model.setCount > 1 || showsSetAction {
                VStack(alignment: .center, spacing: 4) {
                    if model.setCount > 1 {
                        Text("Set \(model.setPosition) of \(model.setCount)")
                            .font(.caption)
                    }
                    if showsSetAction { setAction }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var setAction: some View {
        Group {
            if canLogTarget {
                Button("Log \(model.activeGoal)") { model.logManualTarget() }
                    .accessibilityLabel("Log \(model.activeGoal) reps")
                    .accessibilityHint("Adjust the count before finishing the set.")
                    .disabled(model.busy)
            } else if model.nextExercise != nil {
                Button("Done Set") { model.finishSet() }
                    .disabled(model.reps == 0)
            } else {
                Button("Finish") { confirmFinish = true }
                    .accessibilityLabel("Finish Workout")
            }
        }
        .font(.footnote.weight(.semibold))
        .buttonStyle(.borderedProminent)
    }

    private func movementInstruction(_ cue: MovementDetector.Cue) -> String {
        switch cue {
        case .waitingForSamples: "Waiting for wrist motion"
        case .returnToStart: "Return to your starting pose"
        case .lift: model.exercise.guide.endPose
        case .returnToCount: "Return to the start to count the rep"
        case .stayInArc: "Follow the calibrated path"
        }
    }

    private var restPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Set \(model.setPosition) complete · \(WorkoutDisplay.repetitions(model.reps))")
                .font(.footnote.weight(.semibold))
            if model.setPhase == .resting {
                Text(WorkoutDisplay.duration(ceil(model.restRemaining)))
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .accessibilityLabel("Rest remaining")
                    .accessibilityValue("\(Int(ceil(model.restRemaining))) seconds")
            }
            if let next = model.nextExercise, let target = model.nextTargetReps {
                Text("Next · \(next.name) · \(WorkoutDisplay.repetitions(target))")
                    .font(.caption.bold())
                if let tempo = model.nextTempo { Text(tempo.cue).font(.caption) }
                weightButton(model.nextLoad, slot: .next).disabled(model.busy)
                if let previous = model.previousNextSet {
                    lastSetLine(previous, title: model.comparisonTitle)
                } else if let last = model.lastLoadedSet(for: next, basis: model.nextLoad?.basis) {
                    lastSetLine(last, title: "Last logged")
                }
            }
            if model.status == .running {
                if model.setPhase == .resting {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { restControls }
                        VStack(spacing: 6) { restControls }
                    }
                } else {
                    Button("Begin Set \(model.setPosition + 1)", systemImage: "play.fill") { model.beginNextSet() }
                        .buttonStyle(.borderedProminent)
                }
                Button("Resume This Set", systemImage: "arrow.uturn.backward") { model.reopenSet() }
                    .font(.footnote)
            }
        }
    }

    private func lastSetLine(_ set: RecordedWorkoutSet, title: String) -> some View {
        let result = set.load.map { "\(WorkoutDisplay.load($0)) × \(set.reps)" } ?? WorkoutDisplay.repetitions(set.reps)
        return Text("\(title) · \(result)")
            .font(.caption2)
            .foregroundStyle(.secondary)
    }

    private func weightButton(_ load: WorkoutLoad?, slot: LoadSlot) -> some View {
        let label = slot == .next ? "Next Set Weight" : "Weight"
        let title = load.map { "\(label) · \(WorkoutDisplay.load($0))" } ?? (slot == .next ? label : "Add Weight")
        return Button {
            editLoad = slot
        } label: {
            Label(title, systemImage: "scalemass")
        }
    }

    private var restControls: some View {
        Group {
            Button("Skip", systemImage: "forward.end") { model.skipRest() }
                .accessibilityLabel("Skip rest")
            Button("+15 s") { model.extendRest() }
                .accessibilityLabel("Add 15 seconds to rest")
        }
        .font(.footnote.weight(.semibold))
    }

    private var liveMetrics: some View {
        Group {
            WorkoutMetric(title: "Time", value: WorkoutDisplay.duration(model.elapsed), symbol: "timer")
            WorkoutMetric(title: "Heart rate", value: WorkoutDisplay.heartRate(model.heartRate), symbol: "heart.fill", sensitive: true)
            WorkoutMetric(title: "Active calories", value: WorkoutDisplay.energy(model.activeEnergy), symbol: "flame", sensitive: true)
        }
    }

    private func heartRateWarning(limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Heart rate alert", systemImage: "exclamationmark.triangle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.orange)
            Text("\(WorkoutDisplay.heartRate(model.heartRate)) · Limit \(limit) bpm")
                .font(.caption)
                .privacySensitive()
            Button("Pause Workout", systemImage: "pause.fill") { model.pause() }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 6)
    }

    @ViewBuilder
    private var summary: some View {
        if let result = model.summary {
            if model.simulated { demoLabel }
            Label(result.completion.title, systemImage: result.completion == .goalReached ? "checkmark.circle.fill" : "flag.checkered")
                .font(.headline)
                .foregroundStyle(.cyan)
            WorkoutMetric(title: "Repetitions", value: "\(result.reps) of \(result.targetReps)", symbol: "dumbbell")
            if let planned = result.plannedSetCount, planned > 1 {
                Text("\(result.recordedSets.filter(\.reachedGoal).count) of \(planned) set goals")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            WorkoutMetric(title: "Duration", value: WorkoutDisplay.duration(result.duration), symbol: "timer")
            WorkoutMetric(title: "Avg. heart rate", value: WorkoutDisplay.heartRate(result.averageHeartRate), symbol: "heart.fill", sensitive: true)
            WorkoutMetric(title: "Active calories", value: WorkoutDisplay.energy(result.activeEnergy), symbol: "flame", sensitive: true)
            if result.recordedSets.contains(where: { $0.movementAnalysis != nil }) {
                Text(model.simulated ? "Synthetic motion insights" : "Wrist motion estimates in iPhone history")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !model.simulated {
                Text(model.summarySyncStatus).font(.footnote).foregroundStyle(.secondary)
            }
            if model.saveNeedsRetry {
                Button("Retry Save", systemImage: "arrow.clockwise") { model.retrySave() }
                    .buttonStyle(.borderedProminent)
            } else {
                Button("Done") { model.returnHome() }.buttonStyle(.borderedProminent)
            }
        }
    }

    private var demoLabel: some View {
        Label("Synthetic Motion", systemImage: "play.rectangle")
            .font(.footnote.bold())
            .foregroundStyle(.yellow)
    }
}

private struct WatchHeartRateAlertEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var input: String
    let limit: Int?
    let onSave: (Int?) -> Void

    init(limit: Int?, onSave: @escaping (Int?) -> Void) {
        self.limit = limit
        self.onSave = onSave
        _input = State(initialValue: limit.map(String.init) ?? "")
    }

    private var validLimit: Int? {
        guard let value = Int(input.trimmingCharacters(in: .whitespacesAndNewlines)),
              WorkoutHeartRateAlert.acceptsLimit(value) else { return nil }
        return value
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Limit (bpm)", text: $input)
                Text("Choose a training limit in bpm. The reminder appears when Watch readings stay above it. It can’t tell you if it’s safe to continue.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if limit != nil {
                    Button("Turn Off", role: .destructive) {
                        onSave(nil)
                        dismiss()
                    }
                }
            }
            .navigationTitle("Heart Rate Alert")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let validLimit else { return }
                        onSave(validLimit)
                        dismiss()
                    }
                    .disabled(validLimit == nil)
                }
            }
        }
    }
}

private struct WatchLoadEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: WorkoutLoad
    private let existing: WorkoutLoad?
    private let previous: WorkoutLoad?
    private let onSave: (WorkoutLoad?) -> Void

    let title: String

    init(load: WorkoutLoad?, previous: WorkoutLoad?, title: String, onSave: @escaping (WorkoutLoad?) -> Void) {
        existing = load
        self.previous = previous
        self.title = title
        self.onSave = onSave
        _draft = State(initialValue: load ?? .init(amount: 0, unit: previous?.unit ?? .kilograms,
                                                 basis: previous?.basis ?? .total))
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Weight", value: $draft.amount, format: .number.precision(.fractionLength(0...2)))
                Picker("Unit", selection: $draft.unit) {
                    ForEach(WorkoutLoad.Unit.allCases, id: \.self) { Text($0.symbol).tag($0) }
                }
                Picker("Load", selection: $draft.basis) {
                    ForEach(WorkoutLoad.Basis.allCases, id: \.self) { Text(WorkoutDisplay.loadBasis($0)).tag($0) }
                }
                if let previous {
                    Button("Use \(WorkoutDisplay.load(previous))") { draft = previous }
                }
                if existing != nil {
                    Button("Clear Weight", role: .destructive) {
                        onSave(nil)
                        dismiss()
                    }
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(draft)
                        dismiss()
                    }
                    .disabled(!draft.isValid)
                }
            }
        }
    }
}

private struct WatchValueControl: View {
    let title: LocalizedStringKey
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                adjustmentButton("Decrease \(Text(title))", symbol: "minus") {
                    value = max(range.lowerBound, value - step)
                }
                .disabled(value <= range.lowerBound)
                Text(value, format: .number)
                    .font(.title3.bold())
                    .monospacedDigit()
                    .frame(maxWidth: .infinity)
                adjustmentButton("Increase \(Text(title))", symbol: "plus") {
                    value = min(range.upperBound, value + step)
                }
                .disabled(value >= range.upperBound)
            }
        }
        .padding(10)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func adjustmentButton(_ label: LocalizedStringKey, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.08), in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

#if DEBUG
private struct WatchDiagnostics: View {
    @Bindable var model: WatchWorkoutModel

    var body: some View {
        NavigationStack {
            List {
                if let sample = model.debugSample {
                    Section("Live sensors") {
                        Text("Time \(sample.time.formatted(.number.precision(.fractionLength(2)))) s")
                        vector("Acceleration (g)", sample.acceleration)
                        vector("Rotation (rad/s)", sample.rotation)
                        vector("Roll, pitch, yaw (rad)", sample.attitude)
                        vector("Gravity (g)", sample.gravity)
                        if let progress = model.debugProgress {
                            Text("Arc \(progress, format: .percent.precision(.fractionLength(0)))")
                        }
                        if let phase = model.debugPhase { Text("Detector \(phase)") }
                    }
                } else {
                    Text("Sensors are paused or waiting for samples.")
                }
                if model.exercise == .bicepCurl {
                    Section("Curl thresholds") {
                        slider("Bottom", value: $model.tuning.bottomThreshold, range: 0.08...0.28)
                        slider("Top", value: $model.tuning.topThreshold, range: 0.60...0.95)
                        slider("Hysteresis", value: $model.tuning.hysteresis, range: 0.04...0.15)
                        Button("Reset thresholds") { model.tuning = .init() }
                    }
                }
                Section("Next sensor start") {
                    Picker("Sample rate", selection: $model.sampleRate) {
                        Text("25 Hz").tag(25.0)
                        Text("40 Hz").tag(40.0)
                        Text("50 Hz").tag(50.0)
                    }
                }
            }
            .navigationTitle("Sensor Debug")
            .onAppear { model.beginDiagnostics() }
            .onDisappear { model.endDiagnostics() }
        }
    }

    private func vector(_ title: String, _ vector: Vector3) -> some View {
        VStack(alignment: .leading) {
            Text(title)
            Text([vector.x, vector.y, vector.z].map {
                $0.formatted(.number.precision(.fractionLength(2)))
            }.joined(separator: " / "))
            .monospacedDigit()
        }
        .font(.footnote)
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading) {
            Text("\(title) \(value.wrappedValue, format: .percent.precision(.fractionLength(0)))")
            Slider(value: value, in: range, step: 0.01) { Text(title) }
        }
    }
}
#endif
