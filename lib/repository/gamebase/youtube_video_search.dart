import 'dart:convert';

import 'package:flutter/foundation.dart';

// Gamebase uses these headers to generate and rank the query. Movetext and
// personal annotations belong to the submission, not the search request.
String youtubeSearchPgnHeaders(String pgn) {
  final headers = <String, String>{};
  for (final line in LineSplitter.split(pgn)) {
    final tag = line.trim();
    if (tag.isEmpty || tag.startsWith('%')) continue;
    final match = _pgnTag.firstMatch(tag);
    if (match == null) break;
    final name = match.group(1)!;
    if (_searchTags.contains(name) && tag.length <= 500) {
      headers.putIfAbsent(name, () => tag);
    }
    if (headers.length == _searchTags.length) break;
  }
  return headers.values.join('\n');
}

final _pgnTag = RegExp(r'^\[(\w+)[ \t]+"(?:[^"\\]|\\.)*"[ \t]*\]$');
const _searchTags = {'White', 'Black', 'Event', 'Date', 'Round'};

/// One YouTube video from Gamebase's search (1.22.0,
/// `POST /api/collections/videos/search`). Gamebase has already dropped
/// streams, premieres, Shorts and videos that cannot be embedded.
@immutable
class YoutubeSearchVideo {
  const YoutubeSearchVideo({
    required this.id,
    required this.url,
    required this.title,
    required this.channelTitle,
    this.publishedAt,
    this.durationSeconds,
    this.viewCount,
    this.thumbnailUrl,
    this.language,
  });

  final String id;
  final String url;
  final String title;
  final String channelTitle;
  final DateTime? publishedAt;
  final int? durationSeconds;
  final int? viewCount;
  final String? thumbnailUrl;

  /// Spoken language as the owner set it ("en", "pt-BR"), when they did.
  final String? language;

  static final _id = RegExp(r'^[\w-]{11}$');
  static final _language = RegExp(r'^[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*$');

  /// Null for a row this build cannot use.
  static YoutubeSearchVideo? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final title = json['title'];
    if (id is! String || !_id.hasMatch(id) || title is! String) return null;
    final thumbnail = json['thumbnailUrl'];
    final language = json['language'];
    final published = json['publishedAt'];
    return YoutubeSearchVideo(
      id: id,
      // Built here rather than trusted: the submit takes any YouTube URL,
      // and this one is always the plain video.
      url: 'https://youtu.be/$id',
      title: title,
      channelTitle: json['channelTitle'] is String
          ? json['channelTitle'] as String
          : '',
      publishedAt: published is String
          ? DateTime.tryParse(published)?.toLocal()
          : null,
      durationSeconds: _nonnegativeInt(json['durationSeconds']),
      viewCount: _nonnegativeInt(json['viewCount']),
      thumbnailUrl:
          thumbnail is String && thumbnail.startsWith('https://i.ytimg.com/')
          ? thumbnail
          : 'https://i.ytimg.com/vi/$id/mqdefault.jpg',
      language: language is String && _language.hasMatch(language)
          ? language
          : null,
    );
  }

  static int? _nonnegativeInt(Object? value) =>
      value is int && value >= 0 ? value : null;
}

/// What Gamebase searched (the reader's words, or the game's players and
/// event) and what it found.
typedef YoutubeSearchAnswer = ({String query, List<YoutubeSearchVideo> items});

YoutubeSearchAnswer readYoutubeSearchAnswer(Object? data, String? asked) {
  final map = data is Map ? data : const {};
  final items = map['items'];
  return (
    query: map['query'] is String ? map['query'] as String : (asked ?? ''),
    items: [
      if (items is List)
        for (final row in items) ?YoutubeSearchVideo.tryParse(row),
    ],
  );
}
