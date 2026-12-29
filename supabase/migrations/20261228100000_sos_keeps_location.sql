-- ============================================================================
-- SOS не закривається сам: місце й трек лишаються, доки SOS не скасують або людина не натисне «Я вдома»
-- (рішення PO 2026-12-28, ADR-022 §22.8). Решту походів, як і раніше, закриваємо за 48 год, але рахуємо від
-- останнього «Все добре?»: після скасування старого SOS людину спершу питають і, якщо вона мовчить,
-- сповіщають Наглядачів, а не закривають похід за хвилину.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.hike_tick(p_now TIMESTAMPTZ DEFAULT now())
RETURNS TABLE (hike_id UUID, kind TEXT, owner_id UUID)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN QUERY
  WITH c AS (
    UPDATE public.hikes h SET status = 'check', check_sent_at = p_now
    WHERE h.status = 'active' AND h.expected_return <= p_now
    RETURNING h.id, h.owner_id
  )
  SELECT c.id, 'check'::text, c.owner_id FROM c;

  RETURN QUERY
  WITH a AS (
    UPDATE public.hikes h SET status = 'alert', alert_sent_at = p_now
    WHERE h.status = 'check' AND h.check_sent_at <= p_now - interval '15 minutes'
    RETURNING h.id, h.owner_id
  )
  SELECT a.id, 'alert'::text, a.owner_id FROM a;

  RETURN QUERY
  WITH z AS (
    UPDATE public.hikes h SET status = 'closed', closed_at = p_now, closed_reason = 'auto'
    WHERE h.status IN ('active', 'check', 'alert')
      AND greatest(h.expected_return, h.check_sent_at) <= p_now - interval '48 hours'
    RETURNING h.id, h.owner_id
  )
  SELECT z.id, 'autoclose'::text, z.owner_id FROM z;

  DELETE FROM public.telegram_link_codes t WHERE t.expires_at < p_now;
END;
$$;
