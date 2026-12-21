import MoveMatchCore
import SwiftUI

struct PhoneRootView: View {
    private enum SectionTab { case dashboard, live, history, progress, routines }
    let model: PhoneWorkoutModel
    @State private var tab = SectionTab.dashboard
    @State private var showPrivacy = false
    @State private var showOnePair = false

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { dashboard }
                .tabItem { Label("Today", systemImage: "square.grid.2x2") }
                .tag(SectionTab.dashboard)
            NavigationStack { live }
                .tabItem { Label("Live", systemImage: "waveform.path") }
                .tag(SectionTab.live)
            NavigationStack { history }
                .tabItem { Label("History", systemImage: "clock") }
                .tag(SectionTab.history)
            NavigationStack { PhoneProgressView(workouts: model.workouts) }
                .tabItem { Label("Progress", systemImage: "chart.bar.xaxis") }
                .tag(SectionTab.progress)
            NavigationStack { PhoneRoutinesView(model: model, showOnePair: $showOnePair) }
                .tabItem { Label("Routines", systemImage: "list.bullet.clipboard") }
                .tag(SectionTab.routines)
        }
        .tint(.cyan)
        .preferredColorScheme(.dark)
    }

    private var dashboard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { dashboardActions }
                    VStack(alignment: .leading, spacing: 10) { dashboardActions }
                }
                unsavedWorkout
                storageError
                VStack(alignment: .leading, spacing: 11) {
                    if let newest = model.latest {
                        Text("Latest saved workout").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                        NavigationLink {
                            WorkoutDetails(initialWorkout: newest, model: model)
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                WorkoutRow(workout: newest, showDisclosure: true)
                                if let improvement = lastWorkoutImprovement(newest) {
                                    Label(improvement, systemImage: "arrow.up.right")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.cyan)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .foregroundStyle(.primary)
                            .padding(16)
                            .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
                        }
                        .buttonStyle(.plain)
                    } else if model.live == nil, model.routineLibrary != nil {
                        firstWorkout
                    }
                }
                connectionCard
                if model.latest != nil { activitySummary }
            }
            .padding()
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("MoveMatch")
        .toolbar {
            Button("Privacy", systemImage: "lock.shield") { showPrivacy = true }
                .labelStyle(.iconOnly)
        }
        .sheet(isPresented: $showPrivacy) { PrivacyView() }
    }

    private var firstWorkout: some View {
        let start = model.routines.isEmpty
        return VStack(alignment: .leading, spacing: 12) {
            Text(start ? "One pair, no bench" : "Your first workout")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(start
                 ? "Enter the weight of one dumbbell to build a squat, press and row routine for your Watch."
                 : "Open MoveMatch on your Watch and choose a synced routine. Your finished sets will appear here.")
                .foregroundStyle(.secondary)
            Button(start ? "Build my routine" : "View routines", systemImage: "dumbbell.fill") {
                showOnePair = start
                tab = .routines
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(.black)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.cyan.opacity(0.10), in: RoundedRectangle(cornerRadius: 18))
    }

    private func lastWorkoutImprovement(_ workout: WorkoutSummary) -> String? {
        for exercise in workout.exercises {
            guard let progress = WorkoutAnalytics.strengthProgress(model.workouts, exercise: exercise),
                  progress.latest.id == workout.id else { continue }
            let load = progress.latest.load
            if let previous = progress.previous.first {
                let change = load.amount - previous.load.amount(in: load.unit)
                if change >= 0.005 {
                    let weight = change.formatted(.number.precision(.fractionLength(0...2)))
                    let basis = load.basis == .perHand ? " per hand" : ""
                    return "\(exercise.name) · \(weight) \(load.unit.symbol)\(basis) heavier for \(WorkoutDisplay.repetitions(progress.reps))"
                }
            }
            if let comparison = progress.sameWeight, comparison.latest > comparison.previous {
                let gain = WorkoutDisplay.repetitions(comparison.latest - comparison.previous)
                return "\(exercise.name) · \(gain) more at \(WorkoutDisplay.load(load))"
            }
        }
        return nil
    }

    @ViewBuilder
    private var unsavedWorkout: some View {
        if let snapshot = model.live,
           !model.workouts.contains(where: { $0.id == snapshot.id }),
           snapshot.state.isTerminal || model.isFresh(at: .now) {
            Button {
                tab = .live
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Label(snapshot.exercise.name, systemImage: "waveform.path").font(.headline)
                    Text(unsavedWorkoutMessage(snapshot.state))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
            }
            .buttonStyle(.plain)
        }
    }

    private func unsavedWorkoutMessage(_ status: WorkoutStatus) -> LocalizedStringKey {
        switch status {
        case .running, .paused: "Finish on Apple Watch to save this workout."
        case .finishing: "Saving on Apple Watch."
        case .finished, .interrupted: "Waiting for the completed workout to sync."
        }
    }

    private var dashboardActions: some View {
        Group {
            Button {
                tab = .live
            } label: {
                Label("Live Workout", systemImage: "waveform.path")
                    .foregroundStyle(.black)
            }
            .buttonStyle(.borderedProminent)
            NavigationLink {
                PhoneExerciseLibrary()
            } label: {
                Label("Exercise Guide", systemImage: "book")
            }
            .buttonStyle(.bordered)
        }
        .fontWeight(.semibold)
    }

    private var activitySummary: some View {
        let calendar = Calendar.current
        let now = Date.now
        let start = calendar.startOfDay(for: now)
        let today = WorkoutAnalytics.summarize(model.workouts, dates: start..<now)
        let total = WorkoutAnalytics.summarize(model.workouts)
        let week = WorkoutAnalytics.buckets(model.workouts, period: .daily, through: now)
        return VStack(alignment: .leading, spacing: 14) {
            Text("Today").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            if today.sessions == 0 {
                Text("No workouts recorded today.").foregroundStyle(.secondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 22) { activityMetrics(today: today, total: total) }
                VStack(alignment: .leading, spacing: 12) { activityMetrics(today: today, total: total) }
            }
            if week.contains(where: { $0.activity.sessions > 0 }) {
                Text("Last 7 days").font(.headline).accessibilityAddTraits(.isHeader)
                ActivityChart(buckets: week, period: .daily, metric: .reps)
                if let first = week.first?.start {
                    ForEach(Exercise.allCases, id: \.self) { exercise in
                        let activity = WorkoutAnalytics.summarize(model.workouts, exercise: exercise, dates: first..<now)
                        if activity.sessions > 0 {
                            LabeledContent(exercise.selectionTitle, value: WorkoutDisplay.repetitions(activity.reps)).font(.subheadline)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
    }

    private func activityMetrics(today: WorkoutActivity, total: WorkoutActivity) -> some View {
        Group {
            WorkoutMetric(title: "Sessions today", value: today.sessions.formatted(), symbol: "checkmark.circle")
            WorkoutMetric(title: "Reps today", value: today.reps.formatted(), symbol: "dumbbell")
            WorkoutMetric(title: "Total reps", value: total.reps.formatted(), symbol: "sum")
        }
    }

    private var connectionCard: some View {
        HStack(spacing: 12) {
            Image(systemName: model.link.icon)
                .font(.title3)
                .foregroundStyle(model.link == .reachable ? Color.cyan : .secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Apple Watch").font(.subheadline.weight(.semibold))
                Text(model.link.title).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Circle()
                .fill(model.link == .reachable ? Color.cyan : Color.secondary)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
        }
        .padding(16)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }

    private var live: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let snapshot = model.live {
                        if snapshot.state.isTerminal {
                            finishedCard(snapshot)
                        } else {
                            liveMetrics(snapshot, date: context.date)
                        }
                    } else {
                        WorkoutReadyCard(connected: model.link == .reachable)
                    }
                    connectionCard
                    storageError
                }
                .padding()
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Live Workout")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func liveMetrics(_ snapshot: WorkoutSnapshot, date: Date) -> some View {
        let isFresh = model.isFresh(at: date)
        return VStack(alignment: .leading, spacing: 18) {
            if let routine = snapshot.routineName {
                Text(routine).font(.subheadline).foregroundStyle(.secondary)
            }
            Text(snapshot.exercise.selectionTitle).font(.title2.bold())
            if let progress = snapshot.setProgress {
                Text("Set \(progress.position) of \(progress.totalSets)").font(.headline)
            }
            if let load = snapshot.load {
                Label(WorkoutDisplay.load(load), systemImage: "scalemass")
                    .font(.subheadline)
            }
            Label(isFresh ? liveStatus(snapshot) : "Waiting for Watch updates",
                  systemImage: isFresh ? "waveform.path" : "clock")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isFresh ? Color.accentColor : .secondary)
            if (!isFresh || model.link != .reachable), let received = model.lastReceived {
                Text("Last update received at \(received.formatted(date: .omitted, time: .standard))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let remaining = snapshot.setProgress?.displayRest(at: date, ticking: isFresh && model.link == .reachable && snapshot.state == .running) {
                WorkoutMetric(title: "Rest remaining", value: WorkoutDisplay.duration(ceil(remaining)), symbol: "hourglass")
            }
            RepRing(count: snapshot.reps, goal: snapshot.targetReps, lineWidth: 13)
                .frame(maxWidth: 250)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 28) { workoutMetrics(snapshot) }
                VStack(alignment: .leading, spacing: 14) { workoutMetrics(snapshot) }
            }
            Text("Pause or finish on Apple Watch.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 22))
    }

    private func liveStatus(_ snapshot: WorkoutSnapshot) -> String {
        guard snapshot.state == .running else { return snapshot.state.title }
        switch snapshot.setProgress?.phase {
        case .resting: return "Resting"
        case .ready: return "Ready for next set"
        case .preparing: return "Calibrating"
        default: return snapshot.state.title
        }
    }

    private func workoutMetrics(_ snapshot: WorkoutSnapshot) -> some View {
        Group {
            WorkoutMetric(title: "Time", value: WorkoutDisplay.duration(snapshot.elapsed), symbol: "timer")
            WorkoutMetric(title: "Heart rate", value: WorkoutDisplay.heartRate(snapshot.heartRate), symbol: "heart.fill")
            WorkoutMetric(title: "Active calories", value: WorkoutDisplay.energy(snapshot.activeEnergy), symbol: "flame")
        }
    }

    private func finishedCard(_ snapshot: WorkoutSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(snapshot.state.title, systemImage: "flag.checkered").font(.headline)
            Text("\(snapshot.reps) of \(WorkoutDisplay.repetitions(snapshot.targetReps)) · \(WorkoutDisplay.duration(snapshot.elapsed))")
            if let activeEnergy = snapshot.activeEnergy {
                Label(WorkoutDisplay.energy(activeEnergy), systemImage: "flame")
                    .accessibilityLabel("Active calories")
                    .accessibilityValue(WorkoutDisplay.energy(activeEnergy))
            }
            if let completed = model.workouts.first(where: { $0.id == snapshot.id }) {
                NavigationLink("View workout details") { WorkoutDetails(initialWorkout: completed, model: model) }
            } else {
                Text("Waiting for the completed workout to sync.").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
    }

    private var history: some View {
        List {
            if model.storageNotice != nil {
                storageError
            }
            if model.workouts.isEmpty {
                ContentUnavailableView(
                    "No workouts yet", systemImage: "dumbbell",
                    description: Text("Finish a workout on Apple Watch. It will appear here after it syncs.")
                )
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
                Section("Workouts") {
                    ForEach(model.workouts) { workout in
                        NavigationLink {
                            WorkoutDetails(initialWorkout: workout, model: model)
                        } label: {
                            WorkoutRow(workout: workout)
                        }
                    }
                }
            }
        }
        .navigationTitle("Workout History")
    }

    @ViewBuilder
    private var storageError: some View {
        if let message = model.storageNotice {
            VStack(alignment: .leading, spacing: 8) {
                Label(message, systemImage: "exclamationmark.circle").font(.footnote)
                Button("Retry History") { model.refresh() }
                    .font(.subheadline.weight(.semibold))
            }
        }
    }
}

private struct WorkoutRow: View {
    let workout: WorkoutSummary
    var showDisclosure = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(workout.displayName).font(.headline).foregroundStyle(.primary)
                if workout.routineName != nil || workout.exercises.count > 1 {
                    Text(workout.exercises.map(\.selectionTitle).joined(separator: " · "))
                }
                Text(workout.startedAt.formatted(date: .abbreviated, time: .shortened))
                Text("\(WorkoutDisplay.sets(workout.recordedSets.count)) · \(WorkoutDisplay.repetitions(workout.reps)) · \(WorkoutDisplay.duration(workout.duration))")
                if let heartRate = workout.averageHeartRate {
                    Text("Avg. \(WorkoutDisplay.heartRate(heartRate))")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            if showDisclosure {
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct WorkoutDetails: View {
    let initialWorkout: WorkoutSummary
    let model: PhoneWorkoutModel
    @State private var editingSet: RecordedWorkoutSet?
    @State private var routineDraft: WorkoutRoutine?

    private var workout: WorkoutSummary {
        model.workouts.first(where: { $0.id == initialWorkout.id }) ?? initialWorkout
    }

    var body: some View {
        let repeatBlocks = workout.repeatBlocks
        let canAddRoutine = model.routineLibrary != nil && model.routines.count < RoutineCatalog.maximumRoutines
        return List {
            Section {
                Label(workout.completion.title, systemImage: workout.completion == .goalReached ? "checkmark.circle.fill" : "flag.checkered")
                    .font(.headline)
                LabeledContent("Started", value: workout.startedAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Ended", value: workout.endedAt.formatted(date: .abbreviated, time: .shortened))
                if model.correctionIsPending(for: workout.id) {
                    Label("Correction saved · Watch sync pending", systemImage: "applewatch")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if !repeatBlocks.isEmpty, canAddRoutine {
                    Button("Save as Routine", systemImage: "list.bullet.clipboard") {
                        routineDraft = WorkoutRoutine(name: workout.displayName, blocks: repeatBlocks)
                    }
                }
            }
            Section("Metrics") {
                LabeledContent("Repetitions", value: "\(workout.reps) of \(workout.targetReps)")
                LabeledContent("Sets started", value: "\(workout.recordedSets.count) of \(workout.plannedSetCount ?? workout.recordedSets.count)")
                LabeledContent("Duration", value: WorkoutDisplay.duration(workout.duration))
                LabeledContent("Avg. heart rate", value: WorkoutDisplay.heartRate(workout.averageHeartRate))
                LabeledContent("Active calories", value: WorkoutDisplay.energy(workout.activeEnergy))
                if workout.activeEnergy != nil {
                    Text("Apple Health estimate for the whole workout.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Set breakdown") {
                ForEach(workout.recordedSets) { set in
                    Button {
                        editingSet = set
                    } label: {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Set \(set.position) · \(set.exercise.selectionTitle)").font(.headline)
                                Text("\(set.reps) of \(WorkoutDisplay.repetitions(set.targetReps))").foregroundStyle(.secondary)
                                if let plan = workout.plannedBlocks, set.position > 0, set.position <= plan.count,
                                   let tempo = plan[set.position - 1].tempo {
                                    Text("Planned · \(tempo.cue)").font(.caption)
                                }
                                if let load = set.load {
                                    Label(WorkoutDisplay.load(load), systemImage: "scalemass")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 12)
                            Image(systemName: "pencil")
                                .foregroundStyle(Color.accentColor)
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(.primary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Edit repetitions and weight")
                    if let sensorReps = set.sensorReps {
                        RepCountCheck(sensorReps: sensorReps)
                    }
                    if let analysis = set.movementAnalysis {
                        SetMotionInsightsView(analysis: analysis)
                    }
                }
            }
        }
        .sheet(item: $editingSet) { set in
            HistorySetEditor(set: set) { reps, load in
                model.correctSet(workoutID: initialWorkout.id, position: set.position, reps: reps, load: load)
            }
        }
        .sheet(item: $routineDraft) { routine in
            RoutineEditor(original: routine, model: model)
        }
        .navigationTitle(workout.displayName)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct HistorySetEditor: View {
    @Environment(\.dismiss) private var dismiss
    let set: RecordedWorkoutSet
    let save: (Int, WorkoutLoad?) -> Bool
    @State private var enteredReps: String
    @State private var recordsWeight: Bool
    @State private var enteredWeight: String
    @State private var unit: WorkoutLoad.Unit
    @State private var basis: WorkoutLoad.Basis
    @State private var saveFailed = false

    init(set: RecordedWorkoutSet, save: @escaping (Int, WorkoutLoad?) -> Bool) {
        self.set = set
        self.save = save
        _enteredReps = State(initialValue: String(set.reps))
        _recordsWeight = State(initialValue: set.load != nil)
        _enteredWeight = State(initialValue: set.load?.amount.formatted(.number.grouping(.never)) ?? "")
        _unit = State(initialValue: set.load?.unit ?? .kilograms)
        _basis = State(initialValue: set.load?.basis ?? .total)
    }

    private var reps: Int? {
        guard let count = Int(enteredReps), set.acceptsCorrectedReps(count) else { return nil }
        return count
    }

    private var load: WorkoutLoad? {
        guard recordsWeight, let amount = try? FloatingPointFormatStyle<Double>.number.parseStrategy.parse(enteredWeight) else {
            return nil
        }
        return .init(amount: amount, unit: unit, basis: basis)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(set.exercise.name) {
                    TextField("Repetitions", text: $enteredReps)
                        .keyboardType(.numberPad)
                    Toggle("Record weight", isOn: $recordsWeight)
                    if recordsWeight {
                        TextField("Weight", text: $enteredWeight)
                            .keyboardType(.decimalPad)
                        Picker("Unit", selection: $unit) {
                            ForEach(WorkoutLoad.Unit.allCases, id: \.self) { Text($0.symbol).tag($0) }
                        }
                        Picker("Load", selection: $basis) {
                            ForEach(WorkoutLoad.Basis.allCases, id: \.self) { Text(WorkoutDisplay.loadBasis($0)).tag($0) }
                        }
                    }
                }
                if saveFailed {
                    Text("Couldn’t save this correction. Try again.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Edit Set \(set.position)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let reps else { return }
                        if save(reps, load) { dismiss() }
                        else { saveFailed = true }
                    }
                    .disabled(reps == nil || (recordsWeight && load?.isValid != true)
                              || (reps == set.reps && load == set.load))
                }
            }
        }
    }
}

private struct SetMotionInsightsView: View {
    let analysis: MovementAnalysisSummary

    var body: some View {
        DisclosureGroup("Wrist motion estimates") {
            LabeledContent("Measured reps", value: analysis.measuredReps.formatted())
            LabeledContent("Partial wrist arcs", value: analysis.partialArcs.formatted())
            if let duration = analysis.averageDuration, let rise = analysis.averageRise,
               let lowering = analysis.averageLowering, let range = analysis.averageRelativeRange {
                LabeledContent("Average measured rep", value: "\(seconds(duration)) s")
                LabeledContent("Average tempo", value: "\(seconds(rise)) s up · \(seconds(lowering)) s down")
                LabeledContent("Average wrist range", value: "\(range.formatted(.percent.precision(.fractionLength(0)))) of calibration")
            }
            if let spread = analysis.relativeRangeSpread {
                LabeledContent("Range variation", value: "\((spread * 100).formatted(.number.precision(.fractionLength(0)))) percentage points")
            }
            Text("Estimates from wrist motion. Counts here reflect sensor detections before any manual corrections.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func seconds(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }
}

private struct WorkoutReadyCard: View {
    let connected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Label("LIVE SESSION", systemImage: "waveform.path")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.cyan)
                Spacer()
                Text("01")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            Image(systemName: "dumbbell.fill")
                .font(.system(.largeTitle, design: .rounded))
                .foregroundStyle(.cyan)
                .padding(20)
                .background(.cyan.opacity(0.1), in: RoundedRectangle(cornerRadius: 24))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                Text(connected ? "Ready when you are." : "Your next set starts here.")
                    .font(.largeTitle.bold())
                    .fixedSize(horizontal: false, vertical: true)
                Text("Choose an exercise on your Watch and start your workout. Your reps, sets and rest will appear here.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider().overlay(.white.opacity(0.06))
            HStack(spacing: 18) {
                Label("Reps", systemImage: "arrow.trianglehead.2.clockwise")
                Label("Sets", systemImage: "square.stack")
                Label("Rest", systemImage: "timer")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 28))
        .overlay {
            RoundedRectangle(cornerRadius: 28)
                .strokeBorder(.white.opacity(0.08), lineWidth: 1)
        }
    }
}

private struct RepCountCheck: View {
    let sensorReps: Int
    @State private var reference = ""

    var body: some View {
        DisclosureGroup("Compare Rep Count") {
            LabeledContent("Watch detected", value: sensorReps.formatted())
            TextField("Repetitions you counted", text: $reference)
                .keyboardType(.numberPad)
            if let manual = Int(reference.trimmingCharacters(in: .whitespacesAndNewlines)), manual >= 0 {
                let difference = sensorReps - manual
                Text(result(for: difference)).font(.subheadline.weight(.semibold))
            }
            Text("Enter a hand tally for this set. Watch detections are counted before any corrections.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func result(for difference: Int) -> String {
        if difference == 0 { return "Counts match" }
        return "Watch counted \(WorkoutDisplay.repetitions(abs(difference))) \(difference > 0 ? "more" : "fewer")"
    }
}
