import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/youtube_video.dart';

/// A YouTube video the reader added to a game: a live stream or an analysis.
/// It is on the game on this device at once, exactly like every other video
/// there, and also sent to ChessEver for review (Gamebase); once approved it
/// is on the game for everyone.
@immutable
class LocalGameVideo {
  const LocalGameVideo({
    required this.youtubeId,
    required this.url,
    required this.authorName,
    required this.addedAt,
  });

  final String youtubeId;

  /// The normalized watch URL, playback settings included.
  final String url;

  /// The channel's name (from YouTube), else the reader's own.
  final String authorName;
  final DateTime addedAt;

  /// The stream the board shows, in the shape Gamebase sends its own videos
  /// in, so nothing tells it apart. No language: like a Gamebase video with
  /// none, it reads as English.
  Map<String, dynamic> toStream() => {
    'id': 'local-$youtubeId',
    'kind': 'analysis',
    'provider': 'youtube',
    'url': url,
    'label': authorName,
    'authorName': authorName,
    'publishedAt': addedAt.toUtc().toIso8601String(),
  };

  Map<String, dynamic> toJson() => {
    'youtubeId': youtubeId,
    'url': url,
    'authorName': authorName,
    'addedAt': addedAt.toUtc().toIso8601String(),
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
      final video = YoutubeVideo.parse(url);
      return LocalGameVideo(
        youtubeId: video.id,
        url: video.url.toString(),
        authorName: name.trim(),
        addedAt: at,
      );
    } on FormatException {
      return null;
    }
  }
}

/// Where a game's added videos are kept on the device: its ChessEver id,
/// else (a PGN with no id) a hash of its PGN.
String localGameVideoKey({required String gameId, String? pgn}) {
  if (gameId.isNotEmpty) return gameId;
  final text = pgn?.trim() ?? '';
  if (text.isEmpty) return '';
  return 'pgn:${sha1.convert(utf8.encode(text)).toString()}';
}

/// The reader's added videos by game ([localGameVideoKey]), newest first,
/// kept in SharedPreferences.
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
      /* Kept for this session; the next add tries again. */
    }
  }

  /// Adds [video] to [gameKey]; adding the same video again moves it first.
  Future<void> add(String gameKey, LocalGameVideo video) async {
    if (gameKey.isEmpty) return;
    final current = state[gameKey] ?? const <LocalGameVideo>[];
    final videos = [
      video,
      for (final other in current)
        if (other.youtubeId != video.youtubeId) other,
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
  final ids = {for (final video in local) video.youtubeId};
  String? idOf(Object? url) {
    if (url is! String) return null;
    try {
      return YoutubeVideo.parse(url).id;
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
