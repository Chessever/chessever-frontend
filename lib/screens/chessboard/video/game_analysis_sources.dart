import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../providers/local_game_videos_provider.dart';
import '../../tour_detail/games_tour/models/games_tour_model.dart';
import 'video_stream.dart';

typedef GameVideoLookup = ({String gameId, String? pgn});

/// How long a finished game keeps its live broadcasts in full view.
const broadcastStackDelay = Duration(hours: 1);

/// When a finished broadcast game's live streams fold behind one mark, or
/// null while it is in play (and for games with no event streams).
///
/// The last move is the end of the game. A row with no move time carries the
/// scheduled day in [GamesTourModel.lastMoveTime] instead, which says nothing
/// about the end; such a game folds from the day after it was played.
DateTime? broadcastStackTime(GamesTourModel game) {
  if (game.source != GameSource.supabase || !game.gameStatus.isFinished) {
    return null;
  }
  final moved = game.lastMoveTime;
  if (moved != null && moved != game.gameDay && moved != game.dateStart) {
    return moved.add(broadcastStackDelay);
  }
  final day = game.gameDay ?? game.dateStart;
  if (day == null) return null;
  return DateTime(day.year, day.month, day.day + 1);
}

/// Remote authors remain distinct. A remote copy of an attached segment wins,
/// since discovery can carry richer author/avatar/follow metadata.
///
/// Discovery only adds videos, so a failed lookup is silent: the board keeps
/// the game's attached videos and says nothing, as round streams do.
///
/// [added] are the videos the reader added on this device: on the game at
/// once, whatever the lookup is doing, and shown like every other video.
List<EventVideoStream> gameAnalysisStreams(
  GamesTourModel game,
  AsyncValue<List<Map<String, dynamic>>> discovery, {
  List<LocalGameVideo>? added,
}) {
  final remote = EventVideoStream.readList(
    withLocalGameVideos(
      discovery.isLoading || discovery.hasError
          ? const []
          : discovery.valueOrNull ?? const [],
      added,
    ),
  );
  final urls = remote.map((stream) => stream.source.url).toSet();
  return [
    ...remote,
    for (final stream in game.collectionVideoStreams)
      if (urls.add(stream.source.url)) stream,
  ];
}
