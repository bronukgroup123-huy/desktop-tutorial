-- ============================================================================
-- Друга звірка: Наглядач, черга тривог, списання аналізів, сповіщення про хвилі
--   * cancel_hike_start + hike_start_cancels — «передумав» діє й тоді, коли сам старт дійде пізніше;
--   * guardian_outbox_take / _result — запізніла відповідь старої спроби не заважає новій;
--   * відкриті походи отримують рядки черги, яких не було до появи тригера;
--   * charge_analysis / create_analysis_area_charged / refund_analysis_on — списання за той слот і той день;
--   * release_wave_alert — хвилю бронюють до надсилання, а не після.
-- Лише додає: попередня версія сервера працює далі зі своїми функціями. Лише service_role.
-- ============================================================================

-- ─── Скасований старт ──────────────────────────────────────────────────────
CREATE TABLE public.hike_start_cancels (
  owner_id UUID NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  client_id TEXT NOT NULL CHECK (char_length(client_id) BETWEEN 1 AND 64),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (owner_id, client_id)
);
ALTER TABLE public.hike_start_cancels ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hike_start_cancels FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.hike_start_cancels FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, DELETE ON public.hike_start_cancels TO service_role;

-- → id походу, який довелося закрити; NULL — на сервері його немає (і вже не з'явиться).
CREATE FUNCTION public.cancel_hike_start(p_owner UUID, p_client_id TEXT, p_now TIMESTAMPTZ)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id UUID;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('hike_start:' || p_owner::text, 0));
  DELETE FROM public.hike_start_cancels WHERE owner_id = p_owner AND created_at < now() - interval '30 days';
  INSERT INTO public.hike_start_cancels (owner_id, client_id) VALUES (p_owner, p_client_id) ON CONFLICT DO NOTHING;
  UPDATE public.hikes h SET status = 'closed', closed_at = p_now, closed_reason = 'home'
  WHERE h.owner_id = p_owner AND h.client_id = p_client_id AND h.status <> 'closed'
  RETURNING h.id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.hike_start(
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
  -- Людина передумала раніше, ніж дійшов цей запит, — похід не з'являється.
  PERFORM pg_advisory_xact_lock(hashtextextended('hike_start:' || p_owner::text, 0));
  IF EXISTS (SELECT 1 FROM public.hike_start_cancels c WHERE c.owner_id = p_owner AND c.client_id = p_client_id) THEN
    RAISE EXCEPTION 'start_cancelled';
  END IF;
  -- Блокування: Наглядач не може відмовитись між перевіркою і записом.
  PERFORM 1 FROM public.guardian_links l
  WHERE l.owner_id = p_owner AND l.guardian_id = ANY (p_guardians) AND l.status = 'accepted'
  FOR SHARE;
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> (SELECT count(DISTINCT g) FROM unnest(p_guardians) g) THEN
    RAISE EXCEPTION 'guardian_not_accepted';
  END IF;
  -- The free one-Guardian safety path does not consult billing.
  IF cardinality(p_guardians) > 3 THEN RAISE EXCEPTION 'pro_required'; END IF;
  IF cardinality(p_guardians) > 1 THEN
    IF NOT ('guardians_3' = ANY(public.get_pro_features(p_owner))) THEN
      RAISE EXCEPTION 'pro_required';
    END IF;
  END IF;
  INSERT INTO public.hikes (owner_id, client_id, status, route, started_at, expected_return, last_signal_at, checklist_done)
  VALUES (p_owner, p_client_id, 'active', p_route, p_started, p_expected_return, p_started, p_checklist_done)
  RETURNING * INTO h;
  INSERT INTO public.hike_guardians (hike_id, guardian_id)
  SELECT DISTINCT h.id, g FROM unnest(p_guardians) g;
  RETURN h;
END;
$$;

-- ─── Черга тривог: номер спроби ────────────────────────────────────────────
CREATE FUNCTION public.guardian_outbox_take(p_now TIMESTAMPTZ, p_hike UUID DEFAULT NULL, p_limit INT DEFAULT 100)
RETURNS TABLE (id BIGINT, hike_id UUID, recipient_id UUID, kind TEXT, channel TEXT, owner_id UUID, expected_return TIMESTAMPTZ, attempt INT)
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
    RETURNING o.id, o.hike_id, o.recipient_id, o.kind, o.channel, o.attempts
  )
  SELECT t.id, t.hike_id, t.recipient_id, t.kind, t.channel, h.owner_id, h.expected_return, t.attempts
  FROM taken t JOIN public.hikes h ON h.id = t.hike_id;
$$;

-- «Прийнято» зараховуємо від будь-якої спроби; «не вдалося» — лише від останньої: інакше процес, що завис,
-- звільнив би рядок, який саме надсилає наступний.
CREATE FUNCTION public.guardian_outbox_result(p_id BIGINT, p_attempt INT, p_ok BOOLEAN, p_now TIMESTAMPTZ)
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
  WHERE o.id = p_id AND o.status = 'pending' AND (p_ok OR o.attempts = p_attempt);
$$;

-- Походи, що вже були у «Все добре?» / тривозі / SOS, коли з'являлися тригери: рядків для них ніхто не створив.
-- Повторний запуск нічого не додає; закриті походи не чіпаємо.
INSERT INTO public.guardian_outbox (hike_id, recipient_id, kind, channel, sos_revision)
SELECT h.id, g.guardian_id, h.status, c.channel, h.sos_revision
FROM public.hikes h
JOIN public.hike_guardians g ON g.hike_id = h.id
CROSS JOIN (VALUES ('push'), ('telegram')) AS c (channel)
WHERE h.status IN ('sos', 'alert')
  AND NOT EXISTS (SELECT 1 FROM public.guardian_outbox o
                  WHERE o.hike_id = h.id AND o.recipient_id = g.guardian_id AND o.kind = h.status
                    AND o.channel = c.channel AND o.sos_revision = h.sos_revision)
ON CONFLICT DO NOTHING;
INSERT INTO public.guardian_outbox (hike_id, recipient_id, kind, channel, sos_revision)
SELECT h.id, h.owner_id, CASE h.status WHEN 'check' THEN 'check' ELSE 'alert_owner' END, 'push', h.sos_revision
FROM public.hikes h
WHERE h.status IN ('check', 'alert')
  AND NOT EXISTS (SELECT 1 FROM public.guardian_outbox o
                  WHERE o.hike_id = h.id AND o.recipient_id = h.owner_id
                    AND o.kind = CASE h.status WHEN 'check' THEN 'check' ELSE 'alert_owner' END)
ON CONFLICT DO NOTHING;

-- ─── Списання аналізів: точний слот і день ─────────────────────────────────
CREATE FUNCTION public.charge_analysis(p_user_id UUID, p_slot INT, p_limit INT)
RETURNS TABLE (used INT, day DATE)
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT c.used, (now() AT TIME ZONE 'Europe/Kyiv')::date
  FROM (SELECT public.consume_analysis(p_user_id, p_slot, p_limit) AS used) c
  WHERE c.used IS NOT NULL;
$$;

-- Ділянка й списання — одна транзакція: ліміт слоту вичерпано — ділянки теж немає.
CREATE FUNCTION public.create_analysis_area_charged(
  p_user_id UUID, p_max_slots INT, p_lat DOUBLE PRECISION, p_lng DOUBLE PRECISION, p_size_km INT, p_region_id INT, p_limit INT
)
RETURNS TABLE (id UUID, slot SMALLINT, used INT, day DATE)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id UUID;
  v_slot SMALLINT;
  v_used INT;
  v_day DATE;
BEGIN
  SELECT a.id, a.slot INTO v_id, v_slot
  FROM public.create_analysis_area_guarded(p_user_id, p_max_slots, p_lat, p_lng, p_size_km, p_region_id) a;
  IF v_id IS NULL THEN RETURN; END IF;
  SELECT c.used, c.day INTO v_used, v_day FROM public.charge_analysis(p_user_id, v_slot, p_limit) c;
  IF v_used IS NULL THEN RAISE EXCEPTION 'analysis_limit_reached'; END IF;
  RETURN QUERY SELECT v_id, v_slot, v_used, v_day;
END;
$$;

CREATE FUNCTION public.refund_analysis_on(p_user_id UUID, p_slot INT, p_day DATE)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  UPDATE public.analysis_usage u SET count = u.count - 1
  WHERE u.user_id = p_user_id AND u.slot = p_slot AND u.day = p_day AND u.count > 0;
$$;

-- Перший розрахунок нової ділянки не вдався: повернути аналіз і прибрати порожню ділянку — однією дією.
-- Хтось уже списав аналіз на цю саму ділянку після створення — вона не порожня, лишаємо.
CREATE FUNCTION public.undo_new_analysis_area(p_user_id UUID, p_area_id UUID, p_slot INT, p_day DATE, p_used INT)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_left INT;
BEGIN
  UPDATE public.analysis_usage u SET count = u.count - 1
  WHERE u.user_id = p_user_id AND u.slot = p_slot AND u.day = p_day AND u.count > 0
  RETURNING u.count INTO v_left;
  IF v_left IS NOT NULL AND v_left >= p_used THEN RETURN false; END IF;
  DELETE FROM public.analysis_areas a WHERE a.id = p_area_id AND a.user_id = p_user_id AND a.last_result IS NULL;
  RETURN FOUND;
END;
$$;

-- ─── Сповіщення про хвилю ──────────────────────────────────────────────────
CREATE FUNCTION public.release_wave_alert(p_area_id UUID, p_species TEXT, p_wave_start DATE)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  DELETE FROM public.wave_alerts w WHERE w.area_id = p_area_id AND w.species = p_species AND w.wave_start = p_wave_start;
$$;

DO $$
DECLARE fn TEXT;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'public.cancel_hike_start(UUID, TEXT, TIMESTAMPTZ)',
    'public.hike_start(UUID, TEXT, JSONB, TIMESTAMPTZ, TIMESTAMPTZ, BOOLEAN, UUID[])',
    'public.guardian_outbox_take(TIMESTAMPTZ, UUID, INT)',
    'public.guardian_outbox_result(BIGINT, INT, BOOLEAN, TIMESTAMPTZ)',
    'public.charge_analysis(UUID, INT, INT)',
    'public.create_analysis_area_charged(UUID, INT, DOUBLE PRECISION, DOUBLE PRECISION, INT, INT, INT)',
    'public.refund_analysis_on(UUID, INT, DATE)',
    'public.undo_new_analysis_area(UUID, UUID, INT, DATE, INT)',
    'public.release_wave_alert(UUID, TEXT, DATE)'
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', fn);
  END LOOP;
END $$;
