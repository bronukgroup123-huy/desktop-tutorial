-- ============================================================================
-- «Спори» — подарунок від кота (рішення PO 2026-12-16)
--
-- Кіт живе в кімнатах хатинки (профіль, ґанок, бібліотека…). Раз на добу, у випадковий для кожного
-- користувача час, у кота з'являється подарунок: торкнутися кота в БУДЬ-ЯКІЙ кімнаті → +2–5 спор.
--  * Лише акаунт (у гостя немає профілю — ні спор, ні рейтингу, ні балів; ADR-001).
--  * Раз на добу за Києвом — унікальний ключ (user_id, kind, ref) з ref = дата за Києвом;
--    у журналі — (user_id, reason, ref). Повторне натискання нічого не нараховує.
--  * Час подарунка — детермінований (хеш користувача й дати) у вікні params.from_minute..to_minute
--    від півночі за Києвом; раніше — not_ready. Клієнт не обирає ні час, ні суму.
--  * Сума — випадкова params.min..params.max, обирається сервером при отриманні; reward_award
--    тепер бере суму заявки, якщо вона задана (інші види нагород не задають — як і раніше r.amount).
--  * Нараховується одразу (ланцюжок account → hold 0 хв); вимикач і межі — у reward_rules (kind = 'cat_gift').
-- ============================================================================

ALTER TABLE public.reward_rules DROP CONSTRAINT IF EXISTS reward_rules_kind_check;
ALTER TABLE public.reward_rules ADD CONSTRAINT reward_rules_kind_check
  CHECK (kind IN ('safe_hike', 'checklist', 'trophy', 'referral', 'download', 'certificate', 'cat_gift'));

ALTER TABLE public.spores_ledger DROP CONSTRAINT IF EXISTS spores_ledger_reason_check;
ALTER TABLE public.spores_ledger ADD CONSTRAINT spores_ledger_reason_check
  CHECK (reason IN ('safe_hike', 'checklist', 'trophy', 'referral', 'revoke', 'shop', 'download', 'certificate', 'cat_gift'));

-- amount — верхня межа (для підписів і перевірок); фактична сума — min..max з params.
INSERT INTO public.reward_rules (kind, amount, daily_cap, hold_minutes, params)
VALUES ('cat_gift', 5, 1, 0, '{"min": 2, "max": 5, "from_minute": 480, "to_minute": 1260}')
ON CONFLICT (kind) DO NOTHING;

CREATE OR REPLACE FUNCTION public.reward_chain(p_kind TEXT)
RETURNS TEXT[]
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE p_kind
    WHEN 'safe_hike'   THEN ARRAY['account', 'hike_closed_home', 'hike_duration', 'hike_walked', 'hike_speed', 'daily_cap', 'hold']
    WHEN 'checklist'   THEN ARRAY['account', 'checklist_done', 'safe_hike_passed', 'daily_cap', 'hold']
    WHEN 'trophy'      THEN ARRAY['account', 'trophy_present', 'hold', 'trophy_still_earned', 'daily_cap']
    WHEN 'referral'    THEN ARRAY['account', 'referral_valid', 'invitee_account', 'invitee_safe_hike', 'inviter_limit', 'hold']
    WHEN 'download'    THEN ARRAY['account', 'hold']
    WHEN 'certificate' THEN ARRAY['account', 'hold']
    WHEN 'cat_gift'    THEN ARRAY['account', 'hold']
  END;
$$;
REVOKE ALL ON FUNCTION public.reward_chain(text) FROM PUBLIC, anon, authenticated, service_role;

-- Нарахування: як у 20261202120000, але сума — із заявки, якщо сервер задав її при створенні
-- (подарунок від кота); інакше — r.amount, як раніше.
CREATE OR REPLACE FUNCTION public.reward_award(p_claim_id BIGINT)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  c public.reward_claims;
  r public.reward_rules;
  v_amount INT;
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
  v_amount := coalesce(c.amount, r.amount);
  INSERT INTO public.spores_ledger (user_id, delta, reason, ref, claim_id)
  VALUES (c.user_id, v_amount, c.kind, c.ref, c.id)
  ON CONFLICT (user_id, reason, ref) DO NOTHING;
  UPDATE public.reward_claims SET status = 'awarded', step = 'award', amount = v_amount,
    decided_at = now(), updated_at = now() WHERE id = c.id;
  RETURN 'awarded';
END;
$$;

-- Коли сьогодні (доба за Києвом) у кота з'являється подарунок для цього користувача.
CREATE OR REPLACE FUNCTION public.cat_gift_at(p_user_id UUID, p_day DATE, p_params JSONB)
RETURNS TIMESTAMPTZ
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  v_from INT := greatest(0, least(1439, coalesce((p_params ->> 'from_minute')::int, 480)));
  v_to INT := greatest(0, least(1440, coalesce((p_params ->> 'to_minute')::int, 1260)));
  v_span INT;
  v_off INT;
BEGIN
  v_span := greatest(1, v_to - v_from);
  v_off := (((hashtextextended(p_user_id::text || ':' || p_day::text, 0) % v_span) + v_span) % v_span)::int;
  RETURN (p_day::timestamp + make_interval(mins => v_from + v_off)) AT TIME ZONE 'Europe/Kyiv';
END;
$$;
REVOKE ALL ON FUNCTION public.cat_gift_at(uuid, date, jsonb) FROM PUBLIC, anon, authenticated, service_role;

-- Стан подарунка від кота; p_claim = true — забрати (раз на добу).
-- → { ok, code?, message?, ready, available_at, claimed, amount, awarded, balance, min, max, available }
--   code: registration_required (гість) | reward_disabled | not_ready
CREATE OR REPLACE FUNCTION public.cat_gift(p_user_id UUID, p_claim BOOLEAN)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r public.reward_rules;
  v_guest BOOLEAN;
  v_day DATE := (now() AT TIME ZONE 'Europe/Kyiv')::date;
  v_at TIMESTAMPTZ;
  v_min INT;
  v_max INT;
  v_claim BIGINT;
  v_result TEXT := 'none';
  v_today public.reward_claims;
BEGIN
  SELECT coalesce(a.is_anonymous, false) INTO v_guest FROM auth.users a WHERE a.id = p_user_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'user not found' USING ERRCODE = 'P0002';
  END IF;
  IF v_guest THEN
    RETURN jsonb_build_object('ok', false, 'code', 'registration_required',
      'message', 'Подарунки від кота — після входу через Google або Apple');
  END IF;
  SELECT * INTO r FROM public.reward_rules WHERE kind = 'cat_gift';
  IF r.kind IS NULL OR NOT r.enabled THEN
    IF p_claim THEN
      RETURN jsonb_build_object('ok', false, 'code', 'reward_disabled', 'message', 'Подарунок зараз недоступний');
    END IF;
    RETURN jsonb_build_object('ok', true, 'available', false, 'ready', false, 'claimed', false);
  END IF;

  v_min := greatest(1, coalesce((r.params ->> 'min')::int, 2));
  v_max := greatest(v_min, least(r.amount, coalesce((r.params ->> 'max')::int, r.amount)));
  v_at := public.cat_gift_at(p_user_id, v_day, r.params);

  IF p_claim THEN
    IF now() < v_at THEN
      RETURN jsonb_build_object('ok', false, 'code', 'not_ready', 'message', 'Кіт ще не приготував подарунок');
    END IF;
    INSERT INTO public.reward_claims (user_id, kind, ref, event_at, amount)
    VALUES (p_user_id, 'cat_gift', v_day::text, now(), v_min + floor(random() * (v_max - v_min + 1))::int)
    ON CONFLICT (user_id, kind, ref) DO NOTHING
    RETURNING id INTO v_claim;
    IF v_claim IS NOT NULL THEN
      v_result := public.reward_advance(v_claim);
    END IF;
  END IF;

  SELECT * INTO v_today FROM public.reward_claims c
  WHERE c.user_id = p_user_id AND c.kind = 'cat_gift' AND c.ref = v_day::text;

  RETURN jsonb_build_object(
    'ok', true,
    'available', true,
    'ready', now() >= v_at AND v_today.id IS NULL,
    'available_at', v_at,
    'claimed', v_today.id IS NOT NULL,
    'amount', v_today.amount,
    'awarded', v_result = 'awarded',
    'min', v_min,
    'max', v_max,
    'balance', (SELECT u.spores FROM public.users u WHERE u.id = p_user_id)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.cat_gift(uuid, boolean) FROM PUBLIC, anon, authenticated, service_role;
-- Edge Function (v1-me) лише просить; час, сума й одноразовість — тут.
GRANT EXECUTE ON FUNCTION public.cat_gift(uuid, boolean) TO service_role;
