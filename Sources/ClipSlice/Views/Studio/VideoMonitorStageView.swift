import SwiftUI

/// Right-hand video monitor stage hosting the playback surface, floating HUD, and empty/loading states.
struct VideoMonitorStageView: View {
    @ObservedObject var store: ClipSliceStore
    @State private var isHovered = false

    var body: some View {
        StudioCard(cornerRadius: 18) {
            ZStack {
                if let video = store.video {
                    Group {
                        if store.useLibVLC {
                            VLCVideoSurfaceView(controller: store.vlcPlayer)
                        } else {
                            AVPlayerLayerView(player: store.avPlayer)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onTapGesture {
                        store.togglePlayback()
                    }

                    MonitorFloatingHUD(
                        activeSegmentIndex: store.activeSegmentIndex,
                        plannedChunkCount: store.plannedChunkCount,
                        isPlaying: store.isPlaying,
                        showTransport: isHovered || !store.isPlaying,
                        onSkipBackward: { store.seek(to: max(0, store.currentTime - 5)) },
                        onTogglePlayback: { store.togglePlayback() },
                        onSkipForward: { store.seek(to: min(video.duration, store.currentTime + 5)) }
                    )
                } else if store.isProbing {
                    MonitorLoadingStateView()
                } else {
                    MonitorEmptyStateView(onImport: { store.pickVideoFile() })
                }

                if let error = store.errorMessage {
                    VStack {
                        Spacer()
                        ErrorBannerPill(message: error)
                            .padding(14)
                    }
                }
            }
            .padding(5)
        }
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

/// Floating Liquid Glass overlay with the active slice badge and hover/paused transport controls.
struct MonitorFloatingHUD: View {
    let activeSegmentIndex: Int
    let plannedChunkCount: Int
    let isPlaying: Bool
    let showTransport: Bool
    let onSkipBackward: () -> Void
    let onTogglePlayback: () -> Void
    let onSkipForward: () -> Void

    var body: some View {
        AdaptiveGlassContainer(spacing: 14) {
            VStack {
                HStack {
                    if plannedChunkCount > 0 {
                        Text("PART \(activeSegmentIndex) / \(plannedChunkCount)")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .adaptiveGlassCapsule()
                    }
                    Spacer()
                }
                .padding(12)

                Spacer()

                if showTransport {
                    HStack(spacing: 12) {
                        Button(action: onSkipBackward) {
                            Image(systemName: "gobackward.5")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)

                        Button(action: onTogglePlayback) {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.primary)
                                .offset(x: isPlaying ? 0 : 1)
                                .frame(width: 34, height: 34)
                        }
                        .buttonStyle(.plain)

                        Button(action: onSkipForward) {
                            Image(systemName: "goforward.5")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .adaptiveGlassCapsule(interactive: true)
                    .padding(.bottom, 14)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }
            }
        }
        .animation(.easeOut(duration: 0.18), value: showTransport)
    }
}

private struct MonitorBackdrop: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(
                RadialGradient(
                    colors: [Color(hex: 0x1E1E22), Color(hex: 0x111113)],
                    center: .center,
                    startRadius: 20,
                    endRadius: 420
                )
            )
    }
}

struct MonitorLoadingStateView: View {
    var body: some View {
        ZStack {
            MonitorBackdrop()

            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.regular)
                Text("Loading video…")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .adaptiveGlassRect(cornerRadius: 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MonitorEmptyStateView: View {
    let onImport: () -> Void

    var body: some View {
        ZStack {
            MonitorBackdrop()

            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 58, height: 58)
                    Image(systemName: "film.stack")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white.opacity(0.88))
                }

                VStack(spacing: 4) {
                    Text("Drop a video here or pick one from Media")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("MP4 · MOV · MKV · WebM · AVI")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.5))
                }

                Button(action: onImport) {
                    Label("Import Video", systemImage: "plus")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .adaptiveGlassCapsule(interactive: true)
                .padding(.top, 2)
            }
        }
    }
}

/// Floating error capsule displayed over the monitor stage.
struct ErrorBannerPill: View {
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(TactilePalette.danger)
            Text(message)
                .font(.system(size: 12, weight: .semibold))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .adaptiveGlassCapsule()
    }
}
