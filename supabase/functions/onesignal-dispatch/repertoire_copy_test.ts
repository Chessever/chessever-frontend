/**
 * Run: deno test --allow-read supabase/functions/onesignal-dispatch/repertoire_copy_test.ts
 */
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  type RepertoireDigest,
  repertoireDigestCopy,
  repertoireDigestFromPayload,
  repertoireLiveCopy,
  repertoireLiveFromPayload,
} from "./repertoire_copy.ts";

function digest(overrides: Partial<RepertoireDigest>): RepertoireDigest {
  return {
    opening: "Sicilian Defense",
    ecoCode: "B90",
    byPosition: false,
    games: 6,
    liveGames: 0,
    whiteWins: 2,
    blackWins: 3,
    draws: 1,
    topWhite: "Firouzja, Alireza",
    topBlack: "Caruana, Fabiano",
    topWhiteTitle: "GM",
    topBlackTitle: "GM",
    topStatus: "1-0",
    topAverage: 2770,
    topMoves: 37,
    upset: null,
    ...overrides,
  };
}

Deno.test("an upset leads, with the opening and the count", () => {
  const copy = repertoireDigestCopy(digest({
    upset: {
      winner: "Sarana, Alexey",
      winnerTitle: "GM",
      winnerRating: 2390,
      loser: "Grischuk, Alexander",
      loserTitle: "GM",
      loserRating: 2610,
      moves: 41,
    },
  }));
  assertEquals(copy.kind, "eco:played:upset");
  assertEquals(copy.title, "Upset in the Sicilian Defense: 2390 beat 2610");
  assertEquals(
    copy.body,
    "GM Sarana took down GM Grischuk in 41 moves, giving away 220 rating " +
      "points. 6 Sicilian Defense games today. Tap to see all 6.",
  );
});

Deno.test("the strongest decisive game leads without an upset", () => {
  const copy = repertoireDigestCopy(digest({}));
  assertEquals(copy.kind, "eco:played:top_win");
  assertEquals(copy.title, "GM Firouzja beat GM Caruana in 37 moves");
  assertEquals(
    copy.body,
    "The strongest game in the Sicilian Defense today (2770 avg). " +
      "6 Sicilian Defense games today. Tap to see all 6.",
  );
});

Deno.test("a position match with no upset is a count with its top game", () => {
  const copy = repertoireDigestCopy(digest({
    opening: null,
    ecoCode: "C50",
    byPosition: true,
    games: 3,
    liveGames: 1,
    topWhite: "Petrov, Ivan",
    topBlack: "Vassis, Georgios",
    topWhiteTitle: null,
    topBlackTitle: null,
    topStatus: "1/2-1/2",
    topAverage: 0,
    topMoves: 0,
  }));
  assertEquals(copy.kind, "position:played");
  assertEquals(copy.title, "3 games reached your saved position today");
  assertEquals(
    copy.body,
    "Top game: Petrov drew Vassis. 3 games reached your saved position " +
      "today, 1 still live. Tap to see all 3.",
  );
});

Deno.test("one game says so plainly", () => {
  const copy = repertoireDigestCopy(digest({
    opening: "Italian Game",
    ecoCode: "C50",
    byPosition: true,
    games: 1,
    liveGames: 0,
    topWhite: "Petrov, Ivan",
    topBlack: "Vassis, Georgios",
    topWhiteTitle: null,
    topBlackTitle: null,
    topStatus: "*",
    topAverage: 2310,
    topMoves: 0,
  }));
  assertEquals(copy.kind, "position:played");
  assertEquals(copy.title, "1 Italian Game game reached your repertoire today");
  assertEquals(
    copy.body,
    "Top game: Petrov vs Vassis (2310 avg). 1 Italian Game game today. " +
      "Tap to see it.",
  );
});

Deno.test("the afternoon push names the live board and its move", () => {
  const copy = repertoireLiveCopy({
    opening: "Sicilian Defense",
    ecoCode: "B90",
    byPosition: false,
    games: 7,
    liveGames: 3,
    white: "Firouzja, Alireza",
    black: "Caruana, Fabiano",
    whiteTitle: "GM",
    blackTitle: "GM",
    average: 2770,
    move: 7,
  });
  assertEquals(copy.kind, "eco:live_board");
  assertEquals(copy.title, "GM Firouzja vs GM Caruana, live now");
  assertEquals(
    copy.body,
    "Move 7 in the Sicilian Defense, 2770 avg. 3 live in your repertoire " +
      "today. Tap to watch all 7.",
  );
});

Deno.test("a live position push with one game taps to watch it", () => {
  const copy = repertoireLiveCopy({
    opening: null,
    ecoCode: null,
    byPosition: true,
    games: 1,
    liveGames: 1,
    white: "Petrov, Ivan",
    black: "Vassis, Georgios",
    whiteTitle: null,
    blackTitle: null,
    average: 0,
    move: 0,
  });
  assertEquals(copy.kind, "position:live_board");
  assertEquals(copy.body, "In play at your saved position. Tap to watch.");
});

Deno.test("payloads read back with safe defaults", () => {
  const parsed = repertoireDigestFromPayload({
    top_opening: "Najdorf",
    top_eco: "B90",
    top_position_key: "rnbqkb1r/1p2pppp/p2p1n2/8/3NP3/2N5/PPP2PPP/R1BQKB1R w KQkq -",
    games: "4",
    live_games: 1,
    top_white: "A, B",
    top_black: "C, D",
    top_status: "0-1",
    top_average: "2500",
    top_moves: 52,
    upset_game_id: "g1",
    upset_winner: "E, F",
    upset_winner_rating: 2400,
    upset_loser: "G, H",
    upset_loser_rating: 2600,
    upset_moves: 33,
  });
  assertEquals(parsed.opening, "Najdorf");
  assertEquals(parsed.byPosition, true);
  assertEquals(parsed.games, 4);
  assertEquals(parsed.upset?.winnerRating, 2400);

  const empty = repertoireDigestFromPayload(null);
  assertEquals(empty.games, 0);
  assertEquals(empty.upset, null);
  assertEquals(repertoireLiveFromPayload(undefined).move, 0);
  assertEquals(repertoireLiveFromPayload({ live_move: -3 }).move, 0);
});
