-- ============================================================================
-- Фото без гриба — не знахідка (рішення PO 2026-12-27, ADR-018 §18.4)
--   Точка, де ШІ на телефоні бачить «не гриб», не змінює довіру до відповідей «Знайшли?» і не рахується в
--   «Ваші знахідки тут збіглися з прогнозом». На рівень прогнозу впливають лише підтверджені людьми точки
--   (crowd_counts) — там без змін.
-- ============================================================================

-- «Не гриб» за ШІ — не знахідка; точку, яку підтвердили люди, ШІ не скасовує.
CREATE OR REPLACE FUNCTION public.pick_photo_is_find(p_ai_check JSONB, p_status TEXT)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT p_status = 'verified' OR public.pick_photo_check(p_ai_check) IS DISTINCT FROM 'not_mushroom';
$$;
REVOKE ALL ON FUNCTION public.pick_photo_is_find(JSONB, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pick_photo_is_find(JSONB, TEXT) TO service_role;

-- Нагороди (20261227110000): те саме правило плюс фото, зняте на місці.
CREATE OR REPLACE FUNCTION public.pick_photo_counts(p_ai_check JSONB, p_status TEXT)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT coalesce((p_ai_check -> 'exif' ->> 'verified')::boolean, false) AND public.pick_photo_is_find(p_ai_check, p_status);
$$;

-- ─── Знахідки в ділянці ─────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.area_finds(p_user_id UUID, p_area_id UUID, p_from DATE, p_to DATE)
RETURNS TABLE (lat DOUBLE PRECISION, lng DOUBLE PRECISION, species_id TEXT, name_ua TEXT, day DATE, matched BOOLEAN)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH a AS (
    SELECT ar.id, ar.center, (ar.size_km * 1000.0) / 2 AS half
    FROM public.analysis_areas ar
    WHERE ar.id = p_area_id AND ar.user_id = p_user_id
  ),
  sq AS (
    SELECT a.id, extensions.ST_MakeEnvelope(
      extensions.ST_X(extensions.ST_Project(a.center, a.half, radians(270))::extensions.geometry),
      extensions.ST_Y(extensions.ST_Project(a.center, a.half, radians(180))::extensions.geometry),
      extensions.ST_X(extensions.ST_Project(a.center, a.half, radians(90))::extensions.geometry),
      extensions.ST_Y(extensions.ST_Project(a.center, a.half, radians(0))::extensions.geometry),
      4326
    ) AS env
    FROM a
  ),
  p AS (
    SELECT extensions.ST_Y(mp.geom::extensions.geometry) AS lat,
           extensions.ST_X(mp.geom::extensions.geometry) AS lng,
           COALESCE(mp.species_id, mp.mushroom_type) AS species_id,
           (COALESCE(mp.captured_at, mp.created_at) AT TIME ZONE 'Europe/Kyiv')::date AS day
    FROM public.mushroom_picks mp, sq
    WHERE mp.user_id = p_user_id
      AND mp.deleted_at IS NULL
      AND public.pick_photo_is_find(mp.ai_check, mp.verification_status)
      AND mp.geom::extensions.geometry OPERATOR(extensions.&&) sq.env
      AND (COALESCE(mp.captured_at, mp.created_at) AT TIME ZONE 'Europe/Kyiv')::date BETWEEN p_from AND p_to
  )
  SELECT p.lat, p.lng, p.species_id, c.name_ua, p.day,
         CASE WHEN h.day IS NULL THEN NULL ELSE p.species_id = ANY (h.species) END AS matched
  FROM p
  LEFT JOIN public.analysis_history h ON h.area_id = p_area_id AND h.day = p.day
  LEFT JOIN public.mushroom_catalog c ON c.id = p.species_id
  ORDER BY p.day DESC
  LIMIT 200;
$$;

-- ─── «Знайшли?»: довіра ─────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.submit_trip_feedback(
  p_user_id UUID,
  p_is_guest BOOLEAN,
  p_day DATE,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_answer TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  c_trust_min CONSTANT NUMERIC := 0.5;
  v_today DATE := (now() AT TIME ZONE 'Europe/Kyiv')::date;
  v_ctx RECORD;
  v_trust NUMERIC;
  v_own_pick BOOLEAN;
  v_points TEXT := 'none';
  v_reason TEXT;
  v_id UUID;
BEGIN
  IF p_answer IS NULL OR p_answer NOT IN ('found', 'not_found') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'validation_error', 'message', 'Відповідь — found або not_found');
  END IF;
  IF p_day IS NULL OR p_day > v_today OR p_day < v_today - 1 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'validation_error', 'message', 'Відгук — за сьогодні або вчора');
  END IF;

  -- як і бали за точки: послідовно для одного користувача (ліміт «один на добу» без гонок)
  PERFORM pg_advisory_xact_lock(hashtextextended('trip_feedback:' || p_user_id::TEXT, 0));

  SELECT * INTO v_ctx FROM public.trip_feedback_context(p_user_id, p_day, p_lat, p_lng);
  IF v_ctx.source IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'no_trip_context', 'message',
      'Цей похід не біля жодної вашої ділянки прогнозу, тож відповідь не врахуємо. Наступного разу перед виходом подивіться прогноз ділянки поруч.');
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.trip_feedback f
    WHERE f.user_id = p_user_id
      AND ((v_ctx.source = 'forecast' AND f.source = 'forecast' AND f.trip_day = p_day AND f.area_id = v_ctx.area_id)
        OR (v_ctx.source = 'hike' AND f.source = 'hike' AND f.hike_id = v_ctx.hike_id))
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'already_answered', 'message', 'Ви вже відповіли про цей похід. Дякуємо!');
  END IF;

  -- своя точка з фото того ж дня поруч — перевірка чесності
  SELECT EXISTS (
    SELECT 1 FROM public.mushroom_picks p
    WHERE p.user_id = p_user_id
      AND public.pick_photo_is_find(p.ai_check, p.verification_status)
      AND p.captured_at IS NOT NULL
      AND (p.captured_at AT TIME ZONE 'Europe/Kyiv')::date = p_day
      AND extensions.ST_DWithin(p.geom,
        extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)::extensions.geography, 5000)
  ) INTO v_own_pick;

  SELECT u.feedback_trust INTO v_trust FROM public.users u WHERE u.id = p_user_id FOR UPDATE;
  IF v_trust IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'validation_error', 'message', 'Профіль не знайдено');
  END IF;
  IF v_own_pick AND p_answer = 'not_found' THEN
    v_trust := greatest(0, v_trust - 0.25);
    v_reason := 'contradiction';
  ELSIF v_own_pick AND p_answer = 'found' THEN
    v_trust := least(1, v_trust + 0.05);
  END IF;
  UPDATE public.users SET feedback_trust = v_trust WHERE id = p_user_id;

  IF v_reason IS NULL THEN
    IF p_is_guest THEN
      v_reason := 'guest';
    ELSIF v_trust < c_trust_min THEN
      v_reason := 'low_trust';
    ELSIF EXISTS (
      SELECT 1 FROM public.trip_feedback f
      WHERE f.user_id = p_user_id AND f.points IN ('pending', 'awarded')
        AND (f.created_at AT TIME ZONE 'Europe/Kyiv')::date = v_today
    ) THEN
      v_reason := 'daily_limit';
    ELSE
      v_points := 'pending';
    END IF;
  END IF;

  INSERT INTO public.trip_feedback (user_id, trip_day, source, area_id, hike_id, answer, predicted_level,
    predicted_species, calibration_weight, points, points_reason, award_after)
  VALUES (p_user_id, p_day, v_ctx.source, v_ctx.area_id, v_ctx.hike_id, p_answer, v_ctx.predicted_level,
    v_ctx.predicted_species, CASE WHEN p_answer = 'found' THEN v_trust ELSE 0 END, v_points, v_reason,
    CASE WHEN v_points = 'pending' THEN now() + INTERVAL '24 hours' END)
  RETURNING id INTO v_id;

  RETURN jsonb_build_object('ok', true, 'id', v_id, 'source', v_ctx.source, 'title', v_ctx.title,
    'predicted_level', v_ctx.predicted_level, 'points', v_points, 'points_reason', v_reason);
END;
$$;
