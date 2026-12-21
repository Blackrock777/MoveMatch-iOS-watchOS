import MoveMatchCore
import SwiftUI

struct PhoneExerciseLibrary: View {
    var body: some View {
        List(Exercise.allCases, id: \.self) { exercise in
            NavigationLink {
                PhoneExerciseGuide(exercise: exercise)
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: exercise.usesMotion ? "applewatch" : "hand.tap")
                        .foregroundStyle(.cyan)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(exercise.name).font(.headline)
                        Text("\(exercise.guide.equipment) · \(exercise.trackingLabel)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 7)
            }
        }
        .navigationTitle("Exercises")
    }
}

struct PhoneExerciseGuide: View {
    let exercise: Exercise
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playbackStarted: Date?
    @State private var stillProgress = 0.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("\(exercise.guide.equipment) · \(exercise.trackingLabel)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)

                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: playbackStarted == nil)) { tick in
                    ExerciseAnimation(exercise: exercise, progress: position(at: tick.date))
                }

                ViewThatFits(in: .horizontal) {
                    HStack {
                        playButton
                        Spacer(minLength: 10)
                        poseButtons
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        playButton
                        poseButtons
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Slider(value: $stillProgress) { Text("Position in movement") } onEditingChanged: { editing in
                    if editing { pausePlayback() }
                }

                VStack(alignment: .leading, spacing: 14) {
                    cue(exercise.guide.startPose, exercise.guide.setup)
                    cue(exercise.guide.endPose, exercise.guide.movement)
                    cue("Return", exercise.guide.finish)
                }
                if exercise.usesMotion {
                    cue("Watch counting", "Wear the Watch on the moving arm. Calibrate both poses with the grip you’ll use during the set. Return to the start to count a rep.")
                } else {
                    cue("Log after the set", "Put the weights down, then tap Log on your Watch to enter the target count. Adjust with minus or plus before you finish the set.")
                }
            }
            .padding()
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: reduceMotion) { _, enabled in
            if enabled { pausePlayback() }
        }
    }

    private var playButton: some View {
        Button(action: togglePlayback) {
            Label(playbackStarted == nil ? "Play" : "Pause",
                  systemImage: playbackStarted == nil ? "play.fill" : "pause.fill")
                .foregroundStyle(.black)
        }
        .buttonStyle(.borderedProminent)
        .disabled(reduceMotion)
    }

    private var poseButtons: some View {
        HStack {
            Button("Start pose") { stop(at: 0) }
            Button("End pose") { stop(at: 1) }
        }
    }

    private func cue(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(detail).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func position(at date: Date) -> Double {
        guard let playbackStarted else { return stillProgress }
        let offset = acos(1 - 2 * stillProgress)
        let angle = max(0, date.timeIntervalSince(playbackStarted)) * (2 * .pi / 4.2) + offset
        return (1 - cos(angle)) / 2
    }

    private func togglePlayback() {
        if playbackStarted == nil { playbackStarted = .now }
        else { pausePlayback() }
    }

    private func pausePlayback() {
        stop(at: position(at: .now))
    }

    private func stop(at position: Double) {
        playbackStarted = nil
        stillProgress = position
    }
}
