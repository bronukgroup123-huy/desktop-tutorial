-- ============================================================================
-- B6.1: export_user_data (міграція 20261126130000) — GDPR-експорт своїх даних
--   * свої точки (і видалені), друзі, Наглядачі, походи з треком, ділянки — є;
--   * чужі точки — немає; блокування ІНШИМ користувачем — не видно;
--   * токени push і коди Telegram — не віддаються;
--   * неіснуючий користувач → NULL; викликає лише service_role.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================

BEGIN;

INSERT INTO auth.users (id, email) VALUES
  ('e1000000-0000-4000-8000-0000000061e1', 'exp1@test.local'),
  ('e2000000-0000-4000-8000-0000000061e2', 'exp2@test.local'),
  ('e3000000-0000-4000-8000-0000000061e3', 'exp3@test.local');

UPDATE public.users SET handle = 'Мама_ліс', handle_key = 'мама_ліс', name = 'Мама' WHERE id = 'e2000000-0000-4000-8000-0000000061e2';
UPDATE public.users SET handle = 'Сусід', handle_key = 'сусід', name = 'Сусід' WHERE id = 'e3000000-0000-4000-8000-0000000061e3';

INSERT INTO public.mushroom_picks (id, user_id, geom, mushroom_type, species_id, pick_type, verification_status, deleted_at, description)
VALUES
  ('e1000000-0000-4000-8000-0000000061a1', 'e1000000-0000-4000-8000-0000000061e1', 'SRID=4326;POINT(28.6 50.4)',
   'boletus_edulis', 'boletus_edulis', 'private', 'pending', NULL, 'Під дубом'),
  ('e1000000-0000-4000-8000-0000000061a2', 'e1000000-0000-4000-8000-0000000061e1', 'SRID=4326;POINT(28.7 50.5)',
   'unknown', NULL, 'private', 'pending', now(), NULL),
  ('e1000000-0000-4000-8000-0000000061a3', 'e2000000-0000-4000-8000-0000000061e2', 'SRID=4326;POINT(28.8 50.6)',
   'unknown', NULL, 'private', 'pending', NULL, 'Чужа');

-- друг (прийнято), і ще один, який заблокував користувача — цей рядок не віддається
INSERT INTO public.friendships (user_a, user_b, status, requested_by, blocked_by) VALUES
  ('e1000000-0000-4000-8000-0000000061e1', 'e2000000-0000-4000-8000-0000000061e2', 'accepted',
   'e1000000-0000-4000-8000-0000000061e1', NULL),
  ('e1000000-0000-4000-8000-0000000061e1', 'e3000000-0000-4000-8000-0000000061e3', 'blocked',
   'e1000000-0000-4000-8000-0000000061e1', 'e3000000-0000-4000-8000-0000000061e3');

INSERT INTO public.guardian_links (owner_id, guardian_id, status)
VALUES ('e1000000-0000-4000-8000-0000000061e1', 'e2000000-0000-4000-8000-0000000061e2', 'accepted');
INSERT INTO public.hikes (id, owner_id, route, started_at, expected_return)
VALUES ('e1000000-0000-4000-8000-0000000061b1', 'e1000000-0000-4000-8000-0000000061e1',
        '[{"lat":50.4,"lng":28.6,"label":"Старт"}]', '2026-11-20 08:00+00', '2026-11-20 14:00+00');
INSERT INTO public.hike_guardians (hike_id, guardian_id)
VALUES ('e1000000-0000-4000-8000-0000000061b1', 'e2000000-0000-4000-8000-0000000061e2');
INSERT INTO public.hike_points (hike_id, lat, lng, accuracy, recorded_at) VALUES
  ('e1000000-0000-4000-8000-0000000061b1', 50.41, 28.61, 8, '2026-11-20 09:00+00'),
  ('e1000000-0000-4000-8000-0000000061b1', 50.42, 28.62, 9, '2026-11-20 10:00+00');

INSERT INTO public.push_devices (token, user_id, platform)
VALUES ('secret-push-token-61', 'e1000000-0000-4000-8000-0000000061e1', 'android');
INSERT INTO public.user_push_tokens (user_id, fcm_token, platform)
VALUES ('e1000000-0000-4000-8000-0000000061e1', 'secret-fcm-token-61', 'android');

SET LOCAL ROLE service_role;

DO $$
DECLARE
  u1 CONSTANT UUID := 'e1000000-0000-4000-8000-0000000061e1';
  j JSONB;
  pick JSONB;
BEGIN
  j := public.export_user_data(u1);

  IF j->>'format_version' IS DISTINCT FROM '2' OR j->'profile'->>'id' IS DISTINCT FROM u1::TEXT THEN
    RAISE EXCEPTION 'Test 1 failed: header/profile %', j->'profile';
  END IF;

  -- свої точки — обидві (і видалена), чужої немає
  IF jsonb_array_length(j->'picks') IS DISTINCT FROM 2 THEN
    RAISE EXCEPTION 'Test 2 failed: picks %', j->'picks';
  END IF;
  IF (j->'picks' @> '[{"description":"Чужа"}]') IS DISTINCT FROM FALSE THEN
    RAISE EXCEPTION 'Test 2b failed: foreign pick exported';
  END IF;
  SELECT p INTO pick FROM jsonb_array_elements(j->'picks') p WHERE p->>'description' = 'Під дубом';
  IF abs((pick->>'lat')::float - 50.4) > 1e-9 OR abs((pick->>'lng')::float - 28.6) > 1e-9 THEN
    RAISE EXCEPTION 'Test 3 failed: coordinates %', pick;
  END IF;
  IF (j->'picks' @> '[{"species_id":null}]') IS NOT TRUE OR (SELECT count(*) FROM jsonb_array_elements(j->'picks') p
      WHERE p->>'deleted_at' IS NOT NULL) <> 1 THEN
    RAISE EXCEPTION 'Test 3b failed: deleted pick missing';
  END IF;

  -- друзі: лише прийнятий, заблокованого іншим немає
  IF jsonb_array_length(j->'friends') IS DISTINCT FROM 1 OR j->'friends'->0->>'handle' IS DISTINCT FROM 'Мама_ліс'
     OR (j->'friends'->0->>'requested_by_me')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'Test 4 failed: friends %', j->'friends';
  END IF;

  IF (j->'guardian_links' @> '[{"role":"my_guardian","handle":"Мама_ліс"}]') IS NOT TRUE THEN
    RAISE EXCEPTION 'Test 5 failed: guardian links %', j->'guardian_links';
  END IF;

  IF jsonb_array_length(j->'hikes') IS DISTINCT FROM 1 OR jsonb_array_length(j->'hikes'->0->'track') IS DISTINCT FROM 2
     OR j->'hikes'->0->'guardians' IS DISTINCT FROM '["Мама_ліс"]'::jsonb THEN
    RAISE EXCEPTION 'Test 6 failed: hikes %', j->'hikes';
  END IF;

  -- ключі доставки не віддаються, лише платформа
  IF j::TEXT LIKE '%secret-push-token-61%' OR j::TEXT LIKE '%secret-fcm-token-61%' THEN
    RAISE EXCEPTION 'Test 7 failed: push token exported';
  END IF;
  IF jsonb_array_length(j->'devices') IS DISTINCT FROM 2 THEN
    RAISE EXCEPTION 'Test 7b failed: devices %', j->'devices';
  END IF;

  -- порожні розділи — порожні масиви, не NULL
  IF j->'trophies' IS DISTINCT FROM '[]'::jsonb OR j->'analysis_areas' IS DISTINCT FROM '[]'::jsonb OR j->'reports_sent' IS DISTINCT FROM '[]'::jsonb THEN
    RAISE EXCEPTION 'Test 8 failed: empty sections %', j;
  END IF;

  IF public.export_user_data('00000000-0000-4000-8000-000000000000') IS NOT NULL THEN
    RAISE EXCEPTION 'Test 9 failed: unknown user returned data';
  END IF;
END $$;

-- доповнення (міграція 20261126170000): відгуки «Знайшли?» і підтвердження точок знахідкою
DO $$
DECLARE
  u1 CONSTANT UUID := 'e1000000-0000-4000-8000-0000000061e1';
  u2 CONSTANT UUID := 'e2000000-0000-4000-8000-0000000061e2';
  j JSONB;
BEGIN
  INSERT INTO public.trip_feedback (user_id, trip_day, source, answer, predicted_level, points)
  VALUES (u1, current_date, 'hike', 'found', NULL, 'none');
  -- u1 підтвердив чужу точку u2 своєю (видаленою — не важливо) точкою; u2 — автор
  INSERT INTO public.pick_confirmations (pick_id, confirmer_id, author_id, reply_pick_id, counted, reason)
  VALUES ('e1000000-0000-4000-8000-0000000061a3', u1, u2, 'e1000000-0000-4000-8000-0000000061a1', true, NULL);

  j := public.export_user_data(u1);
  IF jsonb_array_length(j->'trip_feedback') IS DISTINCT FROM 1 OR j->'trip_feedback'->0->>'answer' IS DISTINCT FROM 'found'
     OR (j->'feedback_trust')::numeric IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'Test 11 failed: trip_feedback %', j->'trip_feedback';
  END IF;
  IF jsonb_array_length(j->'pick_confirmations') IS DISTINCT FROM 1 OR (j->'pick_confirmations'->0->>'counted')::boolean IS NOT TRUE
     OR (j->'pick_confirmations'->0 ? 'pick_id') IS DISTINCT FROM FALSE THEN
    RAISE EXCEPTION 'Test 12 failed: pick_confirmations %', j->'pick_confirmations';
  END IF;
  IF j->'my_picks_confirmed' IS DISTINCT FROM '[]'::jsonb THEN RAISE EXCEPTION 'Test 13 failed: %', j->'my_picks_confirmed'; END IF;

  -- автор бачить лише факт і дату підтвердження своєї точки — без того, хто підтвердив
  j := public.export_user_data(u2);
  IF jsonb_array_length(j->'my_picks_confirmed') IS DISTINCT FROM 1 OR j::TEXT LIKE '%' || u1::TEXT || '%' THEN
    RAISE EXCEPTION 'Test 14 failed: %', j->'my_picks_confirmed';
  END IF;
END $$;

-- доповнення 2 (міграція 20261203120000): тести знань, точки «поділитися», запрошення, «спори», магазин
RESET ROLE;
DO $$
DECLARE
  u1 CONSTANT UUID := 'e1000000-0000-4000-8000-0000000061e1';
  u2 CONSTANT UUID := 'e2000000-0000-4000-8000-0000000061e2';
  u3 CONSTANT UUID := 'e3000000-0000-4000-8000-0000000061e3';
  j JSONB;
BEGIN
  INSERT INTO public.referral_codes (user_id, code) VALUES (u1, 'ABCDEFGH');
  INSERT INTO public.referrals (invitee_id, inviter_id, rewarded_at) VALUES (u3, u1, now());
  INSERT INTO public.point_shares (pick_id, owner_id, recipient_id) VALUES ('e1000000-0000-4000-8000-0000000061a1', u1, u2);
  INSERT INTO public.quiz_attempts (user_id, module_id, practice, question_ids, expires_at)
  VALUES (u1, 'app', true, ARRAY['q1'], now() + INTERVAL '1 hour');
  INSERT INTO public.spores_ledger (user_id, delta, reason, ref) VALUES (u1, 15, 'safe_hike', 'hike-1'), (u1, 50, 'referral', u3::text);
  INSERT INTO public.reward_claims (user_id, kind, ref, event_at, status, amount, decided_at)
  VALUES (u1, 'referral', u3::text, now(), 'awarded', 50, now());
  UPDATE public.shop_items SET enabled = true WHERE id = 'marker_red';
  INSERT INTO public.user_items (user_id, item_id, price) VALUES (u1, 'marker_red', 30);
  INSERT INTO public.user_equipped (user_id, kind, item_id) VALUES (u1, 'pick_marker', 'marker_red');

  SET LOCAL ROLE service_role;
  j := public.export_user_data(u1);
  IF (j->>'format_version')::int IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'Test 15 failed: format_version %', j->'format_version'; END IF;
  IF (j->'spores'->>'balance')::int IS DISTINCT FROM 65 OR jsonb_array_length(j->'spores'->'ledger') IS DISTINCT FROM 2
     OR ((j->'spores'->'ledger') @> '[{"reason":"safe_hike","ref":"hike-1"}]') IS NOT TRUE
     OR ((j->'spores'->'ledger') @> '[{"reason":"referral","ref":null}]') IS NOT TRUE
     OR ((j->'spores'->'claims') @> '[{"kind":"referral","ref":null,"status":"awarded"}]') IS NOT TRUE THEN
    RAISE EXCEPTION 'Test 16 failed: spores %', j->'spores';
  END IF;
  IF ((j->'spores'->'shop_items') @> '[{"item_id":"marker_red","price":30,"equipped":true}]') IS NOT TRUE THEN
    RAISE EXCEPTION 'Test 17 failed: shop %', j->'spores'->'shop_items';
  END IF;
  IF j->'referral'->>'my_code' IS DISTINCT FROM 'ABCDEFGH' OR ((j->'referral'->'invited') @> '[{"handle":"Сусід"}]') IS NOT TRUE
     OR j->'referral'->'invited_by' IS DISTINCT FROM 'null'::jsonb THEN
    RAISE EXCEPTION 'Test 18 failed: referral %', j->'referral';
  END IF;
  IF ((j->'point_shares'->'shared_by_me') @> '[{"with":"Мама_ліс"}]') IS NOT TRUE OR j->'point_shares'->'shared_with_me' IS DISTINCT FROM '[]'::jsonb THEN
    RAISE EXCEPTION 'Test 19 failed: point_shares %', j->'point_shares';
  END IF;
  IF ((j->'quiz'->'attempts') @> '[{"module_id":"app","practice":true}]') IS NOT TRUE OR jsonb_typeof(j->'forecast_views') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Test 20 failed: quiz/forecast_views %', j->'quiz';
  END IF;
  -- інші люди — лише за ніком: id запрошеного (u3) не з'являється ніде в експорті
  IF j::TEXT LIKE '%' || u3::TEXT || '%' THEN RAISE EXCEPTION 'Test 21 failed: invitee id leaked'; END IF;

  -- з іншого боку: запрошений бачить, хто запросив; одержувач — від кого точка
  IF (public.export_user_data(u3)->'referral'->'invited_by') IS NULL
     OR public.export_user_data(u3)->'referral'->'invited_by' = 'null'::jsonb THEN
    RAISE EXCEPTION 'Test 22 failed: invited_by %', public.export_user_data(u3)->'referral';
  END IF;
  IF jsonb_array_length(public.export_user_data(u2)->'point_shares'->'shared_with_me') IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'Test 23 failed: shared_with_me';
  END IF;
  RESET ROLE;
END $$;

-- клієнт напряму викликати не може (ні гість, ні акаунт)
RESET ROLE;
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  BEGIN
    PERFORM public.export_user_data('e1000000-0000-4000-8000-0000000061e1');
    RAISE EXCEPTION 'Test 10 failed: authenticated called export_user_data';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END $$;
RESET ROLE;

ROLLBACK;
