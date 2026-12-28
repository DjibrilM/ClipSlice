import AppKit
import SwiftUI

/// Scrollable multi-track timeline containing the ruler, filmstrip, playhead, and slice bar track.
struct TimelineTrackView: View {
    @ObservedObject var store: ClipSliceStore
    let video: VideoMetadata
    let zoom: Double

    @GestureState private var isGestureActive = false
    @State private var didDragPastThreshold = false
    @State private var hasCommittedClickSeek = false

    var body: some View {
        let segments = store.plannedSegments

        GeometryReader { outerGeo in
            let trackWidth = max(outerGeo.size.width, outerGeo.size.width * CGFloat(zoom))
            let playheadFraction = video.duration > 0 ? min(1, max(0, store.currentTime / video.duration)) : 0
            let playheadX = trackWidth * CGFloat(playheadFraction)

            let trackContent = VStack(alignment: .leading, spacing: 6) {
                // Scrubbable region: Timecode Ruler + Video Filmstrip
                ZStack(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 6) {
                        TimelineRulerView(
                            duration: video.duration,
                            zoom: zoom,
                            trackWidth: trackWidth
                        )

                        TimelineFilmstripView(
                            thumbnails: store.thumbnails,
                            segments: segments,
                            trackWidth: trackWidth,
                            exportProgress: store.isSplitting ? store.overallProgress : 0
                        )
                    }

                    TimelinePlayheadView(
                        xOffset: max(0, min(trackWidth - 2, playheadX - 1))
                    )
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .updating($isGestureActive) { _, state, _ in
                            state = true
                        }
                        .onChanged { value in
                            let frac = min(1, max(0, value.location.x / trackWidth))
                            let target = video.duration * Double(frac)
                            let moved = abs(value.translation.width) > 4
                            if moved {
                                if !didDragPastThreshold {
                                    didDragPastThreshold = true
                                    store.beginScrubbing()
                                }
                                store.scrub(to: target)
                            } else if !hasCommittedClickSeek {
                                hasCommittedClickSeek = true
                                store.seek(to: target)
                            }
                        }
                        .onEnded { value in
                            let frac = min(1, max(0, value.location.x / trackWidth))
                            let target = video.duration * Double(frac)
                            let wasDragging = didDragPastThreshold
                            didDragPastThreshold = false
                            hasCommittedClickSeek = false
                            if wasDragging {
                                store.endScrubbing(at: target)
                            }
                        }
                )
                .onChange(of: isGestureActive) { _, active in
                    if !active {
                        hasCommittedClickSeek = false
                        if didDragPastThreshold {
                            didDragPastThreshold = false
                            store.cancelScrubbing()
                        }
                    }
                }

                TimelineSliceTrackView(
                    segments: segments,
                    trackWidth: trackWidth,
                    activeSegmentIndex: store.activeSegmentIndex,
                    completedIndices: Set(store.completedChunks.map(\.index)),
                    showEstimatedSize: store.splitStrategy == .byTargetSize,
                    onSelectSegment: { store.jumpToSegment($0) }
                )
            }

            if zoom > 1.01 {
                ScrollView(.horizontal, showsIndicators: true) {
                    trackContent
                }
            } else {
                trackContent
            }
        }
        .frame(height: 118)
    }
}

/// Timecode ruler ticks across the width of the timeline track.
struct TimelineRulerView: View {
    let duration: Double
    let zoom: Double
    let trackWidth: CGFloat

    var body: some View {
        ZStack(alignment: .leading) {
            let tickCount = max(6, Int(6 * zoom))
            ForEach(0...tickCount, id: \.self) { i in
                let frac = Double(i) / Double(tickCount)
                let xPos = trackWidth * CGFloat(frac)
                VStack(alignment: i == tickCount ? .trailing : (i == 0 ? .leading : .center), spacing: 2) {
                    Text(Formatters.duration(duration * frac))
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Rectangle()
                        .fill(Color.secondary.opacity(0.35))
                        .frame(width: 1, height: 5)
                }
                .position(x: min(max(18, xPos), trackWidth - 18), y: 9)
            }
        }
        .frame(width: trackWidth, height: 18)
    }
}

/// Horizontal filmstrip thumbnails with export progress overlay and slice cut markers.
struct TimelineFilmstripView: View {
    let thumbnails: [NSImage]
    let segments: [PlannedSegment]
    let trackWidth: CGFloat
    let exportProgress: Double

    var body: some View {
        ZStack(alignment: .leading) {
            HStack(spacing: 0) {
                if thumbnails.isEmpty {
                    Rectangle().fill(Color.primary.opacity(0.05))
                } else {
                    ForEach(Array(thumbnails.enumerated()), id: \.offset) { _, img in
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: trackWidth / CGFloat(thumbnails.count), height: 60)
                            .clipped()
                    }
                }
            }

            if exportProgress > 0 {
                Rectangle()
                    .fill(TactilePalette.success.opacity(0.32))
                    .frame(width: trackWidth * CGFloat(min(1, max(0, exportProgress))), height: 60)
                    .animation(.linear(duration: 0.14), value: exportProgress)
            }

            // Visual vertical cut lines across filmstrip
            HStack(spacing: 0) {
                ForEach(segments) { seg in
                    let segWidth = max(2, trackWidth * CGFloat(seg.widthFraction))
                    Color.clear
                        .frame(width: segWidth, height: 60)
                        .overlay(alignment: .trailing) {
                            Rectangle()
                                .fill(Color.white.opacity(0.95))
                                .frame(width: 2)
                                .shadow(color: .black.opacity(0.5), radius: 2)
                        }
                }
                Spacer(minLength: 0)
            }
            .allowsHitTesting(false)
        }
        .frame(width: trackWidth, height: 60)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(TactilePalette.subtleBorder, lineWidth: 1)
        )
    }
}

/// Vertical red playhead needle spanning the ruler and filmstrip.
struct TimelinePlayheadView: View {
    let xOffset: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(TactilePalette.danger)
                .frame(width: 2, height: 66)
                .shadow(color: .black.opacity(0.35), radius: 2)
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(TactilePalette.danger)
                .frame(width: 10, height: 10)
                .offset(y: -4)
        }
        .offset(x: xOffset, y: 20)
        .allowsHitTesting(false)
    }
}

/// Interactive row of planned slice segments beneath the filmstrip.
struct TimelineSliceTrackView: View {
    let segments: [PlannedSegment]
    let trackWidth: CGFloat
    let activeSegmentIndex: Int
    let completedIndices: Set<Int>
    let showEstimatedSize: Bool
    let onSelectSegment: (PlannedSegment) -> Void

    var body: some View {
        HStack(spacing: 3) {
            ForEach(segments) { seg in
                let rawWidth = trackWidth * CGFloat(seg.widthFraction)
                let barWidth = max(6, rawWidth - 3)
                let completed = completedIndices.contains(seg.index)
                let isActive = activeSegmentIndex == seg.index

                Button {
                    onSelectSegment(seg)
                } label: {
                    HStack(spacing: 4) {
                        if barWidth >= 44 {
                            Text(barWidth >= 78 ? "Part \(seg.index)" : "\(seg.index)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(completed || isActive ? Color.white : Color.primary)
                        }
                        if barWidth >= 120 {
                            Text(showEstimatedSize ? "≈ \(seg.estimatedSizeLabel)" : seg.durationLabel)
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(completed || isActive ? Color.white.opacity(0.82) : Color.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, barWidth >= 44 ? 8 : 0)
                    .frame(width: barWidth, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(
                                completed
                                    ? TactilePalette.success
                                    : (isActive ? Color.accentColor : Color.primary.opacity(0.07))
                            )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .frame(width: trackWidth, alignment: .leading)
    }
}

/// Placeholder timeline shown when no video is loaded.
struct EmptyTimelineTrackView: View {
    private let stamps = ["00:00", "00:10", "00:20", "00:30", "00:40", "00:50"]

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                ForEach(stamps, id: \.self) { stamp in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(stamp)
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary.opacity(0.75))
                        Rectangle()
                            .fill(Color.secondary.opacity(0.25))
                            .frame(width: 1, height: 5)
                    }
                    if stamp != stamps.last {
                        Spacer()
                    }
                }
            }
            .padding(.horizontal, 4)

            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.035))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(TactilePalette.subtleBorder, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    )
                Text("Select a video from Media or drop one onto the monitor")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(height: 82)
        }
    }
}
