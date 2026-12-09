/**
 * The words of a starred Repertoire's pushes.
 *
 * The subscription is the reader's saved openings and positions together,
 * so the push is about games reaching them: how many today (since midnight
 * where the reader lives), then the day's standout. The evening push leads
 * with an upset, else the strongest decisive game; the afternoon push
 * names the strongest board in play. Tapping opens the Repertoire entry
 * the standout game matched (`position_key` / `eco_code` in the push
 * data), or the repertoire itself.
 *
 * The counts come from `public.queue_repertoire_pushes`.
 */
import { smartEventPlayerLabel } from "./smart_event_copy.ts";

export type RepertoireUpset = {
  winner: string | null;
  winnerTitle: string | null;
  winnerRating: number;
  loser: string | null;
  loserTitle: string | null;
  loserRating: number;
  moves: number;
};

export type RepertoireDigest = {
  /** The standout game's opening name, when the relay has one. */
  opening: string | null;
  ecoCode: string | null;
  /** The standout game reached a saved position, not only an ECO code. */
  byPosition: boolean;
  games: number;
  liveGames: number;
  whiteWins: number;
  blackWins: number;
  draws: number;
  topWhite: string | null;
  topBlack: string | null;
  topWhiteTitle: string | null;
  topBlackTitle: string | null;
  topStatus: string | null;
  topAverage: number;
  topMoves: number;
  upset: RepertoireUpset | null;
};

export type RepertoireLive = {
  opening: string | null;
  ecoCode: string | null;
  byPosition: boolean;
  games: number;
  liveGames: number;
  white: string | null;
  black: string | null;
  whiteTitle: string | null;
  blackTitle: string | null;
  average: number;
  move: number;
};

export type RepertoireCopy = { kind: string; title: string; body: string };

function openingLabel(opening: string | null): string | null {
  const trimmed = opening?.trim();
  return trimmed ? trimmed : null;
}

/** Where the games landed, for a title: "in the Najdorf", "at your saved
 * position", or "" when only the repertoire as a whole can be named. */
function scopeOf(
  opening: string | null,
  ecoCode: string | null,
  byPosition: boolean,
): string {
  const name = openingLabel(opening);
  if (name) return ` in the ${name}`;
  if (byPosition) return " at your saved position";
  if (ecoCode?.trim()) return ` in the ${ecoCode.trim().toUpperCase()}`;
  return " in your repertoire";
}

/** "6 games reached your repertoire today, 2 still live." */
function tallyOf(
  games: number,
  liveGames: number,
  opening: string | null,
  ecoCode: string | null,
  byPosition: boolean,
): string {
  const total = Math.max(1, games);
  const noun = total === 1 ? "game" : "games";
  const live = liveGames > 0 && liveGames < total
    ? `, ${liveGames} still live`
    : "";
  const name = openingLabel(opening);
  if (name) return `${total} ${name} ${noun} today${live}.`;
  if (byPosition) {
    return total === 1
      ? `A game reached your saved position today${live}.`
      : `${total} games reached your saved position today${live}.`;
  }
  if (ecoCode?.trim()) {
    return `${total} ${noun} in the ${ecoCode.trim().toUpperCase()} today${live}.`;
  }
  return `${total} ${noun} reached your repertoire today${live}.`;
}

function tapLine(total: number): string {
  return total <= 1 ? "Tap to see it." : `Tap to see all ${total}.`;
}

function topGameLine(digest: RepertoireDigest): string {
  const white = smartEventPlayerLabel(digest.topWhite, digest.topWhiteTitle);
  const black = smartEventPlayerLabel(digest.topBlack, digest.topBlackTitle);
  const rated = digest.topAverage > 0 ? ` (${digest.topAverage} avg)` : "";
  if (digest.topStatus === "1-0") return `${white} beat ${black}${rated}`;
  if (digest.topStatus === "0-1") return `${black} beat ${white}${rated}`;
  if (digest.topStatus === "1/2-1/2" || digest.topStatus === "½-½") {
    return `${white} drew ${black}${rated}`;
  }
  return `${white} vs ${black}${rated}`;
}

/**
 * The evening push: the day's story first (an upset, else the strongest
 * decisive game), the count after it. With neither, the count leads and
 * the strongest game follows in the body.
 */
export function repertoireDigestCopy(
  digest: RepertoireDigest,
): RepertoireCopy {
  const total = Math.max(1, digest.games);
  const kindBase = digest.byPosition ? "position" : "eco";
  const tally = tallyOf(
    total,
    digest.liveGames,
    digest.opening,
    digest.ecoCode,
    digest.byPosition,
  );
  const scope = scopeOf(digest.opening, digest.ecoCode, digest.byPosition);

  const upset = digest.upset;
  if (
    upset && upset.winnerRating > 0 && upset.loserRating > upset.winnerRating
  ) {
    const winner = smartEventPlayerLabel(upset.winner, upset.winnerTitle);
    const loser = smartEventPlayerLabel(upset.loser, upset.loserTitle);
    const gap = upset.loserRating - upset.winnerRating;
    const inMoves = upset.moves > 0 ? ` in ${upset.moves} moves` : "";
    return {
      kind: `${kindBase}:played:upset`,
      title: `Upset${scope}: ${upset.winnerRating} beat ${upset.loserRating}`,
      body: `${winner} took down ${loser}${inMoves}, giving away ${gap} ` +
        `rating points. ${tally} ${tapLine(total)}`,
    };
  }

  const decisive = digest.topStatus === "1-0" || digest.topStatus === "0-1";
  if (decisive) {
    const white = smartEventPlayerLabel(digest.topWhite, digest.topWhiteTitle);
    const black = smartEventPlayerLabel(digest.topBlack, digest.topBlackTitle);
    const [winner, loser] = digest.topStatus === "1-0"
      ? [white, black]
      : [black, white];
    const inMoves = digest.topMoves > 0 ? ` in ${digest.topMoves} moves` : "";
    const rated = digest.topAverage > 0 ? ` (${digest.topAverage} avg)` : "";
    return {
      kind: `${kindBase}:played:top_win`,
      title: `${winner} beat ${loser}${inMoves}`,
      body: `The strongest game${scope} today${rated}. ${tally} ${tapLine(total)}`,
    };
  }

  const name = openingLabel(digest.opening);
  const title = name
    ? total === 1
      ? `1 ${name} game reached your repertoire today`
      : `${total} ${name} games reached your repertoire today`
    : tallyOf(total, 0, digest.opening, digest.ecoCode, digest.byPosition)
      .replace(/\.$/, "");
  return {
    kind: `${kindBase}:played`,
    title,
    body: `Top game: ${topGameLine(digest)}. ${tally} ${tapLine(total)}`,
  };
}

/** The afternoon push: the strongest matched board in play. */
export function repertoireLiveCopy(live: RepertoireLive): RepertoireCopy {
  const white = smartEventPlayerLabel(live.white, live.whiteTitle);
  const black = smartEventPlayerLabel(live.black, live.blackTitle);
  const scope = scopeOf(live.opening, live.ecoCode, live.byPosition).trim();
  const lead = [
    live.move > 0 ? `Move ${live.move}` : "In play",
    scope ? ` ${scope}` : "",
    live.average > 0 ? `, ${live.average} avg.` : ".",
  ].join("");
  const total = Math.max(1, live.games);
  const stillLive = live.liveGames > 1
    ? ` ${live.liveGames} live in your repertoire today.`
    : "";
  return {
    kind: `${live.byPosition ? "position" : "eco"}:live_board`,
    title: `${white} vs ${black}, live now`,
    body: `${lead}${stillLive} ${total > 1 ? `Tap to watch all ${total}.` : "Tap to watch."}`,
  };
}

function toInt(value: unknown, fallback: number): number {
  if (typeof value === "number" && Number.isFinite(value)) {
    return Math.trunc(value);
  }
  if (typeof value === "string" && value.trim() !== "") {
    const parsed = Number(value);
    if (Number.isFinite(parsed)) return Math.trunc(parsed);
  }
  return fallback;
}

function toText(value: unknown): string | null {
  return typeof value === "string" && value.trim() !== "" ? value : null;
}

/** The `repertoire_digest` payload `queue_repertoire_pushes` writes. */
export function repertoireDigestFromPayload(
  payload: Record<string, unknown> | null | undefined,
): RepertoireDigest {
  const p = payload ?? {};
  return {
    opening: toText(p.top_opening),
    ecoCode: toText(p.top_eco),
    byPosition: toText(p.top_position_key) !== null,
    games: toInt(p.games, 0),
    liveGames: toInt(p.live_games, 0),
    whiteWins: toInt(p.white_wins, 0),
    blackWins: toInt(p.black_wins, 0),
    draws: toInt(p.draws, 0),
    topWhite: toText(p.top_white),
    topBlack: toText(p.top_black),
    topWhiteTitle: toText(p.top_white_title),
    topBlackTitle: toText(p.top_black_title),
    topStatus: toText(p.top_status),
    topAverage: toInt(p.top_average, 0),
    topMoves: Math.max(0, toInt(p.top_moves, 0)),
    upset: toText(p.upset_game_id)
      ? {
        winner: toText(p.upset_winner),
        winnerTitle: toText(p.upset_winner_title),
        winnerRating: toInt(p.upset_winner_rating, 0),
        loser: toText(p.upset_loser),
        loserTitle: toText(p.upset_loser_title),
        loserRating: toInt(p.upset_loser_rating, 0),
        moves: Math.max(0, toInt(p.upset_moves, 0)),
      }
      : null,
  };
}

/** The `repertoire_live` payload `queue_repertoire_pushes` writes. */
export function repertoireLiveFromPayload(
  payload: Record<string, unknown> | null | undefined,
): RepertoireLive {
  const p = payload ?? {};
  return {
    opening: toText(p.live_opening),
    ecoCode: toText(p.live_eco),
    byPosition: toText(p.live_position_key) !== null,
    games: toInt(p.games, 0),
    liveGames: toInt(p.live_games, 0),
    white: toText(p.live_white),
    black: toText(p.live_black),
    whiteTitle: toText(p.live_white_title),
    blackTitle: toText(p.live_black_title),
    average: toInt(p.live_average, 0),
    move: Math.max(0, toInt(p.live_move, 0)),
  };
}
