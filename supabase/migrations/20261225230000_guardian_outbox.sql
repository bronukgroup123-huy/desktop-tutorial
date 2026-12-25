-- ============================================================================
-- Наглядач: черга тривог із повторами, атомарний старт походу (ADR-022 §22.2, §22.8)
-- ============================================================================
-- 1. guardian_outbox — кому й через який канал сповістити. Рядок з'являється в тій самій
--    транзакції, що й зміна стану походу, тож збій push / Telegram не губить тривогу:
--    v1-guardian-tick повторює щохвилини, доки сервіс не прийме повідомлення або причина не зникне.
--      sos, alert     — Наглядачам;
--      guardian_left  — власнику: у поході не лишилося Наглядача.
--    Координат у черзі немає. «Прийнято сервісом» не означає «прочитано людиною».
-- 2. hike_start — похід і його Наглядачі в одній транзакції.
--
-- Відкат: сервер попередньої версії працює й з новою схемою (таблиця йому не заважає);
-- повністю — DROP TRIGGER hikes_outbox, hike_guardians_outbox, DROP TABLE public.guardian_outbox.

CREATE TABLE public.guardian_outbox (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  hike_id UUID NOT NULL REFERENCES public.hikes (id) ON DELETE CASCADE,
  recipient_id UUID NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  kind TEXT NOT NULL CHECK (kind IN ('sos', 'alert', 'guardian_left')),
  channel TEXT NOT NULL CHECK (channel IN ('push', 'telegram')),
  -- Цикл SOS (hikes.sos_revision): результат попереднього SOS не видаємо за новий.
  sos_revision INT NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'sent', 'cancelled')),
  attempts INT NOT NULL DEFAULT 0,
  next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT '-infinity',
  -- Рядок уже надсилає інший процес; після збою процесу звільняється сам.
  leased_until TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  sent_at TIMESTAMPTZ
);
CREATE UNIQUE INDEX guardian_outbox_pending_uidx
  ON public.guardian_outbox (hike_id, recipient_id, kind, channel) WHERE status = 'pending';
CREATE INDEX guardian_outbox_due_idx ON public.guardian_outbox (next_attempt_at) WHERE status = 'pending';
CREATE INDEX guardian_outbox_hike_idx ON public.guardian_outbox (hike_id);
CREATE INDEX guardian_outbox_recipient_idx ON public.guardian_outbox (recipient_id);

ALTER TABLE public.guardian_outbox ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.guardian_outbox FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.guardian_outbox FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.guardian_outbox TO service_role;

-- ─── Зміна стану походу → черга ────────────────────────────────────────────
CREATE FUNCTION public.hikes_enqueue_alarm()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.status = OLD.status THEN
    RETURN NULL;
  END IF;
  IF NEW.status = 'closed' THEN
    -- Похід завершено: нічого не надсилаємо й не зберігаємо, хто кого оберігав.
    DELETE FROM public.guardian_outbox o WHERE o.hike_id = NEW.id;
    RETURN NULL;
  END IF;
  -- Причина зникла (SOS скасовано, «все добре») — запізнілу тривогу не надсилаємо.
  UPDATE public.guardian_outbox o SET status = 'cancelled'
  WHERE o.hike_id = NEW.id AND o.status = 'pending' AND o.kind IN ('sos', 'alert') AND o.kind <> NEW.status;
  IF NEW.status IN ('sos', 'alert') THEN
    INSERT INTO public.guardian_outbox (hike_id, recipient_id, kind, channel, sos_revision)
    SELECT NEW.id, g.guardian_id, NEW.status, c.channel, NEW.sos_revision
    FROM public.hike_guardians g CROSS JOIN (VALUES ('push'), ('telegram')) AS c (channel)
    WHERE g.hike_id = NEW.id
    ON CONFLICT DO NOTHING;
  END IF;
  RETURN NULL;
END;
$$;
CREATE TRIGGER hikes_outbox
  AFTER UPDATE OF status ON public.hikes
  FOR EACH ROW EXECUTE FUNCTION public.hikes_enqueue_alarm();

-- ─── Наглядач зник (відмовився, розрив дружби, видалив акаунт) → власнику ──
CREATE FUNCTION public.hike_guardians_enqueue_left()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE public.guardian_outbox o SET status = 'cancelled'
  WHERE o.hike_id = OLD.hike_id AND o.recipient_id = OLD.guardian_id AND o.status = 'pending';
  -- Під час видалення самого походу чи власника рядка hikes уже немає — сповіщати нікого.
  INSERT INTO public.guardian_outbox (hike_id, recipient_id, kind, channel, sos_revision)
  SELECT h.id, h.owner_id, 'guardian_left', c.channel, h.sos_revision
  FROM public.hikes h CROSS JOIN (VALUES ('push'), ('telegram')) AS c (channel)
  WHERE h.id = OLD.hike_id AND h.status <> 'closed'
    AND NOT EXISTS (SELECT 1 FROM public.hike_guardians g WHERE g.hike_id = h.id)
  ON CONFLICT DO NOTHING;
  RETURN NULL;
END;
$$;
CREATE TRIGGER hike_guardians_outbox
  AFTER DELETE ON public.hike_guardians
  FOR EACH ROW EXECUTE FUNCTION public.hike_guardians_enqueue_left();

-- ─── Взяти в роботу / записати результат ───────────────────────────────────
-- p_hike — лише цей похід і без очікування паузи між спробами (людина натиснула «Повторити»).
CREATE FUNCTION public.guardian_outbox_claim(p_now TIMESTAMPTZ, p_hike UUID DEFAULT NULL, p_limit INT DEFAULT 100)
RETURNS TABLE (id BIGINT, hike_id UUID, recipient_id UUID, kind TEXT, channel TEXT, owner_id UUID, expected_return TIMESTAMPTZ)
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH due AS (
    SELECT o.id
    FROM public.guardian_outbox o
    WHERE o.status = 'pending'
      AND (o.leased_until IS NULL OR o.leased_until <= p_now)
      AND (CASE WHEN p_hike IS NULL THEN o.next_attempt_at <= p_now ELSE o.hike_id = p_hike END)
    ORDER BY (o.kind = 'sos') DESC, o.attempts, o.id
    LIMIT p_limit
    FOR UPDATE SKIP LOCKED
  ), taken AS (
    UPDATE public.guardian_outbox o
    SET attempts = o.attempts + 1, leased_until = p_now + interval '50 seconds'
    FROM due WHERE o.id = due.id
    RETURNING o.id, o.hike_id, o.recipient_id, o.kind, o.channel
  )
  SELECT t.id, t.hike_id, t.recipient_id, t.kind, t.channel, h.owner_id, h.expected_return
  FROM taken t JOIN public.hikes h ON h.id = t.hike_id;
$$;

-- Невдача: перші 10 спроб — щохвилини (з кожним tick), далі — раз на 5 хв.
CREATE FUNCTION public.guardian_outbox_done(p_id BIGINT, p_ok BOOLEAN, p_now TIMESTAMPTZ)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  UPDATE public.guardian_outbox o
  SET status = CASE WHEN p_ok THEN 'sent' ELSE o.status END,
      sent_at = CASE WHEN p_ok THEN p_now END,
      leased_until = NULL,
      next_attempt_at = p_now + CASE WHEN o.attempts < 10 THEN interval '30 seconds' ELSE interval '290 seconds' END
  WHERE o.id = p_id AND (o.status = 'pending' OR p_ok);
$$;

-- ─── Старт походу: похід + Наглядачі разом ─────────────────────────────────
CREATE FUNCTION public.hike_start(
  p_owner UUID, p_client_id TEXT, p_route JSONB, p_started TIMESTAMPTZ, p_expected_return TIMESTAMPTZ,
  p_checklist_done BOOLEAN, p_guardians UUID[]
)
RETURNS public.hikes
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  h public.hikes;
  n INT;
BEGIN
  IF coalesce(cardinality(p_guardians), 0) = 0 THEN
    RAISE EXCEPTION 'guardian_required';
  END IF;
  -- Блокування: Наглядач не може відмовитись між перевіркою і записом.
  PERFORM 1 FROM public.guardian_links l
  WHERE l.owner_id = p_owner AND l.guardian_id = ANY (p_guardians) AND l.status = 'accepted'
  FOR SHARE;
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> (SELECT count(DISTINCT g) FROM unnest(p_guardians) g) THEN
    RAISE EXCEPTION 'guardian_not_accepted';
  END IF;
  INSERT INTO public.hikes (owner_id, client_id, status, route, started_at, expected_return, last_signal_at, checklist_done)
  VALUES (p_owner, p_client_id, 'active', p_route, p_started, p_expected_return, p_started, p_checklist_done)
  RETURNING * INTO h;
  INSERT INTO public.hike_guardians (hike_id, guardian_id)
  SELECT DISTINCT h.id, g FROM unnest(p_guardians) g;
  RETURN h;
END;
$$;

REVOKE ALL ON FUNCTION public.hikes_enqueue_alarm() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.hike_guardians_enqueue_left() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guardian_outbox_claim(TIMESTAMPTZ, UUID, INT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guardian_outbox_done(BIGINT, BOOLEAN, TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.hike_start(UUID, TEXT, JSONB, TIMESTAMPTZ, TIMESTAMPTZ, BOOLEAN, UUID[]) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.guardian_outbox_claim(TIMESTAMPTZ, UUID, INT) TO service_role;
GRANT EXECUTE ON FUNCTION public.guardian_outbox_done(BIGINT, BOOLEAN, TIMESTAMPTZ) TO service_role;
GRANT EXECUTE ON FUNCTION public.hike_start(UUID, TEXT, JSONB, TIMESTAMPTZ, TIMESTAMPTZ, BOOLEAN, UUID[]) TO service_role;
