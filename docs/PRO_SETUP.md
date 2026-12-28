# Підготовка Android Pro: Google Play, RevenueCat і staging

**Не вмикати продажі.** Цей документ — підготовчий чекліст власника, а не дозвіл створювати товари чи підключати production. Етап 1 не використовує RevenueCat. Для етапів 2–3 окремо звірити назви конфігурацій із реалізованими workflow та контрактом API.

## 1. Google Play Console
1. Створити/відкрити Android-застосунок із пакетом `ua.mushroomradar.app`. Підготувати постійний підпис магазину, платіжний профіль, умови та політику приватності. Окремо перевірити комерційні умови Open-Meteo.
2. Після погодження товарів створити сезонний та річний тарифи підписок, визначити строк і автопродовження сезонного тарифу. Ціна береться із магазину; у коді не фіксується. Не активувати продажі в застосунку.
3. Підготувати внутрішній/закритий тестовий трек, додати тестерів покупок (License testing). Тестові профілі й покупки мають бути відокремлені від реальних.
4. Перед релізом перевірити відповідність пакета, підпису, магазинної збірки й платіжного SDK.

[Google Play Billing testing](https://developer.android.com/google/play/billing/test) · [Google Play billing security](https://developer.android.com/google/play/billing/security)

## 2. RevenueCat
1. Підготувати RevenueCat-проєкт і Android app; підключити Google Play за офіційною інструкцією щодо service credentials та сповіщень Google.
2. Після затвердження в Google Play імпортувати товари, прив'язати до одного entitlement Pro; перевірити ідентифікатори та пропозиції разом з агентом.
3. Project settings → Restore behavior: **Keep with original App User ID**. Прив'язка до UUID зареєстрованого профілю; гість не купує. Перевірити відновлення того самого профілю та відмову для іншого.
4. Integrations → Webhooks: окремі sandbox/production webhook endpoints після готовності етапу 2, HTTPS, Authorization і HMAC signing. Не включати production заздалегідь.
5. Підготувати секретний серверний API-key з найменшими потрібними правами та Android public SDK key. Не завантажувати секрети в GitHub-файли/чат.

[Google credentials](https://www.revenuecat.com/docs/service-credentials/creating-play-service-credentials) · [Restore behavior](https://www.revenuecat.com/docs/projects/restore-behavior) · [Webhooks](https://www.revenuecat.com/docs/integrations/webhooks) · [API keys](https://www.revenuecat.com/docs/projects/authentication)

## 3. Конфігурація і staging
- Окремий ізольований Supabase проєкт, синтетичні акаунти, перевірка міграцій, backup/restore (BLK-007). Sandbox покупки за замовчуванням не дають production-access.
- Необхідні назви конфігурацій наступних етапів, запропоновані до реалізації: `REVENUECAT_WEBHOOK_AUTH`, `REVENUECAT_WEBHOOK_SIGNING_SECRET`, `REVENUECAT_API_KEY` — лише сервер; `REVENUECAT_ANDROID_PUBLIC_SDK_KEY` — тільки публічний ключ SDK для Android. Остаточні назви та спосіб встановлення (GitHub Secrets / Supabase Edge secrets) звірити в PR етапів 2/3. Не надсилати значення в чат. Порожнє значення не має затирати наявний секрет.
- Перевірити захист main/CI та секретів до налаштування магазинного підпису. Власник вводить значення у відповідних захищених налаштуваннях.

## 4. Запуск, відключення та підтримка
- До окремого дозволу власника старт покупок вимкнений. Серверний перемикач, моніторинг і порядок безпечного відключення — етап 2; вимкнення старту не відбирає чинних прав та не зупиняє звірку/повернення.
- Перед активацією — staging, тестові покупки Google Play, pending/відмова/поновлення/скасування/повернення, перемикання акаунта, перевстановлення, видалення. Власник затверджує результати.
- Конфлікт відновлення: звірити вихідний зареєстрований профіль і підтверджений стан у RevenueCat; не переносити права автоматично, не збирати чеки або платіжні токени в чат. Документувати звернення приватно без платіжних деталей.
