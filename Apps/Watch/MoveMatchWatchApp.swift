import SwiftUI
import WatchKit

@MainActor
final class MoveMatchWatchDelegate: NSObject, WKApplicationDelegate {
    func handleActiveWorkoutRecovery() {
        Task { await WatchWorkoutModel.shared.recoverWorkout(reportedByHealthKit: true) }
    }
}

@main
struct MoveMatchWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: MoveMatchWatchDelegate
    @State private var model = WatchWorkoutModel.shared

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                WatchWorkoutView(model: model)
                    .task { await model.recoverWorkout() }
            }
        }
        .backgroundTask(.watchConnectivity) {
            await WatchWorkoutModel.shared.handleBackgroundDelivery()
        }
    }
}
