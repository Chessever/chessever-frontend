import 'dart:math' as math;

import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/number_format_utils.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/tablet_safe_menu.dart'
    show kTabletMenuDismissGuard;
import 'package:chessever2/widgets/app_button.dart' show TappableScale;
import 'package:chessever2/widgets/glass_anchored_route.dart';
import 'package:chessever2/widgets/glass_dropdown.dart' show GlassPopoverPanel;
import 'package:chessever2/widgets/home_top_bar.dart'
    show HomeTopBarMetrics, PageTitle;
import 'package:chessever2/widgets/popup_glass.dart' show AnchoredGlassDim;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

/// [profile]'s accounts in the order My Games lists its sources: by site,
/// then as they were added.
List<PrepAccount> prepAccountsInOrder(PrepProfile profile) => [
  for (final source in PrepSource.values)
    ...profile.accounts.where((a) => a.source == source),
];

/// [picked] as a selection is kept: null when it is every account (or
/// nothing a profile still holds), else the keys it still holds.
Set<String>? prepNormalizePicked(PrepProfile profile, Set<String>? picked) {
  if (picked == null || profile.accounts.length < 2) return null;
  final kept = {
    for (final a in profile.accounts)
      if (picked.contains(a.key)) a.key,
  };
  return kept.isEmpty || kept.length == profile.accounts.length ? null : kept;
}

/// What a profile's sources are called: My Games holds the reader's own
/// accounts, a Prep player the sources their games come from.
String prepSourceNoun(PrepProfile profile, {bool plural = false}) {
  final noun = profile.kind == PrepKind.mine ? 'account' : 'source';
  return plural ? '${noun}s' : noun;
}

/// What the title says is being read: every source, one, or some.
String prepPickedSummary(PrepProfile profile, Set<String>? picked) {
  final accounts = prepAccountsInOrder(profile);
  final nouns = prepSourceNoun(profile, plural: true);
  if (accounts.isEmpty) return 'No $nouns yet';
  if (accounts.length == 1) {
    final only = accounts.single;
    return '${prepAccountName(only)} · ${only.source.label}';
  }
  if (picked == null) return 'All ${accounts.length} $nouns';
  if (picked.length == 1) {
    final one = accounts.where((a) => picked.contains(a.key)).firstOrNull;
    if (one != null) return '${prepAccountName(one)} · ${one.source.label}';
  }
  return '${picked.length} of ${accounts.length} $nouns';
}

/// The title of My Games and of every Prep player: the profile's name over
/// whose games are being read. A tap opens the source menu, where each
/// source is ticked in or out ([showPrepAccountsMenu]); About, Games and
/// Build Tree all read what is ticked.
class PrepAccountsTitle extends ConsumerStatefulWidget {
  const PrepAccountsTitle({
    super.key,
    required this.profileId,
    required this.picked,
    required this.onPicked,
    required this.onAdd,
    this.heading,
    this.name,
  });

  final String profileId;

  /// The first line, when it is not "My Games": a player's flag, title and
  /// name. [name] is what a screen reader says for it.
  final Widget? heading;
  final String? name;

  /// The accounts read, or null for every one.
  final Set<String>? picked;
  final ValueChanged<Set<String>?> onPicked;

  /// Adds another account, from the menu's last row.
  final VoidCallback onAdd;

  static const title = 'My Games';

  @override
  ConsumerState<PrepAccountsTitle> createState() => _PrepAccountsTitleState();
}

class _PrepAccountsTitleState extends ConsumerState<PrepAccountsTitle> {
  /// While the menu is up: its chevron points back up at it.
  bool _open = false;

  Future<void> _openMenu() async {
    HapticFeedbackService.dropdownSelect();
    setState(() => _open = true);
    await showPrepAccountsMenu(
      context,
      profileId: widget.profileId,
      picked: widget.picked,
      onPicked: widget.onPicked,
      onAdd: widget.onAdd,
    );
    if (mounted) setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final profile = ref.watch(prepProfileProvider(widget.profileId));
    if (profile == null) return const SizedBox.shrink();
    final picked = prepNormalizePicked(profile, widget.picked);
    final read = [
      for (final a in prepAccountsInOrder(profile))
        if (picked == null || picked.contains(a.key)) a,
    ];
    final downloading = ref.watch(
      prepSyncProvider.select((s) => read.any((a) => s.containsKey(a.key))),
    );
    final summary = prepPickedSummary(profile, picked);
    final nouns = prepSourceNoun(profile, plural: true);
    final caption = AppTypography.textXsMedium.copyWith(
      color: colors.textSecondary,
    );
    final still = MediaQuery.disableAnimationsOf(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: HomeTopBarMetrics.maxTextScale,
      child: Semantics(
        button: true,
        header: true,
        label: '${widget.name ?? PrepAccountsTitle.title}, $summary',
        hint: 'Choose $nouns',
        excludeSemantics: true,
        onTap: _openMenu,
        child: TappableScale(
          scaleDown: 0.97,
          onTap: _openMenu,
          child: Padding(
            // A full-height target around both lines.
            padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 2.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                widget.heading ??
                    Text(
                      PrepAccountsTitle.title,
                      maxLines: 1,
                      style: PageTitle.style(context).copyWith(height: 1.2),
                    ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (read.isNotEmpty) ...[
                      PrepSourceMarks(
                        sources: read.map((a) => a.source),
                        size: 12.sp,
                      ),
                      SizedBox(width: 6.w),
                    ],
                    Flexible(
                      child: downloading
                          ? PrepShimmerText(
                              summary,
                              key: const ValueKey('prep_accounts_summary'),
                              style: caption.copyWith(height: 1.3),
                            )
                          : Text(
                              summary,
                              key: const ValueKey('prep_accounts_summary'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: caption.copyWith(height: 1.3),
                            ),
                    ),
                    SizedBox(width: 2.w),
                    SingleMotionBuilder(
                      value: _open ? 0.5 : 0.0,
                      motion: kPrepToggleMotion,
                      active: !still,
                      builder: (context, turns, child) => Transform.rotate(
                        angle: turns * 2 * math.pi,
                        child: child,
                      ),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 16.sp,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Drops the account menu from the control at [context]: every account of
/// the profile with a tick, all ticked while every account is read. A tick
/// changes what the page reads at once ([onPicked], null for every account);
/// the last ticked account stays ticked, since something is always read.
/// "All accounts" ticks every one again, and the last row adds another.
Future<void> showPrepAccountsMenu(
  BuildContext context, {
  required String profileId,
  required Set<String>? picked,
  required ValueChanged<Set<String>?> onPicked,
  required VoidCallback onAdd,
}) async {
  final navigator = Navigator.of(context);
  final overlay = navigator.overlay?.context.findRenderObject();
  final box = context.findRenderObject();
  if (overlay is! RenderBox || box is! RenderBox || !box.hasSize) return;
  final opener = MatrixUtils.transformRect(
    box.getTransformTo(overlay),
    Offset.zero & box.size,
  );
  final width = math.min(288.w, overlay.size.width - 32);
  // Centred under the title: the panel drops from the anchor's left edge.
  final anchor = Rect.fromLTRB(
    opener.center.dx - width / 2,
    opener.top,
    opener.center.dx + width / 2,
    opener.bottom,
  );
  await navigator.push<void>(
    GlassAnchoredRoute<void>(
      anchor: anchor,
      anchoring: GlassMenuAnchoring.drop,
      dim: AnchoredGlassDim.colorOf(context),
      hole: RRect.fromRectAndRadius(opener, Radius.circular(10.br)),
      barrierLabel: MaterialLocalizations.of(context).menuDismissLabel,
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      dismissGuard: ResponsiveHelper.isTablet
          ? kTabletMenuDismissGuard
          : Duration.zero,
      builder: (context) => GlassPopoverPanel(
        width: width,
        borderRadius: BorderRadius.circular(14.br),
        child: Material(
          type: MaterialType.transparency,
          child: _AccountsMenu(
            profileId: profileId,
            picked: picked,
            onPicked: onPicked,
            onAdd: onAdd,
          ),
        ),
      ),
    ),
  );
}

class _AccountsMenu extends ConsumerStatefulWidget {
  const _AccountsMenu({
    required this.profileId,
    required this.picked,
    required this.onPicked,
    required this.onAdd,
  });

  final String profileId;
  final Set<String>? picked;
  final ValueChanged<Set<String>?> onPicked;
  final VoidCallback onAdd;

  @override
  ConsumerState<_AccountsMenu> createState() => _AccountsMenuState();
}

class _AccountsMenuState extends ConsumerState<_AccountsMenu> {
  late Set<String>? _picked = widget.picked;

  void _set(PrepProfile profile, Set<String>? picked) {
    final next = prepNormalizePicked(profile, picked);
    HapticFeedbackService.selection();
    setState(() => _picked = next);
    widget.onPicked(next);
  }

  void _toggle(PrepProfile profile, PrepAccount account) {
    final current =
        prepNormalizePicked(profile, _picked) ??
        {for (final a in profile.accounts) a.key};
    if (current.contains(account.key)) {
      // Something is always read: the last ticked account stays.
      if (current.length == 1) return;
      _set(profile, {...current}..remove(account.key));
    } else {
      _set(profile, {...current, account.key});
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final profile = ref.watch(prepProfileProvider(widget.profileId));
    if (profile == null) return const SizedBox.shrink();
    final accounts = prepAccountsInOrder(profile);
    final picked = prepNormalizePicked(profile, _picked);
    final syncing = ref.watch(
      prepSyncProvider.select(
        (s) => {
          for (final a in accounts)
            if (s.containsKey(a.key)) a.key,
        },
      ),
    );
    bool isOn(PrepAccount a) => picked == null || picked.contains(a.key);
    final onCount = picked?.length ?? accounts.length;
    final noun = prepSourceNoun(profile);
    final nouns = prepSourceNoun(profile, plural: true);
    final all = 'All $nouns';
    final add = 'Add $noun';
    final caption = AppTypography.textXsRegular.copyWith(
      color: colors.textSecondary,
      height: 1.3,
    );
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 6.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (accounts.length > 1) ...[
            _MenuRow(
              key: const ValueKey('prep_accounts_all'),
              label: all,
              selected: picked == null,
              onTap: picked == null ? null : () => _set(profile, null),
              leading: _Tick(
                state: picked == null ? _TickState.on : _TickState.some,
              ),
              title: Text(
                all,
                maxLines: 1,
                style: AppTypography.textSmSemiBold.copyWith(
                  color: colors.textPrimary,
                  height: 1.3,
                ),
              ),
              subtitle: Text(
                picked == null
                    ? 'Every $noun’s games together'
                    : '$onCount of ${accounts.length} ticked',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: caption,
              ),
            ),
            SizedBox(height: 4.h),
          ],
          for (final account in accounts)
            _MenuRow(
              key: ValueKey('prep_accounts_${account.key}'),
              label: '${prepAccountName(account)} on ${account.source.label}',
              selected: isOn(account),
              onTap: accounts.length < 2 || (isOn(account) && onCount == 1)
                  ? null
                  : () => _toggle(profile, account),
              leading: _Tick(
                state: isOn(account) ? _TickState.on : _TickState.off,
                // The one account left: it cannot be ticked out.
                held: accounts.length < 2 || (isOn(account) && onCount == 1),
              ),
              mark: PrepSourceMark(source: account.source, size: 16.sp),
              title: Text(
                prepAccountName(account),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.textSmMedium.copyWith(
                  color: colors.textPrimary,
                  height: 1.3,
                ),
              ),
              subtitle: syncing.contains(account.key)
                  ? PrepShimmerText(
                      '${account.source.label} · Downloading games…',
                      style: caption,
                    )
                  : Text(
                      [
                        account.source.label,
                        if (account.error != null)
                          'Download failed'
                        else if (account.lastSyncAtMs == null)
                          'Not downloaded yet'
                        else
                          account.gameCount == 1
                              ? '1 game'
                              : '${formatCompactCount(account.gameCount)} games',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: account.error != null
                          ? caption.copyWith(color: colors.danger)
                          : caption,
                    ),
            ),
          SizedBox(height: 4.h),
          _MenuRow(
            key: const ValueKey('prep_accounts_add'),
            label: add,
            onTap: () {
              HapticFeedbackService.buttonPress();
              Navigator.of(context).pop();
              widget.onAdd();
            },
            leading: Icon(
              Icons.add_rounded,
              size: 20.sp,
              color: colors.accentText,
            ),
            title: Text(
              add,
              maxLines: 1,
              style: AppTypography.textSmSemiBold.copyWith(
                color: colors.accentText,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One line of the menu: a leading tick or glyph, a title and an optional
/// line under it, the whole row the tap target.
class _MenuRow extends StatelessWidget {
  const _MenuRow({
    super.key,
    required this.label,
    required this.leading,
    required this.title,
    this.mark,
    this.subtitle,
    this.selected,
    this.onTap,
  });

  final String label;
  final Widget leading;

  /// A source's mark before the title, with the line under the title
  /// starting where the title does.
  final Widget? mark;
  final Widget title;
  final Widget? subtitle;

  static double get _markSize => 16.sp;
  static double get _markGap => 8.w;

  /// Whether a ticked row is ticked; null for an action.
  final bool? selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: selected == null,
      checked: selected,
      enabled: onTap != null || selected != null,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
            child: Row(
              children: [
                SizedBox(
                  width: 22.sp,
                  child: Center(child: leading),
                ),
                SizedBox(width: 12.w),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (mark case final mark?)
                        Row(
                          children: [
                            SizedBox(width: _markSize, child: mark),
                            SizedBox(width: _markGap),
                            Flexible(child: title),
                          ],
                        )
                      else
                        title,
                      if (subtitle case final line?)
                        Padding(
                          // Under the title, not under the mark.
                          padding: EdgeInsetsDirectional.only(
                            start: mark == null ? 0 : _markSize + _markGap,
                          ),
                          child: line,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _TickState { off, some, on }

/// A tick box in the page's ink: filled and ticked, filled with a bar for
/// some of the accounts, or an empty outline. [held] marks the last
/// ticked account, which cannot be ticked out.
class _Tick extends StatelessWidget {
  const _Tick({required this.state, this.held = false});

  final _TickState state;
  final bool held;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final size = 20.sp;
    return SingleMotionBuilder(
      value: state == _TickState.off ? 0.0 : 1.0,
      motion: kPrepToggleMotion,
      active: !MediaQuery.disableAnimationsOf(context),
      builder: (context, t, _) => SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _TickPainter(
            fill: t.clamp(0.0, 1.0),
            some: state == _TickState.some,
            ink: held
                ? colors.textPrimary.withValues(alpha: 0.45)
                : colors.textPrimary,
            outline: colors.iconSecondary,
            mark: colors.background,
            radius: 5.br,
          ),
        ),
      ),
    );
  }
}

class _TickPainter extends CustomPainter {
  const _TickPainter({
    required this.fill,
    required this.some,
    required this.ink,
    required this.outline,
    required this.mark,
    required this.radius,
  });

  /// 0 an empty outline, 1 filled.
  final double fill;
  final bool some;
  final Color ink;
  final Color outline;
  final Color mark;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final box = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    if (fill < 1) {
      canvas.drawRRect(
        box.deflate(0.75),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = outline.withValues(alpha: outline.a * (1 - fill)),
      );
    }
    if (fill <= 0) return;
    canvas.drawRRect(box, Paint()..color = ink.withValues(alpha: ink.a * fill));
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.11
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = mark.withValues(alpha: fill);
    final w = size.width;
    final h = size.height;
    if (some) {
      // A bar through the box's centre.
      canvas.drawLine(Offset(w * 0.28, h / 2), Offset(w * 0.72, h / 2), stroke);
      return;
    }
    // The tick's short arm lands on the box's centre line, so its optical
    // middle sits in the middle of the box.
    final path = Path()
      ..moveTo(w * 0.26, h * 0.52)
      ..lineTo(w * 0.43, h * 0.68)
      ..lineTo(w * 0.75, h * 0.34);
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(_TickPainter old) =>
      old.fill != fill ||
      old.some != some ||
      old.ink != ink ||
      old.outline != outline ||
      old.mark != mark ||
      old.radius != radius;
}
