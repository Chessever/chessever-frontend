/**
 * What a push about one game carries for the Apple Watch app, which draws the
 * position itself (watch/apple, BoardAlertView). Phone builds route by `type`
 * and `game_id` and ignore the rest.
 */
export const BOARD_ALERT_CATEGORY = "game";
const BOARD_ALERT_TYPES = new Set(["game_started", "game_finished"]);

export function boardAlertData(
  event: string | null,
  game?: { fen?: string | null; last_move?: string | null } | null,
): Record<string, string> {
  const fields = { event, fen: game?.fen, last_move: game?.last_move };
  return Object.fromEntries(
    Object.entries(fields).filter(([, v]) => typeof v === "string" && v),
  ) as Record<string, string>;
}

/** Apple's category for a push about one board, else null. */
export function boardAlertCategory(
  data: Record<string, unknown> | null | undefined,
): string | null {
  return typeof data?.game_id === "string" &&
      BOARD_ALERT_TYPES.has(String(data.type))
    ? BOARD_ALERT_CATEGORY
    : null;
}
