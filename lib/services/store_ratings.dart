import 'dart:convert';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

/// One store's public US average and how many people rated the app there.
typedef StoreRating = ({double score, int count});

/// A store without a verified average is null, and then never shown.
typedef StoreRatings = ({StoreRating? appStore, StoreRating? googlePlay});

const StoreRatings kNoStoreRatings = (appStore: null, googlePlay: null);

/// The website's relay reads both store listings and refreshes them daily,
/// so new reviews show up here without an app release.
final Uri _ratingsUrl = Uri.https('chessever.com', '/_rankings/app-ratings');

final storeRatingsProvider = FutureProvider<StoreRatings>((ref) async {
  final client = http.Client();
  ref.onDispose(client.close);
  try {
    final response = await client
        .get(_ratingsUrl)
        .timeout(const Duration(seconds: 5));
    if (response.statusCode != 200) return kNoStoreRatings;
    return parseStoreRatings(response.body);
  } catch (_) {
    // A paywall without stars is fine. One with made-up stars is not.
    return kNoStoreRatings;
  }
});

StoreRatings parseStoreRatings(String body) {
  final Map<String, dynamic> json;
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return kNoStoreRatings;
    json = decoded;
  } on FormatException {
    return kNoStoreRatings;
  }
  StoreRating? read(String store) {
    final score = json[store];
    final count = json['${store}Count'];
    if (score is! num || count is! int) return null;
    if (score < 1 || score > 5 || count < 1) return null;
    return (score: score.toDouble(), count: count);
  }

  return (appStore: read('ios'), googlePlay: read('android'));
}
