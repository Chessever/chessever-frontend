/// What one favorite player or one starred event tells its reader.
///
/// A row's own choice is stored whole in its `metadata` under
/// [kFavoriteAlertsKey]; without one the account's choice holds. The server
/// reads both the same way (`public.favorite_alert_wanted`). Whether the bell
/// rings at all is the older `starAlertsOptIn`, which every build knows.
library;

const kFavoriteAlertsKey = 'alerts';

/// Whether "Every game" is offered. Only while the live `onesignal-dispatch`
/// knows `every_game_only`: an older one sends such a game to every fan.
const kOffersEveryGame = true;

/// Events with alerts of their own in the database (`day_alert_events`): one
/// start and one result a day. They follow the bell, not an event's choices.
const kBellOnlyEvents = {'fide_world_rapid_blitz_championships_2026'};

/// The reminders a reader can pick, in minutes. 0 is no reminder.
const kReminderMinutes = <int>[5, 10, 30];
const kDefaultReminderMinutes = 10;

int _reminder(Object? value) =>
    value is num && kReminderMinutes.contains(value.toInt())
    ? value.toInt()
    : 0;

Map<Object?, Object?>? _own(Map<String, dynamic> metadata) {
  final own = metadata[kFavoriteAlertsKey];
  return own is Map ? own : null;
}

String _sentence(List<String> parts) {
  final text = parts.join(', ');
  return text.isEmpty ? '' : text[0].toUpperCase() + text.substring(1);
}

class PlayerAlerts {
  const PlayerAlerts({
    this.classical = true,
    this.rapid = true,
    this.blitz = true,
    this.result = true,
    this.news = true,
    this.everyGame = false,
    this.reminder = 0,
  });

  /// The player's own choice; null while the account's holds.
  static PlayerAlerts? ownOf(Map<String, dynamic> metadata) {
    final own = _own(metadata);
    if (own == null) return null;
    bool on(String key, {bool otherwise = true}) =>
        own[key] is bool ? own[key]! as bool : otherwise;
    return PlayerAlerts(
      classical: on('classical'),
      rapid: on('rapid'),
      blitz: on('blitz'),
      result: on('result'),
      news: on('news'),
      everyGame: on('every_game', otherwise: false),
      reminder: _reminder(own['reminder']),
    );
  }

  final bool classical;
  final bool rapid;
  final bool blitz;
  final bool result;
  final bool news;

  /// The start and result of each game, also in rapid and blitz, where one
  /// start and one score a day is the rule.
  final bool everyGame;
  final int reminder;

  /// Nothing left to send: no kind of game and no news.
  bool get isQuiet => !classical && !rapid && !blitz && !news;

  Map<String, Object> toJson() => {
    'classical': classical,
    'rapid': rapid,
    'blitz': blitz,
    'result': result,
    'news': news,
    'every_game': everyGame,
    'reminder': reminder,
  };

  PlayerAlerts copyWith({
    bool? classical,
    bool? rapid,
    bool? blitz,
    bool? result,
    bool? news,
    bool? everyGame,
    int? reminder,
  }) => PlayerAlerts(
    classical: classical ?? this.classical,
    rapid: rapid ?? this.rapid,
    blitz: blitz ?? this.blitz,
    result: result ?? this.result,
    news: news ?? this.news,
    everyGame: everyGame ?? this.everyGame,
    reminder: reminder ?? this.reminder,
  );

  /// The same choices; "Every game" counts only where it is offered.
  bool sameAs(PlayerAlerts other, {required bool everyGame}) =>
      this == (everyGame ? other : other.copyWith(everyGame: this.everyGame));

  /// What "Use for all players" leaves as a player's own choice, once these
  /// alerts are the account's: none, or where the tapped player was not
  /// offered "Every game" ([everyGame] false), the one that keeps [own]'s.
  PlayerAlerts? ownAfterUseForAll(PlayerAlerts own, {required bool everyGame}) {
    if (everyGame || own.everyGame == this.everyGame) return null;
    return copyWith(everyGame: own.everyGame);
  }

  /// What differs from the app's usual alerts, in a few words; empty when
  /// nothing does.
  String get summary {
    final games = [
      if (classical) 'classical',
      if (rapid) 'rapid',
      if (blitz) 'blitz',
    ];
    if (games.isEmpty) return news ? 'Only news' : 'Off';
    return _sentence([
      if (everyGame) 'every game',
      if (reminder > 0) '$reminder min reminder',
      if (!result) 'no results',
      if (!news) 'no news',
      if (games.length == 1) 'only ${games.single}',
      if (games.length == 2)
        'no ${!classical
            ? 'classical'
            : !rapid
            ? 'rapid'
            : 'blitz'}',
    ]);
  }

  @override
  bool operator ==(Object other) =>
      other is PlayerAlerts &&
      other.classical == classical &&
      other.rapid == rapid &&
      other.blitz == blitz &&
      other.result == result &&
      other.news == news &&
      other.everyGame == everyGame &&
      other.reminder == reminder;

  @override
  int get hashCode =>
      Object.hash(classical, rapid, blitz, result, news, everyGame, reminder);
}

class EventAlerts {
  const EventAlerts({this.start = true, this.result = true, this.reminder = 0});

  static EventAlerts? ownOf(Map<String, dynamic> metadata) {
    final own = _own(metadata);
    if (own == null) return null;
    return EventAlerts(
      start: own['start'] != false,
      result: own['result'] != false,
      reminder: _reminder(own['reminder']),
    );
  }

  final bool start;
  final bool result;
  final int reminder;

  bool get isQuiet => !start && !result && reminder == 0;

  Map<String, Object> toJson() => {
    'start': start,
    'result': result,
    'reminder': reminder,
  };

  EventAlerts copyWith({bool? start, bool? result, int? reminder}) =>
      EventAlerts(
        start: start ?? this.start,
        result: result ?? this.result,
        reminder: reminder ?? this.reminder,
      );

  String get summary => isQuiet
      ? 'Off'
      : _sentence([
          if (!start) 'no start',
          if (!result) 'no result',
          if (reminder > 0) '$reminder min reminder',
        ]);

  @override
  bool operator ==(Object other) =>
      other is EventAlerts &&
      other.start == start &&
      other.result == result &&
      other.reminder == reminder;

  @override
  int get hashCode => Object.hash(start, result, reminder);
}
