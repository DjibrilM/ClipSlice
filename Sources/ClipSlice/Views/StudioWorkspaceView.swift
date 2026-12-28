import SwiftUI
import UniformTypeIdentifiers

struct StudioWorkspaceView: View {
    @ObservedObject var store: ClipSliceStore
    @State private var activeTab: StudioToolTab = .media
    @State private var timelineZoom: Double = 1.0
    @State private var isDropTargeted = false

    var body: some View {
        HStack(spacing: 0) {
            // 1. Native Translucent Icon Rail
            StudioIconRail(activeTab: $activeTab)

            // 2. Main Apple-Native Studio Canvas
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    StudioLeftDrawer(store: store, activeTab: activeTab)
                        .frame(width: 264)

                    VideoMonitorStageView(store: store)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxHeight: .infinity)

                // 3. Bottom Full-Width Streaming Timeline Card
                TimelineEditorPanel(
                    store: store,
                    zoom: $timelineZoom,
                    onOpenSettings: { activeTab = .settings }
                )
                .layoutPriority(1)
            }
            .padding(12)
            .background(TactilePalette.background)
        }
        .overlay {
            if isDropTargeted {
                DropOverlayView()
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let first = urls.first else { return false }
            store.loadVideo(url: first)
            return true
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
        .navigationTitle(store.video?.filename ?? "ClipSlice")
        .navigationSubtitle(
            store.video.map { "\($0.resolutionLabel) • \($0.fileSizeLabel)" } ?? ""
        )
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    store.pickDestinationFolder()
                } label: {
                    Label(store.destinationFolder.lastPathComponent, systemImage: "folder")
                }
                .disabled(store.isSplitting)
                .help("Output folder: \(store.destinationFolder.path)")

                if store.isSplitting {
                    Button(role: .destructive) {
                        store.cancelSplitting()
                    } label: {
                        Label("Cancel", systemImage: "xmark")
                    }
                    .adaptiveGlassButton()
                } else {
                    let count = store.plannedChunkCount
                    let canExport = store.video != nil && count > 0
                    Button {
                        store.startSplitting()
                    } label: {
                        Label(canExport ? "Export (\(count))" : "Export", systemImage: "square.and.arrow.up")
                    }
                    .adaptiveGlassButton(prominent: true)
                    .disabled(!canExport)
                    .keyboardShortcut(.return, modifiers: .command)
                }
            }
        }
    }
}
