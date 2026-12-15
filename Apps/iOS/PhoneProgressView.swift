import Charts
import MoveMatchCore
import SwiftUI

struct PhoneProgressView: View {
    let workouts: [WorkoutSummary]
    @State private var period = WorkoutAnalytics.Period.daily
    @State private var exercise: Exercise?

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
