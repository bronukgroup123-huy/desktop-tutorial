-- ============================================================================
-- «Спори» за перші кроки й нові рівні + стрічка нарахувань для анімації (рішення PO 2026-12-16)
--
-- Разові нагороди (суми — PO 2026-12-16; змінюються в reward_rules без деплою):
--   first_purchase  +10  перша покупка в магазині
--   level_up        +20  кожен новий рівень (51 / 201 / 501 / 1001 балів) — раз за кожен
--   first_share     +10  перша точка, поділена з другом (друг — акаунт)
--   first_friend    +15  перший друг (обидва — акаунти; кожному свою)
--   first_hike      +15  перший похід, зарахований як безпечний (ланцюжок safe_hike уже перевірив)
--   first_area      +10  перша сформована область для аналізу
--   first_find      +10  перша підтверджена знахідка (EXIF перевірено, не видалена й не відхилена)
--   first_postcard   +5  перша надіслана листівка-запрошення (подія від застосунку, раз)
--   first_test       +5  перший пройдений тест «Навчання» (на бали, не тренування)
--  * Лише акаунти (у гостя немає профілю — ADR-001). Ланцюжок account → hold (0 хв).
--  * Одноразовість — UNIQUE (user_id, kind, ref) у reward_claims і (user_id, reason, ref) у журналі;
--    ref = 'first' (рівень — 'level_<поріг>').
--  * Без ретроспективи: «перше» — найраніша подія людини взагалі; якщо вона була до reward_rules.starts_at
--    (тобто до запуску), нагороди немає. Рівень — мить, коли сума балів (rating_events) перейшла поріг.
--  * Як і решта нарахувань — без тригерів на робочих таблицях: кандидатів знаходить
--    queue_milestone_reward_claims (cron перед process_reward_claims, і для однієї людини — зі стрічки).
--  * У «Як заробити» ці разові нагороди не показуються (PO 2026-12-16) — фільтр у v1-me.
--
-- Стрічка нарахувань (UI-032, фаза 2 — «Поки вас не було»): users.rewards_seen_id — до якого запису журналу
-- застосунок уже показав анімацію. reward_feed повертає новіші нарахування (лише плюс; без покупок і
-- скасувань), reward_feed_seen просуває позначку. Перший виклик ставить позначку на кінець журналу —
-- стара історія не програється.
-- ============================================================================

ALTER TABLE public.reward_rules DROP CONSTRAINT IF EXISTS reward_rules_kind_check;
ALTER TABLE public.reward_rules ADD CONSTRAINT reward_rules_kind_check
  CHECK (kind IN ('safe_hike', 'checklist', 'trophy', 'referral', 'download', 'certificate', 'cat_gift',
                  'first_purchase', 'level_up', 'first_share', 'first_friend', 'first_hike', 'first_area',
                  'first_find', 'first_postcard', 'first_test'));

ALTER TABLE public.spores_ledger DROP CONSTRAINT IF EXISTS spores_ledger_reason_check;
ALTER TABLE public.spores_ledger ADD CONSTRAINT spores_ledger_reason_check
  CHECK (reason IN ('safe_hike', 'checklist', 'trophy', 'referral', 'revoke', 'shop', 'download', 'certificate',
                    'cat_gift', 'first_purchase', 'level_up', 'first_share', 'first_friend', 'first_hike',
                    'first_area', 'first_find', 'first_postcard', 'first_test'));

INSERT INTO public.reward_rules (kind, amount, daily_cap, hold_minutes, params) VALUES
  ('first_purchase', 10, NULL, 0, '{}'),
  ('level_up', 20, NULL, 0, '{"thresholds": [51, 201, 501, 1001]}'),
  ('first_share', 10, NULL, 0, '{}'),
  ('first_friend', 15, NULL, 0, '{}'),
  ('first_hike', 15, NULL, 0, '{}'),
  ('first_area', 10, NULL, 0, '{}'),
  ('first_find', 10, NULL, 0, '{}'),
  ('first_postcard', 5, NULL, 0, '{}'),
  ('first_test', 5, NULL, 0, '{}')
ON CONFLICT (kind) DO NOTHING;

CREATE OR REPLACE FUNCTION public.reward_chain(p_kind TEXT)
RETURNS TEXT[]
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE
    WHEN p_kind = 'safe_hike'   THEN ARRAY['account', 'hike_closed_home', 'hike_duration', 'hike_walked', 'hike_speed', 'daily_cap', 'hold']
    WHEN p_kind = 'checklist'   THEN ARRAY['account', 'checklist_done', 'safe_hike_passed', 'daily_cap', 'hold']
    WHEN p_kind = 'trophy'      THEN ARRAY['account', 'trophy_present', 'hold', 'trophy_still_earned', 'daily_cap']
    WHEN p_kind = 'referral'    THEN ARRAY['account', 'referral_valid', 'invitee_account', 'invitee_safe_hike', 'inviter_limit', 'hold']
    WHEN p_kind IN ('download', 'certificate', 'cat_gift') THEN ARRAY['account', 'hold']
    WHEN p_kind IN ('first_purchase', 'level_up', 'first_share', 'first_friend', 'first_hike', 'first_area',
                    'first_find', 'first_postcard', 'first_test') THEN ARRAY['account', 'hold']
  END;
$$;
REVOKE ALL ON FUNCTION public.reward_chain(text) FROM PUBLIC, anon, authenticated, service_role;

-- ─── Події від застосунку (листівка надіслана) ──────────────────────────────
CREATE TABLE IF NOT EXISTS public.milestone_events (
  user_id UUID NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  kind TEXT NOT NULL CHECK (kind IN ('postcard')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, kind)
);
ALTER TABLE public.milestone_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.milestone_events FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.milestone_events FROM PUBLIC, anon, authenticated, service_role;

-- Застосунок повідомляє про подію (раз; повтор нічого не змінює). Нарахування — ланцюжком.
CREATE OR REPLACE FUNCTION public.record_milestone(p_user_id UUID, p_kind TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF p_kind IS NULL OR p_kind NOT IN ('postcard') THEN
    RAISE EXCEPTION 'invalid milestone' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM auth.users a WHERE a.id = p_user_id AND NOT coalesce(a.is_anonymous, false)) THEN
    RETURN jsonb_build_object('recorded', false);
  END IF;
  INSERT INTO public.milestone_events (user_id, kind) VALUES (p_user_id, p_kind)
  ON CONFLICT (user_id, kind) DO NOTHING;
  RETURN jsonb_build_object('recorded', true);
END;
$$;
REVOKE ALL ON FUNCTION public.record_milestone(uuid, text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.record_milestone(uuid, text) TO service_role;

-- ─── Кандидати ──────────────────────────────────────────────────────────────
-- p_user = NULL — усі (cron); інакше лише ця людина (стрічка, щоб нагорода прийшла одразу).
CREATE OR REPLACE FUNCTION public.queue_milestone_reward_claims(p_user UUID DEFAULT NULL)
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  n INT;
  total INT := 0;
BEGIN
  -- перша подія кожного виду: (людина, мить) — лише якщо найраніша подія взагалі після запуску правила
  WITH firsts (kind, user_id, at) AS (
    SELECT 'first_purchase', i.user_id, min(i.bought_at) FROM public.user_items i
    WHERE i.price > 0 AND (p_user IS NULL OR i.user_id = p_user) GROUP BY i.user_id
    UNION ALL
    SELECT 'first_share', s.owner_id, min(s.created_at) FROM public.point_shares s
    JOIN auth.users ra ON ra.id = s.recipient_id AND NOT coalesce(ra.is_anonymous, false)
    WHERE (p_user IS NULL OR s.owner_id = p_user) GROUP BY s.owner_id
    UNION ALL
    SELECT 'first_friend', f.u, min(f.at) FROM (
      SELECT x.user_a AS u, x.user_b AS other, coalesce(x.responded_at, x.updated_at) AS at FROM public.friendships x
      WHERE x.status = 'accepted'
      UNION ALL
      SELECT x.user_b, x.user_a, coalesce(x.responded_at, x.updated_at) FROM public.friendships x
      WHERE x.status = 'accepted'
    ) f
    JOIN auth.users oa ON oa.id = f.other AND NOT coalesce(oa.is_anonymous, false)
    WHERE (p_user IS NULL OR f.u = p_user) GROUP BY f.u
    UNION ALL
    SELECT 'first_hike', c.user_id, min(c.decided_at) FROM public.reward_claims c
    WHERE c.kind = 'safe_hike' AND c.status = 'awarded' AND (p_user IS NULL OR c.user_id = p_user) GROUP BY c.user_id
    UNION ALL
    SELECT 'first_area', a.user_id, min(a.created_at) FROM public.analysis_areas a
    WHERE (p_user IS NULL OR a.user_id = p_user) GROUP BY a.user_id
    UNION ALL
    SELECT 'first_find', p.user_id, min(p.created_at) FROM public.mushroom_picks p
    WHERE p.deleted_at IS NULL AND p.verification_status <> 'rejected'
      AND coalesce((p.ai_check -> 'exif' ->> 'verified')::boolean, false)
      AND (p_user IS NULL OR p.user_id = p_user)
    GROUP BY p.user_id
    UNION ALL
    SELECT 'first_postcard', e.user_id, min(e.created_at) FROM public.milestone_events e
    WHERE e.kind = 'postcard' AND (p_user IS NULL OR e.user_id = p_user) GROUP BY e.user_id
    UNION ALL
    SELECT 'first_test', q.user_id, min(q.passed_at) FROM public.quiz_results q
    WHERE (p_user IS NULL OR q.user_id = p_user) GROUP BY q.user_id
  )
  INSERT INTO public.reward_claims (user_id, kind, ref, event_at)
  SELECT f.user_id, f.kind, 'first', f.at
  FROM firsts f
  JOIN public.reward_rules r ON r.kind = f.kind AND r.enabled
  JOIN auth.users a ON a.id = f.user_id AND NOT coalesce(a.is_anonymous, false)
  WHERE f.at IS NOT NULL AND f.at >= r.starts_at
  ON CONFLICT (user_id, kind, ref) DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT; total := total + n;

  -- новий рівень: мить, коли сума балів уперше дійшла до порогу (і це сталося після запуску правила)
  WITH r AS (
    SELECT * FROM public.reward_rules WHERE kind = 'level_up' AND enabled
  ), touched AS (
    SELECT DISTINCT e.user_id FROM public.rating_events e, r
    WHERE e.created_at >= r.starts_at AND (p_user IS NULL OR e.user_id = p_user)
  ), running AS (
    SELECT e.user_id, e.created_at,
           sum(e.delta) OVER (PARTITION BY e.user_id ORDER BY e.created_at, e.id) AS total
    FROM public.rating_events e JOIN touched t ON t.user_id = e.user_id
  ), crossed AS (
    SELECT x.user_id, th.v AS threshold, min(x.created_at) AS at
    FROM running x
    CROSS JOIN r
    CROSS JOIN LATERAL jsonb_array_elements_text(coalesce(r.params -> 'thresholds', '[51, 201, 501, 1001]'::jsonb)) AS th(v)
    WHERE x.total >= th.v::int
    GROUP BY x.user_id, th.v
  )
  INSERT INTO public.reward_claims (user_id, kind, ref, event_at)
  SELECT c.user_id, 'level_up', 'level_' || c.threshold, c.at
  FROM crossed c
  CROSS JOIN r
  JOIN auth.users a ON a.id = c.user_id AND NOT coalesce(a.is_anonymous, false)
  WHERE c.at >= r.starts_at
  ON CONFLICT (user_id, kind, ref) DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT; total := total + n;
  RETURN total;
END;
$$;
REVOKE ALL ON FUNCTION public.queue_milestone_reward_claims(uuid) FROM PUBLIC, anon, authenticated, service_role;

-- ─── Стрічка нарахувань ─────────────────────────────────────────────────────
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS rewards_seen_id BIGINT;

-- Нові нарахування, яких застосунок ще не показав. Спершу — заявки людини на разові нагороди (щоб
-- нагорода за щойно зроблене прийшла одразу, без очікування cron).
-- → { ok, code?, items: [{ id, delta, reason, ref, created_at }], balance, seen }
CREATE OR REPLACE FUNCTION public.reward_feed(p_user_id UUID, p_limit INT DEFAULT 20)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_guest BOOLEAN;
  v_seen BIGINT;
  rec RECORD;
BEGIN
  SELECT coalesce(a.is_anonymous, false) INTO v_guest FROM auth.users a WHERE a.id = p_user_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'user not found' USING ERRCODE = 'P0002';
  END IF;
  IF v_guest THEN
    RETURN jsonb_build_object('ok', false, 'code', 'registration_required');
  END IF;

  -- перший раз — позначка на кінець журналу: стару історію не програємо
  SELECT u.rewards_seen_id INTO v_seen FROM public.users u WHERE u.id = p_user_id FOR UPDATE;
  IF v_seen IS NULL THEN
    v_seen := coalesce((SELECT max(e.id) FROM public.spores_ledger e WHERE e.user_id = p_user_id), 0);
    UPDATE public.users SET rewards_seen_id = v_seen WHERE id = p_user_id;
  END IF;

  PERFORM public.queue_milestone_reward_claims(p_user_id);
  FOR rec IN
    SELECT c.id FROM public.reward_claims c
    WHERE c.user_id = p_user_id AND c.status IN ('pending', 'held')
      AND c.kind IN ('first_purchase', 'level_up', 'first_share', 'first_friend', 'first_hike', 'first_area',
                     'first_find', 'first_postcard', 'first_test')
    ORDER BY c.event_at, c.id
  LOOP
    BEGIN
      PERFORM public.reward_advance(rec.id);
    EXCEPTION WHEN OTHERS THEN
      UPDATE public.reward_claims SET errors = errors + 1, last_error = left(SQLERRM, 300), updated_at = now()
      WHERE id = rec.id;
    END;
  END LOOP;

  RETURN jsonb_build_object(
    'ok', true,
    'seen', v_seen,
    'balance', (SELECT u.spores FROM public.users u WHERE u.id = p_user_id),
    'items', coalesce((
      SELECT jsonb_agg(jsonb_build_object('id', e.id, 'delta', e.delta, 'reason', e.reason, 'ref', e.ref,
                                          'created_at', e.created_at) ORDER BY e.id)
      FROM (
        SELECT * FROM public.spores_ledger x
        WHERE x.user_id = p_user_id AND x.id > v_seen AND x.delta > 0 AND x.reason NOT IN ('revoke', 'shop')
        ORDER BY x.id
        LIMIT greatest(1, least(coalesce(p_limit, 20), 50))
      ) e
    ), '[]'::jsonb)
  );
END;
$$;

-- Застосунок показав нарахування до p_upto включно. Лише вперед і не далі за власний журнал.
CREATE OR REPLACE FUNCTION public.reward_feed_seen(p_user_id UUID, p_upto BIGINT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_max BIGINT;
  v_seen BIGINT;
BEGIN
  SELECT max(e.id) INTO v_max FROM public.spores_ledger e WHERE e.user_id = p_user_id AND e.id <= coalesce(p_upto, 0);
  UPDATE public.users u SET rewards_seen_id = greatest(coalesce(u.rewards_seen_id, 0), coalesce(v_max, 0))
  WHERE u.id = p_user_id
  RETURNING u.rewards_seen_id INTO v_seen;
  RETURN jsonb_build_object('seen', v_seen);
END;
$$;

REVOKE ALL ON FUNCTION public.reward_feed(uuid, integer) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.reward_feed_seen(uuid, bigint) FROM PUBLIC, anon, authenticated, service_role;
-- Edge Function (v1-me) лише читає стрічку й ставить позначку; нарахувати в обхід ланцюжка не може.
GRANT EXECUTE ON FUNCTION public.reward_feed(uuid, integer) TO service_role;
GRANT EXECUTE ON FUNCTION public.reward_feed_seen(uuid, bigint) TO service_role;

-- cron: заявки за завантаження й перші кроки, потім звичайний обробник
DO $$
BEGIN
  PERFORM cron.unschedule('rewards-process');
EXCEPTION WHEN OTHERS THEN NULL;
END $$;
SELECT cron.schedule('rewards-process', '*/10 * * * *',
  $$ SELECT public.queue_download_reward_claims(); SELECT public.queue_milestone_reward_claims(); SELECT public.process_reward_claims(); $$);
