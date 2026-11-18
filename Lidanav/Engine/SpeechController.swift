import AVFoundation
import UIKit

/// Spoken distances and notices. Uses your VoiceOver voice and rate where iOS allows.
final class SpeechController {
    private let synthesizer = AVSpeechSynthesizer()

    /// Speaks a short distance, replacing anything Lidanav was still saying.
    func sayDistance(_ text: String) {
        speak(text, interrupt: true)
    }

    /// Important notices (power, drop-off, head height). Interrupts distance speech.
    func notice(_ text: String) {
        speak(text, interrupt: true)
    }

    /// Start/stop confirmations: go through VoiceOver when it's running so they fit in
    /// with VoiceOver's own speech, otherwise speak them directly.
    func announce(_ text: String) {
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: text)
        } else {
            speak(text, interrupt: true)
        }
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func speak(_ text: String, interrupt: Bool) {
        if interrupt, synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .word)
        }
        let utterance = AVSpeechUtterance(string: text)
        // Follow the voice and speaking rate you've chosen for VoiceOver / Spoken Content.
        utterance.prefersAssistiveTechnologySettings = true
        synthesizer.speak(utterance)
    }
}
