import SwiftUI

/// Plays each Lidanav sensation on its own, and speaks its name, so you can learn the feel without walking.
struct HapticTestView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var controller: CaneController
    @State private var haptics: HapticRouter?
    @State private var speech = SpeechController()
    @State private var status = "Choose a sensation"
    @State private var started = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(status)
                        .accessibilityLabel("Status")
                        .accessibilityValue(status)
                }
                if let errorText {
                    Section {
                        Text(errorText)
                    }
                }
                Section {
                    ForEach(HapticDemo.allCases) { demo in
                        Button {
                            play(demo)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(demo.spokenName)
                                    .font(.body.weight(.semibold))
                                Text(demo.detail)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityLabel(demo.spokenName)
                        .accessibilityHint(demo.detail + " Double tap to feel it. The name is spoken.")
                        .accessibilityAddTraits(.isButton)
                    }
                } header: {
                    Text("Sensations")
                } footer: {
                    Text("These play on the output chosen in Settings: the iPhone, the DualSense, or both. They have not been compared with a real cane on this build, so use them to learn the language, then try them while scanning.")
                }
            }
            .navigationTitle("Haptic test")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear { startEngine() }
            .onDisappear { haptics?.stop() }
        }
    }

    private func startEngine() {
        guard !started else { return }
        let router = controller.makeTestRouter()
        haptics = router
        guard HapticController.isSupported || controller.currentRoute.controller else {
            errorText = "This device cannot play Core Haptics patterns."
            status = "Haptics are not available"
            return
        }
        do {
            try router.start(tones: false)
            started = true
            status = "Choose a sensation"
        } catch {
            errorText = "Vibration could not start: \(error.localizedDescription)"
            status = "Vibration could not start"
        }
    }

    private func play(_ demo: HapticDemo) {
        status = demo.spokenName
        speech.announce(demo.spokenName)
        haptics?.playDemo(demo)
    }
}
