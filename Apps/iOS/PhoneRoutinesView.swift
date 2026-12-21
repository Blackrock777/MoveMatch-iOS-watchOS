import MoveMatchCore
import SwiftUI

struct PhoneRoutinesView: View {
    let model: PhoneWorkoutModel
    @Binding var showOnePair: Bool
    @State private var draft: WorkoutRoutine?
    @State private var amount = ""
    @State private var unit = WorkoutLoad.Unit.kilograms
    @State private var sets = 2

    private var canCreate: Bool {
        model.routineLibrary != nil && model.routines.count < RoutineCatalog.maximumRoutines
    }

    private var onePair: WorkoutRoutine? {
        guard let value = try? Double(amount, format: .number.grouping(.never), lenient: false) else { return nil }
        return .onePair(amount: value, unit: unit, sets: sets)
    }

    var body: some View {
        List {
            if let message = model.routineNotice {
                Label(message, systemImage: "exclamationmark.circle").font(.footnote)
            }
            if canCreate {
                Section {
                    DisclosureGroup(isExpanded: $showOnePair) {
                        VStack(alignment: .leading, spacing: 12) {
                            TextField("Weight per dumbbell", text: $amount)
                                .keyboardType(.decimalPad)
                            Picker("Unit", selection: $unit) {
                                ForEach(WorkoutLoad.Unit.allCases, id: \.self) { Text($0.symbol).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 180)
                        }
                        Stepper("Sets per exercise · \(sets)", value: $sets, in: WorkoutBlock.setRange)
                        Text("Hold one dumbbell for squats and both for presses and rows. The draft uses 8 reps and 60 seconds of rest. Edit or remove any exercise before saving.")
                            .font(.footnote).foregroundStyle(.secondary)
                        if !amount.isEmpty && onePair == nil {
                            Text("Enter a weight from 0.25 to 1,000 without thousands separators.").font(.footnote)
                        }
                        Button("Review \(sets * 3) sets", systemImage: "list.bullet.clipboard") {
                            draft = onePair
                        }
                        .disabled(onePair == nil)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Label("One pair, no bench", systemImage: "dumbbell.fill").font(.headline)
                            Text("Goblet squat, floor press and bent-over row")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Quick start")
                } footer: {
                    if model.routines.isEmpty {
                        Text("Save a routine here to use it offline after it syncs to your Watch. Tap + to build your own.")
                    }
                }
            }
            if !model.routines.isEmpty {
                Section {
                    ForEach(model.routines) { routine in
                        Button {
                            draft = routine
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(routine.name).font(.headline)
                                ForEach(Array(routine.blocks.enumerated()), id: \.offset) { _, block in
                                    Text("\(block.exercise.selectionTitle) · \(block.sets) × \(block.reps)")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .combine)
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                model.deleteRoutine(routine.id)
                            }
                        }
                    }
                } footer: {
                    if let status = model.routinesSyncStatus { Text(status) }
                }
            }
        }
        .navigationTitle("Routines")
        .toolbar {
            Button("New Routine", systemImage: "plus") {
                draft = WorkoutRoutine(name: "", blocks: [.init()])
            }
            .disabled(!canCreate)
        }
        .sheet(item: $draft) { original in
            RoutineEditor(original: original, model: model)
        }
    }
}

struct RoutineEditor: View {
    private struct DraftBlock: Identifiable {
        let id = UUID()
        var value: WorkoutBlock
    }

    let original: WorkoutRoutine
    let model: PhoneWorkoutModel
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var blocks: [DraftBlock]

    init(original: WorkoutRoutine, model: PhoneWorkoutModel) {
        self.original = original
        self.model = model
        _name = State(initialValue: original.name)
        _blocks = State(initialValue: original.blocks.map { DraftBlock(value: $0) })
    }

    private var routine: WorkoutRoutine {
        .init(id: original.id, name: name, blocks: blocks.map(\.value))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Routine name", text: $name)
                    if routine.name.count > WorkoutRoutine.maximumNameLength {
                        Text("Use up to \(WorkoutRoutine.maximumNameLength) characters.").font(.footnote)
                    }
                }
                if blocks.contains(where: { $0.value.load?.isValid == true }) {
                    Section {
                        NavigationLink {
                            NextWorkoutReview(routine: routine, history: model.workouts) { updated in
                                guard updated.count == blocks.count else { return }
                                for index in updated.indices { blocks[index].value = updated[index] }
                            }
                        } label: {
                            Label("Progress at the same weight", systemImage: "chart.line.uptrend.xyaxis")
                        }
                    }
                }
                Section("Exercises") {
                    if blocks.count > WorkoutRoutine.maximumBlocks {
                        Text("Keep up to \(WorkoutRoutine.maximumBlocks) blocks to save this routine.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach($blocks) { $block in
                        DisclosureGroup {
                            Picker("Exercise", selection: $block.value.exercise) {
                                ForEach(Exercise.allCases, id: \.self) { exercise in
                                    Text(exercise.selectionTitle).tag(exercise)
                                }
                            }
                            .onChange(of: block.value.exercise) { _, _ in
                                block.value.load = nil
                                block.value.tempo = nil
                            }
                            Picker("Tempo cue", selection: $block.value.tempo) {
                                Text("Off").tag(nil as RepTempo?)
                                ForEach(RepTempo.allCases, id: \.self) { tempo in
                                    Text(tempo.cue).tag(Optional(tempo))
                                }
                            }
                            Stepper("Sets · \(block.value.sets)", value: $block.value.sets, in: WorkoutBlock.setRange)
                            Stepper("Reps per set · \(block.value.reps)", value: $block.value.reps, in: WorkoutBlock.repRange)
                            Stepper("Rest · \(block.value.restSeconds) seconds", value: $block.value.restSeconds,
                                    in: WorkoutBlock.restRange, step: 5)
                            if let load = Binding($block.value.load) {
                                TextField("Weight", value: load.amount, format: .number)
                                    .keyboardType(.decimalPad)
                                Picker("Unit", selection: load.unit) {
                                    ForEach(WorkoutLoad.Unit.allCases, id: \.self) { Text($0.symbol).tag($0) }
                                }
                                Picker("Load", selection: load.basis) {
                                    ForEach(WorkoutLoad.Basis.allCases, id: \.self) { Text(WorkoutDisplay.loadBasis($0)).tag($0) }
                                }
                                Button("Clear Weight", role: .destructive) { block.value.load = nil }
                            } else {
                                Button("Add Weight", systemImage: "scalemass") {
                                    block.value.load = .init(amount: 0, unit: .kilograms)
                                }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(block.value.exercise.selectionTitle)
                                Text("\(block.value.sets) × \(block.value.reps) · \(block.value.restSeconds)s rest")
                                    .font(.caption).foregroundStyle(.secondary)
                                if let tempo = block.value.tempo {
                                    Text(tempo.cue).font(.caption).foregroundStyle(.cyan)
                                }
                                if let load = block.value.load, load.isValid {
                                    Text(WorkoutDisplay.load(load)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .onDelete { blocks.remove(atOffsets: $0) }
                    .onMove { blocks.move(fromOffsets: $0, toOffset: $1) }
                    Button("Add Exercise", systemImage: "plus.circle") {
                        blocks.append(DraftBlock(value: .init()))
                    }
                    .disabled(blocks.count >= WorkoutRoutine.maximumBlocks)
                }
                if let message = model.routineNotice {
                    Label(message, systemImage: "exclamationmark.circle")
                }
            }
            .navigationTitle(model.routines.contains { $0.id == original.id } ? "Edit Routine" : "New Routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if model.saveRoutine(routine) { dismiss() }
                    }
                    .disabled(!routine.isValid)
                }
                ToolbarItem(placement: .bottomBar) { EditButton() }
            }
        }
    }
}

private struct NextWorkoutReview: View {
    let routine: WorkoutRoutine
    let history: [WorkoutSummary]
    let apply: ([WorkoutBlock]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var choices: [Int: FixedWeightProgression.Option] = [:]

    var body: some View {
        let reviews = FixedWeightProgression.review(routine, history: history)
        List {
            Section {
                Text("Keep the same weights. When you hit every target twice, choose one change per exercise or keep your plan.")
                Text("Check your logged reps first. Tempo is a reminder, not a measured result.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(reviews.indices, id: \.self) { index in
                let review = reviews[index]
                let choice = choices[index] ?? .repeatPlan
                let next = review.applying(choice)
                Section(review.block.exercise.name) {
                    if let load = review.block.load {
                        Text(WorkoutDisplay.load(load)).font(.headline)
                        if !review.previous.isEmpty {
                            LabeledContent("Previous", value: counts(review.previous))
                        }
                        if !review.latest.isEmpty {
                            LabeledContent("Latest", value: counts(review.latest))
                        }
                        if review.options.count > 1 {
                            Picker("Next step", selection: Binding(
                                get: { choice }, set: { choices[index] = $0 }
                            )) {
                                ForEach(review.options, id: \.self) { option in
                                    Text(title(option)).tag(option)
                                }
                            }
                            .pickerStyle(.menu)
                        } else if review.ready {
                            Text("At the current plan limits. Keep this target or edit the routine.").font(.footnote)
                        } else if routine.blocks.filter({ $0.exercise == review.block.exercise }).count > 1 {
                            Text("Use one block for this exercise to compare it.").font(.footnote)
                        } else if review.latest.isEmpty {
                            Text("No matching sessions yet. Keep this target to start a comparison.").font(.footnote)
                        } else {
                            Text("Repeat this target until you meet it in two matching workouts in a row.").font(.footnote)
                        }
                    } else {
                        Text("Add a weight in the editor to compare sets.").font(.footnote)
                    }
                    LabeledContent("Next workout", value: "\(next.sets) × \(next.reps) reps")
                        .foregroundStyle(.cyan)
                    if let tempo = next.tempo { Text(tempo.cue).font(.footnote) }
                }
            }
            Section {
                Button("Apply to draft") {
                    apply(reviews.indices.map { reviews[$0].applying(choices[$0] ?? .repeatPlan) })
                    dismiss()
                }
                .disabled(!reviews.indices.contains { reviews[$0].applying(choices[$0] ?? .repeatPlan) != reviews[$0].block })
            } footer: {
                Text("Matching workouts have the same weight, load type, set count, target, planned rest and tempo. Save your draft to send it to the Watch.")
            }
        }
        .navigationTitle("Same weight")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func counts(_ reps: [Int]) -> String {
        reps.map { $0.formatted() }.joined(separator: " · ")
    }

    private func title(_ option: FixedWeightProgression.Option) -> String {
        switch option {
        case .repeatPlan: "Keep target"
        case .addRep: "Add 1 rep per set"
        case .addSet: "Add 1 set"
        case .controlled: RepTempo.controlled.cue
        case .paused: RepTempo.paused.cue
        }
    }
}
