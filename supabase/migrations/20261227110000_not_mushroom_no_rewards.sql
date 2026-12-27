-- ============================================================================
-- Фото без гриба не дає нагород (рішення PO 2026-12-27, ADR-018 §18.4)
--   Якщо ШІ на телефоні бачить на фото «не гриб», приватна точка зберігається, але не дає +1 бал, не рахується
--   в трофеї та «спори» за знахідки. «Не впевнений», неперевірене фото й точки до цієї версії — як раніше.
--   Уже нараховане й отримані трофеї не забираються.
-- ============================================================================

-- Чи зараховується фото знахідки: зняте на місці (EXIF) і не «не гриб». Точку, яку підтвердили люди, ШІ не скасовує.
CREATE OR REPLACE FUNCTION public.pick_photo_counts(p_ai_check JSONB, p_status TEXT)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT coalesce((p_ai_check -> 'exif' ->> 'verified')::boolean, false)
    AND (p_status = 'verified' OR public.pick_photo_check(p_ai_check) IS DISTINCT FROM 'not_mushroom');
$$;
REVOKE ALL ON FUNCTION public.pick_photo_counts(JSONB, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pick_photo_counts(JSONB, TEXT) TO service_role;

-- ─── Створення точки: +1 бал ────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.create_pick(
  p_id UUID,
  p_user_id UUID,
  p_client_id UUID,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_photo_path TEXT,
  p_visibility TEXT,
  p_species_id TEXT DEFAULT NULL,
  p_description TEXT DEFAULT NULL,
  p_ai_check JSONB DEFAULT NULL,
  p_twin_alert BOOLEAN DEFAULT false,
  p_captured_at TIMESTAMPTZ DEFAULT NULL,
  p_display_lat DOUBLE PRECISION DEFAULT NULL,
  p_display_lng DOUBLE PRECISION DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_pick public.mushroom_picks;
  v_limit RECORD;
  v_awarded INT;
  c_exif_points_week CONSTANT INT := 5;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('create_pick:' || p_user_id::TEXT, 0));

  SELECT * INTO v_pick
  FROM public.mushroom_picks
  WHERE user_id = p_user_id AND client_id = p_client_id;

  IF NOT FOUND THEN
    SELECT * INTO v_limit FROM public.can_create_pick(p_user_id, p_visibility);
    IF NOT v_limit.allowed THEN
      RETURN jsonb_build_object(
        'allowed', false, 'created', false, 'code', v_limit.code, 'message', v_limit.message
      );
    END IF;

    INSERT INTO public.mushroom_picks (
      id, user_id, client_id, geom, display_geom, photo_url,
      mushroom_type, species_id, description, ai_check, twin_alert,
      pick_type, verification_status, captured_at
    ) VALUES (
      p_id, p_user_id, p_client_id,
      extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)::extensions.geography,
      CASE WHEN p_visibility = 'public' THEN
        extensions.ST_SetSRID(extensions.ST_MakePoint(p_display_lng, p_display_lat), 4326)::extensions.geography
      END,
      p_photo_path,
      COALESCE(p_species_id, 'unknown'),  -- сумісність зі старим кодом прогнозу
      p_species_id, p_description, p_ai_check, COALESCE(p_twin_alert, false),
      p_visibility, 'pending', p_captured_at
    )
    RETURNING * INTO v_pick;

    -- +1 за приватну точку з фото, знятим на місці (EXIF перевірив сервер), до 5 за 7 днів; «не гриб» — без бала
    IF p_visibility = 'private' AND public.pick_photo_counts(p_ai_check, 'pending') THEN
      SELECT count(*) INTO v_awarded FROM public.rating_events e
      WHERE e.user_id = p_user_id AND e.reason = 'pick_exif' AND e.created_at > now() - INTERVAL '7 days';
      IF v_awarded < c_exif_points_week THEN
        INSERT INTO public.rating_events (user_id, delta, reason, pick_id) VALUES (p_user_id, 1, 'pick_exif', v_pick.id);
      END IF;
    END IF;

    RETURN jsonb_build_object('allowed', true, 'created', true, 'pick', jsonb_build_object(
      'id', v_pick.id, 'pick_type', v_pick.pick_type, 'verification_status', v_pick.verification_status
    ));
  END IF;

  RETURN jsonb_build_object('allowed', true, 'created', false, 'pick', jsonb_build_object(
    'id', v_pick.id, 'pick_type', v_pick.pick_type, 'verification_status', v_pick.verification_status
  ));
END;
$$;

-- ─── Трофеї ─────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.trophy_finds(p_user UUID)
RETURNS TABLE (
  species_id TEXT, pick_type TEXT, lat DOUBLE PRECISION, lng DOUBLE PRECISION, local_at TIMESTAMP,
  ai_species TEXT, ai_level TEXT, moderated BOOLEAN, red_listed BOOLEAN
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p.species_id,
         p.pick_type,
         extensions.ST_Y(p.geom::extensions.geometry),
         extensions.ST_X(p.geom::extensions.geometry),
         COALESCE(p.captured_at, p.created_at) AT TIME ZONE 'Europe/Kyiv',
         p.ai_check -> 'top' -> 0 ->> 'species_id',
         p.ai_check -> 'top' -> 0 ->> 'level',
         p.verification_status = 'verified',
         COALESCE(c.red_listed, false)
  FROM public.mushroom_picks p
  LEFT JOIN public.mushroom_catalog c ON c.id = p.species_id
  WHERE p.user_id = p_user
    AND p.deleted_at IS NULL
    AND p.verification_status <> 'rejected'
    AND public.pick_photo_counts(p.ai_check, p.verification_status)
  ORDER BY 5
  LIMIT 5000;
$$;

-- ─── «Спори» за трофеї та першу знахідку ────────────────────────────────────
CREATE OR REPLACE FUNCTION public.reward_valid_finds(p_user UUID, p_until TIMESTAMPTZ)
RETURNS INT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT count(*)::int FROM public.mushroom_picks p
  WHERE p.user_id = p_user AND p.created_at <= p_until
    AND p.deleted_at IS NULL
    AND p.verification_status <> 'rejected'
    AND public.pick_photo_counts(p.ai_check, p.verification_status);
$$;

CREATE OR REPLACE FUNCTION public.queue_milestone_reward_claims(p_user UUID DEFAULT NULL)
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  n INT;
  total INT := 0;
BEGIN
  -- перша подія кожного виду: (людина, мить) — лише якщо найраніша подія взагалі після запуску правила
  WITH firsts (kind, user_id, at) AS (
    SELECT 'first_purchase', i.user_id, min(i.bought_at) FROM public.user_items i
    WHERE i.price > 0 AND (p_user IS NULL OR i.user_id = p_user) GROUP BY i.user_id
    UNION ALL
    SELECT 'first_share', s.owner_id, min(s.created_at) FROM public.point_shares s
    JOIN auth.users ra ON ra.id = s.recipient_id AND NOT coalesce(ra.is_anonymous, false)
    WHERE (p_user IS NULL OR s.owner_id = p_user) GROUP BY s.owner_id
    UNION ALL
    SELECT 'first_friend', f.u, min(f.at) FROM (
      SELECT x.user_a AS u, x.user_b AS other, coalesce(x.responded_at, x.updated_at) AS at FROM public.friendships x
      WHERE x.status = 'accepted'
      UNION ALL
      SELECT x.user_b, x.user_a, coalesce(x.responded_at, x.updated_at) FROM public.friendships x
      WHERE x.status = 'accepted'
    ) f
    JOIN auth.users oa ON oa.id = f.other AND NOT coalesce(oa.is_anonymous, false)
    WHERE (p_user IS NULL OR f.u = p_user) GROUP BY f.u
    UNION ALL
    SELECT 'first_hike', c.user_id, min(c.decided_at) FROM public.reward_claims c
    WHERE c.kind = 'safe_hike' AND c.status = 'awarded' AND (p_user IS NULL OR c.user_id = p_user) GROUP BY c.user_id
    UNION ALL
    SELECT 'first_area', a.user_id, min(a.created_at) FROM public.analysis_areas a
    WHERE (p_user IS NULL OR a.user_id = p_user) GROUP BY a.user_id
    UNION ALL
    SELECT 'first_find', p.user_id, min(p.created_at) FROM public.mushroom_picks p
    WHERE p.deleted_at IS NULL AND p.verification_status <> 'rejected'
      AND public.pick_photo_counts(p.ai_check, p.verification_status)
      AND (p_user IS NULL OR p.user_id = p_user)
    GROUP BY p.user_id
    UNION ALL
    SELECT 'first_postcard', e.user_id, min(e.created_at) FROM public.milestone_events e
    WHERE e.kind = 'postcard' AND (p_user IS NULL OR e.user_id = p_user) GROUP BY e.user_id
    UNION ALL
    SELECT 'first_test', q.user_id, min(q.passed_at) FROM public.quiz_results q
    WHERE (p_user IS NULL OR q.user_id = p_user) GROUP BY q.user_id
  )
  INSERT INTO public.reward_claims (user_id, kind, ref, event_at)
  SELECT f.user_id, f.kind, 'first', f.at
  FROM firsts f
  JOIN public.reward_rules r ON r.kind = f.kind AND r.enabled
  JOIN auth.users a ON a.id = f.user_id AND NOT coalesce(a.is_anonymous, false)
  WHERE f.at IS NOT NULL AND f.at >= r.starts_at
  ON CONFLICT (user_id, kind, ref) DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT; total := total + n;

  -- новий рівень: мить, коли сума балів уперше дійшла до порогу (і це сталося після запуску правила)
  WITH r AS (
    SELECT * FROM public.reward_rules WHERE kind = 'level_up' AND enabled
  ), touched AS (
    SELECT DISTINCT e.user_id FROM public.rating_events e, r
    WHERE e.created_at >= r.starts_at AND (p_user IS NULL OR e.user_id = p_user)
  ), running AS (
    SELECT e.user_id, e.created_at,
           sum(e.delta) OVER (PARTITION BY e.user_id ORDER BY e.created_at, e.id) AS total
    FROM public.rating_events e JOIN touched t ON t.user_id = e.user_id
  ), crossed AS (
    SELECT x.user_id, th.v AS threshold, min(x.created_at) AS at
    FROM running x
    CROSS JOIN r
    CROSS JOIN LATERAL jsonb_array_elements_text(coalesce(r.params -> 'thresholds', '[51, 201, 501, 1001]'::jsonb)) AS th(v)
    WHERE x.total >= th.v::int
    GROUP BY x.user_id, th.v
  )
  INSERT INTO public.reward_claims (user_id, kind, ref, event_at)
  SELECT c.user_id, 'level_up', 'level_' || c.threshold, c.at
  FROM crossed c
  CROSS JOIN r
  JOIN auth.users a ON a.id = c.user_id AND NOT coalesce(a.is_anonymous, false)
  WHERE c.at >= r.starts_at
  ON CONFLICT (user_id, kind, ref) DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT; total := total + n;
  RETURN total;
END;
$$;
