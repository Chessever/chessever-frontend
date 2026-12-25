import ChessEverCore
import ImageIO
import SwiftUI

/// The board and pieces the reader chose on the phone.
struct BoardLook: Equatable {
    var theme: Int?
    var pieces: Int?
}

extension EnvironmentValues {
    @Entry var boardLook = BoardLook()
}

extension Color {
    init(rgb: UInt32) {
        self.init(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    /// The phone's brand blue: whose clock runs, what can be acted on.
    static let brand = Color(rgb: 0x0FB4E5)
    static let rail = Color(rgb: 0x3A3A3C)
}

/// A board at any size, with every square on whole pixels. With the wrist
/// down it stays readable in place, only darker.
struct BoardView: View {
    let fen: String
    var lastMove: String?
    var flipped = false
    var look: BoardLook?
    @Environment(\.boardLook) private var chosen
    @Environment(\.displayScale) private var scale
    @Environment(\.isLuminanceReduced) private var dimmed

    /// The largest board of whole-pixel squares that fits.
    static func side(fitting width: CGFloat, scale: CGFloat) -> CGFloat { (width * scale / 8).rounded(.down) * 8 / scale }

    var body: some View {
        let look = look ?? chosen
        Canvas(rendersAsynchronously: false) { context, size in
            let side = Self.side(fitting: min(size.width, size.height), scale: scale)
            let square = side / 8
            let origin = CGPoint(x: ((size.width - side) / 2 * scale).rounded() / scale,
                                 y: ((size.height - side) / 2 * scale).rounded() / scale)
            func rect(_ s: Square) -> CGRect {
                let file = flipped ? 7 - s.file : s.file, row = flipped ? s.rank : 7 - s.rank
                return CGRect(x: origin.x + CGFloat(file) * square, y: origin.y + CGFloat(row) * square,
                              width: square, height: square)
            }
            let theme = BoardTheme.at(look.theme)
            let board = CGRect(origin: origin, size: CGSize(width: side, height: side))
            context.clip(to: Path(roundedRect: board, cornerRadius: max(2, side / 48)))
            if !dimmed, let picture = theme.image.flatMap({ Pictures.board($0, pixels: Int(side * scale)) }) {
                context.draw(Image(decorative: picture, scale: scale), in: board)
            } else {
                for i in 0..<64 {
                    let s = Square(i), light = (s.file + s.rank) % 2 == 1
                    let color = dimmed ? (light ? 0x3E3E42 : 0x232326) : (light ? theme.light : theme.dark)
                    context.fill(Path(rect(s)), with: .color(Color(rgb: color)))
                }
            }
            for name in [lastMove?.prefix(2), lastMove?.dropFirst(2).prefix(2)] {
                guard let s = name.flatMap({ Square(String($0)) }) else { continue }
                context.fill(Path(rect(s)), with: .color(Color(rgb: dimmed ? 0x4A5366 : lastMoveColor)))
            }
            let set = pieceSet(at: look.pieces)
            for (s, piece) in Self.pieces(fen) {
                guard let picture = Pictures.piece(set, piece, pixels: Int(square * scale)) else { continue }
                var layer = context
                if dimmed, piece.side == .white { layer.opacity = 0.7 }
                if dimmed, piece.side == .black {
                    // Black pieces would vanish on dark squares.
                    for _ in 0..<2 { layer.addFilter(.shadow(color: Color(white: 0.7), radius: 0.5)) }
                }
                layer.draw(Image(decorative: picture, scale: scale), in: rect(s))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(Text(fen.contains(" w ") ? "Board, White to move" : "Board, Black to move"))
    }

    /// Only the pieces: a relay may publish a position our rules would refuse.
    static func pieces(_ fen: String) -> [(Square, Piece)] {
        var out = [(Square, Piece)](), rank = 7, file = 0
        for c in fen.utf8 {
            if c == 32 { break }
            if c == 47 { rank -= 1; file = 0; continue }
            if (49...56).contains(c) { file += Int(c) - 48; continue }
            if let piece = Piece(letter: c), file < 8, rank >= 0 { out.append((Square(rank * 8 + file), piece)) }
            file += 1
        }
        return out
    }
}

/// Pictures decoded once, at exactly the pixels they are shown in.
@MainActor private enum Pictures {
    static var made = [String: CGImage]()

    static func piece(_ set: String, _ piece: Piece, pixels: Int) -> CGImage? {
        picture("piece_sets/\(set)/\(piece.fileName).png", pixels: pixels)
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
