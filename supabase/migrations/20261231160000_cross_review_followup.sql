-- ============================================================================
-- Друга й третя звірки: Наглядач, черга тривог, списання аналізів, сповіщення про хвилі
--   * cancel_hike_start + hike_start_cancels — «передумав» діє й тоді, коли сам старт дійде пізніше;
--   * hikes.track_seq / clock_offset_s, hike_track_apply — повтор того самого пакета місця не робить його свіжим, а
--     пакети, що переплутались дорогою, не повертають старішого місця;
--   * guardian_outbox_take / _result — запізніла відповідь старої спроби не заважає новій; guardian_outbox_done
--     попередньої версії сервера більше не змінює скасоване й не чіпає оренди та часу наступної спроби;
--   * відкриті походи отримують рядки черги, яких не було до появи тригера;
--   * analysis_operations — кожен аналіз — окрема операція: списано, збережено або повернуто рівно один раз;
--   * wave_alert_begin / wave_alert_end — хвилю бронюють на час; процес упав — бронь спливає, сповіщення не губиться;
--     wave_alert_defer — чекати на чужу бронь не коштує людині спроби; невідомий результат видно в підсумку.
-- Попередня версія сервера працює далі зі своїми функціями. Нове — лише service_role.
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

-- ─── Місце в поході: номер пакета й годинник телефону ───────────────────────
-- track_seq — номер останнього врахованого пакета (нова версія застосунку); той самий або старіший — повтор.
-- clock_offset_s — на скільки годинник телефону поспішає: той самий вимір завжди отримує той самий час.
ALTER TABLE public.hikes ADD COLUMN track_seq BIGINT, ADD COLUMN clock_offset_s INT;

-- Одна дія — одне блокування рядка. Місце рухається лише вперед за часом виміру, хоч у якому порядку дійшли пакети;
-- номер, годинник, батарея й «GPS слабкий» — лише від новішого пакета. → рядок походу, як він є в базі після цього;
-- порожньо — похід уже закрито. p_at NULL — місця в пакеті немає.
CREATE FUNCTION public.hike_track_apply(
  p_hike UUID, p_seq BIGINT, p_lat DOUBLE PRECISION, p_lng DOUBLE PRECISION, p_accuracy DOUBLE PRECISION, p_at TIMESTAMPTZ,
  p_offset INT, p_battery INT, p_gps_issue BOOLEAN, p_now TIMESTAMPTZ
)
RETURNS SETOF public.hikes
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  h public.hikes;
  moved BOOLEAN;
  newer BOOLEAN;
BEGIN
  SELECT * INTO h FROM public.hikes x WHERE x.id = p_hike AND x.status <> 'closed' FOR UPDATE;
  IF NOT FOUND THEN RETURN; END IF;
  moved := p_at IS NOT NULL AND (h.last_at IS NULL OR p_at > h.last_at);
  -- Стара версія застосунку номера не надсилає: новіший той пакет, що приніс новіше місце.
  newer := CASE WHEN p_seq IS NULL THEN p_at IS NULL OR moved ELSE h.track_seq IS NULL OR p_seq > h.track_seq END;
  RETURN QUERY
  UPDATE public.hikes x SET
    last_lat = CASE WHEN moved THEN p_lat ELSE x.last_lat END,
    last_lng = CASE WHEN moved THEN p_lng ELSE x.last_lng END,
    last_accuracy = CASE WHEN moved THEN p_accuracy ELSE x.last_accuracy END,
    last_at = CASE WHEN moved THEN p_at ELSE x.last_at END,
    track_seq = CASE WHEN newer THEN coalesce(p_seq, x.track_seq) ELSE x.track_seq END,
    clock_offset_s = CASE WHEN newer THEN coalesce(p_offset, x.clock_offset_s) ELSE x.clock_offset_s END,
    battery = CASE WHEN newer THEN coalesce(p_battery, x.battery) ELSE x.battery END,
    gps_issue_at = CASE WHEN newer AND p_gps_issue THEN p_now ELSE x.gps_issue_at END,
    last_signal_at = greatest(x.last_signal_at, p_now)
  WHERE x.id = h.id
  RETURNING x.*;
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

-- Попередня версія сервера номера спроби не знає. Скасоване для неї лишається скасованим, а її невдача не змінює
-- нічого: чия це була спроба, невідомо, тож не чіпаємо ні чужої оренди, ні часу наступної спроби. Рядок знову стане
-- вільним, коли мине оренда (50 секунд).
CREATE OR REPLACE FUNCTION public.guardian_outbox_done(p_id BIGINT, p_ok BOOLEAN, p_now TIMESTAMPTZ)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  UPDATE public.guardian_outbox o
  SET status = 'sent', sent_at = p_now, leased_until = NULL
  WHERE p_ok AND o.id = p_id AND o.status = 'pending';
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

-- ─── Аналіз — окрема операція ──────────────────────────────────────────────
-- reserved — рахується; done — результат збережено; refunded — повернуто (або скасовано ще до початку).
-- Стан змінюється рівно один раз, тому ні повтор, ні втрачена відповідь не повернуть аналіз двічі.
CREATE TABLE public.analysis_operations (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  -- NULL — операцію скасовано раніше, ніж вона почалася.
  slot SMALLINT,
  day DATE,
  -- Без зовнішнього ключа: ділянку могли видалити, поки тривав розрахунок.
  area_id UUID,
  new_area BOOLEAN NOT NULL DEFAULT false,
  -- NULL — безкоштовне щоденне оновлення: списання немає, але ділянка зайнята.
  used INT,
  state TEXT NOT NULL DEFAULT 'reserved' CHECK (state IN ('reserved', 'done', 'refunded')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX analysis_operations_user_idx ON public.analysis_operations (user_id, created_at);
CREATE INDEX analysis_operations_area_idx ON public.analysis_operations (area_id) WHERE state = 'reserved';
ALTER TABLE public.analysis_operations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.analysis_operations FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.analysis_operations FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.analysis_operations TO service_role;

-- Операції однієї людини йдуть по черзі; блокування тримається до кінця транзакції.
CREATE FUNCTION public.analysis_lock(p_user_id UUID)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT pg_advisory_xact_lock(hashtextextended('analysis:' || p_user_id::text, 0));
$$;

-- → done — результат уже збережено, нічого не повертаємо; refunded — повернуто зараз або раніше.
CREATE FUNCTION public.analysis_cancel(p_op UUID, p_user_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE op public.analysis_operations;
BEGIN
  PERFORM public.analysis_lock(p_user_id);
  SELECT * INTO op FROM public.analysis_operations o WHERE o.id = p_op AND o.user_id = p_user_id;
  IF NOT FOUND THEN
    -- Запит на списання ще може дійти — після цього він нічого не спише.
    INSERT INTO public.analysis_operations (id, user_id, state) VALUES (p_op, p_user_id, 'refunded') ON CONFLICT DO NOTHING;
    RETURN 'refunded';
  END IF;
  IF op.state <> 'reserved' THEN RETURN op.state; END IF;
  UPDATE public.analysis_operations o SET state = 'refunded' WHERE o.id = op.id;
  IF op.used IS NOT NULL THEN
    UPDATE public.analysis_usage u SET count = u.count - 1
    WHERE u.user_id = op.user_id AND u.slot = op.slot AND u.day = op.day AND u.count > 0;
  END IF;
  -- Ділянка, створена для аналізу, який не вдався: прибираємо, коли її більше ніхто не рахує і прогнозу немає.
  DELETE FROM public.analysis_areas a
  WHERE a.id = op.area_id AND a.user_id = op.user_id AND a.last_result IS NULL
    AND NOT EXISTS (SELECT 1 FROM public.analysis_operations o WHERE o.area_id = op.area_id AND o.state = 'reserved')
    AND EXISTS (SELECT 1 FROM public.analysis_operations o WHERE o.area_id = op.area_id AND o.new_area AND o.state = 'refunded');
  RETURN 'refunded';
END;
$$;

-- Розрахунок, що обірвався разом із процесом (функція живе кілька хвилин), повертаємо перед наступним; старе прибираємо.
CREATE FUNCTION public.analysis_sweep(p_user_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_op UUID;
BEGIN
  PERFORM public.analysis_lock(p_user_id);
  FOR v_op IN
    SELECT o.id FROM public.analysis_operations o
    WHERE o.user_id = p_user_id AND o.state = 'reserved' AND o.created_at < now() - interval '15 minutes'
  LOOP
    PERFORM public.analysis_cancel(v_op, p_user_id);
  END LOOP;
  DELETE FROM public.analysis_operations o
  WHERE o.user_id = p_user_id AND o.state <> 'reserved' AND o.created_at < now() - interval '3 days';
END;
$$;

-- Почати аналіз наявної ділянки; p_limit NULL — безкоштовне оновлення. Порожньо — ліміт вичерпано.
-- Повтор із тим самим p_op повертає вже зроблене списання.
CREATE FUNCTION public.analysis_begin(p_op UUID, p_user_id UUID, p_area_id UUID, p_slot INT, p_limit INT)
RETURNS TABLE (used INT, day DATE)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  op public.analysis_operations;
  v_used INT;
  v_day DATE := (now() AT TIME ZONE 'Europe/Kyiv')::date;
BEGIN
  PERFORM public.analysis_lock(p_user_id);
  SELECT * INTO op FROM public.analysis_operations o WHERE o.id = p_op;
  IF FOUND THEN
    IF op.user_id <> p_user_id OR op.state <> 'reserved' THEN RAISE EXCEPTION 'operation_closed'; END IF;
    RETURN QUERY SELECT op.used, op.day;
    RETURN;
  END IF;
  PERFORM public.analysis_sweep(p_user_id);
  -- Перевіряємо вже після прибирання: воно могло забрати саме цю ділянку — обірвану, без прогнозу.
  PERFORM 1 FROM public.analysis_areas a WHERE a.id = p_area_id AND a.user_id = p_user_id AND a.slot = p_slot FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'area_not_found'; END IF;
  IF p_limit IS NOT NULL THEN
    v_used := public.consume_analysis(p_user_id, p_slot, p_limit);
    IF v_used IS NULL THEN RETURN; END IF;
  END IF;
  INSERT INTO public.analysis_operations (id, user_id, slot, day, area_id, used)
  VALUES (p_op, p_user_id, p_slot, v_day, p_area_id, v_used);
  RETURN QUERY SELECT v_used, v_day;
END;
$$;

-- Нова ділянка, списання за її слот і операція — одна транзакція. Порожньо — вільного слоту немає.
CREATE FUNCTION public.analysis_begin_new(
  p_op UUID, p_user_id UUID, p_max_slots INT, p_lat DOUBLE PRECISION, p_lng DOUBLE PRECISION, p_size_km INT, p_region_id INT, p_limit INT
)
RETURNS TABLE (id UUID, slot SMALLINT, used INT, day DATE)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  op public.analysis_operations;
  v_id UUID;
  v_slot SMALLINT;
  v_used INT;
  v_day DATE := (now() AT TIME ZONE 'Europe/Kyiv')::date;
BEGIN
  PERFORM public.analysis_lock(p_user_id);
  SELECT * INTO op FROM public.analysis_operations o WHERE o.id = p_op;
  IF FOUND THEN
    IF op.user_id <> p_user_id OR op.state <> 'reserved' THEN RAISE EXCEPTION 'operation_closed'; END IF;
    RETURN QUERY SELECT op.area_id, op.slot, op.used, op.day;
    RETURN;
  END IF;
  PERFORM public.analysis_sweep(p_user_id);
  -- Рахуємо ділянки тут, після прибирання обірваних, а не до запиту. Після Pro їх може бути більше, ніж дозволено.
  PERFORM 1 FROM public.users u WHERE u.id = p_user_id FOR UPDATE;
  IF (SELECT count(*) FROM public.analysis_areas a WHERE a.user_id = p_user_id) >= p_max_slots THEN RETURN; END IF;
  SELECT a.id, a.slot INTO v_id, v_slot
  FROM public.create_analysis_area_guarded(p_user_id, p_max_slots, p_lat, p_lng, p_size_km, p_region_id) a;
  IF v_id IS NULL THEN RETURN; END IF;
  v_used := public.consume_analysis(p_user_id, v_slot, p_limit);
  IF v_used IS NULL THEN RAISE EXCEPTION 'analysis_limit_reached'; END IF;
  INSERT INTO public.analysis_operations (id, user_id, slot, day, area_id, new_area, used)
  VALUES (p_op, p_user_id, v_slot, v_day, v_id, true, v_used);
  RETURN QUERY SELECT v_id, v_slot, v_used, v_day;
END;
$$;

-- Результат і «готово» — разом. p_result NULL — прогноз точки: у ділянці нічого не зберігаємо.
CREATE FUNCTION public.analysis_finish(p_op UUID, p_user_id UUID, p_result JSONB)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE op public.analysis_operations;
BEGIN
  PERFORM public.analysis_lock(p_user_id);
  SELECT * INTO op FROM public.analysis_operations o WHERE o.id = p_op AND o.user_id = p_user_id;
  IF op.state = 'done' THEN RETURN; END IF;
  IF op.state IS DISTINCT FROM 'reserved' THEN RAISE EXCEPTION 'operation_closed'; END IF;
  IF p_result IS NOT NULL THEN
    PERFORM public.save_analysis_result_guarded(p_user_id, op.area_id, p_result);
  END IF;
  UPDATE public.analysis_operations o SET state = 'done' WHERE o.id = op.id;
END;
$$;

-- ─── Сповіщення про хвилю: бронь із терміном ───────────────────────────────
-- Рядки попередньої версії сервера означають «надіслано» — це й є типове значення.
ALTER TABLE public.wave_alerts
  ADD COLUMN state TEXT NOT NULL DEFAULT 'accepted' CHECK (state IN ('pending', 'accepted')),
  ADD COLUMN lease UUID,
  ADD COLUMN leased_until TIMESTAMPTZ,
  ADD COLUMN attempts SMALLINT NOT NULL DEFAULT 1;

-- → номер броні (held). Без нього надсилати не треба: accepted — уже прийнято; busy — просто зараз надсилає інший
-- процес; exhausted — три спроби обірвались, і чи дійшло хоч щось — невідомо. Бронь, що спливла, — процес упав. Пробуємо
-- ще раз: телефон замінює сповіщення з тією самою позначкою, тож дубль на екрані не з'явиться, а загублене — дійде.
CREATE FUNCTION public.wave_alert_begin(p_area_id UUID, p_species TEXT, p_wave_start DATE)
RETURNS TABLE (lease UUID, attempt SMALLINT, outcome TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN QUERY
  INSERT INTO public.wave_alerts AS w (area_id, species, wave_start, state, lease, leased_until)
  VALUES (p_area_id, p_species, p_wave_start, 'pending', gen_random_uuid(), now() + interval '2 minutes')
  ON CONFLICT ON CONSTRAINT wave_alerts_pkey DO UPDATE
    SET lease = EXCLUDED.lease, leased_until = EXCLUDED.leased_until, attempts = w.attempts + 1
    WHERE w.state = 'pending' AND w.leased_until <= now() AND w.attempts < 3
  RETURNING w.lease, w.attempts, 'held'::text;
  IF FOUND THEN RETURN; END IF;
  RETURN QUERY SELECT NULL::uuid, w.attempts,
    CASE WHEN w.state = 'accepted' THEN 'accepted' WHEN w.leased_until > now() THEN 'busy' ELSE 'exhausted' END
  FROM public.wave_alerts w WHERE w.area_id = p_area_id AND w.species = p_species AND w.wave_start = p_wave_start;
END;
$$;

-- p_accepted: true — хоч один телефон прийняв; false — ніхто, бронь знімаємо. Чужу бронь не чіпаємо.
CREATE FUNCTION public.wave_alert_end(p_area_id UUID, p_species TEXT, p_wave_start DATE, p_lease UUID, p_accepted BOOLEAN)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF p_accepted THEN
    -- Прийнято — правда, навіть якщо бронь уже забрав інший: повторювати нема чого.
    UPDATE public.wave_alerts w SET state = 'accepted', sent_at = now(), leased_until = NULL
    WHERE w.area_id = p_area_id AND w.species = p_species AND w.wave_start = p_wave_start;
  ELSE
    DELETE FROM public.wave_alerts w
    WHERE w.area_id = p_area_id AND w.species = p_species AND w.wave_start = p_wave_start
      AND w.state = 'pending' AND w.lease = p_lease;
  END IF;
  RETURN FOUND;
END;
$$;

-- Людину перевіряють до трьох разів на день. Чекати, поки хвилю надішле інший процес, — не невдача: таку перевірку не
-- рахуємо, але не більше шести разів. Номер спроби однаково зростає: за ним відрізняємо запізнілі відповіді.
ALTER TABLE public.wave_alert_progress ADD COLUMN deferrals SMALLINT NOT NULL DEFAULT 0;

CREATE FUNCTION public.wave_alert_defer(p_user_id UUID, p_day DATE, p_attempt SMALLINT)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  -- Чужа бронь триває до двох хвилин.
  UPDATE public.wave_alert_progress p
  SET deferrals = least(p.deferrals + 1, 6), leased_until = now() + interval '125 seconds'
  WHERE p.user_id = p_user_id AND p.day = p_day AND p.attempts = p_attempt AND NOT p.done;
$$;

CREATE OR REPLACE FUNCTION public.wave_alert_finish(p_user_id UUID, p_day DATE, p_attempt SMALLINT, p_ok BOOLEAN)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  -- після останньої спроби чекати нічого: оренда закінчується одразу
  UPDATE public.wave_alert_progress
  SET done = p_ok, leased_until = CASE WHEN attempts - deferrals >= 3 THEN now() ELSE now() + interval '1 minute' END
  WHERE user_id = p_user_id AND day = p_day AND attempts = p_attempt AND NOT done;
$$;

CREATE OR REPLACE FUNCTION public.wave_alert_lease(p_day DATE, p_limit INTEGER)
RETURNS TABLE (user_id UUID, tokens TEXT[], attempt SMALLINT)
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH next AS (
    SELECT u.user_id
    FROM (SELECT DISTINCT d.user_id FROM public.push_devices d WHERE d.wave_alerts) u
    LEFT JOIN public.wave_alert_progress p ON p.user_id = u.user_id
    WHERE EXISTS (SELECT 1 FROM public.analysis_areas a WHERE a.user_id = u.user_id)
      AND (p.user_id IS NULL OR p.day < p_day
           OR (p.day = p_day AND NOT p.done AND p.attempts - p.deferrals < 3 AND p.leased_until <= now()))
    ORDER BY p.day NULLS FIRST, u.user_id
    LIMIT least(greatest(p_limit, 0), 50)
  ), taken AS (
    INSERT INTO public.wave_alert_progress AS w (user_id, day, attempts, leased_until, done)
    SELECT n.user_id, p_day, 1, now() + interval '10 minutes', false FROM next n
    ON CONFLICT ON CONSTRAINT wave_alert_progress_pkey DO UPDATE
      SET day = EXCLUDED.day,
          attempts = CASE WHEN w.day < EXCLUDED.day THEN 1 ELSE w.attempts + 1 END,
          deferrals = CASE WHEN w.day < EXCLUDED.day THEN 0 ELSE w.deferrals END,
          leased_until = EXCLUDED.leased_until,
          done = false
      -- інший виклик міг узяти людину між вибіркою і записом
      WHERE w.day < EXCLUDED.day
         OR (w.day = EXCLUDED.day AND NOT w.done AND w.attempts - w.deferrals < 3 AND w.leased_until <= now())
    RETURNING w.user_id, w.attempts
  )
  SELECT t.user_id, array_agg(d.token ORDER BY d.updated_at DESC), t.attempts
  FROM taken t JOIN public.push_devices d ON d.user_id = t.user_id AND d.wave_alerts
  GROUP BY t.user_id, t.attempts;
$$;

-- waiting — кого ще перевіряти сьогодні; failed — усі три спроби невдалі; unconfirmed — хвилі, чиє надсилання сьогодні
-- обірвалось: дійшло сповіщення чи ні, невідомо.
CREATE OR REPLACE FUNCTION public.wave_alert_remaining(p_day DATE)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'waiting', count(*) FILTER (WHERE p.user_id IS NULL OR p.day < p_day
                                 OR (p.day = p_day AND NOT p.done AND (p.attempts - p.deferrals < 3 OR p.leased_until > now()))),
    'failed', count(*) FILTER (WHERE p.day = p_day AND NOT p.done AND p.attempts - p.deferrals >= 3 AND p.leased_until <= now()),
    'unconfirmed', (SELECT count(*) FROM public.wave_alerts w
                    WHERE w.state = 'pending' AND w.leased_until <= now()
                      AND (w.leased_until AT TIME ZONE 'Europe/Kyiv')::date = p_day))
  FROM (SELECT DISTINCT d.user_id FROM public.push_devices d WHERE d.wave_alerts) u
  LEFT JOIN public.wave_alert_progress p ON p.user_id = u.user_id
  WHERE EXISTS (SELECT 1 FROM public.analysis_areas a WHERE a.user_id = u.user_id);
$$;
CREATE INDEX wave_alerts_pending_idx ON public.wave_alerts (leased_until) WHERE state = 'pending';

DO $$
DECLARE fn TEXT;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'public.cancel_hike_start(UUID, TEXT, TIMESTAMPTZ)',
    'public.hike_start(UUID, TEXT, JSONB, TIMESTAMPTZ, TIMESTAMPTZ, BOOLEAN, UUID[])',
    'public.hike_track_apply(UUID, BIGINT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, TIMESTAMPTZ, INT, INT, BOOLEAN, TIMESTAMPTZ)',
    'public.guardian_outbox_take(TIMESTAMPTZ, UUID, INT)',
    'public.guardian_outbox_result(BIGINT, INT, BOOLEAN, TIMESTAMPTZ)',
    'public.analysis_lock(UUID)',
    'public.analysis_cancel(UUID, UUID)',
    'public.analysis_sweep(UUID)',
    'public.analysis_begin(UUID, UUID, UUID, INT, INT)',
    'public.analysis_begin_new(UUID, UUID, INT, DOUBLE PRECISION, DOUBLE PRECISION, INT, INT, INT)',
    'public.analysis_finish(UUID, UUID, JSONB)',
    'public.wave_alert_begin(UUID, TEXT, DATE)',
    'public.wave_alert_end(UUID, TEXT, DATE, UUID, BOOLEAN)',
    'public.wave_alert_defer(UUID, DATE, SMALLINT)'
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', fn);
  END LOOP;
END $$;
