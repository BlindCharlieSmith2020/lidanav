import LidanavCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var controller: CaneController
    @Environment(\.dismiss) private var dismiss
    @State private var showingSafety = false
    @State private var showingHapticTest = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Haptic style", selection: $settings.hapticStyle) {
                        ForEach(HapticStyle.allCases) { style in
                            Text(style.spokenName).tag(style)
                        }
                    }
                    .accessibilityHint("Cane is the new long-cane feel. Classic is the original Lidanav 1.0 tap rhythm.")
                    if settings.hapticStyle == .cane {
                        Picker("Sweep technique", selection: $settings.sweepTechnique) {
                            ForEach(SweepTechnique.allCases) { technique in
                                Text(technique.spokenName).tag(technique)
                            }
                        }
                        .accessibilityHint(settings.sweepTechnique.hint)
                        VStack(alignment: .leading) {
                            Text("Cane length: \(SettingsStore.metres(settings.caneLength))")
                            Slider(value: $settings.caneLength,
                                   in: Double(CaneCalibration.lengthRange.lowerBound)...Double(CaneCalibration.lengthRange.upperBound),
                                   step: 0.05)
                                .accessibilityLabel("Cane length")
                                .accessibilityValue(SettingsStore.metres(settings.caneLength))
                                .accessibilityHint("Set this to the length of your own long cane. The default is 1.2 metres.")
                        }
                        Toggle("Match the phone's tilt", isOn: $settings.matchPhoneTilt)
                            .accessibilityHint("When on, the virtual cane points the same way you point the phone. Turn this off to set a fixed pointing angle.")
                        if !settings.matchPhoneTilt {
                            VStack(alignment: .leading) {
                                Text("Pointing angle: \(SettingsStore.degrees(settings.pointingAngle)) below the horizon")
                                Slider(value: $settings.pointingAngle,
                                       in: CaneCalibration.angleRange.lowerBound...CaneCalibration.angleRange.upperBound,
                                       step: 1)
                                    .accessibilityLabel("Pointing angle")
                                    .accessibilityValue("\(SettingsStore.degrees(settings.pointingAngle)) below the horizon")
                                    .accessibilityHint("How steeply the virtual cane points down, like the angle of your own cane.")
                            }
                        }
                        VStack(alignment: .leading) {
                            Text("Sensitivity: \(SettingsStore.percent(settings.sensitivity))")
                            Slider(value: $settings.sensitivity, in: 0.2...1, step: 0.05)
                                .accessibilityLabel("Sensitivity")
                                .accessibilityValue(SettingsStore.percent(settings.sensitivity))
                                .accessibilityHint("Higher sensitivity notices smaller kerbs, bumps and lighter sweep reversals.")
                        }
                        VStack(alignment: .leading) {
                            Text("Texture strength: \(SettingsStore.percent(settings.textureStrength))")
                            Slider(value: $settings.textureStrength, in: 0...1, step: 0.05)
                                .accessibilityLabel("Texture strength")
                                .accessibilityValue(SettingsStore.percent(settings.textureStrength))
                                .accessibilityHint("How strong the sliding rumble and roughness ticks feel. Contacts and warnings are not affected.")
                        }
                    }
                    Button("Test haptic sensations") { showingHapticTest = true }
                        .accessibilityHint("Opens a list of every vibration. Double tap one to feel it and hear its name.")
                } header: {
                    Text("Cane feel")
                } footer: {
                    Text(settings.hapticStyle == .cane
                         ? "Hold the phone like a cane handle and sweep it left and right. The tip is about \(SettingsStore.metres(settings.caneLength)) ahead, along the cane."
                         : HapticStyle.classic.hint)
                }

                Section {
                    Text(settings.calibrationSummary)
                        .accessibilityLabel("Calibration")
                        .accessibilityValue(settings.calibrationSummary)
                    Button("Recalibrate") {
                        dismiss()
                        controller.recalibrate()
                    }
                    .accessibilityHint("Closes Settings and starts calibration. Hold the phone the way you usually do, pointing at the floor ahead, and stand still for a few seconds.")
                    Toggle("Calibrate every time I start", isOn: $settings.calibrateEachStart)
                        .accessibilityHint("When off, Lidanav calibrates the first time and then reuses it.")
                    if settings.floorCalibration != nil {
                        Button("Forget calibration", role: .destructive) {
                            settings.floorCalibration = nil
                        }
                        .accessibilityHint("Lidanav will calibrate again next time you start.")
                    }
                } header: {
                    Text("Calibration")
                } footer: {
                    Text("Calibration measures your usual phone height and tilt, so steps and drop-offs are judged against your own floor. You can also recalibrate from the main screen, or with the VoiceOver Recalibrate action on the Start button.")
                }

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
                            .accessibilityHint("Narrow is precise, like a cane tip. Wide catches more but is less precise. Used most in Classic style.")
                    }
                    Toggle("Head-height alerts", isOn: $settings.headHeightEnabled)
                        .accessibilityHint(settings.hapticStyle == .cane
                                           ? "A distinct double pulse when something is at head height, because a cane cannot feel overhangs."
                                           : "A quick triple tap when something is at head height and the phone is upright.")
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
                        .accessibilityHint("Plays a tone with each Classic tap. Higher pitch means closer. Cane style uses vibration on its own.")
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
            .sheet(isPresented: $showingHapticTest) {
                HapticTestView()
            }
        }
    }
}
