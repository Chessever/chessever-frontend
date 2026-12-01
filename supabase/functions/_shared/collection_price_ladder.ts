// The collection price ladder (CONTRACT §1). One rule, three copies:
//   gamebase                src/services/collection-price-ladder.ts
//   chessever-frontend      supabase/functions/_shared/collection_price_ladder.ts (this file)
//   chessever_web_frontend  src/lib/collection-price-ladder.ts
// Change one, change all three, each with its 40-row table test.
//
// Tier n (1-40) costs 999 + (n-1)*1000 US cents: 9.99 to 399.99. The product id
// is "col_" plus the cents padded to 4 digits, the same id on the App Store,
// Google Play, RevenueCat and as the Stripe Price lookup_key.
//
// The Mac App Store edition sells the same ladder under its own ids, "mac_"
// plus the col_ id (CONTRACT §9): mac_col_0999 to mac_col_39999. Only this copy
// reads them; gamebase always answers the col_ id and the client maps it.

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

export const MAC_PRODUCT_PREFIX = "mac_";

/** The Mac App Store id of a tier: mac_col_0999 ... mac_col_39999. */
export function tierMacProductId(tier: number): string {
  return MAC_PRODUCT_PREFIX + tierProductId(tier);
}

const PRODUCT_ID = /^(mac_)?col_(\d{4,5})$/;

/**
 * Inverse of tierProductId and tierMacProductId; null for anything off the
 * ladder.
 */
export function tierFromProductId(productId: unknown): number | null {
  if (typeof productId !== "string") return null;
  const match = PRODUCT_ID.exec(productId);
  if (!match) return null;
  const cents = Number(match[2]);
  if ((cents - 999) % 1000 !== 0) return null;
  const tier = (cents - 999) / 1000 + 1;
  if (!isLadderTier(tier)) return null;
  // Reject non-canonical spellings such as col_00999.
  const canonical = match[1] ? tierMacProductId(tier) : tierProductId(tier);
  return canonical === productId ? tier : null;
}

/** A ladder id of the Mac App Store edition (mac_col_...). */
export function isMacProductId(productId: unknown): boolean {
  return typeof productId === "string" &&
    productId.startsWith(MAC_PRODUCT_PREFIX) &&
    tierFromProductId(productId) !== null;
}

/**
 * The store product id of a tier on a sales channel: mac_col_ on the Mac App
 * Store, col_ everywhere else (App Store, Play, and the Stripe lookup_key).
 */
export function channelProductId(tier: number, channel: string): string {
  return channel === "mac_app_store"
    ? tierMacProductId(tier)
    : tierProductId(tier);
}

/**
 * Whether a ladder product id belongs to a store: mac_col_ ids only to the
 * Mac App Store, col_ ids to every other store. False off the ladder.
 */
export function productFitsProvider(
  productId: unknown,
  provider: string | null,
): boolean {
  if (tierFromProductId(productId) === null || !provider) return false;
  return isMacProductId(productId) === (provider === "mac_app_store");
}

export function isCollectionProductId(productId: unknown): boolean {
  return tierFromProductId(productId) !== null;
}

export type LadderPrice = { tier: number; productId: string; usdCents: number };

export function ladderPrice(tier: number): LadderPrice {
  return { tier, productId: tierProductId(tier), usdCents: tierUsdCents(tier) };
}

/** A ladder price with the product id the channel's store sells it under. */
export function channelPrice(price: LadderPrice, channel: string): LadderPrice {
  return { ...price, productId: channelProductId(price.tier, channel) };
}

/** Every tier, in order: the table the store and Stripe scripts create. */
export function ladder(): LadderPrice[] {
  return Array.from({ length: LADDER_TIERS }, (_, i) => ladderPrice(i + 1));
}
