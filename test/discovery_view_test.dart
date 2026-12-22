import 'package:chessever2/screens/for_you/discovery/data/discovery_repository.dart';
import 'package:chessever2/screens/for_you/discovery/models/discovery_models.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ---------------------------------------------------------------- doubles

GamesTourModel _game(
  String id, {
  String? fen,
  String? lastMove,
  String? pgn,
  String tourId = 'tour-1',
  GameSource source = GameSource.supabase,
  int whiteRating = 2700,
  int blackRating = 2700,
  DateTime? lastMoveTime,
}) {
  PlayerCard player(String name, int rating) => PlayerCard(
    name: name,
    federation: 'IND',
    title: 'GM',
    rating: rating,
    countryCode: 'IN',
    team: null,
  );
  return GamesTourModel(
    gameId: id,
    source: source,
    whitePlayer: player('White, Player', whiteRating),
    blackPlayer: player('Black, Player', blackRating),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.whiteWins,
    roundId: 'round-1',
    tourId: tourId,
    fen: fen,
    lastMove: lastMove,
    pgn: pgn,
    lastMoveTime: lastMoveTime,
  );
}

// ---------------------------------------------------------------- pump

void main() {
  group('Most Liked data', () {
    test('every period is a calendar one holding the day', () {
      final now = DateTime.utc(2026, 9, 23, 15, 30); // a Wednesday
      final today = mostLikedWindow(MostLikedPeriod.today, now);
      expect(today.from, DateTime.utc(2026, 9, 23));
      expect(today.to, DateTime.utc(2026, 9, 24));

      final week = mostLikedWindow(MostLikedPeriod.week, now);
      expect(week.from, DateTime.utc(2026, 9, 21)); // Monday
      expect(week.to, DateTime.utc(2026, 9, 28));

      final month = mostLikedWindow(MostLikedPeriod.month, now);
      expect(month.from, DateTime.utc(2026, 9));
      expect(month.to, DateTime.utc(2026, 10));

      final year = mostLikedWindow(MostLikedPeriod.year, now);
      expect(year.from, DateTime.utc(2026));
      expect(year.to, DateTime.utc(2027));

      // A Sunday belongs to the week that started six days earlier.
      expect(
        mostLikedWindow(
          MostLikedPeriod.week,
          DateTime.utc(2026, 9, 27, 23),
        ).from,
        DateTime.utc(2026, 9, 21),
      );
      expect(MostLikedPeriod.today.isPremium, isFalse);
      expect(MostLikedPeriod.values.where((p) => p.isPremium), [
        MostLikedPeriod.week,
        MostLikedPeriod.month,
        MostLikedPeriod.year,
      ]);
    });

    test('the date control walks calendar periods and stops at the edges', () {
      final now = DateTime.utc(2026, 9, 23, 15, 30);
      final today = MostLikedQuery(MostLikedPeriod.today, now);
      expect(today.isCurrent(now), isTrue);
      expect(today.isFree(now), isTrue);
      expect(today.next(now), isNull); // the future has no ranking

      final yesterday = today.previous!;
      expect(yesterday.start, DateTime.utc(2026, 9, 22));
      expect(yesterday.isFree(now), isFalse); // earlier days open via the guard
      expect(yesterday.next(now), today);

      final week = MostLikedQuery(MostLikedPeriod.week, now);
      expect(week.isFree(now), isFalse);
      expect(week.previous!.start, DateTime.utc(2026, 9, 14));

      // Month steps land on the 1st, even from the 31st.
      expect(
        MostLikedQuery(
          MostLikedPeriod.month,
          DateTime.utc(2026, 7, 31),
        ).next(now)!.start,
        DateTime.utc(2026, 8),
      );
      expect(
        MostLikedQuery(MostLikedPeriod.month, now).previous!.start,
        DateTime.utc(2026, 8),
      );

      // Nothing before the first day there were likes, but the period that
      // holds it is still reachable.
      expect(
        MostLikedQuery(MostLikedPeriod.today, kMostLikedFirstDay).previous,
        isNull,
      );
      expect(MostLikedQuery(MostLikedPeriod.year, now).previous, isNull);
      expect(
        MostLikedQuery(
          MostLikedPeriod.month,
          DateTime.utc(2026, 5, 31),
        ).previous,
        isNull,
      );
      final firstWeek = MostLikedQuery(
        MostLikedPeriod.week,
        DateTime.utc(2026, 6, 1),
      ).previous!;
      expect(firstWeek.start, DateTime.utc(2026, 5, 25));
      expect(firstWeek.previous, isNull);

      // Equal periods are one cache key, whichever day built them.
      expect(
        MostLikedQuery(MostLikedPeriod.week, DateTime.utc(2026, 9, 21)),
        MostLikedQuery(MostLikedPeriod.week, DateTime.utc(2026, 9, 27, 22)),
      );
    });

    test('the date reads unambiguously', () {
      final now = DateTime.utc(2026, 9, 23);
      String label(MostLikedPeriod p, DateTime day) =>
          MostLikedQuery(p, day).label(now);
      // Month first, like the streak card; the year only outside this one.
      expect(label(MostLikedPeriod.today, now), 'Wed, Sep 23');
      expect(
        label(MostLikedPeriod.today, DateTime.utc(2025, 9, 23)),
        'Tue, Sep 23, 2025',
      );
      expect(label(MostLikedPeriod.week, now), 'Sep 21–27');
      expect(
        label(MostLikedPeriod.week, DateTime.utc(2026, 10, 1)),
        'Sep 28 – Oct 4',
      );
      expect(
        label(MostLikedPeriod.week, DateTime.utc(2025, 9, 23)),
        'Sep 22–28, 2025',
      );
      expect(
        label(MostLikedPeriod.week, DateTime.utc(2025, 10, 1)),
        'Sep 29 – Oct 5, 2025',
      );
      expect(
        label(MostLikedPeriod.week, DateTime.utc(2026, 12, 30)),
        'Dec 28, 2026 – Jan 3, 2027',
      );
      expect(label(MostLikedPeriod.month, now), 'September');
      expect(
        label(MostLikedPeriod.month, DateTime.utc(2025, 8, 2)),
        'August 2025',
      );
      expect(label(MostLikedPeriod.year, now), '2026');
    });

    test('players fold across games and earn each game\'s likes', () {
      PlayerCard p(String name, {int? fide, int rating = 2700}) => PlayerCard(
        name: name,
        federation: 'IND',
        title: 'GM',
        rating: rating,
        countryCode: 'IND',
        team: null,
        fideId: fide,
      );
      MostLikedEntry e(int rank, int likes, PlayerCard w, PlayerCard b) =>
          MostLikedEntry(
            rank: rank,
            likes: likes,
            game: _game('g$rank').copyWith(whitePlayer: w, blackPlayer: b),
          );

      final players = aggregateMostLikedPlayers([
        e(1, 30, p('Gukesh, D', fide: 1), p('Ding, Liren', fide: 2)),
        // Same FIDE id under another spelling folds together.
        e(2, 20, p('Gukesh D', fide: 1, rating: 2790), p('Carlsen, Magnus')),
        e(3, 20, p('Carlsen, Magnus'), p('?')),
      ]);
      expect(players.map((r) => r.player.name), [
        'Gukesh, D',
        'Carlsen, Magnus',
        'Ding, Liren',
      ]);
      expect(players.map((r) => r.likes), [50, 40, 30]);
      expect(players.map((r) => r.games), [2, 2, 1]);
      expect(players.map((r) => r.rank), [1, 2, 3]);
      // The richer card wins: the higher rating another event carried.
      expect(players.first.player.rating, 2790);
      expect(aggregateMostLikedPlayers(const []), isEmpty);
    });

    test('rows rank by likes desc, id asc; bad rows never get a count', () {
      final counts = parseMostLikedRows([
        {'source_game_id': 'b', 'like_count': 5},
        {'source_game_id': 'a', 'like_count': 5},
        {'source_game_id': 'c', 'like_count': 9},
        {'source_game_id': 'c', 'like_count': 2}, // repeated id
        {'source_game_id': '', 'like_count': 4}, // no id
        {'source_game_id': 'z', 'like_count': 0}, // no likes
        {'source_game_id': 'y', 'like_count': 'x'}, // unreadable
        'not a row',
      ]);
      expect(counts, const [
        MostLikedCount(gameId: 'c', likes: 9),
        MostLikedCount(gameId: 'a', likes: 5),
        MostLikedCount(gameId: 'b', likes: 5),
      ]);
      expect(parseMostLikedRows(null), isEmpty);
    });

    test('community rankings require at least two likes', () {
      final counts = parseMostLikedRows([
        {'source_game_id': 'popular', 'like_count': 3},
        {'source_game_id': 'threshold', 'like_count': 2},
        {'source_game_id': 'threshold-string', 'like_count': '2'},
        {'source_game_id': 'one-like', 'like_count': 1},
        {'source_game_id': 'one-like-string', 'like_count': '1'},
        {'source_game_id': 'no-likes', 'like_count': 0},
      ]);

      expect(counts, const [
        MostLikedCount(gameId: 'popular', likes: 3),
        MostLikedCount(gameId: 'threshold', likes: 2),
        MostLikedCount(gameId: 'threshold-string', likes: 2),
      ]);
    });

    test('entries keep their true rank and skip unresolved games', () {
      final entries = assembleMostLikedEntries(
        counts: const [
          MostLikedCount(gameId: 'g1', likes: 30),
          MostLikedCount(gameId: 'gone', likes: 20),
          MostLikedCount(gameId: 'g3', likes: 10),
        ],
        gamesById: {
          'g1': _game('g1', tourId: 'olympiad'),
          'g3': _game('g3', tourId: 'Tata Steel', source: GameSource.gamebase),
        },
        eventNamesByTourId: const {'olympiad': 'Olympiad Open'},
      );
      expect(entries.map((e) => e.rank), [1, 3]);
      expect(entries.map((e) => e.likes), [30, 10]);
      expect(entries.first.eventName, 'Olympiad Open');
      // Archive games carry their event name in tourId.
      expect(entries.last.eventName, 'Tata Steel');
    });

    test('a missing ranking function reads as not live, not as an error', () {
      expect(
        classifyMostLikedError(
          const PostgrestException(message: 'not found', code: 'PGRST202'),
        ),
        MostLikedFailure.missingFunction,
      );
      expect(
        classifyMostLikedError(
          const PostgrestException(message: 'undefined', code: '42883'),
        ),
        MostLikedFailure.missingFunction,
      );
      expect(
        classifyMostLikedError(
          const PostgrestException(message: 'premium_required', code: 'P0001'),
        ),
        MostLikedFailure.premiumRequired,
      );
      expect(
        classifyMostLikedError(Exception('offline')),
        MostLikedFailure.other,
      );
    });
  });

  group('positions and reviews', () {
    test('a board shows only for a real position', () {
      const start = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      expect(discoveryHasRealPosition(_game('a')), isFalse);
      expect(discoveryHasRealPosition(_game('b', fen: start)), isFalse);
      expect(
        discoveryHasRealPosition(
          _game('c', fen: '8/6Q1/b1p5/6k1/1p1Pr3/6K1/8/8 b - - 1 54'),
        ),
        isTrue,
      );
      expect(discoveryHasRealPosition(_game('d', lastMove: 'e2e4')), isTrue);
      expect(
        discoveryHasRealPosition(
          _game('e', pgn: '[Event "X"]\n\n1. e4 e5 2. Nf3 *'),
        ),
        isTrue,
      );
    });

    test('eval curve reads centipawns and pins mates to the edge', () {
      const pgn =
          '1. e4 { [%eval 0.17] [%clk 1:59:52] } 1... e5 { [%eval -0.35,22] } '
          '2. Qh5 { [%eval #3] } 2... g6 { [%eval #-2] } 3. a3 { [%eval 25.0] }';
      expect(parseEvalCurve(pgn), [17, -35, 1000, -1000, 1000]);
      expect(parseEvalCurve('1. e4 e5 *'), isEmpty);
      expect(parseEvalCurve(null), isEmpty);
    });

    test('analyzed games rank strongest first, then most recent', () {
      final older = DateTime(2026, 9, 20);
      final newer = DateTime(2026, 9, 22);
      final ranked = rankAnalyzedGames([
        _game('weak', whiteRating: 2400, blackRating: 2400),
        _game('strong-old', lastMoveTime: older),
        _game('strong-new', lastMoveTime: newer),
      ]);
      expect(ranked.map((g) => g.gameId), ['strong-new', 'strong-old', 'weak']);
    });
  });

  group('card meta', () {
    test('event names shorten to what one card line can hold', () {
      const table = {
        'FIDE World Rapid & Blitz Championships 2026 | Open Blitz Round 14':
            'FIDE World Rapid & Blitz Championships',
        'Tata Steel Chess Tournament 2026 | Masters': 'Tata Steel',
        'Norway Chess 2026 | Open': 'Norway Chess',
        "FIDE Women's Grand Prix 2026 | Leg 3, Monaco":
            "FIDE Women's Grand Prix",
        'Sinquefield Cup 2026': 'Sinquefield Cup',
        '2026 FIDE World Cup': 'FIDE World Cup',
        'Grand Chess Tour 2026 - Superbet Poland':
            'Grand Chess Tour - Superbet Poland',
        '  Olympiad   Open  ': 'Olympiad Open',
        // Nothing left once trimmed: the first segment stays as written.
        'Chess Tournament': 'Chess Tournament',
        '2026 | Open': '2026',
      };
      for (final MapEntry(key: raw, value: short) in table.entries) {
        expect(discoveryShortEventName(raw), short, reason: raw);
      }
      expect(discoveryShortEventName(null), isNull);
      expect(discoveryShortEventName('   '), isNull);
    });

    test('the average rating uses whichever sides are rated', () {
      expect(
        discoveryAverageRating(
          _game('a', whiteRating: 2701, blackRating: 2800),
        ),
        2750,
      );
      expect(
        discoveryAverageRating(_game('b', whiteRating: 0, blackRating: 2600)),
        2600,
      );
      expect(
        discoveryAverageRating(_game('c', whiteRating: 2500, blackRating: 0)),
        2500,
      );
      expect(
        discoveryAverageRating(_game('d', whiteRating: 0, blackRating: 0)),
        isNull,
      );
    });
  });
}
