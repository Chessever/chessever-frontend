// Collection offers as gamebase sells them (CONTRACT §2.6), plus the edge
// environment the purchase functions read. Server to server only: the
// commerce route needs the first-party X-API-Key and X-Commerce-Key.

import {
  isLadderTier,
  type LadderPrice,
  ladderPrice,
} from "./collection_price_ladder.ts";

export type CollectionMode =
  | "free"
  | "premium"
  | "premium_or_paid"
  | "paid"
  | "paid_discount";
export type PriceKind = "full" | "premium";
export type SalesChannel =
  | "app_store"
  | "play_store"
  | "stripe"
  | "mac_app_store";

const MODES: CollectionMode[] = [
  "free",
  "premium",
  "premium_or_paid",
  "paid",
  "paid_discount",
];
const CHANNELS: SalesChannel[] = [
  "app_store",
  "play_store",
  "stripe",
  "mac_app_store",
];

export function isSalesChannel(value: unknown): value is SalesChannel {
  return CHANNELS.includes(value as SalesChannel);
}

export function isStoreChannel(
  value: unknown,
): value is "app_store" | "play_store" {
  return value === "app_store" || value === "play_store";
}

/** The channels that buy through RevenueCat: the phone stores and the Mac App Store. */
export type RevenueCatChannel = "app_store" | "play_store" | "mac_app_store";

/** isStoreChannel plus the Mac App Store edition (CONTRACT §9). */
export function isRevenueCatChannel(
  value: unknown,
): value is RevenueCatChannel {
  return isStoreChannel(value) || value === "mac_app_store";
}

/** GET /api/commerce/collections/:idOrSlug */
export type CommerceCollection = {
  id: string;
  slug: string;
  title: string | null;
  kind: string | null;
  coverUrl: string | null;
  status: string | null;
  mode: CollectionMode;
  priceTier: number | null;
  premiumPriceTier: number | null;
  ownerUserId: string | null;
  ownerAuthProject: string | null;
  authorRef: string | null;
};

export type CollectionCard = {
  id: string;
  slug: string;
  title: string | null;
  cover_url: string | null;
};

export type OfferLookup = (
  idOrSlug: string,
) => Promise<CommerceCollection | null>;

export class GamebaseUnavailable extends Error {}

const str = (value: unknown): string | null =>
  typeof value === "string" && value.length > 0 ? value : null;
const int = (value: unknown): number | null =>
  typeof value === "number" && Number.isInteger(value) ? value : null;

export function parseCommerceCollection(
  raw: unknown,
): CommerceCollection | null {
  if (!raw || typeof raw !== "object") return null;
  const value = raw as Record<string, unknown>;
  const id = str(value.id);
  const slug = str(value.slug);
  if (!id || !slug) return null;
  const mode = MODES.includes(value.mode as CollectionMode)
    ? value.mode as CollectionMode
    // Unknown modes are never sold and never treated as free.
    : "premium";
  return {
    id,
    slug,
    title: str(value.title),
    kind: str(value.kind),
    coverUrl: str(value.coverUrl),
    status: str(value.status),
    mode,
    priceTier: int(value.priceTier),
    premiumPriceTier: int(value.premiumPriceTier),
    ownerUserId: str(value.ownerUserId),
    ownerAuthProject: str(value.ownerAuthProject),
    authorRef: str(value.authorRef),
  };
}

export function gamebaseCommerceClient(
  options: {
    base?: string;
    apiKey?: string;
    commerceKey?: string;
    fetcher?: typeof fetch;
    timeoutMs?: number;
  } = {},
): OfferLookup {
  const base = (options.base ?? Deno.env.get("GAMEBASE_API_BASE") ??
    "https://service.chessever.com").replace(/\/+$/, "");
  const apiKey = options.apiKey ?? Deno.env.get("GAMEBASE_API_KEY") ?? "";
  const commerceKey = options.commerceKey ??
    Deno.env.get("GAMEBASE_COMMERCE_KEY") ?? "";
  const fetcher = options.fetcher ?? fetch;
  return async (idOrSlug) => {
    if (!apiKey || !commerceKey) {
      throw new GamebaseUnavailable("Gamebase commerce keys are not set");
    }
    let response: Response;
    try {
      response = await fetcher(
        `${base}/api/commerce/collections/${encodeURIComponent(idOrSlug)}`,
        {
          headers: {
            "X-API-Key": apiKey,
            "X-Commerce-Key": commerceKey,
            Accept: "application/json",
          },
          signal: AbortSignal.timeout(options.timeoutMs ?? 8_000),
        },
      );
    } catch (error) {
      throw new GamebaseUnavailable(`Gamebase lookup failed: ${error}`);
    }
    if (response.status === 404) {
      await response.body?.cancel();
      return null;
    }
    if (!response.ok) {
      await response.body?.cancel();
      throw new GamebaseUnavailable(`Gamebase returned ${response.status}`);
    }
    const parsed = parseCommerceCollection(await response.json());
    if (!parsed) throw new GamebaseUnavailable("Gamebase answered no offer");
    return parsed;
  };
}

/**
 * The modes sold at a price (CONTRACT §11.1). premium_or_paid is one of them
 * for ownership, the offer and the sales switches, but a Premium member reads
 * it without buying (premiumIncluded).
 */
export function isPaidMode(mode: CollectionMode): boolean {
  return mode === "paid" || mode === "paid_discount" ||
    mode === "premium_or_paid";
}

/** premium_or_paid opens for a Premium member: there is nothing to sell them. */
export function premiumIncluded(
  mode: CollectionMode,
  premiumMember: boolean,
): boolean {
  return mode === "premium_or_paid" && premiumMember;
}

/** The ladder prices of a sold collection, or null when it is not sellable. */
export function offerPrices(
  offer: CommerceCollection,
): { full: LadderPrice; premium: LadderPrice | null } | null {
  if (!isPaidMode(offer.mode) || !isLadderTier(offer.priceTier)) return null;
  if (offer.mode === "paid") {
    return { full: ladderPrice(offer.priceTier), premium: null };
  }
  // premium_or_paid has one price: a Premium member pays nothing rather than
  // less, so a stored Premium price means a malformed offer (§11.1).
  if (offer.mode === "premium_or_paid") {
    if (offer.premiumPriceTier !== null) return null;
    return { full: ladderPrice(offer.priceTier), premium: null };
  }
  if (
    !isLadderTier(offer.premiumPriceTier) ||
    offer.premiumPriceTier >= offer.priceTier
  ) return null;
  return {
    full: ladderPrice(offer.priceTier),
    premium: ladderPrice(offer.premiumPriceTier),
  };
}

/** The Premium price goes only to a paid, active subscriber of paid_discount. */
export function priceKindFor(
  mode: CollectionMode,
  premiumEligible: boolean,
): PriceKind {
  return mode === "paid_discount" && premiumEligible ? "premium" : "full";
}

export function collectionCard(offer: CommerceCollection): CollectionCard {
  return {
    id: offer.id,
    slug: offer.slug,
    title: offer.title,
    cover_url: offer.coverUrl,
  };
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function isUuid(value: unknown): value is string {
  return typeof value === "string" && UUID.test(value);
}

/** The owner is a payable account only when it lives in this project. */
export function authorUserId(
  offer: CommerceCollection,
  projectRef: string | null,
): string | null {
  if (!isUuid(offer.ownerUserId)) return null;
  if (!projectRef || offer.ownerAuthProject !== projectRef) return null;
  return offer.ownerUserId;
}

export type CollectionEnv = {
  salesChannels: Set<string>;
  sandboxUserIds: Set<string>;
  /**
   * `COLLECTION_STORE_SANDBOX_OPEN=true`: a store (App Store, Play, Mac App
   * Store) sandbox purchase counts for every account, not only the
   * allowlist. On only while App Review tests collection purchases: the
   * reviewer signs in with their own account, whose id nobody knows in
   * advance. Never widens Stripe test grants or promotion codes.
   */
  storeSandboxOpen: boolean;
  tosConsent: boolean;
  projectRef: string | null;
};

const list = (value: string | undefined) =>
  new Set(
    (value ?? "").split(",").map((entry) => entry.trim()).filter(Boolean),
  );

export function collectionEnv(
  get: (name: string) => string | undefined = (name) => Deno.env.get(name),
): CollectionEnv {
  let projectRef: string | null = null;
  try {
    const host = new URL(get("SUPABASE_URL") ?? "").hostname;
    projectRef = host.endsWith(".supabase.co") ? host.split(".")[0] : null;
  } catch {
    projectRef = null;
  }
  return {
    salesChannels: list(get("COLLECTION_SALES_CHANNELS")),
    sandboxUserIds: new Set(
      [...list(get("COLLECTION_SANDBOX_USER_IDS"))].map((id) =>
        id.toLowerCase()
      ),
    ),
    storeSandboxOpen: get("COLLECTION_STORE_SANDBOX_OPEN") === "true",
    tosConsent: get("COLLECTION_CHECKOUT_TOS_CONSENT") === "true",
    projectRef,
  };
}

export function salesOpen(
  offer: CommerceCollection,
  channel: string,
  env: CollectionEnv,
): boolean {
  return offerPrices(offer) !== null && offer.status === "published" &&
    env.salesChannels.has(channel);
}

export function sandboxAllowed(env: CollectionEnv, userId: string): boolean {
  return env.sandboxUserIds.has(userId.toLowerCase());
}

/**
 * Whether a store sandbox purchase (or credit) counts for [userId]: the
 * allowlist, or every account while [CollectionEnv.storeSandboxOpen] is on.
 * Stripe paths keep [sandboxAllowed].
 */
export function storeSandboxAllowed(
  env: CollectionEnv,
  userId: string,
): boolean {
  return env.storeSandboxOpen || sandboxAllowed(env, userId);
}
