import AppKit
import AVFoundation
import Foundation

enum FFmpegError: LocalizedError {
    case binaryNotFound
    case probeFailed(String)
    case exportFailed(Int, String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            return "Could not locate ffmpeg (bundled in app or installed at /opt/homebrew/bin/ffmpeg or /usr/local/bin/ffmpeg)."
        case .probeFailed(let detail):
            return "Could not read video metadata: \(detail)"
        case .exportFailed(let part, let detail):
            return "Failed exporting chunk \(part): \(detail)"
        case .cancelled:
            return "Splitting cancelled."
        }
    }
}

final class FFmpegSplitterEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var activeProcess: Process?
    private var isCancelledFlag = false

    static func resolveBinary(_ name: String) -> String? {
        var candidates: [String] = []

        // 1. Prefer binaries bundled inside ClipSlice.app/Contents/Resources/bin/
        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("bin/\(name)").path)
        }
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            candidates.append(execDir.appendingPathComponent(name).path)
        }

        // 2. Fall back to system / Homebrew installations (e.g. during `swift run`)
        candidates.append(contentsOf: [
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)"
        ])

        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    var ffmpegPath: String? { Self.resolveBinary("ffmpeg") }
    var ffprobePath: String? { Self.resolveBinary("ffprobe") }

    func cancel() {
        lock.lock()
        isCancelledFlag = true
        let proc = activeProcess
        lock.unlock()
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }

    private func resetCancellation() {
        lock.lock()
        isCancelledFlag = false
        activeProcess = nil
        lock.unlock()
    }

    private func checkCancelled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return isCancelledFlag
    }

    private func setActiveProcess(_ proc: Process?) {
        lock.lock()
        activeProcess = proc
        lock.unlock()
    }

    // MARK: - Probe Video Metadata

    func probeVideo(url: URL) async throws -> VideoMetadata {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = (attrs?[.size] as? Int64) ?? 0

        if let ffprobe = ffprobePath {
            if let meta = try? await probeWithFFprobe(ffprobe: ffprobe, url: url, fileSize: fileSize) {
                return meta
            }
        }

        if let ffmpeg = ffmpegPath {
            if let meta = try? await probeWithFFmpeg(ffmpeg: ffmpeg, url: url, fileSize: fileSize) {
                return meta
            }
        }

        // Native AVFoundation fallback
        let asset = AVURLAsset(url: url)
        let cmDuration = try await asset.load(.duration)
        let seconds = CMTimeGetSeconds(cmDuration)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        var width = 0
        var height = 0
        var fps: Double?
        if let track = tracks.first {
            let naturalSize = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let transformed = naturalSize.applying(transform)
            width = Int(abs(transformed.width).rounded())
            height = Int(abs(transformed.height).rounded())
            let nominal = try? await track.load(.nominalFrameRate)
            if let nominal, nominal > 0 { fps = Double(nominal) }
        }

        guard seconds.isFinite && seconds > 0 else {
            throw FFmpegError.probeFailed("Video duration is invalid or zero.")
        }

        return VideoMetadata(
            url: url,
            filename: url.lastPathComponent,
            duration: seconds,
            width: width,
            height: height,
            fileSizeBytes: fileSize,
            codecName: url.pathExtension.uppercased(),
            fps: fps
        )
    }

    private func probeWithFFmpeg(ffmpeg: String, url: URL, fileSize: Int64) async throws -> VideoMetadata {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: ffmpeg)
                proc.arguments = ["-hide_banner", "-i", url.path]
                let stderr = Pipe()
                proc.standardOutput = Pipe()
                proc.standardError = stderr

                do {
                    try proc.run()
                    let data = stderr.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()

                    let text = String(data: data, encoding: .utf8) ?? ""

                    // Parse Duration: HH:MM:SS.xx
                    var duration: Double = 0
                    if let durMatch = text.range(of: #"Duration:\s*(\d+):(\d+):(\d+(?:\.\d+)?)"#, options: .regularExpression) {
                        let sub = String(text[durMatch])
                        let nums = sub.replacingOccurrences(of: "Duration:", with: "")
                            .trimmingCharacters(in: .whitespaces)
                            .split(separator: ":")
                        if nums.count == 3,
                           let h = Double(nums[0]),
                           let m = Double(nums[1]),
                           let s = Double(nums[2]) {
                            duration = h * 3600 + m * 60 + s
                        }
                    }

                    guard duration > 0 else {
                        continuation.resume(throwing: FFmpegError.probeFailed("Could not parse duration from ffmpeg output"))
                        return
                    }

                    // Parse Video stream line for codec, WxH, and fps
                    var width = 0
                    var height = 0
                    var codec = url.pathExtension.uppercased()
                    var fps: Double?

                    let lines = text.components(separatedBy: .newlines)
                    if let videoLine = lines.first(where: { $0.contains("Video:") }) {
                        if let codecRange = videoLine.range(of: #"Video:\s*([a-zA-Z0-9_]+)"#, options: .regularExpression) {
                            let raw = String(videoLine[codecRange])
                                .replacingOccurrences(of: "Video:", with: "")
                                .trimmingCharacters(in: .whitespaces)
                            if !raw.isEmpty { codec = raw.uppercased() }
                        }
                        if let resRange = videoLine.range(of: #",\s*(\d{2,5})x(\d{2,5})"#, options: .regularExpression) {
                            let raw = String(videoLine[resRange])
                                .trimmingCharacters(in: CharacterSet(charactersIn: ", "))
                            let dims = raw.split(separator: "x")
                            if dims.count == 2, let w = Int(dims[0]), let h = Int(dims[1]) {
                                width = w
                                height = h
                            }
                        }
                        if let fpsRange = videoLine.range(of: #"(\d+(?:\.\d+)?)\s*fps"#, options: .regularExpression) {
                            let raw = String(videoLine[fpsRange])
                                .replacingOccurrences(of: "fps", with: "")
                                .trimmingCharacters(in: .whitespaces)
                            fps = Double(raw)
                        }
                    }

                    let verifiedDuration = Self.resolvePlayableDuration(
                        ffmpeg: ffmpeg,
                        url: url,
                        declaredDuration: duration
                    )

                    continuation.resume(returning: VideoMetadata(
                        url: url,
                        filename: url.lastPathComponent,
                        duration: verifiedDuration,
                        width: width,
                        height: height,
                        fileSizeBytes: fileSize,
                        codecName: codec,
                        fps: fps
                    ))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Detects truncated / partially downloaded media files whose container header reports a much longer
    /// duration than the actual playable packets in the file. Fast (~30ms) on normal files; scans packets
    /// with `-c copy -f null -` (~0.4s) only when the tail probe fails to decode a frame.
    private static func resolvePlayableDuration(ffmpeg: String, url: URL, declaredDuration: Double) -> Double {
        guard declaredDuration > 10 else { return declaredDuration }

        let probeTime = max(0, declaredDuration - 2.0)
        let tailProc = Process()
        tailProc.executableURL = URL(fileURLWithPath: ffmpeg)
        tailProc.arguments = [
            "-hide_banner",
            "-ss", String(format: "%.3f", probeTime),
            "-i", url.path,
            "-frames:v", "1",
            "-f", "null",
            "-"
        ]
        let tailErr = Pipe()
        tailProc.standardOutput = Pipe()
        tailProc.standardError = tailErr

        do {
            try tailProc.run()
            let data = tailErr.fileHandleForReading.readDataToEndOfFile()
            tailProc.waitUntilExit()
            let output = String(data: data, encoding: .utf8) ?? ""
            let tailMissing = output.contains("Output file is empty") || output.contains("frame=    0")
            if !tailMissing {
                return declaredDuration
            }
        } catch {
            return declaredDuration
        }

        // File is truncated / partial: scan packets losslessly to find true playable end time
        let scanProc = Process()
        scanProc.executableURL = URL(fileURLWithPath: ffmpeg)
        scanProc.arguments = [
            "-hide_banner",
            "-i", url.path,
            "-c", "copy",
            "-f", "null",
            "-"
        ]
        let scanErr = Pipe()
        scanProc.standardOutput = Pipe()
        scanProc.standardError = scanErr

        do {
            try scanProc.run()
            let data = scanErr.fileHandleForReading.readDataToEndOfFile()
            scanProc.waitUntilExit()
            let output = String(data: data, encoding: .utf8) ?? ""
            if let actual = parseLastTimecode(from: output), actual > 0.5, actual < declaredDuration {
                return actual
            }
        } catch {
            return declaredDuration
        }
        return declaredDuration
    }

    private static func parseLastTimecode(from text: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: #"time=(\d+):(\d+):(\d+(?:\.\d+)?)"#) else {
            return nil
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, range: nsRange)
        guard let last = matches.last,
              let hRange = Range(last.range(at: 1), in: text),
              let mRange = Range(last.range(at: 2), in: text),
              let sRange = Range(last.range(at: 3), in: text),
              let h = Double(text[hRange]),
              let m = Double(text[mRange]),
              let s = Double(text[sRange])
        else { return nil }
        return h * 3600 + m * 60 + s
    }

    private func probeWithFFprobe(ffprobe: String, url: URL, fileSize: Int64) async throws -> VideoMetadata {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: ffprobe)
                proc.arguments = [
                    "-v", "quiet",
                    "-print_format", "json",
                    "-show_format",
                    "-show_streams",
                    url.path
                ]
                let stdout = Pipe()
                proc.standardOutput = stdout
                proc.standardError = Pipe()

                do {
                    try proc.run()
                    let data = stdout.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()

                    guard proc.terminationStatus == 0,
                          let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                    else {
                        continuation.resume(throwing: FFmpegError.probeFailed("ffprobe exited with status \(proc.terminationStatus)"))
                        return
                    }

                    let format = json["format"] as? [String: Any]
                    let durationStr = format?["duration"] as? String
                    var duration = durationStr.flatMap(Double.init) ?? 0

                    let streams = (json["streams"] as? [[String: Any]]) ?? []
                    let videoStream = streams.first { ($0["codec_type"] as? String) == "video" }

                    if duration <= 0, let sDur = videoStream?["duration"] as? String {
                        duration = Double(sDur) ?? 0
                    }

                    var width = (videoStream?["width"] as? Int) ?? 0
                    var height = (videoStream?["height"] as? Int) ?? 0

                    // Account for rotation side_data if portrait phone recording
                    if let sideData = videoStream?["side_data_list"] as? [[String: Any]] {
                        for item in sideData {
                            if let rot = item["rotation"] as? Int, abs(rot) == 90 || abs(rot) == 270 {
                                swap(&width, &height)
                            }
                        }
                    }

                    let codec = ((videoStream?["codec_name"] as? String) ?? url.pathExtension).uppercased()
                    var fps: Double?
                    if let rateStr = videoStream?["avg_frame_rate"] as? String {
                        let parts = rateStr.split(separator: "/")
                        if parts.count == 2, let num = Double(parts[0]), let den = Double(parts[1]), den > 0 {
                            fps = num / den
                        }
                    }

                    guard duration > 0 else {
                        continuation.resume(throwing: FFmpegError.probeFailed("Zero duration"))
                        return
                    }

                    let meta = VideoMetadata(
                        url: url,
                        filename: url.lastPathComponent,
                        duration: duration,
                        width: width,
                        height: height,
                        fileSizeBytes: fileSize,
                        codecName: codec,
                        fps: fps
                    )
                    continuation.resume(returning: meta)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Live Filmstrip Thumbnails (AVFoundation + FFmpeg fallback for MKV/WebM)

    func generateThumbnails(url: URL, duration: Double, count: Int = 8) async -> [NSImage] {
        guard duration > 0, count > 0 else { return [] }
        let ext = url.pathExtension.lowercased()
        let needsFFmpeg = ["mkv", "webm", "avi", "flv"].contains(ext)

        if !needsFFmpeg {
            let asset = AVURLAsset(url: url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 240, height: 140)
            generator.requestedTimeToleranceBefore = CMTime(seconds: 1.0, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: 1.0, preferredTimescale: 600)

            var images: [NSImage] = []
            for i in 0..<count {
                let fraction = (Double(i) + 0.5) / Double(count)
                let time = CMTime(seconds: duration * fraction, preferredTimescale: 600)
                if let cgImage = try? await generator.image(at: time).image {
                    images.append(NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height)))
                }
            }
            if !images.isEmpty { return images }
        }

        // Fast parallel FFmpeg keyframe thumbnail extraction for MKV/WebM/AVI
        guard let ffmpeg = ffmpegPath else { return [] }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var results = Array<NSImage?>(repeating: nil, count: count)
                let lock = NSLock()
                let sem = DispatchSemaphore(value: 4)
                let group = DispatchGroup()

                for i in 0..<count {
                    group.enter()
                    sem.wait()
                    DispatchQueue.global(qos: .userInitiated).async {
                        defer {
                            sem.signal()
                            group.leave()
                        }
                        let fraction = (Double(i) + 0.5) / Double(count)
                        let ts = Formatters.preciseSeconds(duration * fraction)
                        let proc = Process()
                        proc.executableURL = URL(fileURLWithPath: ffmpeg)
                        proc.arguments = [
                            "-hide_banner", "-loglevel", "error",
                            "-ss", ts,
                            "-i", url.path,
                            "-frames:v", "1",
                            "-vf", "scale=320:-2",
                            "-f", "image2pipe",
                            "-vcodec", "mjpeg",
                            "pipe:1"
                        ]
                        let pipe = Pipe()
                        proc.standardOutput = pipe
                        proc.standardError = Pipe()
                        if (try? proc.run()) != nil {
                            let data = pipe.fileHandleForReading.readDataToEndOfFile()
                            proc.waitUntilExit()
                            if let img = NSImage(data: data) {
                                lock.lock()
                                results[i] = img
                                lock.unlock()
                            }
                        }
                    }
                }

                group.wait()
                continuation.resume(returning: results.compactMap { $0 })
            }
        }
    }

    // MARK: - Split Video into Planned Segments via FFmpeg

    func splitSegments(
        metadata: VideoMetadata,
        segments: [PlannedSegment],
        destinationFolder: URL,
        mode: ExportSpeedMode,
        onProgress: @escaping @Sendable (_ overallProgress: Double, _ currentPart: Int, _ totalParts: Int) -> Void,
        onChunkComplete: @escaping @Sendable (ChunkOutput) -> Void
    ) async throws -> [ChunkOutput] {
        guard let ffmpeg = ffmpegPath else {
            throw FFmpegError.binaryNotFound
        }
        guard !segments.isEmpty else { return [] }
        resetCancellation()

        let totalParts = segments.count
        let stem = metadata.url.deletingPathExtension().lastPathComponent
        let ext = metadata.url.pathExtension.isEmpty ? "mp4" : metadata.url.pathExtension
        let outputExt = (mode == .frameExact && ext.lowercased() != "mov" && ext.lowercased() != "mp4") ? "mp4" : ext

        try FileManager.default.createDirectory(at: destinationFolder, withIntermediateDirectories: true)
        wipeDestinationFolderSafely(destinationFolder, preserving: metadata.url)

        var outputs: [ChunkOutput] = []

        for (idx, seg) in segments.enumerated() {
            if checkCancelled() {
                throw FFmpegError.cancelled
            }

            let partNumber = seg.index
            let outURL = destinationFolder.appendingPathComponent("\(stem)-part-\(partNumber).\(outputExt)")

            onProgress(Double(idx) / Double(totalParts), partNumber, totalParts)

            try await runFFmpegChunk(
                ffmpeg: ffmpeg,
                inputURL: metadata.url,
                outputURL: outURL,
                startTime: seg.startTime,
                duration: max(0.1, seg.duration),
                mode: mode,
                partNumber: partNumber,
                onChunkProgress: { chunkFraction in
                    let overall = (Double(idx) + min(1.0, max(0.0, chunkFraction))) / Double(totalParts)
                    onProgress(overall, partNumber, totalParts)
                }
            )

            let size = ((try? FileManager.default.attributesOfItem(atPath: outURL.path)[.size]) as? Int64) ?? 0
            let chunk = ChunkOutput(
                index: partNumber,
                total: totalParts,
                url: outURL,
                startTime: seg.startTime,
                duration: seg.duration,
                fileSizeBytes: size
            )
            outputs.append(chunk)
            onChunkComplete(chunk)
        }

        onProgress(1.0, totalParts, totalParts)
        return outputs
    }

    private func runFFmpegChunk(
        ffmpeg: String,
        inputURL: URL,
        outputURL: URL,
        startTime: Double,
        duration: Double,
        mode: ExportSpeedMode,
        partNumber: Int,
        onChunkProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                if self.checkCancelled() {
                    continuation.resume(throwing: FFmpegError.cancelled)
                    return
                }

                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: ffmpeg)

                var args: [String] = [
                    "-hide_banner",
                    "-loglevel", "error",
                    "-y",
                    "-ss", Formatters.preciseSeconds(startTime),
                    "-i", inputURL.path,
                    "-t", Formatters.preciseSeconds(duration)
                ]

                switch mode {
                case .fastCopy:
                    args += [
                        "-c", "copy",
                        "-map", "0:v?",
                        "-map", "0:a?",
                        "-avoid_negative_ts", "make_zero"
                    ]
                case .frameExact:
                    args += [
                        "-c:v", "libx264",
                        "-preset", "veryfast",
                        "-crf", "18",
                        "-c:a", "aac",
                        "-b:a", "192k",
                        "-movflags", "+faststart"
                    ]
                }

                args += [
                    "-progress", "pipe:1",
                    "-nostats",
                    outputURL.path
                ]

                proc.arguments = args

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                proc.standardOutput = stdoutPipe
                proc.standardError = stderrPipe

                let durationMicros = max(1.0, duration * 1_000_000.0)
                var lineBuffer = ""

                stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                    let chunk = handle.availableData
                    guard !chunk.isEmpty, let text = String(data: chunk, encoding: .utf8) else { return }
                    lineBuffer += text
                    let lines = lineBuffer.components(separatedBy: .newlines)
                    lineBuffer = lines.last ?? ""
                    for line in lines.dropLast() {
                        if line.hasPrefix("out_time_us=") {
                            let val = String(line.dropFirst("out_time_us=".count))
                            if let us = Double(val), us >= 0 {
                                onChunkProgress(min(0.99, us / durationMicros))
                            }
                        } else if line == "progress=end" {
                            onChunkProgress(1.0)
                        }
                    }
                }

                do {
                    self.setActiveProcess(proc)
                    try proc.run()
                    proc.waitUntilExit()
                    stdoutPipe.fileHandleForReading.readabilityHandler = nil
                    self.setActiveProcess(nil)

                    if self.checkCancelled() {
                        try? FileManager.default.removeItem(at: outputURL)
                        continuation.resume(throwing: FFmpegError.cancelled)
                        return
                    }

                    if proc.terminationStatus == 0 {
                        onChunkProgress(1.0)
                        continuation.resume()
                    } else {
                        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                        let errText = String(data: errData, encoding: .utf8)?
                            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown ffmpeg error"
                        continuation.resume(throwing: FFmpegError.exportFailed(partNumber, errText))
                    }
                } catch {
                    stdoutPipe.fileHandleForReading.readabilityHandler = nil
                    self.setActiveProcess(nil)
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func wipeDestinationFolderSafely(_ folder: URL, preserving sourceURL: URL) {
        let fm = FileManager.default
        let resolvedFolder = folder.standardizedFileURL
        let resolvedSource = sourceURL.standardizedFileURL
        let home = fm.homeDirectoryForCurrentUser.standardizedFileURL

        // Guard against wiping root or top-level user directories
        let protected: Set<URL> = [
            URL(fileURLWithPath: "/").standardizedFileURL,
            home,
            home.appendingPathComponent("Desktop").standardizedFileURL,
            home.appendingPathComponent("Documents").standardizedFileURL,
            home.appendingPathComponent("Downloads").standardizedFileURL,
            home.appendingPathComponent("Movies").standardizedFileURL
        ]

        guard let entries = try? fm.contentsOfDirectory(
            at: resolvedFolder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return }

        let isProtected = protected.contains(resolvedFolder)
        for entry in entries {
            let resolvedEntry = entry.standardizedFileURL
            if resolvedEntry == resolvedSource { continue }
            if isProtected && !entry.lastPathComponent.contains("-part-") {
                continue
            }
            try? fm.removeItem(at: resolvedEntry)
        }
    }

    private func uniqueURL(folder: URL, baseName: String, ext: String) -> URL {
        var candidate = folder.appendingPathComponent("\(baseName).\(ext)")
        var suffix = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(baseName)_\(suffix).\(ext)")
            suffix += 1
        }
        return candidate
    }
}
