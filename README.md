<p align="center">
  <img src="Resources/AppIcon_1024.png" alt="ClipSlice Logo" width="128" />
</p>

<h1 align="center">ClipSlice</h1>

<p align="center">
  A native macOS video splitting app built with SwiftUI, AVFoundation, LibVLC, and FFmpeg.<br />
  Drop in a video, preview it on a scrubbable filmstrip timeline, choose how to slice it, and export lossless or frame-accurate chunks in seconds.
</p>

## Features

- **Flexible Splitting Strategies**
  - **Equal Parts** — Split a video into *N* equal-length chunks (`2–50` parts, with quick presets for 2, 3, 4, 6, 8).
  - **By Duration** — Split into fixed-length clips (presets for `15s`, `30s`, `60s`, `3m`, `5m`, or custom seconds).
  - **By Target Size** — Split to fit a target file size per chunk (`MB` or `GB`, with presets from `25 MB` to `1 GB`).
- **Two Export Engines**
  - **Fast Lossless (`-c copy`)** — Zero re-encoding for near-instant exports.
  - **Frame Exact (`libx264`)** — Re-encodes for millisecond-accurate cut boundaries.
- **Hybrid Hardware Playback**
  - Uses Apple's **AVPlayer** for native containers (`.mp4`, `.mov`, `.m4v`) for instant, zero-glitch seeking.
  - Automatically switches to **LibVLC** (via `/Applications/VLC.app`) for non-native formats (`.mkv`, `.webm`, `.avi`, `.flv`, `.ts`, 4K H.264/HEVC/AV1, and AC3/EAC3/DTS audio).
- **Interactive Filmstrip Timeline**
  - Live thumbnail strip, timecode ruler, zoom (`1×–4×`), click-to-seek and drag-to-scrub playhead, visual cut markers, and one-click slice jumping.
- **Native macOS Experience**
  - Adaptive Light & Dark Mode with macOS 26 Liquid Glass styling (and `.ultraThinMaterial` fallback on macOS 14–15).
  - Drag-and-drop video loading anywhere on the window or onto the app icon.
  - Live progress in the **Menu Bar** popover (`MenuBarExtra`), **Dock** icon (via [DockProgress](https://github.com/sindresorhus/DockProgress)), and macOS notifications upon completion.
  - Persistent recent media bin with cached thumbnails.

## Requirements

- **macOS 14.0 (Sonoma)** or later
- **Swift 5.9+** / Xcode Command Line Tools
- **FFmpeg** (`ffmpeg` and `ffprobe`) installed via Homebrew or `/usr/local/bin`:
  ```bash
  brew install ffmpeg
  ```
- **VLC** *(optional)* — Install [VLC](https://www.videolan.org/vlc/) in `/Applications/VLC.app` to enable hardware playback for `.mkv`, `.webm`, `.avi`, and other non-Apple containers.

## Getting Started

### Build & Run (SwiftPM)

```bash
swift run
```

### Live Development Mode

Watch `Sources/` and `Package.swift` for changes, automatically rebuilding and relaunching on save:

```bash
./dev.sh
```

### Package Standalone `.app` Bundle

Build a release binary and package `build/ClipSlice.app` (with `Info.plist`, app icon, and ad-hoc code signing):

```bash
./build-app.sh
open build/ClipSlice.app
```

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘O` | Open video file |
| `⇧⌘D` | Choose destination folder |
| `⌘R` | Reveal output folder in Finder |
| `Space` | Play / Pause |
| `⌘Return` | Start export |

## Project Structure

```text
ClipSlice/
├── Package.swift
├── build-app.sh                          # Release build & .app bundle packager
├── dev.sh                                # File-watching debug rebuild & relaunch script
├── Resources/                            # App icon and static assets
└── Sources/ClipSlice/
    ├── ClipSliceApp.swift                # @main App entry, window commands & MenuBarExtra
    ├── Theme/
    │   └── TactileTheme.swift            # Adaptive color tokens, Liquid Glass wrappers & controls
    ├── Engine/
    │   ├── ClipSliceStore.swift          # MainActor observable app state & playback coordinator
    │   ├── FFmpegSplitterEngine.swift    # FFmpeg/ffprobe metadata probing & chunk exporting
    │   ├── LibVLCPlayerController.swift  # Dynamic libvlc.5.dylib hardware playback controller
    │   └── VideoModels.swift             # Domain models, formatters & history entries
    └── Views/
        ├── ContentView.swift             # Root window container
        ├── StudioWorkspaceView.swift     # Workspace layout, drop target & toolbar
        ├── TimelineEditorPanel.swift     # Bottom timeline card orchestrator
        ├── VideoPreviewCanvas.swift      # AVPlayerLayer NSViewRepresentable surface
        ├── MenuBarStatusView.swift       # Menu bar popover with live progress & history
        ├── Components/                   # Reusable UI primitives
        │   ├── StudioCard.swift          # StudioCard, SectionHeaderLabel, URL path helpers
        │   ├── DropOverlayView.swift     # Dashed drag-and-drop overlay
        │   └── MediaBinTile.swift        # ThumbnailCache & recent media grid tile
        ├── Studio/                       # Rail, drawers & video monitor widgets
        │   ├── StudioIconRail.swift      # StudioToolTab & vertical icon rail
        │   ├── StudioLeftDrawer.swift    # Left drawer shell & header
        │   ├── MediaDrawerView.swift     # Media import bar & recent grid
        │   ├── SettingsDrawerView.swift  # Strategy inputs, export engine picker & slice plan
        │   ├── OutputDrawerView.swift    # Destination folder card & exported slices list
        │   └── VideoMonitorStageView.swift # Monitor surface, floating HUD & empty/loading states
        └── Timeline/                     # Timeline sub-widgets
            ├── TimelineTransportBar.swift # Rule badge, play/pause, timecode, volume & zoom
            ├── TimelineTrackView.swift   # Ruler, filmstrip, playhead & clickable slice bars
            └── ExportCompleteBanner.swift # Export completion status strip
```

## Local Data & Output Paths

- **Default Export Folder:** `~/Movies/ClipSlice` (customizable from the toolbar or Output drawer; persisted in `UserDefaults`).
- **Library & Thumbnail Cache:** `~/Library/Application Support/ClipSlice/` (`library.json` and `Thumbnails/`).
# ClipSlice
