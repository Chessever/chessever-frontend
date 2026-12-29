import 'dart:async';

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/email_choice_provider.dart';
import 'package:chessever2/providers/event_mute_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/notification_permission_provider.dart';
import 'package:chessever2/providers/notification_preferences_provider.dart';
import 'package:chessever2/providers/pip_mode_provider.dart';
import 'package:chessever2/providers/starred_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/screens/calendar/calendar_screen.dart';
import 'package:chessever2/screens/favorites/favorites_tab_screen.dart';
import 'package:chessever2/screens/favorites/provider/favorites_mode_provider.dart';
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/screens/onboarding/notification_permission_step.dart'
    show NotificationStepPlayer;
import 'package:chessever2/screens/settings/widgets/notification_rows.dart';
import 'package:chessever2/screens/settings/widgets/settings_primitives.dart';
import 'package:chessever2/services/in_app_messaging/surface.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/favorite_alerts.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Who and what may notify the reader: a bell for each favorite player and
/// each starred event, the emails, and the rest under More.
class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage>
    with WidgetsBindingObserver {
  static const _shown = 5;

  /// The row whose choices are open: a favorite's or a star's id.
  String? _open;
  bool _allPlayers = false;
  bool _allEvents = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  /// A choice is saved whole, so it must start from the account's newest.
  void _reload() {
    unawaited(ref.read(favoritePlayersProviderNew.notifier).fetchChanges());
    unawaited(ref.read(favoriteEventsProvider.notifier).fetchChanges());
  }

  void _toggle(String id) => setState(() => _open = _open == id ? null : id);

  Future<void> _save(String key, Object? value, Future<void> write) async {
    try {
      await settingChanged(key, value, write);
    } catch (_) {
      if (mounted) {
        showAppSnack(
          context,
          'Could not save. Try again.',
          tone: AppSnackTone.danger,
        );
      }
    }
  }

  Future<void> _phoneSwitch() => _save(
    'notifications_master',
    null,
    ref.read(notificationPermissionProvider.notifier).handleMasterToggle(),
  );

  @override
  Widget build(BuildContext context) {
    inAppMessageRoutes.identify(context, 'settings');
    final colors = context.colors;
    // The switch shows the phone's own permission; only the phone changes it.
    final phoneOn = ref.watch(notificationPermissionProvider).valueOrNull;
    final emails = ref.watch(emailTopicsProvider).valueOrNull;
    final side = ResponsiveHelper.adaptive(phone: 16.sp, tablet: 32.sp);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leadingWidth:
            SearchHeaderMetrics.leadingInset + SearchHeaderMetrics.backTarget,
        leading: const Align(
          alignment: AlignmentDirectional.centerEnd,
          child: PageBackButton(),
        ),
        title: Text(
          'Notifications',
          style: AppTypography.textLgMedium.copyWith(
            color: colors.textPrimary,
            fontSize: 20.f,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: colors.background,
        foregroundColor: colors.textPrimary,
        centerTitle: false,
        actions: [
          // A tablet's switch is taller than the toolbar: smaller, not squashed.
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: NotifSwitch(
                value: phoneOn ?? false,
                label: 'All notifications',
                onChanged: phoneOn == null ? null : (_) => _phoneSwitch(),
              ),
            ),
          ),
          SizedBox(width: side + 2.sp),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: ResponsiveHelper.contentMaxWidth,
          ),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              side,
              0,
              side,
              28.sp + MediaQuery.viewPaddingOf(context).bottom,
            ),
            children: [
              if (phoneOn == false) ...[
                SizedBox(height: 12.sp),
                NotifCard(
                  children: [
                    NotifLinkRow(
                      title: 'Notifications are off on this phone',
                      note: 'Turn them on to choose what you get',
                      onTap: _phoneSwitch,
                    ),
                  ],
                ),
              ],
              // Out of reach while the phone lets nothing through.
              IgnorePointer(
                ignoring: phoneOn == false,
                child: ExcludeSemantics(
                  excluding: phoneOn == false,
                  child: AnimatedOpacity(
                    opacity: phoneOn == false ? .35 : 1,
                    duration: const Duration(milliseconds: 200),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [..._players(), ..._events()],
                    ),
                  ),
                ),
              ),
              if (emails != null) ..._emails(emails),
              SizedBox(height: 16.sp),
              NotifCard(
                children: [
                  NotifLinkRow(title: 'More', onTap: () => _showMore(context)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Favorite players
  // ---------------------------------------------------------------------------

  List<Widget> _players() {
    final prefs = ref.watch(notificationPreferencesProvider).valueOrNull;
    final favorites = ref.watch(favoritePlayersProviderNew).valueOrNull;
    Widget heading(String? note) => NotifHeading(
      mark: SvgWidget(
        SvgAsset.favouriteRedIcon,
        height: 19.sp,
        width: 19.sp,
        preserveOriginalColors: true,
      ),
      title: 'Favorite players',
      note: note,
    );
    if (favorites == null || prefs == null) return [heading(null)];
    if (favorites.isEmpty) {
      return [
        heading('You have no favorites yet.'),
        NotifCard(
          children: [
            NotifLinkRow(
              add: true,
              title: 'Add a player',
              note: 'We tell you when they play',
              onTap: () => _go(
                const FavoritesTabScreen(
                  initialMode: FavoritesScreenMode.players,
                ),
              ),
            ),
          ],
        ),
      ];
    }
    if (!prefs.favoritePlayerAlerts) {
      return [
        heading('Game alerts are off for all your players.'),
        NotifCard(
          children: [
            // News goes by its own switch, not by the one for games.
            NotifSwitchRow(
              title: 'News',
              note: 'Articles about your players',
              value: favorites.any(
                (p) =>
                    p.metadata[kFavoriteAlertChoiceKey] != false &&
                    (PlayerAlerts.ownOf(p.metadata) ?? prefs.playerAlerts).news,
              ),
              onChanged: (on) => _save(
                'favorite_player_news_alerts',
                on,
                _newsForAll(on, favorites),
              ),
            ),
            NotifTextButton(
              label: 'Turn on',
              onTap: () => _save(
                'favorite_player_alerts',
                true,
                ref
                    .read(notificationPreferencesProvider.notifier)
                    .setFavoritePlayerAlerts(true),
              ),
            ),
          ],
        ),
      ];
    }

    final base = prefs.playerAlerts;
    PlayerAlerts alertsOf(FavoritePlayer p) {
      final alerts = PlayerAlerts.ownOf(p.metadata) ?? base;
      return _offersEveryGame(p) ? alerts : alerts.copyWith(everyGame: false);
    }

    final faces = {
      for (final p in favorites)
        p.id: NotificationStepPlayer(
          name: p.playerName,
          fideId: p.fideId ?? '',
        ),
    };
    final short = <String, int>{};
    for (final face in faces.values) {
      short.update(face.shortName, (n) => n + 1, ifAbsent: () => 1);
    }
    final folds = favorites.length > _shown + 1;
    return [
      heading('Tap a player to customize.'),
      NotifCard(
        children: [
          for (final p
              in folds && !_allPlayers ? favorites.take(_shown) : favorites)
            _playerRow(
              p,
              faces[p.id]!,
              // Two favorites called Muzychuk need their first names.
              short[faces[p.id]!.shortName] == 1
                  ? faces[p.id]!.shortName
                  : faces[p.id]!.fullName,
              alertsOf(p),
              base,
              others: favorites.any(
                (o) => !alertsOf(o).sameAs(
                  alertsOf(p),
                  everyGame: _offersEveryGame(o) && _offersEveryGame(p),
                ),
              ),
            ),
          if (folds)
            NotifTextButton(
              label: _allPlayers
                  ? 'Show fewer'
                  : 'Show all ${favorites.length}',
              onTap: () => setState(() => _allPlayers = !_allPlayers),
            ),
        ],
      ),
    ];
  }

  /// Single games of a rapid or blitz day are found by FIDE id alone.
  bool _offersEveryGame(FavoritePlayer player) =>
      kOffersEveryGame && (player.fideId?.isNotEmpty ?? false);

  Widget _playerRow(
    FavoritePlayer player,
    NotificationStepPlayer face,
    String name,
    PlayerAlerts alerts,
    PlayerAlerts base, {
    required bool others,
  }) {
    final rings = player.metadata[kFavoriteAlertChoiceKey] != false;
    final on = rings && !alerts.isQuiet;
    final notifier = ref.read(favoritePlayersProviderNew.notifier);

    // A choice the account already makes is not stored again, so the player
    // keeps following it. Choosing anything turns the bell on.
    void choose(PlayerAlerts next) => _save(
      'player_alerts',
      null,
      notifier.updateMetadata(player.id, {
        kFavoriteAlertsKey:
            next.sameAs(base, everyGame: _offersEveryGame(player))
            ? null
            : next.toJson(),
        kFavoriteAlertChoiceKey: true,
      }),
    );
    NotifChoice choice(String label, bool on, PlayerAlerts next) =>
        (label: label, on: on, onTap: () => choose(next));

    return NotifBellRow(
      key: ValueKey(player.id),
      face: _PlayerFace(face),
      name: name,
      summary: on ? alerts.summary : 'Off',
      on: on,
      loud: alerts.everyGame,
      open: _open == player.id,
      onOpen: () => _toggle(player.id),
      onBell: () {
        if (alerts.isQuiet) {
          return choose(base.isQuiet ? const PlayerAlerts() : base);
        }
        _save(
          'player_bell',
          !rings,
          notifier.updateMetadata(player.id, {kFavoriteAlertChoiceKey: !rings}),
        );
      },
      choices: NotifChoices(
        groups: [
          (
            title: 'Tell me when $name plays',
            rows: [
              [
                choice(
                  'Classical',
                  alerts.classical,
                  alerts.copyWith(classical: !alerts.classical),
                ),
                choice(
                  'Rapid',
                  alerts.rapid,
                  alerts.copyWith(rapid: !alerts.rapid),
                ),
                choice(
                  'Blitz',
                  alerts.blitz,
                  alerts.copyWith(blitz: !alerts.blitz),
                ),
              ],
            ],
          ),
          (
            title: 'Also send me',
            rows: [
              [
                choice(
                  'Result',
                  alerts.result,
                  alerts.copyWith(result: !alerts.result),
                ),
                choice(
                  'News',
                  alerts.news,
                  alerts.copyWith(news: !alerts.news),
                ),
              ],
              [
                if (_offersEveryGame(player))
                  choice(
                    'Every game',
                    alerts.everyGame,
                    alerts.copyWith(everyGame: !alerts.everyGame),
                  ),
                choice(
                  'Reminder',
                  alerts.reminder > 0,
                  alerts.copyWith(
                    reminder: alerts.reminder > 0 ? 0 : kDefaultReminderMinutes,
                  ),
                ),
              ],
            ],
          ),
          if (alerts.reminder > 0)
            (
              title: 'Remind me before it starts',
              rows: [
                [
                  for (final minutes in kReminderMinutes)
                    choice(
                      '$minutes min',
                      alerts.reminder == minutes,
                      alerts.copyWith(reminder: minutes),
                    ),
                ],
              ],
            ),
        ],
        footer: on && others
            ? NotifTextButton(
                label: 'Use for all players',
                onTap: () => _useForAll(
                  _offersEveryGame(player)
                      ? alerts
                      : alerts.copyWith(everyGame: base.everyGame),
                  everyGame: _offersEveryGame(player),
                ),
              )
            : null,
      ),
    );
  }

  Future<void> _useForAll(PlayerAlerts alerts, {required bool everyGame}) {
    final settings = ref.read(notificationPreferencesProvider.notifier);
    final notifier = ref.read(favoritePlayersProviderNew.notifier);
    final favorites = ref.read(favoritePlayersProviderNew).valueOrNull ?? [];
    // The account first: a player's own choice is only cleared for one that
    // was saved.
    Future<void> write() async {
      await settings.setPlayerAlerts(alerts);
      await Future.wait([
        for (final p in favorites)
          if (PlayerAlerts.ownOf(p.metadata) case final own?)
            notifier.updateMetadata(p.id, {
              kFavoriteAlertsKey: alerts
                  .ownAfterUseForAll(
                    own,
                    everyGame: everyGame || !_offersEveryGame(p),
                  )
                  ?.toJson(),
            }),
      ]);
    }

    return _save('player_alerts_for_all', null, write());
  }

  /// The account's news switch, and the players with a choice of their own.
  Future<void> _newsForAll(bool on, List<FavoritePlayer> favorites) async {
    final notifier = ref.read(favoritePlayersProviderNew.notifier);
    await ref
        .read(notificationPreferencesProvider.notifier)
        .setFavoritePlayerNewsAlerts(on);
    // With every bell off no news could come: this yes rings them again.
    final ring =
        on &&
        favorites.every((p) => p.metadata[kFavoriteAlertChoiceKey] == false);
    await Future.wait([
      for (final p in favorites)
        if (<String, dynamic>{
              if (ring) kFavoriteAlertChoiceKey: true,
              if (PlayerAlerts.ownOf(p.metadata) case final own?
                  when own.news != on)
                kFavoriteAlertsKey: own.copyWith(news: on).toJson(),
            }
            case final patch when patch.isNotEmpty)
          notifier.updateMetadata(p.id, patch),
    ]);
  }

  // ---------------------------------------------------------------------------
  // Starred events
  // ---------------------------------------------------------------------------

  List<Widget> _events() {
    final prefs = ref.watch(notificationPreferencesProvider).valueOrNull;
    final order = ref.watch(starredEventOrderProvider).valueOrNull;
    final stars = {
      for (final star
          in ref.watch(favoriteEventsProvider).valueOrNull ??
              const <FavoriteEvent>[])
        star.eventId: star,
    };
    Widget heading(String? note) => NotifHeading(
      mark: SvgWidget(
        SvgAsset.starFilledIcon,
        height: 20.sp,
        width: 20.sp,
        preserveOriginalColors: true,
      ),
      title: 'Starred events',
      note: note,
    );
    if (order == null || prefs == null) return [heading(null)];
    final upcoming = [for (final id in order.ids) ?stars[id]];
    final events = [...upcoming, ...stars.values.where(isBellOnlyStar)];
    if (events.isEmpty) {
      return [
        heading('You have no starred events coming up.'),
        NotifCard(
          children: [
            NotifLinkRow(
              add: true,
              title: 'Star an event',
              note: 'We tell you the start and result',
              onTap: () => _go(const CalendarScreen()),
            ),
          ],
        ),
      ];
    }
    if (!prefs.favoriteEventAlerts) {
      return [
        heading('Alerts are off for all your events.'),
        NotifCard(
          children: [
            NotifTextButton(
              label: 'Turn on',
              onTap: () => _save(
                'favorite_event_alerts',
                true,
                ref
                    .read(notificationPreferencesProvider.notifier)
                    .setFavoriteEventAlerts(true),
              ),
            ),
          ],
        ),
      ];
    }
    final folds = events.length > _shown + 1;
    return [
      heading(upcoming.isEmpty ? null : 'Tap an event to customize.'),
      NotifCard(
        children: [
          for (final event
              in folds && !_allEvents ? events.take(_shown) : events)
            _eventRow(event, prefs, muted: order.muted.contains(event.eventId)),
          if (folds)
            NotifTextButton(
              label: _allEvents ? 'Show fewer' : 'Show all ${events.length}',
              onTap: () => setState(() => _allEvents = !_allEvents),
            ),
        ],
      ),
    ];
  }

  Widget _eventRow(
    FavoriteEvent event,
    NotificationPreferences prefs, {
    required bool muted,
  }) {
    final noChoices = isBellOnlyStar(event);
    final bellOnly = noChoices || kBellOnlyEvents.contains(event.eventId);
    final own = bellOnly ? null : EventAlerts.ownOf(event.metadata);
    final alerts = own ?? (bellOnly ? const EventAlerts() : prefs.eventAlerts);
    final rings =
        starNotificationsEnabled(event) &&
        !muted &&
        (own != null ||
            bellOnly ||
            prefs.eventSpeedOn(event.metadata['timeControl'] as String?));
    final on = rings && !alerts.isQuiet;

    // The page may be gone before the first of the two is saved.
    final container = ProviderScope.containerOf(context, listen: false);
    Future<void> write(Map<String, dynamic> patch) async {
      await container
          .read(favoriteEventsProvider.notifier)
          .updateMetadata(event.eventId, patch);
      if (muted && patch[kFavoriteAlertChoiceKey] == true) {
        await unmuteEvent(container, event.eventId);
        container.invalidate(starredEventOrderProvider);
      }
    }

    void choose(EventAlerts next) => _save(
      'event_alerts',
      null,
      write({
        if (!bellOnly) kFavoriteAlertsKey: next.toJson(),
        kFavoriteAlertChoiceKey: true,
      }),
    );
    NotifChoice choice(String label, bool on, EventAlerts next) =>
        (label: label, on: on, onTap: () => choose(next));

    return NotifBellRow(
      key: ValueKey(event.id),
      face: _EventFace(event.eventId),
      name: event.eventName,
      summary: on ? alerts.summary : 'Off',
      on: on,
      loud: false,
      open: _open == event.id,
      onOpen: () => _toggle(event.id),
      onBell: () => on
          ? _save('event_bell', false, write({kFavoriteAlertChoiceKey: false}))
          : choose(alerts.isQuiet ? const EventAlerts() : alerts),
      choices: noChoices
          ? null
          : NotifChoices(
              groups: [
                if (bellOnly)
                  (
                    title:
                        'One start and one result a day. '
                        'The bell turns them on or off.',
                    rows: const [],
                  )
                else
                  (
                    title: 'Send me',
                    rows: [
                      [
                        choice(
                          'Start',
                          alerts.start,
                          alerts.copyWith(start: !alerts.start),
                        ),
                        choice(
                          'Result',
                          alerts.result,
                          alerts.copyWith(result: !alerts.result),
                        ),
                        choice(
                          'Reminder',
                          alerts.reminder > 0,
                          alerts.copyWith(
                            reminder: alerts.reminder > 0
                                ? 0
                                : kDefaultReminderMinutes,
                          ),
                        ),
                      ],
                    ],
                  ),
                if (!bellOnly && alerts.reminder > 0)
                  (
                    title: 'Remind me before it starts',
                    rows: [
                      [
                        for (final minutes in kReminderMinutes)
                          choice(
                            '$minutes min',
                            alerts.reminder == minutes,
                            alerts.copyWith(reminder: minutes),
                          ),
                      ],
                    ],
                  ),
              ],
            ),
    );
  }

  // ---------------------------------------------------------------------------
  // Emails and the rest
  // ---------------------------------------------------------------------------

  List<Widget> _emails(EmailTopics topics) {
    final notifier = ref.read(emailTopicsProvider.notifier);
    return [
      NotifHeading(
        mark: Icon(
          Icons.mail_outline_rounded,
          size: 21.ic,
          color: context.colors.accentText,
        ),
        title: 'Emails',
      ),
      NotifCard(
        children: [
          NotifSwitchRow(
            title: 'Your favorites’ week',
            note: 'Every Sunday: how they did',
            value: topics.weekly,
            onChanged: (on) =>
                _save('email_weekly', on, notifier.set(weekly: on)),
          ),
          NotifSwitchRow(
            title: 'News and offers',
            note: 'Big events, new features, Premium',
            value: topics.news,
            onChanged: (on) => _save('email_news', on, notifier.set(news: on)),
          ),
        ],
      ),
    ];
  }

  void _go(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  Future<void> _showMore(BuildContext context) =>
      showGlassModalBottomSheet<void>(
        context: context,
        constraints: ResponsiveHelper.bottomSheetConstraints,
        builder: (_) => _MoreSheet(save: _save),
      );
}

class _MoreSheet extends ConsumerWidget {
  const _MoreSheet({required this.save});

  final Future<void> Function(String key, Object? value, Future<void> write)
  save;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final prefs =
        ref.watch(notificationPreferencesProvider).valueOrNull ??
        NotificationPreferences.defaults;
    final settings = ref.read(notificationPreferencesProvider.notifier);
    final phoneOn = ref.watch(notificationPermissionProvider).valueOrNull;
    final board = ref.watch(boardSettingsProviderNew).valueOrNull;
    NotifSwitchRow alert(
      String key,
      String title,
      String note,
      bool value,
      Future<void> Function(bool) set, {
      bool always = false,
    }) => NotifSwitchRow(
      title: title,
      note: note,
      value: value,
      onChanged: phoneOn == false && !always
          ? null
          : (on) => save(key, on, set(on)),
    );
    return GlassSheet(
      radius: 26,
      tone: colors.background,
      padding: EdgeInsets.fromLTRB(
        16.sp,
        18.sp,
        16.sp,
        20.sp + MediaQuery.viewPaddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              SizedBox(width: 4.sp),
              Expanded(
                child: Text(
                  'More',
                  style: AppTypography.textLgBold.copyWith(
                    color: colors.textPrimary,
                    fontSize: 21.f,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(
                  Icons.close_rounded,
                  size: 22.ic,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ),
          SizedBox(height: 10.sp),
          Flexible(
            child: SingleChildScrollView(
              child: NotifCard(
                children: [
                  alert(
                    'call_to_action_alerts',
                    'Chess World',
                    'Big events and highlights',
                    prefs.callToActionAlerts,
                    settings.setCallToActionAlerts,
                  ),
                  alert(
                    'book_update_alerts',
                    'Library',
                    'New games in your folders',
                    prefs.bookUpdateAlerts,
                    settings.setBookUpdateAlerts,
                  ),
                  alert(
                    'repertoire_alerts',
                    'Repertoire',
                    'New games in your openings',
                    prefs.repertoireAlerts,
                    settings.setRepertoireAlerts,
                    // Counts for every device of the account, so it can be
                    // changed where this phone lets nothing through.
                    always: true,
                  ),
                  if (board != null)
                    NotifSwitchRow(
                      title: 'Picture in picture',
                      note: 'A small live board over other apps',
                      value: board.pipMode == PipMode.live,
                      onChanged: (on) {
                        final mode = on ? PipMode.live : PipMode.off;
                        save(
                          'pip_mode',
                          mode,
                          ref
                              .read(boardSettingsProviderNew.notifier)
                              .setPipMode(mode),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerFace extends ConsumerWidget {
  const _PlayerFace(this.player);

  final NotificationStepPlayer player;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ExcludeSemantics(
    // The initials fit the face, not the reader's text size.
    child: MediaQuery.withNoTextScaling(
      child: PlayerInitialsAvatarCompact(
        photoUrl: ref
            .watch(playerPhotoProvider(int.tryParse(player.fideId)))
            .valueOrNull,
        initials: player.initials,
        size: 40.sp,
        borderRadius: 20.sp,
      ),
    ),
  );
}

class _EventFace extends StatelessWidget {
  const _EventFace(this.eventId);

  final String eventId;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    backgroundColor: context.isLightTheme
        ? context.colors.surfaceElevated
        : context.colors.surfaceRecessed,
    child: Icon(
      eventId.startsWith('collection_author:')
          ? Icons.person_outline_rounded
          : Icons.emoji_events_outlined,
      size: 21.ic,
      color: context.colors.textPrimary,
    ),
  );
}
