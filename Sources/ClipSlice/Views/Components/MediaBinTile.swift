import AppKit
import SwiftUI

enum ThumbnailCache {
    private static var cache: [String: NSImage] = [:]

    static func image(at path: String) -> NSImage? {
        if let existing = cache[path] { return existing }
        guard let loaded = NSImage(contentsOfFile: path) else { return nil }
        cache[path] = loaded
        return loaded
    }
}

/// Thumbnail tile representing a recent video in the Media bin grid.
struct MediaBinTile: View {
    let item: RecentMediaItem
    let isActive: Bool
    let onSelect: () -> Void
    let onRemove: () -> Void
    @State private var isHovered = false

    private var cachedThumbnail: NSImage? {
        guard let path = item.thumbnailPath else { return nil }
        return ThumbnailCache.image(at: path)
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 5) {
                ZStack {
                    Color.primary.opacity(0.06)
                        .overlay {
                            if let img = cachedThumbnail {
                                Image(nsImage: img)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Color(hex: 0x181818)
                                    .overlay(
                                        Image(systemName: "film")
                                            .font(.system(size: 16))
                                            .foregroundStyle(.white.opacity(0.4))
                                    )
                            }
                        }
                        .clipped()

                    LinearGradient(
                        colors: [Color.clear, Color.black.opacity(0.45)],
                        startPoint: .center,
                        endPoint: .bottom
                    )

                    VStack {
                        HStack {
                            Spacer()
                            if isHovered {
                                Button(action: onRemove) {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 18, height: 18)
                                        .background(Circle().fill(Color.black.opacity(0.65)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Spacer()
                        HStack {
                            Spacer()
                            Text(item.durationLabel)
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.black.opacity(0.65)))
                        }
                    }
                    .padding(5)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            isActive ? Color.accentColor : TactilePalette.subtleBorder,
                            lineWidth: isActive ? 2 : 1
                        )
                )

                Text(item.filename)
                    .font(.system(size: 10.5, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
