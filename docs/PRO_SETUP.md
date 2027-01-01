# Підготовка Android Pro: Google Play, RevenueCat і staging

**Не вмикати продажі.** Цей документ — підготовчий чекліст власника, а не дозвіл створювати товари чи підключати production. Етап 1 не використовує RevenueCat. Конфігурація сервера етапу 2 описана нижче; SDK етапу 3 окремий.

## 1. Google Play Console
1. Створити/відкрити Android-застосунок із пакетом `ua.mushroomradar.app`. Підготувати постійний підпис магазину, платіжний профіль, умови та політику приватності. Окремо перевірити комерційні умови Open-Meteo.
2. Після погодження товарів створити сезонний та річний тарифи підписок, визначити строк і автопродовження сезонного тарифу. Ціна береться із магазину; у коді не фіксується. Не активувати продажі в застосунку.
3. Підготувати внутрішній/закритий тестовий трек, додати тестерів покупок (License testing). Тестові профілі й покупки мають бути відокремлені від реальних.
4. Перед релізом перевірити відповідність пакета, підпису, магазинної збірки й платіжного SDK.

[Google Play Billing testing](https://developer.android.com/google/play/billing/test) · [Google Play billing security](https://developer.android.com/google/play/billing/security)

## 2. RevenueCat
1. Підготувати RevenueCat-проєкт і Android app; підключити Google Play за офіційною інструкцією щодо service credentials та сповіщень Google.
2. Після затвердження в Google Play імпортувати товари, прив'язати до одного entitlement Pro; перевірити ідентифікатори та пропозиції разом з агентом. У поточному Offering створити рівно два пакети: custom identifier seasonal та predefined annual; лише звичайні Google Play base plans (без вступних знижок, trial, installments). Річний період — P1Y/P12M. Ціна й строк на екрані беруться з обраного base plan. Сезонний план — prepaid або auto-renewing за рішенням власника.
3. Project settings → Restore behavior: **Keep with original App User ID**. Прив'язка до UUID зареєстрованого профілю; гість не купує. Перевірити відновлення того самого профілю та відмову для іншого.
4. Integrations → Webhooks: окремі sandbox/production інтеграції в окремих Supabase проєктах (endpoint /functions/v1/v1-revenuecat-webhook), HTTPS, Authorization і HMAC signing. Не включати production заздалегідь.
5. Підготувати секретний серверний API v2 key з дозволом customer_information:subscriptions:read (інші права не потрібні) та Android public SDK key. Не завантажувати секрети в GitHub-файли/чат.

[Google credentials](https://www.revenuecat.com/docs/service-credentials/creating-play-service-credentials) · [Restore behavior](https://www.revenuecat.com/docs/projects/restore-behavior) · [Webhooks](https://www.revenuecat.com/docs/integrations/webhooks) · [API keys](https://www.revenuecat.com/docs/projects/authentication)

## 3. Конфігурація і staging
- Окремий ізольований Supabase проєкт, синтетичні акаунти, перевірка міграцій, backup/restore (BLK-007). Sandbox покупки за замовчуванням не дають production-access.
- GitHub → Settings → Secrets and variables → Actions → New repository secret. Назви серверних параметрів:
  - REVENUECAT_WEBHOOK_AUTH — точне значення заголовка Authorization, задане у вебхуку.
  - REVENUECAT_WEBHOOK_SIGNING_SECRET — секрет HMAC, одноразово показаний RevenueCat.
  - REVENUECAT_API_KEY — секретний API v2 ключ лише для читання.
  - REVENUECAT_PROJECT_ID — ID проєкту, REVENUECAT_ENTITLEMENT_ID — внутрішній ID entitlement (не display name).
  - REVENUECAT_PRODUCT_IDS — два внутрішні RevenueCat v2 product ID сезонного та річного тарифу, розділені комою; це не ціни і не Google Play product/base-plan labels.
  - REVENUECAT_ANDROID_PUBLIC_SDK_KEY — лише публічний Android ключ (goog_…), ніколи не серверний; магазинний workflow не прийме Test Store key.
  - GitHub → Settings → Secrets and variables → Actions → Variables: PRO_TERMS_URL і PRO_PRIVACY_URL — публічні HTTPS-посилання. Не вмикати нові продажі, доки вони не заповнені й не перевірені.
  Параметри передає deploy.yml лише якщо непорожні. Окремий тестовий Supabase налаштовує власник без production ключів; для тестерів використовувати окремі секрети та синтетичні профілі.
- Перевірити захист main/CI та секретів до налаштування магазинного підпису. Власник вводить значення у відповідних захищених налаштуваннях.

## 4. Запуск, відключення та підтримка
- До окремого дозволу власника старт покупок вимкнений. Серверний перемикач public.billing_settings.sales_enabled за замовчуванням false. Власник може вимкнути нові покупки в Supabase Table Editor (рядок singleton=true, sales_enabled=false); звірка, повернення та чинні права працюють далі. Не встановлювати true до окремого приймання.
- Тестові акаунти: власник додає лише спеціально створені UUID зареєстрованих тестових акаунтів у billing_sandbox_testers на ізольованому проєкті. Видалення рядка негайно блокує sandbox-доступ. За замовчуванням список порожній.
- Моніторинг: перевірити запуск billing-reconcile кожні 2 хв у Supabase Cron. Поки магазин не налаштовано, штатна відповідь — 200 з `configured: false`, і запису у журналі функції немає: це не збій. Якщо ж у `net._http_response` немає й такої відповіді (рядки живуть кілька годин) — не працює розклад або ключ. З налаштованим магазином завдання отримує відповідь 202 одразу, тож код відповіді успіху не доводить: результат — у журналі функції, `[billing-reconcile] background` з агрегатами або `[billing-reconcile] background failed`. Службовий billing_health() повертає агрегати, без персональних даних. Налаштувати alert у Logs/monitoring для older_than_10m > 0 або late_active > 0, 3 послідовних помилок, або відсутності успішної звірки > 10 хв; підтвердити доставку синтетичного сповіщення відповідальній людині. До релізу перевірити місткість черги та SLO на staging.
- При збої RevenueCat не стирати чинне підтвердження; при відновленні перевірити чергу та повторити звірку через службовий endpoint. Не створювати Pro вручну з тіла вебхука. Власник вимикає нові продажі при критичних відхиленнях.
- Перед активацією — staging, тестові покупки Google Play, pending/відмова/поновлення/скасування/повернення, перемикання акаунта, перевстановлення, видалення. Власник затверджує результати.
- Конфлікт відновлення: звірити вихідний зареєстрований профіль і підтверджений стан у RevenueCat; не переносити права автоматично, не збирати чеки або платіжні токени в чат. Документувати звернення приватно без платіжних деталей.


## 5. Приймання клієнта (етап 3)
- SDK purchases_flutter 12.6.1, Android minSdk 24, activity singleTop. Магазинний workflow вимагає goog_ ключ, HTTPS умови/приватність, підпис та Firebase; test APK не запускає магазин.
- Відновлення: SDK не викликає logOut та не використовує анонімні UUID; перед кожною операцією звірити зареєстровану сесію. Змінити A→B під час покупки, включно з оплатою що очікує, і перевірити обидва серверні профілі. У RevenueCat не дозволяти transfer, перевірити власника original/current ID. Не передавати рекламні чи персональні атрибути.
- Тест на реальному телефоні: підтвердження Google Play, скасування, pending, відновлення після перевстановлення, продовження, grace, hold, expiry, refund; обов'язково з різними Google Play/застосунок акаунтами. Усі перевірки тільки sandbox/staging.
- При невизначеному стані маркер очікування блокує повторну оплату. Остаточна відмова/скасування або чужа покупка знімають локальний маркер, якщо покупка точно не відбулася на цьому акаунті. У невизначеному випадку знімати його лише після успішної серверної звірки, що немає підписки, і підтвердженої відсутності очікуваної/наявної покупки в Google Play; помилка звірки — не відсутність. На фізичному телефоні перевірити перезапуск, A→B, pending approve/decline та повторне натискання.
- Перевірка фактичної версії Billing Client і відсутності серверних ключів на підписаному AAB; тест APK CI не є магазинною збіркою. Політика [Google Play Billing deprecation](https://developer.android.com/google/play/billing/deprecation-faq).

## 6. Open-Meteo для Pro (B2.11)
- Оформити комерційний доступ перед початком продажів. Офіційні [Forecast API](https://open-meteo.com/en/docs) і [Pricing](https://open-meteo.com/en/pricing) описують пакетний запит і платну ліцензію.
- GitHub → Settings → Secrets and variables → Actions → secret `OPEN_METEO_API_KEY`; у staging секрет встановити тільки в ізольованому Supabase. `deploy.yml` передає лише непорожнє значення. Ключ не входить до APK і не друкується в логах; при наявності запит іде на фіксований customer-api.open-meteo.com. Без ключа дозволене лише тестування/некомерційний режим, продажі лишаються вимкненими.
- Один HTTP-запит для сітки 9/25 точок, до 30 минулих + 7 прогнозних днів, не означає один оплачуваний API call. Тариф враховує точки, змінні та тривалість. Для дальніх днів ADR-015 вимагає окремий ансамблевий запит; при збої сітки — свіжий кеш центру або один стандартний запит центру з обмеженими повторами, без окремого запиту на кожну клітинку. Потрібен тариф із Ensemble API. Визначити бюджет за калькулятором провайдера, протестувати 3-годинний кеш та моніторинг. Не купувати тариф і не змінювати production без власника.
- Перевірити на staging реальну форму відповіді 3×3/5×5, відсутність даних ґрунту, межі, різницю між модельними даними й фактичними вимірами. Дані карти лісу й віку доступні там, де їх має база; без даних позначка сіра, не вигадуємо вік. Зазначено джерело Open-Meteo, оброблені модельні дані.

## 7. Архів і GPX: приймання
- У політику приватності внести всі строки зберігання координат: 24 години від закриття для Free без Pro, 7 днів після втрати Pro за наявності ще збережених точок, 30 днів від закриття походу як максимальний строк для всіх. Пояснити, що Наглядач не бачить закритого походу, GPX та архів стають недоступними одразу після втрати права, а самостійно збережений GPX-файл поза контролем застосунку.
- В ізольованій базі перевірити cron `hike-archive-cleanup` та його журнал: Free без Pro — 24 години від закриття, Pro — максимум 720 год від закриття, при втраті права не видаляти ще наявні точки раніше ніж через 7 днів після завершення Pro, але не пізніше загальної межі 30 днів. Доступ закривається негайно. Перевірити поновлення за хвилину після lapse, refund, дедлайн 7 днів і cap 30 днів; підсумок походу залишається. Помилка одного походу не зупиняє інші. При відставанні cron налаштувати сповіщення.
- На Android перевірити збереження GPX у системному виборі документа (скасувати, зберегти локально, відкрити GPX у довіреному застосунку). Файл містить координати; попередження перед збереженням, без автоматичного надсилання, публічних URL і локального архівного кешу. Збережений користувачем файл уже поза контролем застосунку.
- Прогнати власник / інший Pro / Наглядач / Free / гість / refund, а також зникнення GPS, довгий трек, відкритий SOS і завершення з відмовою архівного запису. GPX 1.1 пропускає позначені неточні точки і розділяє розриви; ліміт одного файлу 20 000 точок, довший трек не обрізається, а повертає чесну відмову з підтримкою. Загальний власний експорт даних не замінює GPX і не блокується оплатою.

## 8. Огляд України: приймання

- На ізольованому Android перевірити Pro / Майстра / Free / гостя / завершений Pro, зміну акаунта, масштабування, читабельність меж, TalkBack, малий екран і повернення до обраної області.
- Огляд містить 27 адміністративних одиниць, лише кордони; не завантажує ліси, точки, офлайн-карти або прогноз. Після виходу лишається вибір області. Немає офлайн-копії всього огляду; запит потребує чинного серверного права.
- Перевірити реальний PostGIS і 300 КБ у CI/staging; прямі запити на ліси, точки й прогноз за межами дозволених областей не отримують нових прав.

## 9. Ізольоване приймання Google Play: окрема тестова збірка

**Виконує власник після перевірки PR. Ніяких production-деплоїв, публікації чи справжньої
оплати.** Звичайний GitHub test APK навмисно не має SDK-ключа і не відкриває магазин.
Production Store Bundle залишається окремим ручним workflow для `main`, не використовувати
його для staging. Справжній Google Play sandbox не замінюється Test Store або моками.

### 9.1. Ізоляція і подвійний дозвіл

1. Створити окремі staging Supabase (BLK-007), Firebase та RevenueCat проєкти/конфігурації.
   Синтетичні профілі й випадкові нові UUID; не копіювати production БД, токени, ключі,
   користувачів, Firebase або реальні координати. Схема/функції — тільки з перевіреного
   фінального дерева після окремого дозволу власника. Перевірити, що staging URL,
   webhook endpoint і ключ API належать саме цим окремим проєктам.
2. Лише у staging Edge secrets додати `BILLING_STAGING_ONLY=true` і
   `BILLING_STAGING_PROJECT_REF=<20-символьний staging ref>`. Сервер звіряє ref з
   власним `SUPABASE_URL`; неповні/помилкові маркери блокують старт покупок.
   Production deploy.yml цих маркерів не встановлює. Не використовувати їх у production.
   RevenueCat REST-ключ, webhook Authorization/signing та продукт/entitlement —
   лише staging, мінімальні права, не надсилати в чат.
3. У staging Table Editor `billing_settings`: `sales_enabled=false` завжди.
   `sandbox_sales_enabled=false` за замовчуванням. Створити два зареєстровані тестові
   профілі A/B і один Free контрольний, ще один guest. Внести **лише** UUID тестувальників
   A/B у `billing_sandbox_testers`; одночасно в RevenueCat обрати Sandbox Testing Access
   → Allowed App User IDs only і ті самі UUID. Нікому не надавати права вручну.
4. Власник явно встановлює `sandbox_sales_enabled=true` лише у staging для тесту.
   GET `v1-billing`: A/B → billing_test_mode=true, billing_test_allowed=true, can_buy=true
   за наявності провайдера і відсутності Pro; Free/гість → can_buy=false. У звичайному
   середовищі sandbox-перемикач ніколи не вмикає продажі. Якщо обидва перемикачі true,
   staging-покупки блокуються. Невірний backend/mode також блокує нативний магазин
   у клієнті до ініціалізації SDK.
5. У staging звірка тільки RevenueCat **sandbox**, тільки дозволені зареєстровані UUID;
   production-події не enqueue, production-відповідь не записується. Вимкнення
   sandbox_sales_enabled зупиняє нові покупки, але не відновлення/звірку чинних тестових
   прав. Видалення UUID зі списку припиняє доступ і звірку цього акаунта. Потім вимкнути
   тестовий перемикач, видалити тестові дозволи в обох системах і прибрати тестове
   середовище за окремим рішенням. Глобальні production-продажі лишаються false.

### 9.2. Локальна owner-run збірка Android

На довіреній машині у перевіреній гілці, Flutter 3.47.9, Android SDK, Python 3.
У `flutter_client/android/app/google-services.json` — **тільки staging Firebase**,
з package `ua.mushroomradar.app`. Створити JSON поза репозиторієм з публічними
значеннями (приклад-плейсхолдер, не справжні ключі):

```json
{
  "SUPABASE_URL": "https://<staging-ref>.supabase.co",
  "SUPABASE_PUBLISHABLE_KEY": "<staging-public-key>",
  "REVENUECAT_ANDROID_PUBLIC_SDK_KEY": "<staging-goog-public-key>",
  "PRO_TERMS_URL": "https://<public-terms-url>",
  "PRO_PRIVACY_URL": "https://<public-privacy-url>",
  "MUSHROOM_RADAR_STORE_BUILD": "false",
  "MUSHROOM_RADAR_STAGING_BILLING_BUILD": "true",
  "STAGING_SUPABASE_PROJECT_REF": "<staging-ref>"
}
```

```bash
python scripts/ci/build-staging-billing.py --config /path/to/staging-public.json \
  --production-ref <production-ref> --staging-firebase <staging-firebase-id> \
  --production-firebase <production-firebase-id> --build-number <number>
```

Скрипт перевіряє різні project refs/IDs, URL, publishable/anon key, Google public SDK key,
Firebase package, HTTPS умови/приватність, рівно дозволені поля та обидва compile flags.
За замовчуванням збирає APK з існуючим тестовим підписом, без production signing material;
після збірки сканує ключоподібні матеріали. Збірку не публікує. Перевірити Billing Client
у реальному APK/Android SDK manifest; скан ключів не доводить походження pub/SDK ключа,
власник звіряє їх у dashboard. Не встановлювати поверх реального профілю: той самий
package name, окремий телефон/профіль. Видно попередження про тестовий режим.

**Два різні докази:**
- License tester sideload: Google Play допускає sideload із тестовим/налагоджувальним
  підписом для ліцензійного тестувальника, якщо package name збігається з налаштованим
  у Play Console. Додати Google-акаунт у License testing, перевірити саме цей акаунт
  у Play та вікно тестового способу оплати (Test card, always approves/declines).
  Якщо відображається реальний спосіб оплати — скасувати, не продовжувати.
- Підписаний closed/internal track: після окремого рішення власник готує AAB
  тим самим скриптом з `--aab`, власним справжнім upload key через локальний
  android/key.properties, окремим номером збірки. Власник перевіряє підпис, Billing
  Client/скан, завантажує лише в закритий тестовий трек з license testers. Не підвищувати
  цей staging AAB до production. Установити через Google Play; підтвердити package/signing,
  оновлення/перевстановлення, ціни/строк і офіційне вікно тестової оплати. Це окремо від
  sideload, APK CI чи RevenueCat Test Store. Команда не завантажує AAB у магазин.

Джерела: [Google Play Billing testing](https://developer.android.com/google/play/billing/test),
[RevenueCat Google Play sandbox](https://www.revenuecat.com/docs/test-and-launch/sandbox/google-play-store),
[Sandbox access](https://www.revenuecat.com/docs/projects/sandbox-access).
Перший upload/продукти/Play Console, коректна прив'язка окремого RevenueCat та доступності
тестових товарів залежать від власника; без них фізичне приймання позначено **не перевірено**.

### 9.3. Приватний журнал приймання

Для кожної перевірки записати дату, точний commit/версію APK/AAB, тип sideload/track,
очікуваний/фактичний результат, без платіжних ідентифікаторів, справжніх чеків і секретів.
Перевірки: guest/free/no key/allowlist; успіх, відмова, cancel, pending, повторний tap,
перезапуск під час sync; renew/grace/hold/pause/expiry/refund; A→B, чужий restore,
перевстановлення; відмова RevenueCat/БД; SOS та один Наглядач незалежно від оплати.
Стани підтверджує тільки сервер. Перевірити окремо сповіщення/cron, фізичний APK і
реальні права всіх Pro-функцій. Якщо будь-який critical/high або невідповідність — NO-GO.
Власник не вмикає production `sales_enabled` у цьому циклі.


### 9.4. Фактична форма RevenueCat v2 після незалежної перевірки (29.12.2026)

Нижче — перелік спостережень, які потрібно зробити саме у **відокремленому
RevenueCat + Google Play sandbox**, не припущення і не результат unit-тестів.
На дату складання немає підтвердженого доступу до ізольованого проєкту з
реальними тестовими товарами та тестового Android. Справжні відповіді позначено
«НЕ ПЕРЕВІРЕНО»; synthetic fixtures і CI не підміняють їх.

| Сценарій | Зафіксувати із серверної відповіді (без ідентифікаторів) | Факт sandbox |
|---|---|---|
| Новий тестер, покупок не було | HTTP статус; список підписок порожній або інша документована форма; висновок про успішну звірку | НЕ ПЕРЕВІРЕНО |
| Відкладена оплата, тестова картка approve | SDK результат/код; pending status, gives_access, current_period_ends_at, ends_at; потім purchased | НЕ ПЕРЕВІРЕНО |
| Відкладена й відхилена оплата, test decline | SDK код при оплаті та повторній звірці/restore, наявність або відсутність підписки, pending_payment | НЕ ПЕРЕВІРЕНО |
| Активна, продовжена | status, gives_access, auto_renewal_status, current_period_ends_at та ends_at (мілісекунди, UTC) | НЕ ПЕРЕВІРЕНО |
| Пільговий період | status in_grace_period, gives_access і фактична дата ends_at; зіставити з Google Play | НЕ ПЕРЕВІРЕНО |
| Повернення / відкликання | статус доступу, факт звірки; окремо нова pending покупка після refund | НЕ ПЕРЕВІРЕНО |
| Restore / інший акаунт | код SDK, факт зв'язку з поточним тестовим профілем; серверний результат UUID | НЕ ПЕРЕВІРЕНО |

Тільки синтетичні тестери/тестові інструменти Google; якщо з'явилася реальна
картка/оплата — скасувати. Записувати масковані агрегати/перелік полів і часові
значення без токенів, customer/transaction/order ID, email, URL керування чи
сирих відповідей. Не додавати ключі до PR або чату. Використовувати окремі
staging secrets і read-only REST ключ з §2–3; refund/renew/grace запускає власник
лише в sandbox. Google Play Billing Lab дає прискорені переходи; RevenueCat Test
Store може доповнити тести, але не доводить реальні Google Play payment states.

Офіційні посилання: [RevenueCat v2 subscription model](https://www.revenuecat.com/docs/api-v2/subscription-data-model),
[REST API v2](https://www.revenuecat.com/docs/api-v2-spec),
[RevenueCat grace periods](https://www.revenuecat.com/docs/subscription-guidance/how-grace-periods-work),
[Google Play Billing testing](https://developer.android.com/google/play/billing/test).
