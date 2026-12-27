# Перевірки CI

Правила з цих файлів виконує `.github/workflows/test.yml`; порушення — червоний CI.

## Точні версії
| Що | Де зафіксовано | Як оновити |
|---|---|---|
| Дії GitHub | SHA з приміткою `# vN` у процесах і `REVIEWED_ACTIONS` у `check-workflow-permissions.mjs` | Змінити SHA в обох місцях; PR Dependabot сам змінює лише процеси, тож без другої правки він червоний |
| Пакети серверних функцій | точна версія в `import` (`npm:zod@3.25.76`) і `deno.lock` | Змінити версію в `import`, потім команда нижче |
| Скрипти Deno | `deno.lock` поруч зі скриптами (`forests`, `trails`, `season_replay`) | `deno cache --config deno.json --frozen=false *.ts` у теці скрипта |
| Пакети Python | `==` у `pip install` або `requirements.txt` | Змінити версію й запустити процес вручну на гілці |

```bash
DENO_NO_PACKAGE_JSON=1 deno cache --node-modules-dir=none --lock=deno.lock --frozen=false \
  supabase/functions/*/index.ts $(find supabase -name '*.test.ts') scripts/ci/integration/v1-smoke.ts
```

Версії в `import` отримує і production: функції збирає `supabase functions deploy`. Непрямі залежності він бере сам,
`deno.lock` їх фіксує лише для тестів.

Зміна файлу `ai-model.yml`, `catalog.yml` або `twin-photos.yml` сама нічого не збирає й не публікує: після правки
запустіть процес вручну. Нова публікація моделі означає повторне завантаження 306 МБ на кожному телефоні.

## Наскрізні виклики API
`integration/v1-smoke.ts` викликає справжні функції на локальному Supabase і звіряється з `openapi/v1.yaml`: кожна
операція викликана, має успішну відповідь, а її статуси описано. Додали операцію — додайте виклик у цей файл.
