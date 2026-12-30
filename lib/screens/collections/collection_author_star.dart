import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/notification_preferences_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/screens/settings/widgets/notification_rows.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The favorites identity of a collection author: their catalog id, so one
/// star follows the author across every book they are credited on. The
/// dispatcher sends `collection_author_published` to these rows.
String collectionAuthorFavoriteId(CollectionAuthor author) =>
    'collection_author:${author.id}';

/// Only an author the catalog files books under can be starred: a legacy
/// name credit has no id the server can announce.
bool canStarCollectionAuthor(CollectionAuthor author) =>
    author.hasCatalogIdentity;

FavoriteEvent? collectionAuthorFavorite(
  Iterable<FavoriteEvent> favorites,
  CollectionAuthor author,
) {
  final id = collectionAuthorFavoriteId(author);
  for (final e in favorites) {
    if (e.eventId == id) return e;
  }
  return null;
}

/// Stars or unstars [author]: the one path behind the author list's star
/// and the About page's Subscribe, so both write the same row. A new star
/// asks "Get notifications for this author?" like every other star; Just
/// star (or dismissing) keeps the star quiet (`starAlertsOptIn: false`).
Future<void> toggleCollectionAuthorStar({
  required BuildContext context,
  required CollectionAuthor author,
  required String surface,
}) async {
  if (!canStarCollectionAuthor(author)) return;
  final allowed = await requireFullAuthGuard(context);
  if (!allowed || !context.mounted) return;

  // Resolved now: the card may be gone by the time the dialog closes.
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final notifier = container.read(favoriteEventsProvider.notifier);
  final saved = collectionAuthorFavorite(
    container.read(favoriteEventsProvider).valueOrNull ??
        const <FavoriteEvent>[],
    author,
  );

  HapticFeedbackService.pin();

  void settled(bool starred, {bool? alerts}) {
    AnalyticsService.instance.trackEventDetached(
      'Collection Author Star Toggled',
      properties: {
        'author_id': author.id,
        'is_starred': starred,
        'surface': surface,
        'notifications': ?alerts,
      },
    );
  }

  if (saved != null) {
    try {
      await notifier.removeFavorite(saved.eventId);
      settled(false);
    } catch (e) {
      debugPrint('[CollectionAuthorStar] Error removing star: $e');
      if (messenger != null && messenger.mounted) {
        showAppSnackOn(
          messenger,
          userFacingError(e, fallback: "Couldn't update your favorites."),
          tone: AppSnackTone.danger,
        );
      }
    }
    return;
  }

  final wantsAlerts = await askStarNotifications(
    context,
    subject: StarNotificationSubject.author,
  );
  try {
    await notifier.addFavorite(
      eventId: collectionAuthorFavoriteId(author),
      eventName: author.name,
      extraMetadata: {
        'kind': 'collection_author',
        'authorId': author.id,
        'name': author.name,
        'avatarUrl': ?author.avatarUrl,
        kFavoriteAlertChoiceKey: wantsAlerts,
      },
    );
  } catch (e) {
    debugPrint('[CollectionAuthorStar] Error adding star: $e');
    if (messenger != null && messenger.mounted) {
      showAppSnackOn(
        messenger,
        userFacingError(e, fallback: "Couldn't update your favorites."),
        tone: AppSnackTone.danger,
      );
    }
    return;
  }
  settled(true, alerts: wantsAlerts);
  if (wantsAlerts) {
    await activateEventStarNotifications(
      container: container,
      messenger: messenger,
    );
  }
}

bool _starred(WidgetRef ref, CollectionAuthor author) {
  final favorites = ref.watch(favoriteEventsProvider).valueOrNull;
  return favorites != null &&
      collectionAuthorFavorite(favorites, author) != null;
}

/// The star at the end of an author row, where the collection count was.
/// The same star as a collection card's, on a 48dp target.
class CollectionAuthorStarButton extends ConsumerWidget {
  const CollectionAuthorStarButton({super.key, required this.author});

  final CollectionAuthor author;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final starred = _starred(ref, author);
    return Semantics(
      button: true,
      label: starred ? 'Unstar ${author.name}' : 'Star ${author.name}',
      child: InkResponse(
        key: ValueKey('collection_author_star_${author.id}'),
        radius: 24,
        onTap: () => toggleCollectionAuthorStar(
          context: context,
          author: author,
          surface: 'author_list',
        ),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: ExcludeSemantics(
              child: SvgWidget(
                starred ? SvgAsset.starFilledIcon : SvgAsset.starIcon,
                semanticsLabel: 'Favorite Icon',
                height: 20.h,
                width: 20.w,
                preserveOriginalColors: starred,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The About page's one action: Subscribe stars the author (and asks about
/// notifications), Subscribed unstars. The main button until subscribed, then a
/// quiet tonal surface carrying the gold star, so the state reads at a
/// glance without a second button beside it.
class CollectionAuthorSubscribeButton extends ConsumerStatefulWidget {
  const CollectionAuthorSubscribeButton({super.key, required this.author});

  final CollectionAuthor author;

  @override
  ConsumerState<CollectionAuthorSubscribeButton> createState() =>
      _CollectionAuthorSubscribeButtonState();
}

class _CollectionAuthorSubscribeButtonState
    extends ConsumerState<CollectionAuthorSubscribeButton> {
  bool _pressed = false;

  void _press(bool down) {
    if (_pressed != down) setState(() => _pressed = down);
  }

  @override
  Widget build(BuildContext context) {
    final author = widget.author;
    final starred = _starred(ref, author);
    final colors = context.colors;
    final still = MediaQuery.disableAnimationsOf(context);
    final ink = starred ? colors.textPrimary : colors.inkOnAccent;
    return Semantics(
      button: true,
      toggled: starred,
      label: starred
          ? 'Subscribed to ${author.name}'
          : 'Subscribe to ${author.name}',
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('collection_author_subscribe'),
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _press(true),
        onTapUp: (_) => _press(false),
        onTapCancel: () => _press(false),
        onTap: () => toggleCollectionAuthorStar(
          context: context,
          author: author,
          surface: 'author_about',
        ),
        child: AnimatedScale(
          scale: _pressed ? 0.97 : 1,
          duration: still ? Duration.zero : const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: still ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minHeight: 48),
            padding: EdgeInsets.symmetric(horizontal: 18.sp, vertical: 12.sp),
            decoration: BoxDecoration(
              color: starred
                  ? colors.textPrimary.withValues(alpha: 0.07)
                  : colors.brand,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SvgWidget(
                  starred ? SvgAsset.starFilledIcon : SvgAsset.starIcon,
                  semanticsLabel: 'Favorite Icon',
                  height: 18.h,
                  width: 18.w,
                  preserveOriginalColors: starred,
                  colorFilter: starred
                      ? null
                      : ColorFilter.mode(ink, BlendMode.srcIn),
                ),
                SizedBox(width: 8.w),
                Text(
                  starred ? 'Subscribed' : 'Subscribe',
                  style: AppTypography.textSmBold.copyWith(color: ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The bell beside Subscribed: whether this author's new books and videos
/// ring. Not there before the author is starred.
class CollectionAuthorBell extends ConsumerWidget {
  const CollectionAuthorBell({super.key, required this.author});

  final CollectionAuthor author;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final star = collectionAuthorFavorite(
      ref.watch(favoriteEventsProvider).valueOrNull ?? const [],
      author,
    );
    if (star == null) return const SizedBox.shrink();
    final on = starRings(
      star,
      ref.watch(notificationPreferencesProvider).valueOrNull,
    );
    return Padding(
      padding: EdgeInsetsDirectional.only(start: 4.sp),
      child: NotifBell(
        name: author.name,
        on: on,
        onTap: () => setStarNotifications(
          container: ProviderScope.containerOf(context, listen: false),
          messenger: ScaffoldMessenger.maybeOf(context),
          favorite: star,
          enabled: !on,
          surface: 'author_about',
        ),
      ),
    );
  }
}
