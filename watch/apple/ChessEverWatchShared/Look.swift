import ChessEverCore
import ImageIO
import SwiftUI
import WidgetKit

extension Color {
    init(rgb: UInt32) {
        self.init(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    /// The phone's brand blue: whose clock runs, what can be acted on.
    static let brand = Color(rgb: 0x0FB4E5)
    static let rail = Color(rgb: 0x3A3A3C)
}

/// The phone's typeface at watch sizes, growing with the reader's text size.
extension Font {
    enum Weight3 { case regular, medium, bold }
    static func inter(_ size: CGFloat, _ weight: Weight3 = .medium) -> Font {
        let name = switch weight {
        case .regular: "Inter-Regular"
        case .medium: "Inter-Medium"
        case .bold: "Inter-Bold"
        }
        return .custom(name, size: size, relativeTo: .body).monospacedDigit()
    }
}

/// One line that fades out at the end instead of breaking off with dots.
struct FadingText: View {
    let text: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(text).lineLimit(1).fixedSize()
            // Hidden, it gives the line its height and takes only the width there is.
            Text(text).lineLimit(1).hidden().overlay(alignment: .leading) { Text(text).lineLimit(1).fixedSize() }
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
        }
        .accessibilityLabel(text)
    }
}

struct Flag: View {
    let federation: String?
    var height: CGFloat = 9
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        if let picture = federation.flatMap(Pictures.flag) {
            Image(decorative: picture, scale: 1).resizable().interpolation(.high)
                .frame(width: height * 4 / 3, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 1.5)).opacity(dimmed ? 0.7 : 1)
        }
    }
}

/// The colour a player has, as the phone marks it on game cards.
struct ColorMark: View {
    let side: Side
    /// One-colour faces read only how solid something is: black would turn
    /// white there, so Black's square stays open.
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        RoundedRectangle(cornerRadius: 2).fill(side == .white ? .white : mode == .fullColor ? .black : .clear)
            .strokeBorder(.white.opacity(0.55), lineWidth: 1).frame(width: 8, height: 8)
            .accessibilityLabel(side == .white ? "White" : "Black")
    }
}

/// Pictures decoded once, at exactly the pixels they are shown in.
@MainActor enum Pictures {
    static var made = [String: CGImage]()

    static func piece(_ set: String, _ piece: Piece, pixels: Int) -> CGImage? {
        picture("piece_sets/\(set)/\(piece.fileName).png", pixels: pixels)
    }

    static func flag(_ federation: String) -> CGImage? { picture("flags/\(federation).png", pixels: 48) }

    /// The phone's owl, rabbit and bolt.
    static func timeControl(_ name: String) -> CGImage? {
        ["classical", "rapid", "blitz", "bullet"].first { name.contains($0) }.flatMap { picture("time/\($0).png", pixels: 40) }
    }

    /// A player's photo, no larger than any screen shows it.
    static func photo(_ data: Data, pixels: Int = 200) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap {
            CGImageSourceCreateThumbnailAtIndex($0, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixels,
            ] as CFDictionary)
        }
    }

    static func board(_ file: String, pixels: Int) -> CGImage? { picture("boards/\(file.prefix { $0 != "." }).jpg", pixels: pixels) }

    private static func picture(_ path: String, pixels: Int) -> CGImage? {
        let key = "\(path)@\(pixels)"
        if let known = made[key] { return known }
        guard let url = Bundle.main.resourceURL?.appending(path: path),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixels,
              ] as CFDictionary) else { return nil }
        made[key] = picture
        return picture
    }
}
