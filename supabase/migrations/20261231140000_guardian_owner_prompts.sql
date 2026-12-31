-- ============================================================================
-- Наглядач: «Все добре?» і «Тривога активна» власнику — через ту саму чергу з повторами
-- ============================================================================
-- Досі v1-guardian-tick надсилав їх один раз: збій push — і людина не бачила питання, а за
-- 15 хвилин Наглядач отримував тривогу. Тепер рядок з'являється разом зі зміною стану походу
-- (як sos / alert) і повторюється, доки сервіс не прийме повідомлення або стан не зміниться.
--   check       — власнику: «Все добре?»;
--   alert_owner — власнику: Наглядачам пішла тривога.
-- Канал — лише push, як і раніше.
--
-- Відкат: повернути попереднє тіло hikes_enqueue_alarm() з 20261225230000; рядки нових видів
-- попередня версія сервера не надішле, але й не зламається (спроба просто невдала).

ALTER TABLE public.guardian_outbox DROP CONSTRAINT guardian_outbox_kind_check;
ALTER TABLE public.guardian_outbox ADD CONSTRAINT guardian_outbox_kind_check
  CHECK (kind IN ('sos', 'alert', 'guardian_left', 'check', 'alert_owner'));

CREATE OR REPLACE FUNCTION public.hikes_enqueue_alarm()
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
  -- Причина зникла (SOS скасовано, «все добре») — запізніле повідомлення не надсилаємо.
  UPDATE public.guardian_outbox o SET status = 'cancelled'
  WHERE o.hike_id = NEW.id AND o.status = 'pending'
    AND o.kind IN ('sos', 'alert', 'check', 'alert_owner')
    AND CASE o.kind WHEN 'alert_owner' THEN 'alert' ELSE o.kind END <> NEW.status;
  IF NEW.status IN ('sos', 'alert') THEN
    INSERT INTO public.guardian_outbox (hike_id, recipient_id, kind, channel, sos_revision)
    SELECT NEW.id, g.guardian_id, NEW.status, c.channel, NEW.sos_revision
    FROM public.hike_guardians g CROSS JOIN (VALUES ('push'), ('telegram')) AS c (channel)
    WHERE g.hike_id = NEW.id
    ON CONFLICT DO NOTHING;
  END IF;
  IF NEW.status IN ('check', 'alert') THEN
    INSERT INTO public.guardian_outbox (hike_id, recipient_id, kind, channel, sos_revision)
    VALUES (NEW.id, NEW.owner_id, CASE NEW.status WHEN 'check' THEN 'check' ELSE 'alert_owner' END, 'push', NEW.sos_revision)
    ON CONFLICT DO NOTHING;
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION public.hikes_enqueue_alarm() FROM PUBLIC, anon, authenticated;
