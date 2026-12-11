import 'package:chessever2/screens/my_space/actions/space_remove_confirmation.dart';
import 'package:chessever2/screens/my_space/actions/space_shortcut_removal.dart';
import 'package:chessever2/screens/my_space/actions/space_telemetry.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/providers/space_auto_provider.dart';
import 'package:chessever2/screens/my_space/providers/space_players_provider.dart';
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The two marks the My Space row wears: filled while the target is in My
/// Space, outlined while it is not.
const List<IconData> kSpaceMenuIcons = [
  Icons.dashboard_customize,
  Icons.dashboard_customize_outlined,
];

/// Whether [action] is a My Space row ([spaceMenuAction] or a labelled one),
/// so a surface reusing another page's menu can put its own pin's row in
/// that row's place.
bool isSpaceMenuAction(LibraryMenuAction action) =>
    kSpaceMenuIcons.contains(action.icon);

/// What a card's open row says, on every My Space card: "Open" and what it
/// opens, the event card's own wording ("Open event").
String spaceOpenLabel(SpaceShortcutKind kind) => switch (kind) {
  SpaceShortcutKind.player => 'Open profile',
  SpaceShortcutKind.playerGames => 'Open games',
  SpaceShortcutKind.playerOpenings => 'Open openings',
  SpaceShortcutKind.event => 'Open event',
  SpaceShortcutKind.round => 'Open round',
  SpaceShortcutKind.game => 'Open game',
  SpaceShortcutKind.position => 'Open position',
  SpaceShortcutKind.opening => 'Open opening',
  SpaceShortcutKind.folder => 'Open database',
  SpaceShortcutKind.smartEvent => 'Open smart event',
  SpaceShortcutKind.countrymen => 'Open Countrymen',
  SpaceShortcutKind.miniatures => 'Open Miniatures',
  SpaceShortcutKind.likes => 'Open Likes',
  SpaceShortcutKind.streak => 'Open streak card',
  SpaceShortcutKind.link => 'Open link',
  SpaceShortcutKind.collection => 'Open collection',
  SpaceShortcutKind.prepProfile => 'Open in Prep',
};

/// The one "Add to My Space" / "Remove from My Space" row every long-press
/// menu in the app appends. Callers only describe the target; this helper
/// owns dedupe, persistence, haptics and the confirmation snack.
///
/// Everything the row needs (the notifier, the messenger) is resolved here,
/// while the host is still mounted: the row runs after the menu route pops,
/// by which time the host card may be disposed or recycled, and touching
/// [ref] or [context] then throws. The notifier itself is app-scoped, so the
/// captured instance stays valid across the awaits below.
LibraryMenuAction spaceMenuAction({
  required BuildContext context,
  required WidgetRef ref,
  required SpaceShortcut draft,
}) {
  final inSpace = ref.read(spaceShortcutExistsProvider(draft.key));
  if (!inSpace && !draft.canAddToMySpace) {
    return LibraryMenuAction(
      icon: Icons.dashboard_customize_outlined,
      label: 'Add to My Space',
      visible: false,
      enabled: false,
      onSelected: () {},
    );
  }
  if (draft.kind == SpaceShortcutKind.player) {
    return _playerMenuAction(context: context, ref: ref, draft: draft);
  }
  final notifier = ref.read(spaceShortcutsProvider.notifier);
  final hidden = ref.read(spaceHiddenAutoKeysProvider.notifier);
  final remove = spaceShortcutRemover(ref, draft);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.of(context);
  return LibraryMenuAction(
    icon: inSpace
        ? Icons.dashboard_customize
        : Icons.dashboard_customize_outlined,
    label: inSpace ? 'Remove from My Space' : 'Add to My Space',
    onSelected: () async {
      if (inSpace) {
        if (!navigator.mounted ||
            !await confirmSpaceSmartEventRemoval(navigator.context, [draft])) {
          return;
        }
        final removal = remove();
        HapticFeedbackService.light();
        if (messenger != null && messenger.mounted) {
          showAppSnackOn(
            messenger,
            'Removed from My Space',
            actionLabel: 'Undo',
            onAction: removal.undo,
          );
        }
        await removal.written;
        return;
      }
      final added = await notifier.add(draft);
      if (added) logMySpaceEdited('add', kind: draft.kind);
      hidden.unhide(draft.key);
      HapticFeedbackService.success();
      if (messenger != null) {
        showAppSnackOn(
          messenger,
          added ? 'Added to My Space' : 'Already in My Space',
          tone: added ? AppSnackTone.success : AppSnackTone.neutral,
        );
      }
    },
  );
}

/// An automatic card leaves My Space without deleting, unliking or
/// unsubscribing its source. Its visibility and any matching pin share Undo.
LibraryMenuAction spaceAutoRemoveMenuAction({
  required BuildContext context,
  required WidgetRef ref,
  required SpaceShortcut shortcut,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final remove = spaceShortcutRemover(ref, shortcut);
  return LibraryMenuAction(
    icon: Icons.dashboard_customize_outlined,
    label: 'Remove from My Space',
    onSelected: () async {
      final removal = remove();
      HapticFeedbackService.light();
      if (messenger != null && messenger.mounted) {
        showAppSnackOn(
          messenger,
          'Removed from My Space',
          actionLabel: 'Undo',
          onAction: removal.undo,
        );
      }
      await removal.written;
    },
  );
}

/// A player's row. My Space's Players show every followed player by
/// default, so a player is in My Space when pinned or when followed and not
/// taken out of it ([spaceShortcutExistsProvider]). Remove takes out both:
/// the pin leaves and the follow is hidden from My Space on this device,
/// never unfollowed; one Undo brings both back. Only existing entries reach
/// this action: new player additions are hidden by [spaceMenuAction].
LibraryMenuAction _playerMenuAction({
  required BuildContext context,
  required WidgetRef ref,
  required SpaceShortcut draft,
}) {
  final inSpace = ref.read(spaceShortcutExistsProvider(draft.key));
  final store = ref.read(spaceShortcutsProvider.notifier);
  final hidden = ref.read(spaceHiddenAutoKeysProvider.notifier);
  final follow = spaceFollowOfPinKey(
    ref.read(favoritePlayersProviderNew).valueOrNull ??
        const <FavoritePlayer>[],
    draft.key,
  );
  final followKey = follow == null ? null : spaceHiddenFavoriteKey(follow);
  final messenger = ScaffoldMessenger.maybeOf(context);
  return LibraryMenuAction(
    icon: inSpace
        ? Icons.dashboard_customize
        : Icons.dashboard_customize_outlined,
    label: inSpace ? 'Remove from My Space' : 'Add to My Space',
    onSelected: () async {
      if (inSpace) {
        if (followKey != null) hidden.hide(followKey);
        logMySpaceEdited('remove', kind: draft.kind);
        final removed = await store.removeTarget(draft.kind, draft.targetId);
        HapticFeedbackService.light();
        if (messenger == null || !messenger.mounted) return;
        showAppSnackOn(
          messenger,
          'Removed from My Space',
          actionLabel: 'Undo',
          onAction: () async {
            if (followKey != null) hidden.unhide(followKey);
            if (removed != null) await store.restore(removed);
          },
        );
        return;
      }
      if (followKey != null) {
        // Followed but taken out of My Space: back as the follow it is.
        hidden.unhide(followKey);
        logMySpaceEdited('add', kind: draft.kind);
        HapticFeedbackService.success();
        if (messenger == null || !messenger.mounted) return;
        showAppSnackOn(
          messenger,
          'Added to My Space',
          tone: AppSnackTone.success,
        );
        return;
      }
      final added = await store.add(draft);
      if (added) logMySpaceEdited('add', kind: draft.kind);
      HapticFeedbackService.success();
      if (messenger == null || !messenger.mounted) return;
      showAppSnackOn(
        messenger,
        added ? 'Added to My Space' : 'Already in My Space',
        tone: added ? AppSnackTone.success : AppSnackTone.neutral,
      );
    },
  );
}

/// Same as [spaceMenuAction] for surfaces that are not a context menu (an
/// app-bar button, a sheet row). Returns whether the target is now in My Space.
///
/// [ref] is only read before the first await, so the host may be disposed
/// while the write is in flight (user backs out, swipes to the next game).
Future<bool> toggleSpaceShortcut({
  required BuildContext context,
  required WidgetRef ref,
  required SpaceShortcut draft,
}) async {
  final notifier = ref.read(spaceShortcutsProvider.notifier);
  final wasIn = ref.read(spaceShortcutExistsProvider(draft.key));
  if (!wasIn && !draft.canAddToMySpace) return false;
  final action = spaceMenuAction(context: context, ref: ref, draft: draft);
  await action.onSelected();
  // A player can be in My Space by a follow alone, which no pin records.
  if (draft.kind == SpaceShortcutKind.player) return !wasIn;
  return notifier.contains(draft.kind, draft.targetId);
}
