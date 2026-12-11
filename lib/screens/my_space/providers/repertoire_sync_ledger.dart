// The rules of Repertoire account sync, as pure Dart: what a device knows
// of the reader's synced rows (the ledger), and how a local change, a
// server read and the first sync of an account change it.
//
// Contract: _hubs/chessever/contracts/repertoire-sync-contract.md. Tables
// `public.repertoire_entries` and `public.repertoire_settings` (migration
// 20261211120000_repertoire_sync.sql). The desktop app implements the same
// rules; keep both in step.
//
// * Every row has a client clock (`updatedAt`). The later one wins, the
//   server's on a tie. A removal is a tombstone (`deletedAt`), never a
//   deleted row.
// * `dirty` marks a local change the server has not accepted yet. A pull
//   takes the server's row unless the local one is dirty and newer.
// * The first sync of an account on a device (adoption) never removes
//   anything: every local entry the server does not hold live is written.

import 'dart:convert';

enum RepertoireEntryKind { opening, position }

/// The star choices, weakest first.
const repertoireStarNames = ['off', 'quiet', 'notify'];

int _starRank(String star) {
  final index = repertoireStarNames.indexOf(star);
  return index < 0 ? 0 : index;
}

/// An entry as the device holds it now, before any sync clock: what a
/// saved opening or position becomes as a row.
class RepertoireEntryDraft {
  RepertoireEntryDraft({
    required this.kind,
    required this.key,
    required Map<String, Object?> data,
    this.positionKey,
    Iterable<String> matchPositionKeys = const [],
    Iterable<String> matchEcoCodes = const [],
    Iterable<String> matchUnindexedEcoCodes = const [],
  }) : data = Map.unmodifiable(data),
       matchPositionKeys = List.unmodifiable(matchPositionKeys),
       matchEcoCodes = List.unmodifiable(matchEcoCodes),
       matchUnindexedEcoCodes = List.unmodifiable(matchUnindexedEcoCodes);

  final RepertoireEntryKind kind;
  final String key;
  final Map<String, Object?> data;
  final String? positionKey;
  final List<String> matchPositionKeys;
  final List<String> matchEcoCodes;
  final List<String> matchUnindexedEcoCodes;
}

/// One `repertoire_entries` row as this device knows it.
class RepertoireSyncEntry {
  RepertoireSyncEntry({
    required this.kind,
    required this.key,
    required Map<String, Object?> data,
    this.positionKey,
    Iterable<String> matchPositionKeys = const [],
    Iterable<String> matchEcoCodes = const [],
    Iterable<String> matchUnindexedEcoCodes = const [],
    required this.sortOrder,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.dirty = false,
  }) : data = Map.unmodifiable(data),
       matchPositionKeys = List.unmodifiable(matchPositionKeys),
       matchEcoCodes = List.unmodifiable(matchEcoCodes),
       matchUnindexedEcoCodes = List.unmodifiable(matchUnindexedEcoCodes);

  factory RepertoireSyncEntry.fromDraft(
    RepertoireEntryDraft draft, {
    required double sortOrder,
    required DateTime now,
    DateTime? createdAt,
  }) => RepertoireSyncEntry(
    kind: draft.kind,
    key: draft.key,
    data: draft.data,
    positionKey: draft.positionKey,
    matchPositionKeys: draft.matchPositionKeys,
    matchEcoCodes: draft.matchEcoCodes,
    matchUnindexedEcoCodes: draft.matchUnindexedEcoCodes,
    sortOrder: sortOrder,
    createdAt: createdAt ?? now,
    updatedAt: now,
    dirty: true,
  );

  final RepertoireEntryKind kind;
  final String key;
  final Map<String, Object?> data;
  final String? positionKey;
  final List<String> matchPositionKeys;
  final List<String> matchEcoCodes;
  final List<String> matchUnindexedEcoCodes;
  final double sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final bool dirty;

  bool get live => deletedAt == null;
  String get id => repertoireSyncId(kind, key);

  RepertoireSyncEntry copyWith({
    double? sortOrder,
    DateTime? updatedAt,
    DateTime? deletedAt,
    bool clearDeleted = false,
    bool? dirty,
  }) => RepertoireSyncEntry(
    kind: kind,
    key: key,
    data: data,
    positionKey: positionKey,
    matchPositionKeys: matchPositionKeys,
    matchEcoCodes: matchEcoCodes,
    matchUnindexedEcoCodes: matchUnindexedEcoCodes,
    sortOrder: sortOrder ?? this.sortOrder,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: clearDeleted ? null : deletedAt ?? this.deletedAt,
    dirty: dirty ?? this.dirty,
  );

  /// The row as the server takes it, every column.
  Map<String, Object?> toRow(String userId) => {
    'user_id': userId,
    'kind': kind.name,
    'entry_key': key,
    'data': data,
    'position_key': positionKey,
    'match_position_keys': matchPositionKeys,
    'match_eco_codes': matchEcoCodes,
    'match_unindexed_eco_codes': matchUnindexedEcoCodes,
    'sort_order': sortOrder,
    'created_at': _time(createdAt),
    'updated_at': _time(updatedAt),
    'deleted_at': deletedAt == null ? null : _time(deletedAt!),
  };

  /// A server row, or null when it is not one this build can read.
  static RepertoireSyncEntry? fromRow(Map<String, dynamic> row) {
    final kind = _kind(row['kind']);
    final key = row['entry_key'];
    final data = row['data'];
    final created = _parseTime(row['created_at']);
    final updated = _parseTime(row['updated_at']);
    if (kind == null ||
        key is! String ||
        key.isEmpty ||
        data is! Map ||
        created == null ||
        updated == null) {
      return null;
    }
    return RepertoireSyncEntry(
      kind: kind,
      key: key,
      data: Map<String, Object?>.from(data),
      positionKey: row['position_key'] as String?,
      matchPositionKeys: _strings(row['match_position_keys']),
      matchEcoCodes: _strings(row['match_eco_codes']),
      matchUnindexedEcoCodes: _strings(row['match_unindexed_eco_codes']),
      sortOrder: (row['sort_order'] as num?)?.toDouble() ?? 0,
      createdAt: created,
      updatedAt: updated,
      deletedAt: _parseTime(row['deleted_at']),
    );
  }

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'key': key,
    'data': data,
    'positionKey': positionKey,
    'matchPositionKeys': matchPositionKeys,
    'matchEcoCodes': matchEcoCodes,
    'matchUnindexedEcoCodes': matchUnindexedEcoCodes,
    'sortOrder': sortOrder,
    'createdAt': _time(createdAt),
    'updatedAt': _time(updatedAt),
    'deletedAt': deletedAt == null ? null : _time(deletedAt!),
    'dirty': dirty,
  };

  static RepertoireSyncEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final entry = fromRow({
      'kind': raw['kind'],
      'entry_key': raw['key'],
      'data': raw['data'],
      'position_key': raw['positionKey'],
      'match_position_keys': raw['matchPositionKeys'],
      'match_eco_codes': raw['matchEcoCodes'],
      'match_unindexed_eco_codes': raw['matchUnindexedEcoCodes'],
      'sort_order': raw['sortOrder'],
      'created_at': raw['createdAt'],
      'updated_at': raw['updatedAt'],
      'deleted_at': raw['deletedAt'],
    });
    return entry?.copyWith(dirty: raw['dirty'] == true);
  }
}

/// Pace, rating band and sorts: one last-write-wins group.
class RepertoireSyncFilters {
  RepertoireSyncFilters({
    this.pace = 'all',
    this.minRating = 0,
    this.maxRating = 3500,
    Iterable<Map<String, String>> sorts = const [],
  }) : sorts = List.unmodifiable(sorts.map(Map<String, String>.unmodifiable));

  final String pace;
  final int minRating;
  final int maxRating;

  /// `[{"field": "date", "direction": "desc"}]`, the local filters' shape.
  final List<Map<String, String>> sorts;

  @override
  bool operator ==(Object other) =>
      other is RepertoireSyncFilters &&
      other.pace == pace &&
      other.minRating == minRating &&
      other.maxRating == maxRating &&
      jsonEncode(other.sorts) == jsonEncode(sorts);

  @override
  int get hashCode =>
      Object.hash(pace, minRating, maxRating, jsonEncode(sorts));

  static List<Map<String, String>> sortsFrom(Object? raw) => [
    if (raw is List)
      for (final sort in raw)
        if (sort is Map &&
            sort['field'] is String &&
            sort['direction'] is String)
          {
            'field': sort['field'] as String,
            'direction': sort['direction'] as String,
          },
  ];
}

/// The `repertoire_settings` row as this device knows it.
class RepertoireSyncSettings {
  RepertoireSyncSettings({
    required this.star,
    required this.starUpdatedAt,
    required this.filters,
    required this.filtersUpdatedAt,
    this.starDirty = false,
    this.filtersDirty = false,
  });

  final String star;
  final DateTime starUpdatedAt;
  final RepertoireSyncFilters filters;
  final DateTime filtersUpdatedAt;
  final bool starDirty;
  final bool filtersDirty;

  bool get dirty => starDirty || filtersDirty;

  RepertoireSyncSettings copyWith({
    String? star,
    DateTime? starUpdatedAt,
    RepertoireSyncFilters? filters,
    DateTime? filtersUpdatedAt,
    bool? starDirty,
    bool? filtersDirty,
  }) => RepertoireSyncSettings(
    star: star ?? this.star,
    starUpdatedAt: starUpdatedAt ?? this.starUpdatedAt,
    filters: filters ?? this.filters,
    filtersUpdatedAt: filtersUpdatedAt ?? this.filtersUpdatedAt,
    starDirty: starDirty ?? this.starDirty,
    filtersDirty: filtersDirty ?? this.filtersDirty,
  );

  Map<String, Object?> toRow(String userId) => {
    'user_id': userId,
    'star': star,
    'star_updated_at': _time(starUpdatedAt),
    'pace': filters.pace,
    'min_rating': filters.minRating,
    'max_rating': filters.maxRating,
    'sorts': filters.sorts,
    'filters_updated_at': _time(filtersUpdatedAt),
  };

  static RepertoireSyncSettings? fromRow(Map<String, dynamic> row) {
    final starAt = _parseTime(row['star_updated_at']);
    final filtersAt = _parseTime(row['filters_updated_at']);
    final star = row['star'];
    if (starAt == null ||
        filtersAt == null ||
        star is! String ||
        !repertoireStarNames.contains(star)) {
      return null;
    }
    return RepertoireSyncSettings(
      star: star,
      starUpdatedAt: starAt,
      filters: RepertoireSyncFilters(
        pace: row['pace'] as String? ?? 'all',
        minRating: (row['min_rating'] as num?)?.toInt() ?? 0,
        maxRating: (row['max_rating'] as num?)?.toInt() ?? 3500,
        sorts: RepertoireSyncFilters.sortsFrom(row['sorts']),
      ),
      filtersUpdatedAt: filtersAt,
    );
  }

  Map<String, Object?> toJson() =>
      {...toRow(''), 'starDirty': starDirty, 'filtersDirty': filtersDirty}
        ..remove('user_id');

  static RepertoireSyncSettings? fromJson(Object? raw) {
    if (raw is! Map) return null;
    return fromRow(Map<String, dynamic>.from(raw))?.copyWith(
      starDirty: raw['starDirty'] == true,
      filtersDirty: raw['filtersDirty'] == true,
    );
  }
}

/// The settings as the device holds them now, before any sync clock.
typedef RepertoireSettingsDraft = ({
  String star,
  RepertoireSyncFilters filters,
});

String repertoireSyncId(RepertoireEntryKind kind, String key) =>
    '${kind.name}:$key';

/// Everything one device knows of one account's synced Repertoire.
class RepertoireSyncLedger {
  RepertoireSyncLedger({
    this.adopted = false,
    Map<String, RepertoireSyncEntry> entries = const {},
    this.settings,
  }) : entries = Map.unmodifiable(entries);

  /// The first sync of this account on this device has run.
  final bool adopted;
  final Map<String, RepertoireSyncEntry> entries;
  final RepertoireSyncSettings? settings;

  RepertoireSyncLedger copyWith({
    bool? adopted,
    Map<String, RepertoireSyncEntry>? entries,
    RepertoireSyncSettings? settings,
  }) => RepertoireSyncLedger(
    adopted: adopted ?? this.adopted,
    entries: entries ?? this.entries,
    settings: settings ?? this.settings,
  );

  /// The live entries of [kind] in display order.
  List<RepertoireSyncEntry> live(RepertoireEntryKind kind) =>
      entries.values.where((entry) => entry.kind == kind && entry.live).toList()
        ..sort(repertoireSyncOrder);

  List<RepertoireSyncEntry> get dirtyEntries =>
      entries.values.where((entry) => entry.dirty).toList();

  bool get hasWork =>
      entries.values.any((entry) => entry.dirty) || (settings?.dirty ?? false);

  String encode() => jsonEncode({
    'v': 1,
    'adopted': adopted,
    'entries': [for (final entry in entries.values) entry.toJson()],
    'settings': settings?.toJson(),
  });

  static RepertoireSyncLedger decode(String? raw) {
    if (raw == null) return RepertoireSyncLedger();
    try {
      final doc = jsonDecode(raw);
      if (doc is! Map) return RepertoireSyncLedger();
      final entries = <String, RepertoireSyncEntry>{};
      if (doc['entries'] case final List list) {
        for (final item in list) {
          if (RepertoireSyncEntry.fromJson(item) case final entry?) {
            entries[entry.id] = entry;
          }
        }
      }
      return RepertoireSyncLedger(
        adopted: doc['adopted'] == true,
        entries: entries,
        settings: RepertoireSyncSettings.fromJson(doc['settings']),
      );
    } catch (_) {
      // Unreadable: adopting again merges and never removes anything.
      return RepertoireSyncLedger();
    }
  }
}

/// Display order: sort order, then first saved, then key.
int repertoireSyncOrder(RepertoireSyncEntry a, RepertoireSyncEntry b) {
  final order = a.sortOrder.compareTo(b.sortOrder);
  if (order != 0) return order;
  final created = a.createdAt.compareTo(b.createdAt);
  if (created != 0) return created;
  return a.key.compareTo(b.key);
}

/// Records a local edit of one list: [previousKeys] is the list before the
/// edit, [next] after it, both in display order. Keys gone are tombstoned;
/// new keys are written live, placed between their neighbours in [next]
/// (an opening replaced in place keeps its slot); keys kept are untouched.
RepertoireSyncLedger recordRepertoireList(
  RepertoireSyncLedger ledger,
  RepertoireEntryKind kind,
  List<String> previousKeys,
  List<RepertoireEntryDraft> next, {
  required DateTime now,
}) {
  final entries = Map<String, RepertoireSyncEntry>.of(ledger.entries);
  final nextKeys = {for (final draft in next) draft.key};
  for (final key in previousKeys) {
    if (nextKeys.contains(key)) continue;
    final id = repertoireSyncId(kind, key);
    final entry = entries[id];
    if (entry == null || !entry.live) continue;
    entries[id] = entry.copyWith(deletedAt: now, updatedAt: now, dirty: true);
  }
  final previous = previousKeys.toSet();
  double? before;
  for (var i = 0; i < next.length; i++) {
    final draft = next[i];
    final id = repertoireSyncId(kind, draft.key);
    final existing = entries[id];
    if (previous.contains(draft.key) && existing != null) {
      // Untouched by this edit. A row another device removed stays
      // removed: the next pull takes it off this list.
      if (existing.live) before = existing.sortOrder;
      continue;
    }
    double? after;
    for (var j = i + 1; j < next.length; j++) {
      final later = entries[repertoireSyncId(kind, next[j].key)];
      if (previous.contains(next[j].key) && later != null && later.live) {
        after = later.sortOrder;
        break;
      }
    }
    final order = before == null && after == null
        ? _maxLive(entries, kind) + 1
        : after == null
        ? before! + 1
        : before == null
        ? after - 1
        : (before + after) / 2;
    entries[id] = RepertoireSyncEntry.fromDraft(
      draft,
      sortOrder: order,
      now: now,
    );
    before = order;
  }
  return ledger.copyWith(entries: entries);
}

double _maxLive(
  Map<String, RepertoireSyncEntry> entries,
  RepertoireEntryKind kind,
) {
  var max = 0.0;
  for (final entry in entries.values) {
    if (entry.kind == kind && entry.live && entry.sortOrder > max) {
      max = entry.sortOrder;
    }
  }
  return max;
}

/// Records a local change of the star and the filters: each group that
/// changed gets [now] as its clock.
RepertoireSyncLedger recordRepertoireSettings(
  RepertoireSyncLedger ledger,
  RepertoireSettingsDraft next, {
  required DateTime now,
}) {
  final current = ledger.settings;
  if (current == null) {
    return ledger.copyWith(
      settings: RepertoireSyncSettings(
        star: next.star,
        starUpdatedAt: now,
        filters: next.filters,
        filtersUpdatedAt: now,
        starDirty: true,
        filtersDirty: true,
      ),
    );
  }
  var settings = current;
  if (settings.star != next.star) {
    settings = settings.copyWith(
      star: next.star,
      starUpdatedAt: now,
      starDirty: true,
    );
  }
  if (settings.filters != next.filters) {
    settings = settings.copyWith(
      filters: next.filters,
      filtersUpdatedAt: now,
      filtersDirty: true,
    );
  }
  return identical(settings, current)
      ? ledger
      : ledger.copyWith(settings: settings);
}

/// Folds the server's rows into [ledger]: the server's row wins unless the
/// local one is dirty and strictly newer. A clean local row the server does
/// not have is dropped; a dirty one stays to be pushed.
RepertoireSyncLedger mergeRepertoireRemote(
  RepertoireSyncLedger ledger,
  List<RepertoireSyncEntry> remoteEntries,
  RepertoireSyncSettings? remoteSettings,
) {
  final remote = {for (final entry in remoteEntries) entry.id: entry};
  final entries = <String, RepertoireSyncEntry>{};
  for (final local in ledger.entries.values) {
    final server = remote[local.id];
    if (server == null) {
      if (local.dirty) entries[local.id] = local;
      continue;
    }
    entries[local.id] = local.dirty && local.updatedAt.isAfter(server.updatedAt)
        ? local
        : server;
  }
  for (final server in remote.values) {
    entries.putIfAbsent(server.id, () => server);
  }

  final local = ledger.settings;
  RepertoireSyncSettings? settings;
  if (remoteSettings == null) {
    // Never written, or lost: everything here goes up again.
    settings = local?.copyWith(starDirty: true, filtersDirty: true);
  } else if (local == null) {
    settings = remoteSettings;
  } else {
    final keepStar =
        local.starDirty &&
        local.starUpdatedAt.isAfter(remoteSettings.starUpdatedAt);
    final keepFilters =
        local.filtersDirty &&
        local.filtersUpdatedAt.isAfter(remoteSettings.filtersUpdatedAt);
    settings = RepertoireSyncSettings(
      star: keepStar ? local.star : remoteSettings.star,
      starUpdatedAt: keepStar
          ? local.starUpdatedAt
          : remoteSettings.starUpdatedAt,
      starDirty: keepStar,
      filters: keepFilters ? local.filters : remoteSettings.filters,
      filtersUpdatedAt: keepFilters
          ? local.filtersUpdatedAt
          : remoteSettings.filtersUpdatedAt,
      filtersDirty: keepFilters,
    );
  }
  return RepertoireSyncLedger(
    adopted: ledger.adopted,
    entries: entries,
    settings: settings,
  );
}

/// Clears `dirty` on what a push sent, unless it changed again meanwhile.
RepertoireSyncLedger markRepertoirePushed(
  RepertoireSyncLedger ledger, {
  List<RepertoireSyncEntry> entries = const [],
  RepertoireSyncSettings? settings,
}) {
  final next = Map<String, RepertoireSyncEntry>.of(ledger.entries);
  for (final sent in entries) {
    final now = next[sent.id];
    if (now != null &&
        now.updatedAt == sent.updatedAt &&
        now.deletedAt == sent.deletedAt) {
      next[sent.id] = now.copyWith(dirty: false);
    }
  }
  var current = ledger.settings;
  if (settings != null && current != null) {
    if (current.starUpdatedAt == settings.starUpdatedAt) {
      current = current.copyWith(starDirty: false);
    }
    if (current.filtersUpdatedAt == settings.filtersUpdatedAt) {
      current = current.copyWith(filtersDirty: false);
    }
  }
  return RepertoireSyncLedger(
    adopted: ledger.adopted,
    entries: next,
    settings: current,
  );
}

/// The first sync of an account on this device. [localOpenings] and
/// [localPositions] are everything the device holds for the account, guest
/// entries after the account's own, in display order. Nothing is removed:
/// an entry the server holds live keeps the server's place, every other one
/// is written live after the server's. The star is the stronger of the two;
/// the filters are the server's when it has them.
RepertoireSyncLedger adoptRepertoire({
  required List<RepertoireSyncEntry> remoteEntries,
  required RepertoireSyncSettings? remoteSettings,
  required List<RepertoireEntryDraft> localOpenings,
  required List<RepertoireEntryDraft> localPositions,
  required RepertoireSettingsDraft localSettings,
  required DateTime now,
}) {
  final entries = {for (final entry in remoteEntries) entry.id: entry};
  for (final (kind, drafts) in [
    (RepertoireEntryKind.opening, localOpenings),
    (RepertoireEntryKind.position, localPositions),
  ]) {
    var order = _maxLive(entries, kind);
    final seen = <String>{};
    for (final draft in drafts) {
      if (!seen.add(draft.key)) continue;
      final id = repertoireSyncId(kind, draft.key);
      final server = entries[id];
      if (server != null && server.live) continue;
      order += 1;
      entries[id] = RepertoireSyncEntry.fromDraft(
        draft,
        sortOrder: order,
        now: now,
        createdAt: server?.createdAt,
      );
    }
  }

  final RepertoireSyncSettings settings;
  if (remoteSettings == null) {
    settings = RepertoireSyncSettings(
      star: localSettings.star,
      starUpdatedAt: now,
      filters: localSettings.filters,
      filtersUpdatedAt: now,
      starDirty: true,
      filtersDirty: true,
    );
  } else if (_starRank(localSettings.star) > _starRank(remoteSettings.star)) {
    settings = remoteSettings.copyWith(
      star: localSettings.star,
      starUpdatedAt: now,
      starDirty: true,
    );
  } else {
    settings = remoteSettings;
  }
  return RepertoireSyncLedger(
    adopted: true,
    entries: entries,
    settings: settings,
  );
}

String _time(DateTime time) => time.toUtc().toIso8601String();

DateTime? _parseTime(Object? raw) =>
    raw is String ? DateTime.tryParse(raw)?.toUtc() : null;

RepertoireEntryKind? _kind(Object? raw) => switch (raw) {
  'opening' => RepertoireEntryKind.opening,
  'position' => RepertoireEntryKind.position,
  _ => null,
};

List<String> _strings(Object? raw) =>
    raw is List ? raw.whereType<String>().toList() : const [];
