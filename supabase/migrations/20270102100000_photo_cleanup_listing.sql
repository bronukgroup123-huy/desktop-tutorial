-- ============================================================================
-- Прибирання фото: список файлів, місце зупинки й звіт веде база (B3.0b)
--   * досі функція щоразу перебирала теки сховища від першої й зупинялась на межі, тож до останніх могла не дійти
--     ніколи; тепер отримує сторінками лише файли без живої знахідки й наступного разу продовжує з місця зупинки;
--   * місце зупинки — службовий номер файла у сховищі: ні шляху, ні номера людини не зберігаємо;
--   * рядок звіту є від початку запуску й оновлюється після кожної сторінки: перерваний запуск видно як незавершений;
--   * одночасно працює один запуск; перерваний звільняє місце за 3 хвилини.
-- Вік, стан точки й власника та останню перевірку перед видаленням, як і раніше, робить функція. Режим лишається
-- `dry_run`, доки власник його не змінить. Адитивна: попередня версія функції працює й після цієї міграції.
-- ============================================================================

-- Пошук знахідки за файлом: цей список і перевірка перед кожним видаленням.
CREATE INDEX IF NOT EXISTS mushroom_picks_photo_url_idx ON public.mushroom_picks (photo_url) WHERE photo_url IS NOT NULL;

ALTER TABLE public.photo_cleanup_runs
  ADD COLUMN IF NOT EXISTS resumed BOOLEAN,
  ADD COLUMN IF NOT EXISTS stopped_by TEXT
    CONSTRAINT photo_cleanup_runs_stopped_by_check CHECK (stopped_by IN ('end', 'objects', 'deletions', 'time', 'error'));
COMMENT ON COLUMN public.photo_cleanup_runs.resumed IS
  'true — запуск продовжив попередній огляд; NULL — звіт попередньої версії функції.';
COMMENT ON COLUMN public.photo_cleanup_runs.stopped_by IS
  'Чому запуск закінчився: end — дійшов до останнього файла. NULL при resumed IS NOT NULL — ще триває або перерваний.';

CREATE TABLE IF NOT EXISTS public.photo_cleanup_state (
  singleton BOOLEAN PRIMARY KEY DEFAULT true CHECK (singleton),
  run_id BIGINT,
  leased_until TIMESTAMPTZ,
  after_object UUID,
  pass_started_at TIMESTAMPTZ,
  pass_finished_at TIMESTAMPTZ
);
INSERT INTO public.photo_cleanup_state (singleton) VALUES (true) ON CONFLICT DO NOTHING;
COMMENT ON TABLE public.photo_cleanup_state IS
  'Один рядок: хто зараз прибирає, після якого файла продовжити, коли почато й закінчено останній повний огляд. Без шляхів і людей.';
ALTER TABLE public.photo_cleanup_state ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.photo_cleanup_state FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.photo_cleanup_state FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.photo_cleanup_state TO service_role;

CREATE OR REPLACE FUNCTION public.photo_cleanup_objects(p_after UUID, p_limit INT)
RETURNS TABLE (id UUID, name TEXT, size JSONB, created_at TIMESTAMPTZ, updated_at TIMESTAMPTZ)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT o.id, o.name, o.metadata -> 'size', o.created_at, o.updated_at
  FROM storage.objects o
  WHERE o.bucket_id = 'mushroom-photos'
    AND (p_after IS NULL OR o.id > p_after)
    AND NOT EXISTS (
      SELECT 1 FROM public.mushroom_picks p WHERE p.photo_url = o.name AND p.deleted_at IS NULL)
  ORDER BY o.id
  LIMIT least(greatest(coalesce(p_limit, 0), 0), 1000);
$$;
COMMENT ON FUNCTION public.photo_cleanup_objects(UUID, INT) IS
  'Файли mushroom-photos без живої знахідки, за номером після p_after; лише для v1-photo-cleanup.';

-- Почати запуск: рядок звіту й місце, з якого продовжити. Порожньо — інший запуск ще працює.
CREATE OR REPLACE FUNCTION public.photo_cleanup_begin(p_mode TEXT, p_cutoff TIMESTAMPTZ)
RETURNS TABLE (run_id BIGINT, after_object UUID)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  s public.photo_cleanup_state;
  v_run BIGINT;
BEGIN
  SELECT * INTO STRICT s FROM public.photo_cleanup_state t WHERE t.singleton FOR UPDATE;
  IF s.leased_until > now() THEN RETURN; END IF;
  INSERT INTO public.photo_cleanup_runs (
    mode, cutoff_at, scanned_objects, eligible_objects, referenced_objects, candidate_objects, candidate_bytes,
    truncated, resumed)
  VALUES (p_mode, p_cutoff, 0, 0, 0, 0, 0, true, s.after_object IS NOT NULL)
  RETURNING id INTO v_run;
  -- Сервер обриває функцію приблизно після 150 с, тож за 3 хвилини вона вже точно не працює.
  UPDATE public.photo_cleanup_state t
  SET run_id = v_run, leased_until = now() + interval '3 minutes',
      pass_started_at = CASE WHEN s.after_object IS NULL THEN now() ELSE s.pass_started_at END
  WHERE t.singleton;
  RETURN QUERY SELECT v_run, s.after_object;
END;
$$;

-- Зберегти зроблене: підсумок від початку запуску й місце зупинки — разом. `p_stopped_by` закінчує запуск.
-- false — запуск уже закінчено або його місце зайняв інший: нічого не змінено.
CREATE OR REPLACE FUNCTION public.photo_cleanup_save(p_run BIGINT, p_after UUID, p_summary JSONB, p_stopped_by TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_end CONSTANT BOOLEAN := p_stopped_by IS NOT DISTINCT FROM 'end';
BEGIN
  PERFORM 1 FROM public.photo_cleanup_state t
  WHERE t.singleton AND t.run_id = p_run AND t.leased_until IS NOT NULL FOR UPDATE;
  IF NOT FOUND THEN
    -- Повтор того самого завершення, коли відповідь загубилась, — успіх.
    RETURN EXISTS (
      SELECT 1 FROM public.photo_cleanup_state t JOIN public.photo_cleanup_runs r ON r.id = t.run_id
      WHERE t.singleton AND t.run_id = p_run AND r.stopped_by = p_stopped_by);
  END IF;
  UPDATE public.photo_cleanup_runs r
  SET (scanned_objects, eligible_objects, referenced_objects, candidate_objects, candidate_bytes,
       candidate_drafts, candidate_pick_photos, candidate_orphans,
       deleted_objects, deleted_drafts, deleted_pick_photos, deleted_orphans, deleted_bytes,
       skipped_live_reference, failed_deletions) = (
        SELECT x.scanned_objects, x.eligible_objects, x.referenced_objects, x.candidate_objects, x.candidate_bytes,
               x.candidate_drafts, x.candidate_pick_photos, x.candidate_orphans,
               x.deleted_objects, x.deleted_drafts, x.deleted_pick_photos, x.deleted_orphans, x.deleted_bytes,
               x.skipped_live_reference, x.failed_deletions
        FROM jsonb_populate_record(NULL::public.photo_cleanup_runs, p_summary) x),
      truncated = NOT v_end,
      stopped_by = p_stopped_by
  WHERE r.id = p_run;
  UPDATE public.photo_cleanup_state t
  SET after_object = CASE WHEN v_end THEN NULL ELSE p_after END,
      leased_until = CASE WHEN p_stopped_by IS NULL THEN t.leased_until END,
      pass_finished_at = CASE WHEN v_end THEN now() ELSE t.pass_finished_at END
  WHERE t.singleton;
  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION public.photo_cleanup_objects(UUID, INT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.photo_cleanup_begin(TEXT, TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.photo_cleanup_save(BIGINT, UUID, JSONB, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.photo_cleanup_objects(UUID, INT) TO service_role;
GRANT EXECUTE ON FUNCTION public.photo_cleanup_begin(TEXT, TIMESTAMPTZ) TO service_role;
GRANT EXECUTE ON FUNCTION public.photo_cleanup_save(BIGINT, UUID, JSONB, TEXT) TO service_role;
