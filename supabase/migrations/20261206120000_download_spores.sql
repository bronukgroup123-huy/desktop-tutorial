-- ============================================================================
-- «Спори» за завантаження для офлайну (рішення PO 2026-12-06, ADR-021 §21.6.2)
--
-- +10 спор один раз за кожне: офлайн карта області (basemap), фото довідника (catalog_photos),
-- ШІ-розпізнавач (ai_model). Разом до 30 — перші спори й перша покупка в магазині.
--
--  * Клієнт повідомляє про завершене завантаження: PATCH v1-me { downloaded } → record_download.
--    Сам файл сервер перевірити не може (релізи GitHub / Storage), тому нарахування — лише раз на
--    (акаунт, вид): унікальний ключ у download_events, reward_claims і spores_ledger.
--  * Акаунт — нараховується одразу тим самим ланцюжком (account → hold 0 хв), без очікування cron.
--  * Гість — подія лише записується; щойно він увійде через Google / Apple, cron
--    (queue_download_reward_claims перед process_reward_claims) створить заявку й нарахує.
--  * Вимикач, сума й витримка — у reward_rules (kind = 'download'), як для інших видів.
-- ============================================================================

-- ─── Новий вид у правилах і журналі ────────────────────────────────────────
ALTER TABLE public.reward_rules DROP CONSTRAINT IF EXISTS reward_rules_kind_check;
ALTER TABLE public.reward_rules ADD CONSTRAINT reward_rules_kind_check
  CHECK (kind IN ('safe_hike', 'checklist', 'trophy', 'referral', 'download'));

ALTER TABLE public.spores_ledger DROP CONSTRAINT IF EXISTS spores_ledger_reason_check;
ALTER TABLE public.spores_ledger ADD CONSTRAINT spores_ledger_reason_check
  CHECK (reason IN ('safe_hike', 'checklist', 'trophy', 'referral', 'revoke', 'shop', 'download'));

INSERT INTO public.reward_rules (kind, amount, daily_cap, hold_minutes, params)
VALUES ('download', 10, NULL, 0, '{"items": ["basemap", "catalog_photos", "ai_model"]}')
ON CONFLICT (kind) DO NOTHING;

-- ─── Події завантажень ─────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.download_events (
  user_id UUID NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  item TEXT NOT NULL CHECK (item IN ('basemap', 'catalog_photos', 'ai_model')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, item)
);
-- для cron: події гостей, які вже стали акаунтами
CREATE INDEX IF NOT EXISTS download_events_created_idx ON public.download_events (created_at);

ALTER TABLE public.download_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.download_events FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.download_events FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.download_events TO service_role;

-- ─── Ланцюжок ──────────────────────────────────────────────────────────────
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
    WHEN 'download'  THEN ARRAY['account', 'hold']
  END;
$$;
REVOKE ALL ON FUNCTION public.reward_chain(text) FROM PUBLIC, anon, authenticated, service_role;

-- Заявки за завантаження акаунтів (у т. ч. гостей, що вже увійшли). Повтор неможливий — унікальний ключ.
CREATE OR REPLACE FUNCTION public.queue_download_reward_claims()
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE n INT;
BEGIN
  INSERT INTO public.reward_claims (user_id, kind, ref, event_at)
  SELECT e.user_id, 'download', e.item, e.created_at
  FROM public.download_events e
  JOIN public.reward_rules r ON r.kind = 'download' AND r.enabled
  JOIN auth.users a ON a.id = e.user_id AND NOT coalesce(a.is_anonymous, false)
  WHERE e.created_at >= r.starts_at
    AND r.params -> 'items' ? e.item
  ON CONFLICT (user_id, kind, ref) DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END;
$$;

-- Завантаження завершено: записати подію; акаунту — одразу пройти ланцюжок і нарахувати.
-- → { recorded, awarded, amount, balance, guest }
CREATE OR REPLACE FUNCTION public.record_download(p_user_id UUID, p_item TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r public.reward_rules;
  v_guest BOOLEAN;
  v_claim BIGINT;
  v_result TEXT := 'none';
BEGIN
  IF p_item IS NULL OR p_item NOT IN ('basemap', 'catalog_photos', 'ai_model') THEN
    RAISE EXCEPTION 'invalid download item' USING ERRCODE = '22023';
  END IF;
  SELECT coalesce(a.is_anonymous, false) INTO v_guest FROM auth.users a WHERE a.id = p_user_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'user not found' USING ERRCODE = 'P0002';
  END IF;

  INSERT INTO public.download_events (user_id, item) VALUES (p_user_id, p_item)
  ON CONFLICT (user_id, item) DO NOTHING;

  SELECT * INTO r FROM public.reward_rules WHERE kind = 'download';
  IF NOT v_guest AND FOUND AND r.enabled AND r.params -> 'items' ? p_item THEN
    INSERT INTO public.reward_claims (user_id, kind, ref, event_at)
    SELECT e.user_id, 'download', e.item, e.created_at
    FROM public.download_events e
    WHERE e.user_id = p_user_id AND e.item = p_item AND e.created_at >= r.starts_at
    ON CONFLICT (user_id, kind, ref) DO NOTHING
    RETURNING id INTO v_claim;
    IF v_claim IS NOT NULL THEN
      v_result := public.reward_advance(v_claim);
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'recorded', true,
    'guest', v_guest,
    'awarded', v_result = 'awarded',
    'amount', CASE WHEN v_result = 'awarded' THEN r.amount END,
    'balance', (SELECT u.spores FROM public.users u WHERE u.id = p_user_id)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.queue_download_reward_claims() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.record_download(uuid, text) FROM PUBLIC, anon, authenticated, service_role;
-- Edge Function (v1-me) лише повідомляє про подію; нарахувати в обхід ланцюжка не може.
GRANT EXECUTE ON FUNCTION public.record_download(uuid, text) TO service_role;

-- cron: спершу заявки за завантаження гостей, що вже увійшли, потім звичайний обробник
DO $$
BEGIN
  PERFORM cron.unschedule('rewards-process');
EXCEPTION WHEN OTHERS THEN NULL;
END $$;
SELECT cron.schedule('rewards-process', '*/10 * * * *',
  $$ SELECT public.queue_download_reward_claims(); SELECT public.process_reward_claims(); $$);
