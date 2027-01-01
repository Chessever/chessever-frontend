import 'dart:async';

import 'package:chessever2/providers/auth_state_provider.dart'
    show currentUserProvider;
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/email_choice_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/notification_permission_provider.dart';
import 'package:chessever2/providers/notification_preferences_provider.dart';
import 'package:chessever2/providers/pip_mode_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/screens/favorites/favorites_tab_screen.dart';
import 'package:chessever2/screens/favorites/provider/favorites_mode_provider.dart';
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/screens/onboarding/notification_permission_step.dart'
    show NotificationStepPlayer;
import 'package:chessever2/screens/settings/widgets/notification_rows.dart';
import 'package:chessever2/screens/settings/widgets/settings_primitives.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/favorite_alerts.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

typedef _SaveSetting =
    Future<void> Function(String key, Object? value, Future<void> write);

/// Single games of a rapid or blitz day are found by FIDE id alone.
bool _offersEveryGame(FavoritePlayer player) =>
    kOffersEveryGame && (player.fideId?.isNotEmpty ?? false);

Future<void> _saveWithSnack(
  BuildContext context,
  String key,
  Object? value,
  Future<void> write,
) async {
  try {
    await settingChanged(key, value, write);
  } catch (_) {
    if (context.mounted) {
      showAppSnack(
        context,
        'Could not save. Try again.',
        tone: AppSnackTone.danger,
      );
    }
  }
}

/// Settings > Notifications: the phone's own switch, a bell for each favorite
/// player, one set of choices for all starred events, the emails, and the
/// rest under More.
class NotificationSettingsBody extends ConsumerStatefulWidget {
  const NotificationSettingsBody({super.key, required this.open});

  /// Whether the section is open; closed, it reads nothing again.
  final bool open;

  @override
  ConsumerState<NotificationSettingsBody> createState() =>
      _NotificationSettingsBodyState();
}

class _NotificationSettingsBodyState
    extends ConsumerState<NotificationSettingsBody>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload();
  }

  @override
  void didUpdateWidget(NotificationSettingsBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open && !oldWidget.open) _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.open) _reload();
  }

  /// A choice is saved whole, so it must start from the account's newest.
  void _reload() {
    unawaited(ref.read(favoritePlayersProviderNew.notifier).fetchChanges());
    unawaited(ref.read(favoriteEventsProvider.notifier).fetchChanges());
  }

  Future<void> _save(String key, Object? value, Future<void> write) =>
      _saveWithSnack(context, key, value, write);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _NotificationMasterCard(save: _save),
        _FavoritePlayersBoxSection(save: _save),
        _StarredEventsSection(save: _save),
        _EmailsSection(save: _save),
        SizedBox(height: 18.h),
        _MoreSection(save: _save),
      ],
    );
  }
}

/// Sliver variant of [NotificationSettingsBody] used inside [SettingsPage]'s
/// [CustomScrollView] so expanded favorite-player rows virtualize through
/// [SliverList.builder] instead of materializing an unbounded [Column].
class NotificationSettingsSliverBody extends ConsumerStatefulWidget {
  const NotificationSettingsSliverBody({super.key, required this.open});

  final bool open;

  @override
  ConsumerState<NotificationSettingsSliverBody> createState() =>
      _NotificationSettingsSliverBodyState();
}

class _NotificationSettingsSliverBodyState
    extends ConsumerState<NotificationSettingsSliverBody>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload();
  }

  @override
  void didUpdateWidget(NotificationSettingsSliverBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open && !oldWidget.open) _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.open) _reload();
  }

  /// A choice is saved whole, so it must start from the account's newest.
  void _reload() {
    unawaited(ref.read(favoritePlayersProviderNew.notifier).fetchChanges());
    unawaited(ref.read(favoriteEventsProvider.notifier).fetchChanges());
  }

  Future<void> _save(String key, Object? value, Future<void> write) =>
      _saveWithSnack(context, key, value, write);

  @override
  Widget build(BuildContext context) {
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: _NotificationMasterCard(save: _save)),
        _FavoritePlayersSliverSection(save: _save),
        SliverToBoxAdapter(child: _StarredEventsSection(save: _save)),
        SliverToBoxAdapter(child: _EmailsSection(save: _save)),
        SliverToBoxAdapter(child: SizedBox(height: 18.h)),
        SliverToBoxAdapter(child: _MoreSection(save: _save)),
      ],
    );
  }
}

/// Applies per-card/per-row dimming without allocating a single full-column
/// offscreen [AnimatedOpacity] saveLayer across unbounded favorite lists.
class _DimmedWhenOff extends StatelessWidget {
  const _DimmedWhenOff({required this.dimmed, required this.child});

  final bool dimmed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!dimmed) return child;
    return IgnorePointer(
      child: ExcludeSemantics(child: Opacity(opacity: 0.35, child: child)),
    );
  }
}

class _NotificationMasterCard extends ConsumerWidget {
  const _NotificationMasterCard({required this.save});

  final _SaveSetting save;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The switch shows the phone's own permission; only the phone changes it.
    final phoneOn = ref.watch(
      notificationPermissionProvider.select((a) => a.valueOrNull),
    );
    return NotifCard(
      children: [
        NotifSwitchRow(
          title: phoneOn == false
              ? 'Notifications are off on this phone'
              : 'All notifications',
          note: phoneOn == false
              ? 'Turn them on to choose what you get'
              : 'On this phone',
          value: phoneOn ?? false,
          onChanged: phoneOn == null
              ? null
              : (_) => save(
                  'notifications_master',
                  null,
                  ref
                      .read(notificationPermissionProvider.notifier)
                      .handleMasterToggle(),
                ),
        ),
      ],
    );
  }
}

/// Shared data precomputed once in O(N) for favorite-player notification rows.
class _PreparedPlayers {
  const _PreparedPlayers({
    required this.favorites,
    required this.base,
    required this.alertsById,
    required this.faces,
    required this.displayNames,
    required this.folds,
  });

  final List<FavoritePlayer> favorites;
  final PlayerAlerts base;
  final Map<String, PlayerAlerts> alertsById;
  final Map<String, NotificationStepPlayer> faces;
  final Map<String, String> displayNames;
  final bool folds;

  static const int shownLimit = 5;

  static _PreparedPlayers build(
    List<FavoritePlayer> favorites,
    NotificationPreferences prefs,
  ) {
    final base = prefs.playerAlerts;
    final alertsById = <String, PlayerAlerts>{};
    final faces = <String, NotificationStepPlayer>{};
    final short = <String, int>{};

    for (final p in favorites) {
      final raw = PlayerAlerts.ownOf(p.metadata) ?? base;
      alertsById[p.id] = _offersEveryGame(p)
          ? raw
          : raw.copyWith(everyGame: false);
      final face = NotificationStepPlayer(
        name: p.playerName,
        fideId: p.fideId ?? '',
      );
      faces[p.id] = face;
      short.update(face.shortName, (n) => n + 1, ifAbsent: () => 1);
    }

    final displayNames = <String, String>{
      for (final p in favorites)
        p.id: short[faces[p.id]!.shortName] == 1
            ? faces[p.id]!.shortName
            : faces[p.id]!.fullName,
    };

    return _PreparedPlayers(
      favorites: favorites,
      base: base,
      alertsById: alertsById,
      faces: faces,
      displayNames: displayNames,
      folds: favorites.length > shownLimit + 1,
    );
  }
}

mixin _FavoritePlayersHelpers<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  String? _open;
  bool _allPlayers = false;

  _SaveSetting get save;

  void _toggle(String id) => setState(() => _open = _open == id ? null : id);

  Widget _heading(String? note) => NotifHeading(
    mark: SvgWidget(
      SvgAsset.favouriteRedIcon,
      height: 19.sp,
      width: 19.sp,
      preserveOriginalColors: true,
    ),
    title: 'Favorite players',
    note: note,
  );

  void _go(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  Widget _buildEmptyOrOffCard(
    List<FavoritePlayer>? favorites,
    NotificationPreferences? prefs,
  ) {
    if (favorites == null || prefs == null) return _heading(null);
    if (favorites.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading('You have no favorites yet.'),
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
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('Game alerts are off for all your players.'),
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
              onChanged: (on) => save(
                'favorite_player_news_alerts',
                on,
                _newsForAll(on, favorites),
              ),
            ),
            NotifTextButton(
              label: 'Turn on',
              onTap: () => save(
                'favorite_player_alerts',
                true,
                ref
                    .read(notificationPreferencesProvider.notifier)
                    .setFavoritePlayerAlerts(true),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPlayerRow(FavoritePlayer player, _PreparedPlayers prepared) {
    final face = prepared.faces[player.id]!;
    final name = prepared.displayNames[player.id]!;
    final alerts = prepared.alertsById[player.id]!;
    final base = prepared.base;
    final offersEvery = _offersEveryGame(player);
    final rings = player.metadata[kFavoriteAlertChoiceKey] != false;
    final on = rings && !alerts.isQuiet;
    final notifier = ref.read(favoritePlayersProviderNew.notifier);

    // A choice the account already makes is not stored again, so the player
    // keeps following it. Choosing anything turns the bell on.
    void choose(PlayerAlerts next) => save(
      'player_alerts',
      null,
      notifier.updateMetadata(player.id, {
        kFavoriteAlertsKey: next.sameAs(base, everyGame: offersEvery)
            ? null
            : next.toJson(),
        kFavoriteAlertChoiceKey: true,
      }),
    );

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
        save(
          'player_bell',
          !rings,
          notifier.updateMetadata(player.id, {kFavoriteAlertChoiceKey: !rings}),
        );
      },
      // Only compute `others` and allocate NotifChoices for the single open row.
      choicesBuilder: (_) {
        final others =
            on &&
            prepared.favorites.any(
              (o) => !prepared.alertsById[o.id]!.sameAs(
                alerts,
                everyGame: _offersEveryGame(o) && offersEvery,
              ),
            );
        return NotifChoices(
          groups: playerAlertGroups(
            alerts,
            name: name,
            offersEveryGame: offersEvery,
            onChoose: choose,
          ),
          footer: others
              ? NotifTextButton(
                  label: 'Use for all players',
                  onTap: () => _useForAll(
                    offersEvery
                        ? alerts
                        : alerts.copyWith(everyGame: base.everyGame),
                    everyGame: offersEvery,
                  ),
                )
              : null,
        );
      },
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

    return save('player_alerts_for_all', null, write());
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
}

class _FavoritePlayersBoxSection extends ConsumerStatefulWidget {
  const _FavoritePlayersBoxSection({required this.save});

  final _SaveSetting save;

  @override
  ConsumerState<_FavoritePlayersBoxSection> createState() =>
      _FavoritePlayersBoxSectionState();
}

class _FavoritePlayersBoxSectionState
    extends ConsumerState<_FavoritePlayersBoxSection>
    with _FavoritePlayersHelpers<_FavoritePlayersBoxSection> {
  @override
  _SaveSetting get save => widget.save;

  @override
  Widget build(BuildContext context) {
    final dimmed = ref.watch(
      notificationPermissionProvider.select((a) => a.valueOrNull == false),
    );
    final prefs = ref.watch(
      notificationPreferencesProvider.select((a) => a.valueOrNull),
    );
    final favorites = ref.watch(
      favoritePlayersProviderNew.select((a) => a.valueOrNull),
    );

    if (favorites == null ||
        prefs == null ||
        favorites.isEmpty ||
        !prefs.favoritePlayerAlerts) {
      return _DimmedWhenOff(
        dimmed: dimmed,
        child: _buildEmptyOrOffCard(favorites, prefs),
      );
    }

    final prepared = _PreparedPlayers.build(favorites, prefs);
    final visible = prepared.folds && !_allPlayers
        ? favorites.take(_PreparedPlayers.shownLimit)
        : favorites;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DimmedWhenOff(
          dimmed: dimmed,
          child: _heading('Tap a player to customize.'),
        ),
        NotifCard(
          children: [
            for (final p in visible)
              _DimmedWhenOff(
                dimmed: dimmed,
                child: _buildPlayerRow(p, prepared),
              ),
            if (prepared.folds)
              _DimmedWhenOff(
                dimmed: dimmed,
                child: NotifTextButton(
                  label: _allPlayers
                      ? 'Show fewer'
                      : 'Show all ${favorites.length}',
                  onTap: () => setState(() => _allPlayers = !_allPlayers),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _FavoritePlayersSliverSection extends ConsumerStatefulWidget {
  const _FavoritePlayersSliverSection({required this.save});

  final _SaveSetting save;

  @override
  ConsumerState<_FavoritePlayersSliverSection> createState() =>
      _FavoritePlayersSliverSectionState();
}

class _FavoritePlayersSliverSectionState
    extends ConsumerState<_FavoritePlayersSliverSection>
    with _FavoritePlayersHelpers<_FavoritePlayersSliverSection> {
  @override
  _SaveSetting get save => widget.save;

  @override
  Widget build(BuildContext context) {
    final dimmed = ref.watch(
      notificationPermissionProvider.select((a) => a.valueOrNull == false),
    );
    final prefs = ref.watch(
      notificationPreferencesProvider.select((a) => a.valueOrNull),
    );
    final favorites = ref.watch(
      favoritePlayersProviderNew.select((a) => a.valueOrNull),
    );

    if (favorites == null ||
        prefs == null ||
        favorites.isEmpty ||
        !prefs.favoritePlayerAlerts) {
      return SliverToBoxAdapter(
        child: _DimmedWhenOff(
          dimmed: dimmed,
          child: _buildEmptyOrOffCard(favorites, prefs),
        ),
      );
    }

    final prepared = _PreparedPlayers.build(favorites, prefs);
    final visibleCount = prepared.folds && !_allPlayers
        ? _PreparedPlayers.shownLimit
        : favorites.length;
    final totalItems = visibleCount + (prepared.folds ? 1 : 0);

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: _DimmedWhenOff(
            dimmed: dimmed,
            child: _heading('Tap a player to customize.'),
          ),
        ),
        SliverList.builder(
          itemCount: totalItems,
          itemBuilder: (context, index) {
            final isFirst = index == 0;
            final isLast = index == totalItems - 1;
            final Widget row;
            if (prepared.folds && index == visibleCount) {
              row = NotifTextButton(
                label: _allPlayers
                    ? 'Show fewer'
                    : 'Show all ${favorites.length}',
                onTap: () => setState(() => _allPlayers = !_allPlayers),
              );
            } else {
              row = _buildPlayerRow(favorites[index], prepared);
            }
            return _DimmedWhenOff(
              dimmed: dimmed,
              child: NotifCardSliverItem(
                isFirst: isFirst,
                isLast: isLast,
                child: row,
              ),
            );
          },
        ),
      ],
    );
  }
}

class _StarredEventsSection extends ConsumerWidget {
  const _StarredEventsSection({required this.save});

  final _SaveSetting save;

  /// Off is kept with the choices, because the account's older switch also
  /// silences collections, authors and Smart Events. Until the account can
  /// keep choices that switch is all there is.
  Future<void> _eventsOnOff(
    ProviderContainer container,
    bool on,
    NotificationPreferences prefs,
  ) async {
    if (prefs.eventChoices) {
      final alerts = prefs.eventAlerts;
      await setStarredEventAlerts(
        container,
        !on
            ? const EventAlerts(start: false, result: false)
            : alerts.isQuiet
            ? const EventAlerts()
            : alerts,
      );
    }
    if (!prefs.eventChoices || on && !prefs.favoriteEventAlerts) {
      await container
          .read(notificationPreferencesProvider.notifier)
          .setFavoriteEventAlerts(on);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dimmed = ref.watch(
      notificationPermissionProvider.select((a) => a.valueOrNull == false),
    );
    final prefs = ref.watch(
      notificationPreferencesProvider.select((a) => a.valueOrNull),
    );
    final heading = NotifHeading(
      mark: SvgWidget(
        SvgAsset.starFilledIcon,
        height: 20.sp,
        width: 20.sp,
        preserveOriginalColors: true,
      ),
      title: 'Starred events',
    );
    if (prefs == null) {
      return _DimmedWhenOff(dimmed: dimmed, child: heading);
    }
    final alerts = prefs.eventAlerts;
    final on = prefs.favoriteEventAlerts && !alerts.isQuiet;
    final container = ProviderScope.containerOf(context, listen: false);
    return _DimmedWhenOff(
      dimmed: dimmed,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading,
          NotifCard(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NotifSwitchRow(
                    title: 'Notify me',
                    note: prefs.eventChoices
                        ? 'For every event you star'
                        : 'Start and result of every event you star',
                    value: on,
                    onChanged: (nextOn) => save(
                      'favorite_event_alerts',
                      nextOn,
                      _eventsOnOff(container, nextOn, prefs),
                    ),
                  ),
                  AnimatedSize(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: on && prefs.eventChoices
                        ? NotifChoices(
                            groups: eventAlertGroups(
                              alerts,
                              title: 'Send me',
                              onChoose: (next) => save(
                                'event_alerts',
                                null,
                                setStarredEventAlerts(container, next),
                              ),
                            ),
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmailsSection extends ConsumerWidget {
  const _EmailsSection({required this.save});

  final _SaveSetting save;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final topics = ref.watch(emailTopicsProvider.select((a) => a.valueOrNull));
    if (topics == null) return const SizedBox.shrink();
    final notifier = ref.read(emailTopicsProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
              title: 'Sunday recap',
              note: 'How your favorite players did each week',
              value: topics.weekly,
              onChanged: (on) =>
                  save('email_weekly', on, notifier.set(weekly: on)),
            ),
            NotifSwitchRow(
              title: 'ChessEver updates',
              note: 'Big events, new features, and Premium perks',
              value: topics.news,
              onChanged: (on) => save('email_news', on, notifier.set(news: on)),
            ),
          ],
        ),
      ],
    );
  }
}

class _MoreSection extends StatefulWidget {
  const _MoreSection({required this.save});

  final _SaveSetting save;

  @override
  State<_MoreSection> createState() => _MoreSectionState();
}

class _MoreSectionState extends State<_MoreSection> {
  bool _more = false;

  @override
  Widget build(BuildContext context) {
    return NotifCard(
      children: [
        NotifFoldRow(
          title: 'More',
          open: _more,
          onTap: () => setState(() => _more = !_more),
          child: _MoreRows(save: widget.save),
        ),
      ],
    );
  }
}

class _MoreRows extends ConsumerWidget {
  const _MoreRows({required this.save});

  final _SaveSetting save;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs =
        ref.watch(
          notificationPreferencesProvider.select((a) => a.valueOrNull),
        ) ??
        NotificationPreferences.defaults;
    final settings = ref.read(notificationPreferencesProvider.notifier);
    final phoneOn = ref.watch(
      notificationPermissionProvider.select((a) => a.valueOrNull),
    );
    final pipMode = ref.watch(
      boardSettingsProviderNew.select((a) => a.valueOrNull?.pipMode),
    );
    // Kept in the account: without one there is nowhere to save them.
    final hasAccount = ref.watch(
      currentUserProvider.select((user) => user != null),
    );
    Widget alert(
      String key,
      String title,
      String note,
      bool value,
      Future<void> Function(bool) set, {
      bool always = false,
    }) {
      final off = !hasAccount || phoneOn == false && !always;
      return _DimmedWhenOff(
        dimmed: off,
        child: NotifSwitchRow(
          title: title,
          note: note,
          value: value,
          onChanged: off ? null : (on) => save(key, on, set(on)),
        ),
      );
    }

    return NotifRows(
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
        if (pipMode != null)
          NotifSwitchRow(
            title: 'Picture in picture',
            note: 'A small live board over other apps',
            value: pipMode == PipMode.live,
            onChanged: (on) {
              final mode = on ? PipMode.live : PipMode.off;
              save(
                'pip_mode',
                mode,
                ref.read(boardSettingsProviderNew.notifier).setPipMode(mode),
              );
            },
          ),
      ],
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
