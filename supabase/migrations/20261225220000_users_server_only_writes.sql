-- ============================================================================
-- Профіль (public.users) змінює лише сервер
-- ============================================================================
-- Застосунок ніколи не пише в таблицю напряму: усі зміни профілю йдуть через v1-me,
-- рейтинг і спори — через журнали (rating_events, spores_ledger). Права та політика запису
-- для клієнтських ролей лишилися з першої версії схеми й більше не потрібні.
--
-- Не змінюється:
--   * читання власного рядка (users_self_read);
--   * service_role (Edge Functions), SECURITY DEFINER функції, тригери та cron;
--   * дані в таблиці.
--
-- Відкат (лише якщо зламався сервер, а не клієнт): GRANT UPDATE на конкретні колонки, не на таблицю.

REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
  ON public.users FROM PUBLIC, anon, authenticated;

DROP POLICY IF EXISTS users_self_update ON public.users;
