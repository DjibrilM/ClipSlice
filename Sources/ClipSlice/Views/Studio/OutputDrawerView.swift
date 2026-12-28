import SwiftUI

/// Output tab content showing the destination folder card and exported slice rows.
struct OutputDrawerView: View {
    @ObservedObject var store: ClipSliceStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DestinationFolderCard(
                folderURL: store.destinationFolder,
                onChange: { store.pickDestinationFolder() },
                onReveal: { store.revealDestinationInFinder() }
            )

            if !store.completedChunks.isEmpty {
                Divider().overlay(TactilePalette.subtleBorder)

                ExportedSlicesListView(
                    chunks: store.completedChunks,
                    onPlay: { store.openChunk($0) },
                    onReveal: { store.revealChunkInFinder($0) }
                )
            }
        }
        .padding(12)
    }
}

/// Summary card for the chosen export destination directory.
struct DestinationFolderCard: View {
    let folderURL: URL
    let onChange: () -> Void
    let onReveal: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeaderLabel("DESTINATION")

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.accentColor)
                    Text(folderURL.lastPathComponent)
                        .font(.system(size: 12.5, weight: .semibold))
                }
                Text(folderURL.abbreviatedHomePath)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                HStack(spacing: 6) {
                    Button("Change…", action: onChange)
                        .controlSize(.small)
                        .adaptiveGlassButton()
                    Button("Reveal", action: onReveal)
                        .controlSize(.small)
                        .adaptiveGlassButton()
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
        }
    }
}

/// List of completed video chunks with quick play and reveal actions.
struct ExportedSlicesListView: View {
    let chunks: [ChunkOutput]
    let onPlay: (ChunkOutput) -> Void
    let onReveal: (ChunkOutput) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeaderLabel("EXPORTED SLICES (\(chunks.count))")

            ForEach(chunks) { chunk in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(chunk.filename)
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("\(chunk.rangeLabel) • \(chunk.fileSizeLabel)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { onPlay(chunk) } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 9.5))
                    }
                    .controlSize(.mini)
                    .adaptiveGlassButton()

                    Button { onReveal(chunk) } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 10))
                    }
                    .controlSize(.mini)
                    .adaptiveGlassButton()
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                )
            }
        }
    }
}
