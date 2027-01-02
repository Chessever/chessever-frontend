-- Applied to production (oelbsuggrzyqwzmvidju) on 2027-01-02 10:59 UTC, 2.6 s, 792 kB.
-- The website looks a section up by its slug; without the index every question read
-- the whole table (566,230 questions in 63.7 h, 5.4 ms and 1,997 blocks each).
-- Afterwards: valid, 5 blocks a question. Run it alone: CONCURRENTLY does not work
-- inside a transaction.
create index concurrently if not exists tours_slug_idx on public.tours (slug);

-- Way back, and the repair when a build was interrupted (indisvalid = false):
-- drop index concurrently if exists public.tours_slug_idx;
