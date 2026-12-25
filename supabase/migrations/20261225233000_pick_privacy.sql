-- ============================================================================
-- Приватність точок (ADR-018 §18.5, ADR-019 §19.5, ADR-021 §21.5)
--   * сусідні публічні точки автора мають спільний зсув;
--   * підтвердження перевіряє відстань останньою;
--   * поширення приватної точки завершується, коли її зробили публічною.
-- Ідемпотентна. Координати справжнього місця (`geom`) не змінюються.
-- ============================================================================

-- ─── Спільний зсув сусідніх точок ──────────────────────────────────────────
-- Зсунуте місце для нової публічної точки за зсувом найближчої (до 500 м) публічної точки того самого
-- автора, видалені враховано. NULL — сусідів немає, зсув рахує сервер.
CREATE OR REPLACE FUNCTION public.pick_display_from_neighbour(
  p_user_id UUID,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH here AS (
    SELECT extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)::extensions.geography AS g
  ), near AS (
    SELECT here.g, p.geom, p.display_geom
    FROM here, public.mushroom_picks p
    WHERE p.user_id = p_user_id AND p.pick_type = 'public' AND p.display_geom IS NOT NULL
      AND extensions.ST_DWithin(p.geom, here.g, 500)
      AND extensions.ST_Distance(p.geom, p.display_geom) > 0
    ORDER BY extensions.ST_Distance(p.geom, here.g), p.created_at, p.id
    LIMIT 1
  ), moved AS (
    SELECT extensions.ST_Project(g, extensions.ST_Distance(geom, display_geom),
                                 extensions.ST_Azimuth(geom, display_geom))::extensions.geometry AS d
    FROM near
  )
  SELECT jsonb_build_object('lat', round(extensions.ST_Y(d)::numeric, 6), 'lng', round(extensions.ST_X(d)::numeric, 6))
  FROM moved;
$$;
REVOKE ALL ON FUNCTION public.pick_display_from_neighbour(UUID, DOUBLE PRECISION, DOUBLE PRECISION)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pick_display_from_neighbour(UUID, DOUBLE PRECISION, DOUBLE PRECISION) TO service_role;

-- Наявні публічні точки: зсув найранішої точки автора в радіусі 500 м — і для її сусідів.
DO $$
DECLARE
  r RECORD;
  v_anchor RECORD;
BEGIN
  CREATE TEMP TABLE _shift_done (user_id UUID, geom extensions.geography, dist DOUBLE PRECISION, azimuth DOUBLE PRECISION)
    ON COMMIT DROP;
  FOR r IN
    SELECT p.id, p.user_id, p.geom, p.display_geom FROM public.mushroom_picks p
    WHERE p.pick_type = 'public' AND p.display_geom IS NOT NULL
      AND extensions.ST_Distance(p.geom, p.display_geom) > 0
    ORDER BY p.user_id, p.created_at, p.id
  LOOP
    SELECT s.dist, s.azimuth INTO v_anchor FROM _shift_done s
    WHERE s.user_id = r.user_id AND extensions.ST_DWithin(s.geom, r.geom, 500)
    ORDER BY extensions.ST_Distance(s.geom, r.geom) LIMIT 1;
    IF FOUND THEN
      UPDATE public.mushroom_picks SET display_geom = extensions.ST_Project(geom, v_anchor.dist, v_anchor.azimuth)
      WHERE id = r.id;
      INSERT INTO _shift_done VALUES (r.user_id, r.geom, v_anchor.dist, v_anchor.azimuth);
    ELSE
      INSERT INTO _shift_done VALUES (r.user_id, r.geom, extensions.ST_Distance(r.geom, r.display_geom),
                                      extensions.ST_Azimuth(r.geom, r.display_geom));
    END IF;
  END LOOP;
  DROP TABLE _shift_done;
END $$;

-- ─── Підтвердження відповіддю знахідкою: порядок перевірок ─────────────────
CREATE OR REPLACE FUNCTION public.confirm_pick(p_user_id UUID, p_target_id UUID, p_reply_pick_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  c_radius_m CONSTANT INT := 200;
  c_pair_limit CONSTANT INT := 3;      -- взаємних зарахувань тих самих двох людей за 30 днів
  c_confirmer_daily CONSTANT INT := 3; -- +3 тому, хто підтвердив (ADR-012 №4)
  c_author_daily CONSTANT INT := 10;   -- +2 автору (ADR-019 §19.5 п.7)
  v_today_start TIMESTAMPTZ := date_trunc('day', now() AT TIME ZONE 'Europe/Kyiv') AT TIME ZONE 'Europe/Kyiv';
  v_check JSONB;
  v_target public.mushroom_picks;
  v_reply public.mushroom_picks;
  v_reason TEXT;
  v_count INT;
  v_needed INT;
  v_verified BOOLEAN := false;
BEGIN
  -- як і створення точок: послідовно для того, хто підтверджує (ліміти без гонок)
  PERFORM pg_advisory_xact_lock(hashtextextended('create_pick:' || p_user_id::TEXT, 0));

  SELECT * INTO v_reply FROM public.mushroom_picks
  WHERE id = p_reply_pick_id AND user_id = p_user_id AND deleted_at IS NULL AND pick_type = 'public';
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'pick_not_found', 'message', 'Точку-відповідь не знайдено');
  END IF;
  v_check := public.can_confirm_pick(p_user_id, p_target_id, v_reply.species_id);
  IF NOT (v_check->>'allowed')::boolean THEN
    RETURN jsonb_build_object('ok', false, 'code', v_check->>'code', 'message', v_check->>'message');
  END IF;
  SELECT * INTO v_target FROM public.mushroom_picks WHERE id = p_target_id FOR UPDATE;

  -- Відстань — останньою: інакше відповідь на будь-яку іншу ваду вже означала б «ви поруч».
  IF coalesce((v_reply.ai_check->'exif'->>'verified')::boolean, false) IS NOT TRUE THEN
    v_reason := 'exif_unverified';
  -- B3.8b: телефон має прямо сказати, що місце НЕ підмінене (Android mock location); не сказав — не зараховуємо
  ELSIF (v_reply.ai_check->'location'->>'mocked') = 'true' THEN
    v_reason := 'mock_location';
  ELSIF (v_reply.ai_check->'location'->>'mocked') IS DISTINCT FROM 'false' THEN
    v_reason := 'location_unknown';
  ELSIF (SELECT count(*) FROM public.pick_confirmations c
         WHERE c.counted AND c.created_at > now() - INTERVAL '30 days'
           AND ((c.confirmer_id = p_user_id AND c.author_id = v_target.user_id)
             OR (c.confirmer_id = v_target.user_id AND c.author_id = p_user_id))) >= c_pair_limit THEN
    v_reason := 'pair_limit';
  ELSIF NOT extensions.ST_DWithin(v_target.geom, v_reply.geom, c_radius_m) THEN
    v_reason := 'too_far';
  END IF;

  INSERT INTO public.pick_confirmations (pick_id, confirmer_id, author_id, reply_pick_id, counted, reason)
  VALUES (p_target_id, p_user_id, v_target.user_id, p_reply_pick_id, v_reason IS NULL, v_reason);
  UPDATE public.mushroom_picks SET reply_to = p_target_id WHERE id = p_reply_pick_id;

  SELECT count(*) INTO v_count FROM public.pick_confirmations c WHERE c.pick_id = p_target_id AND c.counted;

  IF v_reason IS NULL THEN
    v_needed := CASE WHEN v_target.twin_alert THEN 2 ELSE 1 END;
    IF v_count >= v_needed AND v_target.verification_status = 'pending' THEN
      UPDATE public.mushroom_picks SET verification_status = 'verified', verified_by = p_user_id
      WHERE id = p_target_id;
      v_verified := true;
    END IF;
    -- бали: тому, хто підтвердив (+3, до 3 на добу), і автору (+2, до 10 на добу)
    IF (SELECT count(*) FROM public.rating_events e
        WHERE e.user_id = p_user_id AND e.reason = 'pick_confirm' AND e.created_at >= v_today_start) < c_confirmer_daily THEN
      INSERT INTO public.rating_events (user_id, delta, reason, pick_id)
      VALUES (p_user_id, 3, 'pick_confirm', p_reply_pick_id) ON CONFLICT DO NOTHING;
    END IF;
    IF (SELECT count(*) FROM public.rating_events e
        WHERE e.user_id = v_target.user_id AND e.reason = 'pick_confirmed' AND e.created_at >= v_today_start) < c_author_daily THEN
      INSERT INTO public.rating_events (user_id, delta, reason, pick_id)
      VALUES (v_target.user_id, 2, 'pick_confirmed', p_reply_pick_id) ON CONFLICT DO NOTHING;
    END IF;
  END IF;

  RETURN jsonb_build_object('ok', true, 'counted', v_reason IS NULL, 'reason', v_reason,
    'confirmations', v_count,
    'verified', v_verified OR (SELECT verification_status = 'verified' FROM public.mushroom_picks WHERE id = p_target_id));
END;
$$;
REVOKE ALL ON FUNCTION public.confirm_pick(UUID, UUID, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.confirm_pick(UUID, UUID, UUID) TO service_role;

-- ─── Точка стала публічною — поширення завершено ───────────────────────────
-- Повернули в приватні — друг її не бачить, доки автор не поділиться знову.
CREATE OR REPLACE FUNCTION public.revoke_shares_on_publish()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE public.point_shares SET revoked_at = now() WHERE pick_id = NEW.id AND revoked_at IS NULL;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION public.revoke_shares_on_publish() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS mushroom_picks_revoke_shares ON public.mushroom_picks;
CREATE TRIGGER mushroom_picks_revoke_shares
  AFTER UPDATE OF pick_type ON public.mushroom_picks
  FOR EACH ROW WHEN (OLD.pick_type = 'private' AND NEW.pick_type = 'public')
  EXECUTE FUNCTION public.revoke_shares_on_publish();

UPDATE public.point_shares s SET revoked_at = now()
FROM public.mushroom_picks p
WHERE p.id = s.pick_id AND p.pick_type = 'public' AND s.revoked_at IS NULL;
