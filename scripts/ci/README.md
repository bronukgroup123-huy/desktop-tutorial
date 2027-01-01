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
(`major_version` у `supabase/config.toml`). Деплой і тести користуються тією самою версією CLI; за нею стежить
`check-workflow-permissions.mjs`.

Порти в CI — 2432x замість 5432x: останні Linux може віддати вихідному з'єднанню, і база не стартує.

## Деплой
Три особливості CLI, які `deploy.yml` враховує:
- список міграцій читаємо лише як JSON (`check-migration-history.mjs`): таблиця для людей змінюється між версіями;
- без Docker CLI мовчки збирає функції на сервері Supabase з меншим лімітом розміру — тому `--use-docker` і перевірка Docker;
- функцію з незмінним кодом CLI пропускає, а захист входу без явного значення лишає таким, як на сервері. Тому `verify_jwt`
  записано в `config.toml` для кожної функції, а `check-deployed-functions.mjs` наприкінці звіряє сервер із матрицею.

## Наскрізні виклики API
`integration/v1-smoke.ts` викликає справжні функції на локальному Supabase і звіряється з `openapi/v1.yaml`: кожна
операція викликана, має успішну відповідь, а її статуси описано. Додали операцію — додайте виклик у цей файл.
