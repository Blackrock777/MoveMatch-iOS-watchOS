import MoveMatchCore
import SwiftUI

struct PhoneRootView: View {
    private enum SectionTab { case dashboard, live, history, progress, routines }
    let model: PhoneWorkoutModel
    @State private var tab = SectionTab.dashboard
    @State private var showPrivacy = false

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { dashboard }
                .tabItem { Label("Dashboard", systemImage: "square.grid.2x2") }
                .tag(SectionTab.dashboard)
            NavigationStack { live }
                .tabItem { Label("Live Workout", systemImage: "waveform.path") }
                .tag(SectionTab.live)
            NavigationStack { history }
                .tabItem { Label("History", systemImage: "clock") }
                .tag(SectionTab.history)
            NavigationStack { PhoneProgressView(workouts: model.workouts) }
                .tabItem { Label("Progress", systemImage: "chart.bar.xaxis") }
                .tag(SectionTab.progress)
            NavigationStack { PhoneRoutinesView(model: model) }
                .tabItem { Label("Routines", systemImage: "list.bullet.clipboard") }
                .tag(SectionTab.routines)
        }
        .tint(Color(red: 0.02, green: 0.48, blue: 0.61))
    }

    private var dashboard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: "dumbbell.fill")
                        .imageScale(.large)
                        .font(.title2)
                        .foregroundStyle(.cyan)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Strength workouts").font(.title.bold())
                        Text("Start a workout on Apple Watch to count reps and follow your progress here.")
                            .foregroundStyle(.white.opacity(0.82))
                    }
                    Button {
                        tab = .live
                    } label: {
                        Label("View Live Workout", systemImage: "waveform.path")
                            .fontWeight(.semibold)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)
                    .foregroundStyle(Color(red: 0.03, green: 0.15, blue: 0.22))
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(.white)
                .background(
                    LinearGradient(colors: [.init(red: 0.035, green: 0.09, blue: 0.15),
                                            .init(red: 0.04, green: 0.24, blue: 0.29)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 24)
                )

                connectionCard
                activitySummary
                storageError
                VStack(alignment: .leading, spacing: 11) {
                    Text("Latest workout").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    if let newest = model.latest {
                        NavigationLink {
                            WorkoutDetails(workout: newest)
                        } label: {
                            WorkoutRow(workout: newest, showDisclosure: true)
                                .foregroundStyle(.primary)
                                .padding(16)
                                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Label("Your completed workouts will appear here.", systemImage: "clock")
                            .foregroundStyle(.secondary)
                    }
                }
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
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func activityMetrics(today: WorkoutActivity, total: WorkoutActivity) -> some View {
        Group {
            WorkoutMetric(title: "Sessions today", value: today.sessions.formatted(), symbol: "checkmark.circle")
            WorkoutMetric(title: "Reps today", value: today.reps.formatted(), symbol: "dumbbell")
            WorkoutMetric(title: "Total reps", value: total.reps.formatted(), symbol: "sum")
        }
    }

    private var connectionCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: model.link.icon)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Apple Watch").font(.headline)
                Text(model.link.title).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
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
                        ContentUnavailableView(
                            "Waiting for a workout", systemImage: "applewatch",
                            description: Text("Start a workout on Apple Watch to follow your sets and rest times here.")
                        )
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
                .frame(maxWidth: 206)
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
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 22))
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
        }
    }

    private func finishedCard(_ snapshot: WorkoutSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(snapshot.state.title, systemImage: "flag.checkered").font(.headline)
            Text("\(snapshot.reps) of \(WorkoutDisplay.repetitions(snapshot.targetReps)) · \(WorkoutDisplay.duration(snapshot.elapsed))")
            if let completed = model.workouts.first(where: { $0.id == snapshot.id }) {
                NavigationLink("View workout details") { WorkoutDetails(workout: completed) }
            } else {
                Text("Waiting for the completed workout to sync.").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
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
                            WorkoutDetails(workout: workout)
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
                } else if workout.exercise.isExperimental {
                    Text("Experimental")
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
    let workout: WorkoutSummary

    var body: some View {
        List {
            Section {
                Label(workout.completion.title, systemImage: workout.completion == .goalReached ? "checkmark.circle.fill" : "flag.checkered")
                    .font(.headline)
                LabeledContent("Started", value: workout.startedAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Ended", value: workout.endedAt.formatted(date: .abbreviated, time: .shortened))
            }
            Section("Metrics") {
                LabeledContent("Repetitions", value: "\(workout.reps) of \(workout.targetReps)")
                LabeledContent("Sets started", value: "\(workout.recordedSets.count) of \(workout.plannedSetCount ?? workout.recordedSets.count)")
                LabeledContent("Duration", value: WorkoutDisplay.duration(workout.duration))
                LabeledContent("Avg. heart rate", value: WorkoutDisplay.heartRate(workout.averageHeartRate))
                LabeledContent("Active energy", value: WorkoutDisplay.energy(workout.activeEnergy))
            }
            Section("Set breakdown") {
                ForEach(workout.recordedSets) { set in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Set \(set.position) · \(set.exercise.selectionTitle)").font(.headline)
                        Text("\(set.reps) of \(WorkoutDisplay.repetitions(set.targetReps))").foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    if let analysis = set.movementAnalysis {
                        SetMotionInsightsView(analysis: analysis)
                    }
                }
            }
        }
        .navigationTitle(workout.displayName)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SetMotionInsightsView: View {
    let analysis: MovementAnalysisSummary

    var body: some View {
        DisclosureGroup("Motion insights · Experimental") {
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
