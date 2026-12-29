import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

import 'memorial_player_about.dart';

/// A current player's published life story, as chessever.com shows it on the
/// player's About page. Memorial players have theirs bundled instead.
class PlayerBiography {
  const PlayerBiography({
    required this.about,
    this.birthDate,
    this.titleYear,
    this.peakRating,
    this.peakMonth,
  });

  /// The same record a Memorial biography has: summary, achievements, sources.
  final MemorialPlayerAbout about;

  /// As precise as its source: `1990-11-30`, `1990-11` or `1990`.
  final String? birthDate;

  /// When FIDE awarded the player's current title.
  final String? titleYear;
  final int? peakRating;

  /// As `YYYY-MM`.
  final String? peakMonth;

  /// Null when the player has no biography yet.
  static PlayerBiography? fromJson(Map<String, dynamic> json) {
    final raw = json['about'];
    if (raw is! Map<String, dynamic>) return null;
    final about = MemorialPlayerAbout.fromJson(raw);
    if (about.summary.isEmpty) return null;
    final peak = json['peakClassical'];
    final rating = peak is Map ? peak['rating'] : null;
    return PlayerBiography(
      about: about,
      birthDate: _text(raw['birthDate']) ?? _text(json['birthYear']),
      titleYear: _text(raw['titleYear']),
      peakRating: rating is num && rating > 0 ? rating.round() : null,
      peakMonth: peak is Map ? _text(peak['month']) : null,
    );
  }
}

/// The published biography by FIDE ID, or null when there is none or it could
/// not be read: the profile then simply has no About tab.
final playerBiographyProvider = FutureProvider.autoDispose
    .family<PlayerBiography?, int>((ref, fideId) async {
      // An answer lasts for the session; a failed request is tried again the
      // next time the profile opens.
      final link = ref.keepAlive();
      try {
        final response = await http
            .get(
              Uri.https(
                'chessever.com',
                '/api/chess-players/player/$fideId/editorial',
              ),
              headers: {'Accept': 'application/json'},
            )
            .timeout(const Duration(seconds: 10));
        if (response.statusCode == 404) return null;
        if (response.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes));
          if (decoded is Map<String, dynamic>) {
            return PlayerBiography.fromJson(decoded);
          }
          return null;
        }
      } catch (error) {
        debugPrint('[Player biography] $fideId unavailable: $error');
      }
      link.close();
      return null;
    });

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}
