import LidanavCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var showingSafety = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Scanning") {
                    Picker("Mode", selection: $settings.mode) {
                        ForEach(ScanMode.allCases) { mode in
                            Text(mode.spokenName).tag(mode)
                        }
                    }
                    VStack(alignment: .leading) {
                        Text("Range: \(SettingsStore.metres(settings.range))")
                        Slider(value: $settings.range, in: 0.5...5, step: 0.25)
                            .accessibilityLabel("Range")
                            .accessibilityValue(SettingsStore.metres(settings.range))
                    }
                    VStack(alignment: .leading) {
                        Text("Cane beam width: \(Int(settings.coneDegrees)) degrees")
                        Slider(value: $settings.coneDegrees, in: 2...30, step: 1)
                            .accessibilityLabel("Cane beam width")
                            .accessibilityValue("\(Int(settings.coneDegrees)) degrees")
                            .accessibilityHint("Narrow is precise, like a cane tip. Wide catches more but is less precise.")
                    }
                    Toggle("Head-height alerts", isOn: $settings.headHeightEnabled)
                        .accessibilityHint("A quick triple tap when something is at head height and the phone is upright.")
                    Picker("Depth confidence", selection: $settings.confidence) {
                        Text("Sensitive, all depth").tag(0)
                        Text("Normal").tag(1)
                        Text("Strict, high only").tag(2)
                    }
                }

                Section("Feedback") {
                    VStack(alignment: .leading) {
                        Text("Vibration strength: \(Int(settings.hapticStrength * 100)) percent")
                        Slider(value: $settings.hapticStrength, in: 0.2...1, step: 0.1)
                            .accessibilityLabel("Vibration strength")
                            .accessibilityValue("\(Int((settings.hapticStrength * 100).rounded())) percent")
                    }
                    Toggle("Spoken distance", isOn: $settings.speechEnabled)
                    if settings.speechEnabled {
                        Stepper(value: $settings.speechInterval, in: 1...10, step: 1) {
                            Text("Speak at most every \(Int(settings.speechInterval)) seconds")
                        }
                    }
                    Toggle("Audio tones", isOn: $settings.tonesEnabled)
                        .accessibilityHint("Plays a tone with each tap. Higher pitch means closer.")
                }

                Section("About") {
                    Button("Safety information") { showingSafety = true }
                    Text("Lidanav \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingSafety) {
                SafetyNoticeView(isFirstLaunch: false) {}
            }
        }
    }
}
