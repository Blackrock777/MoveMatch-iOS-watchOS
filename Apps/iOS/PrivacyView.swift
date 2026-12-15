import SwiftUI

struct PrivacyView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Motion") {
                    Text("MoveMatch uses Apple Watch motion to calibrate your wrist position and count bicep curls. Raw motion stays in memory on your Watch.")
                }
                Section("Workout and health data") {
                    Text("With Apple Health permission, MoveMatch reads heart rate and active energy for your workout and saves finished workouts to Apple Health. Your Watch shares live metrics and completed summaries with your paired iPhone.")
                    Text("MoveMatch keeps its history on your devices. It has no account, ads, analytics or app-operated server.")
                }
                Section("Your controls") {
                    Text("Change Health access in the Health app. Delete MoveMatch from both devices to remove its local history. Workouts already saved to Apple Health can be removed in Health.")
                }
            }
            .navigationTitle("Privacy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
