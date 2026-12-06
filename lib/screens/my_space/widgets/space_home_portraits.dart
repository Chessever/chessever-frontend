import 'dart:async';
import 'dart:math' as math;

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
    show spaceOpenLabel;
import 'package:chessever2/screens/my_space/actions/space_player_actions.dart'
    show spaceRemovePlayerAction;
import 'package:chessever2/screens/my_space/actions/space_prep_actions.dart';
import 'package:chessever2/screens/my_space/actions/space_shortcut_removal.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/navigation/space_shortcut_navigator.dart';
import 'package:chessever2/screens/my_space/providers/space_players_provider.dart';
import 'package:chessever2/screens/my_space/providers/space_auto_provider.dart'
    show spaceFavoriteDraft;
import 'package:chessever2/screens/search/search_recents_store.dart';
import 'package:chessever2/screens/search/search_recents_view.dart';
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/widgets/card_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Default-home portraits. Use the Recent tiles themselves, not a second
/// avatar style or Search's history. Only navigation, never source sync.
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
    if (entries.isEmpty) return const SizedBox.shrink();
    // Ties keep Favorites' order; a background source refresh never promotes.
    final ranks = {for (final (i, e) in entries.indexed) e.identity: i};
    entries.sort((a, b) {
      final compare = b.recent.compareTo(a.recent);
      return compare == 0
          ? ranks[a.identity]!.compareTo(ranks[b.identity]!)
          : compare;
    });
    return IgnorePointer(
      ignoring: editing,
      child: Padding(
        padding: const EdgeInsets.only(top: 14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final natural = SearchRecentTile.singleLineWidth;
            final gap = SearchRecentTile.gap;
            final visible = constraints.hasBoundedWidth
                ? ((width - 2 * padding + gap) / (natural + gap)).floor().clamp(
                    0,
                    entries.length,
                  )
                : entries.length;
            final visual = SearchRecentTile.visual;
            // Size the slots, not the faces. If the rail overflows, let a third
            // of the next face show at the edge rather than a blank gutter.
            // That face begins at n * (slot + gap) + (slot - visual) / 2.
            final slot = visible == 0 || visible == entries.length
                ? natural
                : math.max(
                    visual,
                    (width - padding - visible * gap + visual / 6) /
                        (visible + .5),
                  );
            return SingleChildScrollView(
              key: const ValueKey('my_space_portraits'),
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: padding),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (i, e) in entries.indexed) ...[
                    if (i > 0) SizedBox(width: gap),
                    SizedBox(
                      key: ValueKey(e.identity),
                      width: slot,
                      child: Builder(
                        builder: (context) {
                          void open() {
                            final visit = ref.read(
                              spacePlayerVisitsProvider.notifier,
                            );
                            if (e.profile case final local?) {
                              unawaited(
                                PrepProfileScreen.open(
                                  context,
                                  local.id,
                                  refreshOnOpen: false,
                                ),
                              );
                            } else if (e.shortcut case final favorite?) {
                              unawaited(
                                openSpaceShortcut(context, ref, favorite),
                              );
                            }
                            unawaited(
                              spaceAfterOpenTransition().then((_) {
                                if (context.mounted) visit.visit(e.identity);
                              }),
                            );
                          }

                          return _PortraitMenu(
                            profile: e.profile,
                            follow: e.follow,
                            onOpen: open,
                            child: SearchRecentTile(
                              pick: SearchRecentPick.player(e.player),
                              playerPhotoUrl: e.profile?.avatarUrl,
                              singleLineCaption: true,
                              onTap: open,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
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
    required this.child,
  });

  final PrepProfile? profile;
  final SpacePlayerEntry? follow;
  final VoidCallback onOpen;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = this.profile;
    final follow = this.follow;
    if (profile == null) {
      if (follow == null) return child;
      return CardContextMenu(
        onPreviewTap: onOpen,
        actions: (menuContext) => [
          LibraryMenuAction(
            icon: Icons.open_in_new_rounded,
            label: spaceOpenLabel(follow.shortcut.kind),
            onSelected: onOpen,
          ),
          spaceRemovePlayerAction(
            context: menuContext,
            ref: ref,
            entry: follow,
          ),
        ],
        child: child,
      );
    }
    return CardContextMenu(
      onPreviewTap: onOpen,
      actions: (menuContext) {
        // The pin itself when there is one: a pin made on another device
        // keys as it was saved there.
        final draft = prepProfileSpaceDraft(profile);
        final pins = ref.read(spaceShortcutsProvider).valueOrNull ?? const [];
        final pin = pins.where((s) => s.key == draft.key).firstOrNull ?? draft;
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
          ...spacePrepProfileMenu(menuContext, ref, pin, live),
        ];
      },
      child: child,
    );
  }
}
