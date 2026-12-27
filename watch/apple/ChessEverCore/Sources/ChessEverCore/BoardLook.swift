/// The phone's boards and piece sets, in the phone's order: the account
/// snapshot names them by index. watch/fixtures/rules.json holds both to it.
public struct BoardTheme: Sendable {
    public let name: String
    public let light: UInt32
    public let dark: UInt32
    /// A picture of the empty board; nil for two flat colours.
    public let image: String?

    public init(name: String, light: UInt32, dark: UInt32, image: String?) { self.name = name; self.light = light; self.dark = dark; self.image = image }

    /// The phone's default board, Gray.
    public static let standard = 9
    public static func at(_ index: Int?) -> BoardTheme {
        all.indices.contains(index ?? standard) ? all[index ?? standard] : all[0]
    }

    public static let all: [BoardTheme] = [
        .init(name: "Brown", light: 0xF0D9B6, dark: 0xB58863, image: nil),
        .init(name: "Blue", light: 0xDEE3E6, dark: 0x8CA2AD, image: nil),
        .init(name: "Green", light: 0xFFFFDD, dark: 0x86A666, image: nil),
        .init(name: "IC", light: 0xECECEC, dark: 0xC1C18E, image: nil),
        .init(name: "Blue 2", light: 0x97B2C7, dark: 0x546F82, image: "blue2.jpg"),
        .init(name: "Blue 3", light: 0xD9E0E6, dark: 0x315991, image: "blue3.jpg"),
        .init(name: "Blue Marble", light: 0xEAE6DD, dark: 0x7C7F87, image: "blue-marble.jpg"),
        .init(name: "Canvas", light: 0xD7DAEB, dark: 0x547388, image: "canvas2.jpg"),
        .init(name: "Green Plastic", light: 0xF2F9BB, dark: 0x59935D, image: "green-plastic.webp"),
        .init(name: "Gray", light: 0xB8B8B8, dark: 0x7D7D7D, image: "grey.jpg"),
        .init(name: "Horsey", light: 0xF0D9B5, dark: 0x946F51, image: "horsey.jpg"),
        .init(name: "Leather", light: 0xD1D1C9, dark: 0xC28E16, image: "leather.jpg"),
        .init(name: "Maple", light: 0xE8CEAB, dark: 0xBC7944, image: "maple.jpg"),
        .init(name: "Maple 2", light: 0xE2C89F, dark: 0x996633, image: "maple2.jpg"),
        .init(name: "Marble", light: 0x93AB91, dark: 0x4F644E, image: "marble.jpg"),
        .init(name: "Metal", light: 0xC9C9C9, dark: 0x727272, image: "metal.jpg"),
        .init(name: "Newspaper", light: 0xFFFFFF, dark: 0x8D8D8D, image: "newspaper.webp"),
        .init(name: "Olive", light: 0xB8B19F, dark: 0x6D6655, image: "olive.jpg"),
        .init(name: "Pink Pyramid", light: 0xE8E9B7, dark: 0xED7272, image: "pink-pyramid.webp"),
        .init(name: "Purple", light: 0x9F90B0, dark: 0x7D4A8D, image: "purple.webp"),
        .init(name: "Purple Diag", light: 0xE5DAF0, dark: 0x957AB0, image: "purple-diag.webp"),
        .init(name: "Wood", light: 0xD8A45B, dark: 0x9B4D0F, image: "wood.jpg"),
        .init(name: "Wood 2", light: 0xA38B5D, dark: 0x6C5017, image: "wood2.jpg"),
        .init(name: "Wood 3", light: 0xD0CECA, dark: 0x755839, image: "wood3.jpg"),
        .init(name: "Wood 4", light: 0xCAAF7D, dark: 0x7B5330, image: "wood4.jpg"),
    ]
}

/// The mark under the last move, on every board (`kLastMoveHighlightColor`).
public let lastMoveColor: UInt32 = 0xADB9CF

public func pieceSet(at index: Int?) -> String {
    pieceSets.indices.contains(index ?? 0) ? pieceSets[index ?? 0] : pieceSets[0]
}

public let pieceSets = [
    "cburnett", "merida", "pirouetti", "chessnut", "chess7", "alpha",
    "reillycraig", "companion", "riohacha", "kosal", "leipzig", "fantasy",
    "spatial", "celtic", "california", "caliente", "pixel", "firi",
    "rhosgfx", "maestro", "fresca", "cardinal", "gioco", "tatiana",
    "staunty", "governor", "dubrovny", "icpieces", "mpchess", "monarchy",
    "cooke", "shapes", "kiwen-suwi", "horsey", "anarcandy", "xkcd",
    "letter", "disguised", "symmetric", "totoy",
]
