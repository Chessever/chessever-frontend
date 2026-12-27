import ChessEverCore
import SwiftUI

/// The board and pieces the reader chose on the phone.
struct BoardLook: Equatable {
    var theme: Int?
    var pieces: Int?
}

extension EnvironmentValues {
    @Entry var boardLook = BoardLook()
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
            // The watch's own green board, unless the reader chose another on the phone.
            let own = look.theme == nil || look.theme == BoardTheme.standard
            let theme = own ? BoardTheme(name: "Watch", light: 0xBDC4B8, dark: 0x596653, image: nil) : BoardTheme.at(look.theme)
            let board = CGRect(origin: origin, size: CGSize(width: side, height: side))
            context.clip(to: Path(roundedRect: board, cornerRadius: max(2, side / 32)))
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
                context.fill(Path(rect(s)), with: .color(own ? Color(rgb: 0x7F9648).opacity(dimmed ? 0.5 : 0.4) : Color(rgb: dimmed ? 0x4A5366 : lastMoveColor)))
            }
            let set = pieceSet(at: look.pieces)
            for (s, piece) in pieces(in: fen) {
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
}
