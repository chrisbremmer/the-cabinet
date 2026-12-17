import SwiftUI
import CabinetCore
import ImageIO

extension Color {
    init(hex: Int) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
                  blue: Double(hex & 255) / 255)
    }
    static let surface = Color(hex: 0x19191D)
    static let rail = Color(hex: 0x121215)
    static let raised = Color(hex: 0x28282E)
    static let ink = Color(hex: 0xFAF5EB)
    static let muted = Color(hex: 0xAAA9B3)
    static let honey = Color(hex: 0xFFB963)
    static let fresh = Color(hex: 0x7AD7B1)
    static let iris = Color(hex: 0xC0A6FF)
    static let hair = Color.white.opacity(0.085)
}

extension Font {
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .rounded) }
    static let micro = Font.system(size: 11, weight: .semibold, design: .monospaced)
}

struct ActionStyle: ButtonStyle {
    var primary = false
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        ActionBody(configuration: configuration, primary: primary, compact: compact)
    }
    private struct ActionBody: View {
        var configuration: ButtonStyleConfiguration
        var primary: Bool
        var compact: Bool
        @State private var over = false
        @Environment(\.isEnabled) var enabled
        var body: some View {
            configuration.label.font(.system(size: compact ? 13 : 14, weight: .semibold))
                .foregroundStyle(primary ? Color.rail : .ink)
                .padding(.horizontal, compact ? 12 : 17).frame(height: compact ? 33 : 42)
                .background(primary ? Color.honey : .raised, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.hair))
                .brightness(configuration.isPressed ? -0.12 : over ? 0.09 : 0)
                .opacity(enabled ? 1 : 0.4).onHover { over = $0 }
        }
    }
}

struct Glyph: View {
    var symbol: String
    var label: String
    init(_ symbol: String, _ label: String) { self.symbol = symbol; self.label = label }
    var body: some View {
        Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 29, height: 29)
            .contentShape(Rectangle()).accessibilityLabel(label).help(label)
    }
}

struct Eyebrow: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title.uppercased()).font(.micro).tracking(1.2).foregroundStyle(Color.muted)
    }
}

struct Mark: View {
    var body: some View {
        Canvas { context, size in
            let grid = ["..aaaaaaaaaaaa..",".acccccccccccca.",".abbbbbbbbbbbba.",
                        ".aaaaaaaaaaaaaa.","..a..........a..","..a....cc....a..",
                        "..a...cccc...a..","..a....cc....a..","..a..........a..",
                        ".aaaaaaaaaaaaaa.","accccccaaaaabbaa","aaaaaaaaaaaaaaaa",
                        "..a..........a..","..a..bb......a..","..a..........a..","..aaaaaaaaaaaa.."]
            let s = size.width / 16
            for (y, row) in grid.enumerated() {
                for (x, c) in row.enumerated() where c != "." {
                    let color: Color = c == "c" ? .ink : c == "b" ? Color(hex: 0xFF6948) : .honey
                    context.fill(Path(CGRect(x: CGFloat(x)*s, y: CGFloat(y)*s, width: s, height: s)), with: .color(color))
                }
            }
        }.frame(width: 32, height: 32).accessibilityHidden(true)
    }
}

private let thumbnails: NSCache<NSURL, NSImage> = {
    let cache = NSCache<NSURL, NSImage>()
    cache.totalCostLimit = 95 << 20
    return cache
}()

struct Artwork: View {
    let url: URL?
    let title: String
    var fit = false
    var pixel = false
    @State private var image: NSImage?
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.raised
                if let image {
                    Image(nsImage: image).resizable().interpolation(pixel ? .none : .high)
                        .aspectRatio(contentMode: fit ? .fit : .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                } else {
                    VStack(spacing: 14) {
                        Mark()
                        Text(title).font(.display(19)).multilineTextAlignment(.center).padding(.horizontal)
                    }.foregroundStyle(Color.ink)
                }
            }.clipped()
        }.task(id: url) {
            image = nil
            guard let url else { return }
            if let value = thumbnails.object(forKey: url as NSURL) { image = value; return }
            let result = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1600,
                    kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true
                ] as CFDictionary)
            }.value
            if let result, !Task.isCancelled {
                let value = NSImage(cgImage: result, size: .zero)
                thumbnails.setObject(value, forKey: url as NSURL, cost: result.bytesPerRow * result.height)
                image = value
            }
        }
    }
}

extension Game {
    var stateTitle: String {
        if project == nil { return "Imported" }
        return status == "released" ? "Released" : status == "archived" ? "Archived" : "In development"
    }
    var tint: Color { status == "released" ? .fresh : project == nil || status == "archived" ? .muted : .iris }
    var category: String { genre.first ?? platform.uppercased() }
}

struct Status: View {
    let game: Game
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(game.tint).frame(width: 6, height: 6)
            Text(game.stateTitle)
        }.foregroundStyle(game.tint).font(.system(size: 12, weight: .medium)).fixedSize()
    }
}
