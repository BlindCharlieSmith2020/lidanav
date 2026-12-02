import LidanavCore
import SwiftUI

/// The main screen: one huge Start/Stop button, the mode, the range, the status and Settings.
/// Two-finger double-tap (VoiceOver's Magic Tap) starts or stops scanning from anywhere.
struct ContentView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var controller: CaneController
    @AppStorage("acceptedSafetyNotice") private var acceptedSafetyNotice = false
    @State private var showingSettings = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                startStopButton
                recalibrateButton
                modeButton
                rangeControl
                statusView
                Button {
                    showingSettings = true
                } label: {
                    Label("Settings", systemImage: "gearshape")
                        .font(.title2.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 64)
                }
                .buttonStyle(.bordered)
                .accessibilityHint("Cane feel, length, sensitivity, haptic test, range, speech, tones and safety information.")
            }
            .padding()
            .navigationTitle("Lidanav")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showingSettings) {
                SettingsView()
                    .environmentObject(settings)
                    .environmentObject(controller)
            }
            .fullScreenCover(isPresented: Binding(get: { !acceptedSafetyNotice },
                                                  set: { acceptedSafetyNotice = !$0 })) {
                SafetyNoticeView(isFirstLaunch: true) { acceptedSafetyNotice = true }
            }
        }
        .accessibilityAction(.magicTap) {
            controller.toggle()
        }
        .accessibilityAction(named: "Recalibrate") {
            controller.recalibrate()
        }
    }

    private var startStopButton: some View {
        Button {
            controller.toggle()
        } label: {
            VStack(spacing: 8) {
                Image(systemName: controller.isRunning ? "stop.fill" : "play.fill")
                    .font(.system(size: 64, weight: .bold))
                Text(controller.isRunning ? "Stop" : "Start")
                    .font(.system(size: 48, weight: .bold))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(controller.isRunning ? .red : .green)
        .frame(minHeight: 220)
        .accessibilityLabel(controller.isRunning ? "Stop scanning" : "Start scanning")
        .accessibilityHint("You can also two-finger double-tap anywhere to start or stop. Swipe up or down for the Recalibrate action.")
        .accessibilityAction(named: "Recalibrate") {
            controller.recalibrate()
        }
        .accessibilitySortPriority(4)
    }

    private var recalibrateButton: some View {
        Button {
            controller.recalibrate()
        } label: {
            Label(controller.phase == .calibrating ? "Calibrating" : "Recalibrate", systemImage: "ruler")
                .font(.title2.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 64)
        }
        .buttonStyle(.bordered)
        .disabled(controller.phase == .calibrating)
        .accessibilityLabel(controller.phase == .calibrating ? "Calibrating" : "Recalibrate")
        .accessibilityValue(settings.calibrationSummary)
        .accessibilityHint("Measures how high and at what angle you hold the phone, so steps and drop-offs are judged against your floor. Takes a few seconds of standing still.")
        .accessibilitySortPriority(3.5)
    }

    private var modeButton: some View {
        Button {
            controller.cycleMode()
        } label: {
            Text("Mode: \(settings.mode.spokenName)")
                .font(.title.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 72)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("Mode")
        .accessibilityValue(settings.mode.spokenName)
        .accessibilityHint("Double tap for the next mode, or swipe up or down. \(settings.mode.hint)")
        .accessibilityAdjustableAction { direction in
            let all = ScanMode.allCases
            let i = all.firstIndex(of: settings.mode) ?? 0
            switch direction {
            case .increment: settings.mode = all[(i + 1) % all.count]
            case .decrement: settings.mode = all[(i + all.count - 1) % all.count]
            @unknown default: break
            }
        }
        .accessibilitySortPriority(3)
    }

    private var rangeControl: some View {
        HStack {
            Button { adjustRange(by: -0.25) } label: {
                Image(systemName: "minus").font(.title.bold()).frame(width: 72, height: 72)
            }
            .buttonStyle(.bordered)
            Text("Range \(SettingsStore.metres(settings.range))")
                .font(.title2.weight(.semibold))
                .frame(maxWidth: .infinity)
            Button { adjustRange(by: 0.25) } label: {
                Image(systemName: "plus").font(.title.bold()).frame(width: 72, height: 72)
            }
            .buttonStyle(.bordered)
        }
        // VoiceOver sees one adjustable "Range" control: swipe up or down to change it.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Range")
        .accessibilityValue(SettingsStore.metres(settings.range))
        .accessibilityHint("Swipe up or down to change by a quarter metre.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: adjustRange(by: 0.25)
            case .decrement: adjustRange(by: -0.25)
            @unknown default: break
            }
        }
        .accessibilitySortPriority(2)
    }

    private var statusView: some View {
        Text(controller.status)
            .font(.title2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 60)
            .accessibilityLabel("Status")
            .accessibilityValue(controller.status)
            .accessibilitySortPriority(1)
    }

    private func adjustRange(by step: Double) {
        settings.range = min(5, max(0.5, settings.range + step))
    }
}
