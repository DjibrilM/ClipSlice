import AppKit
import Darwin
import Foundation
import SwiftUI

/// High-performance hardware-accelerated video player powered by `/Applications/VLC.app`'s `libvlc.5.dylib`.
/// Plays MKV, MP4, MOV, WebM, AVI, 4K H.264/HEVC/AV1, and AC3/EAC3/DTS/AAC audio natively with instant seeking.
final class LibVLCPlayerController: @unchecked Sendable {
    private typealias NewFn = @convention(c) (Int32, UnsafePointer<UnsafePointer<CChar>?>?) -> OpaquePointer?
    private typealias ReleaseFn = @convention(c) (OpaquePointer?) -> Void
    private typealias MediaNewPathFn = @convention(c) (OpaquePointer?, UnsafePointer<CChar>?) -> OpaquePointer?
    private typealias MediaReleaseFn = @convention(c) (OpaquePointer?) -> Void
    private typealias MPNewFn = @convention(c) (OpaquePointer?) -> OpaquePointer?
    private typealias MPReleaseFn = @convention(c) (OpaquePointer?) -> Void
    private typealias MPSetMediaFn = @convention(c) (OpaquePointer?, OpaquePointer?) -> Void
    private typealias MPSetNSObjectFn = @convention(c) (OpaquePointer?, UnsafeMutableRawPointer?) -> Void
    private typealias MPPlayFn = @convention(c) (OpaquePointer?) -> Int32
    private typealias MPSetPauseFn = @convention(c) (OpaquePointer?, Int32) -> Void
    private typealias MPStopFn = @convention(c) (OpaquePointer?) -> Void
    private typealias MPSetTimeFn = @convention(c) (OpaquePointer?, Int64) -> Void
    private typealias MPGetTimeFn = @convention(c) (OpaquePointer?) -> Int64
    private typealias MPGetStateFn = @convention(c) (OpaquePointer?) -> Int32
    private typealias MPIsPlayingFn = @convention(c) (OpaquePointer?) -> Int32
    private typealias MPSetVolumeFn = @convention(c) (OpaquePointer?, Int32) -> Int32
    private typealias MPSetMuteFn = @convention(c) (OpaquePointer?, Int32) -> Void

    private var libHandle: UnsafeMutableRawPointer?
    private var coreHandle: UnsafeMutableRawPointer?
    private var vlcInstance: OpaquePointer?
    private var mediaPlayer: OpaquePointer?

    private var fnNew: NewFn?
    private var fnRelease: ReleaseFn?
    private var fnMediaNewPath: MediaNewPathFn?
    private var fnMediaRelease: MediaReleaseFn?
    private var fnMPNew: MPNewFn?
    private var fnMPRelease: MPReleaseFn?
    private var fnMPSetMedia: MPSetMediaFn?
    private var fnMPSetNSObject: MPSetNSObjectFn?
    private var fnMPPlay: MPPlayFn?
    private var fnMPSetPause: MPSetPauseFn?
    private var fnMPStop: MPStopFn?
    private var fnMPSetTime: MPSetTimeFn?
    private var fnMPGetTime: MPGetTimeFn?
    private var fnMPGetState: MPGetStateFn?
    private var fnMPIsPlaying: MPIsPlayingFn?
    private var fnMPSetVolume: MPSetVolumeFn?
    private var fnMPSetMute: MPSetMuteFn?

    private weak var attachedView: NSView?
    private var pendingURL: URL?
    private var pollTimer: DispatchSourceTimer?
    private var lastReportedTime: Double = -1
    private var desiredVolume: Int32 = 100
    private var desiredMuted: Bool = false

    // Serialized seek coalescing + scrub guard so rapid timeline drags never flood or glitch libvlc
    private let commandQueue = DispatchQueue(label: "com.jibrilm.ClipSlice.libvlc.cmd", qos: .userInteractive)
    private let stateLock = NSLock()
    private var isScrubbing: Bool = false
    private var desiredPlaying: Bool = false
    private var ignorePollUntil: CFAbsoluteTime = 0
    private var pendingSeekMs: Int64?
    private var isSeekDrainScheduled: Bool = false
    private var loadGeneration: Int = 0

    let isAvailable: Bool

    var onTimeUpdate: ((Double) -> Void)?
    var onPlayingChange: ((Bool) -> Void)?

    init() {
        let vlcLibDir = "/Applications/VLC.app/Contents/MacOS/lib"
        let vlcPluginDir = "/Applications/VLC.app/Contents/MacOS/plugins"
        let corePath = "\(vlcLibDir)/libvlccore.9.dylib"
        let vlcPath = "\(vlcLibDir)/libvlc.5.dylib"

        guard FileManager.default.fileExists(atPath: vlcPath) else {
            self.isAvailable = false
            return
        }

        setenv("VLC_PLUGIN_PATH", vlcPluginDir, 1)

        // Load libvlccore first so libvlc resolves all symbols cleanly
        self.coreHandle = dlopen(corePath, RTLD_NOW | RTLD_GLOBAL)
        guard let handle = dlopen(vlcPath, RTLD_NOW | RTLD_LOCAL) else {
            self.isAvailable = false
            return
        }
        self.libHandle = handle

        func sym<T>(_ name: String) -> T? {
            guard let ptr = dlsym(handle, name) else { return nil }
            return unsafeBitCast(ptr, to: T.self)
        }

        fnNew = sym("libvlc_new")
        fnRelease = sym("libvlc_release")
        fnMediaNewPath = sym("libvlc_media_new_path")
        fnMediaRelease = sym("libvlc_media_release")
        fnMPNew = sym("libvlc_media_player_new")
        fnMPRelease = sym("libvlc_media_player_release")
        fnMPSetMedia = sym("libvlc_media_player_set_media")
        fnMPSetNSObject = sym("libvlc_media_player_set_nsobject")
        fnMPPlay = sym("libvlc_media_player_play")
        fnMPSetPause = sym("libvlc_media_player_set_pause")
        fnMPStop = sym("libvlc_media_player_stop")
        fnMPSetTime = sym("libvlc_media_player_set_time")
        fnMPGetTime = sym("libvlc_media_player_get_time")
        fnMPGetState = sym("libvlc_media_player_get_state")
        fnMPIsPlaying = sym("libvlc_media_player_is_playing")
        fnMPSetVolume = sym("libvlc_audio_set_volume")
        fnMPSetMute = sym("libvlc_audio_set_mute")

        let args = [
            "--no-video-title-show",
            "--no-osd",
            "--quiet",
            "--input-fast-seek",
            "--avcodec-fast"
        ]
        let cArgs: [UnsafePointer<CChar>?] = args.map { UnsafePointer(strdup($0)) }
        defer {
            for ptr in cArgs where ptr != nil {
                free(UnsafeMutableRawPointer(mutating: ptr))
            }
        }

        let newFn = fnNew
        let instance = cArgs.withUnsafeBufferPointer { buf in
            newFn?(Int32(args.count), buf.baseAddress)
        }
        guard let instance, let mp = fnMPNew?(instance) else {
            self.isAvailable = false
            return
        }

        self.vlcInstance = instance
        self.mediaPlayer = mp
        self.isAvailable = true
        startPolling()
    }

    func attach(to view: NSView) {
        guard isAvailable, let mp = mediaPlayer else { return }
        if attachedView === view { return }
        attachedView = view
        fnMPSetNSObject?(mp, Unmanaged.passUnretained(view).toOpaque())

        if let url = pendingURL {
            pendingURL = nil
            loadInternal(url: url, autoPlay: false)
        }
    }

    func load(url: URL, autoPlay: Bool = false) {
        guard isAvailable else { return }
        if attachedView == nil {
            pendingURL = url
            return
        }
        loadInternal(url: url, autoPlay: autoPlay)
    }

    private func loadInternal(url: URL, autoPlay: Bool) {
        guard let inst = vlcInstance, let mp = mediaPlayer else { return }
        stateLock.lock()
        loadGeneration += 1
        let gen = loadGeneration
        pendingSeekMs = nil
        isScrubbing = false
        desiredPlaying = autoPlay
        ignorePollUntil = CFAbsoluteTimeGetCurrent() + 0.5
        lastReportedTime = 0
        stateLock.unlock()

        commandQueue.async { [weak self] in
            guard let self else { return }
            self.fnMPStop?(mp)

            let media = url.path.withCString { cPath in
                self.fnMediaNewPath?(inst, cPath)
            }
            guard let media else { return }
            self.fnMPSetMedia?(mp, media)
            self.fnMediaRelease?(media)

            _ = self.fnMPPlay?(mp)
            _ = self.fnMPSetVolume?(mp, self.desiredVolume)
            self.fnMPSetMute?(mp, self.desiredMuted ? 1 : 0)

            if !autoPlay {
                // Brief start so first frame decodes onto the surface, then pause cleanly at 0
                self.commandQueue.asyncAfter(deadline: .now() + 0.16) { [weak self] in
                    guard let self else { return }
                    self.stateLock.lock()
                    let isStale = self.loadGeneration != gen
                    self.stateLock.unlock()
                    guard !isStale else { return }
                    self.fnMPSetPause?(mp, 1)
                    self.fnMPSetTime?(mp, 0)
                    DispatchQueue.main.async { [weak self] in
                        self?.onPlayingChange?(false)
                    }
                }
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.onPlayingChange?(true)
                }
            }
        }
    }

    func play() {
        guard isAvailable, let mp = mediaPlayer else { return }
        stateLock.lock()
        loadGeneration += 1
        isScrubbing = false
        desiredPlaying = true
        stateLock.unlock()
        commandQueue.async { [weak self] in
            guard let self else { return }
            _ = self.fnMPPlay?(mp)
            self.fnMPSetPause?(mp, 0)
            _ = self.fnMPSetVolume?(mp, self.desiredVolume)
            self.fnMPSetMute?(mp, self.desiredMuted ? 1 : 0)
            DispatchQueue.main.async { [weak self] in
                self?.onPlayingChange?(true)
            }
        }
    }

    func pause() {
        guard isAvailable, let mp = mediaPlayer else { return }
        stateLock.lock()
        loadGeneration += 1
        desiredPlaying = false
        stateLock.unlock()
        commandQueue.async { [weak self] in
            guard let self else { return }
            self.fnMPSetPause?(mp, 1)
            DispatchQueue.main.async { [weak self] in
                self?.onPlayingChange?(false)
            }
        }
    }

    func stop() {
        guard isAvailable, let mp = mediaPlayer else { return }
        stateLock.lock()
        loadGeneration += 1
        pendingSeekMs = nil
        isScrubbing = false
        desiredPlaying = false
        stateLock.unlock()
        pendingURL = nil
        commandQueue.async { [weak self] in
            guard let self else { return }
            self.fnMPStop?(mp)
            DispatchQueue.main.async { [weak self] in
                self?.onPlayingChange?(false)
            }
        }
    }

    func beginScrubbing() {
        stateLock.lock()
        isScrubbing = true
        ignorePollUntil = CFAbsoluteTimeGetCurrent() + 0.6
        stateLock.unlock()
    }

    func scrub(to seconds: Double) {
        stateLock.lock()
        isScrubbing = true
        ignorePollUntil = CFAbsoluteTimeGetCurrent() + 0.6
        stateLock.unlock()
        // Coalesce drags (~12 Hz) without pausing libvlc — avoids pause/seek/resume decoder glitches
        enqueueCoalescedSeek(to: seconds, delay: 0.08)
    }

    func endScrubbing(at seconds: Double) {
        let clamped = max(0, seconds)
        let ms = Int64(clamped * 1000.0)

        stateLock.lock()
        isScrubbing = false
        let shouldKeepPlaying = desiredPlaying
        ignorePollUntil = CFAbsoluteTimeGetCurrent() + 0.35
        pendingSeekMs = nil
        isSeekDrainScheduled = false
        lastReportedTime = clamped
        stateLock.unlock()

        guard isAvailable, let mp = mediaPlayer else { return }
        commandQueue.async { [weak self] in
            self?.performSeekLocked(mp: mp, ms: ms, keepPlaying: shouldKeepPlaying)
        }
    }

    func seek(to seconds: Double) {
        let clamped = max(0, seconds)
        let ms = Int64(clamped * 1000.0)

        stateLock.lock()
        isScrubbing = false
        let shouldKeepPlaying = desiredPlaying
        ignorePollUntil = CFAbsoluteTimeGetCurrent() + 0.35
        pendingSeekMs = nil
        isSeekDrainScheduled = false
        lastReportedTime = clamped
        stateLock.unlock()

        guard isAvailable, let mp = mediaPlayer else { return }
        commandQueue.async { [weak self] in
            self?.performSeekLocked(mp: mp, ms: ms, keepPlaying: shouldKeepPlaying)
        }
    }

    private func performSeekLocked(mp: OpaquePointer, ms: Int64, keepPlaying: Bool) {
        let state = fnMPGetState?(mp) ?? 0
        // State 5 = Stopped, 6 = Ended: libvlc ignores set_time unless restarted first
        if state == 5 || state == 6 || state == 0 {
            _ = fnMPPlay?(mp)
            fnMPSetTime?(mp, ms)
            if !keepPlaying {
                fnMPSetPause?(mp, 1)
            }
        } else {
            fnMPSetTime?(mp, ms)
            if keepPlaying {
                fnMPSetPause?(mp, 0)
                // Re-verify after VLC demuxer processes the async seek so it never stalls paused
                commandQueue.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                    guard let self, let mp = self.mediaPlayer else { return }
                    self.stateLock.lock()
                    let stillWantPlay = self.desiredPlaying && !self.isScrubbing
                    self.stateLock.unlock()
                    if stillWantPlay && (self.fnMPIsPlaying?(mp) ?? 0) == 0 {
                        _ = self.fnMPPlay?(mp)
                        self.fnMPSetPause?(mp, 0)
                    }
                }
            }
        }
    }

    private func enqueueCoalescedSeek(to seconds: Double, delay: TimeInterval) {
        guard isAvailable, mediaPlayer != nil else { return }
        let clamped = max(0, seconds)
        let ms = Int64(clamped * 1000.0)

        stateLock.lock()
        pendingSeekMs = ms
        lastReportedTime = clamped
        let shouldSchedule = !isSeekDrainScheduled
        if shouldSchedule {
            isSeekDrainScheduled = true
        }
        stateLock.unlock()

        guard shouldSchedule else { return }

        commandQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, let mp = self.mediaPlayer else { return }
            self.stateLock.lock()
            let targetMs = self.pendingSeekMs
            let shouldKeepPlaying = self.desiredPlaying
            self.pendingSeekMs = nil
            self.isSeekDrainScheduled = false
            let stillScrubbing = self.isScrubbing
            if stillScrubbing {
                self.ignorePollUntil = CFAbsoluteTimeGetCurrent() + 0.35
            }
            self.stateLock.unlock()

            if let targetMs {
                self.performSeekLocked(mp: mp, ms: targetMs, keepPlaying: shouldKeepPlaying)
            }
        }
    }

    func setVolume(_ normalized: Float) {
        desiredVolume = Int32(min(100, max(0, Int((normalized * 100).rounded()))))
        guard isAvailable, let mp = mediaPlayer else { return }
        let vol = desiredVolume
        commandQueue.async { [weak self] in
            _ = self?.fnMPSetVolume?(mp, vol)
        }
    }

    func setMuted(_ muted: Bool) {
        desiredMuted = muted
        guard isAvailable, let mp = mediaPlayer else { return }
        commandQueue.async { [weak self] in
            self?.fnMPSetMute?(mp, muted ? 1 : 0)
        }
    }

    private func startPolling() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInteractive))
        timer.schedule(deadline: .now() + 0.1, repeating: .milliseconds(70))
        timer.setEventHandler { [weak self] in
            guard let self, let mp = self.mediaPlayer else { return }
            self.stateLock.lock()
            let scrubbing = self.isScrubbing
            let ignoreUntil = self.ignorePollUntil
            self.stateLock.unlock()

            if scrubbing || CFAbsoluteTimeGetCurrent() < ignoreUntil {
                return
            }

            let playing = (self.fnMPIsPlaying?(mp) ?? 0) != 0
            if playing {
                let ms = self.fnMPGetTime?(mp) ?? -1
                if ms >= 0 {
                    let secs = Double(ms) / 1000.0
                    self.stateLock.lock()
                    let delta = abs(secs - self.lastReportedTime)
                    if delta >= 0.05 {
                        self.lastReportedTime = secs
                    }
                    self.stateLock.unlock()

                    if delta >= 0.05 {
                        DispatchQueue.main.async { [weak self] in
                            self?.onTimeUpdate?(secs)
                        }
                    }
                }
            }
        }
        timer.resume()
        pollTimer = timer
    }

    deinit {
        pollTimer?.cancel()
        if let mp = mediaPlayer {
            fnMPStop?(mp)
            fnMPRelease?(mp)
        }
        if let inst = vlcInstance {
            fnRelease?(inst)
        }
        if let h = libHandle { dlclose(h) }
        if let c = coreHandle { dlclose(c) }
    }
}

final class VLCVideoNSView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

struct VLCVideoSurfaceView: NSViewRepresentable {
    let controller: LibVLCPlayerController

    func makeNSView(context: Context) -> VLCVideoNSView {
        let view = VLCVideoNSView()
        controller.attach(to: view)
        return view
    }

    func updateNSView(_ nsView: VLCVideoNSView, context: Context) {
        controller.attach(to: nsView)
    }
}
