import 'dart:math' as math;
import 'dart:async';
import 'package:chessever2/repository/supabase/game/games.dart'
    show SearchPlayer;
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_profile_screen.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart'
    show prepProfileProvider;
import 'package:chessever2/screens/my_prep/prep_space_shortcut.dart'
    show prepProfileSpaceDraft;
import 'package:chessever2/screens/my_prep/services/prep_watch.dart'
    show prepCanStar;
import 'package:chessever2/screens/my_prep/widgets/prep_watch_star.dart'
    show togglePrepWatch, unstarPrepFromSpace;
import 'package:chessever2/screens/my_space/actions/space_menu_action.dart'
    show isSpaceMenuAction, spaceAutoRemoveMenuAction, spaceOpenLabel;
import 'package:chessever2/screens/my_space/actions/space_player_actions.dart'
    show spaceRemovePlayerAction;
import 'package:chessever2/screens/my_space/actions/space_prep_actions.dart';
import 'package:chessever2/screens/my_space/actions/space_shortcut_removal.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/navigation/space_shortcut_navigator.dart';
import 'package:chessever2/screens/my_space/providers/space_players_provider.dart';
import 'package:chessever2/screens/my_space/providers/space_auto_provider.dart'
    show spaceFavoriteDraft;
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/screens/my_prep/prep_actions.dart'
    show prepAddOpponent;
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/screens/my_space/widgets/space_avatar.dart';
import 'package:chessever2/screens/my_space/widgets/space_player_strip.dart'
    show spaceSurname;
import 'package:chessever2/screens/stories/story_row.dart' show StoryRowMetrics;
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/card_context_menu.dart';
import 'package:chessever2/widgets/press_spring.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Default-home portraits: the players' circles at Today's story-row size,
/// the add circle first. Only navigation, never source sync. The row sets
/// no space around itself; its place on the page does.
class SpaceHomePortraits extends ConsumerWidget {
  const SpaceHomePortraits({
    super.key,
    required this.profiles,
    required this.padding,
    required this.editing,
  });
  final List<PrepProfile> profiles;
  final double padding;
  final bool editing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visits = ref.watch(spacePlayerVisitsProvider);
    final favorites =
        ref.watch(spacePlayersProvider) ?? const <SpacePlayerEntry>[];
    final seen = <String>{};
    final orderedProfiles = [...profiles]
      ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
    final entries =
        <
          ({
            String identity,
            SearchPlayer player,
            PrepProfile? profile,
            SpaceShortcut? shortcut,
            SpacePlayerEntry? follow,
            int recent,
          })
        >[];
    for (final p in orderedProfiles) {
      final fide = int.tryParse(p.fideId ?? '');
      final identity = fide != null && fide > 0 ? 'fide:$fide' : 'prep:${p.id}';
      if (!seen.add(identity)) continue;
      entries.add((
        identity: identity,
        player: SearchPlayer(
          id: p.id,
          name: p.name,
          fideId: fide,
          fed: p.country,
          title: p.title,
          tournamentId: '',
          tournamentName: '',
        ),
        profile: p,
        shortcut: null,
        follow: null,
        recent: math.max(p.createdAtMs, visits[identity] ?? 0),
      ));
    }
    for (final e in favorites) {
      final favorite = e.favorite;
      if (favorite == null || !seen.add(e.identity)) continue;
      final shortcut = spaceFavoriteDraft(favorite);
      entries.add((
        identity: e.identity,
        player: SearchPlayer(
          id: e.identity,
          name: favorite.playerName,
          fideId: e.fideId,
          title: shortcut.params['title']?.toString(),
          fed: shortcut.params['federation']?.toString(),
          tournamentId: '',
          tournamentName: '',
        ),
        profile: null,
        shortcut: shortcut,
        follow: e,
        recent: math.max(
          visits[e.identity] ?? 0,
          e.visitedAt?.millisecondsSinceEpoch ?? 0,
        ),
      ));
    }
    // Ties keep Favorites' order; a background source refresh never promotes.
    final ranks = {for (final (i, e) in entries.indexed) e.identity: i};
    entries.sort((a, b) {
      final compare = b.recent.compareTo(a.recent);
      return compare == 0
          ? ranks[a.identity]!.compareTo(ranks[b.identity]!)
          : compare;
    });
    // Today's story row, item for item: the same circle, ring, pitch and
    // name, so a face on My Space is the size of a story on Today. The add
    // circle leads, so a player is one tap away from an empty row too.
    return IgnorePointer(
      ignoring: editing,
      child: SizedBox(
        height: StoryRowMetrics.height,
        child: ListView.builder(
          key: const ValueKey('my_space_portraits'),
          scrollDirection: Axis.horizontal,
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: EdgeInsetsDirectional.only(
            start: padding,
            end: padding - StoryRowMetrics.spacing,
          ),
          itemExtent: StoryRowMetrics.pitch,
          itemCount: entries.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return const Align(
                alignment: AlignmentDirectional.topStart,
                child: _AddPlayerCircle(),
              );
            }
            final e = entries[index - 1];
            void open() {
              HapticFeedbackService.cardTap();
              final visit = ref.read(spacePlayerVisitsProvider.notifier);
              if (e.profile case final local?) {
                unawaited(
                  PrepProfileScreen.open(
                    context,
                    local.id,
                    refreshOnOpen: false,
                  ),
                );
              } else if (e.shortcut case final favorite?) {
                unawaited(openSpaceShortcut(context, ref, favorite));
              }
              unawaited(
                spaceAfterOpenTransition().then((_) {
                  if (context.mounted) visit.visit(e.identity);
                }),
              );
            }

            final face = _PlayerCircleFace(
              player: e.player,
              photoUrl: e.profile?.avatarUrl,
            );
            return Align(
              key: ValueKey(e.identity),
              alignment: AlignmentDirectional.topStart,
              child: Semantics(
                container: true,
                button: true,
                label: e.player.name,
                child: _PortraitMenu(
                  profile: e.profile,
                  follow: e.follow,
                  onOpen: open,
                  preview: face,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: open,
                    child: PressSpring(
                      delay: const Duration(milliseconds: 70),
                      child: ExcludeSemantics(child: face),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// One player in the row: [StoryCircleFace]'s ring, circle and name line,
/// with the player's face where a story has its cover. The face carries no
/// title band or flag; the profile behind it has both.
class _PlayerCircleFace extends ConsumerWidget {
  const _PlayerCircleFace({required this.player, this.photoUrl});

  final SearchPlayer player;
  final String? photoUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fideId = player.fideId;
    final photo = fideId == null || fideId <= 0
        ? null
        : ref.watch(playerPhotoProvider(fideId)).valueOrNull;
    return _CircleItem(
      label: spaceSurname(player.name),
      circle: SpacePlayerAvatar(
        size: StoryRowMetrics.cover,
        name: player.name,
        photoUrl: photoUrl ?? photo,
      ),
    );
  }
}

/// The row's first item: the add button, in a story circle's place.
class _AddPlayerCircle extends ConsumerWidget {
  const _AddPlayerCircle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    return Semantics(
      container: true,
      button: true,
      label: 'Add a player',
      child: GestureDetector(
        key: const ValueKey('my_space_add_player'),
        behavior: HitTestBehavior.opaque,
        // prepAddOpponent gives the button press haptic itself.
        onTap: () => unawaited(prepAddOpponent(context, ref)),
        child: PressSpring(
          delay: const Duration(milliseconds: 70),
          child: ExcludeSemantics(
            child: _CircleItem(
              label: 'Add',
              quiet: true,
              circle: Container(
                width: StoryRowMetrics.cover,
                height: StoryRowMetrics.cover,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.surface,
                ),
                child: Icon(
                  Icons.add_rounded,
                  size: 28.sp,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A story circle's frame: [StoryRowMetrics.item] square with the seen
/// hairline ring, [circle] in its middle, one faded line of [label] under.
class _CircleItem extends StatelessWidget {
  const _CircleItem({
    required this.circle,
    required this.label,
    this.quiet = false,
  });

  final Widget circle;
  final String label;

  /// The add button's name: secondary ink, as a seen story's.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SizedBox(
      width: StoryRowMetrics.item,
      height: StoryRowMetrics.height,
      child: Column(
        children: [
          SizedBox.square(
            dimension: StoryRowMetrics.item,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: colors.dividerStrong,
                  width: StoryRowMetrics.ringSeen,
                ),
              ),
              child: Center(child: circle),
            ),
          ),
          SizedBox(height: StoryRowMetrics.labelGap),
          SizedBox(
            width: StoryRowMetrics.item,
            height: StoryRowMetrics.labelHeight,
            child: CappedTextScale(
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
                textAlign: TextAlign.center,
                style: StoryRowMetrics.labelType().copyWith(
                  color: quiet ? colors.textSecondary : colors.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A portrait holds into the menu its My Space card or face had before the
/// portraits. A Prep profile: its star (unstarring here also takes it out
/// of My Space, as on the card) and the Prep page's rows, with "Remove from
/// My Space" and nothing that deletes ([spacePrepProfileMenu]). A followed
/// player: Open, and "Remove from My Space", which keeps the follow
/// ([spaceRemovePlayerAction]).
class _PortraitMenu extends ConsumerWidget {
  const _PortraitMenu({
    required this.profile,
    required this.follow,
    required this.onOpen,
    required this.preview,
    required this.child,
  });

  final PrepProfile? profile;
  final SpacePlayerEntry? follow;
  final VoidCallback onOpen;

  /// The circle as it rests, lifted by the menu.
  final Widget preview;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = this.profile;
    final follow = this.follow;
    if (profile == null) {
      if (follow == null) return child;
      return CardContextMenu(
        onPreviewTap: onOpen,
        previewBuilder: (_) => preview,
        actions: (menuContext) {
          final remove = spaceRemovePlayerAction(
            context: menuContext,
            ref: ref,
            entry: follow,
          );
          return _portraitActions(
            onOpen: onOpen,
            remove: remove,
            rows: () => [
              LibraryMenuAction(
                icon: Icons.open_in_new_rounded,
                label: spaceOpenLabel(follow.shortcut.kind),
                onSelected: onOpen,
              ),
              remove,
            ],
          );
        },
        child: child,
      );
    }
    return CardContextMenu(
      onPreviewTap: onOpen,
      previewBuilder: (_) => preview,
      actions: (menuContext) {
        // The pin itself when there is one: a pin made on another device
        // keys as it was saved there.
        final draft = prepProfileSpaceDraft(profile);
        final pins = ref.read(spaceShortcutsProvider).valueOrNull ?? const [];
        final pin = pins.where((s) => s.key == draft.key).firstOrNull ?? draft;
        // The face is in My Space whether or not a pin stands behind it (a
        // profile with no source is never pinned), so its My Space row
        // always takes it out: hidden here, and its pin, if any, removed.
        final remove = spaceAutoRemoveMenuAction(
          context: menuContext,
          ref: ref,
          shortcut: pin,
        );
        return _portraitActions(
          onOpen: onOpen,
          remove: remove,
          rows: () {
            final live = ref.read(prepProfileProvider(profile.id)) ?? profile;
            return [
              if (prepCanStar(live))
                LibraryMenuAction(
                  icon: live.isStarred
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  label: live.isStarred ? 'Unstar' : 'Star',
                  onSelected: () => live.isStarred
                      ? unstarPrepFromSpace(
                          context,
                          live,
                          removeFromSpace: spaceShortcutRemover(ref, pin),
                        )
                      : togglePrepWatch(context, live),
                ),
              for (final action in spacePrepProfileMenu(
                menuContext,
                ref,
                pin,
                live,
              ))
                isSpaceMenuAction(action) ? remove : action,
            ];
          },
        );
      },
      child: child,
    );
  }
}

/// A portrait's menu rows, never none: when [rows] cannot be read (a
/// profile mid-sync, a store that failed to load), the face still holds into
/// Open and "Remove from My Space" rather than ignoring the press. A held
/// face that does nothing leaves the reader no way to take it out.
List<LibraryMenuAction> _portraitActions({
  required VoidCallback onOpen,
  required LibraryMenuAction remove,
  required List<LibraryMenuAction> Function() rows,
}) {
  try {
    final list = rows();
    if (list.any((a) => a.visible)) {
      // One My Space row, whatever the rows held.
      return list.any(isSpaceMenuAction) ? list : [...list, remove];
    }
  } catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'my_space',
        context: ErrorDescription('while building a portrait\'s menu'),
      ),
    );
  }
  return [
    LibraryMenuAction(
      icon: Icons.open_in_new_rounded,
      label: spaceOpenLabel(SpaceShortcutKind.player),
      onSelected: onOpen,
    ),
    remove,
  ];
}
