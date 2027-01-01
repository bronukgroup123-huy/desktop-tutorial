-- ============================================================================
-- Прибирання фото: список файлів дає база (B3.0b)
--   * досі функція щоразу перебирала теки сховища від першої й зупинялась на межі, тож до останніх могла не дійти
--     ніколи; тепер отримує сторінками лише файли без живої знахідки — решту відсіює база;
--   * це лише читання: вік, стан точки й власника та останню перевірку перед видаленням, як і раніше, робить
--     функція. Режим лишається `dry_run`, доки власник його не змінить.
-- Адитивна й ідемпотентна; наявні дані не змінюються.
-- ============================================================================

-- Пошук знахідки за файлом: цей список і перевірка перед кожним видаленням.
CREATE INDEX IF NOT EXISTS mushroom_picks_photo_url_idx ON public.mushroom_picks (photo_url) WHERE photo_url IS NOT NULL;

CREATE OR REPLACE FUNCTION public.photo_cleanup_objects(p_after TEXT, p_limit INT)
RETURNS TABLE (name TEXT, size JSONB, created_at TIMESTAMPTZ, updated_at TIMESTAMPTZ)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT o.name, o.metadata -> 'size', o.created_at, o.updated_at
  FROM storage.objects o
  WHERE o.bucket_id = 'mushroom-photos'
    AND o.name COLLATE "C" > coalesce(p_after, '')
    AND NOT EXISTS (
      SELECT 1 FROM public.mushroom_picks p WHERE p.photo_url = o.name AND p.deleted_at IS NULL)
  ORDER BY o.name COLLATE "C"
  LIMIT least(greatest(coalesce(p_limit, 0), 0), 1000);
$$;
COMMENT ON FUNCTION public.photo_cleanup_objects(TEXT, INT) IS
  'Файли mushroom-photos без живої знахідки, за назвою після p_after; лише для v1-photo-cleanup.';
REVOKE ALL ON FUNCTION public.photo_cleanup_objects(TEXT, INT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.photo_cleanup_objects(TEXT, INT) TO service_role;
