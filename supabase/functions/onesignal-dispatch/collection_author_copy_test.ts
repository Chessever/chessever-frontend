import { assertEquals } from "jsr:@std/assert";
import {
  authorPublicationFromPayload,
  authorPublishedCopy,
  authorStarId,
  authorStarNotifies,
  authorStarRecipients,
} from "./collection_author_copy.ts";

const ANN = "credit:0123456789abcdef0123456789abcdef";
const BOB = "account:fedcba9876543210fedcba9876543210";

Deno.test("the payload is read safely", () => {
  assertEquals(
    authorPublicationFromPayload({
      slug: " najdorf-notes ",
      title: "Najdorf Notes",
      kind: "book",
      authors: [
        { id: ANN, name: "Ann" },
        { id: ANN, name: "Ann again" },
        { id: "", name: "Nobody" },
        { id: BOB },
        "junk",
        { id: BOB, name: " Bob " },
      ],
    }),
    {
      slug: "najdorf-notes",
      title: "Najdorf Notes",
      kind: "book",
      authors: [{ id: ANN, name: "Ann" }, { id: BOB, name: "Bob" }],
    },
  );
  assertEquals(authorPublicationFromPayload(null), {
    slug: "",
    title: "",
    kind: null,
    authors: [],
  });
});

Deno.test("only Just star stays quiet", () => {
  assertEquals(authorStarNotifies(undefined), true);
  assertEquals(authorStarNotifies(null), true);
  assertEquals(authorStarNotifies(true), true);
  assertEquals(authorStarNotifies(false), false);
  assertEquals(authorStarNotifies("false"), false);
});

Deno.test("each reader once, with the starred authors in credit order", () => {
  const authors = [{ id: ANN, name: "Ann" }, { id: BOB, name: "Bob" }];
  const recipients = authorStarRecipients([
    { user_id: "u1", event_id: authorStarId(BOB), opt_in: null },
    { user_id: "u1", event_id: authorStarId(ANN), opt_in: true },
    { user_id: "u2", event_id: authorStarId(ANN), opt_in: false },
    { user_id: "u3", event_id: "collection_author:other", opt_in: true },
    { user_id: null, event_id: authorStarId(ANN), opt_in: true },
  ], authors);
  assertEquals([...recipients], [["u1", ["Ann", "Bob"]]]);
});

Deno.test("the copy names the starred authors and the collection", () => {
  const publication = {
    slug: "najdorf-notes",
    title: "Najdorf Notes",
    kind: "book",
    authors: [{ id: ANN, name: "Ann" }, { id: BOB, name: "Bob" }],
  };
  assertEquals(authorPublishedCopy(publication, ["Bob"]), {
    title: "New from Bob",
    body: "Najdorf Notes is out now. Tap to open it.",
  });
  assertEquals(authorPublishedCopy(publication, ["Ann", "Bob"]).title, "New from Ann and Bob");
  assertEquals(
    authorPublishedCopy({ ...publication, title: "", kind: "event" }, ["Ann"]).body,
    "Ann just published a new event collection. Tap to open it.",
  );
});
