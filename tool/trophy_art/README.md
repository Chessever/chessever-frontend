# Trophy artwork

A small pure-Dart package that generates the trophy artwork for the dark chess
app as Lottie JSON. A family author only edits one file:
`families/<family>.dart`. The shared core in `core/` needs no edits
for a new family.

## Commands

```sh
dart run tool/trophy_art/build.dart <family>     # writes out/<key>.json for that family
dart run tool/trophy_art/build.dart              # writes every registered family
flutter test tool/trophy_art/render_test.dart --dart-define=FAMILY=<family>
```

The test checks the file contract and writes:

- `shots/<family>-sheet.png`: every art at 3x on #0C0C0E, plus a 48 px wide row
- `shots/<family>-turn.png`: turn at -35, -17, 0, 17 and 35 degrees
- `shots/<family>-motion.png`: glint mid frame (30) and celebrate mid frame (82)

Everything is written to `build/trophy_art/` (run from the repo root):
`out/`, `shots/` and, with `flutter test tool/trophy_art/stills_test.dart`,
the `stills/` the admin page shows.

## Publishing

The files live in the public storage bucket `trophy-art`, in a folder per
version (`v1/`). Phones keep a file they already have, so a changed drawing
goes to a new folder and `player_trophy_art.art_url` is pointed at it. Which
event uses which artwork is in `player_trophy_art_rules`, edited on the admin
Trophies page. `basis` says whether a drawing follows photos of the real
award or only suits the event; never present the second as the first.

Not published yet, because they do not look right: `lava-*`,
`column-crown-1`, `pillar-ridged-*` and `acrylic-knight-1`.

## File contract

Canvas 240x280, 60 fps, `ip` 0, `op` 255, `ddd` 0, no assets, no images, no
text layers, no expressions, under 110 KB raw JSON. Markers are always:

| marker | frames | rest pose |
| --- | --- | --- |
| `glint` | 0..60 | frames 0 and 60 |
| `celebrate` | 61..133 | frames 61 and 133 |
| `turn` | 134..254 | front view at 194, -35 to +35 degrees |

The rest pose at frames 0, 60, 61, 133 and 194 must be identical. The object
stands on y about 262 and is centred on x 120. The base plate carries 1, 2 or
3 round pips in gold, silver or bronze for the place. No letters, numbers,
logos, sponsor marks or portraits anywhere. Keep the existing look: realistic
illustrated object, crisp dark contour, layered gradients, light from top left,
readable at 48 px and beautiful at 320 px, never flat clip art or neon glow.

## Adding a family

Edit only `families/<family>.dart`. Keep the list named `arts`:

```dart
import '../art.dart';
import '../core/base.dart';
import '../core/celebrate.dart';
import '../core/glint.dart';
import '../core/lottie.dart';
import '../core/palette.dart';
import '../core/turn.dart';

final List<TrophyArt> arts = <TrophyArt>[
  TrophyArt(key: 'example-gold', build: () => buildExample(kGold, 1)),
];
```

A build function returns one Lottie document map from `lottieDocument(nm: ...,
layers: ...)`. Use the shared turn track, base, glint, celebrate, shadow and
lift so the timeline and rest poses stay exact:

```dart
Map<String, dynamic> buildExample(Metal metal, int pips) {
  final TurnTrack turn = TurnTrack.standard; // or TurnTrack.fine (13 samples)
  final BaseGeometry geom = BaseGeometry.turned(); // topRx 42, or turned(topRx: 36)
  final VPath silhouette = ovalPath(120, 120, 46, 60);
  final Map<String, dynamic> objectLayer = layer(
    ind: 4, nm: 'object', parent: 10,
    shapes: <Map<String, dynamic>>[
      grp('body', <Map<String, dynamic>>[
        shStatic('p', silhouette),
        st('s', metal.deep, 0.92, 1.3, join: 2),
        gfStatic('g', <Stop>[
          Stop(0, metal.spec), Stop(0.3, metal.light),
          Stop(0.62, metal.mid), Stop(1, metal.shadow),
        ], const <double>[74, 58], const <double>[166, 184]),
      ]),
    ],
  );
  return lottieDocument(nm: 'example', layers: <Map<String, dynamic>>[
    buildFlecksLayer(ind: 0, metal: metal, style: CelebrateStyle.medal, parent: 10),
    buildGlintLayer(ind: 1, nm: 'glint', parent: 10, masks: <VPath>[silhouette]),
    objectLayer,
    buildBaseTopLayer(ind: 7, parent: 10, metal: metal, pips: pips, turn: turn, geometry: geom),
    ...buildBaseBodyLayers(bodyInd: 8, parent: 10, metal: metal, turn: turn, geometry: geom),
    buildShadowLayer(ind: 9, style: CelebrateStyle.medal),
    buildLiftLayer(ind: 10, style: CelebrateStyle.medal),
  ]);
}
```

Layer indices are yours. Use a null lift layer (for example ind 10) as the
parent of every moving part, shadow and flecks. Lottie lists layers and group
items top first; a fill or stroke applies to the geometry before it.

## What is in core

- `num.dart`: `r1` to `r4` rounding, `clampd`, `rgb`, `tidy`, `toward` and
  `mixHex` colour mixing.
- `path.dart`: `P` path builder (`m`, `l`, `c`, `q`, `z`, `build`), `VPath`
  and `VNode`, `arcPath`, `ovalPath` / `ellipsePath`, `rrectPath`,
  `rrectCenter`, `linePath`, `poly`, `quadPath`, `cubicPath`,
  `ellipseArcPath`, `shifted`, `flattenPath`, `boundsOf`, `clockwise`,
  `starPath`, `diamondPath`, `shapeData`.
- `lottie.dart`: shape builders `shStatic`, `shAnim`, `elShape`,
  `rectShape`, `fl`, `flAnim`, `st` (with `cap`, `join`, `dash`), `gfStatic`,
  `gfAnim`, `gsStatic`; animation helpers `anim1`, `anim2`, `Ease`, `Stop`,
  `st1`, `st2`; grouping and layers `grp`, `tr`, `layer`, `maskItem`,
  `matteGroup`; document helper `lottieDocument`.
- `palette.dart`: `Metal`, `kGold`, `kSilver`, `kBronze`, `MedalPalette`,
  `kMedalGold`, `kMedalSilver`, `kMedalBronze`, `medalPaletteFromMetal`,
  `kMetalStops`, `kWoodStops`, `metalColors`, `woodColors`, `shiftedStops`,
  wood colours (`kWoodDark`, `kWoodMid`, `kWoodLight`, `kWoodHi`,
  `kWoodGrain`, `kWoodRim`).
- `turn.dart`: timeline constants, `TurnTrack.standard`, `TurnTrack.fine`,
  `TurnTrack.sampled(n)`, `yawAtFrame`, `Pose`, `kMaxTurn`, `kMaxYawDeg`.
- `base.dart`: `BaseGeometry.cup()`, `BaseGeometry.turned({topRx})`,
  `PlaqueStyle.cup`, `PlaqueStyle.medal`, `buildPlaqueGroup`,
  `buildBaseTopLayer`, `buildBaseBodyLayers`. The default medal style uses a
  mask and returns one body layer; `PlaqueStyle.cup` with a matte index returns
  `[matte, body]`.
- `glint.dart`: `buildGlintLayer` (masked band, sweeps 0..60 and 77..109)
  and `buildCupGlintLayer` for the cup band (use with `matteGroup` and
  `tt: 1` / `td: 1` for track matte glint). Masks are rest-pose silhouettes.
- `celebrate.dart`: `buildFlecksLayer`, `buildLiftLayer`,
  `buildShadowLayer`, `CelebrateStyle.cup` and `CelebrateStyle.medal`.
- `cup.dart`: `cupBowlPath`, `cupHandlePath`, `cupStemFootPath`,
  `cupStemKnopPath`, `cupStemBalusterPath`, `cupStemNeckPath`,
  `cupStemCollarPath`, `cupEmblemShapes`, `buildCup`.
- `medal.dart`: `MedalPose`, `kRookPts`, `rookLocalPath`, `rookLayerPath`,
  `kArmLocal`, `armRibbon`, `armRidge`, `armClawHi`, `sidewallPath`,
  `sideGradStart`, `sideGradEnd`, `reedPath`, `faceLocal`,
  `buildMedalDiscFaceLayer`, `buildMedalDiscEdgeLayer`,
  `buildMedalArmsLayer`, `buildMedal`.

## Rules for a family file

- Import only from `../core/` and `../art.dart`; no `dart:ui` or Flutter in
  the generator path.
- Use `TurnTrack` so the front view lands at frame 194 and rest frames match.
- Animate the turn with real geometry: side faces appear, highlights travel and
  width changes with yaw. Never squash the front view with a scale.
- Pass the rest-pose metal silhouettes to `buildGlintLayer` and use the shared
  base, plaque pips, shadow, lift and flecks.
- Run `dart run tool/trophy_art/build.dart <family>` and then the test for that family
  before finishing. Look at the three shots, especially the 48 px row and the
  five turn views.
