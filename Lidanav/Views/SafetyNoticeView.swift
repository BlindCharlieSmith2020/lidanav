import SwiftUI

/// Shown on first launch, and from Settings at any time.
struct SafetyNoticeView: View {
    var isFirstLaunch: Bool
    var onAccept: () -> Void
    @Environment(\.dismiss) private var dismiss

    static let paragraphs = [
        "Lidanav is an experimental aid. Use it alongside your cane or guide dog, never instead of them.",
        "It uses the iPhone's LiDAR Scanner, which can miss glass doors and windows, mirrors, very thin poles, wires and chains, and some dark or shiny surfaces.",
        "Bright sunlight can weaken or block LiDAR. When Lidanav has no depth, it gives a long, clear buzz every 2 seconds.",
        "It only senses where the phone points. Drop-off detection is not guaranteed to find every kerb, step or hole.",
        "Surface feel (carpet, tiles, planks, ridges) is a best guess. LiDAR sees about a centimetre at the cane tip, so it can miss small ridges and mistake one surface for another. It adds to your cane; it never replaces it.",
        "Lidanav stops when the screen locks or you leave the app. Scanning uses a lot of battery and can make the phone warm."
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Safety first")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Self.paragraphs, id: \.self) { text in
                        Text(text).font(.title3)
                    }
                    Button {
                        onAccept()
                        if !isFirstLaunch { dismiss() }
                    } label: {
                        Text(isFirstLaunch ? "I understand" : "Done")
                            .font(.title.bold())
                            .frame(maxWidth: .infinity, minHeight: 72)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityHint(isFirstLaunch ? "Confirms you'll use Lidanav alongside your cane or guide." : "")
                }
                .padding()
            }
        }
        .interactiveDismissDisabled(isFirstLaunch)
    }
}
