import 'dart:io';

import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart'
    show prepGameKey;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Downloaded players' Chess.com photos outside the profile screen.
///
/// The profile screen shows a Chess.com account's `avatar` (kept on the
/// account as [PrepAccount.avatarUrl], its bytes in CachedNetworkImage's
/// disk cache). Other screens reuse that copy and never fetch one:
///
/// * only for a side whose name IS a downloaded Chess.com account, in a game
///   from that download (`prep:` id, Chess.com game link);
/// * only from the bytes already on the device ([prepCachedPhotoFileProvider]);
/// * on screen only: share and export images keep the initials.

/// Every saved profile, for [prepDownloadedPhotoUrl]. Its own provider so a
/// test can stand profiles in without the device's `profiles.json`.
final prepDownloadedPhotoProfilesProvider = Provider<List<PrepProfile>>(
  (ref) => ref.watch(prepProfilesProvider).valueOrNull ?? const [],
);

/// The photo the profile screen holds for [playerName], when [games] are
/// downloaded Chess.com games in which [playerName] played under the exact
/// name of a downloaded Chess.com account. Null whenever the link is not
/// certain: another site's game, a name that only looks alike, two different
/// photos for one name, or an account whose games were deleted.
String? prepDownloadedPhotoUrl({
  required String playerName,
  required Iterable<GamesTourModel> games,
  required List<PrepProfile> profiles,
}) {
  final name = playerName.trim().toLowerCase();
  if (name.isEmpty || profiles.isEmpty) return null;
  // The profiles whose downloaded Chess.com games this player sat in.
  final owners = <String>{};
  for (final game in games) {
    final profileId = _prepProfileIdOf(game.gameId);
    if (profileId == null) continue;
    final sat =
        game.whitePlayer.name.trim().toLowerCase() == name ||
        game.blackPlayer.name.trim().toLowerCase() == name;
    if (!sat || !_isChessComGame(game.pgn)) continue;
    owners.add(profileId);
  }
  if (owners.isEmpty) return null;

  String? own;
  final others = <String>{};
  for (final profile in profiles) {
    for (final account in profile.accounts) {
      if (account.source != PrepSource.chesscom ||
          account.username.trim().toLowerCase() != name ||
          account.lastSyncAtMs == null ||
          account.downloadDeleted) {
        continue;
      }
      final url = account.avatarUrl?.trim();
      if (url == null || url.isEmpty) continue;
      if (owners.contains(profile.id)) {
        own ??= url;
      } else {
        others.add(url);
      }
    }
  }
  if (own != null) return own;
  // Another downloaded player (the opponent's own profile) is the same
  // Chess.com account; two different photos for it are not a certain link.
  return others.length == 1 ? others.single : null;
}

/// `prep:<profileId>:<row>` is a game from a profile's downloaded games.
String? _prepProfileIdOf(String gameId) {
  if (!gameId.startsWith('prep:')) return null;
  final rest = gameId.substring(5);
  final cut = rest.lastIndexOf(':');
  if (cut <= 0) return null;
  return rest.substring(0, cut);
}

bool _isChessComGame(String? pgn) {
  if (pgn == null || pgn.isEmpty) return false;
  final url = prepGameKey(pgn);
  if (url == null) return false;
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  return host == 'chess.com' || host.endsWith('.chess.com');
}

/// The photo's bytes as the device already holds them, or null. Reads
/// CachedNetworkImage's disk cache (keyed by URL) and never downloads:
/// a photo evicted, cleared or never fetched leaves the initials.
final prepCachedPhotoFileProvider = FutureProvider.autoDispose
    .family<File?, String>((ref, url) async {
      try {
        final cached = await DefaultCacheManager().getFileFromCache(url);
        final file = cached?.file;
        if (file == null || !await file.exists()) return null;
        return file;
      } catch (_) {
        return null;
      }
    });

/// Removes the cached Chess.com photos of [gone] from the device, unless an
/// account that keeps its downloaded games in [kept] still shows the same
/// photo. Called when a profile, an account or its downloaded games are
/// deleted, so no copy of the photo outlives the download.
Future<void> prepReleaseDownloadedPhotos(
  Iterable<PrepAccount> gone, {
  required Iterable<PrepProfile> kept,
  Future<void> Function(String url)? evict,
}) async {
  final stillShown = {
    for (final profile in kept)
      for (final account in profile.accounts)
        if (account.source == PrepSource.chesscom &&
            account.lastSyncAtMs != null &&
            !account.downloadDeleted)
          ?account.avatarUrl?.trim(),
  };
  final urls = {
    for (final account in gone)
      if (account.source == PrepSource.chesscom) ?account.avatarUrl?.trim(),
  }..removeWhere((url) => url.isEmpty || stillShown.contains(url));
  final remove = evict ?? (url) => DefaultCacheManager().removeFile(url);
  for (final url in urls) {
    try {
      await remove(url);
    } catch (_) {
      // A photo that cannot be removed now is evicted with the cache later.
    }
  }
}
