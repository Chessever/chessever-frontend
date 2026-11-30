// The collection price ladder (CONTRACT §1). One rule, three copies:
//   gamebase                src/services/collection-price-ladder.ts
//   chessever-frontend      supabase/functions/_shared/collection_price_ladder.ts (this file)
//   chessever_web_frontend  src/lib/collection-price-ladder.ts
// Change one, change all three, each with its 40-row table test.
//
// Tier n (1-40) costs 999 + (n-1)*1000 US cents: 9.99 to 399.99. The product id
// is "col_" plus the cents padded to 4 digits, the same id on the App Store,
// Google Play, RevenueCat and as the Stripe Price lookup_key.

export const LADDER_TIERS = 40;

export function isLadderTier(tier: unknown): tier is number {
  return typeof tier === "number" && Number.isInteger(tier) && tier >= 1 &&
    tier <= LADDER_TIERS;
}

export function tierUsdCents(tier: number): number {
  if (!isLadderTier(tier)) throw new RangeError(`Not a ladder tier: ${tier}`);
  return 999 + (tier - 1) * 1000;
}

export function tierProductId(tier: number): string {
  return `col_${String(tierUsdCents(tier)).padStart(4, "0")}`;
}

const PRODUCT_ID = /^col_(\d{4,5})$/;

/** Inverse of tierProductId; null for anything off the ladder. */
export function tierFromProductId(productId: unknown): number | null {
  if (typeof productId !== "string") return null;
  const match = PRODUCT_ID.exec(productId);
  if (!match) return null;
  const cents = Number(match[1]);
  if ((cents - 999) % 1000 !== 0) return null;
  const tier = (cents - 999) / 1000 + 1;
  if (!isLadderTier(tier)) return null;
  // Reject non-canonical spellings such as col_00999.
  return tierProductId(tier) === productId ? tier : null;
}

export function isCollectionProductId(productId: unknown): boolean {
  return tierFromProductId(productId) !== null;
}

export type LadderPrice = { tier: number; productId: string; usdCents: number };

export function ladderPrice(tier: number): LadderPrice {
  return { tier, productId: tierProductId(tier), usdCents: tierUsdCents(tier) };
}

/** Every tier, in order: the table the store and Stripe scripts create. */
export function ladder(): LadderPrice[] {
  return Array.from({ length: LADDER_TIERS }, (_, i) => ladderPrice(i + 1));
}
