-- A member with an active Lifetime is shown Lifetime, not an older dated plan.
--
-- Someone who turns off renewal on an annual plan and then buys Lifetime has
-- two active Stripe rows until the annual one ends: year (current_period_end
-- set) and lifetime (current_period_end null). user_premium_view sorted them
-- by current_period_end DESC NULLS LAST, so the dated row won, the entitlement
-- function answered interval = year, and both the desktop Premium page and
-- stripe-checkout's duplicate guard (which refuse a second Lifetime only when
-- interval = lifetime) would sell Lifetime again.
--
-- One new sort key, right after is_premium: an active Lifetime row first.
-- Everything else is the definition live on production (last defined by the
-- desktop repo's 20261020143000_shared_premium_authority.sql): same rows, same
-- columns, same is_premium rule. CREATE OR REPLACE keeps the owner and grants;
-- security_invoker is restated because the option list is replaced.
--
-- is_premium cannot change for anyone: it still sorts first, so a user has a
-- premium row on top exactly when they did before. Readers that use only
-- is_premium (_user_has_premium, chat_get_entitlement, the feed functions,
-- admin audiences, gamebase, collections) are therefore unaffected. Readers of
-- the plan columns: the entitlement function (phone, desktop, web account
-- page), revenuecat-sync (its log line) and admin_portal.users.
--
-- Production simulation (read-only, 2026-12-22): 290 rows and 175 premium
-- members before and after; 1 member changes, from year to lifetime.
--
-- Rollback: supabase/rollbacks/20261222120000_premium_view_lifetime_first_rollback.sql
-- Test:     supabase/tests/premium_view_lifetime_first.sql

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
  -- An active Lifetime outranks every dated plan. Null-safe on purpose: store
  -- and RevenueCat rows have no interval, and DESC would sort a null first.
  (s.is_premium and s.interval is not distinct from 'lifetime') desc,
  (s.provider = 'stripe' and s.stripe_customer_id is not null) desc,
  (s.provider = 'stripe') desc,
  (s.status in ('active', 'trialing')) desc,
  s.current_period_end desc nulls last, s.updated_at desc;

commit;
