-- set_app_patch_policy is called only by the mobile-patch workflow, with the
-- public key (role anon) and its writer token. Signed-in users never need it:
-- revoke it from authenticated (Security Advisor 0029). The anon grant stays
-- on purpose; the token, checked against app_patch_private.writers, is the
-- authorization (Security Advisor 0028 lists it, by design).
revoke execute on function public.set_app_patch_policy(text, text, text, integer, text)
  from authenticated;
