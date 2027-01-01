-- ============================================================================
-- Tests for 20261225220000_users_server_only_writes.sql
-- ============================================================================
-- Профіль змінює лише сервер (Thin Client): клієнтські ролі не мають права запису
-- в public.users — ні на таблицю, ні на окрему колонку; service_role працює як раніше.

BEGIN;

DO $$
DECLARE
  bad TEXT;
BEGIN
  -- 1. Права на таблицю
  SELECT string_agg(r || '.' || p, ', ') INTO bad
  FROM unnest(ARRAY['anon', 'authenticated']) r,
       unnest(ARRAY['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) p
  WHERE has_table_privilege(r, 'public.users', p);
  IF bad IS NOT NULL THEN
    RAISE EXCEPTION 'client roles can write public.users: %', bad;
  END IF;

  -- 2. Права на колонки (зокрема на нові, яких ще немає сьогодні)
  SELECT string_agg(r || '.' || a.attname || '.' || p, ', ') INTO bad
  FROM unnest(ARRAY['anon', 'authenticated']) r,
       unnest(ARRAY['INSERT', 'UPDATE']) p,
       pg_attribute a
  WHERE a.attrelid = 'public.users'::regclass AND a.attnum > 0 AND NOT a.attisdropped
    AND has_column_privilege(r, a.attrelid, a.attnum, p);
  IF bad IS NOT NULL THEN
    RAISE EXCEPTION 'client roles can write columns of public.users: %', bad;
  END IF;

  -- 3. Немає політики, яка дозволила б запис, якщо право колись повернуть
  SELECT string_agg(policyname, ', ') INTO bad
  FROM pg_policies
  WHERE schemaname = 'public' AND tablename = 'users' AND cmd <> 'SELECT';
  IF bad IS NOT NULL THEN
    RAISE EXCEPTION 'write policies on public.users: %', bad;
  END IF;
END $$;

INSERT INTO auth.users (id, email, aud, role)
VALUES ('00000000-0000-4000-8000-00000000a017', 'users-write@example.test', 'authenticated', 'authenticated');

-- 4. Власник читає свій рядок, але змінити його напряму не може
SELECT set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-00000000a017","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

DO $$
DECLARE
  stmt TEXT;
BEGIN
  IF (SELECT count(*) FROM public.users) IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'owner must read exactly own row';
  END IF;

  FOREACH stmt IN ARRAY ARRAY[
    'UPDATE public.users SET rating = 5000 WHERE id = auth.uid()',
    'UPDATE public.users SET name = ''Тест'' WHERE id = auth.uid()',
    'INSERT INTO public.users (id) VALUES (gen_random_uuid())',
    'DELETE FROM public.users WHERE id = auth.uid()'
  ] LOOP
    BEGIN
      EXECUTE stmt;
    EXCEPTION WHEN insufficient_privilege THEN
      CONTINUE;
    END;
    RAISE EXCEPTION 'direct write must be denied: %', stmt;
  END LOOP;
END $$;

-- 5. Сервер (service_role) змінює профіль, як і раніше; журнал оновлює рейтинг
SET LOCAL ROLE service_role;

DO $$
DECLARE
  uid CONSTANT UUID := '00000000-0000-4000-8000-00000000a017';
BEGIN
  UPDATE public.users SET name = 'Тест' WHERE id = uid;
  INSERT INTO public.rating_events (user_id, delta, reason) VALUES (uid, 5, 'pick_exif');
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE id = uid AND name = 'Тест' AND rating = 5) THEN
    RAISE EXCEPTION 'service_role must update the profile and the rating ledger must apply';
  END IF;
  RAISE NOTICE '✅ users_write_access: all checks passed';
END $$;

ROLLBACK;
