-- ============================================================================
-- «Спори»: журнал не може стати від'ємним (ADR-021 §21.6).
--   * Списання, на яке не вистачає «спор», — помилка й відкат, а не нуль на екрані з прихованим боргом.
--   * Скасування нагороди забирає не більше, ніж лишилося: куплене не відбираємо, у борг не заганяємо.
--   * Наявних записів міграція не змінює; якщо борг уже є, нові нагороди його, як і раніше, перекривають.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.spores_ledger_apply()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_sum BIGINT;
BEGIN
  PERFORM 1 FROM public.users u WHERE u.id = NEW.user_id FOR UPDATE;
  SELECT coalesce(sum(e.delta), 0) INTO v_sum FROM public.spores_ledger e WHERE e.user_id = NEW.user_id;
  IF v_sum < 0 AND NEW.delta < 0 THEN
    RAISE EXCEPTION 'spores ledger below zero (reason %, delta %)', NEW.reason, NEW.delta USING ERRCODE = '23514';
  END IF;
  UPDATE public.users u SET spores = greatest(0, v_sum) WHERE u.id = NEW.user_id;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.revoke_reward_claim(p_claim_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  c public.reward_claims;
  v_take INT;
BEGIN
  SELECT * INTO c FROM public.reward_claims WHERE id = p_claim_id FOR UPDATE;
  IF NOT FOUND OR c.status IN ('rejected', 'revoked') THEN RETURN false; END IF;
  IF c.status = 'awarded' THEN
    PERFORM 1 FROM public.users u WHERE u.id = c.user_id FOR UPDATE;
    SELECT least(c.amount, coalesce(sum(e.delta), 0)) INTO v_take FROM public.spores_ledger e WHERE e.user_id = c.user_id;
    IF v_take > 0 THEN
      INSERT INTO public.spores_ledger (user_id, delta, reason, ref, claim_id)
      VALUES (c.user_id, -v_take, 'revoke', 'claim:' || c.id, c.id)
      ON CONFLICT (user_id, reason, ref) DO NOTHING;
    END IF;
    UPDATE public.reward_claims SET status = 'revoked', reason = 'revoked', decided_at = now(), updated_at = now()
    WHERE id = c.id;
  ELSE
    UPDATE public.reward_claims SET status = 'rejected', reason = 'revoked', decided_at = now(), updated_at = now()
    WHERE id = c.id;
  END IF;
  RETURN true;
END;
$$;
