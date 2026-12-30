-- Allow service_role (used by chessever-streaks Worker throttle gate) to call
-- public.get_strict_live_group_broadcast_ids(text[], integer).
grant execute on function public.get_strict_live_group_broadcast_ids(text[], integer) to service_role;
