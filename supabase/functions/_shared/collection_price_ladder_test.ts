import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import {
  isCollectionProductId,
  ladder,
  LADDER_TIERS,
  tierFromProductId,
  tierProductId,
  tierUsdCents,
} from "./collection_price_ladder.ts";

// The same 40 rows are pinned in gamebase and chessever_web_frontend.
const TABLE: Array<[number, number, string]> = [
  [1, 999, "col_0999"],
  [2, 1999, "col_1999"],
  [3, 2999, "col_2999"],
  [4, 3999, "col_3999"],
  [5, 4999, "col_4999"],
  [6, 5999, "col_5999"],
  [7, 6999, "col_6999"],
  [8, 7999, "col_7999"],
  [9, 8999, "col_8999"],
  [10, 9999, "col_9999"],
  [11, 10999, "col_10999"],
  [12, 11999, "col_11999"],
  [13, 12999, "col_12999"],
  [14, 13999, "col_13999"],
  [15, 14999, "col_14999"],
  [16, 15999, "col_15999"],
  [17, 16999, "col_16999"],
  [18, 17999, "col_17999"],
  [19, 18999, "col_18999"],
  [20, 19999, "col_19999"],
  [21, 20999, "col_20999"],
  [22, 21999, "col_21999"],
  [23, 22999, "col_22999"],
  [24, 23999, "col_23999"],
  [25, 24999, "col_24999"],
  [26, 25999, "col_25999"],
  [27, 26999, "col_26999"],
  [28, 27999, "col_27999"],
  [29, 28999, "col_28999"],
  [30, 29999, "col_29999"],
  [31, 30999, "col_30999"],
  [32, 31999, "col_31999"],
  [33, 32999, "col_32999"],
  [34, 33999, "col_33999"],
  [35, 34999, "col_34999"],
  [36, 35999, "col_35999"],
  [37, 36999, "col_36999"],
  [38, 37999, "col_37999"],
  [39, 38999, "col_38999"],
  [40, 39999, "col_39999"],
];

Deno.test("ladder: the 40-row table", () => {
  assertEquals(LADDER_TIERS, 40);
  assertEquals(TABLE.length, 40);
  for (const [tier, cents, productId] of TABLE) {
    assertEquals(tierUsdCents(tier), cents, `tier ${tier} cents`);
    assertEquals(tierProductId(tier), productId, `tier ${tier} product`);
    assertEquals(tierFromProductId(productId), tier, `${productId} tier`);
    assertEquals(isCollectionProductId(productId), true);
  }
  assertEquals(
    ladder().map((p) => [p.tier, p.usdCents, p.productId]),
    TABLE,
  );
});

Deno.test("ladder: anything off the ladder is null", () => {
  for (
    const id of [
      "col_0000",
      "col_1000",
      "col_0998",
      "col_40999",
      "col_00999",
      "col_999",
      "mac_col_0999",
      "COL_0999",
      "col_0999 ",
      "web_lifetime",
      "chessever_premium_monthly",
      "",
      null,
      undefined,
      2999,
    ]
  ) {
    assertEquals(tierFromProductId(id), null, String(id));
    assertEquals(isCollectionProductId(id), false);
  }
});

Deno.test("ladder: tiers outside 1..40 throw", () => {
  for (const tier of [0, 41, -1, 1.5, NaN]) {
    assertThrows(() => tierUsdCents(tier));
    assertThrows(() => tierProductId(tier));
  }
});
