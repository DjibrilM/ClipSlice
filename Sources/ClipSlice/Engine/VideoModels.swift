import AppKit
import Foundation

enum ExportSpeedMode: String, CaseIterable, Identifiable, Codable {
    case fastCopy = "Fast Lossless"
    case frameExact = "Frame Exact"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .fastCopy:
            return "Zero re-encoding (-c copy) • Instant"
        case .frameExact:
            return "Re-encodes via libx264 • Millisecond cuts"
        }
    }
}

enum SplitStrategy: String, CaseIterable, Identifiable, Codable {
    case equalParts = "Equal Parts"
    case byDuration = "Duration"
    case byTargetSize = "Target Size"

    var id: String { rawValue }
}

enum SizeUnit: String, CaseIterable, Identifiable, Codable {
    case mb = "MB"
    case gb = "GB"

    var id: String { rawValue }

    var bytesMultiplier: Double {
        switch self {
        case .mb: return 1_000_000.0
        case .gb: return 1_000_000_000.0
        }
    }
}

struct PlannedSegment: Identifiable, Equatable {
    let index: Int          // 1-based
    let startTime: Double
    let duration: Double
    let estimatedBytes: Int64
    let totalDuration: Double

    var id: Int { index }

    var widthFraction: Double {
        guard totalDuration > 0 else { return 0 }
        return max(0, min(1, duration / totalDuration))
    }

    var durationLabel: String {
        Formatters.duration(duration)
    }

    var estimatedSizeLabel: String {
        ByteCountFormatter.string(fromByteCount: estimatedBytes, countStyle: .file)
    }
}

struct VideoMetadata: Equatable, Codable {
    let url: URL
    let filename: String
    let duration: Double
    let width: Int
    let height: Int
    let fileSizeBytes: Int64
    let codecName: String
    let fps: Double?

    var resolutionLabel: String {
        guard width > 0, height > 0 else { return "Unknown" }
        return "\(width)×\(height)"
    }

    var fileSizeLabel: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    var durationLabel: String {
        Formatters.duration(duration)
    }

    var fpsLabel: String? {
        guard let fps, fps > 0 else { return nil }
        return String(format: "%.0f fps", fps.rounded())
    }
}

struct RecentMediaItem: Identifiable, Equatable, Codable {
    let id: UUID
    let url: URL
    let filename: String
    let duration: Double
    let width: Int
    let height: Int
    let fileSizeBytes: Int64
    let codecName: String
    let thumbnailPath: String?
    let lastOpenedAt: Date
    var lastSplitParts: Int?
    var lastOutputFolder: URL?

    var durationLabel: String { Formatters.duration(duration) }
    var resolutionLabel: String { width > 0 && height > 0 ? "\(width)×\(height)" : "Video" }
    var fileSizeLabel: String { ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file) }
    var fileExists: Bool { FileManager.default.fileExists(atPath: url.path) }
}

struct ChunkOutput: Identifiable, Equatable {
    let id = UUID()
    let index: Int
    let total: Int
    let url: URL
    let startTime: Double
    let duration: Double
    let fileSizeBytes: Int64

    var filename: String { url.lastPathComponent }

    var fileSizeLabel: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    var rangeLabel: String {
        "\(Formatters.duration(startTime)) – \(Formatters.duration(startTime + duration))"
    }
}

struct SplitHistoryEntry: Identifiable, Equatable {
    let id = UUID()
    let sourceFilename: String
    let outputFolder: URL
    let chunkCount: Int
    let elapsedSeconds: Double
    let timestamp: Date
}

enum Formatters {
    static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    static func timecode(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00.0" }
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        let tenths = Int((seconds - floor(seconds)) * 10)
        return String(format: "%02d:%02d.%d", mins, secs, tenths)
    }

    static func preciseSeconds(_ seconds: Double) -> String {
        String(format: "%.3f", max(0, seconds))
    }
}
