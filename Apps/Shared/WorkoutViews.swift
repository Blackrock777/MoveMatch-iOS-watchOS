import MoveMatchCore
import SwiftUI

enum WorkoutDisplay {
    static func repetitions(_ value: Int) -> String {
        "\(value.formatted()) \(value == 1 ? "rep" : "reps")"
    }

    static func sets(_ value: Int) -> String {
        "\(value.formatted()) \(value == 1 ? "set" : "sets")"
    }

    static func duration(_ time: TimeInterval) -> String {
        let seconds = Int(max(0, time.rounded(.down)))
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    static func heartRate(_ value: Double?) -> String {
        value.map { "\($0.formatted(.number.precision(.fractionLength(0)))) bpm" } ?? "Unavailable"
    }

    static func energy(_ value: Double?) -> String {
        value.map { "\($0.formatted(.number.precision(.fractionLength(0)))) kcal" } ?? "Unavailable"
    }

    static func load(_ value: WorkoutLoad) -> String {
        let weight = "\(value.amount.formatted(.number.precision(.fractionLength(0...2)))) \(value.unit.symbol)"
        return value.basis == .perHand ? "\(weight) per hand" : weight
    }

    static func loadBasis(_ basis: WorkoutLoad.Basis) -> String {
        basis == .perHand ? "Per hand" : "Total"
    }
}

struct RepRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let count: Int
    let goal: Int
    var lineWidth: CGFloat = 9

    private var progress: Double { min(1, Double(count) / Double(max(1, goal))) }

    var body: some View {
        ZStack {
            Circle().strokeBorder(.cyan.opacity(0.16), lineWidth: lineWidth)
            Circle()
                .inset(by: lineWidth / 2)
                .trim(from: 0, to: progress)
                .stroke(.cyan.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: progress)
            VStack(spacing: 0) {
                Text(count, format: .number)
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .monospacedDigit()
                Text("of \(WorkoutDisplay.repetitions(goal))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Repetitions")
        .accessibilityValue("\(count) of \(goal)")
    }
}

struct WorkoutMetric: View {
    let title: String
    let value: String
    let symbol: String
    var sensitive = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .privacySensitive(sensitive)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
