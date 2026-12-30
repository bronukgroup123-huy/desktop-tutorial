-- ============================================================================
-- Перегляд фото, прихованих після скарг, — для власника, у SQL Editor (кроки: docs/agent/HIDDEN_PHOTOS.md)
--   SELECT * FROM public.hidden_pick_photos();              -- що приховано й чому
--   SELECT public.restore_pick_photo('<id точки>');         -- фото чесне: повернути
-- Без координат, імен і тих, хто скаржився. Старі скарги повернуте фото вдруге не сховають.
-- ============================================================================

CREATE FUNCTION public.hidden_pick_photos()
RETURNS TABLE (pick_id UUID, photo TEXT, species TEXT, hidden_at TIMESTAMPTZ, reasons JSONB)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p.id, p.photo_url, p.species_id, p.photo_hidden_at,
    (SELECT jsonb_object_agg(g.reason, g.n) FROM (
      SELECT r.reason, count(*) AS n FROM public.pick_photo_reports r
      WHERE r.pick_id = p.id AND r.created_at > coalesce(p.photo_cleared_at, '-infinity')
      GROUP BY r.reason) g)
  FROM public.mushroom_picks p
  WHERE p.photo_hidden_at IS NOT NULL AND p.deleted_at IS NULL
  ORDER BY p.photo_hidden_at;
$$;

-- true — фото повернуто; false — воно й не було приховане (або точку видалено).
CREATE FUNCTION public.restore_pick_photo(p_pick_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE public.mushroom_picks SET photo_hidden_at = NULL, photo_cleared_at = clock_timestamp()
  WHERE id = p_pick_id AND photo_hidden_at IS NOT NULL AND deleted_at IS NULL;
  RETURN FOUND;
END;
$$;

REVOKE ALL ON FUNCTION public.hidden_pick_photos(), public.restore_pick_photo(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.hidden_pick_photos(), public.restore_pick_photo(UUID) TO service_role;
