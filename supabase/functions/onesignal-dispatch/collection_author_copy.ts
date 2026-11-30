/**
 * A starred author's new collection (Trello #1457). gamebase queues
 * `collection_author_published` the first time a collection is published,
 * with the catalog ids of its authors. A reader who starred one of them
 * (`user_favorite_events.event_id = 'collection_author:<id>'`) hears about
 * it, unless they chose Just star (`metadata.starAlertsOptIn: false`).
 */

export type AuthorPublication = {
  slug: string;
  title: string;
  kind: string | null;
  authors: { id: string; name: string }[];
};

/** The outbox payload gamebase writes, read safely: authors without an id
 * or a name are dropped, and so is a repeated id. */
export function authorPublicationFromPayload(
  payload: Record<string, unknown> | null | undefined,
): AuthorPublication {
  const p = payload ?? {};
  const authors: { id: string; name: string }[] = [];
  const seen = new Set<string>();
  for (const raw of Array.isArray(p.authors) ? p.authors : []) {
    if (!raw || typeof raw !== "object") continue;
    const entry = raw as Record<string, unknown>;
    const id = typeof entry.id === "string" ? entry.id.trim() : "";
    const name = typeof entry.name === "string" ? entry.name.trim() : "";
    if (!id || !name || seen.has(id)) continue;
    seen.add(id);
    authors.push({ id, name });
  }
  return {
    slug: typeof p.slug === "string" ? p.slug.trim() : "",
    title: typeof p.title === "string" ? p.title.trim() : "",
    kind: typeof p.kind === "string" ? p.kind : null,
    authors,
  };
}

/** The favorites row id that stars author [id]. */
export function authorStarId(id: string): string {
  return `collection_author:${id}`;
}

/** A Just star stays quiet; every other star (no answer included) notifies. */
export function authorStarNotifies(choice: unknown): boolean {
  return choice !== false && choice !== "false";
}

/** Each user once, with the authors they starred, in the payload's order. */
export function authorStarRecipients(
  rows: { user_id: string | null; event_id: string; opt_in: unknown }[],
  authors: { id: string; name: string }[],
): Map<string, string[]> {
  const byStar = new Map(authors.map((a) => [authorStarId(a.id), a.name]));
  const starred = new Map<string, Set<string>>();
  for (const row of rows) {
    const name = byStar.get(row.event_id);
    if (!row.user_id || !name || !authorStarNotifies(row.opt_in)) continue;
    const names = starred.get(row.user_id) ?? new Set<string>();
    names.add(name);
    starred.set(row.user_id, names);
  }
  const order = authors.map((a) => a.name);
  return new Map(
    [...starred].map(([user, names]) => [
      user,
      order.filter((name) => names.has(name)),
    ]),
  );
}

/** "A", "A and B", "A, B and C". */
function joinNames(names: string[]): string {
  if (names.length <= 1) return names[0] ?? "";
  return `${names.slice(0, -1).join(", ")} and ${names[names.length - 1]}`;
}

/** The words, naming only the authors this reader starred:
 * "New from Anna Rudolf" / "Najdorf Notes is out now. Tap to open it." */
export function authorPublishedCopy(
  publication: AuthorPublication,
  starredNames: string[],
): { title: string; body: string } {
  const names = starredNames.length
    ? starredNames
    : publication.authors.map((a) => a.name);
  const who = joinNames(names) || "an author you starred";
  const what = publication.kind === "event"
    ? "a new event collection"
    : publication.kind === "book"
    ? "a new book"
    : "a new collection";
  return {
    title: `New from ${who}`,
    body: publication.title
      ? `${publication.title} is out now. Tap to open it.`
      : `${who} just published ${what}. Tap to open it.`,
  };
}
