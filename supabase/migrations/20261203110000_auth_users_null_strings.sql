-- ============================================================================
-- OPS-003: Auth admin «список користувачів» → 500 «Database error finding users»
--
-- Причина: міграція 20260912000013_demo_guardian вставила в auth.users рядок лише з id — текстові поля
-- (aud, role, токени підтвердження/відновлення/зміни пошти й телефону) лишилися NULL. Auth (GoTrue) читає їх
-- як рядки й на NULL падає, тож список користувачів в адмінці й Production Smoke Test не працюють.
--
-- Виправлення: NULL → '' лише в тих текстових полях, де Auth сам пише порожній рядок. Нічого не видаляється
-- (демо-користувача й дані Guardian v0 не чіпаємо — BLK-009). Порожні токени не збігаються з жодним
-- справжнім (часткові унікальні індекси Auth їх не індексують), вхід за ними неможливий.
-- Колонки беремо лише ті, що є (локальна тестова схема auth спрощена).
-- ============================================================================

DO $$
DECLARE
  c TEXT;
  n BIGINT;
BEGIN
  FOREACH c IN ARRAY ARRAY[
    'aud', 'role', 'encrypted_password',
    'confirmation_token', 'recovery_token', 'email_change_token_new', 'email_change_token_current',
    'email_change', 'phone_change', 'phone_change_token', 'reauthentication_token'
  ] LOOP
    IF EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'auth' AND table_name = 'users' AND column_name = c
        AND data_type IN ('text', 'character varying') AND is_generated = 'NEVER'
    ) THEN
      EXECUTE format('UPDATE auth.users SET %I = '''' WHERE %I IS NULL', c, c);
      GET DIAGNOSTICS n = ROW_COUNT;
      IF n > 0 THEN RAISE NOTICE 'auth.users.%: NULL → '''' у % рядк.', c, n; END IF;
    END IF;
  END LOOP;
END $$;
