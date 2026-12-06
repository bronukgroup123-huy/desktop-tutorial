# Промти: картинки товарів магазину (B9.6d) — 19 товарів

Товари вже є на сервері (`shop_items`, міграція `20261203100000_spores_shop.sql`), але **вимкнені**, доки немає картинок.
Коли надішлете картинку товару, я обріжу й стисну її у WebP, покладу в `flutter_client/assets/shop/…` і
застосую в застосунку. Після цього товар можна вмикати (`UPDATE shop_items SET enabled = true WHERE id = '…'`).

Загальні правила:
- **Без тексту, людей, тварин, логотипів, підписів і рамок** (крім листівок, де рамка — і є товар).
- Стиль фонів і полиць — як у аватарів і шапки профілю: **мальована доросла фентезі-ілюстрація**, теплі
  природні кольори, м'яке світло, дрібні деталі (мох, гриби, листя), без мультяшності.
- Надсилайте **файлом** (щоб месенджер не стискав) і пишіть `id` товару (наприклад `bg_birch_grove`).
- Якщо генератор не вміє потрібну пропорцію — зробіть ближчу, я обріжу.
- Промти в генераторі не перевірено.

**Стан на 06.12:** фони профілю, шафи трофеїв і значки точок — картинки отримано, товари в продажу (PR #209).
Лишилися **листівки «Поділитися»** (3).

| Вид | Скільки | Файл у застосунку | Розмір | Тло |
|---|---|---|---|---|
| Фон профілю | 8 | `assets/shop/profile_bg/<id>.webp` | 1536×1024 (3:2) | на весь кадр |
| Поличка трофеїв | 3 (+ темний дуб) | `assets/shop/trophy_shelf/<id>.webp` (ріжу на рамку й секцію) | 1536×1024 | шафа на весь кадр |
| Значок моїх точок | 5 | `assets/shop/pick_marker/<id>.webp` | 512×512 → 128×128 | біле (приберу) |
| Листівка «Поділитися» | 3 | `assets/shop/share_card/<id>.webp` | 1024×1408 (портрет) | на весь кадр |

---

## Фони профілю (шапка профілю)

> ✅ Готово (03.12): у продажу, PR #209.

Як стоїть у застосунку: шапка профілю, кути заокруглені. **Аватар (коло ~208 pt) — по центру, трохи вище середини**
(центр на ~36 % висоти), там же світіння. **Нижня третина** — ім'я, нік, рівень, бали: вона має бути **спокійною і
темнішою**, без дрібних яскравих деталей. Рамка рівня аватара лишається за рівнем — фон її не замінює.
Поверх фону застосунок і далі малює повільні «спори», що пливуть.

Спільний кінець для всіх 8 промтів (додавайте після опису сцени):

```
Composition for a profile header: landscape 1536×1024. Keep the centre slightly above the middle (where a round avatar will sit, about 40% of the height wide) soft, low-detail and gently glowing, like a clearing of light. The bottom third is calm, darker and low-contrast (text will be placed over it). Main details at the sides and in the background. Painted mature fantasy illustration, natural warm colours, soft volumetric light, fine detail of moss, leaves and small mushrooms, no cartoon style. No people, no animals, no text, no logos, no frame, no vignette border.
```

### `bg_birch_grove` — Березовий гай (60 спор)
```
A sunny birch grove in late summer: slender white birch trunks with black marks on both sides, light green foliage, tall grass with a few small brown birch boletes (Leccinum) at the foot of the trees, warm morning light falling through the leaves into a bright clearing in the middle.
```

### `bg_pine_forest` — Сосновий бір (60 спор)
```
An old pine forest: tall straight pine trunks with orange-brown bark lit by low sun, a carpet of green moss and dry pine needles, a few porcini and yellow chanterelles in the moss at the sides, golden light beams between the trunks towards a bright opening in the middle.
```

### `bg_misty_morning` — Туманний ранок (90 спор)
```
A mixed forest at dawn in thick soft mist: silhouettes of oaks and spruces fading into the fog, dew drops on ferns and spider webs at the sides, pale rose and grey-blue light, a small group of pale mushrooms in the foreground grass, the centre a luminous misty glow.
```

### `bg_mushroom_meadow` — Грибна галявина (120 спор)
```
A magical forest meadow surrounded by old trees: a ring of many different edible mushrooms (porcini, chanterelles, birch boletes, honey fungus on a stump) in soft grass and moss along the edges, wildflowers, warm late-afternoon light, a soft bright space in the centre of the ring.
```

### `bg_fireflies` — Нічні світлячки (150 спор)
```
A forest at night under a deep blue sky with stars between the treetops: hundreds of warm glowing fireflies drifting among ferns and moss, a few softly glowing pale mushrooms on a fallen log at the sides, moonlight from above making a gentle glowing clearing in the centre. Dark, calm, magical, not scary.
```

### `bg_autumn` — Золота осінь (100 спор, продається у вересні–листопаді)
```
A golden autumn deciduous forest: maples, oaks and birches in yellow, orange and red, a thick carpet of fallen leaves, honey fungus clusters on a stump and a few porcini among the leaves at the sides, warm low sun and slowly falling leaves, a bright golden glow in the centre.
```

### `bg_winter` — Зимовий ліс (100 спор, продається у грудні–лютому)
```
A quiet winter forest after snowfall: spruces and pines heavy with fresh snow, soft snowdrifts, a cluster of orange velvet shank mushrooms (Flammulina) on a snowy fallen log at the side, pale blue shadows and warm pink low sun, a soft luminous clearing in the centre. Cosy, not cold-grey.
```

### `bg_spring` — Весняні зморшки (100 спор, продається у березні–травні)
```
An early spring forest: fresh light-green young leaves, white wood anemones and blue scillas carpeting the ground, morel mushrooms (Morchella) with honeycomb caps among last year's leaves at the sides, clear fresh morning light, a bright airy clearing in the centre.
```

---

## Полички трофеїв — готова шафа з рамкою й полицями

> ✅ Готово (03.12): соснова, кам'яна й темний дуб — у продажу; березова — безкоштовна стандартна (PR #209).

Рішення PO 2026-12-03: плоска текстура не дає відчуття вітрини, рамку й полиці малює генератор. Щоб медальйони
стали **точно на полиці** (кількість рядів трофеїв залежить від ширини телефона), шафу ріжу на частини:
- **рамка** — кути й краї (дев'ять частин: кути не тягнуться, краї повторюються) — шафа будь-якої висоти;
- **одна секція** — задня стінка з полицею внизу, з середини шафи; застосунок повторює її для кожного ряду трофеїв.

Тому в промті строгі умови: вигляд **строго спереду**, симетрично, **рамка однакової товщини з усіх боків**,
**рівно три однакові секції**, порожні, без скла й відблисків, без предметів. Розмір 1536×1024.
Файл у застосунку: `assets/shop/trophy_shelf/<id>.webp` (розріжу сам).

Якщо генератор робить секції різної висоти або ставить щось на полиці — допишіть у кінці:
`All three bays are exactly the same height. The shelves are completely empty.`

Спільний кінець для всіх поличок:
```
Strictly frontal orthographic view of an EMPTY wall-mounted trophy display cabinet, perfectly symmetrical, filling the whole 1536×1024 canvas edge to edge (no wall or background around it). A thick frame of equal width on all four sides (about 7% of the canvas height), with a slight bevel and carved edge. Inside: exactly THREE identical horizontal bays of equal height, separated by two shelves, plus the bottom of the frame acting as the third shelf. Each shelf is a thick board: a lighter top surface catching soft light from above and a darker front edge, with a soft shadow falling on the back wall just below it. The back wall is darker than the shelves so that gold and silver medals will stand out. No glass, no reflections, no objects on the shelves, no medals, no text, no logos. Photorealistic, natural material, soft warm light from the top.
```

### `shelf_birch` — Березова поличка (60 спор)
```
Back wall: dark smoked birch planks, vertical, deep warm brown with faint birch-bark marks. Frame: birch logs with natural white-and-black birch bark, rounded, clearly framing the cabinet. Shelves: thick pale birch wood boards with a creamy top surface and a contrasting darker honey-brown front edge, so the shelves are clearly visible against the back wall.
```

### `shelf_pine` — Соснова поличка (60 спор)
```
Back wall: dark aged pine planks, vertical, deep amber-brown with resinous grain and knots. Frame: warm honey-coloured pine with visible knots and a carved bevel. Shelves: thick honey-coloured pine boards with a bright golden top surface and a slightly darker front edge.
```

### `shelf_stone` — Кам'яна поличка (60 спор)
```
Back wall: dark grey fitted slate slabs with a little moss in the joints. Frame: light grey carved limestone blocks with subtle moss in the corners. Shelves: thick light limestone slabs with a pale top surface and a slightly darker front edge.
```

### `shelf_oak` — Темний дуб (можливо, нова стандартна вітрина)
```
Back wall: very dark smoked oak planks, vertical, rich chocolate-brown with fine oak rays. Frame: dark oak with a warm brass-coloured thin inlay line along the inner edge and a carved bevel. Shelves: thick medium-brown oak boards with a warm lit top surface and a darker front edge.
```

## Значки моїх точок (на карті)

> ✅ Готово (06.12): картинки власника в застосунку, товари в продажу.

Як стоїть у застосунку: значок замість стандартного на **ваших** точках і точках, якими ви поділились (публічні точки —
стандартні). На карті він маленький (**~32–40 pt**), тому — **проста, впізнавана форма, товстий контур, мало деталей**.
Усі п'ять — одна форма-«крапля» з грибом усередині, відрізняються кольором і грибом.

Спільний кінець:
```
Single map pin icon: a teardrop map-marker shape with the point at the bottom, a round white inner disc containing the mushroom, thick clean dark outline, slight soft inner shading, readable at 32 pixels. Centered, filling about 85% of a square 512×512 canvas. Pure flat white background (#FFFFFF), no shadow on the background, no text.
```

### `marker_red` — Червоний гриб (30 спор)
```
Marker body in rich red (#C62828); inside the white disc a simple stylised mushroom with a red cap and white stem.
```

### `marker_blue` — Синій гриб (30 спор)
```
Marker body in deep blue (#1565C0); inside the white disc a simple stylised mushroom with a blue cap and white stem.
```

### `marker_porcini` — Білий гриб (50 спор)
```
Marker body in warm chestnut brown (#7A4A21); inside the white disc a stylised porcini mushroom: brown rounded cap, thick pale bulbous stem.
```

### `marker_chanterelle` — Лисичка (50 спор)
```
Marker body in golden orange (#E08A00); inside the white disc a stylised chanterelle: funnel-shaped yellow-orange cap with a wavy edge and false gills running down the stem.
```

### `marker_gold` — Золотий гриб (80 спор)
```
Marker body in polished metallic gold with a soft shine (#D4A017 with lighter highlights); inside the white disc a stylised golden mushroom with a small sparkle next to it. Looks precious but stays simple and readable.
```

---

## Листівки «Поділитися»

Як стоїть у застосунку: картинка, яку людина надсилає, коли ділиться прогнозом або знахідкою. Застосунок малює **поверх**
листівки текст, рівень прогнозу, гриби й назву місця — тому **середина має бути порожньою й світлою** (пергамент), а
прикраса — лише по краях (рамка ~8–10 % ширини). Внизу ~12 % висоти — смуга для підпису «Грибний Радар», теж спокійна.

Спільний кінець:
```
Portrait card 1024×1408. A decorative frame only around the edges (about 9% of the width), the whole centre is an empty, plain, light warm parchment area for text (no drawings, no texture spots in the centre). The bottom 12% is a calm plain band. Painted illustration, natural colours, fine detail, no text, no letters, no logos.
```

### `card_forest` — Лісова листівка (40 спор)
```
Frame made of green moss, ferns, small forest mushrooms (porcini, chanterelles, birch boletes) and acorns growing along all four edges, a few blueberries in the corners, on light warm parchment.
```

### `card_autumn` — Осіння листівка (40 спор)
```
Frame made of yellow, orange and red autumn leaves (maple, oak, birch), honey fungus clusters and rowan berries along all four edges, on light warm parchment.
```

### `card_winter` — Зимова листівка (40 спор)
```
Frame made of snowy spruce branches, pine cones, red rowan berries, frost patterns and a few orange velvet shank mushrooms in the corners, on light cool-white parchment with a hint of frost at the very edges.
```
