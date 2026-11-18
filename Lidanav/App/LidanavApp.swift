import SwiftUI

@main
struct LidanavApp: App {
    @StateObject private var settings: SettingsStore
    @StateObject private var controller: CaneController
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let settings = SettingsStore()
        _settings = StateObject(wrappedValue: settings)
        _controller = StateObject(wrappedValue: CaneController(settings: settings))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settings)
                .environmentObject(controller)
        }
        .onChange(of: scenePhase) { _, phase in
            // The camera and vibration stop when Lidanav leaves the screen, so say so clearly.
            if phase == .background { controller.stop(announce: false) }
        }
    }
}
