import SwiftUI

/// Media tab content displaying import actions and the recent media thumbnail grid.
struct MediaDrawerView: View {
    @ObservedObject var store: ClipSliceStore

    private let mediaGridColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    store.pickVideoFile()
                } label: {
                    Label("Import Video", systemImage: "plus")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .disabled(store.isSplitting)

                Button {
                    store.pickDestinationFolder()
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 13, weight: .medium))
                }
                .controlSize(.large)
                .buttonStyle(.bordered)
                .help("Choose output folder")
            }

            if store.recentMedias.isEmpty {
                emptyState
            } else {
                LazyVGrid(columns: mediaGridColumns, spacing: 10) {
                    ForEach(store.recentMedias) { item in
                        MediaBinTile(
                            item: item,
                            isActive: store.video?.url == item.url,
                            onSelect: { store.loadVideo(url: item.url) },
                            onRemove: { store.removeRecentMedia(item) }
                        )
                    }
                }
            }
        }
        .padding(12)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "film.stack")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.secondary)
            Text("No medias yet")
                .font(.system(size: 12.5, weight: .semibold))
            Text("Drop a video or click Import")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}
