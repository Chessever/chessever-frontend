/**
 * Run: deno test --allow-read --allow-env --allow-net=registry.npmjs.org \
 *   supabase/functions/index-game-positions/
 */
import {
  assert,
  assertEquals,
  assertNotEquals,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  gamePositions,
  HASH_VECTORS,
  INDEX_VERSION,
  indexRowFor,
  MAX_PLIES,
  positionKeyHash,
} from "./positions.ts";

const START = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -";

/** Movetext from the standard start, or from [fen]. */
function pgn(moves: string, fen?: string, extraTags: string[] = []): string {
  return [
    '[Event "Test Open"]',
    '[White "White, Player"]',
    '[Black "Black, Player"]',
    '[Result "*"]',
    ...(fen ? ['[SetUp "1"]', `[FEN "${fen}"]`] : []),
    ...extraTags,
    "",
    `${moves} *`,
  ].join("\n");
}

function fixture(name: string): string {
  return Deno.readTextFileSync(new URL(`./fixtures/${name}`, import.meta.url));
}

/** The en passant field of [key]. */
const ep = (key: string) => key.split(" ")[3];
/** The castling field of [key]. */
const castling = (key: string) => key.split(" ")[2];

Deno.test("hash: the vectors the SQL function is tested against", () => {
  for (const [key, expected] of HASH_VECTORS) {
    assertEquals(positionKeyHash(key).toString(), expected, key);
  }
  // Both signs are covered, so a missed two's complement would show.
  assert(HASH_VECTORS.some(([, hash]) => hash.startsWith("-")));
  assert(HASH_VECTORS.some(([, hash]) => !hash.startsWith("-")));
});

Deno.test("hash: a signed 64-bit integer, whatever the key", () => {
  const min = -(2n ** 63n);
  const max = 2n ** 63n - 1n;
  for (let i = 0; i < 2000; i++) {
    const hash = positionKeyHash(`key ${i}`);
    assert(hash >= min && hash <= max);
  }
});

Deno.test("ply 0 is the start position", () => {
  const game = gamePositions(pgn("1. e4"));
  assertEquals(game.status, "ok");
  assertEquals(game.plyCount, 1);
  assertEquals(game.keys[0], START);
  assertEquals(game.keys[0], HASH_VECTORS[0][0]);
});

Deno.test("en passant: after 1. e4 nothing can capture, so the field is -", () => {
  const game = gamePositions(pgn("1. e4"));
  assertEquals(
    game.keys[1],
    "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq -",
  );
  assertEquals(game.keys[1], HASH_VECTORS[1][0]);
});

Deno.test("en passant: after 1. e4 a6 2. e5 d5 the capture is legal, so d6", () => {
  const game = gamePositions(pgn("1. e4 a6 2. e5 d5"));
  assertEquals(game.status, "ok");
  assertEquals(game.keys.map(ep), ["-", "-", "-", "-", "d6"]);
  assertEquals(
    game.keys[4],
    "rnbqkbnr/1pp1pppp/p7/3pP3/8/8/PPPP1PPP/RNBQKBNR w KQkq d6",
  );
  assertEquals(game.keys[4], HASH_VECTORS[2][0]);
});

Deno.test("en passant: a pawn pinned on its file against the king gives -", () => {
  // exd6 would take the e-pawn off the e-file and leave Ke1 to the rook.
  const pinned = gamePositions(
    pgn("1... d5", "4r1k1/3p4/8/4P3/8/8/8/4K3 b - - 0 1"),
  );
  assertEquals(pinned.status, "ok");
  assertEquals(pinned.keys[1], "4r1k1/8/8/3pP3/8/8/8/4K3 w - -");

  // The same position with the rook off the e-file: the capture is legal.
  const free = gamePositions(
    pgn("1... d5", "r5k1/3p4/8/4P3/8/8/8/4K3 b - - 0 1"),
  );
  assertEquals(free.keys[1], "r5k1/8/8/3pP3/8/8/8/4K3 w - d6");
});

Deno.test("en passant: taking both pawns off the king's rank gives -", () => {
  // bxc6 removes the b5 and c5 pawns together and opens the rank to Rh5.
  const exposed = gamePositions(
    pgn("1... c5", "8/2p5/8/KP5r/8/8/8/7k b - - 0 1"),
  );
  assertEquals(exposed.status, "ok");
  assertEquals(exposed.keys[1], "8/8/8/KPp4r/8/8/8/7k w - -");

  // No rook on the rank: legal.
  const open = gamePositions(pgn("1... c5", "8/2p5/8/KP6/8/8/8/7k b - - 0 1"));
  assertEquals(open.keys[1], "8/8/8/KPp5/8/8/8/7k w - c6");
});

Deno.test("en passant: a square in the FEN tag that cannot be taken is dropped", () => {
  const game = gamePositions(
    pgn("1... e5", "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1"),
  );
  assertEquals(game.status, "ok");
  assertEquals(
    game.keys[0],
    "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq -",
  );
});

Deno.test("castling rights follow king and rook moves", () => {
  const king = gamePositions(pgn("1. e4 e5 2. Ke2 Ke7"));
  assertEquals(king.keys.map(castling), ["KQkq", "KQkq", "KQkq", "kq", "-"]);

  const rooks = gamePositions(pgn("1. Nf3 Nf6 2. Rg1 Rg8 3. Nc3 Nc6 4. Rb1"));
  assertEquals(rooks.keys.map(castling), [
    "KQkq",
    "KQkq",
    "KQkq",
    "Qkq",
    "Qq",
    "Qq",
    "Qq",
    "q",
  ]);

  const castled = gamePositions(pgn("1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. O-O"));
  assertEquals(castled.status, "ok");
  assertEquals(
    castled.keys[7],
    "r1bqk1nr/pppp1ppp/2n5/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQ1RK1 b kq -",
  );

  // A rook taken on its square loses that right too.
  const taken = gamePositions(
    pgn("1. Bxh8", "rnbqkbnr/pppppp1p/8/8/8/8/PBPPPPPP/RN1QKBNR w KQkq - 0 1"),
  );
  assertEquals(taken.keys.map(castling), ["KQkq", "KQq"]);
});

Deno.test("promotion puts the new piece in the key", () => {
  const queen = gamePositions(pgn("1. a8=Q", "8/P6k/8/8/8/8/8/K7 w - - 0 1"));
  assertEquals(queen.status, "ok");
  assertEquals(queen.keys, ["8/P6k/8/8/8/8/8/K7 w - -", "Q7/7k/8/8/8/8/8/K7 b - -"]);

  const knight = gamePositions(
    pgn("1. a8=N Kg7", "8/P6k/8/8/8/8/8/K7 w - - 0 1"),
  );
  assertEquals(knight.keys[1], "N7/7k/8/8/8/8/8/K7 b - -");
  assertEquals(knight.plyCount, 2);
});

Deno.test("a transposition ends on the same key and the same hash", () => {
  const one = gamePositions(pgn("1. Nf3 d5 2. d4 Nf6 3. c4 e6"));
  const two = gamePositions(pgn("1. d4 Nf6 2. c4 e6 3. Nf3 d5"));
  assertEquals(one.status, "ok");
  assertEquals(two.status, "ok");
  assertNotEquals(one.keys[1], two.keys[1]);
  assertEquals(one.keys.at(-1), two.keys.at(-1));
  assertEquals(
    positionKeyHash(one.keys.at(-1)!),
    positionKeyHash(two.keys.at(-1)!),
  );
  assertEquals(
    one.keys.at(-1),
    "rnbqkb1r/ppp2ppp/4pn2/3p4/2PP4/5N2/PP2PPPP/RNBQKB1R w KQkq -",
  );
});

Deno.test("comments, NAGs, clocks, evals and variations do not change the keys", () => {
  const plain = gamePositions(pgn("1. e4 c5 2. Nf3 d6 3. d4 cxd4 4. Nxd4 Nf6"));
  const noisy = gamePositions(
    pgn(
      "1. e4 $1 { [%eval 0.33] [%clk 1:30:56] } 1... c5 $247 { Sicilian } " +
        "(1... e5 2. Nf3 Nc6 (2... d6 3. d4) 3. Bb5) 2. Nf3 {[%clk 0:02:56]} " +
        "d6 $6 $244 3. d4 ; to the end of the line\n cxd4 { [%emt 0:00:05] } " +
        "4. Nxd4 (4. Qxd4 Nc6) 4... Nf6 $10",
    ),
  );
  assertEquals(noisy.status, "ok");
  assertEquals(noisy.plyCount, 8);
  assertEquals(noisy.keys, plain.keys);
});

Deno.test("an illegal move ends the line: the moves before it are kept", () => {
  const game = gamePositions(
    pgn("1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Bxc6 dxc6 5. O-O-O Bg4 6. h3"),
  );
  assertEquals(game.status, "partial");
  assertEquals(game.plyCount, 8);
  assertEquals(game.keys.length, 9);
  assertEquals(
    game.keys.at(-1),
    "r1bqkbnr/1pp2ppp/p1p5/4p3/4P3/5N2/PPPP1PPP/RNBQK2R w KQkq -",
  );
});

Deno.test("a movetext cut in the middle of a move is indexed up to the last whole one", () => {
  // chessops drops a token that is not a move ("Bb"), as dartchess does in
  // the apps, so the line simply ends before it.
  const cut = gamePositions(
    '[Event "Test Open"]\n[Result "*"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bb',
  );
  assertEquals(cut.status, "ok");
  assertEquals(cut.plyCount, 4);
  assertEquals(
    cut.keys.at(-1),
    "r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq -",
  );

  const number = gamePositions(
    '[Event "Test Open"]\n[Result "*"]\n\n1. e4 e5 2. Nf3 Nc6 3.',
  );
  assertEquals(number.status, "ok");
  assertEquals(number.plyCount, 4);

  // A promotion cut before its piece is a move, and an illegal one.
  const promotion = gamePositions(
    '[FEN "8/P6k/8/8/8/8/8/K7 w - - 0 1"]\n\n1. Kb1 Kg7 2. a8',
  );
  assertEquals(promotion.status, "partial");
  assertEquals(promotion.plyCount, 2);
  assertEquals(promotion.keys.at(-1), "8/P5k1/8/8/8/8/8/1K6 w - -");

  // A comment that never closes.
  const open = gamePositions(
    '[Event "Test Open"]\n\n1. e4 { [%clk 1:30:00] } e5 { [%clk 1:2',
  );
  assertEquals(open.status, "ok");
  assertEquals(open.plyCount, 2);

  // A token dropped mid-game leaves the next move to the wrong side.
  const dropped = gamePositions(pgn("1. e4 e5 2. Zz9 Nc6 3. Bb5"));
  assertEquals(dropped.status, "partial");
  assertEquals(dropped.plyCount, 2);
});

Deno.test("a game with no move is ply 0 only", () => {
  const game = gamePositions(pgn(""));
  assertEquals(game, { status: "ok", plyCount: 0, keys: [START], eco: null });
});

Deno.test("no PGN, or no game in it, is unparsed and has no key", () => {
  for (const nothing of [null, undefined, "", "   \n\t  "]) {
    assertEquals(gamePositions(nothing), {
      status: "unparsed",
      plyCount: 0,
      keys: [],
      eco: null,
    });
  }
  // Text with no move in it reads as a game that has not started.
  const text = gamePositions("not a game at all");
  assertEquals(text.status, "ok");
  assertEquals(text.plyCount, 0);
  assertEquals(text.keys, [START]);
});

Deno.test("repeated positions are stored once", () => {
  const game = gamePositions(pgn("1. Nf3 Nf6 2. Ng1 Ng8 3. Nf3 Nf6"));
  assertEquals(game.status, "ok");
  assertEquals(game.plyCount, 6);
  assertEquals(game.keys.length, 4);
  assertEquals(new Set(game.keys).size, 4);
});

Deno.test("a movetext past the ply guard is cut there", () => {
  const shuffle = Array.from(
    { length: MAX_PLIES / 4 + 1 },
    (_, i) => `${2 * i + 1}. Nf3 Nf6 ${2 * i + 2}. Ng1 Ng8`,
  ).join(" ");
  const game = gamePositions(pgn(shuffle));
  assertEquals(game.status, "partial");
  assertEquals(game.plyCount, MAX_PLIES);
  assertEquals(game.keys.length, 4);
  assert(MAX_PLIES >= 600);
});

Deno.test("Chess960 and odd set-up tags never throw", () => {
  const freestyle = gamePositions(fixture("chess960_188715991098.pgn"));
  assertEquals(freestyle.status, "ok");
  assertEquals(freestyle.plyCount, 45);
  assertEquals(freestyle.eco, null);
  // chessops prints the outermost rooks as KQkq, as dartchess does.
  assertEquals(
    freestyle.keys[0],
    "bqrnkrnb/pppppppp/8/8/8/8/PPPPPPPP/BQRNKRNB w KQkq -",
  );
  assertEquals(freestyle.keys[0], HASH_VECTORS[4][0]);
  assertEquals(freestyle.keys.length, 46);

  const cases: Array<[string, string]> = [
    // A FEN that is not one.
    [pgn("1. e4", "this is not a fen"), "unparsed"],
    // A board with no kings.
    [pgn("1. e4", "8/8/8/8/8/8/8/8 w - - 0 1"), "unparsed"],
    // A variant chessops does not know.
    [pgn("1. e4", undefined, ['[Variant "Bughouse"]']), "unparsed"],
    // Variants it does know replay under their own rules.
    [pgn("1. e4 e5", undefined, ['[Variant "Antichess"]']), "ok"],
    [pgn("1. e4 e5", undefined, ['[Variant "Chess960"]']), "ok"],
    [pgn("1. e4 e5", undefined, ['[Variant "From Position"]']), "ok"],
    // SetUp "0" with a FEN: the FEN is still the start, as the apps read it.
    [
      '[SetUp "0"]\n[FEN "4k3/8/8/8/8/8/4P3/4K3 w - - 0 1"]\n\n1. e4 *',
      "ok",
    ],
    // Castling rights the board cannot have.
    [pgn("1. Ke2", "4k3/8/8/8/8/8/8/4K3 w KQkq - 0 1"), "ok"],
    // Two games: the first is the game.
    [`${pgn("1. d4")}\n\n${pgn("1. e4 e5")}`, "ok"],
    // Null moves and junk tokens.
    [pgn("1. e4 -- 2. d4"), "partial"],
    [pgn("1. e4 e5 2. Zz9"), "ok"],
    [pgn("1. e4 e5 2. Ke3"), "partial"],
    // Binary noise.
    ["\u0000\u0001[[[\n\n{{{ ((( 1. e4", "ok"],
  ];
  for (const [text, status] of cases) {
    const game = gamePositions(text);
    assertEquals(game.status, status, text);
    assertEquals(game.keys.length === 0, status === "unparsed", text);
  }
});

Deno.test("real broadcast games", () => {
  const dutch = gamePositions(fixture("skj9Yjv1.pgn"));
  assertEquals(dutch.status, "ok");
  assertEquals(dutch.plyCount, 36);
  // The PGN says A82; games.eco froze at A40 after 1. d4.
  assertEquals(dutch.eco, "A82");
  assertEquals(dutch.keys.length, 37);
  assertEquals(dutch.keys[0], START);
  // After 1. d4 f5 2. e4 fxe4: the Staunton Gambit accepted.
  assertEquals(
    dutch.keys[4],
    "rnbqkbnr/ppppp1pp/8/8/3Pp3/8/PPP2PPP/RNBQKBNR w KQkq -",
  );
  assertEquals(
    dutch.keys.at(-1),
    "1r3rk1/p1p1p1bp/6p1/3p4/3Bb1PP/q1P5/PP1QB3/2KR2R1 w - -",
  );

  const pirc = gamePositions(fixture("EZmRSF6T.pgn"));
  assertEquals(pirc.status, "ok");
  assertEquals(pirc.plyCount, 24);
  assertEquals(pirc.eco, "B00");
  assertEquals(pirc.keys.length, 25);

  const shell = gamePositions(fixture("08w8y9ou_shell.pgn"));
  // `[ECO "?"]` is not a code.
  assertEquals(shell, { status: "ok", plyCount: 0, keys: [START], eco: null });
});

/**
 * fixtures/dartchess_keys.json: for each PGN, the key of every position from
 * ply 0, in ply order and not deduplicated, written by dartchess 0.13.1 (the
 * library the phone builds `repertoirePositionKey` with): the first four
 * fields of `Position.fen` after each `parseSan` + `play` on the mainline.
 * Real broadcast games (classical, rapid, a shell with no move, a Chess960
 * game) and synthetic ones for the rules where libraries part: en passant
 * with two capturers, an uncapturable en passant square in the FEN tag, a
 * pinned capturer, a repetition, castling rights lost to a rook capture,
 * underpromotion. The app track asserts the same file from Dart.
 */
interface DartchessCase {
  name: string;
  pgn: string;
  keys: string[];
}

Deno.test("keys match dartchess 0.13.1, the library the phone keys with", () => {
  const cases = JSON.parse(fixture("dartchess_keys.json")) as DartchessCase[];
  assert(cases.length >= 19, `${cases.length} cases`);
  const names = cases.map((entry) => entry.name);
  for (
    const rule of [
      "chess960_188715991098",
      "synthetic_ep_two_capturers",
      "synthetic_fen_ep_uncapturable",
      "synthetic_pinned_ep",
      "synthetic_repetition",
      "synthetic_rook_capture_castling",
      "synthetic_underpromotion",
    ]
  ) {
    assert(names.includes(rule), `the fixture covers ${rule}`);
  }
  let plies = 0;
  for (const entry of cases) {
    const game = gamePositions(entry.pgn);
    assertEquals(game.status, "ok", entry.name);
    assertEquals(game.plyCount, entry.keys.length - 1, entry.name);
    // The index stores each position once, in the order first reached.
    assertEquals(game.keys, [...new Set(entry.keys)], entry.name);
    plies += game.plyCount;
  }
  assert(plies > 500, `${plies} plies compared`);
  // The fixture's repetition really repeats.
  const repetition = cases.find((entry) => entry.name === "synthetic_repetition")!;
  assert(new Set(repetition.keys).size < repetition.keys.length);
});

/**
 * Every definition of game_position_index_version() in supabase/migrations,
 * in the order the files are applied (by name: they start with their
 * version). A definition whose number cannot be read fails the test rather
 * than being skipped, so a later file can never hide behind an older one.
 */
function migrationVersions(): Array<{ file: string; version: number }> {
  const dir = new URL("../../migrations/", import.meta.url);
  const files = [...Deno.readDirSync(dir)]
    .filter((entry) => entry.isFile && entry.name.endsWith(".sql"))
    .map((entry) => entry.name)
    .sort();
  const found: Array<{ file: string; version: number }> = [];
  const definition =
    /create\s+(?:or\s+replace\s+)?function\s+(?:"?public"?\.)?"?game_position_index_version"?\s*\(\s*\)/gi;
  for (const file of files) {
    const text = Deno.readTextFileSync(new URL(file, dir));
    for (const match of text.matchAll(definition)) {
      const rest = text.slice(match.index! + match[0].length);
      const tag = rest.match(/\bas\s+(\$[A-Za-z_]*\$)/i);
      assert(tag, `${file}: no body for game_position_index_version()`);
      const bodyStart = tag.index! + tag[0].length;
      const bodyEnd = rest.indexOf(tag[1], bodyStart);
      assert(bodyEnd > bodyStart, `${file}: unterminated body`);
      const body = rest.slice(bodyStart, bodyEnd);
      const number = body.match(/^\s*select\s+(\d+)\s*::\s*smallint\s*;?\s*$/i);
      assert(number, `${file}: cannot read the version in ${JSON.stringify(body.trim())}`);
      found.push({ file, version: Number(number[1]) });
    }
  }
  return found;
}

Deno.test("INDEX_VERSION is the database's game_position_index_version(), as the last migration defines it", () => {
  const versions = migrationVersions();
  assert(versions.length > 0, "a migration defines game_position_index_version()");
  assertEquals(versions[0].file, "20261208120000_game_position_index.sql");
  const latest = versions[versions.length - 1];
  assertEquals(
    latest.version,
    INDEX_VERSION,
    `${latest.file} defines version ${latest.version}; positions.ts says ${INDEX_VERSION}`,
  );
});

Deno.test("index row: hashes as strings, the stamp untouched, ECO falling back to the column", () => {
  const row = indexRowFor({
    game_id: "skj9Yjv1",
    pgn: fixture("skj9Yjv1.pgn"),
    eco: "A40",
    game_day: "2026-12-06",
    source_stamp: "1.2496.36.1.x.2026-12-06.A40#abc",
  });
  assertEquals(row.game_id, "skj9Yjv1");
  assertEquals(row.game_day, "2026-12-06");
  assertEquals(row.eco, "A82");
  assertEquals(row.ply_count, 36);
  assertEquals(row.parse_status, "ok");
  assertEquals(row.index_version, INDEX_VERSION);
  assertEquals(row.source_stamp, "1.2496.36.1.x.2026-12-06.A40#abc");
  assertEquals(row.position_keys.length, 37);
  assertEquals(row.position_keys[0], HASH_VECTORS[0][1]);
  assert(row.position_keys.every((hash) => /^-?\d{1,19}$/.test(hash)));

  // No real tag in the PGN: the games.eco column stands.
  const shell = indexRowFor({
    game_id: "08w8y9ou",
    pgn: fixture("08w8y9ou_shell.pgn"),
    eco: "C42",
    game_day: null,
    source_stamp: "s",
  });
  assertEquals(shell.eco, "C42");
  assertEquals(shell.game_day, null);
  assertEquals(shell.position_keys, [HASH_VECTORS[0][1]]);

  const none = indexRowFor({
    game_id: "empty",
    pgn: null,
    eco: null,
    game_day: "2026-12-06",
    source_stamp: "s",
  });
  assertEquals(none.parse_status, "unparsed");
  assertEquals(none.position_keys, []);
  assertEquals(none.ply_count, 0);
  assertEquals(none.eco, null);
  assertEquals(none.is_live, false);
});

Deno.test("index row: a game in play is written as live, with the same keys", () => {
  const read = {
    game_id: "EZmRSF6T",
    pgn: fixture("EZmRSF6T.pgn"),
    eco: null,
    game_day: "2026-12-07",
    source_stamp: "2.993.24.1.abc.9837.L.B00#0123456789abcdef",
  };
  const live = indexRowFor({ ...read, is_live: true });
  const settled = indexRowFor({ ...read, is_live: false });
  assertEquals(live.is_live, true);
  assertEquals(settled.is_live, false);
  assertEquals(live.position_keys, settled.position_keys);
  assertEquals(live.parse_status, "ok");
  // Older rows of the pending functions had no flag: settled.
  assertEquals(indexRowFor(read).is_live, false);
  assertEquals(indexRowFor({ ...read, is_live: null }).is_live, false);
});

Deno.test("index row: a game that is gone is blanked as an orphan", () => {
  const row = indexRowFor({
    game_id: "deleted",
    pgn: null,
    eco: null,
    game_day: null,
    source_stamp: "orphan",
    is_live: false,
    gone: true,
  });
  assertEquals(row, {
    game_id: "deleted",
    game_day: null,
    eco: null,
    ply_count: 0,
    position_keys: [],
    source_stamp: "orphan",
    parse_status: "orphan",
    index_version: INDEX_VERSION,
    is_live: false,
  });
  // A PGN, a day or a live flag on a gone game change nothing.
  assertEquals(
    indexRowFor({
      game_id: "deleted",
      pgn: "1. e4 *",
      eco: "B00",
      game_day: "2026-12-07",
      source_stamp: "",
      is_live: true,
      gone: true,
    }),
    row,
  );
});
