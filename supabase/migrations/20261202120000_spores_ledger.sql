-- ============================================================================
-- B9.6a: «спори» — журнал і нарахування (ADR-021 §21.6, §21.6.1; рішення PO 2026-12-02)
--
--  * spores_ledger — журнал; users.spores = сума журналу (не нижче 0), рахує тригер під блокуванням
--    рядка користувача (як rating_events після SEC-007). Рівня «спори» не змінюють.
--  * award_spores(user, reason, ref, delta) — єдине місце нарахування: один раз на (user, reason, ref),
--    добові ліміти за причиною (доба — за Києвом), гостям — нічого (потрібен акаунт).
--  * Нарахування з уже наявних подій (без нових дій користувача):
--      safe_hike  +15  похід закрито «Я вдома» без тривоги й SOS, тривалістю ≥ 30 хв  — 1/добу
--      checklist  +3   похід розпочато з пройденим чек-листом (hikes.checklist_done)   — 1/добу
--      trophy     +5   новий трофей (user_trophies)                                    — 2/добу
--      referral   +50  бонус запрошення (той самий момент, що +10 рейтингу, B9.5)      — без добового ліміту
--  * «Спори» між людьми не передаються; за отримані подарунки не нараховуються (B9.6e).
--  * Витрати (покупки, B9.6b) — від'ємні записи того ж журналу.
-- ============================================================================

ALTER TABLE public.users ADD COLUMN IF NOT EXISTS spores INT NOT NULL DEFAULT 0 CHECK (spores >= 0);

CREATE TABLE IF NOT EXISTS public.spores_ledger (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  delta INT NOT NULL CHECK (delta BETWEEN -10000 AND 10000 AND delta <> 0),
  reason TEXT NOT NULL CHECK (reason IN ('safe_hike', 'checklist', 'trophy', 'referral')),
  -- Подія, за яку нараховано (id походу, трофею, запрошеного): повтор тієї самої події нічого не дає.
  ref TEXT NOT NULL CHECK (length(ref) BETWEEN 1 AND 80),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS spores_ledger_event_uniq ON public.spores_ledger (user_id, reason, ref);
CREATE INDEX IF NOT EXISTS spores_ledger_user_time_idx ON public.spores_ledger (user_id, created_at DESC);

ALTER TABLE public.spores_ledger ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.spores_ledger FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.spores_ledger FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON public.spores_ledger TO service_role;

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
REVOKE ALL ON FUNCTION public.spores_ledger_apply() FROM PUBLIC, anon, authenticated;

-- Добовий ліміт за причиною (NULL — без добового ліміту).
CREATE OR REPLACE FUNCTION public.spores_daily_cap(p_reason TEXT)
RETURNS INT
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE p_reason
    WHEN 'safe_hike' THEN 1
    WHEN 'checklist' THEN 1
    WHEN 'trophy' THEN 2
    ELSE NULL
  END;
$$;

-- Нарахувати «спори» за подію. true — нараховано; false — гість, повтор події або вичерпано добовий ліміт.
CREATE OR REPLACE FUNCTION public.award_spores(p_user_id UUID, p_reason TEXT, p_ref TEXT, p_delta INT)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_cap INT := public.spores_daily_cap(p_reason);
  v_today DATE := (now() AT TIME ZONE 'Europe/Kyiv')::date;
  v_inserted INT;
BEGIN
  IF p_delta IS NULL OR p_delta <= 0 THEN RETURN false; END IF;
  -- Гостям «спори» не нараховуються (ADR-021 §21.6.1): потрібен акаунт.
  IF NOT EXISTS (SELECT 1 FROM auth.users a WHERE a.id = p_user_id AND coalesce(a.is_anonymous, false) = false) THEN
    RETURN false;
  END IF;
  -- Ліміт рахуємо під блокуванням користувача — паралельні події не проскочать понад ліміт.
  PERFORM 1 FROM public.users u WHERE u.id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  IF v_cap IS NOT NULL AND (
    SELECT count(*) FROM public.spores_ledger e
    WHERE e.user_id = p_user_id AND e.reason = p_reason
      AND (e.created_at AT TIME ZONE 'Europe/Kyiv')::date = v_today
  ) >= v_cap THEN
    RETURN false;
  END IF;
  INSERT INTO public.spores_ledger (user_id, delta, reason, ref)
  VALUES (p_user_id, p_delta, p_reason, p_ref)
  ON CONFLICT (user_id, reason, ref) DO NOTHING;
  GET DIAGNOSTICS v_inserted = ROW_COUNT;
  RETURN v_inserted > 0;
END;
$$;
REVOKE ALL ON FUNCTION public.award_spores(UUID, TEXT, TEXT, INT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.award_spores(UUID, TEXT, TEXT, INT) TO service_role;

-- ─── Події ──────────────────────────────────────────────────────────────────

-- Безпечний похід: закрито «Я вдома», без тривоги й SOS, ≥ 30 хв.
CREATE OR REPLACE FUNCTION public.spores_on_hike_closed()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.status = 'closed' AND OLD.status IS DISTINCT FROM 'closed'
     AND NEW.closed_reason = 'home'
     AND NEW.alert_sent_at IS NULL AND NEW.sos_at IS NULL
     AND NEW.closed_at - NEW.started_at >= INTERVAL '30 minutes' THEN
    PERFORM public.award_spores(NEW.owner_id, 'safe_hike', NEW.id::text, 15);
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS spores_on_hike_closed ON public.hikes;
CREATE TRIGGER spores_on_hike_closed AFTER UPDATE OF status ON public.hikes
  FOR EACH ROW EXECUTE FUNCTION public.spores_on_hike_closed();
REVOKE ALL ON FUNCTION public.spores_on_hike_closed() FROM PUBLIC, anon, authenticated;

-- Чек-лист перед походом.
CREATE OR REPLACE FUNCTION public.spores_on_hike_started()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.checklist_done THEN
    PERFORM public.award_spores(NEW.owner_id, 'checklist', NEW.id::text, 3);
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS spores_on_hike_started ON public.hikes;
CREATE TRIGGER spores_on_hike_started AFTER INSERT ON public.hikes
  FOR EACH ROW EXECUTE FUNCTION public.spores_on_hike_started();
REVOKE ALL ON FUNCTION public.spores_on_hike_started() FROM PUBLIC, anon, authenticated;

-- Новий трофей.
CREATE OR REPLACE FUNCTION public.spores_on_trophy()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.award_spores(NEW.user_id, 'trophy', NEW.trophy_id, 5);
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS spores_on_trophy ON public.user_trophies;
CREATE TRIGGER spores_on_trophy AFTER INSERT ON public.user_trophies
  FOR EACH ROW EXECUTE FUNCTION public.spores_on_trophy();
REVOKE ALL ON FUNCTION public.spores_on_trophy() FROM PUBLIC, anon, authenticated;

-- Запрошення: +50 у ту саму мить, що й +10 рейтингу (award_due_referrals, B9.5) — обом.
CREATE OR REPLACE FUNCTION public.spores_on_referral_bonus()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.reason = 'referral' AND NEW.referral_invitee_id IS NOT NULL THEN
    PERFORM public.award_spores(NEW.user_id, 'referral', NEW.referral_invitee_id::text, 50);
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS spores_on_referral_bonus ON public.rating_events;
CREATE TRIGGER spores_on_referral_bonus AFTER INSERT ON public.rating_events
  FOR EACH ROW EXECUTE FUNCTION public.spores_on_referral_bonus();
REVOKE ALL ON FUNCTION public.spores_on_referral_bonus() FROM PUBLIC, anon, authenticated;

-- ─── Для екрана «Спори» (GET v1-me?spores=1) ───────────────────────────────

-- Баланс і останні записи журналу.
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
    ), '[]'::jsonb)
  );
$$;
REVOKE ALL ON FUNCTION public.my_spores(UUID, INT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.my_spores(UUID, INT) TO service_role;
