-- ============================================================================
-- B9.6a: ланцюжки нарахування «спор» (міграція 20261202120000)
--   кожен крок окремо (відмова з причиною = назва кроку), повні ланцюжки, витримка, добові ліміти,
--   вимикач, події до запуску, гості, скасування, повторний запуск, прострочення, збій однієї
--   заявки не зупиняє інших, доступ лише service_role.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK. now() у транзакції незмінний —
-- витримку «минаємо» зсувом eligible_at.
-- ============================================================================

BEGIN;

INSERT INTO auth.users (id, email, is_anonymous, created_at) VALUES
  ('c9000001-0000-4000-8000-0000000096a1', 'a@test.local', false, now() - INTERVAL '90 days'),
  ('c9000002-0000-4000-8000-0000000096a2', 'b@test.local', false, now() - INTERVAL '90 days'),
  ('c9000003-0000-4000-8000-0000000096a3', NULL, true, now() - INTERVAL '10 days'),
  ('c9000004-0000-4000-8000-0000000096a4', 'd@test.local', false, now() - INTERVAL '90 days'),
  ('c9000005-0000-4000-8000-0000000096a5', 'e@test.local', false, now() - INTERVAL '90 days'),
  ('c9000006-0000-4000-8000-0000000096a6', 'f@test.local', false, now() - INTERVAL '90 days'),
  ('c9000007-0000-4000-8000-0000000096a7', 'inviter@test.local', false, now() - INTERVAL '90 days'),
  ('c9000008-0000-4000-8000-0000000096a8', 'invitee@test.local', false, now() - INTERVAL '3 days'),
  ('c9000009-0000-4000-8000-0000000096a9', 'inviter2@test.local', false, now() - INTERVAL '90 days'),
  ('c900000a-0000-4000-8000-0000000096aa', 'invitee2@test.local', false, now() - INTERVAL '3 days'),
  ('c900000b-0000-4000-8000-0000000096ab', 'h@test.local', false, now() - INTERVAL '90 days');

-- події — від учорашнього полудня за Києвом (одна доба для всіх, завжди в минулому)
UPDATE public.reward_rules SET starts_at = now() - INTERVAL '30 days';

CREATE FUNCTION pg_temp.t0() RETURNS TIMESTAMPTZ LANGUAGE sql AS $$
  SELECT (((now() AT TIME ZONE 'Europe/Kyiv')::date - 1) + TIME '12:00') AT TIME ZONE 'Europe/Kyiv';
$$;

CREATE FUNCTION pg_temp.hike(p_owner UUID, p_start TIMESTAMPTZ, p_minutes INT, p_walked INT, p_points INT,
                             p_checklist BOOLEAN DEFAULT false, p_reason TEXT DEFAULT 'home', p_alert BOOLEAN DEFAULT false)
RETURNS TEXT LANGUAGE sql AS $$
  INSERT INTO public.hikes (owner_id, status, route, started_at, expected_return, closed_at, closed_reason,
                            walked_m, points_count, checklist_done, alert_sent_at)
  VALUES (p_owner, 'closed', '[{"lat":50,"lng":24}]', p_start, p_start + make_interval(mins => p_minutes),
          p_start + make_interval(mins => p_minutes), p_reason, p_walked, p_points, p_checklist,
          CASE WHEN p_alert THEN p_start + INTERVAL '10 minutes' END)
  RETURNING id::text;
$$;

CREATE FUNCTION pg_temp.claim(p_user UUID, p_kind TEXT, p_ref TEXT) RETURNS public.reward_claims LANGUAGE sql AS $$
  SELECT * FROM public.reward_claims WHERE user_id = p_user AND kind = p_kind AND ref = p_ref;
$$;

CREATE FUNCTION pg_temp.release() RETURNS VOID LANGUAGE sql AS $$
  UPDATE public.reward_claims SET eligible_at = now() - INTERVAL '1 second' WHERE status = 'held';
$$;

CREATE FUNCTION pg_temp.spores(p_user UUID) RETURNS INT LANGUAGE sql AS $$
  SELECT spores FROM public.users WHERE id = p_user;
$$;

CREATE FUNCTION pg_temp.expect(p_claim public.reward_claims, p_status TEXT, p_reason TEXT, p_label TEXT) RETURNS VOID
LANGUAGE plpgsql AS $$
BEGIN
  IF p_claim.id IS NULL OR p_claim.status IS DISTINCT FROM p_status OR p_claim.reason IS DISTINCT FROM p_reason THEN
    RAISE EXCEPTION '% failed: status=% reason=% step=% (expected % / %)',
      p_label, p_claim.status, p_claim.reason, p_claim.step, p_status, p_reason;
  END IF;
END;
$$;

DO $$
DECLARE
  a  CONSTANT UUID := 'c9000001-0000-4000-8000-0000000096a1';
  b  CONSTANT UUID := 'c9000002-0000-4000-8000-0000000096a2';
  g  CONSTANT UUID := 'c9000003-0000-4000-8000-0000000096a3';
  d  CONSTANT UUID := 'c9000004-0000-4000-8000-0000000096a4';
  t0 CONSTANT TIMESTAMPTZ := pg_temp.t0();
  h1 TEXT; h2 TEXT; hs TEXT; hl TEXT; hw TEXT; hp TEXT; hv TEXT; ha TEXT; hauto TEXT; hg TEXT; hd TEXT; hold_ TEXT;
  b1 TEXT; b2 TEXT;
  c public.reward_claims;
BEGIN
  -- 1. повний ланцюжок: безпечний похід + чек-лист — спершу витримка, потім обидва нараховано
  h1 := pg_temp.hike(a, t0 - INTERVAL '2 hours', 120, 2500, 30, true);
  PERFORM public.process_reward_claims();
  c := pg_temp.claim(a, 'safe_hike', h1);
  IF c.status IS DISTINCT FROM 'held' OR c.eligible_at < now() + INTERVAL '119 minutes' THEN RAISE EXCEPTION 'Test 1a failed: %', c; END IF;
  c := pg_temp.claim(a, 'checklist', h1);
  IF c.status IS DISTINCT FROM 'pending' OR c.step IS DISTINCT FROM 'safe_hike_passed' THEN RAISE EXCEPTION 'Test 1b failed (checklist waits): %', c; END IF;
  IF pg_temp.spores(a) IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Test 1c failed: awarded before hold'; END IF;
  PERFORM pg_temp.release();
  PERFORM public.process_reward_claims();
  PERFORM pg_temp.expect(pg_temp.claim(a, 'safe_hike', h1), 'awarded', NULL, 'Test 1d');
  PERFORM pg_temp.expect(pg_temp.claim(a, 'checklist', h1), 'awarded', NULL, 'Test 1e');
  IF pg_temp.spores(a) IS DISTINCT FROM 18 THEN RAISE EXCEPTION 'Test 1f failed: balance %', pg_temp.spores(a); END IF;

  -- 2. кожен крок безпечного походу — відмова з причиною
  hs := pg_temp.hike(b, t0 - INTERVAL '20 minutes', 20, 1500, 15, true);             -- коротко
  hl := pg_temp.hike(b, t0 - INTERVAL '17 hours', 1020, 9000, 90);                   -- довше 16 год
  hw := pg_temp.hike(b, t0, 60, 300, 20);                                             -- 300 м
  hp := pg_temp.hike(b, t0, 60, 2000, 5);                                             -- 5 точок
  hv := pg_temp.hike(b, t0, 60, 30000, 40);                                           -- 30 км/год
  ha := pg_temp.hike(b, t0, 60, 2000, 20, false, 'home', true);                       -- була тривога
  hauto := pg_temp.hike(b, t0, 60, 2000, 20, false, 'auto');                          -- закрито автоматично
  PERFORM public.process_reward_claims();
  PERFORM pg_temp.expect(pg_temp.claim(b, 'safe_hike', hs), 'rejected', 'hike_duration', 'Test 2a');
  PERFORM pg_temp.expect(pg_temp.claim(b, 'safe_hike', hl), 'rejected', 'hike_duration', 'Test 2b');
  PERFORM pg_temp.expect(pg_temp.claim(b, 'safe_hike', hw), 'rejected', 'hike_walked', 'Test 2c');
  PERFORM pg_temp.expect(pg_temp.claim(b, 'safe_hike', hp), 'rejected', 'hike_walked', 'Test 2d');
  PERFORM pg_temp.expect(pg_temp.claim(b, 'safe_hike', hv), 'rejected', 'hike_speed', 'Test 2e');
  PERFORM pg_temp.expect(pg_temp.claim(b, 'safe_hike', ha), 'rejected', 'hike_closed_home', 'Test 2f');
  PERFORM pg_temp.expect(pg_temp.claim(b, 'safe_hike', hauto), 'rejected', 'hike_closed_home', 'Test 2g');
  -- чек-лист нічого не дає, якщо похід не зараховано
  PERFORM pg_temp.expect(pg_temp.claim(b, 'checklist', hs), 'rejected', 'safe_hike_passed', 'Test 2h');
  IF pg_temp.spores(b) IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Test 2i failed: balance %', pg_temp.spores(b); END IF;

  -- 3. добовий ліміт: другий похід того самого дня — ні; раніший незавершений — чекаємо на нього
  h2 := pg_temp.hike(a, t0 + INTERVAL '1 hour', 120, 3000, 20);
  PERFORM public.process_reward_claims();
  PERFORM pg_temp.expect(pg_temp.claim(a, 'safe_hike', h2), 'rejected', 'daily_cap', 'Test 3a');
  b1 := pg_temp.hike(b, t0 - INTERVAL '2 days', 90, 3000, 20);
  b2 := pg_temp.hike(b, t0 - INTERVAL '2 days' + INTERVAL '3 hours', 90, 3000, 20);
  PERFORM public.process_reward_claims();
  c := pg_temp.claim(b, 'safe_hike', b2);
  IF (pg_temp.claim(b, 'safe_hike', b1)).status IS DISTINCT FROM 'held' OR c.status IS DISTINCT FROM 'pending' OR c.step IS DISTINCT FROM 'daily_cap' THEN
    RAISE EXCEPTION 'Test 3b failed (later waits for earlier): %', c;
  END IF;
  PERFORM pg_temp.release();
  PERFORM public.process_reward_claims();
  PERFORM pg_temp.expect(pg_temp.claim(b, 'safe_hike', b1), 'awarded', NULL, 'Test 3c');
  PERFORM pg_temp.expect(pg_temp.claim(b, 'safe_hike', b2), 'rejected', 'daily_cap', 'Test 3d');
  IF pg_temp.spores(b) IS DISTINCT FROM 15 THEN RAISE EXCEPTION 'Test 3e failed: balance %', pg_temp.spores(b); END IF;

  -- 4. гість і події до запуску — заявок немає
  hg := pg_temp.hike(g, t0, 120, 3000, 20, true);
  UPDATE public.reward_rules SET starts_at = t0 + INTERVAL '1 day' WHERE kind = 'safe_hike';
  hold_ := pg_temp.hike(d, t0, 120, 3000, 20);
  PERFORM public.process_reward_claims();
  IF EXISTS (SELECT 1 FROM public.reward_claims WHERE user_id = g) THEN RAISE EXCEPTION 'Test 4a failed: guest claim'; END IF;
  IF (pg_temp.claim(d, 'safe_hike', hold_)).id IS NOT NULL THEN RAISE EXCEPTION 'Test 4b failed: event before start'; END IF;
  UPDATE public.reward_rules SET starts_at = now() - INTERVAL '30 days' WHERE kind = 'safe_hike';

  -- 5. вимикач: вимкнено — ні нових заявок, ні нарахувань; увімкнено — продовжує
  UPDATE public.reward_rules SET enabled = false WHERE kind = 'safe_hike';
  DELETE FROM public.hikes WHERE id::text = hold_;
  hd := pg_temp.hike(d, t0 + INTERVAL '2 hours', 120, 3000, 20);
  PERFORM public.process_reward_claims();
  IF (pg_temp.claim(d, 'safe_hike', hd)).id IS NOT NULL THEN RAISE EXCEPTION 'Test 5a failed: claim while disabled'; END IF;
  UPDATE public.reward_rules SET enabled = true WHERE kind = 'safe_hike';
  PERFORM public.process_reward_claims();
  IF (pg_temp.claim(d, 'safe_hike', hd)).status IS DISTINCT FROM 'held' THEN RAISE EXCEPTION 'Test 5b failed'; END IF;
  UPDATE public.reward_rules SET enabled = false WHERE kind = 'safe_hike';
  PERFORM pg_temp.release();
  PERFORM public.process_reward_claims();
  IF (pg_temp.claim(d, 'safe_hike', hd)).status IS DISTINCT FROM 'held' OR pg_temp.spores(d) IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'Test 5c failed: awarded while disabled';
  END IF;
  UPDATE public.reward_rules SET enabled = true WHERE kind = 'safe_hike';
  PERFORM public.process_reward_claims();
  IF pg_temp.spores(d) IS DISTINCT FROM 15 THEN RAISE EXCEPTION 'Test 5d failed: balance %', pg_temp.spores(d); END IF;

  RAISE NOTICE 'OK ланцюжки: безпечний похід, чек-лист, ліміти, гість, запуск, вимикач';
END $$;

-- 6. трофеї: витримка 72 год, повторна перевірка, 2 на добу; трофей зі знахідок — знімок підстави
DO $$
DECLARE
  a CONSTANT UUID := 'c9000001-0000-4000-8000-0000000096a1';
  e CONSTANT UUID := 'c9000005-0000-4000-8000-0000000096a5';
  f CONSTANT UUID := 'c9000006-0000-4000-8000-0000000096a6';
  t0 CONSTANT TIMESTAMPTZ := pg_temp.t0();
  c public.reward_claims;
BEGIN
  INSERT INTO public.user_trophies (user_id, trophy_id, earned_at) VALUES
    (a, 'first_hike', t0 + INTERVAL '4 hours'),
    (a, 'ready_for_forest', t0 + INTERVAL '4 hours 1 minute'),   -- 1 похід із чек-листом з 10 — не заслужено
    (a, 'twin_expert', t0 + INTERVAL '4 hours 2 minutes'),
    (a, 'mycologist', t0 + INTERVAL '4 hours 3 minutes');        -- третій за добу
  INSERT INTO public.mushroom_picks (id, user_id, geom, mushroom_type, species_id, pick_type, verification_status, ai_check, created_at)
  VALUES
    ('c9e00001-0000-4000-8000-0000000096e1', e, 'SRID=4326;POINT(28.6 50.4)', 'boletus_edulis', 'boletus_edulis', 'private', 'pending', '{"exif":{"verified":true}}', t0 - INTERVAL '2 hours'),
    ('c9e00002-0000-4000-8000-0000000096e2', e, 'SRID=4326;POINT(28.7 50.4)', 'boletus_edulis', 'boletus_edulis', 'private', 'pending', '{"exif":{"verified":true}}', t0 - INTERVAL '1 hour'),
    ('c9e00003-0000-4000-8000-0000000096e3', f, 'SRID=4326;POINT(28.8 50.4)', 'boletus_edulis', 'boletus_edulis', 'private', 'pending', '{"exif":{"verified":true}}', t0 - INTERVAL '1 hour');
  INSERT INTO public.user_trophies (user_id, trophy_id, earned_at) VALUES (e, 'first_find', t0), (f, 'first_find', t0);

  PERFORM public.process_reward_claims();
  c := pg_temp.claim(a, 'trophy', 'first_hike');
  IF c.status IS DISTINCT FROM 'held' OR c.eligible_at < now() + INTERVAL '71 hours' THEN RAISE EXCEPTION 'Test 6a failed: %', c; END IF;
  IF (pg_temp.claim(e, 'trophy', 'first_find')).basis IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'Test 6b failed: basis'; END IF;

  -- за час витримки одну зі знахідок видалено
  UPDATE public.mushroom_picks SET deleted_at = now() WHERE id = 'c9e00002-0000-4000-8000-0000000096e2';
  PERFORM pg_temp.release();
  PERFORM public.process_reward_claims();
  PERFORM pg_temp.expect(pg_temp.claim(a, 'trophy', 'first_hike'), 'awarded', NULL, 'Test 6c');
  PERFORM pg_temp.expect(pg_temp.claim(a, 'trophy', 'ready_for_forest'), 'rejected', 'trophy_still_earned', 'Test 6d');
  PERFORM pg_temp.expect(pg_temp.claim(a, 'trophy', 'twin_expert'), 'awarded', NULL, 'Test 6e');
  PERFORM pg_temp.expect(pg_temp.claim(a, 'trophy', 'mycologist'), 'rejected', 'daily_cap', 'Test 6f');
  PERFORM pg_temp.expect(pg_temp.claim(e, 'trophy', 'first_find'), 'rejected', 'trophy_still_earned', 'Test 6g');
  PERFORM pg_temp.expect(pg_temp.claim(f, 'trophy', 'first_find'), 'awarded', NULL, 'Test 6h');
  IF pg_temp.spores(a) IS DISTINCT FROM 28 OR pg_temp.spores(f) IS DISTINCT FROM 5 OR pg_temp.spores(e) IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'Test 6i failed: % / % / %', pg_temp.spores(a), pg_temp.spores(f), pg_temp.spores(e);
  END IF;
  RAISE NOTICE 'OK ланцюжки: трофеї';
END $$;

-- 7. запрошення: після зарахованого безпечного походу друга, витримка 24 год, обом; ліміт запрошувача
DO $$
DECLARE
  inv  CONSTANT UUID := 'c9000007-0000-4000-8000-0000000096a7';
  v    CONSTANT UUID := 'c9000008-0000-4000-8000-0000000096a8';
  inv2 CONSTANT UUID := 'c9000009-0000-4000-8000-0000000096a9';
  v2   CONSTANT UUID := 'c900000a-0000-4000-8000-0000000096aa';
  t0 CONSTANT TIMESTAMPTZ := pg_temp.t0();
  i INT;
BEGIN
  INSERT INTO public.referrals (invitee_id, inviter_id, created_at) VALUES (v, inv, now() - INTERVAL '2 days'), (v2, inv2, now() - INTERVAL '2 days');
  FOR i IN 1..5 LOOP
    INSERT INTO public.reward_claims (user_id, kind, ref, event_at, status, amount, decided_at)
    VALUES (inv2, 'referral', 'old-' || i, now() - INTERVAL '20 days', 'awarded', 50, now() - INTERVAL '20 days');
  END LOOP;
  -- похід друга ще не зараховано — заявок на запрошення немає
  PERFORM pg_temp.hike(v, t0, 120, 3000, 20);
  PERFORM pg_temp.hike(v2, t0, 120, 3000, 20);
  PERFORM public.process_reward_claims();
  IF EXISTS (SELECT 1 FROM public.reward_claims WHERE kind = 'referral' AND ref IN (v::text, v2::text)) THEN
    RAISE EXCEPTION 'Test 7a failed: referral before invitee safe hike';
  END IF;
  PERFORM pg_temp.release();
  PERFORM public.process_reward_claims();   -- похід друга зараховано
  PERFORM public.process_reward_claims();   -- з'являються заявки на запрошення → витримка
  IF (pg_temp.claim(inv, 'referral', v::text)).status IS DISTINCT FROM 'held' OR (pg_temp.claim(v, 'referral', v::text)).status IS DISTINCT FROM 'held' THEN
    RAISE EXCEPTION 'Test 7b failed: % / %', pg_temp.claim(inv, 'referral', v::text), pg_temp.claim(v, 'referral', v::text);
  END IF;
  PERFORM pg_temp.release();
  PERFORM public.process_reward_claims();
  PERFORM pg_temp.expect(pg_temp.claim(inv, 'referral', v::text), 'awarded', NULL, 'Test 7c');
  PERFORM pg_temp.expect(pg_temp.claim(v, 'referral', v::text), 'awarded', NULL, 'Test 7d');
  PERFORM pg_temp.expect(pg_temp.claim(inv2, 'referral', v2::text), 'rejected', 'inviter_limit', 'Test 7e');
  PERFORM pg_temp.expect(pg_temp.claim(v2, 'referral', v2::text), 'awarded', NULL, 'Test 7f');
  IF pg_temp.spores(inv) IS DISTINCT FROM 50 OR pg_temp.spores(v) IS DISTINCT FROM 65 THEN
    RAISE EXCEPTION 'Test 7g failed: % / %', pg_temp.spores(inv), pg_temp.spores(v);
  END IF;
  RAISE NOTICE 'OK ланцюжки: запрошення';
END $$;

-- 8–11. скасування, повторний запуск, прострочення, збій однієї заявки
DO $$
DECLARE
  a CONSTANT UUID := 'c9000001-0000-4000-8000-0000000096a1';
  hh CONSTANT UUID := 'c900000b-0000-4000-8000-0000000096ab';
  debt CONSTANT UUID := 'c900000c-0000-4000-8000-0000000096ac';
  t0 CONSTANT TIMESTAMPTZ := pg_temp.t0();
  c public.reward_claims;
  n_ledger INT;
  h TEXT;
  r JSONB;
BEGIN
  -- 8. скасування: від'ємний запис, повтор — false
  SELECT * INTO c FROM public.reward_claims x WHERE x.user_id = a AND x.kind = 'safe_hike' AND x.status = 'awarded';
  IF public.revoke_reward_claim(c.id) IS NOT TRUE OR public.revoke_reward_claim(c.id) IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'Test 8a failed'; END IF;
  IF pg_temp.spores(a) <> 13 OR (SELECT status FROM public.reward_claims WHERE id = c.id) IS DISTINCT FROM 'revoked'
     OR NOT EXISTS (SELECT 1 FROM public.spores_ledger WHERE user_id = a AND reason = 'revoke' AND delta = -15) THEN
    RAISE EXCEPTION 'Test 8b failed: balance %', pg_temp.spores(a);
  END IF;

  -- 8c. витратив — скасування забирає лише залишок; баланс дорівнює журналу, боргу немає
  INSERT INTO auth.users (id, email) VALUES (debt, 'debt@test.local');
  INSERT INTO public.reward_claims (user_id, kind, ref, event_at, status, amount)
  VALUES (debt, 'safe_hike', 'spent', now(), 'awarded', 15), (debt, 'trophy', 'spent', now(), 'awarded', 5);
  INSERT INTO public.spores_ledger (user_id, delta, reason, ref) VALUES (debt, 15, 'safe_hike', 'spent'), (debt, 5, 'trophy', 'spent'), (debt, -12, 'shop', 'x');
  IF public.revoke_reward_claim((pg_temp.claim(debt, 'safe_hike', 'spent')).id) IS NOT TRUE
     OR public.revoke_reward_claim((pg_temp.claim(debt, 'trophy', 'spent')).id) IS NOT TRUE THEN
    RAISE EXCEPTION 'Test 8c failed: revoke refused';
  END IF;
  IF pg_temp.spores(debt) <> 0 OR (SELECT sum(delta) FROM public.spores_ledger WHERE user_id = debt) IS DISTINCT FROM 0
     OR (SELECT count(*) FROM public.spores_ledger WHERE user_id = debt AND reason = 'revoke') IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'Test 8c2 failed: balance %', pg_temp.spores(debt);
  END IF;
  -- 8d. списання понад журнал — помилка, а не прихований борг
  BEGIN
    INSERT INTO public.spores_ledger (user_id, delta, reason, ref) VALUES (debt, -1, 'shop', 'y');
    RAISE EXCEPTION 'Test 8d failed: ledger went below zero';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  -- 8e. нагорода без запису в журналі: скасування нічого не списує й не падає
  INSERT INTO auth.users (id, email) VALUES ('8e000000-0000-4000-8000-000000000001', 'empty-ledger@test.local');
  INSERT INTO public.reward_claims (user_id, kind, ref, event_at, status, amount)
  VALUES ('8e000000-0000-4000-8000-000000000001', 'checklist', 'no-ledger', now(), 'awarded', 5);
  IF public.revoke_reward_claim((SELECT id FROM public.reward_claims WHERE ref = 'no-ledger')) IS NOT TRUE THEN RAISE EXCEPTION 'Test 8e failed'; END IF;

  -- 9. повторний запуск нічого не дублює
  n_ledger := (SELECT count(*) FROM public.spores_ledger);
  PERFORM pg_temp.release();
  PERFORM public.process_reward_claims();
  PERFORM public.process_reward_claims();
  IF (SELECT count(*) FROM public.spores_ledger) IS DISTINCT FROM n_ledger OR pg_temp.spores(a) IS DISTINCT FROM 13 THEN RAISE EXCEPTION 'Test 9 failed'; END IF;

  -- 10. завислу перевірку через 7 днів закрито
  INSERT INTO public.reward_claims (user_id, kind, ref, event_at, created_at) VALUES (a, 'checklist', 'stale', now(), now() - INTERVAL '8 days');
  PERFORM public.process_reward_claims();
  PERFORM pg_temp.expect(pg_temp.claim(a, 'checklist', 'stale'), 'rejected', 'expired', 'Test 10');

  -- 11. збій у кроці однієї заявки не зупиняє обробника; заявка лишається й проходить після виправлення
  h := pg_temp.hike(hh, t0, 120, 3000, 20);
  UPDATE public.reward_rules SET params = params || '{"min_minutes": "зламано"}' WHERE kind = 'safe_hike';
  r := public.process_reward_claims();
  c := pg_temp.claim(hh, 'safe_hike', h);
  IF c.status IS DISTINCT FROM 'pending' OR c.errors IS DISTINCT FROM 1 OR c.last_error IS NULL OR (r ->> 'error')::int < 1 THEN
    RAISE EXCEPTION 'Test 11a failed: % %', c, r;
  END IF;
  UPDATE public.reward_rules SET params = params || '{"min_minutes": 30}' WHERE kind = 'safe_hike';
  PERFORM public.process_reward_claims();
  IF (pg_temp.claim(hh, 'safe_hike', h)).status IS DISTINCT FROM 'held' THEN RAISE EXCEPTION 'Test 11b failed'; END IF;

  -- 12. екран: баланс, історія, що в дорозі й не зараховано, правила
  r := public.my_spores(a);
  IF (r ->> 'balance')::int IS DISTINCT FROM 13 OR jsonb_array_length(r -> 'history') IS DISTINCT FROM 5
     OR ((r -> 'claims') @> '[{"kind":"safe_hike","status":"rejected","reason":"daily_cap"}]') IS NOT TRUE
     OR jsonb_array_length(r -> 'rules') IS DISTINCT FROM 16 OR r -> 'rules' -> 0 ->> 'kind' IS DISTINCT FROM 'safe_hike'
     OR r -> 'rules' -> 3 ->> 'kind' IS DISTINCT FROM 'referral'
     -- решта (download, certificate, cat_gift і разові «перші кроки») не мають місця в порядку my_spores — ідуть
     -- після чотирьох основних у будь-якому порядку
     OR NOT ((r -> 'rules') @> '[{"kind":"download"},{"kind":"certificate"},{"kind":"cat_gift"},
                                {"kind":"first_purchase"},{"kind":"level_up"},{"kind":"first_test"}]') THEN
    RAISE EXCEPTION 'Test 12 failed: %', r;
  END IF;
  RAISE NOTICE 'OK ланцюжки: скасування, повтор, прострочення, ізоляція збою, екран';
END $$;

-- 13. доступ: клієнт не бачить таблиць і не викликає функцій; service_role не нараховує в обхід ланцюжка
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  BEGIN PERFORM 1 FROM public.reward_claims LIMIT 1; RAISE EXCEPTION 'Test 13a failed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM 1 FROM public.spores_ledger LIMIT 1; RAISE EXCEPTION 'Test 13b failed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM 1 FROM public.reward_rules LIMIT 1; RAISE EXCEPTION 'Test 13c failed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.process_reward_claims(); RAISE EXCEPTION 'Test 13d failed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.my_spores('c9000001-0000-4000-8000-0000000096a1'); RAISE EXCEPTION 'Test 13e failed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SET LOCAL ROLE service_role;
DO $$
BEGIN
  BEGIN PERFORM public.reward_award(1); RAISE EXCEPTION 'Test 13f failed: service_role awards directly';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN INSERT INTO public.spores_ledger (user_id, delta, reason, ref) VALUES ('c9000001-0000-4000-8000-0000000096a1', 100, 'trophy', 'x');
    RAISE EXCEPTION 'Test 13g failed: service_role writes ledger';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  IF (public.my_spores('c9000001-0000-4000-8000-0000000096a1') ->> 'balance')::int IS DISTINCT FROM 13 THEN RAISE EXCEPTION 'Test 13h failed'; END IF;
  RAISE NOTICE 'OK ланцюжки: доступ';
END $$;
RESET ROLE;

ROLLBACK;
