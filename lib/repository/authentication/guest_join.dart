import 'dart:convert';

import 'package:chessever2/utils/favorite_event_ids.dart';
import 'package:crypto/crypto.dart';

// What a guest made, joined into the account they signed in to. Rules only:
// `guest_carrier.dart` reads, keeps and writes.
//
// A guest who signs up for the first time keeps their user id, so nothing
// here runs for them. It is for the guest whose account exists already: row
// rights hide the guest's rows once the account is signed in, so they are read
// before that and written into the account after it.
//
// The account always wins: nothing of it is changed or removed, and what both
// hold is written once. There is no limit here either. An account that ends up
// over a free limit keeps everything, and the limit speaks up at the next add,
// as it does when a subscription ends.

typedef GuestRow = Map<String, dynamic>;

String _text(Object? value) => value?.toString().trim() ?? '';

/// The person a sign-in was for, as the provider's token names them. Known
/// before the switch, so what the guest made is theirs alone even when the app
/// dies during it.
class GuestSignIn {
  const GuestSignIn({
    required this.provider,
    required this.subject,
    this.email,
    this.account,
  });

  /// Reads the token without checking it: the server does that.
  factory GuestSignIn.fromIdToken(String provider, String idToken) {
    final claims = idTokenClaims(idToken);
    return GuestSignIn(
      provider: provider,
      subject: _text(claims['sub']),
      email: _text(claims['email']).toLowerCase(),
    );
  }

  factory GuestSignIn.fromJson(Map<dynamic, dynamic> json) => GuestSignIn(
    provider: _text(json['provider']),
    subject: _text(json['sub']),
    email: _text(json['email']),
    account: json['account'] is String ? json['account'] as String : null,
  );

  final String provider;
  final String subject;
  final String? email;

  /// The account's user id, once the server has answered.
  final String? account;

  GuestSignIn settled(String account) => GuestSignIn(
    provider: provider,
    subject: subject,
    email: email,
    account: account,
  );

  Map<String, dynamic> toJson() => {
    'provider': provider,
    'sub': subject,
    'email': email,
    'account': account,
  };

  /// Whether [reader] is the person this sign-in was for.
  bool isFor(GuestReader reader) {
    if (account != null) return account == reader.id;
    if (subject.isNotEmpty &&
        reader.identities.contains('$provider:$subject')) {
      return true;
    }
    final address = email ?? '';
    return address.isNotEmpty && address == reader.email?.toLowerCase();
  }
}

/// The claims of a provider's token, or none when it cannot be read.
Map<String, dynamic> idTokenClaims(String idToken) {
  try {
    final body = idToken.split('.')[1];
    final json = utf8.decode(base64Url.decode(base64Url.normalize(body)));
    return Map<String, dynamic>.from(jsonDecode(json) as Map);
  } catch (_) {
    return const {};
  }
}

/// The signed-in account, as far as joining needs to know it.
class GuestReader {
  const GuestReader({
    required this.id,
    this.email,
    this.identities = const {},
    this.signedInAt,
  });

  final String id;
  final String? email;

  /// `provider:subject` of every sign-in the account has.
  final Set<String> identities;

  /// When this sign-in happened, by the server's clock.
  final DateTime? signedInAt;
}

/// Someone's rows, by table. A table that is not in it was not read, which is
/// not the same as being empty.
class GuestRows {
  const GuestRows([this.tables = const {}]);

  factory GuestRows.fromJson(Map<dynamic, dynamic> json) => GuestRows({
    for (final table in kGuestTables.keys)
      if (json[table] is List)
        table: [
          for (final row in json[table] as List)
            if (row is Map) Map<String, dynamic>.from(row),
        ],
  });

  final Map<String, List<GuestRow>> tables;

  bool has(String table) => tables.containsKey(table);

  List<GuestRow> of(String table) => tables[table] ?? const [];
}

/// Everything a guest had, and the person it belongs to.
class GuestSnapshot {
  GuestSnapshot({
    required this.guestId,
    required this.signIn,
    required this.savedAt,
    this.busySince,
    this.rows = const GuestRows(),
    GuestJoinPlan? rest,
    this.moved = const {},
    this.refusedDays = 0,
    this.refusedOn,
    this.reportedOn,
  }) : rest = rest ?? GuestJoinPlan({});

  final String guestId;
  final GuestSignIn signIn;
  final DateTime savedAt;

  /// When a sign-in first stopped because the server was too busy to give all
  /// of [rows]; null once a save was enough.
  final DateTime? busySince;

  /// What the guest had, without the tables that are planned already.
  final GuestRows rows;

  /// The rows still to write into the account. It only shrinks: what reached
  /// the account and was removed there since must not come back.
  final GuestJoinPlan rest;

  /// Where the guest's folders and games went, by their old ids; empty for a
  /// folder that was not worth copying. My Space's pins follow them.
  final Map<String, String> moved;

  /// On how many days the server refused all that is left, and the last one.
  final int refusedDays;
  final String? refusedOn;

  /// The day a fault was last reported.
  final String? reportedOn;

  bool get isDone => rows.tables.isEmpty && rest.isEmpty;

  GuestSnapshot _copy({
    GuestRows? rows,
    GuestJoinPlan? rest,
    Map<String, String>? moved,
    int? refusedDays,
    String? refusedOn,
    String? reportedOn,
  }) => GuestSnapshot(
    guestId: guestId,
    signIn: signIn,
    savedAt: savedAt,
    busySince: busySince,
    rows: rows ?? this.rows,
    rest: rest ?? this.rest,
    moved: moved ?? this.moved,
    refusedDays: refusedDays ?? this.refusedDays,
    refusedOn: refusedOn ?? this.refusedOn,
    reportedOn: reportedOn ?? this.reportedOn,
  );

  GuestSnapshot withRest(GuestJoinPlan rest) => _copy(rest: rest);

  /// With what [join] planned moved from [rows] to [rest].
  GuestSnapshot planned(GuestJoin join) => _copy(
    rows: join.unplanned,
    rest: GuestJoinPlan({
      for (final table in kGuestTables.keys)
        table: [...rest.of(table), ...join.plan.of(table)],
    }),
    moved: join.moved,
  );

  static String _day(DateTime time) =>
      time.toUtc().toIso8601String().substring(0, 10);

  /// All of [rest] was refused at [now]. One sign-in asks several times, so a
  /// day counts once.
  GuestSnapshot refusedAt(DateTime now) => _day(now) == refusedOn
      ? this
      : _copy(refusedDays: refusedDays + 1, refusedOn: _day(now));

  /// This, marked as reported, when the last report was not today.
  GuestSnapshot? toReport(DateTime now) =>
      _day(now) == reportedOn ? null : _copy(reportedOn: _day(now));

  /// Whether asking again is over: refused on three days, and two weeks old,
  /// so that a fault on our side can be put right in time.
  bool isOver(DateTime now) =>
      rows.tables.isEmpty &&
      refusedDays >= 3 &&
      now.difference(savedAt) >= const Duration(days: 14);

  String encode() => jsonEncode({
    'guest': guestId,
    'signIn': signIn.toJson(),
    'savedAt': savedAt.toUtc().toIso8601String(),
    'busySince': busySince?.toUtc().toIso8601String(),
    'rows': rows.tables,
    'rest': rest.tables,
    'moved': moved,
    'refusedDays': refusedDays,
    'refusedOn': refusedOn,
    'reportedOn': reportedOn,
  });

  static GuestSnapshot? tryDecode(String raw) {
    try {
      final json = jsonDecode(raw) as Map;
      final guestId = _text(json['guest']);
      if (guestId.isEmpty) return null;
      return GuestSnapshot(
        guestId: guestId,
        signIn: GuestSignIn.fromJson(json['signIn'] as Map),
        savedAt: DateTime.tryParse(_text(json['savedAt'])) ?? DateTime.now(),
        busySince: DateTime.tryParse(_text(json['busySince'])),
        rows: GuestRows.fromJson(json['rows'] as Map),
        rest: json['rest'] is Map
            ? GuestJoinPlan.fromJson(json['rest'] as Map)
            : null,
        moved: {
          if (json['moved'] case final Map moved)
            for (final entry in moved.entries)
              entry.key.toString(): entry.value.toString(),
        },
        refusedDays: json['refusedDays'] is int
            ? json['refusedDays'] as int
            : 0,
        refusedOn: json['refusedOn'] as String?,
        reportedOn: json['reportedOn'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

/// The tables a join writes, in this order, and the key that holds one row per
/// thing. A folder needs its parent, a game its folder.
const Map<String, String> kGuestTables = {
  'user_engine_settings': 'user_id',
  'user_notification_preferences': 'user_id',
  'user_favorite_players': 'user_id,player_name',
  'user_favorite_events': 'user_id,event_id',
  'user_muted_events': 'user_id,group_broadcast_id',
  'book_subscriptions': 'folder_id,subscriber_id',
  'user_folders': 'id',
  'user_saved_analyses': 'id',
  'user_space_shortcuts': 'user_id,kind,target_id',
};

/// Only ever planned over nothing, or over the defaults the app wrote a moment
/// ago: written right then, these replace the row.
const Set<String> kGuestChoices = {
  'user_engine_settings',
  'user_notification_preferences',
};

/// The rows to write into the account, by table; a table without any is not in
/// it. Every one can be written again after a stop half way: a copy's id
/// follows from the guest's row.
class GuestJoinPlan {
  GuestJoinPlan(Map<String, List<GuestRow>> tables)
    : tables = {
        for (final table in kGuestTables.keys)
          if (tables[table] case final rows? when rows.isNotEmpty) table: rows,
      };

  factory GuestJoinPlan.fromJson(Map<dynamic, dynamic> json) => GuestJoinPlan({
    for (final entry in json.entries)
      if (entry.value is List)
        entry.key.toString(): [
          for (final row in entry.value as List)
            if (row is Map) Map<String, dynamic>.from(row),
        ],
  });

  final Map<String, List<GuestRow>> tables;

  List<GuestRow> of(String table) => tables[table] ?? const [];

  bool get isEmpty => tables.isEmpty;

  int get length => tables.values.fold(0, (sum, rows) => sum + rows.length);

  GuestJoinPlan withRows(String table, List<GuestRow> rows) =>
      GuestJoinPlan({...tables, table: rows});
}

/// What a join made of the guest's rows: what to write, the tables that wait
/// because the account's could not be read, and [GuestSnapshot.moved].
typedef GuestJoin = ({
  GuestJoinPlan plan,
  GuestRows unplanned,
  Map<String, String> moved,
});

/// What of a plan the account still lacks. [refused] when the server said no to
/// all of that, rather than not now; [faults] are the tables it said that of.
typedef GuestWriteResult = ({
  GuestJoinPlan left,
  bool refused,
  List<String> faults,
});

/// [plan] after the account turned out to have a folder like [folder] already,
/// made since the plan was: its own Likes take the guest's likes, and any other
/// folder gets a free name.
GuestJoinPlan resolveGuestFolderClash(
  GuestJoinPlan plan,
  GuestRow folder,
  List<GuestRow> accountFolders,
) {
  final id = folder['id'];
  final others = [
    for (final row in plan.of('user_folders'))
      if (row['id'] != id) row,
  ];
  final likes = accountFolders
      .where((own) => own['is_liked_games'] == true)
      .firstOrNull;
  if (folder['is_liked_games'] == true && likes != null) {
    List<GuestRow> moved(List<GuestRow> rows, String column) => [
      for (final row in rows)
        row[column] == id ? {...row, column: likes['id']} : row,
    ];
    return plan
        .withRows('user_folders', moved(others, 'parent_id'))
        .withRows(
          'user_saved_analyses',
          moved(plan.of('user_saved_analyses'), 'folder_id'),
        )
        .withRows(
          'user_space_shortcuts',
          moved(plan.of('user_space_shortcuts'), 'target_id'),
        );
  }
  final taken = {
    for (final row in [...accountFolders, ...others]) _text(row['name']),
  };
  return plan.withRows('user_folders', [
    for (final row in plan.of('user_folders'))
      row['id'] == id
          ? {...row, 'name': _freeName(_text(row['name']), taken)}
          : row,
  ]);
}

/// [name], or the first free "[name] N". A name is used once in an account.
String _freeName(String name, Set<String> taken) {
  var free = name;
  for (var n = 2; !taken.add(free); n++) {
    free = '$name $n';
  }
  return free;
}

/// The columns a saved game is copied with. Named one by one: the others are
/// the database's own, and it refuses a write to `primary_tag`.
const List<String> kGuestGameColumns = [
  'title',
  'source_game_id',
  'source_tournament_id',
  'chess_game',
  'analysis_state',
  'variation_comments',
  'last_viewed_position',
  'tags',
  'notes',
  'is_favorite',
  'move_nags',
  'last_opened_at',
  'created_at',
  'updated_at',
];

/// `share_token` stays with the guest's folder: it is one public link.
const List<String> kGuestFolderColumns = [
  'color',
  'icon',
  'order_index',
  'is_liked_games',
  'node_type',
  'created_at',
];

/// The folders every account is given. Copied only when they hold something.
const _starterFolders = {
  'My Folder',
  'My Database',
  'My Subdatabase',
  'My Likes',
};

/// The id of the copy of [guestRowId] in [accountId]: always the same, so a
/// second try finds the first one's copy instead of making another.
String guestCopyId(String accountId, String guestRowId) {
  final bytes = sha1
      .convert(utf8.encode('chessever-guest:$accountId:$guestRowId'))
      .bytes
      .sublist(0, 16);
  bytes[6] = (bytes[6] & 0x0f) | 0x50;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')];
  String part(int from, int to) => hex.sublist(from, to).join();
  return '${part(0, 4)}-${part(4, 6)}-${part(6, 8)}-${part(8, 10)}-'
      '${part(10, 16)}';
}

bool _empty(Object? value) =>
    value == null ||
    (value is String && value.trim().isEmpty) ||
    (value is Map && value.isEmpty) ||
    (value is List && value.isEmpty);

/// Whether the guest worked on [game] beyond keeping it.
bool _hasOwnWork(GuestRow game) {
  if (!_empty(game['notes']) ||
      !_empty(game['variation_comments']) ||
      !_empty(game['move_nags'])) {
    return true;
  }
  final chess = game['chess_game'];
  final moves = chess is Map ? chess['m'] : null;
  return moves is List &&
      moves.any((move) => move is Map && !_empty(move['v']));
}

bool _sameGame(GuestRow a, GuestRow b) =>
    ['chess_game', 'variation_comments', 'move_nags', 'notes'].every(
      (c) =>
          (_empty(a[c]) && _empty(b[c])) ||
          jsonEncode(a[c]) == jsonEncode(b[c]),
    );

bool _isStarOf(GuestRow star, GuestRow event) => favoriteEventMatchesId(
  storedEventId: _text(star['event_id']),
  candidateId: _text(event['event_id']),
  eventName: star['event_name'] as String?,
  metadata: star['metadata'] is Map
      ? Map<String, dynamic>.from(star['metadata'] as Map)
      : null,
);

/// Whether [row] is only what the app wrote when the account signed in: the
/// app gives an account without settings the defaults at once.
bool _madeBySignIn(GuestRow row, DateTime? signedInAt) {
  final created = DateTime.tryParse(_text(row['created_at']));
  final updated = DateTime.tryParse(_text(row['updated_at']));
  if (signedInAt == null || created == null || updated == null) return false;
  const slack = Duration(seconds: 10);
  return created.isAfter(signedInAt.subtract(slack)) &&
      updated.difference(created) < slack;
}

/// What [reader]'s account, holding [account], still lacks of [guest]. Each
/// table goes on its own, and waits when the account's could not be read. Only
/// folders and games belong together, and pins come after them.
GuestJoin planGuestJoin({
  required GuestSnapshot guest,
  required GuestRows account,
  required GuestReader reader,
}) {
  final target = reader.id;
  final waiting = {...guest.rows.tables};
  final plan = <String, List<GuestRow>>{};
  var moved = guest.moved;

  void table(
    String name,
    List<GuestRow> Function(List<GuestRow> guest, List<GuestRow> own) lacks,
  ) {
    final rows = waiting[name];
    if (rows == null || (rows.isNotEmpty && !account.has(name))) return;
    waiting.remove(name);
    plan[name] = lacks(rows, account.of(name));
  }

  for (final name in kGuestChoices) {
    table(name, (rows, own) => _choices(rows, own, reader));
  }
  table(
    'user_favorite_players',
    (rows, own) => _lackingPlayers(rows, own, target),
  );
  table(
    'user_favorite_events',
    (rows, own) => _lackingEvents(rows, own, target),
  );
  table('user_muted_events', (rows, own) {
    final muted = {for (final mute in own) _text(mute['group_broadcast_id'])};
    return [
      for (final mute in rows)
        if (muted.add(_text(mute['group_broadcast_id'])))
          {'user_id': target, 'group_broadcast_id': mute['group_broadcast_id']},
    ];
  });
  table('book_subscriptions', (rows, own) {
    final followed = {for (final book in own) _text(book['folder_id'])};
    return [
      for (final book in rows)
        if (followed.add(_text(book['folder_id'])))
          {'subscriber_id': target, 'folder_id': book['folder_id']},
    ];
  });

  final folders = waiting['user_folders'];
  final games = waiting['user_saved_analyses'];
  final hasLibrary =
      (folders?.isNotEmpty ?? false) || (games?.isNotEmpty ?? false);
  if (!hasLibrary ||
      (account.has('user_folders') && account.has('user_saved_analyses'))) {
    waiting
      ..remove('user_folders')
      ..remove('user_saved_analyses');
    final library = _lackingLibrary(
      guestFolderRows: folders ?? const [],
      guestGames: games ?? const [],
      ownFolders: account.of('user_folders'),
      ownGames: account.of('user_saved_analyses'),
      target: target,
    );
    plan['user_folders'] = library.folders;
    plan['user_saved_analyses'] = library.games;
    moved = {...moved, ...library.moved};
    table(
      'user_space_shortcuts',
      (rows, own) => _lackingPins(rows, own, target, moved),
    );
  }
  return (
    plan: GuestJoinPlan(plan),
    unplanned: GuestRows(waiting),
    moved: moved,
  );
}

List<GuestRow> _choices(
  List<GuestRow> guest,
  List<GuestRow> own,
  GuestReader reader,
) {
  if (own.isNotEmpty && !_madeBySignIn(own.first, reader.signedInAt)) {
    return const [];
  }
  return [
    for (final row in guest)
      {
        for (final entry in row.entries)
          if (!const {'id', 'created_at', 'updated_at'}.contains(entry.key))
            entry.key: entry.value,
        'user_id': reader.id,
      },
  ];
}

List<GuestRow> _lackingPlayers(
  List<GuestRow> guest,
  List<GuestRow> own,
  String target,
) {
  final fideIds = {for (final p in own) _text(p['fide_id'])};
  final names = {for (final p in own) _text(p['player_name'])};
  final players = <GuestRow>[];
  for (final player in guest) {
    final fideId = _text(player['fide_id']);
    final name = _text(player['player_name']);
    if (name.isEmpty || (fideId.isNotEmpty && fideIds.contains(fideId))) {
      continue;
    }
    if (!names.add(name)) continue;
    fideIds.add(fideId);
    players.add({
      'user_id': target,
      'fide_id': fideId.isEmpty ? null : fideId,
      'player_name': name,
      'metadata': player['metadata'],
      'created_at': ?player['created_at'],
    });
  }
  return players;
}

List<GuestRow> _lackingEvents(
  List<GuestRow> guest,
  List<GuestRow> own,
  String target,
) {
  final stars = [...own];
  final events = <GuestRow>[];
  for (final event in guest) {
    final id = _text(event['event_id']);
    // One tournament can be starred under two ids.
    final held = stars.any(
      (star) => _isStarOf(star, event) || _isStarOf(event, star),
    );
    if (id.isEmpty || held) continue;
    stars.add(event);
    events.add({
      'user_id': target,
      'event_id': id,
      'event_name': event['event_name'],
      'metadata': event['metadata'],
      'created_at': ?event['created_at'],
    });
  }
  return events;
}

({List<GuestRow> folders, List<GuestRow> games, Map<String, String> moved})
_lackingLibrary({
  required List<GuestRow> guestFolderRows,
  required List<GuestRow> guestGames,
  required List<GuestRow> ownFolders,
  required List<GuestRow> ownGames,
  required String target,
}) {
  final guestFolders = {for (final f in guestFolderRows) _text(f['id']): f};
  final accountFolders = {for (final f in ownFolders) _text(f['id']): f};
  bool liked(GuestRow folder) => folder['is_liked_games'] == true;

  // The guest's folders that are worth having: they made it, or it holds a
  // game, itself or further down.
  final wanted = <String>{};
  void want(String id) {
    final folder = guestFolders[id];
    if (folder == null || !wanted.add(id)) return;
    want(_text(folder['parent_id']));
  }

  for (final folder in guestFolderRows) {
    if (!_starterFolders.contains(_text(folder['name']))) {
      want(_text(folder['id']));
    }
  }
  for (final game in guestGames) {
    want(_text(game['folder_id']));
  }

  // Followers of a shared folder see and hear of every game put in it, so the
  // guest's games never go into one.
  bool shared(GuestRow folder) {
    final seen = <String>{};
    for (GuestRow? at = folder; at != null;) {
      if (!_empty(at['share_token'])) return true;
      final parent = _text(at['parent_id']);
      at = seen.add(parent) ? accountFolders[parent] : null;
    }
    return false;
  }

  final takenNames = {for (final f in ownFolders) _text(f['name'])};
  final folderIds = <String, String>{};
  final folders = <GuestRow>[];
  final path = <String>{};
  String? place(String id) {
    final done = folderIds[id];
    if (done != null) return done;
    final folder = guestFolders[id];
    if (folder == null || !path.add(id)) return null;
    final parent = place(_text(folder['parent_id']));
    final name = _text(folder['name']);
    final copy = guestCopyId(target, id);
    if (accountFolders.containsKey(copy)) return folderIds[id] = copy;
    // The account's own folder of that name, in that place, is the same one.
    for (final own in ownFolders) {
      final same = liked(folder)
          ? liked(own)
          : !liked(own) &&
                _text(own['name']) == name &&
                _text(own['node_type']) == _text(folder['node_type']) &&
                _text(own['parent_id']) == (parent ?? '') &&
                !shared(own);
      if (same) return folderIds[id] = _text(own['id']);
    }
    folders.add({
      for (final column in kGuestFolderColumns)
        if (folder.containsKey(column)) column: folder[column],
      'id': copy,
      'user_id': target,
      'parent_id': parent,
      'name': _freeName(name, takenNames),
    });
    return folderIds[id] = copy;
  }

  guestFolders.keys.where(wanted.contains).forEach(place);

  // Games whose folder is not known: the guest's folders could not be read.
  // They get one of their own rather than being left behind.
  final homeless = guestCopyId(target, 'guest-games');
  if (guestGames.any((g) => !folderIds.containsKey(_text(g['folder_id']))) &&
      !accountFolders.containsKey(homeless)) {
    folders.add({
      'id': homeless,
      'user_id': target,
      'parent_id': null,
      'name': _freeName('Guest games', takenNames),
      'node_type': 'database',
    });
  }

  // ---- saved and liked games
  final likedFolders = {
    for (final f in guestFolderRows)
      if (liked(f)) _text(f['id']),
  };
  final accountGameIds = {for (final g in ownGames) _text(g['id'])};
  final gameIds = <String, String>{};
  final games = <GuestRow>[];
  for (final game in guestGames) {
    final folderId = folderIds[_text(game['folder_id'])] ?? homeless;
    final id = _text(game['id']);
    if (id.isEmpty) continue;
    final copy = guestCopyId(target, id);
    gameIds[id] = copy;
    if (accountGameIds.contains(copy)) continue;
    final source = _text(game['source_game_id']);
    final isLike = likedFolders.contains(_text(game['folder_id']));
    final held = ownGames.where((own) {
      if (_text(own['folder_id']) != folderId ||
          _text(own['source_game_id']) != source) {
        return false;
      }
      if (source.isEmpty) return _sameGame(own, game);
      // A like is a yes or no; a saved game can carry the guest's own notes.
      return isLike || !_hasOwnWork(game) || _sameGame(own, game);
    }).firstOrNull;
    if (held != null) {
      gameIds[id] = _text(held['id']);
      continue;
    }
    games.add({
      for (final column in kGuestGameColumns)
        if (game.containsKey(column)) column: game[column],
      'id': copy,
      'user_id': target,
      'folder_id': folderId,
    });
  }

  return (
    folders: folders,
    games: games,
    moved: {
      for (final id in guestFolders.keys) id: folderIds[id] ?? '',
      ...gameIds,
    },
  );
}

List<GuestRow> _lackingPins(
  List<GuestRow> guest,
  List<GuestRow> own,
  String target,
  Map<String, String> moved,
) {
  String pinKey(GuestRow pin) => '${pin['kind']}:${pin['target_id']}';
  // A pin to a folder or a saved game points at the account's copy.
  Object? follow(Object? value) => switch (value) {
    final String id => (moved[id] ?? '').isEmpty ? id : moved[id],
    final Map map => {for (final e in map.entries) e.key: follow(e.value)},
    final List list => [for (final item in list) follow(item)],
    _ => value,
  };
  final pinned = {for (final pin in own) pinKey(pin)};
  final pins = <GuestRow>[];
  for (final pin in guest) {
    // My Space's own first pins: the account got its own.
    final params = pin['params'];
    if (params is Map && params['seed'] != null && params['kept'] != true) {
      continue;
    }
    final targetId = pin['target_id'];
    // A pin to a starter folder that was not worth copying leads nowhere.
    if (moved[targetId] == '') continue;
    // Nor does one to a folder of the guest's that could not be read. Others'
    // folders and the built-in ones keep their ids.
    final isOwnFolder =
        pin['kind'] == 'folder' &&
        !(params is Map && params['subscribed'] == true) &&
        !_text(targetId).startsWith('__');
    if (isOwnFolder && !moved.containsKey(targetId)) continue;
    final row = {
      for (final column in const [
        'kind',
        'title',
        'subtitle',
        'sort_index',
        'open_count',
        'last_opened_at',
        'created_at',
      ])
        if (pin.containsKey(column)) column: pin[column],
      'user_id': target,
      'target_id': follow(targetId),
      'params': follow(params ?? const {}),
    };
    if (pinned.add(pinKey(row))) pins.add(row);
  }
  return pins;
}
