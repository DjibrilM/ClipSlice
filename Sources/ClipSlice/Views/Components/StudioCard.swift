import SwiftUI

/// Reusable rounded card container matching the native macOS studio aesthetic.
struct StudioCard<Content: View>: View {
    var cornerRadius: CGFloat = 16
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(TactilePalette.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(TactilePalette.subtleBorder, lineWidth: 1)
            )
    }
}

/// Consistent uppercase monospaced section header used across drawers and popovers.
struct SectionHeaderLabel: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .tracking(1.0)
            .foregroundStyle(.secondary)
    }
}

extension URL {
    /// Returns a home-abbreviated filesystem path (e.g. `~/Movies/ClipSlice`).
    var abbreviatedHomePath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}
