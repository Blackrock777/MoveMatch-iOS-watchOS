import SwiftUI

@main
struct MoveMatchApp: App {
    @State private var model = PhoneWorkoutModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            PhoneRootView(model: model)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active { model.refresh() }
                }
        }
    }
}
