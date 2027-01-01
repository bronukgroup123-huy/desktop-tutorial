-- Email не стає ім'ям профілю, яке бачать друзі й Наглядачі (міграція 20261228141000).
BEGIN;
INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
  ('e5000000-0000-4000-8000-000000000001', 'noname@test.local', '{}'),
  ('e5000000-0000-4000-8000-000000000002', 'samename@test.local', '{"name":"Old.Address@test.local"}'),
  ('e5000000-0000-4000-8000-000000000003', 'olena@test.local', '{"name":"Олена"}');
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.users WHERE id::text LIKE 'e5000000-%' AND name LIKE '%@%') THEN RAISE EXCEPTION 'FAIL 1: email став ім''ям'; END IF;
  IF (SELECT name FROM public.users WHERE id = 'e5000000-0000-4000-8000-000000000003') IS DISTINCT FROM 'Олена' THEN RAISE EXCEPTION 'FAIL 2'; END IF;
  IF (SELECT count(*) FROM public.users WHERE id::text LIKE 'e5000000-%' AND email IS NOT NULL) IS DISTINCT FROM 3 THEN RAISE EXCEPTION 'FAIL 3'; END IF;
  RAISE NOTICE 'OK email не стає ім''ям';
END $$;
ROLLBACK;
