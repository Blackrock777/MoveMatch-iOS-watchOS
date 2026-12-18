import Charts
import MoveMatchCore
import SwiftUI

struct PhoneProgressView: View {
    let workouts: [WorkoutSummary]
    @State private var period = WorkoutAnalytics.Period.daily
    @State private var exercise: Exercise?
    @State private var comparisonReps: Int?

    var body: some View {
        List {
            if workouts.isEmpty {
                ContentUnavailableView(
                    "No progress yet", systemImage: "chart.bar.xaxis",
                    description: Text("Complete a workout on Apple Watch to see your activity here.")
                )
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
                Section {
                    Picker("Exercise", selection: $exercise) {
                        Text("All exercises").tag(nil as Exercise?)
                        ForEach(Exercise.allCases, id: \.self) { item in
                            Text(item.selectionTitle).tag(Optional(item))
                        }
                    }
                    .onChange(of: exercise) { _, _ in comparisonReps = nil }
                }
                strengthProgress
                Section("Activity") {
                    Picker("Period", selection: $period) {
                        Text("Daily").tag(WorkoutAnalytics.Period.daily)
                        Text("Weekly").tag(WorkoutAnalytics.Period.weekly)
                    }
                    .pickerStyle(.segmented)
                    Text(period == .daily ? "Last 7 days" : "Last 8 calendar weeks")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                charts
            }
        }
        .navigationTitle("Progress")
    }

    private var strengthProgress: some View {
        Section("Strength progress") {
            if let automatic = WorkoutAnalytics.strengthProgress(workouts, exercise: exercise) {
                let selection = comparisonReps.flatMap { automatic.repOptions.contains($0) ? $0 : nil }
                let progress = selection.flatMap {
                    WorkoutAnalytics.strengthProgress(workouts, exercise: automatic.exercise, reps: $0)
                } ?? automatic
                let latest = progress.latest
                let unit = latest.load.unit
                let basis = latest.load.basis == .perHand ? "Weight per hand" : "Total weight"
                VStack(alignment: .leading, spacing: 4) {
                    Text(progress.exercise.name).font(.headline)
                    Text("Best weight at \(WorkoutDisplay.repetitions(progress.reps)) · \(basis)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if automatic.repOptions.count > 1 {
                    Picker("Rep count", selection: Binding(get: { selection }, set: { comparisonReps = $0 })) {
                        Text("Best match").tag(nil as Int?)
                        ForEach(automatic.repOptions, id: \.self) { count in
                            Text(WorkoutDisplay.repetitions(count)).tag(Optional(count))
                        }
                    }
                }
                strengthSet(latest, title: "Latest match")
                if let previous = progress.previous.first {
                    strengthSet(previous, title: "Previous match")
                    let difference = latest.load.amount - previous.load.amount(in: unit)
                    let absolute = abs(difference).formatted(.number.precision(.fractionLength(0...2)))
                    Text(abs(difference) < 0.005 ? "Same weight" :
                        "\(absolute) \(unit.symbol) \(difference > 0 ? "heavier" : "lighter")")
                        .font(.subheadline.weight(.semibold))
                    if progress.previous.count >= 2 {
                        StrengthProgressChart(sessions: Array(progress.previous.reversed()) + [latest], unit: unit)
                    }
                } else {
                    Text("Log another session with the same rep count and weight basis to compare.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let comparison = progress.sameWeight, comparison.latest != comparison.previous {
                    LabeledContent {
                        Text("\(comparison.previous) → \(comparison.latest) reps")
                            .font(.subheadline.weight(.semibold))
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("At \(WorkoutDisplay.load(latest.load))")
                            Text("Since \(comparison.previousDate.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Text("Log a weight on Apple Watch to compare sets for \(exercise?.name ?? "an exercise").")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func strengthSet(_ session: WorkoutAnalytics.StrengthProgress.Session, title: String) -> some View {
        LabeledContent {
            Text(WorkoutDisplay.load(session.load)).font(.subheadline.weight(.semibold))
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                Text(session.endedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var charts: some View {
        let buckets = WorkoutAnalytics.buckets(workouts, period: period, exercise: exercise, through: .now)
        let sessionCount = buckets.reduce(0) { $0 + $1.activity.sessions }
        if sessionCount == 0 {
            ContentUnavailableView("No sessions in this period", systemImage: "calendar")
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        } else {
            Section("Repetitions") {
                ActivityChart(buckets: buckets, period: period, metric: .reps)
            }
            Section("Workout frequency") {
                ActivityChart(buckets: buckets, period: period, metric: .sessions)
                Text("\(sessionCount) recorded sessions").font(.footnote).foregroundStyle(.secondary)
            }
            Section("Average workout duration") {
                ActivityChart(buckets: buckets, period: period, metric: .duration)
                let seconds = buckets.reduce(0) { $0 + $1.activity.totalDuration } / Double(sessionCount)
                let caption = exercise == nil ? "Average in this period" : "Average full session containing this exercise"
                LabeledContent(caption, value: WorkoutDisplay.duration(seconds)).font(.footnote)
            }
        }
    }
}

private struct StrengthProgressChart: View {
    let sessions: [WorkoutAnalytics.StrengthProgress.Session]
    let unit: WorkoutLoad.Unit

    var body: some View {
        let points = Array(sessions.enumerated())
        let categories = points.map { String($0.offset) }
        let axisLabels = points.filter { $0.offset == points.count - 1 || $0.offset.isMultiple(of: 3) }
            .map { String($0.offset) }
        let maximum = sessions.map { $0.load.amount(in: unit) }.max() ?? 1

        Chart(points, id: \.element.id) { index, session in
            BarMark(x: .value("Session", String(index)), y: .value("Weight (\(unit.symbol))", session.load.amount(in: unit)))
                .foregroundStyle(Color.accentColor.opacity(index == sessions.count - 1 ? 1 : 0.45))
                .cornerRadius(3)
                .accessibilityLabel(session.endedAt.formatted(date: .abbreviated, time: .shortened))
                .accessibilityValue(WorkoutDisplay.load(session.load))
        }
        .chartXScale(domain: categories)
        .chartYScale(domain: 0...max(1, maximum * 1.15))
        .chartXAxis {
            AxisMarks(values: axisLabels) { value in
                AxisValueLabel {
                    if let category = value.as(String.self), let index = Int(category), sessions.indices.contains(index) {
                        Text(sessions[index].endedAt.formatted(.dateTime.month(.abbreviated).day()))
                    }
                }
            }
        }
        .chartYAxisLabel("Weight (\(unit.symbol))")
        .frame(height: 145)
        .accessibilityLabel("Best weight by session")
    }
}

struct ActivityChart: View {
    enum Metric {
        case reps, sessions, duration

        var title: String {
            switch self {
            case .reps: "Repetitions"
            case .sessions: "Sessions"
            case .duration: "Average minutes"
            }
        }

        func value(_ activity: WorkoutActivity) -> Double? {
            switch self {
            case .reps: Double(activity.reps)
            case .sessions: Double(activity.sessions)
            case .duration: activity.averageDuration.map { $0 / 60 }
            }
        }

        func spoken(_ value: Double) -> String {
            switch self {
            case .reps: "\(Int(value)) repetitions"
            case .sessions: "\(Int(value)) sessions"
            case .duration: WorkoutDisplay.duration(value * 60) + " average duration"
            }
        }
    }

    let buckets: [WorkoutAnalytics.Bucket]
    let period: WorkoutAnalytics.Period
    let metric: Metric

    var body: some View {
        let maximum = buckets.compactMap { metric.value($0.activity) }.max() ?? 1
        let periods = Array(buckets.enumerated())
        let categories = periods.map { String($0.offset) }
        let visibleCategories = period == .daily ? categories : categories.enumerated()
            .filter { $0.offset.isMultiple(of: 2) }
            .map(\.element)

        // Charts expects the mark and axis values to match the categorical scale.
        Chart(periods, id: \.element.id) { index, item in
            if let value = metric.value(item.activity) {
                BarMark(x: .value("Period", String(index)), y: .value(metric.title, value))
                    .foregroundStyle(Color.accentColor.gradient)
                    .cornerRadius(3)
                    .accessibilityLabel(item.start.formatted(date: .abbreviated, time: .omitted))
                    .accessibilityValue(metric.spoken(value))
            }
        }
        .chartXScale(domain: categories)
        .chartYScale(domain: 0...max(1, maximum * 1.15))
        .chartXAxis {
            AxisMarks(values: visibleCategories) { value in
                AxisValueLabel {
                    if let category = value.as(String.self), let index = Int(category),
                       buckets.indices.contains(index) {
                        let date = buckets[index].start
                        Text(period == .daily ? date.formatted(.dateTime.weekday(.narrow))
                             : date.formatted(.dateTime.month(.abbreviated).day()))
                    }
                }
            }
        }
        .frame(height: 135)
        .accessibilityLabel(metric.title)
    }
}
