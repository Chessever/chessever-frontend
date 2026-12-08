# My Space hub artwork

The four My Space hub tiles (My Games, Repertoire, Prep, Library) wear drawn
scenes in the language of the Discovery tiles: one flat subject in the upper
right of the tile, no board floor behind it, the title and caption on the
tile's own surface. My Games never shows the reader's photo.

| Tile | Scene | Assets |
|---|---|---|
| My Games | a king beside a score sheet | `hub_my_games_simple(_light).webp` |
| Repertoire | a pawn stepping out of its rank, the square it left drawn as a ghost | `hub_repertoire_simple(_light).webp` |
| Prep | a knight forking two pawns | `hub_my_prep_simple(_light).webp` |
| Library | a database drum with the Library glyph's 2x2 board, a second drum behind | `hub_library_simple(_light).webp` |

## How they are made

`tool/generate_my_space_hub_art.py` draws every scene as SVG and writes
768 x 512 lossless WebP into `assets/pngs` (`rsvg-convert` at 3x, Lanczos down
with `magick`, `cwebp -lossless -exact`). It needs no image model. The knight
outline is traced from the Discovery Head-to-Head picture, and the king and
pawn are built on the knight's base, so all pieces come from one hand. Change
a scene in the script and run it again; never edit the WebP files by hand.

- **Transparent field.** The tile's own colour shows through, so a whole-row
  tile shows no seam where the picture ends.
- **Dark:** silver hero, charcoal bodies, big and cropped by the top and right
  edges, fading under the tile's dark ramp like the Discovery subjects.
- **Light:** deep slate hero, pale teal bodies, drawn small in the upper
  right (`LIGHT_FRAMES`). Every light drawing ends above 0.43 of the picture,
  so at default text size it clears the title in every tile width. The light
  tile has no ramp.

## In the app

`HubSeatedSceneBackdrop` (`lib/widgets/hub_context_art.dart`) shows a scene
in a box at most 174:108 wide, held to the tile's right edge, so a whole-row
tile keeps the compact tile's picture and leaves the left side to the label.
In light, when large text raises the title into the drawing's depth
(`_paperSubjectDepth`), the drawing fades to 12% over the 14 points above
the title's cap line and stays there below it. Dark needs no fade: the ramp and the label's shadow carry it.

The saved-layout My Games and Repertoire cards (`SmartEventCard` with
`RepertoireProfilePhoto`) are a different card and keep their photo plate.

`test/hub_my_space_cards_test.dart` checks the eight assets (size,
transparency under the label), and the tiles at widths 160, 173, 358 and 720,
in both themes, at 1x and 2x text. With
`--dart-define=HUB_PREVIEW_DIR=<dir>` it writes PNG previews of each tile.
