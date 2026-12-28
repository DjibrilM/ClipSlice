import AppKit
import AVFoundation
import DockProgress
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

@MainActor
final class ClipSliceStore: ObservableObject {
    // Active editor media
    @Published var video: VideoMetadata?
    @Published var thumbnails: [NSImage] = []
    @Published var isProbing: Bool = false

    // Persistent library of previous medias
    @Published var recentMedias: [RecentMediaItem] = []

    // High-performance playback engine (LibVLC hardware player with AVPlayer fallback)
    let vlcPlayer = LibVLCPlayerController()
    @Published var avPlayer: AVPlayer?
    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0.0
    @Published var isMuted: Bool = false
    @Published var volume: Float = 1.0
    @Published var selectedChunkIndex: Int? = nil

    // Split settings (changes trigger concurrent background slice streaming)
    @Published var splitStrategy: SplitStrategy = .equalParts {
        didSet { if oldValue != splitStrategy { scheduleSliceStream() } }
    }
    @Published var partCount: Int = 4 {
        didSet { if oldValue != partCount { scheduleSliceStream() } }
    }
    @Published var chunkDurationSeconds: Double = 30 {
        didSet { if abs(oldValue - chunkDurationSeconds) > 0.01 { scheduleSliceStream() } }
    }
    @Published var targetSizeValue: Double = 500 {
        didSet { if abs(oldValue - targetSizeValue) > 0.001 { scheduleSliceStream() } }
    }
    @Published var targetSizeUnit: SizeUnit = .mb {
        didSet { if oldValue != targetSizeUnit { scheduleSliceStream() } }
    }
    @Published var exportMode: ExportSpeedMode = .fastCopy
    @Published var destinationFolder: URL

    // Concurrently computed & sequentially streamed timeline slices
    @Published var plannedSegments: [PlannedSegment] = []
    @Published var isStreamingSlices: Bool = false

    // Export progress & outputs
    @Published var isSplitting: Bool = false
    @Published var overallProgress: Double = 0.0
    @Published var currentPart: Int = 0
    @Published var totalParts: Int = 0
    @Published var completedChunks: [ChunkOutput] = []
    @Published var lastElapsedSeconds: Double?
    @Published var errorMessage: String?
    @Published var history: [SplitHistoryEntry] = []

    let engine = FFmpegSplitterEngine()
    private static let destFolderKey = "ClipSlice.destinationFolderPath"
    private var timeObserverToken: Any?
    private var endObserver: NSObjectProtocol?
    private var sliceStreamTask: Task<Void, Never>?
    private var isScrubbingTimeline: Bool = false
    private var lastAVSeekTimestamp: CFAbsoluteTime = 0

    private var appSupportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        let dir = base.appendingPathComponent("ClipSlice", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var thumbsDir: URL {
        let dir = appSupportDir.appendingPathComponent("Thumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var libraryFileURL: URL {
        appSupportDir.appendingPathComponent("library.json")
    }

    init() {
        if let saved = UserDefaults.standard.string(forKey: Self.destFolderKey),
           FileManager.default.fileExists(atPath: saved) {
            self.destinationFolder = URL(fileURLWithPath: saved, isDirectory: true)
        } else {
            let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser
            self.destinationFolder = movies.appendingPathComponent("ClipSlice", isDirectory: true)
        }

        vlcPlayer.onTimeUpdate = { [weak self] secs in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let dur = self.video?.duration {
                    self.currentTime = min(dur, secs)
                } else {
                    self.currentTime = secs
                }
            }
        }
        vlcPlayer.onPlayingChange = { [weak self] playing in
            Task { @MainActor [weak self] in
                self?.isPlaying = playing
            }
        }

        loadLibrary()
        requestNotificationPermissionIfBundled()
    }

    var useLibVLC: Bool {
        guard vlcPlayer.isAvailable, let ext = video?.url.pathExtension.lowercased() else { return false }
        // Native Apple containers (.mp4, .mov, .m4v) run on Apple AVPlayer for instant, zero-glitch seeking;
        // non-native containers (.mkv, .webm, .avi, .flv, .ts) run on LibVLC.
        return !["mp4", "mov", "m4v"].contains(ext)
    }

    var ffmpegAvailable: Bool { engine.ffmpegPath != nil }

    var plannedChunkCount: Int { plannedSegments.count }

    var activeSegmentIndex: Int {
        guard !plannedSegments.isEmpty else { return 1 }
        for seg in plannedSegments {
            if currentTime >= seg.startTime && currentTime < seg.startTime + seg.duration {
                return seg.index
            }
        }
        return plannedSegments.last?.index ?? 1
    }

    var progressPercent: Int {
        Int((overallProgress * 100).rounded())
    }

    var statusSummary: String {
        if isSplitting {
            return "Splitting part \(currentPart) of \(totalParts) (\(progressPercent)%)"
        }
        if !completedChunks.isEmpty, let elapsed = lastElapsedSeconds {
            return "Done • \(completedChunks.count) slices in \(String(format: "%.1fs", elapsed))"
        }
        if let video {
            return "\(video.filename) • \(plannedChunkCount) \(plannedChunkCount == 1 ? "slice" : "slices")"
        }
        return ""
    }

    // MARK: - Concurrent Background Slice Computation + Sequential AsyncStream

    func scheduleSliceStream() {
        sliceStreamTask?.cancel()
        guard let video, video.duration > 0 else {
            plannedSegments = []
            isStreamingSlices = false
            return
        }

        let strategy = splitStrategy
        let parts = partCount
        let durSec = chunkDurationSeconds
        let sizeVal = targetSizeValue
        let sizeUnit = targetSizeUnit

        plannedSegments = []
        isStreamingSlices = true

        // Compute off the main thread and stream micro-batches rapidly so the timeline renders almost instantaneously
        let stream = AsyncStream<[PlannedSegment]> { continuation in
            let worker = Task.detached(priority: .userInitiated) {
                let computed = Self.computeSegmentsOffMain(
                    video: video,
                    strategy: strategy,
                    partCount: parts,
                    chunkDurationSeconds: durSec,
                    targetSizeValue: sizeVal,
                    targetSizeUnit: sizeUnit
                )

                let total = computed.count
                // Stream smoothly in ~6-10 ultra-fast steps (total visual sweep ~25-45ms max, zero lag)
                let batchSize = total <= 6 ? 1 : max(2, Int(ceil(Double(total) / 8.0)))
                let delayNs: UInt64 = total <= 6 ? 4_000_000 : 2_500_000

                var idx = 0
                while idx < total {
                    if Task.isCancelled { break }
                    let end = min(total, idx + batchSize)
                    continuation.yield(Array(computed[idx..<end]))
                    idx = end
                    if idx < total {
                        try? await Task.sleep(nanoseconds: delayNs)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                worker.cancel()
            }
        }

        sliceStreamTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var firstBatch = true
            for await batch in stream {
                if Task.isCancelled { break }
                if firstBatch && batch.count <= 2 {
                    withAnimation(.easeOut(duration: 0.12)) {
                        self.plannedSegments.append(contentsOf: batch)
                    }
                } else {
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        self.plannedSegments.append(contentsOf: batch)
                    }
                }
                firstBatch = false
            }
            if !Task.isCancelled {
                self.isStreamingSlices = false
            }
        }
    }

    private nonisolated static func computeSegmentsOffMain(
        video: VideoMetadata,
        strategy: SplitStrategy,
        partCount: Int,
        chunkDurationSeconds: Double,
        targetSizeValue: Double,
        targetSizeUnit: SizeUnit
    ) -> [PlannedSegment] {
        let totalDur = video.duration
        let totalBytes = Double(max(1, video.fileSizeBytes))
        let bytesPerSec = totalBytes / totalDur

        switch strategy {
        case .equalParts:
            let count = max(2, min(100, partCount))
            let segDur = totalDur / Double(count)
            return (0..<count).map { idx in
                let start = Double(idx) * segDur
                let dur = idx == count - 1 ? max(0.1, totalDur - start) : segDur
                return PlannedSegment(
                    index: idx + 1,
                    startTime: start,
                    duration: dur,
                    estimatedBytes: Int64((dur * bytesPerSec).rounded()),
                    totalDuration: totalDur
                )
            }

        case .byDuration:
            let step = max(1.0, chunkDurationSeconds)
            var result: [PlannedSegment] = []
            var cursor = 0.0
            var idx = 1
            while cursor < totalDur - 0.05 && idx <= 200 {
                let dur = min(step, totalDur - cursor)
                result.append(
                    PlannedSegment(
                        index: idx,
                        startTime: cursor,
                        duration: dur,
                        estimatedBytes: Int64((dur * bytesPerSec).rounded()),
                        totalDuration: totalDur
                    )
                )
                cursor += dur
                idx += 1
            }
            return result

        case .byTargetSize:
            let maxBytes = max(100_000.0, targetSizeValue * targetSizeUnit.bytesMultiplier)
            if totalBytes <= maxBytes {
                return [
                    PlannedSegment(
                        index: 1,
                        startTime: 0,
                        duration: totalDur,
                        estimatedBytes: video.fileSizeBytes,
                        totalDuration: totalDur
                    )
                ]
            }
            let segDur = max(1.0, totalDur * (maxBytes / totalBytes))
            var result: [PlannedSegment] = []
            var cursor = 0.0
            var idx = 1
            while cursor < totalDur - 0.05 && idx <= 200 {
                let remaining = totalDur - cursor
                let dur = min(segDur, remaining)
                let estBytes = min(Int64(maxBytes.rounded()), Int64((dur * bytesPerSec).rounded()))
                result.append(
                    PlannedSegment(
                        index: idx,
                        startTime: cursor,
                        duration: dur,
                        estimatedBytes: max(1, estBytes),
                        totalDuration: totalDur
                    )
                )
                cursor += dur
                idx += 1
            }
            return result
        }
    }

    // MARK: - Playback Controls

    private func setupAVPlayerFallback(for url: URL) {
        teardownAVPlayer()
        let item = AVPlayerItem(url: url)
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.isMuted = isMuted
        newPlayer.volume = volume
        self.avPlayer = newPlayer
        self.currentTime = 0
        self.isPlaying = false

        let interval = CMTime(seconds: 1.0 / 15.0, preferredTimescale: 600)
        timeObserverToken = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, !self.isScrubbingTimeline else { return }
                if CFAbsoluteTimeGetCurrent() - self.lastAVSeekTimestamp < 0.22 { return }
                let secs = CMTimeGetSeconds(time)
                if secs.isFinite && secs >= 0 {
                    self.currentTime = secs
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isPlaying = false
                self.seek(to: 0)
            }
        }
    }

    private func teardownAVPlayer() {
        if let token = timeObserverToken, let avPlayer {
            avPlayer.removeTimeObserver(token)
        }
        timeObserverToken = nil
        if let obs = endObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        endObserver = nil
        avPlayer?.pause()
        avPlayer = nil
    }

    func togglePlayback() {
        guard let video else { return }
        if useLibVLC {
            if isPlaying {
                vlcPlayer.pause()
            } else {
                if currentTime >= max(0, video.duration - 0.15) {
                    seek(to: 0)
                }
                vlcPlayer.setVolume(volume)
                vlcPlayer.setMuted(isMuted)
                vlcPlayer.play()
            }
            return
        }

        guard let avPlayer else { return }
        if isPlaying {
            avPlayer.pause()
            isPlaying = false
        } else {
            if currentTime >= max(0, video.duration - 0.15) {
                seek(to: 0)
            }
            avPlayer.volume = volume
            avPlayer.isMuted = isMuted
            avPlayer.play()
            isPlaying = true
        }
    }

    func toggleMute() {
        isMuted.toggle()
        if useLibVLC {
            vlcPlayer.setMuted(isMuted)
        } else {
            avPlayer?.isMuted = isMuted
        }
    }

    func setVolume(_ newVolume: Float) {
        let clamped = min(1.0, max(0.0, newVolume))
        volume = clamped
        if clamped > 0 && isMuted {
            isMuted = false
            if useLibVLC { vlcPlayer.setMuted(false) } else { avPlayer?.isMuted = false }
        }
        if useLibVLC {
            vlcPlayer.setVolume(clamped)
        } else {
            avPlayer?.volume = clamped
        }
    }

    func beginScrubbing() {
        guard !isScrubbingTimeline else { return }
        isScrubbingTimeline = true
        if useLibVLC {
            vlcPlayer.beginScrubbing()
        }
    }

    func scrub(to seconds: Double) {
        guard let video else { return }
        let clamped = min(max(0, seconds), max(0, video.duration))
        currentTime = clamped

        if useLibVLC {
            vlcPlayer.scrub(to: clamped)
        } else {
            seekAVPlayerDirectly(to: clamped, tolerance: 0.25)
        }
    }

    func endScrubbing(at seconds: Double) {
        guard let video else {
            isScrubbingTimeline = false
            return
        }
        let clamped = min(max(0, seconds), max(0, video.duration))
        currentTime = clamped
        isScrubbingTimeline = false

        if useLibVLC {
            vlcPlayer.endScrubbing(at: clamped)
        } else {
            seekAVPlayerDirectly(to: clamped, tolerance: 0.05)
        }
    }

    func cancelScrubbing() {
        isScrubbingTimeline = false
        if useLibVLC {
            vlcPlayer.endScrubbing(at: currentTime)
        }
    }

    private func seekAVPlayerDirectly(to seconds: Double, tolerance: Double) {
        guard let avPlayer else { return }
        let shouldKeepPlaying = isPlaying
        lastAVSeekTimestamp = CFAbsoluteTimeGetCurrent()

        let cm = CMTime(seconds: seconds, preferredTimescale: 600)
        let tol = CMTime(seconds: tolerance, preferredTimescale: 600)
        avPlayer.seek(to: cm, toleranceBefore: tol, toleranceAfter: tol) { [weak self] finished in
            Task { @MainActor [weak self] in
                guard let self, finished else { return }
                if shouldKeepPlaying || self.isPlaying {
                    if self.avPlayer?.rate == 0 {
                        self.avPlayer?.play()
                    }
                }
            }
        }
    }

    func seek(to seconds: Double) {
        guard let video else { return }
        let clamped = min(max(0, seconds), max(0, video.duration))
        currentTime = clamped
        if useLibVLC {
            vlcPlayer.seek(to: clamped)
        } else {
            seekAVPlayerDirectly(to: clamped, tolerance: 0.1)
        }
    }

    func jumpToSegment(_ segment: PlannedSegment) {
        selectedChunkIndex = segment.index - 1
        seek(to: segment.startTime)
    }

    // MARK: - Native File Pickers

    func pickVideoFile() {
        let panel = NSOpenPanel()
        panel.title = "Choose a video to open"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowsOtherFileTypes = true
        if panel.runModal() == .OK, let url = panel.url {
            loadVideo(url: url)
        }
    }

    func pickDestinationFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose destination folder for slices"
        panel.prompt = "Select Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = destinationFolder
        if panel.runModal() == .OK, let url = panel.url {
            setDestinationFolder(url)
        }
    }

    func setDestinationFolder(_ url: URL) {
        destinationFolder = url
        UserDefaults.standard.set(url.path, forKey: Self.destFolderKey)
    }

    func revealDestinationInFinder() {
        try? FileManager.default.createDirectory(at: destinationFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: destinationFolder.path)
    }

    func revealChunkInFinder(_ chunk: ChunkOutput) {
        NSWorkspace.shared.activateFileViewerSelecting([chunk.url])
    }

    func openChunk(_ chunk: ChunkOutput) {
        NSWorkspace.shared.open(chunk.url)
    }

    // MARK: - Load & Inspect Video

    func loadVideo(url: URL) {
        guard !isSplitting else { return }
        errorMessage = nil
        completedChunks = []
        lastElapsedSeconds = nil
        overallProgress = 0
        thumbnails = []
        selectedChunkIndex = nil
        currentTime = 0
        isProbing = true

        Task {
            do {
                let meta = try await engine.probeVideo(url: url)
                self.video = meta
                self.isProbing = false
                self.scheduleSliceStream()

                if self.useLibVLC {
                    self.teardownAVPlayer()
                    self.vlcPlayer.load(url: url, autoPlay: false)
                } else {
                    self.vlcPlayer.stop()
                    self.setupAVPlayerFallback(for: url)
                }

                let thumbs = await engine.generateThumbnails(url: url, duration: meta.duration, count: 12)
                if self.video?.url == url {
                    self.thumbnails = thumbs
                }

                let savedThumbPath = self.saveThumbnail(thumbs.first, for: url)
                self.recordRecentMedia(meta: meta, thumbnailPath: savedThumbPath)
            } catch {
                self.isProbing = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func closeEditorToHome() {
        guard !isSplitting else { return }
        sliceStreamTask?.cancel()
        if useLibVLC { vlcPlayer.stop() }
        teardownAVPlayer()
        video = nil
        plannedSegments = []
        thumbnails = []
        completedChunks = []
        overallProgress = 0
        currentTime = 0
        lastElapsedSeconds = nil
        selectedChunkIndex = nil
        errorMessage = nil
    }

    func removeRecentMedia(_ item: RecentMediaItem) {
        recentMedias.removeAll { $0.id == item.id }
        if let thumb = item.thumbnailPath {
            try? FileManager.default.removeItem(atPath: thumb)
        }
        persistLibrary()
    }

    // MARK: - Execute Split

    func startSplitting() {
        guard let video, !isSplitting else { return }
        // Compute full authoritative segment list if still streaming
        let segments = isStreamingSlices || plannedSegments.isEmpty
            ? Self.computeSegmentsOffMain(
                video: video,
                strategy: splitStrategy,
                partCount: partCount,
                chunkDurationSeconds: chunkDurationSeconds,
                targetSizeValue: targetSizeValue,
                targetSizeUnit: targetSizeUnit
            )
            : plannedSegments
        guard !segments.isEmpty else { return }

        if isPlaying { togglePlayback() }

        errorMessage = nil
        completedChunks = []
        lastElapsedSeconds = nil
        isSplitting = true
        overallProgress = 0.01
        currentPart = 1
        totalParts = segments.count

        updateDockProgress(0.01)
        let startedAt = Date()
        let folder = destinationFolder
        let mode = exportMode

        Task {
            do {
                let results = try await engine.splitSegments(
                    metadata: video,
                    segments: segments,
                    destinationFolder: folder,
                    mode: mode,
                    onProgress: { overall, current, total in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            self.overallProgress = overall
                            self.currentPart = current
                            self.totalParts = total
                            self.updateDockProgress(overall)
                        }
                    },
                    onChunkComplete: { chunk in
                        Task { @MainActor [weak self] in
                            self?.completedChunks.append(chunk)
                        }
                    }
                )

                let elapsed = Date().timeIntervalSince(startedAt)
                self.isSplitting = false
                self.overallProgress = 1.0
                self.lastElapsedSeconds = elapsed
                self.updateDockProgress(nil)
                NSApp.requestUserAttention(.informationalRequest)

                let entry = SplitHistoryEntry(
                    sourceFilename: video.filename,
                    outputFolder: folder,
                    chunkCount: results.count,
                    elapsedSeconds: elapsed,
                    timestamp: Date()
                )
                self.history.insert(entry, at: 0)
                if self.history.count > 6 {
                    self.history.removeLast()
                }

                if let idx = self.recentMedias.firstIndex(where: { $0.url == video.url }) {
                    self.recentMedias[idx].lastSplitParts = results.count
                    self.recentMedias[idx].lastOutputFolder = folder
                    self.persistLibrary()
                }

                self.sendCompletionNotification(
                    filename: video.filename,
                    chunkCount: results.count,
                    elapsed: elapsed
                )
            } catch {
                self.isSplitting = false
                self.overallProgress = 0
                self.updateDockProgress(nil)
                if case FFmpegError.cancelled = error {
                    self.errorMessage = nil
                } else {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func cancelSplitting() {
        engine.cancel()
    }

    // MARK: - Persistent Library Helpers

    private func recordRecentMedia(meta: VideoMetadata, thumbnailPath: String?) {
        let existing = recentMedias.first(where: { $0.url == meta.url })
        recentMedias.removeAll { $0.url == meta.url }
        let item = RecentMediaItem(
            id: existing?.id ?? UUID(),
            url: meta.url,
            filename: meta.filename,
            duration: meta.duration,
            width: meta.width,
            height: meta.height,
            fileSizeBytes: meta.fileSizeBytes,
            codecName: meta.codecName,
            thumbnailPath: thumbnailPath ?? existing?.thumbnailPath,
            lastOpenedAt: Date(),
            lastSplitParts: existing?.lastSplitParts,
            lastOutputFolder: existing?.lastOutputFolder
        )
        recentMedias.insert(item, at: 0)
        if recentMedias.count > 24 {
            recentMedias = Array(recentMedias.prefix(24))
        }
        persistLibrary()
    }

    private func saveThumbnail(_ image: NSImage?, for url: URL) -> String? {
        guard let image,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.82])
        else { return nil }
        let hash = abs(url.path.hashValue)
        let out = thumbsDir.appendingPathComponent("thumb_\(hash).jpg")
        do {
            try jpeg.write(to: out)
            return out.path
        } catch {
            return nil
        }
    }

    private func loadLibrary() {
        guard let data = try? Data(contentsOf: libraryFileURL),
              let decoded = try? JSONDecoder().decode([RecentMediaItem].self, from: data)
        else { return }
        self.recentMedias = decoded.filter { $0.fileExists }
    }

    private func persistLibrary() {
        guard let data = try? JSONEncoder().encode(recentMedias) else { return }
        try? data.write(to: libraryFileURL, options: .atomic)
    }

    // MARK: - Native macOS Dock Progress & Notifications

    private func updateDockProgress(_ progress: Double?) {
        if let progress {
            DockProgress.style = .squircle(color: NSColor.systemGreen)
            DockProgress.progress = progress
        } else {
            DockProgress.resetProgress()
        }
        NSApp.dockTile.badgeLabel = nil
        NSApp.dockTile.display()
    }

    private func requestNotificationPermissionIfBundled() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func sendCompletionNotification(filename: String, chunkCount: Int, elapsed: Double) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let content = UNMutableNotificationContent()
        content.title = "ClipSlice Finished"
        content.body = "Split \(filename) into \(chunkCount) slices in \(String(format: "%.1fs", elapsed))."
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
