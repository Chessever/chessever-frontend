# My Space hub artwork

The four My Space hub tiles (My Games, Repertoire, Prep, Library) wear
pictures from the Discovery tiles' family (39.37.0): one graphite object with
one silver detail in the upper right, as Feed has its play triangle, News its
photo square, Collections its checker squares and Events its clock faces.
Light is the same drawing in the same place, recoloured onto Discovery's
light tones. My Games never shows the reader's photo; no tile has a board
floor.

| Tile | Object, silver detail | Assets |
|---|---|---|
| My Games | a graphite king and its ghost; the silver outline and cross | `hub_my_games_simple(_light).webp` |
| Repertoire | a large graphite pawn; a small silver pawn and the arc of its line | `hub_repertoire_simple(_light).webp` |
| Prep | a graphite disc; the silver target ring and knight | `hub_my_prep_simple(_light).webp` |
| Library | a stack of graphite discs and its ghost; the silver checker top | `hub_library_simple(_light).webp` |

## The numbers to keep

Measured on Discovery's own pictures (768 x 512, Rec. 709 luma):

- Graphite bodies: median luma 46-50. My Space: 39-53.
- Silver: median luma 186-194, on 5-8% of the picture (Feed, News,
  Collections), up to 18-20% where the silver is the object (Events, Versus).
  My Space: 187-191 on 2-5%. The rejected bright glyphs had 22-35%.
- Discovery's light pairs map graphite (44-52) to `#c2d2d2`-`#bacccc`, News'
  mid-grey lines (100) to `#5a6c72`, silver (185+) to the ink `#2a3c42`.
  `tonemap.py` is pinned to exactly these.

## How they were made (2026-12-08)

Codex image generation (`gpt-image-2`, quality high, 1536 x 1024) through
the Responses `image_generation` tool on the ChatGPT/Codex OAuth of the
Hermes agent VPS (`tool/my_space_hub_art/gen.py`, run inside the Hermes
container; host model `gpt-6.1-terra`), with the references attached as input
images. Discovery's art was made on the same tool with `codex exec -i`.

References, in order: the dark Feed, News, Collections, Events and Versus
pictures (Images 1-5), and the tile's previous glyph (Image 6, the subject's
idea only). Two subjects per tile, two takes each; Library had a third subject
(the checker top), four takes. Chosen in real tiles: My Games b take 2,
Repertoire b take 2, Prep b take 1, Library c take 2.

Exact prompt, `{title}` and `{subject}` per tile:

```text
Use case: stylized-concept.
Asset type: bundled full-bleed background for the {title} navigation tile in ChessEver's My Space page, landscape 3:2, 1536 by 1024. It sits on the same screen family as the Discovery tile backgrounds in Images 1 to 5 and must read as their exact sibling: someone flipping between the two pages should not be able to tell which page a picture belongs to.
Input images: Image 1 Feed (a graphite play card with a silver play triangle), Image 2 News (a graphite newspaper with a silver photo square and mid-grey lines), Image 3 Collections (graphite books with silver checker squares), Image 4 Events (a graphite chess clock with two silver faces), Image 5 Versus (a silver knight facing an outlined knight). These are the style, scale and tone references. Image 6 is the subject to redraw: keep its idea and silhouette, but NOT its size, cropping or brightness, which are wrong.
What to match in Images 1 to 5:
- Scale and placement: the object is medium sized, about half the canvas height and well under half its width, in the right half of the frame and a little above centre. It may touch or slightly cross the top or right edge, as Feed and News do, but most of it is whole and has dark air around it. The left 45 percent of the canvas and the whole bottom-left quarter are empty near-black field for the native "{title}" title and caption the app adds.
- Tone: the object's body is dark graphite, #2a2b2e to #3c3d40, with a gentle top-lit gradient (a hair lighter at the top). Exactly one small focal detail is light silver-grey, about #c4c4c6 and never brighter than #cacacc, covering no more than a fifth of the object, as the play triangle, the photo square, the checker squares and the clock faces do. Secondary marks, if any, are mid-grey #5c5d60 to #707174, as News' text lines are. Overall the picture is mostly dark: the silver should be a small accent, not a large bright shape.
- Drawing: refined flat graphic, crisp rounded geometry, soft subtle gradients, slight perspective tilt only if it helps, no texture, no realistic materials, no glow, no drop shadow, no outline halo.
Field: flat neutral near-black #0c0c0e, edge to edge.
Constraints: one object (with at most one darker ghost copy behind it), no text, letters, numbers, logos, watermarks, frames, particles, noise or extra objects. A single landscape image, not a montage.
Subject: {subject}
```

Subjects:

- My Games: a Staunton king drawn as a thick mid-grey outline around a dark graphite interior, like the outlined knight in Image 5, with a small solid silver cross on top as the one bright detail, and a darker ghost king behind it to the right. It reads as the reader's own games.
- Repertoire: a large dark graphite pawn with the soft top light; a small solid silver pawn standing in front of it to its lower left is the one bright detail, joined to the large pawn by a mid-grey arc. It reads as a prepared opening line.
- Prep: a target: a thick mid-grey ring with four short ticks on a dark graphite disc, the knight head at its centre the one silver detail, small. It reads as preparing for an opponent.
- Library: a database cylinder of three stacked dark graphite discs, slightly tilted toward the viewer so its top face shows as a wide ellipse; the whole top face carries a chess checker pattern of silver and graphite squares, about four by four, foreshortened onto the ellipse, as Collections' book cover carries its checker squares: those silver squares are the one bright detail. Thin mid-grey rims between the discs. One darker ghost cylinder a little behind it to the left. It reads as the reader's saved games.

The generator drew the objects smaller than asked and left the outline, ring
and arc mid-grey, so every take goes through the same four steps
(`tool/my_space_hub_art/`, each script's docstring has the details):

1. `place.py`, seat: `TOP=0.02 BOTTOM=0.66 LEFT=0.45`; Repertoire also
   `LEFT=0.61 RIGHT=1.02`, so its small pawn clears the title's last letter.
2. `silver.py`, the mid-grey layer and dim silver onto Discovery's silver,
   above the body's brightest top light: My Games 76, Repertoire 72, Prep 78,
   Library 100 (its silver is already silver).
3. `process.py`, the dark WebP: field lifted onto `#0c0c0e`, 768 x 512,
   lossy q85.
4. `tonemap.py`, the light WebP from the dark one: luma onto Discovery's
   light tones, graphite bodies smoothed first (generator grain would mottle
   on the steep part of the curve), lossless.

Rerunning steps 3 and 4 on the step-2 PNGs reproduces the committed WebPs
byte for byte.

Rejected, 2026-12-08:

- Hand-drawn SVG scenes (39.35.2).
- Scenes with a second object (a score card behind the king, an opening tree,
  a magnifying glass, binders); the light twin drawn separately and placed
  small in the corner: two different pictures per tile.
- One bright glyph filling the whole height (a king, a pawn and arc, a
  target, a drum), light as its recolour under the paper veil: far too much
  silver next to Discovery, and the light tiles washed out at the bottom.

## In the app

`HubSeatedSceneBackdrop` (`lib/widgets/hub_context_art.dart`) shows a picture
in a box at most 174:108 wide, held to the tile's right edge, so a whole-row
tile keeps the compact tile's picture and leaves the left side to the label.
It is `HubPaperArtwork`, like Discovery's `HubSceneBackdrop`: the light tile
shows it as drawn, with only the faint corner breath; dark lays its ramp.
Pictures are seated above the caption line, so in light no ink detail sits
under the words at 1x text.

The saved-layout My Games and Repertoire cards (`SmartEventCard` with
`RepertoireProfilePhoto`) are a different card and keep their photo plate.

`test/hub_my_space_cards_test.dart` checks the eight assets (size, the tile's
own ground at the label's corner), and the tiles at widths 160, 173, 358 and
720, in both themes, at 1x and 2x text. With
`--dart-define=HUB_PREVIEW_DIR=<dir>` it writes PNG previews of each tile;
`test/hub_light_art_test.dart` takes the same define and writes every hub
scene, Discovery's included, for a side-by-side.
