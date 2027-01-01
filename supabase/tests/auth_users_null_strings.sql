-- ============================================================================
-- OPS-003 (регресія): після міграцій у auth.users немає NULL у текстових полях, які Auth читає як рядки
-- (інакше Auth admin «список користувачів» → 500 «Database error finding users»).
-- Перевіряє рядки, створені міграціями (демо-користувач 20260912000013), до того як тести вставлять свої.
-- ============================================================================
DO $$
DECLARE
  c TEXT;
  n BIGINT;
  bad TEXT := '';
BEGIN
  FOREACH c IN ARRAY ARRAY[
    'aud', 'role', 'encrypted_password',
    'confirmation_token', 'recovery_token', 'email_change_token_new', 'email_change_token_current',
    'email_change', 'phone_change', 'phone_change_token', 'reauthentication_token'
  ] LOOP
    IF EXISTS (SELECT 1 FROM information_schema.columns
               WHERE table_schema = 'auth' AND table_name = 'users' AND column_name = c) THEN
      EXECUTE format('SELECT count(*) FROM auth.users WHERE %I IS NULL', c) INTO n;
      IF n > 0 THEN bad := bad || format(' %s=%s', c, n); END IF;
    END IF;
  END LOOP;
  IF bad IS DISTINCT FROM '' THEN RAISE EXCEPTION 'FAIL auth.users має NULL у текстових полях:%', bad; END IF;
  IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = '00000000-0000-0000-0000-0000000000d1') THEN
    RAISE EXCEPTION 'FAIL демо-користувача немає — тест нічого не перевіряє';
  END IF;
  RAISE NOTICE 'OK auth.users: без NULL у текстових полях Auth';
END $$;
