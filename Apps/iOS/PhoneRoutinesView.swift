import MoveMatchCore
import SwiftUI

struct PhoneRoutinesView: View {
    let model: PhoneWorkoutModel
    @State private var draft: WorkoutRoutine?

    var body: some View {
        List {
            if let message = model.routineNotice {
                Label(message, systemImage: "exclamationmark.circle").font(.footnote)
            }
            if model.routines.isEmpty {
                ContentUnavailableView(
                    "No routines yet", systemImage: "list.bullet.clipboard",
                    description: Text("Build a routine here, then select it on Apple Watch after it syncs.")
                )
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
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
            .disabled(model.routineLibrary == nil || model.routines.count >= RoutineCatalog.maximumRoutines)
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
                            .onChange(of: block.value.exercise) { _, _ in block.value.load = nil }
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
