import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart';
import 'package:chessever2/utils/consultation_pairs.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The flag of a pair member, or null when the member has none to show.
String? consultationMemberFlag(ConsultationPairMember member) =>
    FederationFlag.hasVisibleFlag(member.fed) ? member.fed : null;

/// A pair on one line, in its surface's own styles: each member as
/// `[flag] [title ]name`, joined by a quiet " & ".
///
/// Every piece sits in one [Row] centred on the cross axis, the same way a
/// 1v1 row centres its flag against its name, so a member's flag lines up
/// exactly where a single player's would. Only the LAST member gives way when
/// the line is too narrow ([overflow], the surface's own), so the first
/// member is never cut while the partner still has room.
///
/// With [preferFull] the members' full names are used when they fit and the
/// short names otherwise; without it the short names always are ("GM Sarin &
/// Ilfeld"). Screen readers hear [ConsultationPair.fullLabel].
class ConsultationPairLine extends StatelessWidget {
  const ConsultationPairLine({
    super.key,
    required this.pair,
    required this.titleStyle,
    required this.nameStyle,
    required this.separatorStyle,
    this.preferFull = false,
    this.inlineFlagsFrom = 0,
    this.flagWidth = 16,
    this.flagHeight = 12,
    this.flagGap = 4,
    this.flagRadius,
    this.trailing = '',
    this.trailingStyle,
    this.textScaler = TextScaler.noScaling,
    this.overflow = TextOverflow.fade,
    this.semanticsSuffix = '',
    this.inheritDefaultStyle = false,
  });

  final ConsultationPair pair;
  final TextStyle titleStyle;
  final TextStyle nameStyle;
  final TextStyle separatorStyle;
  final bool preferFull;

  /// Members from this index on carry their flag inside the line. A surface
  /// that already draws a flag slot before the name passes 1 and puts the
  /// first member's flag in that slot.
  final int inlineFlagsFrom;
  final double flagWidth;
  final double flagHeight;
  final double flagGap;
  final BorderRadius? flagRadius;

  /// Text after the last member (the side's rating, with its leading space).
  final String trailing;
  final TextStyle? trailingStyle;
  final TextScaler textScaler;
  final TextOverflow overflow;

  /// Read after the full label (" 2450").
  final String semanticsSuffix;

  /// Merge the styles over the ambient [DefaultTextStyle], as a [Text] does.
  /// Surfaces whose single-player name is a [Text] pass true; those that
  /// paint it with a bare [RichText] keep false, so a pair is drawn in
  /// exactly the type its single players are.
  final bool inheritDefaultStyle;

  static const String separator = ' & ';

  @override
  Widget build(BuildContext context) {
    final base = inheritDefaultStyle
        ? DefaultTextStyle.of(context).style
        : const TextStyle();
    final layout = _PairLineLayout(
      line: this,
      titleStyle: base.merge(titleStyle),
      nameStyle: base.merge(nameStyle),
      separatorStyle: base.merge(separatorStyle),
      trailingStyle: base.merge(trailingStyle ?? nameStyle),
    );
    return Semantics(
      label: '${pair.fullLabel}$semanticsSuffix',
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) => layout.build(constraints.maxWidth),
      ),
    );
  }
}

/// Measures and lays out one [ConsultationPairLine] in its resolved styles.
class _PairLineLayout {
  _PairLineLayout({
    required this.line,
    required this.titleStyle,
    required this.nameStyle,
    required this.separatorStyle,
    required this.trailingStyle,
  });

  final ConsultationPairLine line;
  final TextStyle titleStyle;
  final TextStyle nameStyle;
  final TextStyle separatorStyle;
  final TextStyle trailingStyle;

  List<ConsultationPairMember> get _members => line.pair.members;

  List<InlineSpan> _memberSpans(int index, bool full) {
    final member = _members[index];
    final isLast = index == _members.length - 1;
    return [
      if (member.title != null)
        TextSpan(text: '${member.title} ', style: titleStyle),
      TextSpan(text: full ? member.name : member.shortName, style: nameStyle),
      if (isLast && line.trailing.isNotEmpty)
        TextSpan(text: line.trailing, style: trailingStyle),
    ];
  }

  List<InlineSpan> get _separatorSpans => [
    TextSpan(text: ConsultationPairLine.separator, style: separatorStyle),
  ];

  bool _hasInlineFlag(int index) =>
      index >= line.inlineFlagsFrom &&
      consultationMemberFlag(_members[index]) != null;

  double _textWidth(List<InlineSpan> spans) {
    final painter = TextPainter(
      text: TextSpan(style: nameStyle, children: spans),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      textScaler: line.textScaler,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// Width of the whole line, and of everything but the last member's name
  /// (the part that never gives way while the line has room for it).
  ({double total, double fixed}) _measure(bool full) {
    var total = 0.0;
    var fixed = 0.0;
    for (var i = 0; i < _members.length; i++) {
      var lead = 0.0;
      if (i > 0) lead += _textWidth(_separatorSpans);
      if (_hasInlineFlag(i)) lead += line.flagWidth + line.flagGap;
      final name = _textWidth(_memberSpans(i, full));
      fixed += lead;
      if (i < _members.length - 1) fixed += name;
      total += lead + name;
    }
    return (total: total, fixed: fixed);
  }

  Widget _text(List<InlineSpan> spans) => RichText(
    text: TextSpan(style: nameStyle, children: spans),
    maxLines: 1,
    softWrap: false,
    overflow: line.overflow,
    textScaler: line.textScaler,
  );

  Widget build(double maxWidth) {
    final bounded = maxWidth.isFinite;
    final full =
        line.preferFull && (!bounded || _measure(true).total <= maxWidth);
    // Normally only the last member's name may give way. When even the rest
    // of the line overflows (a very narrow slot), every name gives way
    // instead of the row overflowing.
    final fixedFits = !bounded || _measure(full).fixed <= maxWidth;
    final children = <Widget>[];
    for (var i = 0; i < _members.length; i++) {
      final isLast = i == _members.length - 1;
      if (i > 0) {
        final separator = _text(_separatorSpans);
        children.add(fixedFits ? separator : Flexible(child: separator));
      }
      if (_hasInlineFlag(i)) {
        children
          ..add(
            FederationFlag(
              federation: _members[i].fed,
              width: line.flagWidth,
              height: line.flagHeight,
              borderRadius: line.flagRadius,
            ),
          )
          ..add(SizedBox(width: line.flagGap));
      }
      final name = _text(_memberSpans(i, full));
      children.add(isLast || !fixedFits ? Flexible(child: name) : name);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: children,
    );
  }
}

/// A pair's avatar: the first member's FIDE photo (or initials) filling the
/// slot, the second member's as a smaller avatar set into its lower right
/// corner, ringed in [ringColor] so the two read apart. Photos load by each
/// member's FIDE id only. Titles are left to the name beside the avatar,
/// where each member's own title is printed.
class ConsultationPairAvatar extends ConsumerWidget {
  const ConsultationPairAvatar({
    super.key,
    required this.pair,
    required this.size,
    required this.borderRadius,
    required this.ringColor,
  });

  final ConsultationPair pair;
  final double size;
  final double borderRadius;
  final Color ringColor;

  /// Share of [size] the second member's avatar takes, ring included.
  static const double insetFraction = 0.44;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final first = pair.members.first;
    final second = pair.members[1];
    final firstPhoto = ref.watch(playerPhotoProvider(first.fideId));
    final secondPhoto = ref.watch(playerPhotoProvider(second.fideId));
    final insetOuter = size * insetFraction;
    final ring = (size * 0.03).clamp(1.5, 3.0);
    final insetSize = insetOuter - ring * 2;
    final insetRadius = borderRadius * insetFraction;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          PlayerInitialsAvatar(
            photoUrl: firstPhoto.valueOrNull,
            initials: first.initials,
            size: size,
            borderRadius: borderRadius,
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: insetOuter,
              height: insetOuter,
              padding: EdgeInsets.all(ring),
              decoration: BoxDecoration(
                color: ringColor,
                borderRadius: BorderRadius.circular(insetRadius + ring),
              ),
              child: PlayerInitialsAvatar(
                photoUrl: secondPhoto.valueOrNull,
                initials: second.initials,
                size: insetSize,
                borderRadius: insetRadius,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
