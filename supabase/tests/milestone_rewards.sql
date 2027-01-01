-- ============================================================================
-- «Спори» за перші кроки й нові рівні + стрічка нарахувань (міграція 20261217100000)
--   суми PO; кожна разова нагорода — раз; лише після запуску (без ретроспективи); лише акаунти;
--   рівень — коли сума балів перейшла поріг; стрічка: перший виклик не програє стару історію,
--   нові нарахування — одразу, позначка «показано» лише вперед; вимикач; доступ лише service_role.
-- Самодостатній тест: усе в транзакції, наприкінці ROLLBACK.
-- ============================================================================

BEGIN;

INSERT INTO auth.users (id, email, is_anonymous, created_at) VALUES
  ('d4000001-0000-4000-8000-0000000000b1', 'm1@test.local', false, now() - INTERVAL '30 days'),
  ('d4000002-0000-4000-8000-0000000000b2', NULL, true, now() - INTERVAL '3 days'),
  ('d4000003-0000-4000-8000-0000000000b3', 'm3@test.local', false, now() - INTERVAL '30 days'),
  ('d4000004-0000-4000-8000-0000000000b4', 'm4@test.local', false, now() - INTERVAL '30 days');

CREATE FUNCTION pg_temp.spores(p_user UUID) RETURNS INT LANGUAGE sql AS $$
  SELECT spores FROM public.users WHERE id = p_user;
$$;
CREATE FUNCTION pg_temp.claims(p_user UUID, p_kind TEXT) RETURNS INT LANGUAGE sql AS $$
  SELECT count(*)::int FROM public.reward_claims WHERE user_id = p_user AND kind = p_kind;
$$;
-- нарахування цього виду в стрічці
CREATE FUNCTION pg_temp.fed(p_feed JSONB, p_reason TEXT) RETURNS INT LANGUAGE sql AS $$
  SELECT coalesce(sum((i ->> 'delta')::int), 0)::int FROM jsonb_array_elements(p_feed -> 'items') i WHERE i ->> 'reason' = p_reason;
$$;

DO $$
DECLARE
  a     CONSTANT UUID := 'd4000001-0000-4000-8000-0000000000b1';
  guest CONSTANT UUID := 'd4000002-0000-4000-8000-0000000000b2';
  b     CONSTANT UUID := 'd4000003-0000-4000-8000-0000000000b3';
  c     CONSTANT UUID := 'd4000004-0000-4000-8000-0000000000b4';
  pick  CONSTANT UUID := 'd4e00001-0000-4000-8000-0000000000e1';
  launch TIMESTAMPTZ;
  item TEXT;
  item2 TEXT;
  rid INT;
  f JSONB;
  last_id BIGINT;
BEGIN
  -- 0. суми — погоджені PO 2026-12-16; усе одразу (без витримки), без добового ліміту
  IF (SELECT jsonb_object_agg(kind, amount) FROM public.reward_rules
      WHERE kind IN ('first_purchase', 'level_up', 'first_share', 'first_friend', 'first_hike', 'first_area',
                     'first_find', 'first_postcard', 'first_test') AND enabled AND hold_minutes = 0 AND daily_cap IS NULL)
     <> '{"first_purchase":10,"level_up":20,"first_share":10,"first_friend":15,"first_hike":15,"first_area":10,
          "first_find":10,"first_postcard":5,"first_test":5}'::jsonb THEN
    RAISE EXCEPTION 'Test 0 failed: default rules';
  END IF;
  SELECT starts_at INTO launch FROM public.reward_rules WHERE kind = 'first_purchase';
  SELECT id INTO item FROM public.shop_items ORDER BY id LIMIT 1;
  SELECT id INTO item2 FROM public.shop_items ORDER BY id OFFSET 1 LIMIT 1;

  -- 1. гість — стрічки немає, листівка не записується
  f := public.reward_feed(guest);
  IF (f ->> 'ok')::boolean IS DISTINCT FROM false OR f ->> 'code' IS DISTINCT FROM 'registration_required' THEN RAISE EXCEPTION 'Test 1 failed: %', f; END IF;
  IF (public.record_milestone(guest, 'postcard') ->> 'recorded')::boolean
     OR EXISTS (SELECT 1 FROM public.milestone_events WHERE user_id = guest) THEN
    RAISE EXCEPTION 'Test 1b failed';
  END IF;

  -- 2. перший виклик: стара історія (нарахування до появи стрічки) не програється
  INSERT INTO public.spores_ledger (user_id, delta, reason, ref) VALUES (a, 50, 'certificate', 'knowledge');
  f := public.reward_feed(a);
  IF (f ->> 'ok')::boolean IS NOT TRUE OR jsonb_array_length(f -> 'items') IS DISTINCT FROM 0
     OR (f ->> 'seen')::bigint <> (SELECT max(id) FROM public.spores_ledger WHERE user_id = a) THEN
    RAISE EXCEPTION 'Test 2 failed: %', f;
  END IF;

  -- 3. перша покупка → +10 одразу в стрічці; друга покупка — нічого
  INSERT INTO public.user_items (user_id, item_id, price) VALUES (a, item, 30);
  f := public.reward_feed(a);
  IF pg_temp.fed(f, 'first_purchase') IS DISTINCT FROM 10 OR (f ->> 'balance')::int IS DISTINCT FROM 60 OR pg_temp.spores(a) IS DISTINCT FROM 60 THEN
    RAISE EXCEPTION 'Test 3 failed: %', f;
  END IF;
  INSERT INTO public.user_items (user_id, item_id, price) VALUES (a, item2, 30);
  PERFORM public.reward_feed(a);
  IF pg_temp.claims(a, 'first_purchase') IS DISTINCT FROM 1 OR pg_temp.spores(a) IS DISTINCT FROM 60 THEN RAISE EXCEPTION 'Test 3b failed'; END IF;

  -- 4. показано: позначка вперед — стрічка порожня; назад і за межі свого журналу — ні
  last_id := ((f -> 'items' -> -1) ->> 'id')::bigint;
  PERFORM public.reward_feed_seen(a, last_id);
  f := public.reward_feed(a);
  IF jsonb_array_length(f -> 'items') IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Test 4 failed: %', f; END IF;
  PERFORM public.reward_feed_seen(a, 1);
  IF (SELECT rewards_seen_id FROM public.users WHERE id = a) IS DISTINCT FROM last_id THEN RAISE EXCEPTION 'Test 4b failed: back'; END IF;
  PERFORM public.reward_feed_seen(a, last_id + 1000000);
  IF (SELECT rewards_seen_id FROM public.users WHERE id = a) IS DISTINCT FROM last_id THEN RAISE EXCEPTION 'Test 4c failed: beyond'; END IF;

  -- 5. без ретроспективи: перша покупка до запуску — нагороди немає й за нові покупки
  INSERT INTO public.user_items (user_id, item_id, price, bought_at) VALUES (b, item, 30, launch - INTERVAL '1 day');
  INSERT INTO public.user_items (user_id, item_id, price) VALUES (b, item2, 30);
  PERFORM public.queue_milestone_reward_claims();
  IF pg_temp.claims(b, 'first_purchase') IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Test 5 failed'; END IF;

  -- 6. перший друг — кожному свій, через cron; дружба з гостем — ні
  INSERT INTO public.friendships (user_a, user_b, status, requested_by, responded_at)
  VALUES (least(a, c), greatest(a, c), 'accepted', a, now());
  INSERT INTO public.friendships (user_a, user_b, status, requested_by, responded_at)
  VALUES (least(b, guest), greatest(b, guest), 'accepted', b, now());
  PERFORM public.queue_milestone_reward_claims();
  PERFORM public.process_reward_claims();
  IF NOT EXISTS (SELECT 1 FROM public.spores_ledger WHERE user_id = a AND reason = 'first_friend' AND delta = 15)
     OR NOT EXISTS (SELECT 1 FROM public.spores_ledger WHERE user_id = c AND reason = 'first_friend' AND delta = 15)
     OR pg_temp.claims(b, 'first_friend') IS DISTINCT FROM 0 OR pg_temp.claims(guest, 'first_friend') IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'Test 6 failed';
  END IF;
  f := public.reward_feed(a);
  IF pg_temp.fed(f, 'first_friend') IS DISTINCT FROM 15 THEN RAISE EXCEPTION 'Test 6b failed: %', f; END IF;

  -- 7. новий рівень: сума балів перейшла 51 → +20 раз; 201 — ще +20; поріг, перейдений до запуску, — ні
  INSERT INTO public.rating_events (user_id, delta, reason) VALUES (a, 30, 'quiz_module'), (a, 25, 'quiz_module');
  f := public.reward_feed(a);
  IF pg_temp.fed(f, 'level_up') IS DISTINCT FROM 20
     OR NOT EXISTS (SELECT 1 FROM public.reward_claims WHERE user_id = a AND kind = 'level_up' AND ref = 'level_51' AND status = 'awarded') THEN
    RAISE EXCEPTION 'Test 7 failed: %', f;
  END IF;
  INSERT INTO public.rating_events (user_id, delta, reason) VALUES (a, 10, 'quiz_module');
  PERFORM public.reward_feed(a);
  IF pg_temp.claims(a, 'level_up') IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Test 7b failed: twice'; END IF;
  INSERT INTO public.rating_events (user_id, delta, reason) VALUES (a, 150, 'quiz_module');
  PERFORM public.reward_feed(a);
  IF pg_temp.claims(a, 'level_up') IS DISTINCT FROM 2
     OR NOT EXISTS (SELECT 1 FROM public.reward_claims WHERE user_id = a AND ref = 'level_201') THEN
    RAISE EXCEPTION 'Test 7c failed';
  END IF;
  INSERT INTO public.rating_events (user_id, delta, reason, created_at) VALUES (b, 60, 'quiz_module', launch - INTERVAL '1 day');
  INSERT INTO public.rating_events (user_id, delta, reason) VALUES (b, 5, 'quiz_module');
  PERFORM public.queue_milestone_reward_claims();
  IF pg_temp.claims(b, 'level_up') IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Test 7d failed: retro level'; END IF;

  -- 8. листівка: подія від застосунку (повтор — та сама) → +5 раз
  PERFORM public.record_milestone(a, 'postcard');
  PERFORM public.record_milestone(a, 'postcard');
  f := public.reward_feed(a);
  IF (SELECT count(*) FROM public.milestone_events WHERE user_id = a) IS DISTINCT FROM 1 OR pg_temp.fed(f, 'first_postcard') <> 5 THEN
    RAISE EXCEPTION 'Test 8 failed: %', f;
  END IF;
  BEGIN
    PERFORM public.record_milestone(a, 'спам');
    RAISE EXCEPTION 'Test 8b failed: unknown milestone accepted';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;

  -- 9. тест, область, знахідка, точка другові, похід — кожне по разу
  INSERT INTO public.quiz_results (user_id, module_id, best_percent, points_awarded)
  SELECT a, m.id, 90, 10 FROM public.quiz_modules m ORDER BY m.id LIMIT 1;
  SELECT r.id INTO rid FROM public.regions r ORDER BY r.id LIMIT 1;
  INSERT INTO public.analysis_areas (user_id, slot, center, size_km, region_id)
  VALUES (a, 1, 'SRID=4326;POINT(30.5 50.4)', 5, rid);
  INSERT INTO public.mushroom_picks (id, user_id, geom, mushroom_type, species_id, pick_type, verification_status, ai_check)
  VALUES (pick, a, 'SRID=4326;POINT(28.6 50.4)', 'boletus_edulis', 'boletus_edulis', 'private', 'pending', '{"exif":{"verified":true}}');
  INSERT INTO public.point_shares (pick_id, owner_id, recipient_id) VALUES (pick, a, c);
  INSERT INTO public.reward_claims (user_id, kind, ref, event_at, status, amount, decided_at)
  VALUES (a, 'safe_hike', 'd4f00001-0000-4000-8000-0000000000f1', now(), 'awarded', 15, now());
  f := public.reward_feed(a);
  IF pg_temp.fed(f, 'first_test') IS DISTINCT FROM 5 OR pg_temp.fed(f, 'first_area') IS DISTINCT FROM 10 OR pg_temp.fed(f, 'first_find') IS DISTINCT FROM 10
     OR pg_temp.fed(f, 'first_share') IS DISTINCT FROM 10 OR pg_temp.fed(f, 'first_hike') IS DISTINCT FROM 15 THEN
    RAISE EXCEPTION 'Test 9 failed: %', f;
  END IF;
  -- у стрічці — лише нарахування (не покупки й не скасування), по порядку
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(f -> 'items') i WHERE (i ->> 'delta')::int <= 0 OR i ->> 'reason' IN ('shop', 'revoke')) THEN
    RAISE EXCEPTION 'Test 9b failed: %', f;
  END IF;
  PERFORM public.reward_feed(a);
  IF (SELECT count(*) FROM public.reward_claims WHERE user_id = a AND ref = 'first') IS DISTINCT FROM 8 THEN
    RAISE EXCEPTION 'Test 9c failed: % first claims', (SELECT count(*) FROM public.reward_claims WHERE user_id = a AND ref = 'first');
  END IF;

  -- 10. вимикач: заявки не створюються
  UPDATE public.reward_rules SET enabled = false WHERE kind = 'first_area';
  INSERT INTO public.analysis_areas (user_id, slot, center, size_km, region_id)
  VALUES (c, 1, 'SRID=4326;POINT(30.5 50.4)', 5, rid);
  PERFORM public.reward_feed(c);
  IF pg_temp.claims(c, 'first_area') IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Test 10 failed'; END IF;
  UPDATE public.reward_rules SET enabled = true WHERE kind = 'first_area';

  RAISE NOTICE 'OK перші кроки й рівні: суми, раз, без ретроспективи, лише акаунти, стрічка й позначка, вимикач';
END $$;

-- 11. доступ: клієнт не викликає жодної з функцій; service_role не створює заявок напряму
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  BEGIN PERFORM public.reward_feed('d4000001-0000-4000-8000-0000000000b1'); RAISE EXCEPTION 'Test 11a failed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.reward_feed_seen('d4000001-0000-4000-8000-0000000000b1', 1); RAISE EXCEPTION 'Test 11b failed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.record_milestone('d4000001-0000-4000-8000-0000000000b1', 'postcard'); RAISE EXCEPTION 'Test 11c failed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM 1 FROM public.milestone_events LIMIT 1; RAISE EXCEPTION 'Test 11d failed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SET LOCAL ROLE service_role;
DO $$
BEGIN
  BEGIN PERFORM public.queue_milestone_reward_claims(); RAISE EXCEPTION 'Test 11e failed: service_role queues directly';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM public.reward_feed('d4000003-0000-4000-8000-0000000000b3');
  PERFORM public.record_milestone('d4000003-0000-4000-8000-0000000000b3', 'postcard');
END $$;
RESET ROLE;

ROLLBACK;
