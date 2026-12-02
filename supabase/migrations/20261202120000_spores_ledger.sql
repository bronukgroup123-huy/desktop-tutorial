-- ============================================================================
-- B9.6a: «спори» — ланцюжки нарахувань (ADR-021 §21.6.1; рішення PO 2026-12-02)
--
-- Принцип: нарахування — кінець ланцюжка. Подія → заявка → кроки перевірки по черзі →
-- витримка → нарахування. До наступного кроку — лише коли попередній пройдено.
--
--  * На робочих таблицях (походи, трофеї, запрошення) немає жодного тригера: основна дія людини
--    ніколи не залежить від нарахувань. Кандидатів знаходить cron `process_reward_claims` (щодесять хв).
--  * reward_claims — заявка на (людина, вид, подія): один раз; статус pending → held → awarded,
--    або rejected (причина = назва кроку, що не пройшов) / revoked.
--  * reward_step(step, claim) — один крок: 'pass' | 'wait' | 'fail'. Порядок — reward_chain(kind).
--  * Витримка (крок 'hold') — заявка «нараховується…»; кроки після неї — повторна перевірка.
--  * Нарахування — окрема підтранзакція на кожну заявку: блокування користувача, повторна перевірка
--    добового ліміту, запис у журнал (повтор неможливий), статус awarded. Збій однієї заявки не
--    зупиняє інших.
--  * reward_rules — сума, добовий ліміт, витримка, пороги й вимикач кожного виду (без деплою).
--    Нараховуються лише події після запуску (starts_at) — без ретроспективи.
--  * revoke_reward_claim — скасування: від'ємний запис у журналі, журнал не переписується.
--  * «Спори» не змінюють рейтинг/рівень і не передаються між людьми. Гостям — нічого.
--
-- Ланцюжки (пороги — рішення PO 2026-12-02, змінюються в reward_rules):
--   safe_hike +15: акаунт → «Я вдома» без тривоги/SOS → 30 хв…16 год → ≥ 1 км і ≥ 10 точок GPS →
--                  ≤ 7 км/год → 1/добу → витримка 2 год
--   checklist  +3: акаунт → чек-лист пройдено → той самий похід зараховано як безпечний → 1/добу
--   trophy     +5: акаунт → трофей є → витримка 72 год → трофей досі заслужений → 2/добу
--   referral  +50: акаунт → запрошення дійсне → друг з акаунтом → у друга зараховано безпечний
--                  похід → у запрошувача < 5 бонусів → витримка 24 год (обом, кожному своя заявка)
-- ============================================================================

ALTER TABLE public.users ADD COLUMN IF NOT EXISTS spores INT NOT NULL DEFAULT 0 CHECK (spores >= 0);

-- ─── Правила ────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.reward_rules (
  kind TEXT PRIMARY KEY CHECK (kind IN ('safe_hike', 'checklist', 'trophy', 'referral')),
  enabled BOOLEAN NOT NULL DEFAULT true,
  amount INT NOT NULL CHECK (amount BETWEEN 1 AND 1000),
  daily_cap INT CHECK (daily_cap IS NULL OR daily_cap >= 1),
  hold_minutes INT NOT NULL DEFAULT 0 CHECK (hold_minutes BETWEEN 0 AND 43200),
  params JSONB NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(params) = 'object'),
  -- нараховуються лише події після цієї миті
  starts_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
INSERT INTO public.reward_rules (kind, amount, daily_cap, hold_minutes, params) VALUES
  ('safe_hike', 15, 1, 120,
   '{"min_minutes": 30, "max_minutes": 960, "min_walked_m": 1000, "min_points": 10, "max_speed_kmh": 7}'),
  ('checklist', 3, 1, 0, '{}'),
  ('trophy', 5, 2, 4320, '{}'),
  ('referral', 50, NULL, 1440, '{"inviter_limit": 5, "redeem_days": 14}')
ON CONFLICT (kind) DO NOTHING;

-- ─── Заявки ─────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.reward_claims (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  kind TEXT NOT NULL REFERENCES public.reward_rules (kind),
  -- подія: id походу / трофею / запрошеного
  ref TEXT NOT NULL CHECK (length(ref) BETWEEN 1 AND 80),
  -- коли сталася подія (для добового ліміту — доба за Києвом)
  event_at TIMESTAMPTZ NOT NULL,
  -- знімок підстави (трофей зі знахідок: скільки чинних знахідок було на мить отримання)
  basis INT,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'held', 'awarded', 'rejected', 'revoked')),
  -- останній крок, до якого дійшла заявка; для rejected — крок, що не пройшов
  step TEXT,
  reason TEXT,
  eligible_at TIMESTAMPTZ,
  amount INT,
  errors INT NOT NULL DEFAULT 0,
  last_error TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  decided_at TIMESTAMPTZ,
  CONSTRAINT reward_claims_event_uniq UNIQUE (user_id, kind, ref),
  CONSTRAINT reward_claims_awarded_amount CHECK (status NOT IN ('awarded', 'revoked') OR amount IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS reward_claims_open_idx ON public.reward_claims (event_at, id) WHERE status IN ('pending', 'held');
CREATE INDEX IF NOT EXISTS reward_claims_user_kind_idx ON public.reward_claims (user_id, kind, event_at);

-- ─── Журнал ─────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.spores_ledger (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  delta INT NOT NULL CHECK (delta BETWEEN -10000 AND 10000 AND delta <> 0),
  reason TEXT NOT NULL CHECK (reason IN ('safe_hike', 'checklist', 'trophy', 'referral', 'revoke')),
  ref TEXT NOT NULL CHECK (length(ref) BETWEEN 1 AND 80),
  claim_id BIGINT REFERENCES public.reward_claims (id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS spores_ledger_event_uniq ON public.spores_ledger (user_id, reason, ref);
CREATE INDEX IF NOT EXISTS spores_ledger_user_time_idx ON public.spores_ledger (user_id, created_at DESC);

DO $$
DECLARE t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['reward_rules', 'reward_claims', 'spores_ledger'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM PUBLIC, anon, authenticated, service_role', t);
  END LOOP;
END $$;
GRANT SELECT, UPDATE ON public.reward_rules TO service_role;
GRANT SELECT ON public.reward_claims, public.spores_ledger TO service_role;

-- users.spores = сума журналу, не нижче 0 (блокування — проти втрати оновлення, SEC-007)
CREATE OR REPLACE FUNCTION public.spores_ledger_apply()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.users u WHERE u.id = NEW.user_id FOR UPDATE;
  UPDATE public.users u
  SET spores = greatest(0, (SELECT coalesce(sum(e.delta), 0) FROM public.spores_ledger e WHERE e.user_id = NEW.user_id))
  WHERE u.id = NEW.user_id;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS spores_ledger_apply ON public.spores_ledger;
CREATE TRIGGER spores_ledger_apply AFTER INSERT ON public.spores_ledger
  FOR EACH ROW EXECUTE FUNCTION public.spores_ledger_apply();
REVOKE ALL ON FUNCTION public.spores_ledger_apply() FROM PUBLIC, anon, authenticated, service_role;

-- ─── Ланцюжки ───────────────────────────────────────────────────────────────

CREATE OR REPLACE FUNCTION public.reward_chain(p_kind TEXT)
RETURNS TEXT[]
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE p_kind
    WHEN 'safe_hike' THEN ARRAY['account', 'hike_closed_home', 'hike_duration', 'hike_walked', 'hike_speed', 'daily_cap', 'hold']
    WHEN 'checklist' THEN ARRAY['account', 'checklist_done', 'safe_hike_passed', 'daily_cap', 'hold']
    WHEN 'trophy'    THEN ARRAY['account', 'trophy_present', 'hold', 'trophy_still_earned', 'daily_cap']
    WHEN 'referral'  THEN ARRAY['account', 'referral_valid', 'invitee_account', 'invitee_safe_hike', 'inviter_limit', 'hold']
  END;
$$;

-- Трофей → показник і поріг (те саме, що TROPHIES у trophy-catalog.ts; звіряє Deno-тест).
-- Показники з trophy_stats перевіряються заново; показники зі знахідок — знімком basis.
CREATE OR REPLACE FUNCTION public.trophy_reward_spec(p_trophy TEXT, OUT metric TEXT, OUT target INT)
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT v.m, v.t FROM (VALUES
    ('first_find', 'finds', 1), ('basket', 'finds', 10), ('full_basket', 'finds', 50),
    ('collection_5', 'species_season', 5), ('collection_10', 'species_season', 10), ('season_forager', 'species_season', 20),
    ('king_of_forest', 'porcini', 10), ('chanterelle_trail', 'chanterelle', 10), ('rare_guardian', 'red_book_private', 1),
    ('first_hike', 'hikes_safe', 1), ('wanderer', 'hikes_safe', 10), ('forest_veteran', 'hikes_safe', 50),
    ('ready_for_forest', 'hikes_checklist', 10), ('home_on_time', 'hikes_on_time', 10), ('own_footsteps', 'hikes_home_nav', 5),
    ('under_watch', 'has_guardian', 1), ('loyal_guardian', 'guarded_hikes', 5), ('mushroom_company', 'friends', 5),
    ('invited_friend', NULL, 1), ('twin_expert', NULL, 1), ('mycologist', NULL, 1),
    ('recognizer', 'ai_match', 10), ('spring_morels', 'morels_spring', 1), ('winter_honey', 'winter_honey', 1)
  ) AS v(id, m, t)
  WHERE v.id = p_trophy;
$$;

-- Чинні знахідки (як у trophy_finds), створені не пізніше p_until.
CREATE OR REPLACE FUNCTION public.reward_valid_finds(p_user UUID, p_until TIMESTAMPTZ)
RETURNS INT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT count(*)::int FROM public.mushroom_picks p
  WHERE p.user_id = p_user AND p.created_at <= p_until
    AND p.deleted_at IS NULL
    AND p.verification_status <> 'rejected'
    AND COALESCE((p.ai_check -> 'exif' ->> 'verified')::boolean, false);
$$;

-- Один крок ланцюжка: 'pass' | 'wait' | 'fail'. Крок 'hold' обробляє process_reward_claims.
CREATE OR REPLACE FUNCTION public.reward_step(p_step TEXT, c public.reward_claims)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r public.reward_rules;
  h public.hikes;
  minutes NUMERIC;
  n_awarded INT;
  n_inflight INT;
  v_metric TEXT;
  v_target INT;
  rf public.referrals;
  v_invitee_created TIMESTAMPTZ;
BEGIN
  SELECT * INTO r FROM public.reward_rules WHERE kind = c.kind;
  IF c.kind IN ('safe_hike', 'checklist') THEN
    SELECT * INTO h FROM public.hikes WHERE id::text = c.ref AND owner_id = c.user_id;
    IF NOT FOUND THEN RETURN 'fail'; END IF;
    minutes := extract(epoch FROM (h.closed_at - h.started_at)) / 60;
  END IF;

  CASE p_step
  WHEN 'account' THEN
    RETURN CASE WHEN EXISTS (SELECT 1 FROM auth.users a WHERE a.id = c.user_id AND NOT coalesce(a.is_anonymous, false))
                THEN 'pass' ELSE 'fail' END;

  WHEN 'hike_closed_home' THEN
    RETURN CASE WHEN h.status = 'closed' AND h.closed_reason = 'home' AND h.alert_sent_at IS NULL AND h.sos_at IS NULL
                THEN 'pass' ELSE 'fail' END;

  WHEN 'hike_duration' THEN
    RETURN CASE WHEN minutes BETWEEN (r.params ->> 'min_minutes')::numeric AND (r.params ->> 'max_minutes')::numeric
                THEN 'pass' ELSE 'fail' END;

  WHEN 'hike_walked' THEN
    RETURN CASE WHEN coalesce(h.walked_m, 0) >= (r.params ->> 'min_walked_m')::int
                 AND coalesce(h.points_count, 0) >= (r.params ->> 'min_points')::int
                THEN 'pass' ELSE 'fail' END;

  WHEN 'hike_speed' THEN
    RETURN CASE WHEN minutes > 0 AND (coalesce(h.walked_m, 0) / 1000.0) / (minutes / 60) <= (r.params ->> 'max_speed_kmh')::numeric
                THEN 'pass' ELSE 'fail' END;

  WHEN 'checklist_done' THEN
    RETURN CASE WHEN h.checklist_done THEN 'pass' ELSE 'fail' END;

  WHEN 'safe_hike_passed' THEN
    RETURN coalesce((
      SELECT CASE s.status WHEN 'awarded' THEN 'pass' WHEN 'pending' THEN 'wait' WHEN 'held' THEN 'wait' ELSE 'fail' END
      FROM public.reward_claims s WHERE s.user_id = c.user_id AND s.kind = 'safe_hike' AND s.ref = c.ref
    ), 'wait');

  WHEN 'daily_cap' THEN
    IF r.daily_cap IS NULL THEN RETURN 'pass'; END IF;
    -- раніші події того самого дня мають перевагу; ще не вирішені — чекаємо на них
    SELECT count(*) FILTER (WHERE o.status = 'awarded'),
           count(*) FILTER (WHERE o.status IN ('pending', 'held') AND (o.event_at, o.id) < (c.event_at, c.id))
      INTO n_awarded, n_inflight
    FROM public.reward_claims o
    WHERE o.user_id = c.user_id AND o.kind = c.kind AND o.id <> c.id
      AND (o.event_at AT TIME ZONE 'Europe/Kyiv')::date = (c.event_at AT TIME ZONE 'Europe/Kyiv')::date;
    IF n_awarded >= r.daily_cap THEN RETURN 'fail'; END IF;
    IF n_awarded + n_inflight >= r.daily_cap THEN RETURN 'wait'; END IF;
    RETURN 'pass';

  WHEN 'trophy_present' THEN
    RETURN CASE WHEN EXISTS (SELECT 1 FROM public.user_trophies t WHERE t.user_id = c.user_id AND t.trophy_id = c.ref)
                THEN 'pass' ELSE 'fail' END;

  WHEN 'trophy_still_earned' THEN
    IF NOT EXISTS (SELECT 1 FROM public.user_trophies t WHERE t.user_id = c.user_id AND t.trophy_id = c.ref) THEN
      RETURN 'fail';
    END IF;
    SELECT s.metric, s.target INTO v_metric, v_target FROM public.trophy_reward_spec(c.ref) s;
    IF v_target IS NULL THEN RETURN 'fail'; END IF;  -- невідомий трофей
    IF v_metric IS NULL THEN RETURN 'pass'; END IF;  -- тести знань, запрошення — видає сервер
    IF v_metric IN ('hikes_safe', 'hikes_checklist', 'hikes_on_time', 'hikes_home_nav', 'has_guardian', 'guarded_hikes', 'friends') THEN
      RETURN CASE WHEN coalesce((public.trophy_stats(c.user_id) ->> v_metric)::int, 0) >= v_target THEN 'pass' ELSE 'fail' END;
    END IF;
    -- зі знахідок: жодна знахідка, чинна на мить отримання, не видалена й не відхилена
    RETURN CASE WHEN c.basis IS NOT NULL AND c.basis >= 1
                 AND public.reward_valid_finds(c.user_id, c.event_at) >= c.basis
                THEN 'pass' ELSE 'fail' END;

  WHEN 'referral_valid' THEN
    SELECT * INTO rf FROM public.referrals WHERE invitee_id::text = c.ref;
    IF NOT FOUND OR c.user_id NOT IN (rf.inviter_id, rf.invitee_id) THEN RETURN 'fail'; END IF;
    SELECT a.created_at INTO v_invitee_created FROM auth.users a WHERE a.id = rf.invitee_id;
    RETURN CASE WHEN v_invitee_created IS NOT NULL
                 AND rf.created_at <= v_invitee_created + make_interval(days => (r.params ->> 'redeem_days')::int)
                 AND NOT public.is_blocked_between(rf.inviter_id, rf.invitee_id)
                THEN 'pass' ELSE 'fail' END;

  WHEN 'invitee_account' THEN
    RETURN CASE WHEN EXISTS (SELECT 1 FROM auth.users a WHERE a.id::text = c.ref AND NOT coalesce(a.is_anonymous, false))
                THEN 'pass' ELSE 'fail' END;

  WHEN 'invitee_safe_hike' THEN
    RETURN CASE WHEN EXISTS (SELECT 1 FROM public.reward_claims s
                             WHERE s.user_id::text = c.ref AND s.kind = 'safe_hike' AND s.status = 'awarded')
                THEN 'pass' ELSE 'fail' END;

  WHEN 'inviter_limit' THEN
    IF c.user_id::text = c.ref THEN RETURN 'pass'; END IF;  -- запрошений отримує завжди
    RETURN CASE WHEN (SELECT count(*) FROM public.reward_claims o
                      WHERE o.user_id = c.user_id AND o.kind = 'referral' AND o.status = 'awarded' AND o.id <> c.id)
                     < (r.params ->> 'inviter_limit')::int
                THEN 'pass' ELSE 'fail' END;

  ELSE
    RETURN 'fail';  -- невідомий крок — нічого не нараховуємо
  END CASE;
END;
$$;

-- Нарахування — останній крок: блокування користувача, повторна перевірка ліміту, журнал.
CREATE OR REPLACE FUNCTION public.reward_award(p_claim_id BIGINT)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  c public.reward_claims;
  r public.reward_rules;
BEGIN
  SELECT * INTO c FROM public.reward_claims WHERE id = p_claim_id FOR UPDATE;
  IF NOT FOUND OR c.status NOT IN ('pending', 'held') THEN RETURN 'skip'; END IF;
  SELECT * INTO r FROM public.reward_rules WHERE kind = c.kind;
  PERFORM 1 FROM public.users u WHERE u.id = c.user_id FOR UPDATE;
  IF NOT FOUND THEN RETURN 'skip'; END IF;
  IF r.daily_cap IS NOT NULL AND (
    SELECT count(*) FROM public.reward_claims o
    WHERE o.user_id = c.user_id AND o.kind = c.kind AND o.status = 'awarded'
      AND (o.event_at AT TIME ZONE 'Europe/Kyiv')::date = (c.event_at AT TIME ZONE 'Europe/Kyiv')::date
  ) >= r.daily_cap THEN
    UPDATE public.reward_claims SET status = 'rejected', step = 'daily_cap', reason = 'daily_cap',
      decided_at = now(), updated_at = now() WHERE id = c.id;
    RETURN 'rejected';
  END IF;
  INSERT INTO public.spores_ledger (user_id, delta, reason, ref, claim_id)
  VALUES (c.user_id, r.amount, c.kind, c.ref, c.id)
  ON CONFLICT (user_id, reason, ref) DO NOTHING;
  UPDATE public.reward_claims SET status = 'awarded', step = 'award', amount = r.amount,
    decided_at = now(), updated_at = now() WHERE id = c.id;
  RETURN 'awarded';
END;
$$;

-- Пройти ланцюжок однієї заявки.
CREATE OR REPLACE FUNCTION public.reward_advance(p_claim_id BIGINT)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  c public.reward_claims;
  r public.reward_rules;
  s TEXT;
  v TEXT;
BEGIN
  SELECT * INTO c FROM public.reward_claims WHERE id = p_claim_id FOR UPDATE SKIP LOCKED;
  IF NOT FOUND OR c.status NOT IN ('pending', 'held') THEN RETURN 'skip'; END IF;
  SELECT * INTO r FROM public.reward_rules WHERE kind = c.kind;
  IF NOT r.enabled THEN RETURN 'disabled'; END IF;

  -- завислі перевірки не висять вічно
  IF c.status = 'pending' AND c.created_at < now() - INTERVAL '7 days' THEN
    UPDATE public.reward_claims SET status = 'rejected', reason = 'expired', decided_at = now(), updated_at = now()
    WHERE id = c.id;
    RETURN 'rejected';
  END IF;

  FOREACH s IN ARRAY public.reward_chain(c.kind) LOOP
    IF s = 'hold' THEN
      IF c.eligible_at IS NULL THEN
        c.eligible_at := now() + make_interval(mins => r.hold_minutes);
      END IF;
      IF now() < c.eligible_at THEN
        UPDATE public.reward_claims SET status = 'held', step = 'hold', eligible_at = c.eligible_at, updated_at = now()
        WHERE id = c.id;
        RETURN 'held';
      END IF;
      UPDATE public.reward_claims SET eligible_at = c.eligible_at WHERE id = c.id;
      CONTINUE;
    END IF;
    v := public.reward_step(s, c);
    IF v = 'fail' THEN
      UPDATE public.reward_claims SET status = 'rejected', step = s, reason = s, decided_at = now(), updated_at = now()
      WHERE id = c.id;
      RETURN 'rejected';
    ELSIF v <> 'pass' THEN
      UPDATE public.reward_claims SET step = s, updated_at = now() WHERE id = c.id;
      RETURN 'wait';
    END IF;
  END LOOP;
  RETURN public.reward_award(c.id);
END;
$$;

-- Знайти нові події (лише після starts_at, лише акаунти) і просунути відкриті заявки.
CREATE OR REPLACE FUNCTION public.process_reward_claims()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  rec RECORD;
  v TEXT;
  n_new INT := 0;
  n INT;
  stats JSONB := '{}'::jsonb;
BEGIN
  -- один обробник за раз
  IF NOT pg_try_advisory_xact_lock(hashtext('process_reward_claims')) THEN
    RETURN jsonb_build_object('skipped', true);
  END IF;

  -- 1) кандидати
  INSERT INTO public.reward_claims (user_id, kind, ref, event_at)
  SELECT h.owner_id, 'safe_hike', h.id::text, h.closed_at
  FROM public.hikes h
  JOIN public.reward_rules r ON r.kind = 'safe_hike' AND r.enabled
  JOIN auth.users a ON a.id = h.owner_id AND NOT coalesce(a.is_anonymous, false)
  WHERE h.status = 'closed' AND h.closed_at >= r.starts_at AND h.closed_at > now() - INTERVAL '7 days'
  ON CONFLICT (user_id, kind, ref) DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT; n_new := n_new + n;

  INSERT INTO public.reward_claims (user_id, kind, ref, event_at)
  SELECT h.owner_id, 'checklist', h.id::text, h.closed_at
  FROM public.hikes h
  JOIN public.reward_rules r ON r.kind = 'checklist' AND r.enabled
  JOIN auth.users a ON a.id = h.owner_id AND NOT coalesce(a.is_anonymous, false)
  WHERE h.status = 'closed' AND h.checklist_done AND h.closed_at >= r.starts_at AND h.closed_at > now() - INTERVAL '7 days'
  ON CONFLICT (user_id, kind, ref) DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT; n_new := n_new + n;

  INSERT INTO public.reward_claims (user_id, kind, ref, event_at, basis)
  SELECT t.user_id, 'trophy', t.trophy_id, t.earned_at, public.reward_valid_finds(t.user_id, t.earned_at)
  FROM public.user_trophies t
  JOIN public.reward_rules r ON r.kind = 'trophy' AND r.enabled
  JOIN auth.users a ON a.id = t.user_id AND NOT coalesce(a.is_anonymous, false)
  WHERE t.earned_at >= r.starts_at AND t.earned_at > now() - INTERVAL '7 days'
  ON CONFLICT (user_id, kind, ref) DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT; n_new := n_new + n;

  -- запрошення: щойно в запрошеного зараховано перший безпечний похід — по заявці обом
  INSERT INTO public.reward_claims (user_id, kind, ref, event_at)
  SELECT u.user_id, 'referral', rf.invitee_id::text, s.first_at
  FROM public.referrals rf
  JOIN public.reward_rules r ON r.kind = 'referral' AND r.enabled
  JOIN LATERAL (
    SELECT min(sc.decided_at) AS first_at FROM public.reward_claims sc
    WHERE sc.user_id = rf.invitee_id AND sc.kind = 'safe_hike' AND sc.status = 'awarded'
  ) s ON s.first_at IS NOT NULL AND s.first_at >= r.starts_at
  CROSS JOIN LATERAL (VALUES (rf.inviter_id), (rf.invitee_id)) AS u(user_id)
  ON CONFLICT (user_id, kind, ref) DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT; n_new := n_new + n;

  -- 2) кроки; кожна заявка — своя підтранзакція
  FOR rec IN
    SELECT c.id FROM public.reward_claims c
    WHERE c.status IN ('pending', 'held') AND (c.eligible_at IS NULL OR c.eligible_at <= now() OR c.status = 'pending')
    ORDER BY c.event_at, c.id
    LIMIT 1000
  LOOP
    BEGIN
      v := public.reward_advance(rec.id);
    EXCEPTION WHEN OTHERS THEN
      v := 'error';
      UPDATE public.reward_claims SET errors = errors + 1, last_error = left(SQLERRM, 300), updated_at = now()
      WHERE id = rec.id;
    END;
    stats := jsonb_set(stats, ARRAY[v], to_jsonb(coalesce((stats ->> v)::int, 0) + 1));
  END LOOP;
  RETURN stats || jsonb_build_object('new', n_new);
END;
$$;

-- Скасувати заявку: нараховану — від'ємним записом у журналі; ще не вирішену — відмовою.
CREATE OR REPLACE FUNCTION public.revoke_reward_claim(p_claim_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  c public.reward_claims;
BEGIN
  SELECT * INTO c FROM public.reward_claims WHERE id = p_claim_id FOR UPDATE;
  IF NOT FOUND OR c.status IN ('rejected', 'revoked') THEN RETURN false; END IF;
  IF c.status = 'awarded' THEN
    INSERT INTO public.spores_ledger (user_id, delta, reason, ref, claim_id)
    VALUES (c.user_id, -c.amount, 'revoke', 'claim:' || c.id, c.id)
    ON CONFLICT (user_id, reason, ref) DO NOTHING;
    UPDATE public.reward_claims SET status = 'revoked', reason = 'revoked', decided_at = now(), updated_at = now()
    WHERE id = c.id;
  ELSE
    UPDATE public.reward_claims SET status = 'rejected', reason = 'revoked', decided_at = now(), updated_at = now()
    WHERE id = c.id;
  END IF;
  RETURN true;
END;
$$;

-- ─── Для екрана «Спори» (GET v1-me?spores=1) ───────────────────────────────
CREATE OR REPLACE FUNCTION public.my_spores(p_user_id UUID, p_limit INT DEFAULT 20)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'balance', coalesce((SELECT u.spores FROM public.users u WHERE u.id = p_user_id), 0),
    'history', coalesce((
      SELECT jsonb_agg(jsonb_build_object('delta', h.delta, 'reason', h.reason, 'created_at', h.created_at)
                       ORDER BY h.created_at DESC, h.id DESC)
      FROM (
        SELECT e.id, e.delta, e.reason, e.created_at FROM public.spores_ledger e
        WHERE e.user_id = p_user_id
        ORDER BY e.created_at DESC, e.id DESC
        LIMIT greatest(1, least(coalesce(p_limit, 20), 100))
      ) h
    ), '[]'::jsonb),
    -- що ще в дорозі (перевіряється / нараховується) і що не зараховано за 14 днів
    'claims', coalesce((
      SELECT jsonb_agg(jsonb_build_object('kind', k.kind, 'status', k.status, 'reason', k.reason,
                                          'eligible_at', k.eligible_at, 'event_at', k.event_at)
                       ORDER BY k.event_at DESC, k.id DESC)
      FROM (
        SELECT c.id, c.kind, c.status, c.reason, c.eligible_at, c.event_at FROM public.reward_claims c
        WHERE c.user_id = p_user_id
          AND (c.status IN ('pending', 'held') OR (c.status = 'rejected' AND c.decided_at > now() - INTERVAL '14 days'))
        ORDER BY c.event_at DESC, c.id DESC
        LIMIT 20
      ) k
    ), '[]'::jsonb),
    'rules', coalesce((
      SELECT jsonb_agg(jsonb_build_object('kind', r.kind, 'amount', r.amount, 'daily_cap', r.daily_cap,
                                          'hold_minutes', r.hold_minutes, 'params', r.params)
                       ORDER BY array_position(ARRAY['safe_hike', 'checklist', 'trophy', 'referral'], r.kind))
      FROM public.reward_rules r WHERE r.enabled
    ), '[]'::jsonb)
  );
$$;

DO $$
DECLARE f TEXT;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'reward_chain(text)', 'trophy_reward_spec(text)', 'reward_valid_finds(uuid, timestamptz)',
    'reward_step(text, public.reward_claims)', 'reward_award(bigint)', 'reward_advance(bigint)',
    'process_reward_claims()', 'revoke_reward_claim(bigint)', 'my_spores(uuid, integer)'
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM PUBLIC, anon, authenticated, service_role', f);
  END LOOP;
  -- service_role (Edge Functions): лише обробник, скасування й екран; нарахувати в обхід ланцюжка не може
  FOREACH f IN ARRAY ARRAY['process_reward_claims()', 'revoke_reward_claim(bigint)', 'my_spores(uuid, integer)'] LOOP
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO service_role', f);
  END LOOP;
END $$;

DO $$
BEGIN
  PERFORM cron.unschedule('rewards-process');
EXCEPTION WHEN OTHERS THEN NULL;
END $$;
SELECT cron.schedule('rewards-process', '*/10 * * * *', $$ SELECT public.process_reward_claims(); $$);
