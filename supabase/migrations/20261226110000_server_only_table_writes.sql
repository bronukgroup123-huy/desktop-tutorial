-- ============================================================================
-- Таблиці public змінює лише сервер (Thin Client) + індекси зовнішніх ключів
--   * застосунок працює через Edge Functions і напряму в таблиці не пише: право запису ролей anon і
--     authenticated прибрано скрізь, зокрема для майбутніх таблиць. Читання (SELECT) і RLS — без змін;
--   * індекси для ключів, за якими видаляються дані акаунта, точки, ділянки й походу.
-- Відкат: GRANT INSERT, UPDATE, DELETE ON public.<таблиця> TO authenticated.
-- ============================================================================

REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON ALL TABLES IN SCHEMA public FROM PUBLIC, anon, authenticated;
REVOKE USAGE, UPDATE ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
  REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLES FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE USAGE, UPDATE ON SEQUENCES FROM PUBLIC, anon, authenticated;

-- пише в gdd_state — лише сервер
DO $$
DECLARE f REGPROCEDURE;
BEGIN
  FOR f IN SELECT p.oid::regprocedure FROM pg_proc p
           WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'upsert_gdd_state' LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', f);
  END LOOP;
END $$;

CREATE INDEX IF NOT EXISTS hikes_owner_idx ON public.hikes (owner_id);
CREATE INDEX IF NOT EXISTS point_shares_pick_idx ON public.point_shares (pick_id);
CREATE INDEX IF NOT EXISTS point_shares_owner_idx ON public.point_shares (owner_id);
CREATE INDEX IF NOT EXISTS point_shares_recipient_all_idx ON public.point_shares (recipient_id);
CREATE INDEX IF NOT EXISTS pick_confirmations_author_idx ON public.pick_confirmations (author_id);
CREATE INDEX IF NOT EXISTS quiz_reports_user_idx ON public.quiz_reports (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS user_reports_reporter_idx ON public.user_reports (reporter_id);
CREATE INDEX IF NOT EXISTS forecast_views_area_idx ON public.forecast_views (area_id);
CREATE INDEX IF NOT EXISTS trip_feedback_hike_idx ON public.trip_feedback (hike_id) WHERE hike_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS trip_feedback_area_idx ON public.trip_feedback (area_id) WHERE area_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS mushroom_picks_reply_to_idx ON public.mushroom_picks (reply_to) WHERE reply_to IS NOT NULL;
CREATE INDEX IF NOT EXISTS rating_events_referral_idx ON public.rating_events (referral_invitee_id)
  WHERE referral_invitee_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS spores_ledger_claim_idx ON public.spores_ledger (claim_id) WHERE claim_id IS NOT NULL;
