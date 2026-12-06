-- ============================================================================
-- Зміна області до завантаження офлайн карти (рішення PO 2026-12-06, ADR-016 §16.4.5)
--
-- Поки людина жодного разу не завантажила офлайн карту (немає download_events з item = 'basemap'),
-- область можна змінювати вільно; такі зміни пишуться в журнал із source = 'before_map'.
-- Обмеження ADR-016 (виправлення за 24 год, Pro, підтримка) діють після першого завантаження.
-- Рішення ухвалює v1-me (decideRegionChange); тут — лише нове допустиме значення.
-- ============================================================================

ALTER TABLE public.region_change_log DROP CONSTRAINT IF EXISTS region_change_log_source_check;
ALTER TABLE public.region_change_log ADD CONSTRAINT region_change_log_source_check
  CHECK (source IN ('onboarding', 'before_map', 'onboarding_fix', 'pro', 'support', 'legacy'));

COMMENT ON COLUMN public.region_change_log.source IS
  'onboarding — перший вибір; before_map — зміна до першого завантаження офлайн карти; '
  'onboarding_fix — виправлення за 24 год; pro — зміна в Pro; support — через підтримку; legacy — старі записи';
