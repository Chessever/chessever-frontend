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

/// The look of the watch app: the board gives the colours. Rows are a green-black
/// lifted off the black glass toward the dark square, and quiet text carries the
/// same faint green. The watch's own typeface, numbers in even widths.
extension Color {
    static let surface = Color(rgb: 0x151A14)
    static let pressed = Color(rgb: 0x222A20)
    static let ink = Color(rgb: 0xF5F5F5)
    static let quiet = Color(rgb: 0xADB5A8)
    static let lost = Color(rgb: 0xF5453A)
    static let drawn = Color(rgb: 0x868C97)
}

private struct Type: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    /// Grows with the reader's text size.
    @ScaledMetric(relativeTo: .body) private var scale = 1.0

    func body(content: Content) -> some View { content.font(.system(size: size * scale, weight: weight).monospacedDigit()) }
}

extension View {
    func type(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View { modifier(Type(size: size, weight: weight)) }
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
