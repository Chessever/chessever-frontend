-- Gift subscriptions: a year of ChessEver Premium bought on chessever.com for
-- someone else.
--
-- Flow:
--   1. The `gift` Edge Function (POST /checkout) inserts a row here in
--      'pending_payment' and opens a Stripe Checkout Session (mode: payment).
--   2. Its own Stripe webhook (POST /webhook, signing secret
--      GIFT_STRIPE_WEBHOOK_SECRET) or the buyer's success page (GET /status)
--      fulfils it exactly once: the row moves to 'paid' and two emails are
--      queued through the admin portal's SES queue (gift_queue_email): the
--      gift itself to the recipient at the buyer's chosen time, and a
--      confirmation with the link and code to the buyer at once.
--   3. The recipient opens the link, signs in, and POST /claim runs
--      gift_claim(): one public.subscriptions row, provider 'stripe',
--      interval 'year', starting now or when their current Premium ends.
--      user_premium_view, the entitlement function and therefore web,
--      desktop and the phone all read that row; nothing else changes.
--   4. A refund or a dispute (same webhook) cancels an unsent email, or
--      ends the claimed year (gift_reverse).
--
-- Only the service role touches any of this: RLS is on with no policies, and
-- the functions are granted to service_role alone.

CREATE TABLE IF NOT EXISTS public.gift_subscriptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- Short code a person can type or write in a card: KNGT-7Q4F-X2M9.
  code text NOT NULL UNIQUE CHECK (code ~ '^[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$'),
  -- Long secret for links. Whoever holds it can claim the gift.
  claim_token text NOT NULL UNIQUE CHECK (length(claim_token) >= 32),
  status text NOT NULL DEFAULT 'pending_payment'
    CHECK (status IN ('pending_payment', 'paid', 'claimed', 'refunded', 'expired')),
  months integer NOT NULL DEFAULT 12 CHECK (months IN (12)),
  tier integer NOT NULL CHECK (tier IN (1, 2, 3)),
  buyer_name text NOT NULL CHECK (length(btrim(buyer_name)) BETWEEN 1 AND 80),
  buyer_email text CHECK (buyer_email IS NULL OR (buyer_email = lower(buyer_email) AND length(buyer_email) <= 254)),
  buyer_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  recipient_name text NOT NULL CHECK (length(btrim(recipient_name)) BETWEEN 1 AND 80),
  recipient_email text NOT NULL CHECK (recipient_email = lower(recipient_email) AND length(recipient_email) <= 254),
  message text NOT NULL DEFAULT '' CHECK (length(message) <= 300),
  deliver_at timestamptz NOT NULL,
  deliver_timezone text,
  stripe_session_id text UNIQUE,
  stripe_payment_intent text,
  amount_cents integer,
  currency text,
  paid_at timestamptz,
  recipient_campaign_id uuid,
  buyer_campaign_id uuid,
  claimed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  claimed_at timestamptz,
  subscription_id uuid,
  starts_at timestamptz,
  ends_at timestamptz,
  reversed_reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS gift_subscriptions_payment_intent_idx
  ON public.gift_subscriptions (stripe_payment_intent);
CREATE INDEX IF NOT EXISTS gift_subscriptions_claimed_by_idx
  ON public.gift_subscriptions (claimed_by);

ALTER TABLE public.gift_subscriptions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.gift_subscriptions FROM anon, authenticated;
GRANT ALL ON public.gift_subscriptions TO service_role;

CREATE OR REPLACE FUNCTION public.gift_subscriptions_touch()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS gift_subscriptions_touch ON public.gift_subscriptions;
CREATE TRIGGER gift_subscriptions_touch BEFORE UPDATE ON public.gift_subscriptions
  FOR EACH ROW EXECUTE FUNCTION public.gift_subscriptions_touch();

-- Queue one transactional email through the admin portal's SES delivery
-- worker (chessever-admin-portal, notifications.chessever.com, every minute).
-- It becomes a one-recipient 'transactional' campaign that is already
-- scheduled, with its delivery due at p_send_at. The worker sends it as
-- "ChessEver <info@chessever.com>" and records bounces and complaints.
--
-- The contact row is created as transactional only (marketing_opt_in false),
-- and an existing opt-out or suppression is never cleared: a suppressed
-- address gets a 'suppressed' delivery and no email.
CREATE OR REPLACE FUNCTION public.gift_queue_email(
  p_email text,
  p_contact_name text,
  p_campaign_name text,
  p_subject text,
  p_html text,
  p_text text,
  p_reason text,
  p_send_at timestamptz
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_email text := lower(btrim(p_email));
  v_contact admin_portal.email_contacts%ROWTYPE;
  v_author uuid;
  v_campaign uuid;
BEGIN
  IF v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' OR length(v_email) > 254 THEN
    RAISE EXCEPTION 'gift_queue_email: invalid address' USING errcode = '22023';
  END IF;

  -- The campaign table requires an author. Gifts are written by the system,
  -- so they carry the oldest admin account, the same account every time.
  SELECT u.id INTO v_author
  FROM auth.users u
  WHERE jsonb_typeof(u.raw_app_meta_data -> 'broadcast_scopes') = 'array'
    AND u.raw_app_meta_data -> 'broadcast_scopes' ? 'broadcast:admin'
  ORDER BY u.created_at
  LIMIT 1;
  IF v_author IS NULL THEN
    RAISE EXCEPTION 'gift_queue_email: no admin account to author the email' USING errcode = 'P0001';
  END IF;

  INSERT INTO admin_portal.email_contacts (email, name, marketing_opt_in, consent_source)
  VALUES (v_email, left(coalesce(btrim(p_contact_name), ''), 160), false, 'ChessEver gift subscription')
  ON CONFLICT (email) DO UPDATE SET name = CASE
    WHEN admin_portal.email_contacts.name = '' THEN excluded.name
    ELSE admin_portal.email_contacts.name END
  RETURNING * INTO v_contact;

  INSERT INTO admin_portal.email_campaigns
    (created_by, name, kind, subject, html, text, reason, recipient_ids, scheduled_at, status)
  VALUES
    (v_author, left(p_campaign_name, 160), 'transactional', p_subject, p_html, p_text, p_reason,
     ARRAY[v_contact.id], p_send_at, 'scheduled')
  RETURNING id INTO v_campaign;

  INSERT INTO admin_portal.email_deliveries (campaign_id, contact_id, status, reason, next_attempt_at)
  VALUES (
    v_campaign,
    v_contact.id,
    CASE WHEN v_contact.suppressed THEN 'suppressed' ELSE 'pending' END,
    CASE WHEN v_contact.suppressed THEN 'address_suppressed' END,
    greatest(now(), p_send_at)
  );

  RETURN v_campaign;
END $$;

-- Cancel a queued gift email that has not been sent yet. Returns true when a
-- pending delivery was cancelled.
CREATE OR REPLACE FUNCTION public.gift_cancel_email(p_campaign uuid)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_count integer;
BEGIN
  IF p_campaign IS NULL THEN RETURN false; END IF;
  UPDATE admin_portal.email_deliveries
    SET status = 'canceled', reason = 'gift_reversed', updated_at = now()
    WHERE campaign_id = p_campaign AND status = 'pending';
  GET DIAGNOSTICS v_count = ROW_COUNT;
  UPDATE admin_portal.email_campaigns
    SET status = 'canceled', updated_at = now()
    WHERE id = p_campaign AND status IN ('draft', 'scheduled');
  RETURN v_count > 0;
END $$;

-- Fulfil a paid Checkout Session, exactly once however many callers race
-- (the webhook, its redeliveries, the buyer's success page). Locks the gift,
-- marks it paid, and queues each email only if it has not been queued yet.
-- The email bodies are built by the Edge Function and passed in.
CREATE OR REPLACE FUNCTION public.gift_fulfil(
  p_gift uuid,
  p_session text,
  p_payment_intent text,
  p_amount integer,
  p_currency text,
  p_buyer_email text,
  p_recipient_subject text,
  p_recipient_html text,
  p_recipient_text text,
  p_buyer_subject text,
  p_buyer_html text,
  p_buyer_text text
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  g public.gift_subscriptions%ROWTYPE;
  v_campaign uuid;
  v_buyer_email text;
BEGIN
  SELECT * INTO g FROM public.gift_subscriptions WHERE id = p_gift FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'gift_not_found' USING errcode = 'P0001'; END IF;
  IF g.stripe_session_id IS DISTINCT FROM p_session THEN
    RAISE EXCEPTION 'gift_session_mismatch' USING errcode = 'P0001';
  END IF;
  IF g.status = 'refunded' THEN
    RETURN jsonb_build_object('status', g.status);
  END IF;

  v_buyer_email := coalesce(g.buyer_email, nullif(lower(btrim(coalesce(p_buyer_email, ''))), ''));

  IF g.status IN ('pending_payment', 'expired') THEN
    UPDATE public.gift_subscriptions SET
      status = 'paid', paid_at = now(), stripe_payment_intent = p_payment_intent,
      amount_cents = p_amount, currency = p_currency, buyer_email = v_buyer_email
    WHERE id = g.id
    RETURNING * INTO g;
  END IF;

  IF g.recipient_campaign_id IS NULL THEN
    v_campaign := public.gift_queue_email(
      g.recipient_email, g.recipient_name,
      'Gift: ' || g.buyer_name || ' to ' || g.recipient_name,
      p_recipient_subject, p_recipient_html, p_recipient_text,
      'Gift subscription from ' || g.buyer_name, g.deliver_at);
    UPDATE public.gift_subscriptions SET recipient_campaign_id = v_campaign WHERE id = g.id;
  END IF;

  IF g.buyer_campaign_id IS NULL AND v_buyer_email IS NOT NULL AND p_buyer_html IS NOT NULL THEN
    v_campaign := public.gift_queue_email(
      v_buyer_email, g.buyer_name,
      'Gift receipt: ' || g.buyer_name || ' to ' || g.recipient_name,
      p_buyer_subject, p_buyer_html, p_buyer_text,
      'Gift purchase confirmation', now());
    UPDATE public.gift_subscriptions SET buyer_campaign_id = v_campaign WHERE id = g.id;
  END IF;

  RETURN jsonb_build_object('status', g.status);
END $$;

-- Claim a paid gift for p_user. Locks the gift, so two claims of one link
-- cannot both win. The year starts now, or when the user's current Premium
-- ends if they already have it; a user with Lifetime cannot use a gift
-- (they are told to pass it on, and the link stays claimable).
--
-- Errors (SQLSTATE P0001, message is the code the function returns):
--   gift_not_found, gift_not_paid, gift_already_claimed, gift_refunded,
--   already_lifetime
CREATE OR REPLACE FUNCTION public.gift_claim(p_token text, p_user uuid)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  g public.gift_subscriptions%ROWTYPE;
  v_lifetime boolean;
  v_current_end timestamptz;
  v_start timestamptz;
  v_end timestamptz;
  v_sub uuid;
BEGIN
  SELECT * INTO g FROM public.gift_subscriptions WHERE claim_token = p_token FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'gift_not_found' USING errcode = 'P0001'; END IF;
  IF g.status = 'claimed' THEN
    IF g.claimed_by = p_user THEN
      RETURN jsonb_build_object('gift_id', g.id, 'starts_at', g.starts_at, 'ends_at', g.ends_at, 'already', true);
    END IF;
    RAISE EXCEPTION 'gift_already_claimed' USING errcode = 'P0001';
  END IF;
  IF g.status = 'refunded' THEN RAISE EXCEPTION 'gift_refunded' USING errcode = 'P0001'; END IF;
  IF g.status <> 'paid' THEN RAISE EXCEPTION 'gift_not_paid' USING errcode = 'P0001'; END IF;

  SELECT
    bool_or(s.current_period_end IS NULL),
    max(s.current_period_end)
  INTO v_lifetime, v_current_end
  FROM public.subscriptions s
  WHERE s.user_id = p_user
    -- A trial is not paid time: the gift starts now rather than after it.
    AND s.status = 'active'
    AND (s.current_period_end IS NULL OR s.current_period_end > now());

  IF coalesce(v_lifetime, false) THEN
    RAISE EXCEPTION 'already_lifetime' USING errcode = 'P0001';
  END IF;

  v_start := greatest(now(), coalesce(v_current_end, now()));
  v_end := v_start + make_interval(months => g.months);

  INSERT INTO public.subscriptions (
    user_id, provider, status, tier, product_id, price_id, price_lookup_key, interval,
    currency, amount_cents, current_period_start, current_period_end,
    stripe_subscription_id, raw
  ) VALUES (
    p_user, 'stripe', 'active', g.tier, NULL, NULL, 'gift_annual', 'year',
    g.currency, g.amount_cents, v_start, v_end,
    'gift_' || g.id::text,
    jsonb_build_object('kind', 'gift', 'gift_id', g.id, 'from', g.buyer_name,
                       'payment_intent', g.stripe_payment_intent)
  )
  ON CONFLICT (stripe_subscription_id) DO NOTHING
  RETURNING id INTO v_sub;

  UPDATE public.gift_subscriptions SET
    status = 'claimed', claimed_by = p_user, claimed_at = now(),
    subscription_id = v_sub, starts_at = v_start, ends_at = v_end
  WHERE id = g.id;

  RETURN jsonb_build_object('gift_id', g.id, 'starts_at', v_start, 'ends_at', v_end, 'already', false);
END $$;

-- Undo a gift after a refund or a dispute. Unclaimed: cancel the queued
-- emails. Claimed: end the year now. Idempotent.
CREATE OR REPLACE FUNCTION public.gift_reverse(p_gift uuid, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  g public.gift_subscriptions%ROWTYPE;
BEGIN
  SELECT * INTO g FROM public.gift_subscriptions WHERE id = p_gift FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('found', false); END IF;
  IF g.status = 'refunded' THEN RETURN jsonb_build_object('found', true, 'already', true); END IF;

  PERFORM public.gift_cancel_email(g.recipient_campaign_id);

  IF g.status = 'claimed' THEN
    UPDATE public.subscriptions
      SET status = 'canceled', current_period_end = least(current_period_end, now()),
          canceled_at = now()
      WHERE stripe_subscription_id = 'gift_' || g.id::text;
  END IF;

  UPDATE public.gift_subscriptions
    SET status = 'refunded', reversed_reason = left(p_reason, 120)
    WHERE id = g.id;
  RETURN jsonb_build_object('found', true, 'was', g.status);
END $$;

REVOKE ALL ON FUNCTION public.gift_queue_email(text, text, text, text, text, text, text, timestamptz) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.gift_cancel_email(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.gift_claim(text, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.gift_fulfil(uuid, text, text, integer, text, text, text, text, text, text, text, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.gift_reverse(uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gift_queue_email(text, text, text, text, text, text, text, timestamptz) TO service_role;
GRANT EXECUTE ON FUNCTION public.gift_cancel_email(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.gift_claim(text, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.gift_fulfil(uuid, text, text, integer, text, text, text, text, text, text, text, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.gift_reverse(uuid, text) TO service_role;
