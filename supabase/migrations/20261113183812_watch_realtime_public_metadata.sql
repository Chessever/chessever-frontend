-- Public watch surfaces receive the same committed rows as the phone.
-- These tables already allow public SELECT through RLS; grants and policies
-- stay unchanged. Games, rounds and settings are already published.
DO $$
DECLARE
  watched_table text;
BEGIN
  FOREACH watched_table IN ARRAY ARRAY['group_broadcasts', 'tours', 'positions', 'evals']
  LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime'
        AND schemaname = 'public' AND tablename = watched_table
    ) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', watched_table);
    END IF;
  END LOOP;
END $$;
