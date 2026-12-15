import SwiftUI

struct PrivacyView: View {
    @Environment(\.dismiss) private var dismiss

    private var policyURL: URL? {
        guard let address = Bundle.main.object(forInfoDictionaryKey: "MoveMatchPrivacyPolicyURL") as? String,
              let url = URL(string: address), url.scheme == "https", url.host != nil else { return nil }
        return url
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Motion") {
                    Text("MoveMatch uses Apple Watch motion to calibrate your wrist position and count repetitions for the selected exercise. Raw motion stays in memory on your Watch.")
                }
                Section("Workout and health data") {
                    Text("With Apple Health permission, MoveMatch reads heart rate and active energy for your workout and saves finished workouts to Apple Health. Your Watch shares live metrics and completed summaries with your paired iPhone.")
                    Text("MoveMatch keeps its history, routines and optional wrist motion summaries on your devices. It has no account, ads, analytics or app-operated server.")
                }
                if let policyURL {
                    Link("Privacy Policy", destination: policyURL)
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
