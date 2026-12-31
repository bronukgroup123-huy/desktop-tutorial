# API — Грибний Радар (Mushroom Radar)

Документація REST API для Flutter-команди. Базується на реальних обробниках
Edge Functions (`supabase/functions/*/index.ts`) та спільних модулях
(`supabase/functions/_shared/**`).

- **Base URL:** `https://<PROJECT_REF>.supabase.co/functions/v1`
- **Формат:** JSON (`Content-Type: application/json`)
- **CORS:** `OPTIONS` → `204`; вебклієнта немає, тож сайтам доступ не дозволено (WEB-001)
- **Схема БД:** [DB_SCHEMA.md](./DB_SCHEMA.md)
- **Авторизація:** [AUTH_FLOW.md](./AUTH_FLOW.md)

> ⚠️ **Заголовок `apikey`:** усі запити до Edge Functions потребують заголовок
> `apikey: <SUPABASE_ANON_KEY>`. Це публічний ключ проєкту (анон-рівень),
> не секрет — разом із `Authorization: Bearer $ACCESS_TOKEN` для JWT-ендпоінтів.

---

## Загальні правила

### Авторизація

| Рівень | Значення | Де застосовується |
|---|---|---|
| Публічний | без заголовка | `GET /regions`, `GET v1-regions/{slug}/geometry`, `GET v1-app-config`, `GET v1-air-alerts` |
| JWT обов'язковий (гість теж) | `Authorization: Bearer $ACCESS_TOKEN` | усі інші `v1-*` (`v1-me`, `v1-picks`, `v1-analysis`, …) |

Повна класифікація — `supabase/functions/auth-matrix.json`; що гостю заборонено — [AUTH_FLOW.md](./AUTH_FLOW.md) §3.
Контракт `v1-*` — [openapi/v1.yaml](../openapi/v1.yaml). Старий API вебверсії (`/picks`, `/me`, `/catalog`) прибрано
2026-11-26 (WEB-001); фото — лише Signed Upload URL через `v1-picks` (ADR-002).

Приклади нижче використовують плейсхолдер `$ACCESS_TOKEN` — **підставте свій
access_token** з Supabase Auth (див. [AUTH_FLOW.md](./AUTH_FLOW.md)).
Ніколи не комітьте справжні токени.

### Формат відповідей

- Успіх із даними: `{ "data": ... }` (+ поля `total`/`limit`/`offset` для списків)
- Створення — `201` (наприклад, `POST v1-picks`)

### Формат помилок

Єдиний формат помилки для **всіх** ендпоінтів (окремі ендпоінти можуть
опускати опційне `message`):

```json
{
  "error": "invalid_coordinates",
  "message": "lat/lng мають бути числами в межах [-90,90] / [-180,180]"
}
```

| Поле | Тип | Обов'язкове |
|---|---|---|
| `error` | string | так — машинний код (`snake_case`), не людський текст |
| `message` | string | ні — людиночитабельне уточнення, може бути відсутнє |

| HTTP | Коли | Типові коди |
|---|---|---|
| 400 | Невалідний запит | `invalid_json`, `invalid_coordinates`, `invalid_date`, `invalid_photo_format`, `photo_too_large`, `invalid_scope`, `invalid_period`, `invalid_pagination`, `limit_out_of_range`, `invalid_offset`, `invalid_mushroom_type`, `invalid_region_slug`, `missing_region_slug`, `invalid_season`, `invalid_edible`, `search_too_long`, `invalid_body`, `invalid_name` |
| 401 | Немає/битий JWT там, де він обов'язковий | `unauthorized` |
| 403 | RegionGuard: точка поза домашньою области | `outside_home_region` |
| 404 | Ресурс не знайдено | `region_not_found`, `me_not_found` |
| 405 | Неправильний HTTP-метод | `method_not_allowed` |
| 413 | JSON-запит перевищує 512 КіБ у спільному HTTP-обробнику | `payload_too_large` |
| 422 | Тіло запиту не проходить перевірку | `validation_error` (з `message`) |
| 500 | Внутрішня помилка | `internal_error`, `storage_error`, `db_error` |

> Деякі ендпоінти повертають `{ "error": ... }` **без** `message` — це відповідає контракту (`message` опційне).

### Rate limiting

Ендпоінти зі входом рахують запити **на людину**, а на IP-адресу — у 10 разів більше (`requireLimitedUser`): за однією
адресою мобільного оператора багато людей. Публічні (`regions`, `v1-regions`, `v1-app-config`, `v1-air-alerts`) — на IP.
Лічильники зберігаються добу. Реалізовано за IP (`_shared/rate-limit.ts`, міграція `..._ip_rate_limit`): `regions` і всі `v1-*`. Перевищення → `429 rate_limited` + `Retry-After`.

---

## 0. Клієнтський API v1 (Flutter) — ВИКОРИСТОВУВАТИ ЦЕЙ

Повна специфіка — **[openapi/v1.yaml](../openapi/v1.yaml)** (OpenAPI 3.1, з неї генерується
Dart-клієнт). Розділ 1 нижче — `GET /regions` (список областей для онбордингу).

| Ендпоінт | Auth | Що робить |
|---|---|---|
| `GET /v1-me` | JWT | Профіль: ім'я, `handle` (нік), `avatar`, `level` (рівень і прогрес), `is_guest`, `onboarding.next_step` (`accept_terms` → `profile` → `done`; область — на вкладці «Карта», `onboarding.region_done`, ADR-016 §16.4; `select_region` застаріле), `region_change` (`{allowed, reason_label}`; до першого завантаження офлайн карти — `allowed: true`, ADR-016 §16.4.5; `?map_on_device=0` — карти на телефоні немає, зміна раз на 30 днів, §16.4 п. 6), `handle_change`; `?check_handle=` — чи вільний нік; `?avatars=1` — вибір готового аватара (групи за рівнями, замки з причиною, `can_change`); `avatar` — готовий `{kind: preset, id}` (за замовчуванням `traveler_01`; конструктора немає, ADR-021 §21.7); `equipped` — вибране з крамниці `{ вид: id }` (`profile_bg`, `trophy_shelf`, `pick_marker`, `share_card`; гостю — `{}`; профіль друга — лише фон і шафа) |
| `PATCH /v1-me` | JWT | `{ name?, handle?, avatar? (`{kind: preset, id}` зі списку готових; невідомий `400 invalid_avatar`, не відкритий рівнем `403 avatar_locked`), home_region_slug?, accept_terms_version?, referral_code?, downloaded?, map_on_device? }`; `map_on_device` (boolean) — чи є файл офлайн карти на телефоні, для правила зміни області (ADR-016 §16.4 п. 6; не boolean — `400 invalid_map_on_device`); `downloaded` (`basemap` / `catalog_photos` / `ai_model`) — завантаження для офлайну: +10 спор раз за кожне, у відповіді `download_bonus: { awarded, amount, label }` (гостю — підказка увійти, нараховується після входу; ADR-021 §21.6.2); ім'я/нік/аватар — лише після Google / Apple (`403 registration_required`); `409 handle_taken`, `409 handle_change_too_soon`; зміна області — ADR-016 |
| `DELETE /v1-me` | JWT | Видалити акаунт назавжди (вимога Google Play) |
| `GET /v1-me?trophies=1` | JWT | Трофеї-медальйони: `trophies`, `earned_count`, `total`, `new_labels` |
| `GET /v1-me?spores=1` | JWT, не гість | Спори: баланс, журнал, «перевіряється / нараховується», «не зараховано» з причиною, за що нараховують (з `reward_rules`). Нараховує лише сервер ланцюжками перевірок ([REWARD_CHAINS.md](./REWARD_CHAINS.md)); гість → `403 registration_required` |
| `GET /v1-me?cat=1` · `POST /v1-me/cat-gift` | JWT, не гість | Подарунок від кота (ADR-021 §21.6.4): стан на сьогодні `available`, `ready`, `claimed`, `amount`, `label` · забрати → `awarded`, `amount` (2–5), `balance`, `label`; раз на добу за Києвом, час і суму обирає сервер; до часу — `409 not_ready`, вимкнено — `409 reward_disabled`, гість — `403 registration_required` |
| `GET /v1-me?rewards=1` · `POST /v1-me/rewards/seen` | JWT | Стрічка нарахувань (ADR-021 §21.6.5): `items` — нараховане, але ще не показане (`{id, amount, kind, label}`, до 20), `balance`; гостю — порожньо. Позначка «показано» → `{ upto }` (ціле ≥ 0, інакше `400`), рухається лише вперед; перший виклик стрічки лише ставить позначку |
| `POST /v1-me/milestone` | JWT | Подія для одноразової нагороди: `{ event: "postcard" }` — листівку надіслано (інше — `400`); гостю — `{ recorded: false }` |
| `GET /v1-regions/{slug}/geometry?detail=` | публічний | Кордон області (маска «острова»): `bbox`, `center`, `zoom`, `geometry`; кеш + ETag |
| `GET /v1-forest-zones?bbox=&z=&limit=` | JWT | Ліси **тільки Home Region**: `{ data: FeatureCollection }` з `type_label`/`type_color` |
| `POST /v1-forecast` | JWT | Застарілий: прогноз для точки у **своїй ділянці**; дні Free / Pro і добовий ліміт спільні з `v1-analysis`; без ділянки — `409 area_required`; рівні з підписами, **без** `score`/`probability` |
| `POST /v1-picks/upload-url` | JWT | Тук-тук, крок 1: `{ client_id, content_type, size_bytes }` → `{ upload_url, path, token, expires_at }` (ADR-002); понад 30 файлів за 24 год — `429 upload_limit_reached` |
| `POST /v1-picks` | JWT | Тук-тук, крок 3: створити точку `private` / `public` (ADR-018) → `{ id, visibility, status_label, marker_color }` |
| `GET /v1-picks/map?bbox=&mine=` | JWT | Точки на карті області: публічні інших (зсунуте місце) + власні (точне); `mine=true` — ще й власні приватні |
| `GET /v1-picks/{id}` | JWT | Картка точки: фото (тимчасове посилання), назва, опис, дата, статус, застереження |
| `GET /v1-picks/species` | JWT | Список видів для вибору назви + `unknown_label` («Не знаю, що це») |
| `PATCH /v1-picks/{id}` · `DELETE /v1-picks/{id}` | JWT | Змінити свою точку (видимість, опис) · видалити (soft delete) — B3.4 |
| `POST /v1-picks/deleted` | JWT | Які з власних точок `{ ids }` (до 100) уже видалено — щоб прибрати їхні фото з телефона |
| `POST /v1-picks/{id}/photo-report` | JWT, не гість | Скарга на **фото** чужої публічної точки `{ reason }`: три різні людини ховають фото, точка лишається |
| `POST /v1-picks/{id}/shares` | JWT, не гість | Поділитися **своєю приватною** точкою з друзями `{ friend_ids }` (до 20; переслати далі не можна) — B9.4 |
| `DELETE /v1-picks/{id}/shares[/{friend_id}]` | JWT, не гість | Відкликати доступ в усіх або в одного друга |
| `GET /v1-picks/shared` | JWT, не гість | Точки, якими поділилися зі мною друзі |
| `GET /v1-analysis` | JWT | Аналіз ділянки: доступні розміри (10×10 — `lock_label: "Доступно в Pro"`), збережена ділянка, ліміт на сьогодні |
| `POST /v1-analysis` | JWT | `{ lat, lng, size_km: 5 \| 10, date? }` → ліси в квадраті, погода, Top-1 / Top-2 рівнями (ADR-015) |
| `GET` · `POST /v1-analysis/feedback` | JWT | «Знайшли?» — чи питати після походу · відповідь «Так / Ні» (B3.11, ADR-014; місце не зберігається) |
| `PUT /v1-analysis/push` | JWT | Пристрій для сповіщень «Почалась хвиля» |
| `PUT` · `DELETE /v1-analysis/areas/{id}` | JWT | Назва ділянки · видалити ділянку |
| `PUT /v1-analysis/areas/{id}/forest` | JWT | Уточнити ліс ділянки вручну й переаналізувати |
| `GET /v1-quiz` | JWT | Тести знань: модулі й прогрес (B3.10, ADR-023); гість тренується, але без балів і сертифіката (`guest_label`) |
| `POST /v1-quiz/attempts` · `POST /v1-quiz/attempts/{id}/submit` | JWT | Почати спробу (10 випадкових питань без правильних відповідей) · здати: оцінка, бали, сертифікат, розбір |
| `POST /v1-quiz/questions/{id}/report` | JWT | «Помилка в питанні»: 3 скарги від різних людей ховають питання до перевірки |
| `GET /v1-app-config` | публічний | Тексти «Безпеки»: банер ДСНС (ADR-003), «Заблукали?», «Отруєння», «Інші небезпеки», чек-лист, поради на час тривоги; змінюються без релізу (`feature_flags`), ETag |
| `GET /v1-air-alerts?region=<slug>` | публічний | Повітряна тривога (alerts.in.ua): один запит на всю Україну розкладається по областях, кеш 45 с спільний для всіх копій функції; `region` — лише своя область; `{ available, regions: [{ slug, scope, title }] }`; без ключа — `available: false` |
| `GET` · `POST /v1-friends` | JWT, акаунт з ніком | Друзі, запити, заблоковані; пошук за ніком `?q=`; публічний профіль `?user=` (трофеї — лише отримані, з `group` — полицею вітрини; клієнт показує лише полиці з отриманими) · дії: запит, прийняти, відхилити, скасувати, видалити, заблокувати, розблокувати, поскаржитися (ADR-021 §21.1–21.2); гість → `403 registration_required` |
| `PUT` · `DELETE /v1-friends/push` | JWT, акаунт з ніком | Пристрій для push друзів і Наглядача · зняти його (вихід, сповіщення вимкнено) |
| `GET /v1-friends/invite` | JWT, акаунт з ніком | Мій код запрошення: `code`, `share_url`, `share_text`, скільки запрошено й винагороджено (B9.5, ADR-021 §21.4) |
| `GET` · `POST /v1-guardian` | JWT, не гість | Наглядач (ADR-022): мої Наглядачі, прохання, за ким дивлюсь, мій похід · згода, «Йду в ліс», трек, «Все добре?», SOS, «Я вдома», Telegram |
| `GET` · `POST /v1-shop` | JWT | «Лавка»: товари на полицях за спори (гостю — лише перегляд) · `buy` / `equip`; купити й вибрати — лише після входу (`403 registration_required`), бракує спор → `402 not_enough_spores` (B9.6b, ADR-021 §21.6.1) |

Спільні правила v1:
- Гість входить через `supabase.auth.signInAnonymously()` і має звичайний JWT (ADR-001).
- Помилки: `{ "error": "code", "message"?: "текст UA" }`. Нові коди: `home_region_required` (409),
  `outside_home_region` (403), `registration_required` (403), `region_change_not_allowed` (403),
  `terms_version_outdated` (409), `bbox_too_large` (400), `rate_limited` (429 + `Retry-After`).
- Усі v1-* мають rate limit: зі входом — на людину, публічні — на IP.
- Наглядач — лише `v1-guardian` (ADR-022); для гостя → `403 registration_required`.

### Чи дійде тривога до Наглядача

`GET /v1-guardian` повертає для кожного Наглядача, що погодився, `alerts_ready`: `true`, якщо в нього є
зареєстрований телефон або Telegram, `false`, якщо немає нічого (тоді `alerts_label` містить попередження),
`null`, якщо сервер цього не дізнався. `my_alerts` каже те саме про мене, коли я чийсь Наглядач.
`{ "action": "test_alert" }` надсилає пробну тривогу самому собі; кнопка є в Наглядача в «Безпеці» та в кожного
зареєстрованого в «Налаштуваннях» (там застосунок спершу реєструє саме цей телефон). Застосунок реєструє телефон під час
кожного запуску й знімає його, коли людина виходить або забороняє сповіщення.

### SOS у `v1-guardian` (AUD-001)

Для `sos` і `sos_cancel` клієнт передає `hike_id` і поточну `sos_revision` з картки власника.
Початкове значення 0. Скасування збільшує його й очищає `sos_at`. Запит зі старою редакцією
отримує `409 sos_changed`. Треба оновити картку, не повторюючи дію автоматично.
Для сумісності сервер приймає старі клієнти без редакції. Вони не мають захисту від
запізнілого повтору після скасування.

Успішна відповідь `sos` містить `data.hike` з відповідним `id`, статусом `sos`,
часом активації `sos_at` і результатом спроби сповістити Наглядачів у `sos_dispatch`.

- `provider_accepted` означає, що принаймні один сервіс прийняв повідомлення.
- `no_guardians` означає, що в поході немає адресатів.
- `unconfirmed` означає, що підтвердження від сервісу ще немає. Сповіщення лишається в черзі
  (`guardian_outbox`), і сервер повторює спробу щохвилини, доки SOS активний.

Повтор для вже активного SOS одразу надсилає те, що ще в черзі, і повертає сукупний результат.
Прийняте сервісом повідомлення вдруге не надсилається.

Жодне з цих значень не підтверджує отримання людиною. За втрати відповіді власник може
повторити запит для того самого походу з тією самою редакцією. На телефоні фонової черги SOS немає.
Так само через чергу йде тривога «не відповідає». Скасування, «все добре» і «вдома» припиняють повтори.

`data.hike.guardian_missing = true` — у незакритому поході не лишилося Наглядача (відмовився, розірвано
дружбу, видалено акаунт). Власник також отримує сповіщення `hike_guardian_left`.

Час точок у `track`: якщо годинник телефону поспішає понад 2 хв, сервер зсуває весь пакет, а не
відкидає його. Точки до старту відкидаються.
Закриття екрана не скасовує тривогу. Для цього є окрема дія в картці походу.

### Тук-тук: `v1-picks` (B3.0 + B3.1, ADR-002, ADR-018)

Фото **ніколи** не передається як base64. Три кроки, спільний `client_id` (UUID від клієнта)
робить їх безпечними для повтору з офлайн-черги:

```bash
# 1. Посилання для завантаження
curl -X POST "$SUPABASE_URL/functions/v1/v1-picks/upload-url" \
  -H "apikey: $SUPABASE_ANON_KEY" -H "Authorization: Bearer $ACCESS_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{ "client_id": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", "content_type": "image/jpeg", "size_bytes": 1500000 }'
# → { "data": { "upload_url": "...", "path": "<user_id>/<client_id>.jpg", "token": "...", "expires_at": "..." } }

# 2. Файл — прямо в Storage (стрімінг з диска; без Authorization / apikey)
curl -X PUT "$UPLOAD_URL" -H "Content-Type: image/jpeg" --data-binary @photo.jpg

# 3. Точка
curl -X POST "$SUPABASE_URL/functions/v1/v1-picks" \
  -H "apikey: $SUPABASE_ANON_KEY" -H "Authorization: Bearer $ACCESS_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "client_id": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
    "path": "<path з кроку 1>",
    "lat": 50.4501, "lng": 30.5234,
    "captured_at": "2026-11-10T09:30:00Z",
    "visibility": "public",
    "species_id": "boletus_edulis",
    "description": "Під старими соснами після дощу",
    "ai_check": { "model_version": "bioclip2-int8-1",
                  "top": [{ "species_id": "boletus_edulis", "level": "high" }],
                  "match": true, "twin_alert": false }
  }'
# → 201 { "data": { "id": "...", "visibility": "public", "status_label": "Перевіряється", "marker_color": "#9e9e9e" } }
```

Правила `POST /v1-picks` (перевірки йдуть у цьому порядку):

| # | Перевірка | Помилка |
|---|---|---|
| 1 | Гість створює лише `private` | `403 registration_required` |
| 2 | Поля тіла | `422 validation_error` (+ `message`) |
| 3 | `path` — лише зі своєї теки | `403 forbidden` |
| 4 | Той самий `client_id` уже створив точку | `200` з тією самою точкою (не помилка) |
| 5 | Точка в межах Home Region | `403 outside_home_region` (`409 home_region_required`, якщо область не обрано) |
| 6 | `species_id: null` («Не знаю») — лише `private`; id має бути в довіднику | `422 species_required`, `422 unknown_species` |
| 7 | Опис: ≤ 500 символів; телефони, e-mail, посилання, @нікнейми → «…» | `422 validation_error` (задовгий) |
| 8 | Ліміти: 5 приватних / добу; публічні — з рівня «Лісовик» (рейтинг ≥ 201), 5 / добу | `429 daily_limit_reached`, `403 level_required` |
| 9 | Фото завантажено, ≤ 5 МіБ, справжній JPEG / PNG / WebP | `422 photo_not_uploaded`, `400 photo_too_large`, `400 invalid_photo_format` |

Що робить сервер із фото і місцем:
- перевіряє EXIF (GPS ≤ 1 км від заявлених координат, час ≤ 24 год від `captured_at`). Це лише
  підказка: результат зберігається в `ai_check.exif`, а точку він **не** підтверджує;
- вирізає EXIF / XMP / IPTC (орієнтація JPEG зберігається) і кладе очищену копію в теку
  `picks/<id>.<ext>`, куди клієнти писати не можуть; завантажену «чернетку» видаляє;
- нова публічна точка завжди `pending` («Перевіряється») — підтверджують люди (B3.8);
- для `public` рахує стабільно зсунуте місце (300–500 м). Точні координати не потрапляють у
  жодну відповідь для інших користувачів.

`ai_check` — підказка локального ШІ: рівні `high` / `medium` / `low`, **без відсотків**. Зайві
поля відкидаються. `twin_alert: true` позначає точку: автоматично вона не підтверджується.

Необов'язковий секрет функції `PICK_FUZZ_SECRET` — ключ для зсуву публічних точок; якщо його
немає, використовується ключ service_role. Зсув зберігається разом із точкою, тож зміна
секрету не рухає вже створені точки.

### Карта тук-туків: `GET v1-picks/map`, `GET v1-picks/{id}` (B3.3, ADR-018 §18.2, §18.5)

```bash
curl "$SUPABASE_URL/functions/v1/v1-picks/map?mine=true" \
  -H "apikey: $SUPABASE_ANON_KEY" -H "Authorization: Bearer $ACCESS_TOKEN"
# → { "data": { "points": [ { "id", "lat", "lng", "is_exact", "is_mine", "visibility",
#        "species_id", "name_label", "status_label", "marker_color",
#        "shared_from_label", "marker_item" } ], "truncated": false } }
```

- Чужі точки — лише публічні, не відхилені, у своїй області; `lat` / `lng` — **зсунуте місце**
  (`is_exact: false`). Власні — з точними координатами (`is_exact: true`).
- `bbox` для чужих точок фільтрує за зсунутим місцем — справжнє не можна «намацати» рамкою.
- До 500 точок; якщо їх більше — `truncated: true` (показано найновіші).
- `shared_from_label` — «Від @нік» на приватній точці друга, якою він поділився з вами (B9.4); інакше `null`.
- `marker_item` — значок **автора** з крамниці (`marker_*`, B9.6d) лише на приватній точці, яку бачить сам автор
  або друг, з яким поділилися; публічні й чужі точки — `null` (стандартний гриб, колір за статусом перевірки).
  Невідомий застосунку id — стандартний значок.
- Картка `GET v1-picks/{id}`: `description`, `date_label`, `photo_url` (посилання на 10 хв),
  `disclaimer_label`, `actions` (поки порожній: скарги — B3.12, зміна й видалення — B3.4).
  Чужа приватна, відхилена чи видалена точка → `404 pick_not_found`.

### Аналіз ділянки: `v1-analysis` (B2.9, ADR-015)

```bash
curl -X POST "$SUPABASE_URL/functions/v1/v1-analysis" \
  -H "apikey: $SUPABASE_ANON_KEY" -H "Authorization: Bearer $ACCESS_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{ "lat": 50.4501, "lng": 30.5234, "size_km": 5 }'
```

Відповідь: `area` (центр, `size_label`, точні межі `bbox`), `forest` (`summary_label` і типи лісу
з площею), `top1` / `alternative` (рівні з підписами + `forest_label` — у якому лісі шукати),
`weather` (базова: температура, вологість, опади), `warnings`, `usage`.

| Правило | Помилка |
|---|---|
| Ділянка — тільки у своїй області (і в Pro) | `403 outside_home_region` |
| 10×10 км — лише Pro | `403 pro_required` (+ `message`) |
| Дата далі ніж +3 дні — лише Pro | `403 pro_required` |
| Безкоштовно — 5 аналізів на добу (київський час) | `429 analysis_limit_reached` + `Retry-After` |
| Некоректні поля | `422 validation_error` |
| Немає даних погоди (12 с на всі спроби) | `503 weather_unavailable` + `Retry-After`; аналіз не списано, нову ділянку не створено |

Pro ще не продається (B6.3), тож 10×10 зараз недоступна нікому; застосунок показує її із замком
за `sizes[].lock_label`. Якщо розрахунок упав, списаний аналіз повертається.

---

## 1. GET /regions (список областей)

Публічний довідник 27 регіонів України (24 області + АР Крим + Київ +
Севастополь) для випадаючого списку Home Region.
Без геометрії (`polygon` не віддається). Оновлення регіону профілю —
`PATCH v1-me { home_region_slug }`.

**Auth:** публічний.

```bash
curl "$SUPABASE_URL/functions/v1/regions"
```

### Response 200

```json
{
  "data": [
    {
      "id": 1,
      "name": "Київська",
      "slug": "kyivska",
      "koatuu": "3200000000",
      "katottg": "UA32000000000030281"
    },
    {
      "id": 26,
      "name": "Київ",
      "slug": "kyiv",
      "koatuu": null,
      "katottg": "UA80000000000093317"
    }
  ]
}
```

Поля `koatuu` та `katottg` — **nullable**: для міських регіонів
(Київ, Севастополь) `koatuu = null`. Кожен КАТОТТГ — рівно **19 символів**
(`UA` + 17 цифр); `koatuu` — 10 символів (або `null`).
Сортування — за `name` (ascending) для стабільного UI.
Помилки: `method_not_allowed` (**405**), `db_error` (**500**).

> **Правило для клієнта:** показуй `name`, відправляй на сервер **`slug`**
> (див. [AUTH_FLOW.md](./AUTH_FLOW.md#4-home-region)). Ніколи не хардкодь `id`.

---

## Посилання

- [docs/README.md](./README.md) — quick-start + regression testing
- [docs/DB_SCHEMA.md](./DB_SCHEMA.md) — схема БД, RLS, ER
- [docs/AUTH_FLOW.md](./AUTH_FLOW.md) — JWT, онбординг, Home Region
