-- ============================================================================
-- B9.6: значки точок у продаж (картинки від PO 2026-12-06)
--  * 5 значків — у продаж за «спори».
--  * Карта (get_picks_map) віддає `marker_item` — вибраний значок АВТОРА точки, лише для приватних
--    точок, які бачить сам автор або друг, з яким автор поділився (B9.4). Публічні точки — стандартні
--    (колір за статусом перевірки), чужі — без значка. Вимкнений товар не показується.
-- ============================================================================

UPDATE public.shop_items SET enabled = true
WHERE id IN ('marker_red', 'marker_blue', 'marker_porcini', 'marker_chanterelle', 'marker_gold');

CREATE OR REPLACE FUNCTION public.get_picks_map(
  p_user_id UUID,
  p_region_id INT,
  p_min_lng DOUBLE PRECISION DEFAULT NULL,
  p_min_lat DOUBLE PRECISION DEFAULT NULL,
  p_max_lng DOUBLE PRECISION DEFAULT NULL,
  p_max_lat DOUBLE PRECISION DEFAULT NULL,
  p_include_private BOOLEAN DEFAULT false,
  p_limit INT DEFAULT 500
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH region AS (
    SELECT r.polygon FROM public.regions r WHERE r.id = p_region_id
  ),
  bbox AS (
    SELECT CASE WHEN p_min_lng IS NULL THEN NULL
      ELSE extensions.ST_MakeEnvelope(p_min_lng, p_min_lat, p_max_lng, p_max_lat, 4326) END AS env
  ),
  shown AS (
    -- Місце, яке бачить саме цей користувач: своє й поширене мені — точне, чуже публічне — зсунуте.
    SELECT
      p.id, p.user_id, p.pick_type, p.verification_status, p.species_id, p.created_at,
      (p.user_id = p_user_id) AS is_mine,
      sh.from_handle,
      CASE WHEN p.user_id = p_user_id OR sh.from_handle IS NOT NULL THEN p.geom ELSE p.display_geom END
        ::extensions.geometry AS place
    FROM public.mushroom_picks p
    LEFT JOIN LATERAL (
      SELECT u.handle AS from_handle
      FROM public.point_shares s JOIN public.users u ON u.id = s.owner_id
      WHERE s.pick_id = p.id AND s.recipient_id = p_user_id AND s.revoked_at IS NULL
        AND p.pick_type = 'private' AND public.are_friends(s.owner_id, s.recipient_id)
      LIMIT 1
    ) sh ON true
    WHERE p.deleted_at IS NULL
      AND (
        (p.user_id = p_user_id AND (p.pick_type = 'public' OR p_include_private))
        OR (p.user_id <> p_user_id AND p.pick_type = 'public' AND p.verification_status <> 'rejected')
        OR (p.user_id <> p_user_id AND sh.from_handle IS NOT NULL)
      )
  ),
  picked AS (
    SELECT s.*
    FROM shown s, region, bbox
    WHERE s.place IS NOT NULL
      AND extensions.ST_Intersects(region.polygon, s.place)
      AND (bbox.env IS NULL OR s.place OPERATOR(extensions.&&) bbox.env)
    ORDER BY s.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 500), 1), 2000) + 1
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', k.id,
    'lat', extensions.ST_Y(k.place),
    'lng', extensions.ST_X(k.place),
    'is_exact', k.is_mine OR k.from_handle IS NOT NULL,
    'is_mine', k.is_mine,
    'pick_type', k.pick_type,
    'verification_status', k.verification_status,
    'species_id', k.species_id,
    'name_ua', c.name_ua,
    'shared_from', k.from_handle,
    'marker_item', mk.item_id
  ) ORDER BY k.created_at DESC), '[]'::jsonb)
  FROM picked k
  LEFT JOIN public.mushroom_catalog c ON c.id = k.species_id
  -- значок автора: лише приватна точка, своя або поширена мені
  LEFT JOIN LATERAL (
    SELECT e.item_id
    FROM public.user_equipped e JOIN public.shop_items i ON i.id = e.item_id AND i.enabled
    WHERE e.user_id = k.user_id AND e.kind = 'pick_marker'
      AND k.pick_type = 'private' AND (k.is_mine OR k.from_handle IS NOT NULL)
  ) mk ON true;
$$;
