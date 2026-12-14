/**
 * Run: deno test --allow-read supabase/functions/onesignal-dispatch/prep_copy_test.ts
 */
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  prepDownloadCopy,
  prepDownloadPushFromPayload,
  type PrepDownloadPush,
  prepGamesAddedCopy,
  type PrepGamesPush,
  prepGamesPushFromPayload,
} from "./prep_copy.ts";

function push(overrides: Partial<PrepGamesPush>): PrepGamesPush {
  return {
    profileName: "Vasif Durarbayli",
    profileTitle: "GM",
    games: 7,
    accounts: [{ source: "lichess", username: "durarbayli" }],
    earlierToday: 0,
    otherPlayers: 0,
    profileKind: null,
    ...overrides,
  };
}

Deno.test("leads with the player and the count", () => {
  assertEquals(prepGamesAddedCopy(push({})), {
    title: "GM Vasif Durarbayli played 7 games today!",
    body: "Fresh from durarbayli on Lichess. Tap to see all 7.",
  });
});

Deno.test("a later push the same day says more, and the day's total", () => {
  assertEquals(
    prepGamesAddedCopy(push({
      profileName: "Magnus Carlsen",
      games: 12,
      earlierToday: 9,
      accounts: [{ source: "lichess", username: "DrNykterstein" }],
    })),
    {
      title: "GM Magnus Carlsen played 12 more games today!",
      body:
        "Fresh from DrNykterstein on Lichess. That's 21 today. Tap to see all 12.",
    },
  );
});

Deno.test("a different player's earlier push is not 'more'", () => {
  // earlierToday counts this player only: another player's push leaves it 0.
  assertEquals(
    prepGamesAddedCopy(push({ earlierToday: 0 })).title,
    "GM Vasif Durarbayli played 7 games today!",
  );
});

Deno.test("two accounts, and the other players who played", () => {
  const copy = prepGamesAddedCopy(push({
    accounts: [
      { source: "chesscom", username: "Hikaru" },
      { source: "lichess", username: "DrNykterstein" },
    ],
    profileName: "Hikaru Nakamura",
    otherPlayers: 2,
  }));
  assertEquals(
    copy.body,
    "Fresh from Hikaru on Chess.com and DrNykterstein on Lichess. 2 more of your players are playing too. Tap to see all 7.",
  );
});

Deno.test("says how many games, one or many", () => {
  assertEquals(
    prepGamesAddedCopy(push({ games: 1 })),
    {
      title: "GM Vasif Durarbayli played 1 game today!",
      body: "Fresh from durarbayli on Lichess. Tap to see it.",
    },
  );
  assertEquals(
    prepGamesAddedCopy(push({ games: 1, earlierToday: 4 })).title,
    "GM Vasif Durarbayli played 1 more game today!",
  );
  assertEquals(
    prepGamesAddedCopy(push({ otherPlayers: 1 })).body,
    "Fresh from durarbayli on Lichess. Another of your players is playing too. Tap to see all 7.",
  );
});

Deno.test("no title, or a name that already carries it, is not doubled", () => {
  assertEquals(
    prepGamesAddedCopy(push({ profileTitle: null })).title,
    "Vasif Durarbayli played 7 games today!",
  );
  assertEquals(
    prepGamesAddedCopy(push({ profileName: "GM Vasif Durarbayli" })).title,
    "GM Vasif Durarbayli played 7 games today!",
  );
});

Deno.test("no named account still reads", () => {
  assertEquals(
    prepGamesAddedCopy(push({ accounts: [] })).body,
    "Fresh games are in. Tap to see all 7.",
  );
});

Deno.test("the payload is read defensively", () => {
  const read = prepGamesPushFromPayload({
    profile_name: "Vasif Durarbayli",
    profile_title: "GM",
    accounts: [{ source: "lichess", username: "durarbayli" }, { bad: 1 }, null],
    earlier_today: "5",
    added: "12",
  });
  assertEquals(read.accounts, [{ source: "lichess", username: "durarbayli" }]);
  assertEquals(read.earlierToday, 5);
  assertEquals(read.games, 12);
  assertEquals(read.otherPlayers, 0);
  // Rows queued before earlier_today existed read as a first push.
  assertEquals(prepGamesPushFromPayload({ slot: 2 }).earlierToday, 0);
});

Deno.test("the reader's own profile speaks to them, never about them", () => {
  const own = push({
    profileKind: "mine",
    profileName: "Berkay",
    profileTitle: null,
    games: 7,
    accounts: [
      { source: "lichess", username: "berkay" },
      { source: "chesscom", username: "berkay" },
    ],
  });
  assertEquals(prepGamesAddedCopy(own), {
    title: "7 new games of yours. Spot the leak?",
    body:
      "They're all in Prep on Lichess and Chess.com. Tap to see the opening you keep reaching, and how it's really going.",
  });
});

Deno.test("the reader's one new game", () => {
  assertEquals(
    prepGamesAddedCopy(push({ profileKind: "mine", games: 1 })),
    {
      title: "Your new game is in. Where did it turn?",
      body:
        "It's waiting in Prep, next to every game you've played on Lichess. Tap to find the move that decided it.",
    },
  );
});

Deno.test("the reader's later push gives the day's total", () => {
  assertEquals(
    prepGamesAddedCopy(
      push({ profileKind: "mine", games: 4, earlierToday: 6, otherPlayers: 2 }),
    ),
    {
      title: "10 games today. Still the same opening?",
      body:
        "4 more on Lichess just landed in Prep. 2 of your players are at it too. Tap to see which lines held up and which keep costing you.",
    },
  );
});

function download(overrides: Partial<PrepDownloadPush>): PrepDownloadPush {
  return {
    profileName: "Magnus Carlsen",
    profileTitle: "GM",
    profileKind: null,
    source: "lichess",
    username: "DrNykterstein",
    games: 3842,
    errorCode: null,
    failed: false,
    ...overrides,
  };
}

Deno.test("a ready snapshot says it waits on the server, with the count", () => {
  assertEquals(prepDownloadCopy(download({})), {
    title: "GM Magnus Carlsen's games are ready to download",
    body:
      "3,842 games from DrNykterstein on Lichess. Tap to finish the download.",
  });
  assertEquals(prepDownloadCopy(download({ games: 1 })).body,
    "1 game from DrNykterstein on Lichess. Tap to finish the download.");
  // No count from the server: the words carry no invented number.
  assertEquals(prepDownloadCopy(download({ games: 0 })).body,
    "DrNykterstein on Lichess is ready on our server. Tap to finish the download.");
});

Deno.test("a snapshot the server counted at 0 says nothing matched", () => {
  assertEquals(prepDownloadCopy(download({ games: 0, gamesKnown: true })), {
    title: "No games matched your download options",
    body:
      "Nothing from DrNykterstein on Lichess matched. Open Prep to choose other time controls or dates.",
  });
  assertEquals(
    prepDownloadPushFromPayload({ games: 0, games_known: true }, false)
      .gamesKnown,
    true,
  );
});

Deno.test("the reader's own ready snapshot speaks to them", () => {
  assertEquals(
    prepDownloadCopy(
      download({ profileKind: "mine", profileTitle: null, games: 7 }),
    ),
    {
      title: "Your games are ready to download",
      body: "7 games from DrNykterstein on Lichess. Tap to finish the download.",
    },
  );
});

Deno.test("a failed download says why, and what to do", () => {
  assertEquals(
    prepDownloadCopy(download({ failed: true, errorCode: "too_large" })),
    {
      title: "That download didn't finish",
      body:
        "That Lichess selection for DrNykterstein on Lichess is too large to prepare. Open Prep to choose fewer time controls or a shorter period.",
    },
  );
  assertEquals(
    prepDownloadCopy(download({ failed: true, errorCode: "not_found" })).body,
    "We couldn't find DrNykterstein on Lichess anymore. Open Prep to check the account name.",
  );
  assertEquals(
    prepDownloadCopy(download({ failed: true, errorCode: "timeout" })).body,
    "Preparing GM Magnus Carlsen's games on Lichess is taking longer than expected. Open Prep and try again in a bit.",
  );
  assertEquals(
    prepDownloadCopy(download({ failed: true, errorCode: null })).body,
    "We couldn't finish downloading DrNykterstein on Lichess. Open Prep to try again.",
  );
});

Deno.test("a download payload is read defensively", () => {
  const read = prepDownloadPushFromPayload({
    profile_name: "Magnus Carlsen",
    profile_title: "GM",
    source: "lichess",
    username: "DrNykterstein",
    games: "120",
    error_code: 7,
  }, false);
  assertEquals(read.games, 120);
  assertEquals(read.errorCode, null);
  assertEquals(read.failed, false);
  assertEquals(prepDownloadPushFromPayload({}, true).games, 0);
});

Deno.test("profile_kind is read from the payload", () => {
  assertEquals(
    prepGamesPushFromPayload({ profile_kind: "mine" }).profileKind,
    "mine",
  );
  assertEquals(prepGamesPushFromPayload({}).profileKind, null);
});
