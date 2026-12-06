-- One-click gift opening from the recipient's own email.
--
-- The gift email's button carries a second secret, email_token, that only
-- that email contains: the buyer's success page, receipt and printed card
-- carry claim_token alone. Holding email_token proves control of
-- recipient_email, exactly what a magic link proves, so POST /gift/email-sign-in
-- signs the holder in as recipient_email (creating the account if there is
-- none) and the page claims the gift: no form, no password, no second email.
-- It works only while the gift is paid and unclaimed.
--
-- Additive: the column is nullable, and a gift without one falls back to
-- signing in with Google or Apple.

ALTER TABLE public.gift_subscriptions
  ADD COLUMN IF NOT EXISTS email_token text UNIQUE
    CHECK (email_token IS NULL OR length(email_token) >= 32);
