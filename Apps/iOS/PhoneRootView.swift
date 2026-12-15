import Charts
import MoveMatchCore
import SwiftUI

struct PhoneRootView: View {
    private enum SectionTab { case dashboard, live, history }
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
                        Text("Bicep Curl").font(.title.bold())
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
                            liveMetrics(snapshot, isFresh: model.isFresh(at: context.date))
                        }
                    } else {
                        ContentUnavailableView(
                            "Waiting for a workout", systemImage: "applewatch",
                            description: Text("Start Bicep Curl on your Apple Watch. Keep MoveMatch open here to see updates when available.")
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

    private func liveMetrics(_ snapshot: WorkoutSnapshot, isFresh: Bool) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(snapshot.exercise.name).font(.title2.bold())
            Label(isFresh ? snapshot.state.title : "Waiting for Watch updates",
                  systemImage: isFresh ? "waveform.path" : "clock")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isFresh ? Color.accentColor : .secondary)
            if (!isFresh || model.link != .reachable), let received = model.lastReceived {
                Text("Last update received at \(received.formatted(date: .omitted, time: .standard))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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

    private func workoutMetrics(_ snapshot: WorkoutSnapshot) -> some View {
        Group {
            WorkoutMetric(title: "Time", value: WorkoutDisplay.duration(snapshot.elapsed), symbol: "timer")
            WorkoutMetric(title: "Heart rate", value: WorkoutDisplay.heartRate(snapshot.heartRate), symbol: "heart.fill")
        }
    }

    private func finishedCard(_ snapshot: WorkoutSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(snapshot.state.title, systemImage: "flag.checkered").font(.headline)
            Text("\(snapshot.reps) of \(snapshot.targetReps) reps · \(WorkoutDisplay.duration(snapshot.elapsed))")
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
                if model.workouts.count >= 3 {
                    Section("Reps in recent workouts") {
                        RepetitionChart(workouts: Array(model.workouts.prefix(7).reversed()))
                    }
                }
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
                Text(workout.exercise.name).font(.headline)
                Text(workout.startedAt.formatted(date: .abbreviated, time: .shortened))
                Text("\(workout.reps) reps · \(WorkoutDisplay.duration(workout.duration))")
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
                LabeledContent("Duration", value: WorkoutDisplay.duration(workout.duration))
                LabeledContent("Avg. heart rate", value: WorkoutDisplay.heartRate(workout.averageHeartRate))
                LabeledContent("Active energy", value: WorkoutDisplay.energy(workout.activeEnergy))
            }
        }
        .navigationTitle(workout.exercise.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct RepetitionChart: View {
    let workouts: [WorkoutSummary]

    var body: some View {
        Chart(Array(workouts.enumerated()), id: \.element.id) { index, workout in
            BarMark(x: .value("Workout", index + 1), y: .value("Repetitions", workout.reps))
                .foregroundStyle(Color.accentColor.gradient)
                .cornerRadius(4)
                .accessibilityLabel(workout.startedAt.formatted(date: .abbreviated, time: .shortened))
                .accessibilityValue("\(workout.reps) repetitions")
        }
        .chartXAxis(.hidden)
        .frame(height: 130)
        .accessibilityLabel("Repetition history, oldest to newest")
    }
}
