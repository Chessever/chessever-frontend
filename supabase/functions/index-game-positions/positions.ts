/**
 * The positions a broadcast game passes through, as the keys the Repertoire
 * search matches by.
 *
 * A position key is the first four FEN fields: piece placement, side to
 * move, castling rights, and the en passant square only when an en passant
 * capture is legal. That is what the phone writes (dartchess,
 * `repertoirePositionKey`) and what gamebase writes (chess.js 1.4.0), so one
 * saved position has one key in all three places. `positions_test.ts` pins
 * it: after 1.e4 the field is `-`, after 1.e4 a6 2.e5 d5 it is `d6`, and a
 * pawn pinned against its king gives `-`.
 *
 * The replay mirrors `movesFromPgn` in `finish-live-saved-games/finish.ts`
 * (the port of the apps' `ChessGame.fromPgn`): the first game of the PGN,
 * from the `[FEN]` tag when there is one, mainline only, stopping at the
 * first move that cannot be played. It keeps no clocks, comments or
 * variations, so it costs a fraction of that function.
 *
 * `public.game_position_index.position_keys` stores each key as the first
 * eight bytes of its SHA-256, big-endian, as a signed 64-bit integer.
 * `public.repertoire_position_key_hash` computes the same value in SQL;
 * `HASH_VECTORS` holds the pairs both sides are tested against.
 *
 * Pure: no network, no database.
 */
import { parsePgn, startingPosition } from "npm:chessops@0.15.1/pgn";
import type { ChildNode, PgnNodeData } from "npm:chessops@0.15.1/pgn";
import { makeFen } from "npm:chessops@0.15.1/fen";
import { parseSan } from "npm:chessops@0.15.1/san";
import type { Position } from "npm:chessops@0.15.1/chess";
import { createHash } from "node:crypto";

/**
 * Written to `game_position_index.index_version`. Raise it when the keys a
 * PGN produces change; rows below it are then indexed again. The database
 * holds the same number in `public.game_position_index_version()`
 * (migration 20261208120000); `positions_test.ts` fails when they differ, so
 * raise both together.
 */
export const INDEX_VERSION = 1;

/**
 * The longest games on record run to about 540 plies, and the longest in
 * the broadcast table to 377. A movetext past this is not a game; what was
 * read up to here is kept and the row is marked `partial`.
 */
export const MAX_PLIES = 2000;

export type ParseStatus =
  /** Every mainline move was played. */
  | "ok"
  /** Stopped at a move that is illegal or unreadable; the keys before it are kept. */
  | "partial"
  /** No game, no PGN, or a start position that cannot be set up. No keys. */
  | "unparsed";

export interface GamePositions {
  status: ParseStatus;
  /** Mainline plies played. */
  plyCount: number;
  /**
   * The key of every position from the start (ply 0) to the last legal
   * move, in the order first reached, each one once.
   */
  keys: string[];
  /** The `[ECO]` tag when it is a real code (`B90`), else null. */
  eco: string | null;
}

const ECO_CODE = /^[A-E][0-9]{2}$/;

/** The first four fields of the position's FEN. */
export function positionKey(position: Position): string {
  // toSetup() gives the en passant square only when a capture there is
  // legal, the same rule dartchess applies.
  const fen = makeFen(position.toSetup());
  let end = -1;
  for (let field = 0; field < 4; field++) {
    end = fen.indexOf(" ", end + 1);
    if (end === -1) return fen;
  }
  return fen.slice(0, end);
}

/**
 * `public.repertoire_position_key_hash(key)`: the first eight bytes of
 * SHA-256(UTF-8 key), big-endian, as a signed 64-bit integer.
 */
export function positionKeyHash(key: string): bigint {
  return createHash("sha256").update(key, "utf8").digest().readBigInt64BE(0);
}

/**
 * Keys and their hashes, asserted here and, with the same rows, in
 * `supabase/tests/game_position_index.sql`. Hashes are strings: a JSON
 * number cannot hold 64 bits.
 */
export const HASH_VECTORS: ReadonlyArray<readonly [string, string]> = [
  // The start position.
  [
    "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -",
    "413566257955888381",
  ],
  // After 1. e4: no en passant square, nothing can capture there.
  [
    "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq -",
    "2100942381045888902",
  ],
  // After 1. e4 a6 2. e5 d5: exd6 is legal, so the square is written.
  [
    "rnbqkbnr/1pp1pppp/p7/3pP3/8/8/PPPP1PPP/RNBQKBNR w KQkq d6",
    "5454139620383097739",
  ],
  // Najdorf, after 5... a6. A negative hash: the first byte is above 0x7f.
  [
    "rnbqkb1r/1p2pppp/p2p1n2/8/3NP3/2N5/PPP2PPP/R1BQKB1R w KQkq -",
    "-4604567292070430030",
  ],
  // A Chess960 start position.
  [
    "bqrnkrnb/pppppppp/8/8/8/8/PPPPPPPP/BQRNKRNB w KQkq -",
    "234822417399375098",
  ],
  ["8/8/8/8/8/5k2/8/5K1Q b - -", "8429990074499830657"],
  // Not keys: the empty string and multi-byte UTF-8 pin the byte encoding.
  ["", "-2039914840885289964"],
  ["Gr\u00f6\u00dfe \u265e key", "-4232330120796947868"],
];

/** The game's positions. Never throws. */
export function gamePositions(pgn: string | null | undefined): GamePositions {
  const unparsed: GamePositions = {
    status: "unparsed",
    plyCount: 0,
    keys: [],
    eco: null,
  };
  if (typeof pgn !== "string" || pgn.trim() === "") return unparsed;
  try {
    const game = parsePgn(pgn)[0];
    if (!game) return unparsed;

    const tag = (game.headers.get("ECO") ?? "").trim();
    const eco = ECO_CODE.test(tag) ? tag : null;

    const start = startingPosition(game.headers);
    if (start.isErr) return { ...unparsed, eco };
    const position = start.unwrap();

    const seen = new Set<string>();
    const keys: string[] = [];
    const reach = () => {
      const key = positionKey(position);
      if (!seen.has(key)) {
        seen.add(key);
        keys.push(key);
      }
    };
    reach();

    let status: ParseStatus = "ok";
    let plyCount = 0;
    let node: ChildNode<PgnNodeData> | undefined = game.moves.children[0];
    while (node) {
      if (plyCount >= MAX_PLIES) {
        status = "partial";
        break;
      }
      const move = parseSan(position, node.data.san);
      if (!move) {
        status = "partial";
        break;
      }
      position.play(move);
      plyCount++;
      reach();
      node = node.children[0];
    }
    return { status, plyCount, keys, eco };
  } catch {
    // chessops does not throw on bad input; this is for what it has not met.
    return unparsed;
  }
}

/**
 * What a row says about its game: how far the replay got, or `orphan` for
 * the blanked row of a game that no longer exists (rows are never deleted).
 */
export type RowStatus = ParseStatus | "orphan";

/** One row of `public.game_position_index`, as `game_position_index_apply` takes it. */
export interface IndexRow {
  game_id: string;
  game_day: string | null;
  eco: string | null;
  ply_count: number;
  /**
   * Signed 64-bit hashes as decimal strings. The database keeps them in
   * `live_keys` while the game is in play, in `position_keys` once settled.
   */
  position_keys: string[];
  source_stamp: string;
  parse_status: RowStatus;
  index_version: number;
  /** In play: a result is not in yet and the last move is under six hours old. */
  is_live: boolean;
}

/** A game to index, as the `game_position_index_pending_*` functions return it. */
export interface PendingGame {
  game_id: string;
  pgn: string | null;
  /** `games.eco`: the fallback when the PGN has no real `[ECO]` tag. */
  eco: string | null;
  game_day: string | null;
  /** What the row is compared by next time; written back unchanged. */
  source_stamp: string;
  /** `game_position_index_is_live` for the game as read. */
  is_live?: boolean | null;
  /** The game no longer exists; its row is to be blanked. */
  gone?: boolean | null;
}

/** The index row for [game]. Never throws: a bad PGN is an `unparsed` row. */
export function indexRowFor(game: PendingGame): IndexRow {
  if (game.gone === true) {
    return {
      game_id: game.game_id,
      game_day: null,
      eco: null,
      ply_count: 0,
      position_keys: [],
      source_stamp: game.source_stamp || "orphan",
      parse_status: "orphan",
      index_version: INDEX_VERSION,
      is_live: false,
    };
  }
  const positions = gamePositions(game.pgn);
  return {
    game_id: game.game_id,
    game_day: game.game_day ?? null,
    eco: positions.eco ?? game.eco ?? null,
    ply_count: positions.plyCount,
    position_keys: positions.keys.map((key) => positionKeyHash(key).toString()),
    source_stamp: game.source_stamp,
    parse_status: positions.status,
    index_version: INDEX_VERSION,
    is_live: game.is_live === true,
  };
}
