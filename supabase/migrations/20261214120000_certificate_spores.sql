-- ============================================================================
-- «Спори» за сертифікат знань (рішення PO 2026-12-14, ADR-021 §21.6)
--
-- +50 спор ОДИН раз — кнопка «Отримати нагороду» на збільшеному сертифікаті в хатинці.
--  * Лише акаунт із сертифікатом (users.knowledge_certified_at — сервер ставить, коли пройдено всі модулі).
--  * Одноразовість — унікальний ключ (user_id, kind, ref) у reward_claims і (user_id, reason, ref) у
--    spores_ledger; ref завжди 'knowledge'. Повторне натискання нічого не нараховує.
--  * Нараховується одразу (ланцюжок account → hold 0 хв); вимикач і сума — у reward_rules (kind = 'certificate').
-- ============================================================================

ALTER TABLE public.reward_rules DROP CONSTRAINT IF EXISTS reward_rules_kind_check;
ALTER TABLE public.reward_rules ADD CONSTRAINT reward_rules_kind_check
  CHECK (kind IN ('safe_hike', 'checklist', 'trophy', 'referral', 'download', 'certificate'));

ALTER TABLE public.spores_ledger DROP CONSTRAINT IF EXISTS spores_ledger_reason_check;
ALTER TABLE public.spores_ledger ADD CONSTRAINT spores_ledger_reason_check
  CHECK (reason IN ('safe_hike', 'checklist', 'trophy', 'referral', 'revoke', 'shop', 'download', 'certificate'));

INSERT INTO public.reward_rules (kind, amount, daily_cap, hold_minutes, params)
VALUES ('certificate', 50, NULL, 0, '{}')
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
  END;
$$;
REVOKE ALL ON FUNCTION public.reward_chain(text) FROM PUBLIC, anon, authenticated, service_role;

-- Стан нагороди за сертифікат; p_claim = true — забрати (лише раз).
-- → { ok, code?, message?, amount, certified, claimed, awarded, balance }
--   code: registration_required (гість) | not_certified | reward_disabled
CREATE OR REPLACE FUNCTION public.certificate_reward(p_user_id UUID, p_claim BOOLEAN)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r public.reward_rules;
  v_guest BOOLEAN;
  v_certified BOOLEAN;
  v_claim BIGINT;
  v_result TEXT := 'none';
BEGIN
  SELECT coalesce(a.is_anonymous, false) INTO v_guest FROM auth.users a WHERE a.id = p_user_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'user not found' USING ERRCODE = 'P0002';
  END IF;
  SELECT u.knowledge_certified_at IS NOT NULL INTO v_certified FROM public.users u WHERE u.id = p_user_id;
  v_certified := coalesce(v_certified, false);
  SELECT * INTO r FROM public.reward_rules WHERE kind = 'certificate';

  IF p_claim THEN
    IF v_guest THEN
      RETURN jsonb_build_object('ok', false, 'code', 'registration_required',
        'message', 'Нагорода — після входу через Google або Apple');
    END IF;
    IF NOT v_certified THEN
      RETURN jsonb_build_object('ok', false, 'code', 'not_certified',
        'message', 'Спершу пройдіть усі тести «Навчання»');
    END IF;
    IF r.kind IS NULL OR NOT r.enabled THEN
      RETURN jsonb_build_object('ok', false, 'code', 'reward_disabled', 'message', 'Нагорода зараз недоступна');
    END IF;
    INSERT INTO public.reward_claims (user_id, kind, ref, event_at)
    VALUES (p_user_id, 'certificate', 'knowledge', now())
    ON CONFLICT (user_id, kind, ref) DO NOTHING
    RETURNING id INTO v_claim;
    IF v_claim IS NOT NULL THEN
      v_result := public.reward_advance(v_claim);
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'amount', r.amount,
    'available', coalesce(r.enabled, false),
    'certified', v_certified,
    'claimed', EXISTS (SELECT 1 FROM public.reward_claims c
                       WHERE c.user_id = p_user_id AND c.kind = 'certificate' AND c.ref = 'knowledge'),
    'awarded', v_result = 'awarded',
    'balance', (SELECT u.spores FROM public.users u WHERE u.id = p_user_id)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.certificate_reward(uuid, boolean) FROM PUBLIC, anon, authenticated, service_role;
-- Edge Function (v1-quiz) лише просить; одноразовість і перевірки — тут.
GRANT EXECUTE ON FUNCTION public.certificate_reward(uuid, boolean) TO service_role;
