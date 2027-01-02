-- Чи доходять завдання розкладу бази до функцій сервера. Лише читання; ключів, адрес і даних людей не показує.
-- Запускає власник: Supabase → SQL Editor → New query → Run. Результат — одна таблиця.
WITH cfg AS (SELECT url, service_key FROM public.guardian_fn_config())
SELECT 1 AS n, 'Адреса сервера' AS що,
  CASE WHEN url IS NULL THEN 'НЕМАЄ' WHEN url ~ '^https://[a-z0-9]{20}\.supabase\.co$' THEN 'добре' ELSE 'неправильний вигляд' END AS стан
FROM cfg
UNION ALL
SELECT 2, 'Ключ сервера',
  CASE WHEN service_key IS NULL THEN 'НЕМАЄ' WHEN service_key LIKE 'eyJ%' THEN 'є, старого типу'
       WHEN service_key LIKE 'sb\_secret\_%' THEN 'є, нового типу' ELSE 'неправильний вигляд' END
FROM cfg
UNION ALL
SELECT 3, 'Розклад ' || j.jobname,
  CASE WHEN j.active THEN 'увімкнено' ELSE 'ВИМКНЕНО' END || ', останній запуск: '
  || coalesce((SELECT to_char(d.start_time AT TIME ZONE 'Europe/Kyiv', 'DD.MM HH24:MI') || ' ' || d.status
               FROM cron.job_run_details d WHERE d.jobid = j.jobid ORDER BY d.start_time DESC LIMIT 1), 'не було')
FROM cron.job j
WHERE j.jobname IN ('v1-guardian-tick', 'wave-alerts', 'billing-reconcile', 'photo-cleanup')
UNION ALL
SELECT 4, 'Відповіді функцій за останні години: '
  || coalesce(r.status_code::text, CASE WHEN r.timed_out THEN 'час вийшов' ELSE 'помилка зв''язку' END),
  count(*) || ', остання: ' || to_char(max(r.created) AT TIME ZONE 'Europe/Kyiv', 'DD.MM HH24:MI')
FROM net._http_response r GROUP BY r.status_code, r.timed_out
UNION ALL
SELECT 5, 'Запитів у черзі', count(*)::text FROM net.http_request_queue
ORDER BY 1, 2;
