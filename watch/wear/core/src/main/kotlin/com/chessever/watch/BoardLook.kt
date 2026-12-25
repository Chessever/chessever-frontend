package com.chessever.watch

/**
 * The phone's boards and piece sets, in the phone's order: the account
 * snapshot names them by index. watch/fixtures/rules.json holds all apps to it.
 */
data class BoardTheme(val name: String, val light: Int, val dark: Int, /** Null for two flat colours. */ val image: String?) {
    companion object {
        /** The phone's default board, Gray. */
        const val STANDARD = 9
        fun at(index: Int?) = all.getOrElse(index ?: STANDARD) { all[0] }

        val all = listOf(
            BoardTheme("Brown", 0xF0D9B6, 0xB58863, null),
            BoardTheme("Blue", 0xDEE3E6, 0x8CA2AD, null),
            BoardTheme("Green", 0xFFFFDD, 0x86A666, null),
            BoardTheme("IC", 0xECECEC, 0xC1C18E, null),
            BoardTheme("Blue 2", 0x97B2C7, 0x546F82, "blue2.jpg"),
            BoardTheme("Blue 3", 0xD9E0E6, 0x315991, "blue3.jpg"),
            BoardTheme("Blue Marble", 0xEAE6DD, 0x7C7F87, "blue-marble.jpg"),
            BoardTheme("Canvas", 0xD7DAEB, 0x547388, "canvas2.jpg"),
            BoardTheme("Green Plastic", 0xF2F9BB, 0x59935D, "green-plastic.webp"),
            BoardTheme("Gray", 0xB8B8B8, 0x7D7D7D, "grey.jpg"),
            BoardTheme("Horsey", 0xF0D9B5, 0x946F51, "horsey.jpg"),
            BoardTheme("Leather", 0xD1D1C9, 0xC28E16, "leather.jpg"),
            BoardTheme("Maple", 0xE8CEAB, 0xBC7944, "maple.jpg"),
            BoardTheme("Maple 2", 0xE2C89F, 0x996633, "maple2.jpg"),
            BoardTheme("Marble", 0x93AB91, 0x4F644E, "marble.jpg"),
            BoardTheme("Metal", 0xC9C9C9, 0x727272, "metal.jpg"),
            BoardTheme("Newspaper", 0xFFFFFF, 0x8D8D8D, "newspaper.webp"),
            BoardTheme("Olive", 0xB8B19F, 0x6D6655, "olive.jpg"),
            BoardTheme("Pink Pyramid", 0xE8E9B7, 0xED7272, "pink-pyramid.webp"),
            BoardTheme("Purple", 0x9F90B0, 0x7D4A8D, "purple.webp"),
            BoardTheme("Purple Diag", 0xE5DAF0, 0x957AB0, "purple-diag.webp"),
            BoardTheme("Wood", 0xD8A45B, 0x9B4D0F, "wood.jpg"),
            BoardTheme("Wood 2", 0xA38B5D, 0x6C5017, "wood2.jpg"),
            BoardTheme("Wood 3", 0xD0CECA, 0x755839, "wood3.jpg"),
            BoardTheme("Wood 4", 0xCAAF7D, 0x7B5330, "wood4.jpg"),
        )
    }
}

/** The mark under the last move, on every board (`kLastMoveHighlightColor`). */
const val LAST_MOVE_COLOR = 0xADB9CF

fun pieceSet(index: Int?) = pieceSets.getOrElse(index ?: 0) { pieceSets[0] }

val pieceSets = listOf(
    "cburnett", "merida", "pirouetti", "chessnut", "chess7", "alpha",
    "reillycraig", "companion", "riohacha", "kosal", "leipzig", "fantasy",
    "spatial", "celtic", "california", "caliente", "pixel", "firi",
    "rhosgfx", "maestro", "fresca", "cardinal", "gioco", "tatiana",
    "staunty", "governor", "dubrovny", "icpieces", "mpchess", "monarchy",
    "cooke", "shapes", "kiwen-suwi", "horsey", "anarcandy", "xkcd",
    "letter", "disguised", "symmetric", "totoy",
)
