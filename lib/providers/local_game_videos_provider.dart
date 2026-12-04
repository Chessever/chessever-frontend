import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/chessboard/video/video_stream.dart';
import '../screens/tour_detail/games_tour/models/games_tour_model.dart';

/// A video the reader added to a game: a YouTube video or live stream, or a
/// Twitch or Kick channel's live stream. It is on the game on this device at
/// once, exactly like every other video there. A YouTube video on a game
/// ChessEver provides ([gameVideoSendsForReview]) is also sent to ChessEver
/// for review; once approved it is on the game for everyone (ChessEver's
/// review takes YouTube only). Everything else never leaves the device.
@immutable
class LocalGameVideo {
  const LocalGameVideo({
    required this.videoId,
    required this.url,
    required this.authorName,
    required this.addedAt,
    this.unsent = false,
  });

  /// The video on its platform ([localVideoIdOf]): a YouTube video's id, or
  /// `twitch-<channel>` / `kick-<channel>`.
  final String videoId;

  /// The normalized watch URL, playback settings included.
  final String url;

  /// The channel's name: as YouTube gives it (else "YouTube"), or a Twitch
  /// or Kick channel's own name.
  final String authorName;
  final DateTime addedAt;

  /// Still to be sent to ChessEver for review: the first send failed (no
  /// account yet, offline, a live game with no moves yet). The board sends
  /// it again, quietly, the next time the game is open.
  final bool unsent;

  LocalGameVideo copyWith({bool? unsent}) => LocalGameVideo(
    videoId: videoId,
    url: url,
    authorName: authorName,
    addedAt: addedAt,
    unsent: unsent ?? this.unsent,
  );

  /// Where the video plays: YouTube, Twitch or Kick.
  VideoPlatform get platform => VideoSource.parse(url).platform;

  /// Whether ChessEver's review takes this video: YouTube only.
  bool get reviewable => platform == VideoPlatform.youtube;

  /// The stream the board shows, in the shape Gamebase sends its own videos
  /// in, so nothing tells it apart. No language: like a Gamebase video with
  /// none, it reads as English.
  Map<String, dynamic> toStream() => {
    'id': '$_localIdPrefix$videoId',
    'kind': 'analysis',
    'provider': platform.name,
    'url': url,
    'label': authorName,
    'authorName': authorName,
    'publishedAt': addedAt.toUtc().toIso8601String(),
  };

  Map<String, dynamic> toJson() => {
    'url': url,
    'authorName': authorName,
    'addedAt': addedAt.toUtc().toIso8601String(),
    if (unsent) 'unsent': true,
  };

  static LocalGameVideo? tryParse(Object? json) {
    if (json is! Map) return null;
    final url = json['url'];
    final name = json['authorName'];
    final at = DateTime.tryParse('${json['addedAt']}');
    if (url is! String ||
        name is! String ||
        name.trim().isEmpty ||
        at == null) {
      return null;
    }
    try {
      final source = VideoSource.parse(url, strict: true);
      return LocalGameVideo(
        videoId: localVideoIdOf(source),
        url: source.url.toString(),
        authorName: name.trim(),
        addedAt: at,
        unsent: json['unsent'] == true,
      );
    } on FormatException {
      return null;
    }
  }
}

const _localIdPrefix = 'local-';

/// A video's id among the reader's added ones: a YouTube video's own id (as
/// every build before Twitch and Kick stored it), `twitch-<channel>` or
/// `kick-<channel>`.
String localVideoIdOf(VideoSource source) => switch (source.platform) {
  VideoPlatform.youtube => source.id,
  VideoPlatform.twitch ||
  VideoPlatform.kick => '${source.platform.name}-${source.id}',
};

/// Whether the stream [id] is a video the reader added on this device
/// ([LocalGameVideo.toStream]).
bool isLocalGameVideoId(String id) => id.startsWith(_localIdPrefix);

/// Whether a video added to [game] is also sent to ChessEver for review.
/// Only public games, which ChessEver itself provides: broadcasts, the
/// Gamebase and TWIC archive (event, home and player pages), and collection
/// games, whatever the collection's access. A reader's own games (Prep
/// downloads, imported PGN, Library databases, likes and saved copies, the
/// board editor, a line explored on the opening explorer) are private: their
/// videos stay on the device, and neither the video nor the game is ever
/// sent ([gameVideoRemoteLookup] keeps the board's video lookup off them
/// too).
bool gameVideoSendsForReview(GamesTourModel game) {
  // A collection is public whatever its access: like a broadcast game.
  if (game.isCollectionGame) return game.gameId.isNotEmpty;
  return switch (game.source) {
    GameSource.supabase => game.gameId.isNotEmpty,
    GameSource.gamebase || GameSource.twic => true,
    GameSource.openingExplorer ||
    GameSource.boardEditor ||
    GameSource.savedAnalysis ||
    GameSource.localAnalysis => false,
  };
}

/// What the board asks Gamebase for when it looks up a game's videos. A
/// ChessEver game is named by its id (and its PGN once finished, or for an
/// archive game). A private game sends nothing: no lookup at all, except a
/// saved copy of a ChessEver game, which asks by that game's public id only.
({String gameId, String? pgn}) gameVideoRemoteLookup(GamesTourModel game) {
  if (gameVideoSendsForReview(game)) {
    return (
      gameId: game.gameId,
      pgn: game.gameStatus.isFinished || game.source != GameSource.supabase
          ? game.pgn
          : null,
    );
  }
  final source = game.sourceGameId?.trim() ?? '';
  if (game.source == GameSource.savedAnalysis && source.isNotEmpty) {
    return (gameId: source, pgn: null);
  }
  return (gameId: '', pgn: null);
}

/// Where a game's added videos are kept on the device. A ChessEver game:
/// its id. A private game: its players and its moves
/// ([privateGameVideoKey]), which hold when its list is rebuilt, its row
/// renumbered or it is opened again later, and which a reader's notes and
/// variations do not change. A game with no moves yet: its id.
String localGameVideoKeyFor(GamesTourModel game) {
  if (gameVideoSendsForReview(game)) return game.gameId;
  final pgn = game.pgn;
  if (pgn != null) {
    final key = privateGameVideoKey(pgn);
    if (key != null) return key;
  }
  return game.gameId;
}

final _comment = RegExp(r'\{[^}]*\}|;[^\n]*');
final _nag = RegExp(r'\$\d+');
final _number = RegExp(r'^\d+\.+$|^\d+\.+');
final _result = RegExp(r'^(1-0|0-1|1/2-1/2|\*)$');
final _tag = RegExp(r'^\[(\w+)\s+"((?:[^"\\]|\\.)*)"\]\s*$', multiLine: true);

/// `pgn:<sha1>` of a game's players, start and main-line moves; null when
/// the PGN has no move.
@visibleForTesting
String? privateGameVideoKey(String pgn) {
  final tags = <String, String>{};
  for (final match in _tag.allMatches(pgn)) {
    tags.putIfAbsent(match.group(1)!, () => match.group(2)!.trim());
  }
  final body = pgn.replaceAll(_tag, '').replaceAll(_comment, ' ');
  // The main line: everything outside parentheses (variations nest).
  final main = StringBuffer();
  var depth = 0;
  for (final char in body.split('')) {
    if (char == '(') {
      depth++;
    } else if (char == ')') {
      if (depth > 0) depth--;
    } else if (depth == 0) {
      main.write(char);
    }
  }
  final moves = [
    for (final raw
        in main.toString().replaceAll(_nag, ' ').split(RegExp(r'\s+')))
      if (raw.isNotEmpty && !_result.hasMatch(raw))
        raw.replaceFirst(_number, ''),
  ].where((move) => move.isNotEmpty).toList();
  if (moves.isEmpty) return null;
  final identity = [
    tags['White'] ?? '',
    tags['Black'] ?? '',
    tags['FEN'] ?? '',
    moves.join(' '),
  ].join('\n');
  return 'pgn:${sha1.convert(utf8.encode(identity))}';
}

/// The reader's added videos by game ([localGameVideoKeyFor]), newest
/// first, kept in SharedPreferences.
class LocalGameVideosNotifier
    extends StateNotifier<Map<String, List<LocalGameVideo>>> {
  LocalGameVideosNotifier() : super(const {}) {
    _load();
  }

  static const storageKey = 'local_game_videos_v1';

  /// At most this many games keep added videos; the oldest go first.
  static const maxGames = 300;
  static const maxPerGame = 20;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null || !mounted) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final loaded = <String, List<LocalGameVideo>>{
        for (final entry in decoded.entries)
          if (entry.key is String && entry.value is List)
            entry.key as String: [
              for (final item in entry.value as List)
                ?LocalGameVideo.tryParse(item),
            ],
      }..removeWhere((_, videos) => videos.isEmpty);
      // An add made before the file was read wins.
      if (mounted) state = {...loaded, ...state};
    } catch (_) {
      /* A broken file starts empty; adds still work. */
    }
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        storageKey,
        jsonEncode({
          for (final entry in state.entries)
            entry.key: [for (final video in entry.value) video.toJson()],
        }),
      );
    } catch (_) {
      /* Kept for this session; the next change tries again. */
    }
  }

  /// Adds [video] to [gameKey]; adding the same video again moves it first.
  Future<void> add(String gameKey, LocalGameVideo video) async {
    if (gameKey.isEmpty) return;
    final current = state[gameKey] ?? const <LocalGameVideo>[];
    final videos = [
      video,
      for (final other in current)
        if (other.videoId != video.videoId) other,
    ].take(maxPerGame).toList();
    final next = {...state}..remove(gameKey);
    next[gameKey] = videos;
    // Games most recently added to are last; trim from the front.
    while (next.length > maxGames) {
      next.remove(next.keys.first);
    }
    state = next;
    await _save();
  }

  /// Records whether [videoId] on [gameKey] still has to be sent.
  Future<void> setUnsent(String gameKey, String videoId, bool unsent) async {
    final current = state[gameKey];
    if (current == null) return;
    var changed = false;
    final videos = [
      for (final video in current)
        if (video.videoId == videoId && video.unsent != unsent)
          () {
            changed = true;
            return video.copyWith(unsent: unsent);
          }()
        else
          video,
    ];
    if (!changed) return;
    state = {...state, gameKey: videos};
    await _save();
  }
}

final localGameVideosProvider =
    StateNotifierProvider<
      LocalGameVideosNotifier,
      Map<String, List<LocalGameVideo>>
    >((ref) => LocalGameVideosNotifier());

/// Gamebase's videos for a game with the reader's added ones in. An added
/// video Gamebase also sends (theirs pending review, or approved) is shown
/// once, as the one added here, so it never changes under the reader.
List<Map<String, dynamic>> withLocalGameVideos(
  List<Map<String, dynamic>> remote,
  List<LocalGameVideo>? local,
) {
  if (local == null || local.isEmpty) return remote;
  final ids = {for (final video in local) video.videoId};
  String? idOf(Object? url) {
    if (url is! String) return null;
    try {
      return localVideoIdOf(VideoSource.parse(url));
    } on FormatException {
      return null;
    }
  }

  return [
    for (final video in local) video.toStream(),
    for (final stream in remote)
      if (!ids.contains(idOf(stream['url']))) stream,
  ];
}

/// The first video link in [text] the board can play: a YouTube video or
/// live stream, or a Twitch or Kick channel. A pasted link, share text with
/// a link in it, or a link without its scheme ("youtu.be/…", "twitch.tv/…").
VideoSource? videoLinkIn(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  VideoSource? parse(String candidate) {
    try {
      return VideoSource.parse(candidate, strict: true);
    } on FormatException {
      return null;
    }
  }

  final whole = parse(trimmed);
  if (whole != null) return whole;
  // The host must start the link (never "fakeyoutube.com"), and a sentence's
  // closing punctuation is not part of it.
  final match = RegExp(
    r'(?:^|[\s(<"])((?:https?://)?(?:www\.|m\.)?(?:youtube\.com|youtu\.be|youtube-nocookie\.com|twitch\.tv|kick\.com)/[^\s<>"]+)',
    caseSensitive: false,
  ).firstMatch(trimmed);
  var link = match?.group(1);
  if (link == null) return null;
  link = link.replaceFirst(RegExp(r'[.,;:!?)\]]+$'), '');
  // These sites are https; an http:// copy reads as the same video.
  link = link.replaceFirst(
    RegExp(r'^http://', caseSensitive: false),
    'https://',
  );
  return parse(link.startsWith('http') ? link : 'https://$link');
}
