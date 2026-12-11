import LidanavCore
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
                }
                Section {
                    ForEach(TexturePreview.allCases) { preview in
                        Button {
                            play(preview)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(preview.spokenName)
                                    .font(.body.weight(.semibold))
                                Text(preview.detail)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityLabel(preview.spokenName)
                        .accessibilityHint(preview.detail + " Double tap to feel about 2 seconds of a sweep. The name is spoken.")
                        .accessibilityAddTraits(.isButton)
                    }
                } header: {
                    Text("Texture preview")
                } footer: {
                    Text("These play on the output chosen in Settings: the iPhone, the DualSense, or both. Texture previews use the same patterns as live scanning. They have not been compared with a real cane on this build, so use them to learn the language, then try them while scanning, alongside your cane.")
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

    private func play(_ preview: TexturePreview) {
        status = preview.spokenName
        speech.announce(preview.spokenName)
        let s = controller.settings
        // Never silent, even with texture strength turned right down, so you can always learn it.
        let scale = Float(max(0.3, s.textureStrength * s.hapticStrength))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [haptics] in
            haptics?.playTexturePreview(preview, scale: scale)
        }
    }

    private func play(_ demo: HapticDemo) {
        status = demo.spokenName
        speech.announce(demo.spokenName)
        haptics?.playDemo(demo)
    }
}
