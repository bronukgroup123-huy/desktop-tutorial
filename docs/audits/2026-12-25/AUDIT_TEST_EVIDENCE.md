# Результати перевірок

[До підсумку](./AUDIT_SUMMARY.md) · 25.12.2026 · [`da40a9e`](https://github.com/bronukgroup123-huy/desktop-tutorial/commit/da40a9e04801c7f2d9878f85e0a4651dd29bc654)

Результати нижче належать ревізії `da40a9e04801c7f2d9878f85e0a4651dd29bc654`. Запуски PR із документацією мають інший SHA.

## GitHub Actions

| Запуск | Що підтверджено | Межі висновку |
|---|---|---|
| [Tests](https://github.com/bronukgroup123-huy/desktop-tutorial/actions/runs/51785233447) | Flutter analyze без зауважень, 974 тести Flutter та 646 Deno успішні. 98 міграцій, 42 SQL-файли | Чиста БД у CI. Повторні прогони Deno зі зміщенням дати не додаються до кількості унікальних тестів |
| [Integration](https://github.com/bronukgroup123-huy/desktop-tutorial/actions/runs/51785233537) | 25 успішних викликів v1 на локальному Supabase | 14 різних пар HTTP-метод і шлях. Випадки з різними ролями враховано окремо в 25 викликах |
| [Android test APK](https://github.com/bronukgroup123-huy/desktop-tutorial/actions/runs/51785233528) | Успішна тестова збірка APK | Потрібні окремі докази для магазинного AAB і приймання повідомлень |
| [Security](https://github.com/bronukgroup123-huy/desktop-tutorial/actions/runs/51785233452) | Перевірка Gitleaks завершилась успішно | Висновок обмежений налаштуваннями цього запуску |

Flutter 3.47.9, Deno 2.9.10, Supabase CLI 2.1.4. Інформаційний прогін Flutter із літньою датою не виконувався на цьому push. Два завдання перевірки кешу мали статус skipped.

## Локальні перевірки під час аудиту

| Команда | Результат |
|---|---|
| `node --test scripts/ci/check-android-signing.test.mjs scripts/ci/check-edge-auth-matrix.test.mjs scripts/ci/check-flutter-openapi-models.test.mjs scripts/ci/check-workflow-permissions.test.mjs` | 103 з 103, exit 0 |
| `node scripts/ci/check-flutter-openapi-models.mjs` | 18 моделей, exit 0 |
| `node scripts/ci/check-android-signing.mjs` | Перевірено розділення підписів, exit 0 |
| `node scripts/ci/check-edge-auth-matrix.mjs` | 17 функцій, exit 0 |
| `node scripts/ci/check-workflow-permissions.mjs` | 18 workflow, exit 0 |
| `python scripts/ci/test_android_auth_backup.py` | 2 з 2, exit 0 |

На окремій копії чотирьох наборів прогнозу під Node виконано 56 адаптованих тестів. Вони доповнюють основний прогін Deno. Результати не підсумовуються з CI.

Окремо виконано 10 авторських перевірок структури вихідних файлів і спрощених моделей. Дві контрольні перевірки пройшли, вісім показали невідповідності запропонованим критеріям. Одна з восьми включає два підвипадки. Ці перевірки не виконували Dart, SQL чи ONNX. Для переходу від спостереження до приймання потрібні [регресійні тести в цільових середовищах](./AUDIT_REMEDIATION_PLAN.md).

## Обмеження

Під час аудиту локально не запускались Flutter, Deno й повний Supabase. Їхні показники взято з наведених журналів CI. Реальні SOS, оплати, зміни даних користувачів і випуски не виконувались. Активні перевірки захисту живих систем не проводилися.
