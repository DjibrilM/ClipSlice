import SwiftUI

/// Dashed-border overlay displayed when dragging files over a drop target.
struct DropOverlayView: View {
    var icon: String = "arrow.down.doc.fill"
    var message: String = "Drop video to open in timeline"

    var body: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Color.accentColor.opacity(0.08))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            )
            .overlay(
                VStack(spacing: 8) {
                    Image(systemName: icon)
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(message)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 18)
                .adaptiveGlassRect(cornerRadius: 18)
            )
            .padding(16)
            .allowsHitTesting(false)
    }
}
