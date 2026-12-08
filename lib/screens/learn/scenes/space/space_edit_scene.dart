import 'dart:math' as math;

import 'package:chessever2/screens/collections/collection_plate_row.dart';
import 'package:chessever2/screens/learn/scenes/space/space_scene_kit.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/providers/space_home_layout_provider.dart';
import 'package:chessever2/screens/my_space/widgets/space_add_fab.dart';
import 'package:chessever2/screens/my_space/widgets/space_database.dart';
import 'package:chessever2/screens/my_space/widgets/space_edit_grid.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/glass_anchored_route.dart'
    show GlassScrimPainter;
import 'package:chessever2/widgets/hub_context_art.dart';
import 'package:chessever2/widgets/hub_tile.dart';
import 'package:chessever2/widgets/ink_fab.dart';
import 'package:chessever2/widgets/popover_add_fab.dart';
import 'package:chessever2/widgets/popup_glass.dart';
import 'package:flutter/material.dart';

/// My Space's home, the real grid: Prep and Library side by side, Likes,
/// and two saved databases (Morphy's game, Anderssen's two). The hand taps
/// the real add button and Edit in its real popover; the corner circles
/// grow in. It holds the Morphy database until the grid lifts it, carries
/// it above Likes and drops it there, selects the Anderssen database, and
/// taps the check: the card leaves My Space and the real snack offers Undo.
class LearnSpaceEditScene extends LearnLiveScene {
  LearnSpaceEditScene();

  final LearnKeyRings _rings = LearnKeyRings();

  static const _fab = 'fab';
  static const _likes = 'likes';
  static const _anderssen = 'anderssen';

  static const SpaceShortcut morphyDb = SpaceShortcut(
    id: 'learn-db-morphy',
    kind: SpaceShortcutKind.folder,
    targetId: 'learn-db-morphy',
    title: 'Morphy',
    subtitle: '1 game',
  );
  static const SpaceShortcut anderssenDb = SpaceShortcut(
    id: 'learn-db-anderssen',
    kind: SpaceShortcutKind.folder,
    targetId: 'learn-db-anderssen',
    title: 'Anderssen',
    subtitle: '2 games',
  );

  static final List<String> order = [
    kSpaceHomeMyPrep,
    kSpaceHomeLibrary,
    kSpaceHomeLikes,
    morphyDb.key,
    anderssenDb.key,
  ];

  /// Morphy's database dropped above Likes.
  static final List<String> moved = [
    kSpaceHomeMyPrep,
    kSpaceHomeLibrary,
    morphyDb.key,
    kSpaceHomeLikes,
    anderssenDb.key,
  ];

  // The beats, in loop phase.
  static const double tapPlus = 0.06;
  static const double tapEdit = 0.14;
  static const double editOn = 0.17;
  static const double holdDown = 0.25;

  /// The grid's hold delay (280 ms) after the finger came down.
  static const double lift = 0.33;
  static const double carryEnd = 0.45;
  static const double drop = 0.47;
  static const double tapSelect = 0.56;
  static const double tapSave = 0.66;
  static const double reset = 0.96;

  /// The popover: grown out of its pointer, folded back into it once Edit
  /// is picked.
  static double popover(double t) {
    if (t < tapPlus + 0.01 || t >= editOn + 0.03) return 0;
    if (t >= editOn) return 1 - learnSpan(t, editOn, editOn + 0.03);
    return Curves.easeOutBack.transform(
      learnSpan(t, tapPlus + 0.01, tapPlus + 0.06, curve: Curves.linear),
    );
  }

  static bool editing(double t) => t >= editOn && t < tapSave;
  static bool selected(double t) => t >= tapSelect && t < tapSave;
  static bool removed(double t) => t >= tapSave && t < reset;
  static List<String> orderAt(double t) =>
      t >= drop && t < reset ? moved : order;
  static double carried(double t) => learnSpan(t, lift, carryEnd);

  static double toast(double t) =>
      learnSpan(t, tapSave + 0.02, tapSave + 0.06) *
      (1 - learnSpan(t, 0.88, 0.92));

  @override
  double canvasHeight(double width) => width * 1.56;

  /// A list cover frames the reorder: Likes, the carried card and the
  /// card that gets selected.
  @override
  Alignment get focus => const Alignment(0, -0.15);

  @override
  double get stillAt => 0.4;

  @override
  bool get ownMotion => true;

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _SpaceEditStage(driver: driver, rings: _rings);

  /// The popover's Edit row, from the add button it points at: the panel
  /// right-aligned with the button, its pointer [PopoverAddMenu.gap] over
  /// it, its 48-high rows ending 8 over the pointer.
  static Offset editRow(Rect fab) => Offset(
    fab.right - PopoverAddMenu.width / 2,
    fab.top - PopoverAddMenu.gap - PopoverAddMenu.pointerHeight - 8 - 24,
  );

  @override
  LearnHand hand(double t, LearnFinder find) {
    final ring = _rings.of(find);
    if (ring == null) return LearnHand.none;
    final fab = find.rect(ring[_fab]);
    final likes = find.rect(ring[_likes]);
    if (fab == null || likes == null) return LearnHand.none;
    final shown = learnSpan(t, 0.0, 0.04) * (1 - learnSpan(t, 0.7, 0.76));
    if (shown <= 0) return LearnHand.none;
    final gap = 12.sp;
    // The Morphy row stands right over the Anderssen row, as tall.
    Offset grab() {
      final a = find.rect(ring[_anderssen]);
      if (a == null) return likes.center;
      return Offset(a.center.dx, a.top - gap - a.height / 2);
    }

    Offset target() => grab() - Offset(0, likes.height + gap);
    Offset anderssen() => find.rect(ring[_anderssen])?.center ?? fab.center;

    final stops = <(double, Offset Function())>[
      (tapPlus, () => fab.center),
      (tapPlus + 0.04, () => fab.center),
      (tapEdit - 0.01, () => editRow(fab)),
      (editOn, () => editRow(fab)),
      (holdDown - 0.02, grab),
      (lift, grab),
      (carryEnd, target),
      (drop + 0.01, target),
      (tapSelect - 0.02, anderssen),
      (tapSelect + 0.03, anderssen),
      (tapSave - 0.02, () => fab.center),
    ];
    Offset at;
    if (t <= stops.first.$1) {
      at = stops.first.$2();
    } else if (t >= stops.last.$1) {
      at = stops.last.$2();
    } else {
      var i = 1;
      while (stops[i].$1 < t) {
        i++;
      }
      final (t0, p0) = stops[i - 1];
      final (t1, p1) = stops[i];
      at = Offset.lerp(p0(), p1(), learnSpan(t, t0, t1))!;
    }
    final taps = [tapPlus, tapEdit, tapSelect, tapSave];
    final holding = t >= holdDown && t < drop;
    return LearnHand([
      LearnTouch(
        at: at,
        shown: shown,
        down: holding || learnPressed(t, taps) ? 1 : 0,
        taps: learnTicks(t, taps),
        hold: holding ? learnSpan(t, holdDown, lift, curve: Curves.linear) : 0,
        from: t >= lift && t < drop + 0.04 ? grab() : null,
      ),
    ]);
  }
}

class _SpaceEditStage extends StatefulWidget {
  const _SpaceEditStage({required this.driver, required this.rings});

  final LearnSceneDriver driver;
  final LearnKeyRings rings;

  @override
  State<_SpaceEditStage> createState() => _SpaceEditStageState();
}

class _SpaceEditStageState extends State<_SpaceEditStage> {
  final LearnKeyRing _ring = LearnKeyRing();
  late final LearnFollow _popover = LearnFollow(
    widget.driver.t,
    LearnSpaceEditScene.popover,
  );
  late final LearnFollow _toast = LearnFollow(
    widget.driver.t,
    LearnSpaceEditScene.toast,
  );
  final ValueNotifier<SpaceEditPuppet?> _puppet = ValueNotifier(null);
  final ValueNotifier<String?> _pressed = ValueNotifier(null);

  bool _editing = false;
  bool _selected = false;
  bool _removed = false;
  List<String> _order = LearnSpaceEditScene.order;

  /// A fresh grid each loop, so no spring or held order carries over.
  int _round = 0;
  double _lastT = 0;

  @override
  void initState() {
    super.initState();
    widget.rings.add(_ring);
    final t = widget.driver.t.value;
    _editing = LearnSpaceEditScene.editing(t);
    _selected = LearnSpaceEditScene.selected(t);
    _removed = LearnSpaceEditScene.removed(t);
    _order = LearnSpaceEditScene.orderAt(t);
    _lastT = t;
    widget.driver.t.addListener(_beat);
    // The grid lays out first; the hold comes after.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _beat();
    });
  }

  @override
  void dispose() {
    widget.driver.t.removeListener(_beat);
    widget.rings.remove(_ring);
    _popover.dispose();
    _toast.dispose();
    _puppet.dispose();
    _pressed.dispose();
    super.dispose();
  }

  void _beat() {
    if (!mounted) return;
    final t = widget.driver.t.value;
    final wrapped = t < _lastT - 0.5;
    _lastT = t;
    final editing = LearnSpaceEditScene.editing(t);
    final selected = LearnSpaceEditScene.selected(t);
    final removed = LearnSpaceEditScene.removed(t);
    final order = LearnSpaceEditScene.orderAt(t);
    final restart = wrapped || (removed != _removed && !removed);
    if (editing != _editing ||
        selected != _selected ||
        removed != _removed ||
        order != _order ||
        restart) {
      setState(() {
        _editing = editing;
        _selected = selected;
        _removed = removed;
        _order = order;
        if (restart) _round++;
      });
    }
    final p = LearnSpaceEditScene.tapEdit;
    _pressed.value = t >= p && t < p + 0.03 ? 'Edit' : null;
    _puppet.value = _puppetAt(t);
  }

  SpaceEditPuppet? _puppetAt(double t) {
    if (t < LearnSpaceEditScene.lift || t >= LearnSpaceEditScene.drop) {
      return null;
    }
    final likes = _ring[LearnSpaceEditScene._likes].currentContext?.size;
    if (likes == null) return null;
    // Up one card and its gap, a little past it: the grid's own slack
    // keeps a card where it is until it is clearly over the next slot.
    final rise = likes.height + 12.sp + 6;
    return SpaceEditPuppet(
      key: LearnSpaceEditScene.morphyDb.key,
      drag: Offset(0, -rise * LearnSpaceEditScene.carried(t)),
    );
  }

  Map<String, SpaceEditItem> get _items => {
    // The page's own cards, as My Space draws them: Prep and Library half
    // the row, Likes and every saved card the whole row.
    kSpaceHomeMyPrep: SpaceEditItem(
      key: kSpaceHomeMyPrep,
      label: 'Prep',
      selectable: false,
      radius: 14.br,
      builder: (_, _) => HubTile(
        title: 'Prep',
        caption: 'Your games and opponents',
        artwork: const HubSeatedSceneBackdrop(
          scene: HubScene.myPrep,
          title: 'Prep',
          caption: 'Your games and opponents',
        ),
        onTap: () {},
      ),
    ),
    kSpaceHomeLibrary: SpaceEditItem(
      key: kSpaceHomeLibrary,
      label: 'Library',
      selectable: false,
      radius: 14.br,
      builder: (_, _) => HubTile(
        title: 'Library',
        caption: 'Your databases',
        artwork: const HubSeatedSceneBackdrop(
          scene: HubScene.library,
          title: 'Library',
          caption: 'Your databases',
        ),
        onTap: () {},
      ),
    ),
    kSpaceHomeLikes: SpaceEditItem(
      key: kSpaceHomeLikes,
      label: 'Likes',
      selectable: false,
      wide: true,
      builder: (_, _) => KeyedSubtree(
        key: _ring[LearnSpaceEditScene._likes],
        child: CollectionPlateRow(
          plate: Center(child: LikesHeartMark(size: 64.0.h)),
          title: 'Likes',
          meta: 'Your saved games',
          tally: '3 games',
          semanticsLabel: 'Likes, your saved games, 3 games',
          onTap: () {},
        ),
      ),
    ),
    for (final pin in [
      LearnSpaceEditScene.morphyDb,
      LearnSpaceEditScene.anderssenDb,
    ])
      pin.key: SpaceEditItem(
        key: pin.key,
        label: pin.title,
        wide: true,
        builder: (_, _) {
          final row = SpaceSavedRow(shortcut: pin, meta: Text(pin.subtitle!));
          return pin == LearnSpaceEditScene.anderssenDb
              ? KeyedSubtree(
                  key: _ring[LearnSpaceEditScene._anderssen],
                  child: row,
                )
              : row;
        },
      ),
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final size = MediaQuery.sizeOf(context);
    final side = InkFabSize.regular.side;
    const margin = kFloatingActionButtonMargin;
    // The two floating buttons: the add button over Search.
    final stackTop = margin + side * 2 + InkFabStack.step;
    final items = _items;
    final choices = [
      for (final choice in kSpaceAddChoices)
        PopoverAddChoice<String>(
          leading: Icon(choice.icon),
          label: choice.label,
          value: choice.label,
        ),
      const PopoverAddChoice<String>(
        leading: Icon(Icons.edit_outlined),
        label: 'Edit',
        value: 'Edit',
      ),
    ];
    final snackWidth = size.width < 560
        ? null
        : math.min(520.0, size.width - 96);
    final fabRight = margin;
    final fabTop = size.height - stackTop;
    return PopupGlassNoFrost(
      child: ColoredBox(
        key: _ring.root,
        color: colors.background,
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: SpaceEditGrid(
                key: ValueKey(_round),
                items: [
                  for (final key in _order)
                    if (!(_removed &&
                        key == LearnSpaceEditScene.anderssenDb.key))
                      items[key]!,
                ],
                selected: {if (_selected) LearnSpaceEditScene.anderssenDb.key},
                onToggle: (_) {},
                onReorder: (_, _) {},
                editing: _editing,
                emptySlots: true,
                columns: 2,
                gutter: hubGutter,
                gap: 12.sp,
                runSpacing: 12.sp,
                mark: SpaceEditMark.corner,
                top: 16.sp,
                bottom: 24.sp + InkFabStack.extent(regularAbove: 1),
                puppet: _puppet,
                haptics: false,
              ),
            ),
            // The popover's dim, the add button left lit.
            Positioned.fill(
              child: ValueListenableBuilder<double>(
                valueListenable: _popover,
                builder: (context, open, _) => open <= 0
                    ? const SizedBox.shrink()
                    : CustomPaint(
                        painter: GlassScrimPainter(
                          color: AnchoredGlassDim.colorOf(context),
                          progress: AlwaysStoppedAnimation(open.clamp(0, 1)),
                          hole: RRect.fromRectAndRadius(
                            Rect.fromCircle(
                              center: Offset(
                                size.width - fabRight - side / 2,
                                fabTop + side / 2,
                              ),
                              radius: InkFabSize.regular.disc / 2 + 1,
                            ),
                            Radius.circular(InkFabSize.regular.disc / 2 + 1),
                          ),
                        ),
                      ),
              ),
            ),
            Positioned(
              right: margin,
              bottom: margin,
              child: InkFabStack(
                children: [
                  KeyedSubtree(
                    key: _ring[LearnSpaceEditScene._fab],
                    child: PopoverAddFab<String>(
                      label: SpaceAddFab.label,
                      saveLabel: SpaceAddFab.saveLabel,
                      choices: choices,
                      onPicked: (_) {},
                      onSave: _editing ? () {} : null,
                    ),
                  ),
                  SearchInkFab(onTap: () {}),
                ],
              ),
            ),
            // The popover, right-aligned with the add button, its pointer
            // over the button's centre.
            Positioned(
              right: fabRight,
              bottom: stackTop + PopoverAddMenu.gap,
              child: ValueListenableBuilder<double>(
                valueListenable: _popover,
                builder: (context, open, child) => open <= 0
                    ? const SizedBox.shrink()
                    : Transform.scale(
                        scale: open,
                        alignment: Alignment(
                          PopoverAddMenu.tipXFor(side) /
                                  PopoverAddMenu.width *
                                  2 -
                              1,
                          1,
                        ),
                        child: child,
                      ),
                child: PopoverAddMenu<String>(
                  title: SpaceAddFab.label,
                  choices: choices,
                  onPicked: (_) {},
                  tipX: PopoverAddMenu.tipXFor(side),
                  pressed: _pressed,
                ),
              ),
            ),
            // The snack, over the floating buttons as a floating snack
            // rides over them.
            Positioned(
              left: snackWidth == null ? 12.sp : (size.width - snackWidth) / 2,
              right: snackWidth == null ? 12.sp : (size.width - snackWidth) / 2,
              bottom: stackTop + 12.sp,
              child: ValueListenableBuilder<double>(
                valueListenable: _toast,
                builder: (context, shown, child) => shown <= 0
                    ? const SizedBox.shrink()
                    : Opacity(
                        opacity: shown,
                        child: Transform.translate(
                          offset: Offset(0, 12 * (1 - shown)),
                          child: child,
                        ),
                      ),
                // Mounted afresh each loop; its drain empties while shown.
                child: AppSnackCapsule(
                  message: 'Removed from My Space',
                  actionLabel: 'Undo',
                  life: kLearnLoop * (0.92 - LearnSpaceEditScene.tapSave),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
