import AppKit
import SwiftUI

struct MenuBarStatusView: View {
    @ObservedObject var store: ClipSliceStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Top bar
            HStack {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(TactilePalette.text)
                            .frame(width: 24, height: 24)
                        Image(systemName: "scissors")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Text("ClipSlice")
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(TactilePalette.text)
                }

                Spacer()

                if store.isSplitting {
                    Text("\(store.progressPercent)%")
                        .font(.system(size: 12, weight: .heavy, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(TactilePalette.text)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(TactilePalette.background))
                } else {
                    Text("IDLE")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(TactilePalette.muted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(TactilePalette.background))
                }
            }

            // Live Progress Section
            if store.isSplitting {
                VStack(alignment: .leading, spacing: 8) {
                    if let video = store.video {
                        Text(video.filename)
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(TactilePalette.text)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    ProgressView(value: store.overallProgress, total: 1.0)
                        .progressViewStyle(.linear)
                        .tint(TactilePalette.text)

                    HStack {
                        Text("Chunk \(store.currentPart) of \(store.totalParts)")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(TactilePalette.muted)
                        Spacer()
                        Button("Cancel") {
                            store.cancelSplitting()
                        }
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(TactilePalette.danger)
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(TactilePalette.background)
                )
            } else if !store.statusSummary.isEmpty {
                Text(store.statusSummary)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TactilePalette.secondaryText)
                    .lineLimit(2)
            }

            // Quick Actions
            VStack(spacing: 6) {
                menuActionButton(title: "Open ClipSlice Window", icon: "macwindow") {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }

                menuActionButton(title: "Choose Video…", icon: "film") {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                    store.pickVideoFile()
                }

                menuActionButton(title: "Reveal Output Folder", icon: "folder") {
                    store.revealDestinationInFinder()
                }
            }

            // Recent Splits
            if !store.history.isEmpty {
                Divider()
                    .overlay(TactilePalette.subtleBorder)

                VStack(alignment: .leading, spacing: 6) {
                    SectionHeaderLabel("RECENT SPLITS")

                    ForEach(store.history.prefix(3)) { item in
                        Button {
                            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: item.outputFolder.path)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.sourceFilename)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(TactilePalette.text)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Text("\(item.chunkCount) chunks • \(String(format: "%.1fs", item.elapsedSeconds))")
                                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(TactilePalette.muted)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(TactilePalette.muted)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(TactilePalette.background.opacity(0.75))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()
                .overlay(TactilePalette.subtleBorder)

            Button {
                NSApp.terminate(nil)
            } label: {
                HStack {
                    Text("Quit ClipSlice")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(TactilePalette.secondaryText)
                    Spacer()
                    Text("⌘Q")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(TactilePalette.muted)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(width: 290)
        .background(.ultraThinMaterial)
    }

    private func menuActionButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(TactilePalette.text)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(TactilePalette.text)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(TactilePalette.background)
            )
        }
        .buttonStyle(.plain)
    }
}
