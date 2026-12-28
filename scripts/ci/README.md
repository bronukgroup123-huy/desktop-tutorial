# Перевірки CI

Правила з цих файлів виконує `.github/workflows/test.yml`; порушення — червоний CI.

## Точні версії
| Що | Де зафіксовано | Як оновити |
|---|---|---|
| Дії GitHub | SHA з приміткою `# vN` у процесах і `REVIEWED_ACTIONS` у `check-workflow-permissions.mjs` | Змінити SHA в обох місцях; PR Dependabot сам змінює лише процеси, тож без другої правки він червоний |
| Пакети серверних функцій | точна версія в `import` (`npm:zod@4.6.7`) і `deno.lock` | Змінити версію в `import`, потім команда нижче |
| Скрипти Deno | `deno.lock` поруч зі скриптами (`forests`, `trails`, `season_replay`) | `deno cache --config deno.json --frozen=false *.ts` у теці скрипта |
| Образи Docker | `образ:тег@sha256:…` у процесах | Змінити тег і хеш разом (`docker buildx imagetools inspect образ:тег`) |
| Пакети Python | `==` у `pip install` або `requirements.txt` | Змінити версію й запустити процес вручну на гілці |

```bash
DENO_NO_PACKAGE_JSON=1 deno cache --node-modules-dir=none --lock=deno.lock --frozen=false \
  supabase/functions/*/index.ts $(find supabase -name '*.test.ts') scripts/ci/integration/v1-smoke.ts
```

Версії в `import` отримує і production: функції збирає `supabase functions deploy`. Непрямі залежності він бере сам,
`deno.lock` їх фіксує лише для тестів.

Зміна файлу `ai-model.yml`, `catalog.yml` або `twin-photos.yml` сама нічого не збирає й не публікує: після правки
запустіть процес вручну. Нова публікація моделі означає повторне завантаження 306 МБ на кожному телефоні.

## Сканери
`security.yml`: Gitleaks — секрети в історії; OSV — відомі вразливості у всіх lock-файлах (npm, Dart, Deno); Semgrep —
небезпечні місця в коді. Знахідку виправляємо. Хибну в Semgrep позначаємо `nosemgrep: правило` поруч із кодом, для OSV —
запис в `osv-scanner.toml` із причиною та строком.

## Postgres у тестах
Production працює на Postgres 17, тож CI застосовує міграції й проганяє SQL-тести та наскрізні виклики теж на 17
(CLI 2.122.1; процес сам ставить `major_version = 17`). У `supabase/config.toml` лишається 15: деплой іде перевіреною
CLI 2.1.4, а вона з числом 17 не запускається. Деплой цього числа не застосовує, лише порівнює. Оновлювати CLI деплою —
окремою зміною. Локально: нова CLI й те саме число в копії конфігурації.

Порти в CI — 2432x замість 5432x: останні Linux може віддати вихідному з'єднанню, і база не стартує.

## Наскрізні виклики API
`integration/v1-smoke.ts` викликає справжні функції на локальному Supabase і звіряється з `openapi/v1.yaml`: кожна
операція викликана, має успішну відповідь, а її статуси описано. Додали операцію — додайте виклик у цей файл.
