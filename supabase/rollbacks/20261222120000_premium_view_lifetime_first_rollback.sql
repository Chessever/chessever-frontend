-- Rollback for 20261222120000_premium_view_lifetime_first.sql: the definition
-- live on production before it (pg_get_viewdef, 2026-12-22), which is the
-- desktop repo's 20261020143000_shared_premium_authority.sql. Grants and owner
-- are kept by CREATE OR REPLACE.
-- Run with: supabase db query --linked -f supabase/rollbacks/20261222120000_premium_view_lifetime_first_rollback.sql

begin;

set local lock_timeout = '3s';

create or replace view public.user_premium_view
with (security_invoker = true) as
select distinct on (s.user_id)
  s.user_id, s.status, s.provider, s.tier, s.current_period_end,
  s.cancel_at, s.trial_end, s.product_id, s.interval, s.is_premium
from (
  select subscriptions.*,
    (
      (subscriptions.status in ('active', 'trialing')
        and (subscriptions.current_period_end is null
          or subscriptions.current_period_end > now()))
      or
      (subscriptions.status = 'past_due'
        and subscriptions.current_period_end is not null
        and subscriptions.current_period_end > now()
        and (subscriptions.provider <> 'stripe'
          or subscriptions.current_period_start is null
          or subscriptions.current_period_start + interval '30 days' > now()))
    ) as is_premium
  from public.subscriptions
  where not (
    subscriptions.provider = 'revenuecat'
    and exists (
      select 1 from public.subscriptions as direct
      where direct.user_id = subscriptions.user_id
        and direct.provider = 'stripe'
        and direct.product_id = subscriptions.product_id
    )
  )
) as s
order by s.user_id, s.is_premium desc,
  (s.provider = 'stripe' and s.stripe_customer_id is not null) desc,
  (s.provider = 'stripe') desc,
  (s.status in ('active', 'trialing')) desc,
  s.current_period_end desc nulls last, s.updated_at desc;

commit;
