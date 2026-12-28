import SwiftUI

/// Compact status strip shown beneath the timeline when export finishes.
struct ExportCompleteBanner: View {
    let summary: String
    let onRevealInFinder: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(TactilePalette.success)
            Text(summary)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
            Spacer()
            Button(action: onRevealInFinder) {
                Label("Reveal in Finder", systemImage: "folder")
            }
            .controlSize(.small)
            .adaptiveGlassButton()
        }
    }
}
