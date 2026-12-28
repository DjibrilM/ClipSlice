import SwiftUI

/// Top transport, rule badge, timecode, volume, and zoom bar for the timeline editor.
struct TimelineTransportBar: View {
    @ObservedObject var store: ClipSliceStore
    @Binding var zoom: Double
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            // Left: Settings quick pill + Unload
            HStack(spacing: 8) {
                Button(action: onOpenSettings) {
                    HStack(spacing: 5) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11, weight: .semibold))
                        Text(activeRuleBadge)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                }
                .buttonStyle(.plain)
                .help("Open slice settings")

                if store.video != nil && !store.isSplitting {
                    Button {
                        store.closeEditorToHome()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color.primary.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                    .help("Unload current video")
                }
            }

            Spacer()

            // Center: Play / Pause + Timecode
            HStack(spacing: 10) {
                Button {
                    store.togglePlayback()
                } label: {
                    Image(systemName: store.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: store.isPlaying ? 0 : 1)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(store.video != nil ? Color.accentColor : Color.secondary.opacity(0.35)))
                }
                .buttonStyle(.plain)
                .disabled(store.video == nil)
                .keyboardShortcut(.space, modifiers: [])

                HStack(spacing: 6) {
                    Text(Formatters.timecode(store.currentTime))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text("|")
                        .foregroundStyle(TactilePalette.subtleBorder)
                    Text(Formatters.timecode(store.video?.duration ?? 0))
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            // Right: Native Volume Slider + Zoom Slider
            HStack(spacing: 8) {
                TimelineVolumeControl(
                    isMuted: store.isMuted,
                    volume: store.volume,
                    onToggleMute: { store.toggleMute() },
                    onVolumeChange: { store.setVolume($0) }
                )
                .disabled(store.video == nil)

                Divider()
                    .frame(height: 14)

                TimelineZoomControl(zoom: $zoom)
                    .disabled(store.video == nil)
            }
        }
    }

    private var activeRuleBadge: String {
        switch store.splitStrategy {
        case .equalParts:
            return "\(store.partCount) Equal Parts"
        case .byDuration:
            return "\(Formatters.duration(store.chunkDurationSeconds)) / slice"
        case .byTargetSize:
            let val = store.targetSizeValue.truncatingRemainder(dividingBy: 1) == 0
                ? String(format: "%.0f", store.targetSizeValue)
                : String(format: "%.1f", store.targetSizeValue)
            return "\(val) \(store.targetSizeUnit.rawValue) / slice"
        }
    }
}

struct TimelineVolumeControl: View {
    let isMuted: Bool
    let volume: Float
    let onToggleMute: () -> Void
    let onVolumeChange: (Float) -> Void

    var body: some View {
        HStack(spacing: 5) {
            Button(action: onToggleMute) {
                Image(
                    systemName: isMuted || volume == 0
                        ? "speaker.slash.fill"
                        : (volume < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.2.fill")
                )
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)

            Slider(
                value: Binding(
                    get: { Double(isMuted ? 0 : volume) },
                    set: { onVolumeChange(Float($0)) }
                ),
                in: 0.0...1.0
            )
            .controlSize(.mini)
            .frame(width: 68)
        }
    }
}

struct TimelineZoomControl: View {
    @Binding var zoom: Double

    var body: some View {
        HStack(spacing: 5) {
            Button {
                zoom = max(1.0, zoom - 0.5)
            } label: {
                Image(systemName: "minus.magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            Slider(value: $zoom, in: 1.0...4.0)
                .controlSize(.mini)
                .frame(width: 74)

            Button {
                zoom = min(4.0, zoom + 0.5)
            } label: {
                Image(systemName: "plus.magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
    }
}
