import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:chessever2/screens/tour_detail/about/event_pieces.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/services/fide_photo_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/switcher_layers.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Where a player's stored photo is, for the small faces of a crowd.
final storedPhotoUrlProvider = Provider.family<String, int>(
  (ref, fideId) => FidePhotoService.storedPhotoUrl(fideId),
);

/// One player on the wall.
class WallPlayer {
  const WallPlayer({
    required this.key,
    required this.card,
    required this.name,
    this.loved = false,
  });

  final String key;
  final PlayerCard card;
  final String name;
  final bool loved;
}

/// The places of [count] players on a wall of [size], the first in the
/// biggest: an even grid for a small field, else rows of four, five and six
/// with the crowd under them.
({List<Rect> places, Rect? crowd}) wallPlaces(int count, Size size) {
  final places = <Rect>[];
  void row(int n, double top, double height) {
    final width = size.width / n;
    for (var i = 0; i < n; i++) {
      places.add(Rect.fromLTWH(width * i, top, width, height));
    }
  }

  if (count <= 20) {
    var rows = 1;
    var closest = double.infinity;
    for (var r = 1; r <= math.max(1, count); r++) {
      final shape = (size.width / (count / r)) / (size.height / r);
      final off = (math.log(shape / .8)).abs();
      if (off < closest) {
        closest = off;
        rows = r;
      }
    }
    for (var r = 0; r < rows; r++) {
      final n = (count * (r + 1) / rows).round() - (count * r / rows).round();
      if (n > 0) row(n, size.height / rows * r, size.height / rows);
    }
    return (places: places, crowd: null);
  }
  // A tablet has the width for more of them in a row.
  final wide = size.width > size.height * 1.25 ? 2 : 1;
  var top = 0.0;
  for (final (n, share) in const [(4, .3), (5, .225), (6, .175)]) {
    row(n * wide, top, size.height * share);
    top += size.height * share;
  }
  return (
    places: places,
    crowd: Rect.fromLTRB(0, top, size.width, size.height),
  );
}

/// Everyone who is coming, the highest rated in the biggest places.
class EventWall extends StatelessWidget {
  const EventWall({
    super.key,
    required this.players,
    required this.onPlayer,
    required this.onEveryone,
  });

  /// Highest rated first.
  final List<WallPlayer> players;
  final ValueChanged<WallPlayer> onPlayer;

  /// The list of all of them, from the words that close the small faces.
  final VoidCallback onEveryone;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final (:places, :crowd) = wallPlaces(players.length, box.biggest);
      final shown = math.min(places.length, players.length);
      return Stack(
        children: [
          for (var i = 0; i < shown; i++)
            Positioned.fromRect(
              rect: places[i].deflate(.75),
              child: Semantics(
                button: true,
                label: players[i].card.name,
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: () => onPlayer(players[i]),
                  child: EventFace(
                    player: players[i].card,
                    name: players[i].name,
                    note: players[i].card.rating > 0
                        ? '${players[i].card.rating}'
                        : '',
                    loved: players[i].loved,
                  ),
                ),
              ),
            ),
          if (crowd != null)
            Positioned.fromRect(
              rect: crowd,
              child: _Crowd(
                players: players.sublist(shown),
                onPlayer: onPlayer,
                onEveryone: onEveryone,
              ),
            ),
        ],
      );
    },
  );
}

/// Small faces, and only faces: a player without a photo is left out here.
class _Crowd extends ConsumerStatefulWidget {
  const _Crowd({
    required this.players,
    required this.onPlayer,
    required this.onEveryone,
  });

  final List<WallPlayer> players;
  final ValueChanged<WallPlayer> onPlayer;
  final VoidCallback onEveryone;

  @override
  ConsumerState<_Crowd> createState() => _CrowdState();
}

class _CrowdState extends ConsumerState<_Crowd> {
  /// Players whose photo has arrived, in the order they are drawn.
  final _here = <(WallPlayer, ImageProvider)>[];
  var _next = 0;
  final _active = <WallPlayer, (ImageStream, ImageStreamListener)>{};
  var _wanted = 0;
  var _asked = false;

  static const _atOnce = 6;

  /// How far down the list photos are looked for.
  static const _reach = 60;

  @override
  void didUpdateWidget(_Crowd old) {
    super.didUpdateWidget(old);
    final oldKeys = [for (final p in old.players) p.key];
    final newKeys = [for (final p in widget.players) p.key];
    if (!listEquals(oldKeys, newKeys)) {
      _cancelActive();
      _here.clear();
      _next = 0;
      _wanted = 0;
      _asked = false;
    }
  }

  @override
  void dispose() {
    _cancelActive();
    super.dispose();
  }

  void _cancelActive() {
    for (final (stream, listener) in _active.values) {
      stream.removeListener(listener);
    }
    _active.clear();
  }

  void _want(int cells) {
    if (cells == _wanted) return;
    _wanted = cells;
    scheduleMicrotask(_fill);
  }

  void _fill() {
    final last = math.min(widget.players.length, _reach);
    while (mounted &&
        _active.length < _atOnce &&
        _here.length + _active.length < _wanted &&
        _next < last) {
      final player = widget.players[_next++];
      final id = player.card.fideId;
      if (id == null || id <= 0) continue;
      if (FidePhotoService.isConfirmedAbsent('$id')) continue;
      final String url =
          FidePhotoService.cachedPhotoUrl('$id') ??
          ref.read(storedPhotoUrlProvider(id));
      final photo = ResizeImage(CachedNetworkImageProvider(url), width: 150);
      _load(player, photo);
    }
    // Everybody was asked for and there are fewer photos than places: the
    // ones there are share the room.
    if (mounted && !_asked && _next >= last && _active.isEmpty) {
      setState(() => _asked = true);
    }
  }

  void _load(WallPlayer player, ImageProvider photo) {
    final stream = photo.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    void done(bool arrived) {
      final entry = _active.remove(player);
      if (entry == null) return;
      entry.$1.removeListener(entry.$2);
      if (!mounted) return;
      if (arrived) setState(() => _here.add((player, photo)));
      _fill();
    }

    listener = ImageStreamListener((info, _) {
      info.dispose();
      done(true);
    }, onError: (_, _) => done(false));
    _active[player] = (stream, listener);
    stream.addListener(listener);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth;
      final height = box.maxHeight;
      final photos = _asked
          ? _here.length
          : math.min(widget.players.length, _reach);
      if (_asked && photos < 6) {
        return Center(
          child: TextButton(
            onPressed: widget.onEveryone,
            child: Text(
              'and ${widget.players.length} more players',
              style: AppTypography.textSmMedium.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ),
        );
      }
      // Large enough to know a face by, and to hit one.
      var rows = math.max(1, (height / 52).round());
      var columns = math.max(1, (width / (height / rows)).round());
      // The last two places are the words that name the rest.
      while (rows > 1 && rows * columns - 2 > photos) {
        rows--;
        columns = math.max(
          1,
          math.min((width / (height / rows) * 1.1).round(), photos ~/ rows),
        );
      }
      final faces = math.max(1, rows * columns - 2);
      final more = widget.players.length - math.min(faces, photos);
      if (!_asked) _want(faces);
      final cell = Size(width / columns, height / rows);
      return Stack(
        children: [
          Positioned(
            left: cell.width * (columns - 2) + .5,
            right: 0,
            top: cell.height * (rows - 1) + .5,
            height: cell.height - 1,
            child: Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onEveryone,
                child: Center(
                  child: Text(
                    'and $more more',
                    maxLines: 1,
                    style: AppTypography.textSmMedium.copyWith(
                      color: context.colors.accentText,
                    ),
                  ),
                ),
              ),
            ),
          ),
          for (var i = 0; i < faces; i++)
            Positioned(
              left: cell.width * (i % columns) + .5,
              top: cell.height * (i ~/ columns) + .5,
              width: cell.width - 1,
              height: cell.height - 1,
              child: AnimatedSwitcher(
                layoutBuilder: switcherStack,
                duration: const Duration(milliseconds: 260),
                child: i < _here.length
                    ? GestureDetector(
                        key: ValueKey(_here[i].$1.key),
                        onTap: () => widget.onPlayer(_here[i].$1),
                        child: Image(
                          image: _here[i].$2,
                          width: cell.width,
                          height: cell.height,
                          fit: BoxFit.cover,
                          alignment: const Alignment(0, -.6),
                          excludeFromSemantics: true,
                        ),
                      )
                    : SizedBox.expand(
                        child: ColoredBox(color: context.colors.surface),
                      ),
              ),
            ),
        ],
      );
    },
  );
}
