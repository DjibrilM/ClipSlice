import SwiftUI

/// Left inspector drawer card hosting the Media, Settings, and Output tabs.
struct StudioLeftDrawer: View {
    @ObservedObject var store: ClipSliceStore
    let activeTab: StudioToolTab

    var body: some View {
        StudioCard(cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 0) {
                header

                ScrollView {
                    switch activeTab {
                    case .media:
                        MediaDrawerView(store: store)
                    case .settings:
                        SettingsDrawerView(store: store)
                    case .output:
                        OutputDrawerView(store: store)
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack {
            Text(activeTab.rawValue)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.primary)
            Spacer()
            if activeTab == .settings && store.video != nil {
                HStack(spacing: 4) {
                    if store.isStreamingSlices {
                        ProgressView()
                            .controlSize(.mini)
                    }
                    Text("\(store.plannedChunkCount) slices")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(TactilePalette.subtleBorder)
                .frame(height: 1)
        }
    }
}
