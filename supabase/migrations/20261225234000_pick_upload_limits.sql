-- ============================================================================
-- Фото знахідок: запис лише за підписаним посиланням сервера (ADR-002)
--   * клієнт не пише, не змінює й не видаляє файли bucket `mushroom-photos` напряму
--     (підписане посилання й сервер політик не потребують); читання своїх чернеток — як було;
--   * одна людина отримує посилання не більше ніж на 30 різних файлів за 24 години.
-- Наявні файли не змінюються. Ідемпотентна.
-- ============================================================================

DROP POLICY IF EXISTS "mushroom_photos_insert_own" ON storage.objects;
DROP POLICY IF EXISTS "mushroom_photos_update_own" ON storage.objects;
DROP POLICY IF EXISTS "mushroom_photos_delete_own" ON storage.objects;

CREATE TABLE IF NOT EXISTS public.pick_upload_grants (
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  path TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, path)
);
COMMENT ON TABLE public.pick_upload_grants IS 'Видані за добу посилання на завантаження фото (ліміт на користувача).';
ALTER TABLE public.pick_upload_grants ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pick_upload_grants FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, DELETE ON public.pick_upload_grants TO service_role;

-- true — посилання можна видати. Повтор для того самого файлу (офлайн-черга) ліміту не витрачає.
CREATE OR REPLACE FUNCTION public.take_pick_upload(p_user_id UUID, p_path TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  c_daily CONSTANT INT := 30;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('pick_upload:' || p_user_id::TEXT, 0));
  DELETE FROM public.pick_upload_grants WHERE user_id = p_user_id AND created_at <= now() - INTERVAL '24 hours';
  IF EXISTS (SELECT 1 FROM public.pick_upload_grants WHERE user_id = p_user_id AND path = p_path) THEN
    RETURN true;
  END IF;
  IF (SELECT count(*) FROM public.pick_upload_grants WHERE user_id = p_user_id) >= c_daily THEN
    RETURN false;
  END IF;
  INSERT INTO public.pick_upload_grants (user_id, path) VALUES (p_user_id, p_path);
  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION public.take_pick_upload(UUID, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.take_pick_upload(UUID, TEXT) TO service_role;
