import SwiftUI

enum StudioToolTab: String, CaseIterable, Identifiable {
    case media = "Media"
    case settings = "Settings"
    case output = "Output"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .media: return "film.stack"
        case .settings: return "slider.horizontal.3"
        case .output: return "folder"
        }
    }
}

/// Vertical translucent icon rail for switching between Studio drawers.
struct StudioIconRail: View {
    @Binding var activeTab: StudioToolTab

    var body: some View {
        AdaptiveGlassContainer(spacing: 12) {
            VStack(spacing: 8) {
                ForEach(StudioToolTab.allCases) { tab in
                    StudioIconRailButton(
                        tab: tab,
                        isSelected: activeTab == tab
                    ) {
                        withAnimation(.snappy(duration: 0.22)) {
                            activeTab = tab
                        }
                    }
                }

                Spacer()
            }
        }
        .padding(.top, 12)
        .frame(width: 70)
        .background(.ultraThinMaterial)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(TactilePalette.subtleBorder)
                .frame(width: 1)
        }
    }
}

private struct StudioIconRailButton: View {
    let tab: StudioToolTab
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: tab.icon)
                    .font(.system(size: 15, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .symbolEffect(.bounce, value: isSelected)
                    .frame(width: 42, height: 34)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Color.accentColor.opacity(0.14))
                        }
                    }

                Text(tab.rawValue)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            }
            .frame(width: 58)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
