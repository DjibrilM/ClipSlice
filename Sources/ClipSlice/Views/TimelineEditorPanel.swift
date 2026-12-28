import SwiftUI

struct TimelineEditorPanel: View {
    @ObservedObject var store: ClipSliceStore
    @Binding var zoom: Double
    var onOpenSettings: () -> Void

    var body: some View {
        StudioCard(cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 10) {
                TimelineTransportBar(
                    store: store,
                    zoom: $zoom,
                    onOpenSettings: onOpenSettings
                )

                if let video = store.video {
                    TimelineTrackView(
                        store: store,
                        video: video,
                        zoom: zoom
                    )
                } else {
                    EmptyTimelineTrackView()
                }

                if !store.isSplitting && !store.completedChunks.isEmpty {
                    ExportCompleteBanner(
                        summary: store.statusSummary,
                        onRevealInFinder: { store.revealDestinationInFinder() }
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }
}
