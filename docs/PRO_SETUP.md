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
- Моніторинг: перевірити запуск billing-reconcile кожні 2 хв у Supabase Cron. Службовий billing_health() повертає агрегати, без персональних даних. Налаштувати alert у Logs/monitoring для older_than_10m > 0 або late_active > 0, 3 послідовних помилок, або відсутності успішної звірки > 10 хв; підтвердити доставку синтетичного сповіщення відповідальній людині. До релізу перевірити місткість черги та SLO на staging.
- При збої RevenueCat не стирати чинне підтвердження; при відновленні перевірити чергу та повторити звірку через службовий endpoint. Не створювати Pro вручну з тіла вебхука. Власник вимикає нові продажі при критичних відхиленнях.
- Перед активацією — staging, тестові покупки Google Play, pending/відмова/поновлення/скасування/повернення, перемикання акаунта, перевстановлення, видалення. Власник затверджує результати.
- Конфлікт відновлення: звірити вихідний зареєстрований профіль і підтверджений стан у RevenueCat; не переносити права автоматично, не збирати чеки або платіжні токени в чат. Документувати звернення приватно без платіжних деталей.


## 5. Приймання клієнта (етап 3)
- SDK purchases_flutter 12.6.1, Android minSdk 24, activity singleTop. Магазинний workflow вимагає goog_ ключ, HTTPS умови/приватність, підпис та Firebase; test APK не запускає магазин.
- Відновлення: SDK не викликає logOut та не використовує анонімні UUID; перед кожною операцією звірити зареєстровану сесію. Змінити A→B під час покупки, включно з оплатою що очікує, і перевірити обидва серверні профілі. У RevenueCat не дозволяти transfer, перевірити власника original/current ID. Не передавати рекламні чи персональні атрибути.
- Тест на реальному телефоні: підтвердження Google Play, скасування, pending, відновлення після перевстановлення, продовження, grace, hold, expiry, refund; обов'язково з різними Google Play/застосунок акаунтами. Усі перевірки тільки sandbox/staging.
- При невизначеному стані маркер очікування блокує повторну оплату. Повторити звірку або відновлення, не створювати повторну покупку. Якщо магазин остаточно скасував асинхронну оплату, а маркер лишився, підтримка перевіряє стан у RevenueCat/Play й допомагає без ручного присвоєння Pro. Перед запуском підтвердити поведінку pending на фізичному телефоні.
- Перевірка фактичної версії Billing Client і відсутності серверних ключів на підписаному AAB; тест APK CI не є магазинною збіркою. Політика [Google Play Billing deprecation](https://developer.android.com/google/play/billing/deprecation-faq).

## 6. Open-Meteo для Pro (B2.11)
- Оформити комерційний доступ перед початком продажів. Офіційні [Forecast API](https://open-meteo.com/en/docs) і [Pricing](https://open-meteo.com/en/pricing) описують пакетний запит і платну ліцензію.
- GitHub → Settings → Secrets and variables → Actions → secret `OPEN_METEO_API_KEY`; у staging секрет встановити тільки в ізольованому Supabase. `deploy.yml` передає лише непорожнє значення. Ключ не входить до APK і не друкується в логах; при наявності запит іде на фіксований customer-api.open-meteo.com. Без ключа дозволене лише тестування/некомерційний режим, продажі лишаються вимкненими.
- Один HTTP-запит для сітки 9/25 точок, до 30 минулих + 7 прогнозних днів, не означає один оплачуваний API call. Тариф враховує точки, змінні та тривалість. Визначити бюджет за калькулятором провайдера, протестувати 3-годинний кеш та моніторинг. Не купувати тариф і не змінювати production без власника.
- Перевірити на staging реальну форму відповіді 3×3/5×5, відсутність даних ґрунту, межі, різницю між модельними даними й фактичними вимірами. Дані карти лісу й віку доступні там, де їх має база; без даних позначка сіра, не вигадуємо вік. Зазначено джерело Open-Meteo, оброблені модельні дані.
