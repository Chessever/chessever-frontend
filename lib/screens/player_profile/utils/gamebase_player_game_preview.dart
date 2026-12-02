import 'package:chessever2/screens/gamebase/models/gamebase_player.dart';
import 'package:chessever2/screens/library/utils/gamebase_pgn_builder.dart';
import 'package:chessever2/screens/player_profile/utils/player_game_recency.dart';
import 'package:chessever2/screens/player_profile/utils/twic_event_identity.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/chess_title_utils.dart';

/// Convert a player-games endpoint row to GamesTourModel.
GamesTourModel gamebasePlayerGamePreview(
  Map<String, dynamic> row, {
  Map<String, GamebasePlayer> gamebasePlayersById = const {},
  GameSource source = GameSource.twic,
}) {
  final id = (row['id']?.toString().trim());
  final safeId = (id != null && id.isNotEmpty) ? id : 'unknown';
  final result = row['result']?.toString() ?? '*';
  final timeControl = row['timeControl']?.toString();
  final date = DateTime.tryParse(row['date']?.toString() ?? '');
  final eco = row['eco']?.toString();
  final opening = row['opening']?.toString();
  final variation = row['variation']?.toString();
  final event = (row['event']?.toString() ?? 'Gamebase').trim();

  final whiteName =
      (row['white']?.toString() ?? row['whiteName']?.toString() ?? 'White')
          .trim();
  final blackName =
      (row['black']?.toString() ?? row['blackName']?.toString() ?? 'Black')
          .trim();

  final whitePlayerId = row['whitePlayerId']?.toString().trim();
  final blackPlayerId = row['blackPlayerId']?.toString().trim();
  final whitePlayer = (whitePlayerId != null && whitePlayerId.isNotEmpty)
      ? gamebasePlayersById[whitePlayerId]
      : null;
  final blackPlayer = (blackPlayerId != null && blackPlayerId.isNotEmpty)
      ? gamebasePlayersById[blackPlayerId]
      : null;
  final rowFen =
      row['fen']?.toString() ??
      row['finalFen']?.toString() ??
      row['positionFen']?.toString();
  final rowLastMove = row['lastMove']?.toString();
  final rowSite = row['site']?.toString();
  final whiteEloRaw = (row['whiteElo'] as num?)?.toInt() ?? 0;
  final blackEloRaw = (row['blackElo'] as num?)?.toInt() ?? 0;

  // TWIC broadcast games carry a per-pairing label in `event`
  // ("Round 6: A - B") and the real parent event only in the `site` Lichess
  // broadcast slug. Recover the canonical event name (same logic the other
  // TWIC builders + library use) so cards show the event, not the round, and
  // games group under one event instead of one-per-pairing.
  final canonicalEvent = canonicalTwicEventFromGamebaseRow(row, event);
  final canonicalTourId =
      (row['tour_id']?.toString() ??
              row['tournament_id']?.toString() ??
              canonicalEvent)
          .trim();

  final pgn = buildHeaderOnlyPgn(
    whiteName: whiteName,
    blackName: blackName,
    result: result,
    event: canonicalEvent,
    site: rowSite,
    date: date,
    eco: eco,
    opening: opening,
    variation: variation,
    fen: rowFen,
  );

  final whiteCard = PlayerCard(
    name: whiteName,
    federation: '',
    title: ChessTitleUtils.listRowTitle(
      row,
      isWhite: true,
      fallback: whitePlayer?.title,
    ),
    rating: whiteEloRaw > 0
        ? whiteEloRaw
        : _ratingFor(whitePlayer, timeControl),
    countryCode: (row['whiteFed']?.toString().trim().isNotEmpty ?? false)
        ? row['whiteFed'].toString().trim()
        : (whitePlayer?.fed ?? ''),
    team: null,
    fideId:
        int.tryParse(row['whiteFideId']?.toString() ?? '') ??
        int.tryParse(whitePlayer?.fideId ?? ''),
    gamebasePlayerId: (whitePlayerId != null && whitePlayerId.isNotEmpty)
        ? whitePlayerId
        : whitePlayer?.id,
  );

  final blackCard = PlayerCard(
    name: blackName,
    federation: '',
    title: ChessTitleUtils.listRowTitle(
      row,
      isWhite: false,
      fallback: blackPlayer?.title,
    ),
    rating: blackEloRaw > 0
        ? blackEloRaw
        : _ratingFor(blackPlayer, timeControl),
    countryCode: (row['blackFed']?.toString().trim().isNotEmpty ?? false)
        ? row['blackFed'].toString().trim()
        : (blackPlayer?.fed ?? ''),
    team: null,
    fideId:
        int.tryParse(row['blackFideId']?.toString() ?? '') ??
        int.tryParse(blackPlayer?.fideId ?? ''),
    gamebasePlayerId: (blackPlayerId != null && blackPlayerId.isNotEmpty)
        ? blackPlayerId
        : blackPlayer?.id,
  );

  return GamesTourModel(
    gameId: safeId,
    source: source,
    whitePlayer: whiteCard,
    blackPlayer: blackCard,
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.fromString(result),
    roundId: playerProfileRoundLabel(row, fallback: 'twic_profile'),
    roundSlug: playerProfileRoundLabel(
      row,
      fallback: (eco != null && eco.trim().isNotEmpty)
          ? eco.trim()
          : (timeControl ?? ''),
    ),
    tourId: canonicalTourId.isNotEmpty ? canonicalTourId : canonicalEvent,
    tourSlug: canonicalEvent,
    lastMove: rowLastMove,
    fen: rowFen,
    pgn: pgn,
    lastMoveTime: date,
    eco: (eco != null && eco.trim().isNotEmpty) ? eco.trim() : null,
    openingName: (opening != null && opening.trim().isNotEmpty)
        ? opening.trim()
        : null,
    timeControl: timeControl,
    isOnline: row['isOnline'] == true,
  );
}

int _ratingFor(GamebasePlayer? player, String? timeControl) {
  if (player == null) return 0;
  final tc = (timeControl ?? '').toUpperCase();
  switch (tc) {
    case 'RAPID':
      return player.ratingRapid ?? player.highestRating ?? 0;
    case 'BLITZ':
      return player.ratingBlitz ?? player.highestRating ?? 0;
    case 'CLASSICAL':
    default:
      return player.ratingClassical ?? player.highestRating ?? 0;
  }
}

String? twicRowText(Map<String, dynamic> row, String key) {
  final value = row[key]?.toString().trim();
  return (value == null || value.isEmpty || value == '?') ? null : value;
}

String canonicalTwicEventFromGamebaseRow(
  Map<String, dynamic> row,
  String rawEvent,
) {
  final explicit = twicRowText(row, 'canonicalEvent');
  if (explicit != null && !isTwicRoundDisplayTitle(explicit)) {
    return explicit;
  }

  return preferredTwicEventTitle(
    pgnEvent: rawEvent,
    tourSlug: twicRowText(row, 'tourSlug'),
    tourId:
        twicRowText(row, 'tour_id') ??
        twicRowText(row, 'tournament_id') ??
        twicRowText(row, 'canonicalKey'),
    site: twicRowText(row, 'site'),
    fallback: rawEvent.isNotEmpty ? rawEvent : 'Gamebase',
  );
}
