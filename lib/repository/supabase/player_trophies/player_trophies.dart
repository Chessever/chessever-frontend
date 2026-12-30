import 'dart:convert';

/// The kind of silverware a player won.
enum PlayerTrophyKind { cup, medal }

/// The metal a trophy is made from.
enum PlayerTrophyTier { gold, silver, bronze }

extension PlayerTrophyTierX on PlayerTrophyTier {
  String get label => switch (this) {
    PlayerTrophyTier.gold => 'Gold',
    PlayerTrophyTier.silver => 'Silver',
    PlayerTrophyTier.bronze => 'Bronze',
  };

  int get sortRank => switch (this) {
    PlayerTrophyTier.gold => 0,
    PlayerTrophyTier.silver => 1,
    PlayerTrophyTier.bronze => 2,
  };
}

/// Counts returned by the public trophies RPC. Gold, silver and bronze count
/// every published trophy of that tier, cups included.
class PlayerTrophyCounts {
  const PlayerTrophyCounts({
    required this.cups,
    required this.gold,
    required this.silver,
    required this.bronze,
  });

  static const empty = PlayerTrophyCounts(
    cups: 0,
    gold: 0,
    silver: 0,
    bronze: 0,
  );

  final int cups;
  final int gold;
  final int silver;
  final int bronze;

  /// Every trophy has exactly one tier, so the tier totals add up to the
  /// number of trophies; the difference from cups is the medals.
  int get total => gold + silver + bronze;
  int get medals => total > cups ? total - cups : 0;

  int countForTier(PlayerTrophyTier tier) => switch (tier) {
    PlayerTrophyTier.gold => gold,
    PlayerTrophyTier.silver => silver,
    PlayerTrophyTier.bronze => bronze,
  };

  List<PlayerTrophyTier> get nonEmptyTiers => [
    for (final tier in PlayerTrophyTier.values)
      if (countForTier(tier) > 0) tier,
  ];

  factory PlayerTrophyCounts.fromTrophies(List<PlayerTrophy> trophies) {
    var cups = 0, gold = 0, silver = 0, bronze = 0;
    for (final trophy in trophies) {
      if (trophy.kind == PlayerTrophyKind.cup) cups++;
      switch (trophy.tier) {
        case PlayerTrophyTier.gold:
          gold++;
        case PlayerTrophyTier.silver:
          silver++;
        case PlayerTrophyTier.bronze:
          bronze++;
      }
    }
    return PlayerTrophyCounts(
      cups: cups,
      gold: gold,
      silver: silver,
      bronze: bronze,
    );
  }
}

/// Where a trophy's event can be opened.
class PlayerTrophyEvent {
  const PlayerTrophyEvent({this.broadcastId, this.tourId, this.url});

  final String? broadcastId;
  final String? tourId;

  /// Always https, or null. The app opens it in its in-app web view.
  final String? url;

  bool get hasBroadcastOrTour =>
      (broadcastId?.isNotEmpty ?? false) || (tourId?.isNotEmpty ?? false);

  bool get canOpen => hasBroadcastOrTour || url != null;

  factory PlayerTrophyEvent.fromJson(Object? raw) {
    if (raw is! Map) return const PlayerTrophyEvent();
    return PlayerTrophyEvent(
      broadcastId: _asString(raw['broadcastId']),
      tourId: _asString(raw['tourId']),
      url: _asHttpsUrl(raw['url']),
    );
  }
}

/// One published trophy on a player's shelf.
class PlayerTrophy {
  const PlayerTrophy({
    required this.id,
    required this.kind,
    required this.tier,
    this.place,
    required this.title,
    this.section,
    this.eventDate,
    this.timeControl,
    this.score,
    this.players,
    this.featured = false,
    this.artUrl,
    this.event = const PlayerTrophyEvent(),
  });

  final String id;
  final PlayerTrophyKind kind;
  final PlayerTrophyTier tier;
  final int? place;
  final String title;
  final String? section;
  final DateTime? eventDate;
  final String? timeControl;
  final String? score;
  final int? players;
  final bool featured;

  /// Always https, or null. Special Lottie artwork; the bundled trophy art
  /// is the fallback.
  final String? artUrl;
  final PlayerTrophyEvent event;

  /// Unknown kinds, tiers, missing ids or titles are skipped rather than
  /// crashing the shelf.
  static PlayerTrophy? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = _asString(raw['id']);
    final kind = _parseKind(raw['kind']);
    final tier = _parseTier(raw['tier']);
    final title = _asString(raw['title']);
    if (id == null || kind == null || tier == null || title == null) {
      return null;
    }
    return PlayerTrophy(
      id: id,
      kind: kind,
      tier: tier,
      place: _asInt(raw['place']),
      title: title,
      section: _asString(raw['section']),
      eventDate: _asDate(raw['eventDate']),
      timeControl: _asString(raw['timeControl']),
      score: _asString(raw['score']),
      players: _asInt(raw['players']),
      featured: _asBool(raw['featured']),
      artUrl: _asHttpsUrl(raw['artUrl']),
      event: PlayerTrophyEvent.fromJson(raw['event']),
    );
  }

  String get placeLabel => switch (place) {
    1 => 'Winner',
    2 => '2nd place',
    3 => '3rd place',
    _ => switch (tier) {
      PlayerTrophyTier.gold => 'Winner',
      PlayerTrophyTier.silver => '2nd place',
      PlayerTrophyTier.bronze => '3rd place',
    },
  };

  String? get shortMedalBadge => switch (tier) {
    PlayerTrophyTier.gold => null,
    PlayerTrophyTier.silver => '2nd',
    PlayerTrophyTier.bronze => '3rd',
  };

  String get detailBadgeLabel => switch ((tier, kind)) {
    (PlayerTrophyTier.gold, PlayerTrophyKind.cup) => placeLabel,
    (PlayerTrophyTier.gold, PlayerTrophyKind.medal) =>
      '$placeLabel · Gold medal',
    (PlayerTrophyTier.silver, PlayerTrophyKind.medal) =>
      '$placeLabel · Silver medal',
    (PlayerTrophyTier.silver, PlayerTrophyKind.cup) => '$placeLabel · Silver',
    (PlayerTrophyTier.bronze, PlayerTrophyKind.medal) =>
      '$placeLabel · Bronze medal',
    (PlayerTrophyTier.bronze, PlayerTrophyKind.cup) => '$placeLabel · Bronze',
  };

  String get yearLabel => eventDate?.year.toString() ?? '';

  String get assetPath =>
      'assets/lottie/trophies/${kind.name}-${tier.name}.json';

  String get semanticsLabel => '$placeLabel, $title, open';

  bool get canOpenEvent => event.canOpen;
}

/// Orders trophies newest-first with deterministic tie-breakers:
/// featured first, then eventDate descending (nulls last, calendar date),
/// tier (gold -> silver -> bronze), kind (cup -> medal), title, then id.
int comparePlayerTrophies(PlayerTrophy a, PlayerTrophy b) {
  if (a.featured != b.featured) return a.featured ? -1 : 1;

  final dateA = a.eventDate;
  final dateB = b.eventDate;
  if (dateA == null && dateB != null) return 1;
  if (dateA != null && dateB == null) return -1;
  if (dateA != null && dateB != null) {
    final yearCmp = dateB.year.compareTo(dateA.year);
    if (yearCmp != 0) return yearCmp;
    final monthCmp = dateB.month.compareTo(dateA.month);
    if (monthCmp != 0) return monthCmp;
    final dayCmp = dateB.day.compareTo(dateA.day);
    if (dayCmp != 0) return dayCmp;
  }

  final tierCmp = a.tier.sortRank.compareTo(b.tier.sortRank);
  if (tierCmp != 0) return tierCmp;

  final kindA = a.kind == PlayerTrophyKind.cup ? 0 : 1;
  final kindB = b.kind == PlayerTrophyKind.cup ? 0 : 1;
  final kindCmp = kindA.compareTo(kindB);
  if (kindCmp != 0) return kindCmp;

  final titleLowerCmp = a.title.toLowerCase().compareTo(b.title.toLowerCase());
  if (titleLowerCmp != 0) return titleLowerCmp;
  final titleCmp = a.title.compareTo(b.title);
  if (titleCmp != 0) return titleCmp;

  return a.id.compareTo(b.id);
}

List<PlayerTrophy> sortPlayerTrophies(Iterable<PlayerTrophy> trophies) {
  final list = trophies.toList();
  list.sort(comparePlayerTrophies);
  return List.unmodifiable(list);
}

List<PlayerTrophy> filterPlayerTrophiesByTier(
  Iterable<PlayerTrophy> trophies,
  PlayerTrophyTier? tier,
) => sortPlayerTrophies(
  tier == null ? trophies : trophies.where((trophy) => trophy.tier == tier),
);

/// The public trophies response for one FIDE ID.
class PlayerTrophyShelf {
  const PlayerTrophyShelf({
    this.version = 1,
    required this.fideId,
    this.counts = PlayerTrophyCounts.empty,
    this.trophies = const [],
  });

  static PlayerTrophyShelf empty([int fideId = 0]) =>
      PlayerTrophyShelf(fideId: fideId);

  final int version;
  final int fideId;
  final PlayerTrophyCounts counts;
  final List<PlayerTrophy> trophies;

  bool get isEmpty => trophies.isEmpty;

  List<PlayerTrophy> get sortedTrophies => sortPlayerTrophies(trophies);

  /// Quiet count such as "3 cups, 2 medals".
  String get countLabel {
    final parts = <String>[
      if (counts.cups > 0)
        '${counts.cups} ${counts.cups == 1 ? 'cup' : 'cups'}',
      if (counts.medals > 0)
        '${counts.medals} ${counts.medals == 1 ? 'medal' : 'medals'}',
    ];
    return parts.join(', ');
  }

  /// Parses the jsonb RPC answer without trusting its shape.
  factory PlayerTrophyShelf.fromJson(Object? raw, {int? fideIdFallback}) {
    var value = raw;
    if (value is String) {
      try {
        value = jsonDecode(value);
      } catch (_) {
        return PlayerTrophyShelf.empty(fideIdFallback ?? 0);
      }
    }
    if (value is! Map) {
      return PlayerTrophyShelf.empty(fideIdFallback ?? 0);
    }
    final rawTrophies = value['trophies'];
    final trophies = <PlayerTrophy>[];
    if (rawTrophies is List) {
      for (final item in rawTrophies) {
        final trophy = PlayerTrophy.tryFromJson(item);
        if (trophy != null) trophies.add(trophy);
      }
    }
    final derived = PlayerTrophyCounts.fromTrophies(trophies);
    final rawCounts = value['counts'];
    var counts = derived;
    if (rawCounts is Map) {
      counts = PlayerTrophyCounts(
        cups: _asInt(rawCounts['cups']) ?? derived.cups,
        gold: _asInt(rawCounts['gold']) ?? derived.gold,
        silver: _asInt(rawCounts['silver']) ?? derived.silver,
        bronze: _asInt(rawCounts['bronze']) ?? derived.bronze,
      );
      if (counts.total == 0 && trophies.isNotEmpty) counts = derived;
    }
    return PlayerTrophyShelf(
      version: _asInt(value['version']) ?? 1,
      fideId: _asInt(value['fideId']) ?? fideIdFallback ?? 0,
      counts: counts,
      trophies: sortPlayerTrophies(trophies),
    );
  }
}

PlayerTrophyKind? _parseKind(Object? raw) {
  if (raw is! String) return null;
  return switch (raw.trim().toLowerCase()) {
    'cup' => PlayerTrophyKind.cup,
    'medal' => PlayerTrophyKind.medal,
    _ => null,
  };
}

PlayerTrophyTier? _parseTier(Object? raw) {
  if (raw is! String) return null;
  return switch (raw.trim().toLowerCase()) {
    'gold' => PlayerTrophyTier.gold,
    'silver' => PlayerTrophyTier.silver,
    'bronze' => PlayerTrophyTier.bronze,
    _ => null,
  };
}

String? _asString(Object? raw) {
  if (raw is! String) return null;
  final value = raw.trim();
  return value.isEmpty ? null : value;
}

int? _asInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

bool _asBool(Object? raw) {
  if (raw is bool) return raw;
  if (raw is String) return raw.trim().toLowerCase() == 'true';
  return false;
}

DateTime? _asDate(Object? raw) {
  final value = _asString(raw);
  if (value == null) return null;
  return DateTime.tryParse(value);
}

String? _asHttpsUrl(Object? raw) {
  final value = _asString(raw);
  if (value == null) return null;
  final uri = Uri.tryParse(value);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  return uri.toString();
}
