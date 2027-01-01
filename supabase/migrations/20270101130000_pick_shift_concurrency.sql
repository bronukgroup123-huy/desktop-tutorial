-- ============================================================================
-- Одночасна публікація сусідніх знахідок — той самий результат, що й по черзі (ADR-018 §18.5, ADR-019 §19.6)
--   * v1-picks читає зсуви автора поруч, рахує показане місце й аж тоді записує точку; дві публікації в ту саму
--     мить не бачили одна одної й могли отримати різні зсуви замість спільного;
--   * тепер разом із точкою приходить і те, на що спирався розрахунок (p_shift_seen). Під блокуванням автора
--     база звіряє його з поточним станом; змінилося — нічого не записує, відповідає shift_changed, і функція рахує знову;
--   * без p_shift_seen (функція, яка ще працює під час оновлення) — як раніше, без звірки: публікація має працювати.
--     Гарантія діє, відколи оновлено всі функції; до того — лише для публікацій нової версії, зокрема після старої.
-- Показані місця чинних точок не змінюються. Ідемпотентна.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.pick_shift_seen_current(p_user_id UUID, p_seen JSONB)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p_seen IS NULL OR public.pick_neighbour_displays(
    p_user_id, (p_seen ->> 'lat')::double precision, (p_seen ->> 'lng')::double precision, (p_seen ->> 'pick_id')::uuid
  ) IS NOT DISTINCT FROM p_seen -> 'known';
$$;
COMMENT ON FUNCTION public.pick_shift_seen_current(UUID, JSONB)
  IS 'Чи не змінилися зсуви автора поруч, відколи функція рахувала показане місце (викликати під блокуванням автора)';
REVOKE ALL ON FUNCTION public.pick_shift_seen_current(UUID, JSONB) FROM PUBLIC, anon, authenticated, service_role;

-- Новий параметр — зі значенням за замовчуванням; стару сигнатуру прибираємо, інакше виклик без нього двозначний.
DROP FUNCTION IF EXISTS public.create_pick_guarded(uuid,uuid,uuid,double precision,double precision,text,text,text,text,jsonb,boolean,timestamptz,double precision,double precision);
CREATE OR REPLACE FUNCTION public.create_pick_guarded(
  p_id uuid,p_user_id uuid,p_client_id uuid,p_lat double precision,p_lng double precision,
  p_photo_path text,p_visibility text,p_species_id text,p_description text,p_ai_check jsonb,
  p_twin_alert boolean,p_captured_at timestamptz,p_display_lat double precision,p_display_lng double precision,
  p_shift_seen jsonb DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('create_pick:'||p_user_id::text,0));
  PERFORM 1 FROM public.users WHERE id=p_user_id FOR UPDATE;
  IF public.accessible_region_for_point(p_user_id,p_lat,p_lng) IS NULL THEN
    RETURN jsonb_build_object('allowed',false,'created',false,'code','outside_home_region','message','Точка поза доступними вам областями');
  END IF;
  IF p_visibility='public' AND NOT public.pick_shift_seen_current(p_user_id,p_shift_seen) THEN
    RETURN jsonb_build_object('allowed',false,'created',false,'code','shift_changed');
  END IF;
  RETURN public.create_pick(p_id,p_user_id,p_client_id,p_lat,p_lng,p_photo_path,p_visibility,p_species_id,p_description,p_ai_check,
    p_twin_alert,p_captured_at,p_display_lat,p_display_lng);
END;
$$;
REVOKE ALL ON FUNCTION public.create_pick_guarded(uuid,uuid,uuid,double precision,double precision,text,text,text,text,jsonb,boolean,timestamptz,double precision,double precision,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_pick_guarded(uuid,uuid,uuid,double precision,double precision,text,text,text,text,jsonb,boolean,timestamptz,double precision,double precision,jsonb) TO service_role;

DROP FUNCTION IF EXISTS public.update_pick_guarded(uuid,uuid,text,boolean,text,double precision,double precision,jsonb);
CREATE OR REPLACE FUNCTION public.update_pick_guarded(p_user_id uuid,p_pick_id uuid,p_visibility text,p_set_description boolean,p_description text,p_display_lat double precision,p_display_lng double precision,p_ai_check jsonb,p_shift_seen jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_pick public.mushroom_picks;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('create_pick:'||p_user_id::text,0));
  IF p_visibility='public' THEN
    SELECT * INTO v_pick FROM public.mushroom_picks WHERE id=p_pick_id AND user_id=p_user_id AND deleted_at IS NULL;
    IF FOUND AND v_pick.pick_type<>'public' AND public.accessible_region_for_point(p_user_id,extensions.ST_Y(v_pick.geom::extensions.geometry),extensions.ST_X(v_pick.geom::extensions.geometry)) IS NULL THEN
      RETURN jsonb_build_object('ok',false,'code','outside_home_region','message','Точка поза доступними областями');
    END IF;
    IF NOT public.pick_shift_seen_current(p_user_id,p_shift_seen) THEN
      RETURN jsonb_build_object('ok',false,'code','shift_changed');
    END IF;
  END IF;
  RETURN public.update_pick(p_user_id,p_pick_id,p_visibility,p_set_description,p_description,p_display_lat,p_display_lng,p_ai_check);
END;
$$;
REVOKE ALL ON FUNCTION public.update_pick_guarded(uuid,uuid,text,boolean,text,double precision,double precision,jsonb,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.update_pick_guarded(uuid,uuid,text,boolean,text,double precision,double precision,jsonb,jsonb) TO service_role;
