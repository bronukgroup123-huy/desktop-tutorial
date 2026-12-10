-- ============================================================================
-- Зміна області без офлайн карти на телефоні (рішення PO 2026-12-10, ADR-016 §16.4.6)
--
-- Карту вже колись завантажували (download_events, item = 'basemap'), але на телефоні, з якого
-- запит, її немає — перевстановлення застосунку або новий телефон. Тоді область можна змінити
-- раз на 30 днів; такі зміни пишуться з source = 'no_local_map'. Рішення ухвалює v1-me
-- (decideRegionChange); тут — лише нове допустиме значення.
-- ============================================================================

ALTER TABLE public.region_change_log DROP CONSTRAINT IF EXISTS region_change_log_source_check;
ALTER TABLE public.region_change_log ADD CONSTRAINT region_change_log_source_check
  CHECK (source IN ('onboarding', 'before_map', 'no_local_map', 'onboarding_fix', 'pro', 'support', 'legacy'));

COMMENT ON COLUMN public.region_change_log.source IS
  'onboarding — перший вибір; before_map — зміна до першого завантаження офлайн карти; '
  'no_local_map — зміна без офлайн карти на телефоні (раз на 30 днів); '
  'onboarding_fix — виправлення за 24 год; pro — зміна в Pro; support — через підтримку; legacy — старі записи';
