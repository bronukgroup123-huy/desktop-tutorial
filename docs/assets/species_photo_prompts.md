# Промти: фото молодого й дорослого гриба — група «Популярні» (54 види)

Один промт — одна картинка: **молодий гриб ліворуч, дорослий праворуч**, на чисто білому тлі, між ними порожній проміжок.
Картинку розріжу на два файли (`assets/species/small/<id>.webp` і `assets/species/large/<id>.webp`), приберу тло
скриптом `scripts/species_photos/cutout.py` і поставлю в довідник — як у Топ-20 та отруйних.

- Стиль — як у наявних фото Топ-20 (фотореалістична ботанічна ілюстрація, ракурс збоку й трохи знизу).
- Якщо генератор зближує гриби — допишіть у кінці: `Leave at least a quarter of the canvas width empty between them.`
- Якщо генератор робить лише квадрат — замініть `2048×1024` на `1024×1024`.
- Надсилайте файлом, не фото (щоб месенджер не стискав), і пишіть номер або назву гриба.
- Промти в генераторі не перевірено; ознаки — зі «Швидкої картки» довідника.
- З № 18 кольори звірено з фото довідника (рядок `COLORS` з відтінками й hex-зразками): генератор схильний
  пересичувати в жовте й оранжеве, тому в промтах — «природні, трохи приглушені кольори».
- Мухомори й поплавки (№ 23–25, 28–29) та опеньок літній (№ 26) мають отруйних двійників: у промтах окремо
  виписано ознаки, які мають бути видно (вольва, кільце, рубчастий край).

## 1. Їжовик рудуватий (*Hydnum rufescens*) — `hydnum_rufescens`
Головне: рудувато-оранжева шапка; під нею шипики, які НЕ спускаються на ніжку (на відміну від їжовика жовтуватого).

```
Photorealistic botanical illustration of TWO specimens of Terracotta Hedgehog (Hydnum rufescens) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small rounded convex cap with the edge slightly curled under, smooth dry matte bright rusty orange; underneath short pale cream SPINES (teeth) instead of gills, ending at the top of the stem; short thick solid whitish stem.

RIGHT — mature: fleshy cap flattened with a slightly sunken center and a wavy, lobed edge, smooth dry matte rusty orange to reddish-ochre; underneath dense soft pale cream-orange SPINES (teeth) instead of gills that END at the top of the stem and do NOT run down it; short cylindrical solid whitish to pale cream stem, slightly off-center.

A little natural soil only at the very base of each stem. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 2. Їжовик ямчастий (*Hydnum umbilicatum*) — `hydnum_umbilicatum`
Головне: глибока ямка в центрі шапки; шипики СПУСКАЮТЬСЯ на ніжку; ніжка тонка й довга.

```
Photorealistic botanical illustration of TWO specimens of Depressed Hedgehog (Hydnum umbilicatum) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small convex cap already showing a shallow dimple in the center, smooth dry pale apricot-orange; underneath short cream-white SPINES (teeth) instead of gills, running a little down the stem; slender cream stem.

RIGHT — mature: thin cap 4–5 cm with a DEEP, clearly visible navel-like pit in the center and a wavy edge, smooth dry apricot to reddish-orange; underneath cream to pale orange SPINES (teeth) up to 7 mm that RUN DOWN onto the upper stem; long slender cylindrical stem, slightly curved, cream to pale orange, lighter than the cap.

A little natural soil only at the very base of each stem. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 3. Альбатрел злитий (*Albatrellus confluens*) — `albatrellus_confluens`
Головне: товста кремово-оранжева шапка з хвилястим краєм; знизу дрібні пори, що спускаються на ніжку; товста біла ніжка.

```
Photorealistic botanical illustration of TWO specimens of Fused Polypore (Albatrellus confluens) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small thick convex cap, dry matte creamy pale orange; underneath a white surface of tiny pores (no gills); short thick white stem.

RIGHT — mature: one thick fleshy cap 10–12 cm, flattened with a wavy, lobed, irregular edge, dry matte surface, creamy apricot-orange with pinkish-buff tones; underneath a cream surface of very fine round PORES (no gills) that runs down onto the upper stem; thick, solid, smooth white stem, slightly off-center.

A little natural soil only at the very base of each stem. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 4. Альбатрел овечий (*Albatrellus ovinus*) — `albatrellus_ovinus`
Головне: шапка біла чи кремова з сіруватим відтінком (не оранжева, як у злитого); ніжка горбкувата.

```
Photorealistic botanical illustration of TWO specimens of Sheep Polypore (Albatrellus ovinus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small thick convex cap, dry matte off-white to cream; underneath a white surface of tiny pores (no gills); short thick white stem.

RIGHT — mature: one thick fleshy cap 10–14 cm, flattened with a wavy, lobed edge, dry matte surface, white to cream with a faint greyish-yellow tint and a few fine cracks; underneath a white to cream surface of very fine almost invisible PORES (no gills) that runs down onto the upper stem; thick, solid, white, slightly lumpy uneven stem, a little off-center. Soft grey shading so the white mushrooms stand out from the white background.

A little natural soil only at the very base of each stem. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 5. Білий гриб сосновий (*Boletus pinophilus*) — `boletus_pinophilus`
Головне: темна червоно-коричнева (винна) шапка; трубочки; бульбоподібна ніжка з коричневою сіточкою.

```
Photorealistic botanical illustration of TWO specimens of Pine Bolete (Boletus pinophilus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small round cap like a dark wine-brown bun sitting on a big fat barrel-shaped stem; underneath a white tube surface; stem white with a fine light-brown net pattern.

RIGHT — mature: large fleshy cap 15 cm, dark red-brown to mahogany with a faint purplish tint, lighter toward the edge, slightly uneven surface; underneath a creamy-yellow surface of fine TUBES/pores (no gills); thick bulbous white to pale-brown stem covered with a clear reddish-brown NET pattern.

A little natural soil and a few pine needles only at the very base of each stem. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 6. Білий гриб сітчастий (*Boletus reticulatus*) — `boletus_reticulatus`
Головне: світла кавово-бура оксамитова шапка, часто з тріщинками-сіточкою; ніжка горіхового кольору з сіточкою на всю довжину.

```
Photorealistic botanical illustration of TWO specimens of Summer Bolete (Boletus reticulatus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small round cap like a light coffee-brown velvety bun on a fat barrel-shaped stem; underneath a white tube surface; stem light hazel-brown with a fine pale net pattern.

RIGHT — mature: large fleshy cap 15 cm, light coffee to grey-brown, velvety and matte, with a fine pattern of small cracks like a net; underneath a cream to olive-yellow surface of fine TUBES/pores (no gills); tall thick stem, light hazel-brown, covered almost to the base with a clear raised pale NET pattern.

A little natural soil only at the very base of each stem. A fallen oak leaf next to one base is fine. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 7. Глива дубова (*Pleurotus dryinus*) — `pleurotus_dryinus`
Головне: біло-сірувата повстиста шапка; пластинки спускаються на ніжку; на ніжці ледь помітне кільце, на краю шапки кілька білих клаптиків (павутини немає).

```
Photorealistic botanical illustration of TWO specimens of the Veiled Oyster mushroom (Pleurotus dryinus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small firm convex cap with the edge rolled down, whitish-grey, finely felted and matte; underneath dense white GILLS running down the stem; short thick white stem, slightly off-center.

RIGHT — mature: fleshy convex-flat cap 10 cm, off-center on the stem, whitish to pale yellowish-grey, finely felted and matte, with a few small flat white skin-like flakes along the cap edge; underneath dense white to pale cream GILLS that run far down the stem; short thick white stem narrowing toward the base, with a faint narrow whitish ring zone in the upper part.

Each one attached at its base to a small piece of oak bark (only a small piece, not a whole log). NO cobweb, NO spider web, NO threads or strands between the cap and the stem, NO cortina, NO hanging veil. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 8. Глива легенева (*Pleurotus pulmonarius*) — `pleurotus_pulmonarius`
Головне: біло-сіра шапка-віяло, прикріплена збоку; білі пластинки спускаються на дуже коротку бічну ніжку.

```
Photorealistic botanical illustration of TWO specimens of Pale Oyster (Pleurotus pulmonarius) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small fan-shaped cap, smooth pale whitish-grey, with a tiny side stem.

RIGHT — mature: fan- or tongue-shaped cap 8 cm with a thin wavy edge, smooth, whitish-grey with a slightly darker center; underneath white to cream GILLS that run down onto a very short lateral (side) stem.

Each one attached at its base to a small piece of tree bark (only a small piece, not a whole log). Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 9. Гриб-зонтик великий (*Macrolepiota procera*) — `macrolepiota_procera`
Головне: велика шапка-«парасолька» з бурими лусками й горбиком; дуже висока ніжка з тигровим візерунком і рухомим кільцем.

```
Photorealistic botanical illustration of TWO specimens of Parasol Mushroom (Macrolepiota procera) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: young closed egg- or drumstick-shaped cap covered with brown scales, on a tall thin snake-skin patterned stem.

RIGHT — mature: huge flat parasol cap 25 cm with a dark brown bump in the center, covered with concentric shaggy brown scales on a pale background; underneath dense free white GILLS; very tall slender stem with a bulb at the base, covered with a brown zig-zag snake-skin pattern, with a thick double movable RING.

A little natural soil only at the very base of each stem. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 10. Гриб-зонтик сосковидний (*Macrolepiota mastoidea*) — `macrolepiota_mastoidea`
Головне: менший зонтик із великим гострим соскоподібним горбиком; ніжка тонка, без тигрового візерунка.

```
Photorealistic botanical illustration of TWO specimens of Slender Parasol (Macrolepiota mastoidea) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: young bell-shaped cap with a pointed tip and fine pale brown scales, on a slender stem.

RIGHT — mature: parasol cap 10 cm with a large pointed nipple-like bump in the center, cream to pale beige with fine brown granular scales; underneath free soft white to cream GILLS; slender stem with a small bulb at the base, covered with fine light-brown scales (no strong snake-skin pattern), with a narrow movable RING.

A little natural soil only at the very base of each stem. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 11. Зеленушка (*Tricholoma equestre*) — `tricholoma_equestre`
Головне: зеленувато-жовта шапка з бурими лусочками в центрі; яскраві сірчано-жовті пластинки; жовта ніжка. Умовно їстівна.

```
Photorealistic botanical illustration of TWO specimens of Yellow Knight (Tricholoma equestre) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small convex cap, greenish-yellow with a brownish center, on a short yellow stem.

RIGHT — mature: fleshy cap 10 cm, flattened with a raised wavy edge, greenish-yellow to sulphur-olive with fine brownish pressed scales in the center; underneath dense bright sulphur-yellow GILLS; cylindrical stem widening at the base, smooth, sulphur-yellow to greenish-yellow.

A little natural soil and a few pine needles only at the very base of each stem. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 12. Клавуліна зморшкувата (*Clavulina coralloides*) — `clavulina_coralloides`
Головне: білий кущик-корал із товстими зморшкуватими гілками з тупими кінчиками.

```
Photorealistic botanical illustration of TWO specimens of Crested Coral (Clavulina coralloides) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small compact white coral fruit body with a few short thick blunt branches.

RIGHT — mature: white to cream coral-like fruit body 10 cm tall, many thick, wrinkled, irregular branches with blunt rounded tips growing from a short thick whitish base; smooth surface, no gills and no cap.

A little natural soil only at the very base of each stem. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 13. Лисичка Фріза (*Cantharellus friesii*) — `cantharellus_friesii`
Головне: маленька оранжево-рожева лисичка; під шапкою товсті роздвоєні складки (не пластинки), що спускаються на ніжку.

```
Photorealistic botanical illustration of TWO specimens of Fries's Chanterelle (Cantharellus friesii) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: tiny convex orange cap on a thin orange stem.

RIGHT — mature: small funnel-shaped cap 4 cm with a wavy lobed edge, velvety bright orange with a pinkish tint; underneath thick, blunt, forked orange-pink RIDGES (false gills, not true gills) running down the stem; thin cylindrical stem the same color as the cap.

A little natural soil only at the very base of each stem. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 14. Лисичка аметистова (*Cantharellus amethysteus*) — `cantharellus_amethysteus`
Головне: жовта лисичка з ледь помітним бузково-фіолетовим нальотом на шапці — розмиті плями, більше до країв (не цятки); товсті роздвоєні складки.

```
Photorealistic botanical illustration of TWO specimens of the Amethyst Chanterelle (Cantharellus amethysteus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small convex yellow cap with a very faint lilac blush toward the edge, on a short thick pale-yellow stem; underneath thick forked pale-yellow RIDGES (false gills).

RIGHT — mature: funnel-shaped cap 8 cm with a wavy edge, pale to warm yellow; on the cap surface a SUBTLE, barely noticeable lilac-violet tint — soft blurry diffuse patches that fade into the yellow, spread over the cap and concentrated mostly toward the OUTER EDGE and wavy margin (the center stays mostly plain yellow), like a faint watercolor wash; NOT dots, NOT speckles, NOT spots, NOT distinct scales; the cap reads as yellow at first glance. Underneath thick, forked pale-yellow RIDGES (false gills, not true gills) running far down the stem; firm pale-yellow stem narrowing downward.

A little natural soil only at the very base of each stem. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 15. Лисичка жовта (*Craterellus lutescens*) — `craterellus_lutescens`
Головне: бура лійка з отвором у центрі; знизу рожево-оранжеві рідкі складочки; порожниста яскраво-жовто-оранжева ніжка.

```
Photorealistic botanical illustration of TWO specimens of Yellow-foot Craterellus (Craterellus lutescens) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small brownish funnel on a thin bright yellow-orange stem.

RIGHT — mature: thin brown funnel-shaped cap 5 cm with an open hole in the center leading into the hollow stem, wavy lobed edge, fibrous; underneath sparse low pinkish-orange wrinkled RIDGES (no true gills); hollow bright yellow-orange stem narrowing downward.

A little natural soil and a few pine needles only at the very base of each stem. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

### 15а. Лисичка жовта — зовсім молода, окремо (лише `small`)
Один гриб на картинці — замінює молодого з промта №15 (`assets/species/small/craterellus_lutescens.webp`).

```
Photorealistic botanical illustration of a single VERY YOUNG Yellow-foot Craterellus mushroom (Craterellus lutescens), just emerged, isolated on a pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Square 1024×1024 canvas, the whole mushroom centered and filling about 80% of the canvas height.

View: from the side and slightly from below, so the underside of the cap is visible.

Cap: tiny, about 1.5 cm across, not yet opened into a funnel — slightly convex with the edge still curled under and only a small shallow dimple in the center; thin, fibrous, warm brown with an orange tint.
Underside: smooth to faintly wrinkled, pale pinkish-orange, with only the first very low blunt RIDGES just starting to form (no true gills).
Stem: thin and relatively tall compared to the cap, hollow, bright yellow-orange, smooth, slightly narrowing toward the base.

A little natural soil and one or two spruce needles only at the very base of the stem. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 16. Лисичка сіра (*Craterellus cinereus*) — `craterellus_cinereus`
Головне: темно-сіра лійка; товсті роздвоєні попелясто-сірі складки (не гладка, як у лійковика); порожниста ніжка.

```
Photorealistic botanical illustration of TWO specimens of Ashen Chanterelle (Craterellus cinereus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small dark grey funnel on a short grey stem.

RIGHT — mature: thin funnel-shaped cap 6 cm, deeply sunken, with a wavy torn edge, fibrous-shaggy dark grey to sooty brown; underneath thick, sparse, forked ash-grey RIDGES running down the stem; hollow grey stem narrowing downward, smoothly continuing into the cap.

A little natural soil only at the very base of each stem. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 17. Лисичка трубчаста (*Craterellus tubaeformis*) — `craterellus_tubaeformis`
Головне: сіро-бура лійка з отвором; знизу жовтуваті складочки; порожниста жовта ніжка, довша за ширину шапки.

```
Photorealistic botanical illustration of TWO specimens of Winter Chanterelle (Craterellus tubaeformis) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small brownish convex cap on a thin yellow stem.

RIGHT — mature: thin funnel cap 5 cm with a hole in the center, wrinkled, grey-brown; underneath narrow blunt yellowish-grey RIDGES connected by cross veins; hollow yellow stem, longer than the cap width.

A little natural soil and a few pine needles only at the very base of each stem. Soft diffused studio light from the upper left, gentle natural shading, realistic textures, natural colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 18. Маслюк білий (*Suillus placidus*) — `suillus_placidus`
Головне: шапка кремово-біла, як слонова кістка, волога-блискуча; низ кремовий до блідо-охряного; ніжка біла з бурими крапками, БЕЗ кільця. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of White Suillus (Suillus placidus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: ivory white to creamy white cap (#EFE9D6, #E3D9BC); pores pale cream to light buff (#E6D7AE, #D4BC8A); stem white with small brown dots.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small hemispherical ivory-white moist cap; underneath pale cream small pores; short white stem.

RIGHT — mature: convex cap 8 cm, smooth, slightly moist and softly shiny, ivory-white to creamy white; underneath pale cream to light buff small round PORES (no gills); cylindrical white stem with small brown dots in the upper part, NO ring.

A little natural soil and a few pine needles only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 19. Маслюк жовто-бурий (*Suillus variegatus*) — `suillus_variegatus`
Головне: холодна піщано-сірувато-бура шапка, УСЯ рівномірно вкрита дрібними білуватими волокнисто-зернистими пластівцями (без білого обідка по краю); пори дрібні, кольору кориці; ніжка вохряно-жовта, без кільця. (Звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of the Velvet Bolete (Suillus variegatus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLOR IS CRITICAL: COOL, muted, dusty sandy grey-brown — like dry sand, light tan and greyish khaki (approximately #A9906A, #9A8466, #8B7558). NO orange, NO red, NO rust, NO warm golden tones. Low saturation.

CAP SURFACE IS CRITICAL: the WHOLE cap surface, evenly from the center to the edge, is densely covered with tiny pale, almost whitish-cream fibrous granules and felty flecks on the sandy grey-brown background, giving a frosted, speckled, suede-like look. NO separate white band or rim along the cap edge — the speckling is uniform over the entire cap.

View for both: from the side and slightly from below, so a part of the underside is visible.

LEFT — young: small thick hemispherical cap with a rounded edge, cool sandy grey-brown, the whole surface densely frosted with tiny whitish fibrous granules; underneath very fine cinnamon-brown pores; short thick dull yellow stem, paler toward the base.

RIGHT — mature: thick broadly convex dome-shaped cap 10 cm with a rounded edge, dry and matte, cool sandy grey-brown, the whole surface densely frosted with tiny whitish fibrous granules and flecks. Underneath a surface of very fine PORES (no gills) in cinnamon to rusty brown, with only a very thin pale cream line at the very margin on the underside. Thick cylindrical smooth stem, dull ochre-yellow, paler and almost whitish at the base, NO ring.

A few pine needles only at the very base of each stem. Soft neutral diffused daylight (cool, not golden), gentle natural shading, realistic textures, natural muted colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 20. Маслюк зернистий (*Suillus granulatus*) — `suillus_granulatus`
Головне: шапка рожево-каштанова до руда-коричневої, блискуча; низ БЛІДО-кремовий, майже білий; ніжка біла з ледь помітними рудуватими зернятками, БЕЗ кільця. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Weeping Bolete (Suillus granulatus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap pinkish chestnut-brown to warm cinnamon-brown (#9A5B45, #B07A55); pores very pale cream, almost white (#F2EBD3, #E9DEB8); stem white to ivory (#F3EFE2) with tiny reddish-brown granules. NOT bright yellow, NOT orange.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small hemispherical glossy pinkish-brown cap; underneath very pale cream pores with one or two tiny milky droplets; short white stem.

RIGHT — mature: convex cap 8 cm, smooth, glossy and slightly sticky, pinkish chestnut-brown, the color slightly lighter toward the edge; underneath very pale cream, almost white small PORES (no gills) with only a few tiny barely visible milky droplets; cylindrical white to ivory stem with a faint pale yellowish tint at the top and tiny reddish-brown granules mostly in the upper part, NO ring.

A little natural soil and a few pine needles only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 21. Маслюк модриновий (*Suillus grevillei*) — `suillus_grevillei`
Головне: шапка тьмяна абрикосово-руда до золотисто-бурої, слизиста; низ вохряно-жовтий; біле плівчасте кільце на ніжці; під модриною. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Larch Bolete (Suillus grevillei) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap dull apricot-orange to golden tan (#C98A4B, #D19B5C); pores ochre-yellow to golden-tan (#C9A25E); stem pale yellowish above a whitish ring, reddish-brown and fibrous below.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small hemispherical apricot-tan slimy cap, the pores still covered by a whitish veil; short pale stem.

RIGHT — mature: convex cap 10 cm, smooth, slimy and softly glossy, dull apricot-orange to golden tan; underneath ochre-yellow small angular PORES (no gills); cylindrical stem with a distinct whitish membranous RING in the upper part, pale yellowish above the ring and reddish-brown, fibrous below it.

A little natural soil and a few larch needles only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 22. Моховик тріщинуватий (*Xerocomellus chrysenteron*) — `xerocomellus_chrysenteron`
Головне: оливково-бура оксамитова шапка, з віком у тріщинах, у яких видно світлу, трохи рожевувату м'якоть; ніжка вгорі жовта, нижче червона. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Red Cracking Bolete (Xerocomellus chrysenteron) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap olive-brown to dark olive (#6E6440, #7D7048); cracks pale buff with a faint pink tint (#E3C9A8); pores olive-yellow (#B8A548); stem yellow at the top, carmine-red streaked below (#A8333A), whitish base.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small velvety olive-brown cap, not cracked yet; underneath olive-yellow pores; slender yellow stem with red streaks below.

RIGHT — mature: convex cap 7 cm, velvety, olive-brown, cracked into a mosaic with pale buff, faintly pinkish flesh visible in the cracks; underneath olive-yellow large angular PORES (no gills); slender stem, yellow at the top and streaked carmine-red below, whitish at the very base.

A little natural soil only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 23. Мухомор високий (*Amanita excelsa*) — `amanita_excelsa`
Головне: сіра до сіро-бежевої шапка з сірувато-білими пластівцями; біле кільце; бульба біля основи. Умовно їстівний — новачкам НЕ збирати, легко сплутати з мухомором пантерним. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Grey Spotted Amanita (Amanita excelsa) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap ash-grey to grey-beige (#9C968C, #8E877C) with whitish-grey flaky warts; gills and stem white.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: young rounded grey cap densely covered with whitish-grey flaky warts, on a white stem with a swollen bulb.

RIGHT — mature: convex-flat cap 10 cm, ash-grey to grey-beige with many soft whitish-grey flaky patches; underneath free white GILLS; tall white stem with a large grooved white RING and a swollen BULB at the base.

The very base of each stem is cleanly visible and NOT covered by soil, so the sac-like volva is clearly seen. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 24. Мухомор червоніючий (*Amanita rubescens*) — `amanita_rubescens`
Головне: бежево-рожева до червонувато-бурої шапка зі світлими пластівцями; ніжка біла з рожевим відтінком; пошкоджені місця ЧЕРВОНІЮТЬ; кільце з рисками. Умовно їстівний — новачкам НЕ збирати. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of The Blusher (Amanita rubescens) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap pinkish-beige to reddish-brown (#B89A86, #8E6A58) with pale greyish-pink warts; gills white; stem white flushed with pink.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: young rounded pinkish-beige cap with pale warts, on a stem with a bulb; a small bitten spot on the stem turning pinkish-red.

RIGHT — mature: convex-flat cap 10 cm, pinkish-beige to reddish-brown with pale greyish-pink flaky patches; underneath free white GILLS; white stem flushed with pink, with a striated white RING and a swollen BULB at the base; a small damaged spot on the base clearly turning PINKISH-RED.

The very base of each stem is cleanly visible and NOT covered by soil, so the sac-like volva is clearly seen. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 25. Мухомор шафрановий (*Amanita crocea*) — `amanita_crocea`
Головне: абрикосово-шафранова гладка шапка з рубчастим краєм; кільця НЕМАЄ; біла мішкоподібна вольва біля основи. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Saffron Ringless Amanita (Amanita crocea) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap apricot to saffron-orange (#E0A060, #D98B45), paler toward the edge; gills cream; stem pale cream-orange with a zig-zag pattern; volva white.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: young egg-shaped apricot-orange cap just emerging from a white sac-like volva.

RIGHT — mature: cap 10 cm, bell-shaped to flat with a broad bump, smooth, apricot to saffron-orange, paler toward the finely STRIATED (grooved) margin; underneath free cream GILLS; tall pale cream-orange stem with a faint zig-zag pattern, NO ring, emerging from a large white SAC-like VOLVA.

The very base of each stem is cleanly visible and NOT covered by soil, so the sac-like volva is clearly seen. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 26. Опеньок літній (*Kuehneromyces mutabilis*) — `kuehneromyces_mutabilis`
Головне: медово-коричнева шапка, двоколірна (світліший центр, темніший край); кільце; нижче кільця ніжка темна й луската. Обережно: схожий на смертельну галерину облямовану! (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Sheathed Woodtuft (Kuehneromyces mutabilis) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap honey-tan to cinnamon (#B88A55, #9C6B3E) with a lighter tan center; gills pale tan to rusty brown; stem pale above the ring, dark brown and scaly below.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small convex honey-tan cap with the edge rolled in, on a thin scaly stem with a tiny ring.

RIGHT — mature: convex-flat cap 5 cm with a low bump, honey-tan with a distinctly two-toned water-soaked look (darker edge, lighter center); underneath crowded pale tan to rusty-brown GILLS; slender stem, pale and smooth above a small RING, dark brown and covered with small shaggy scales below it.

Each one attached at its base to a small piece of tree bark (only a small piece, not a whole log). Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 27. Опеньок темний (*Armillaria ostoyae*) — `armillaria_ostoyae`
Головне: рожево-бура шапка, густо вкрита темно-бурими лусочками; біле ватяне кільце; ніжка кремова, нижче кільця з бурими лусочками. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Dark Honey Fungus (Armillaria ostoyae) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap pinkish-brown to cinnamon-brown (#9E7560, #8A6450) densely covered with dark brown scales; gills whitish-cream; stem cream-white with a white cottony ring and brown scales below.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small hemispherical pinkish-brown cap densely covered with dark scales, the edge connected to the stem by a white cottony veil.

RIGHT — mature: convex cap 7 cm with a central bump, pinkish-brown densely covered with small dark brown scales; underneath crowded whitish-cream GILLS; cream-white fibrous stem thickening toward the base, with a white cottony RING and brownish scales below it.

Each one attached at its base to a small piece of tree bark (only a small piece, not a whole log). Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 28. Поплавок жовто-коричневий (*Amanita fulva*) — `amanita_fulva`
Головне: доросла шапка пласка, краї загнуті ДОГОРИ (як тарілочка), у центрі темніший горбик-сосок; край рубчастий, світліший; кільця НЕМАЄ; біла мішкоподібна вольва. Схожий на смертельно отруйні мухомори! (Звірено з фото власника.)

```
Photorealistic botanical illustration of TWO specimens of the Tawny Grisette (Amanita fulva) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap center tawny orange-brown (#A8703E, #B98250) fading to pale cream at the striated margin (#E8DCC0); gills white to cream; stem pale cream-yellowish (#E6D9A8); volva white.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: egg-shaped to bell-shaped tawny cap just emerging from a white sac-like volva, the edge still turned down.

RIGHT — mature: thin cap 8 cm, fully opened, FLAT and slightly SAUCER-SHAPED — the margin TURNED UPWARD, not drooping; in the very center a distinct small pointed knob (UMBO, nipple) in darker tawny brown; the cap color tawny orange-brown in the center fading to pale cream toward the edge; a strongly STRIATED (grooved, comb-like) margin. Underneath free white to cream GILLS, clearly visible because the edge turns up. Tall, slender, smooth pale cream-yellowish stem, NO ring, emerging from a white SAC-like VOLVA at the base.

The very base of each stem is cleanly visible and NOT covered by soil, so the sac-like volva is clearly seen. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 29. Поплавок сірий (*Amanita vaginata*) — `amanita_vaginata`
Головне: опукло-розпростерта шапка БЕЗ горбика; центр темний оливково-сірий, до краю світліший; широкий рубчастий край (темні риски на світлому); ніжка сірувато-бежева в білих пластівцях; кільця НЕМАЄ; біла мішкоподібна вольва. Схожий на смертельно отруйні мухомори! (Звірено з фото власника.)

```
Photorealistic botanical illustration of TWO specimens of the Grisette (Amanita vaginata) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap center dark olive-grey to sooty grey-brown (#4F4A40, #5E584C), lighter greyish-brown toward the edge (#8A8274); striated margin with dark grey-violet lines on a pale whitish ground (#5A5260 on #E4E0DA); gills white; stem pale greyish-beige (#CFC6B4) with whitish flakes; volva white.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: egg-shaped to bell-shaped dark grey cap just emerging from a white sac-like volva, the edge still turned down.

RIGHT — mature: cap 9 cm, broadly convex to flattened with a gentle smooth dome, NO pointed knob and NO nipple in the center; dark olive-grey to sooty grey-brown in the center, gradually lighter greyish-brown toward the edge, with a few tiny white specks; a wide, strongly STRIATED (grooved, comb-like) margin of fine dark grey-violet lines on a pale whitish ground. Underneath free white GILLS. Tall cylindrical stem, pale greyish-beige, finely covered with small whitish flakes and fibrous scales (a subtle snake-skin texture), NO ring, emerging from a loose, tall, white membranous SAC-like VOLVA at the base.

The very base of each stem is cleanly visible and NOT covered by soil, so the sac-like volva is clearly seen. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 30. Підберезник грабовий (*Leccinellum pseudoscabrum*) — `leccinellum_pseudoscabrum`
Головне: сіро-бура з оливковим відтінком зморшкувата шапка; ніжка світло-сіра в темних лусочках-«стружці»; під грабом. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Hazel Bolete (Leccinellum pseudoscabrum) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap grey-brown to olive-grey (#7D7263, #8A8068); pores grey-olive; stem pale grey with dark grey-brown scales.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small rounded grey-brown cap on a scaly pale stem.

RIGHT — mature: convex cap 10 cm, grey-brown with an olive tint, uneven and wrinkled, slightly cracked; underneath grey-olive tiny PORES (no gills); tall pale grey stem covered with dark grey-brown fibrous scales like wood shavings, slightly curved.

A little natural soil only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 31. Підберезник жовто-бурий (*Leccinum versipelle*) — `leccinum_versipelle`
Головне: абрикосово-оранжева шапка; ніжка біла, густо вкрита ЧОРНО-сірими лусочками; під березою. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Orange Birch Bolete (Leccinum versipelle) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap apricot-orange (#D88A4E, #C97A40); pores light grey; stem white densely covered with black-grey scales.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small round apricot-orange cap, the edge slightly overhanging, on a fat white stem with black scales.

RIGHT — mature: large convex cap 15 cm, apricot-orange, slightly velvety, the skin overhanging the edge; underneath light grey tiny PORES (no gills); tall thick white stem densely covered with dark grey to BLACK scales.

A little natural soil and a fallen birch leaf only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 32. Підберезник різнокольоровий (*Leccinum variicolor*) — `leccinum_variicolor`
Головне: темно-бура до мишачо-сірої шапка з білуватими плямами; ніжка біла з темними лусочками, біля основи синьо-зелена. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Mottled Bolete (Leccinum variicolor) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap dark brown to mouse-grey (#5E4A40, #7A6A60) with whitish mottled patches; pores whitish-cream; stem white with dark scales, blue-green tint at the very base.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small round dark grey-brown mottled cap on a scaly white stem.

RIGHT — mature: convex cap 10 cm, dark brown to mouse-grey, MOTTLED with pale whitish patches and streaks; underneath whitish-cream tiny PORES (no gills); tall white stem covered with dark scales, with a blue-green tint at the very base.

A little natural soil only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 33. Підберезник тополевий (*Leccinum duriusculum*) — `leccinum_duriusculum`
Головне: сіро-бежева до сіро-бурої шапка, часто з дрібними тріщинами; масивна ніжка в сіро-бурих лусочках; під тополею. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Slate Bolete (Leccinum duriusculum) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap grey-beige to grey-brown (#9A8B78, #7F7262); pores light grey; stem whitish with grey-brown scales, blue-green tint at the base.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small round grey-beige cap on a fat scaly stem.

RIGHT — mature: large convex cap 15 cm, grey-beige to grey-brown, finely cracked; underneath light grey tiny PORES (no gills); massive spindle-shaped whitish stem densely covered with grey-brown fibrous scales, with a blue-green tint at the base.

A little natural soil only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 34. Підгруздь (*Russula delica*) — `russula_delica`
Головне: біла чи кремова щільна шапка-лійка з вохряними плямами; пластинки спускаються на коротку товсту ніжку; молочного соку НЕМАЄ. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Milk-white Brittlegill (Russula delica) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap white to cream (#EFEBE0) with ochre-brown stains; gills white to cream; stem white.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small hemispherical white cap with soil grains on top, on a short thick stem.

RIGHT — mature: funnel-shaped cap 12 cm, very firm, dry and matte, white to cream with a few ochre-brown stains and soil grains stuck to it; underneath crowded white to cream GILLS running slightly down the stem; short, thick, solid white stem. Soft grey shading so the white mushroom stands out.

A little natural soil only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 35. Підосичник білоніжковий (*Leccinum albostipitatum*) — `leccinum_albostipitatum`
Головне: цегляно-руда до оранжево-бурої шапка; ніжка біла з білими пухнастими лусочками (без темних); під осикою. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of White-stemmed Aspen Bolete (Leccinum albostipitatum) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap brick-red to orange-brown (#B0553A, #A8603F); pores greyish-white; stem white with white raised scales.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small round brick-red cap on a thick white stem with white fluffy scales.

RIGHT — mature: large convex cap 18 cm, brick-red to orange-brown; underneath greyish-white tiny PORES (no gills); tall massive white stem covered with WHITE raised fluffy scales (no dark scales), slightly rusty at the very bottom.

A little natural soil and a fallen aspen leaf only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 36. Рамарія гроновидна (*Ramaria botrytis*) — `ramaria_botrytis`
Головне: кущ-корал на товстій білій основі; гілки блідо-рожево-бежеві, кінчики винно-рожеві. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Clustered Coral (Ramaria botrytis) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: branches pale pinkish-beige (#D9B8A8, #CFA898) with wine-pink tips (#B5707A); thick base white.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small compact cauliflower-like coral, pale pinkish-beige with pink tips.

RIGHT — mature: large fleshy coral fruit body 12 cm, like a cauliflower: a thick white trunk-like base dividing into many short thick pale pinkish-beige branches with blunt wine-pink tips; no cap and no gills.

A little natural soil only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 37. Рижик ялиновий (*Lactarius deterrimus*) — `lactarius_deterrimus`
Головне: тьмяно-оранжева шапка із ЗЕЛЕНИМИ плямами; яскраво-оранжеві пластинки, що зеленіють; під ялиною. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of False Saffron Milkcap (Lactarius deterrimus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap dull pale orange to apricot (#D9A06A) with grey-green stains (#8A9A70); gills bright orange (#E8873A); stem orange with green spots.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small convex dull orange cap with the edge rolled in, on a short orange stem.

RIGHT — mature: funnel-shaped cap 7 cm, dull pale orange with faint concentric rings and GREY-GREEN stains; underneath bright orange GILLS with green bruises; short hollow orange stem with green spots.

A little natural soil and a few spruce needles only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 38. Рижик ялицевий (*Lactarius salmonicolor*) — `lactarius_salmonicolor`
Головне: лососево-оранжева шапка з кільцями, НЕ зеленіє; ніжка з оранжево-червоними ямками; під ялицею. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Salmon Milkcap (Lactarius salmonicolor) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap salmon-orange (#E6915A) with faint concentric zones; gills salmon-orange; stem orange with darker pits.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small convex salmon-orange cap, on a short pitted orange stem.

RIGHT — mature: funnel-shaped cap 10 cm, salmon-orange with faint concentric zones, smooth, no green stains; underneath salmon-orange GILLS running down the stem; short orange stem with darker orange-red PITS.

A little natural soil and a few fir needles only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 39. Рядовка землиста (*Tricholoma terreum*) — `tricholoma_terreum`
Головне: мишачо-сіра повстисто-луската шапка; білуваті до сірих пластинки; біла ніжка. Новачкам — обережно: сірі рядовки бувають отруйні. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Grey Knight (Tricholoma terreum) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap mouse-grey (#7E7A76, #8F8A85), felty; gills whitish-grey (#D8D6D2); stem white.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small bell-shaped mouse-grey felty cap on a white stem.

RIGHT — mature: convex cap 6 cm with a low bump, dry, felty-scaly, mouse-grey; underneath crowded whitish-grey GILLS; slender white stem.

A little natural soil and a few pine needles only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 40. Рядовка ліловонога (*Lepista personata*) — `lepista_personata`
Головне: блідо-бежева до сіро-бурої гладка шапка; ніжка біла з ЛІЛОВИМИ волокнами-штрихами — головна ознака; росте на луках. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Field Blewit (Lepista personata) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap pale beige to greyish-tan (#C8B8A0, #B5A58E); gills whitish-grey; stem white streaked with lilac-violet fibres (#9A7AB0).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small rounded pale beige cap on a thick stem streaked with lilac.

RIGHT — mature: fleshy convex-flat cap 10 cm, smooth, pale beige to greyish-tan; underneath crowded whitish-grey GILLS; short thick white stem widening at the base, clearly streaked with LILAC-VIOLET fibres.

A little natural soil and a few blades of grass only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 41. Рядовка майська (*Calocybe gambosa*) — `calocybe_gambosa`
Головне: м'ясиста кремово-біла шапка з легким вохряним відтінком; дуже густі кремові пластинки; росте навесні. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of St George's Mushroom (Calocybe gambosa) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap cream-white with a light ochre tint (#EDE3CF, #E2D3B5); gills cream; stem white.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small hemispherical cream-white cap on a thick white stem.

RIGHT — mature: fleshy convex cap 10 cm with a wavy edge, cream-white with a light ochre tint, smooth and matte; underneath very crowded narrow cream GILLS; thick white stem. Soft grey shading so the white mushroom stands out.

A little natural soil and a few blades of spring grass only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 42. Рядовка сіра (*Tricholoma portentosum*) — `tricholoma_portentosum`
Головне: темна сланцево-сіра шапка з чорними радіальними волокнами й горбиком; пластинки білуваті з жовтуватим відтінком; біла ніжка. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Charbonnier (Tricholoma portentosum) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap dark slate-grey (#4E5258, #60646A) with blackish radial streaks and a faint violet tint; gills whitish with a lemon-yellow tint; stem white.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small conical dark grey cap with radial fibres, on a white stem.

RIGHT — mature: convex cap 9 cm with a blunt bump, dark slate-grey with blackish radial streaks, slightly sticky; underneath broad whitish GILLS with a lemon-yellow tint; white silky stem.

A little natural soil and a few pine needles only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 43. Рядовка фіолетова (*Lepista nuda*) — `lepista_nuda`
Головне: приглушена сіро-бузкова шапка, бузкові пластинки й ніжка; з віком буріє. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Wood Blewit (Lepista nuda) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap muted greyish-lilac to lilac-brown (#8E7A88, #9B8A8E), NOT bright violet; gills lilac-grey (#A898B0); stem pale lilac (#B8A6C4).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small convex greyish-lilac cap with the edge rolled in, on a thick pale lilac stem.

RIGHT — mature: fleshy convex-flat cap 10 cm, smooth, muted greyish-lilac fading to lilac-brown in the center; underneath crowded lilac-grey GILLS; thick pale lilac stem slightly club-shaped at the base, felty at the bottom.

A little natural soil only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 44. Сироїжка буро-червона (*Russula xerampelina*) — `russula_xerampelina`
Головне: винно-червона до пурпурово-червоної шапка; кремові пластинки; ніжка біла з рожево-червоним відтінком. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Crab Brittlegill (Russula xerampelina) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap wine-red to purplish-red (#8E2E3E, #9C3A48); gills pale cream; stem white flushed with pinkish-red.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small convex wine-red cap on a short white-pinkish stem.

RIGHT — mature: flat cap 8 cm, slightly sunken, smooth, matte, wine-red to purplish-red, darker in the center; underneath pale cream GILLS; firm white stem flushed with pinkish-red.

A little natural soil and a few pine needles only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 45. Сироїжка зелена (*Russula virescens*) — `russula_virescens`
Головне: блідо-шавлієво-сіро-зелена шапка з дрібним «плитковим» розтріскуванням; білі пластинки; біла ніжка БЕЗ кільця й вольви. Не сплутати з блідою поганкою! (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Greencracked Brittlegill (Russula virescens) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap pale sage grey-green (#B3BFA6, #A3B097); gills white; stem white.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small rounded pale grey-green cap with a fine cracked pattern, on a short white stem.

RIGHT — mature: convex-flat cap 10 cm, slightly sunken, dry, pale sage grey-green, finely cracked into small patches like a quilted mosaic; underneath white GILLS; short firm white stem, smooth, NO ring and NO volva.

A little natural soil only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 46. Сироїжка синьо-жовта (*Russula cyanoxantha*) — `russula_cyanoxantha`
Головне: тьмяно-рожево-бузкова шапка з оливково-сірими плямами; білі пружні пластинки, які НЕ ламаються. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Charcoal Burner (Russula cyanoxantha) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap dusty mauve-pink to lilac (#A57E8E, #9C7A86) with olive-grey patches (#8A8A70); gills white; stem white.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small convex dusty mauve cap on a short white stem.

RIGHT — mature: convex-flat cap 10 cm, smooth, dusty mauve-pink to lilac with olive-grey patches; underneath white flexible GILLS; firm white stem.

A little natural soil only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 47. Сироїжка смердюча (*Russula foetens*) — `russula_foetens`
Головне: медово-вохряна до бурштиново-бурої слизиста шапка з рубчастим краєм; неприємний запах. Неїстівна. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Stinking Brittlegill (Russula foetens) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap honey-ochre to amber-brown (#B08A4A, #9C7640); gills cream; stem dirty white.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small rounded sticky honey-ochre cap with the edge rolled in, on a white stem.

RIGHT — mature: flat cap 12 cm, slightly sunken, sticky and glossy, honey-ochre to amber-brown, with a strongly STRIATED (grooved) margin; underneath cream GILLS with small droplets; thick dirty-white stem.

A little natural soil only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 48. Скрипиця (*Lactarius vellereus*) — `lactarius_vellereus`
Головне: велика брудно-біла повстиста шапка-лійка з вохряними плямами; кремово-вохряні пластинки; білий пекучий сік. Умовно їстівна. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Fleecy Milkcap (Lactarius vellereus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap dirty white to cream (#EAE4D6) with ochre stains; gills cream to buff (#DCC9A6); stem white.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small convex white velvety cap with the edge rolled in, on a short thick white stem.

RIGHT — mature: large funnel-shaped cap 15 cm with a wavy edge, dry, velvety-felty, dirty white with faint ochre spots; underneath cream to buff GILLS running down the stem, a drop of WHITE MILK on a damaged gill; short thick white stem. Soft grey shading so the white mushroom stands out.

A little natural soil only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 49. Трутовик лускатий (*Polyporus squamosus*) — `polyporus_squamosus`
Головне: кремова шапка-віяло з бурими лусками колами; знизу кремові великі пори; коротка бічна ніжка, внизу чорна. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Dryad's Saddle (Polyporus squamosus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap cream to pale buff (#E2D2B0) with brown scales (#8A6040); pores cream; stem cream, black at the base.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small fan-shaped cream cap with a few brown scales, on a short side stem.

RIGHT — mature: large fan- or kidney-shaped cap 25 cm, cream to pale buff covered with concentric rows of brown SCALES; underneath cream large angular PORES running down the stem; short thick lateral (side) stem, black at the base.

Each one attached at its base to a small piece of tree bark (only a small piece, not a whole log). Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 50. Трутовик сірчано-жовтий (*Laetiporus sulphureus*) — `laetiporus_sulphureus`
Головне: лососево-оранжеві м'ясисті «полиці» черепицею на стовбурі, з кремово-жовтими краями. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Chicken of the Woods (Laetiporus sulphureus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: shelves salmon-orange (#E8955A, #E07E45) with pale cream-yellow wavy edges (#F0D58A); pores pale yellow.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: a small young knob of soft salmon-orange lobes with pale yellow edges.

RIGHT — mature: a bracket of 3–4 overlapping fleshy shelves 20 cm, salmon-orange on top with pale cream-yellow wavy lobed edges; underneath pale yellow tiny PORES; no stem.

Each one attached at its base to a small piece of tree bark (only a small piece, not a whole log). Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 51. Хрящ-молочник дубовий (*Lactarius quietus*) — `lactarius_quietus`
Головне: тьмяно-рожево-бура шапка зі слабкими колами; рожево-кремові пластинки; ніжка донизу темніша, руда-бура; під дубом. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Oakbug Milkcap (Lactarius quietus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap dusty pinkish-brown (#A87868, #B08878); gills pinkish-cream; stem pinkish-brown, darker reddish-brown toward the base (#7A4A3A).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small convex dusty pinkish-brown cap on a short stem.

RIGHT — mature: slightly sunken cap 7 cm, dry, dusty pinkish-brown with faint darker CONCENTRIC zones; underneath crowded pinkish-cream GILLS running down the stem; stem pinkish-brown, darker reddish-brown toward the base.

A little natural soil only at the very base of each stem. A fallen oak leaf next to one base is fine. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 52. Хрящ-молочник перцевий (*Lactarius piperatus*) — `lactarius_piperatus`
Головне: велика біла шапка-лійка з легким зеленувато-кремовим відтінком; ДУЖЕ густі вузькі пластинки; пекучий білий сік. Умовно їстівний. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Peppery Milkcap (Lactarius piperatus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap white with a faint greenish-cream tint (#E8EAD8); gills cream-white; stem white.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small convex white cap with the edge rolled in, on a short thick white stem.

RIGHT — mature: large funnel-shaped cap 15 cm, dry, white with a faint greenish-cream tint; underneath VERY crowded narrow cream-white GILLS, often forked; short thick white stem. Soft grey shading so the white mushroom stands out.

A little natural soil only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 53. Хрящ-молочник солодкуватий (*Lactarius subdulcis*) — `lactarius_subdulcis`
Головне: невелика блідо-коричнево-рожева (кольору кориці) шапка; кремово-рожеві пластинки; білий сік, що не змінює колір. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Mild Milkcap (Lactarius subdulcis) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap pale cinnamon-pink to light pinkish-brown (#C99A80, #B88A70); gills cream-pinkish; stem the same color as the cap or lighter.

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small convex pale cinnamon-pink cap on a thin stem.

RIGHT — mature: flat, slightly sunken cap 6 cm, smooth, matte, pale cinnamon-pink; underneath cream-pinkish GILLS with a drop of white milk; thin cylindrical stem the same color as the cap or lighter.

A little natural soil only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

## 54. Хрящ-молочник їстівний (*Lactifluus volemus*) — `lactifluus_volemus`
Головне: оранжево-бура оксамитова шапка; кремові пластинки з рясним білим соком, що буріє; ніжка жовто-оранжева. (Кольори звірено з фото довідника.)

```
Photorealistic botanical illustration of TWO specimens of Weeping Milkcap (Lactifluus volemus) standing side by side: a YOUNG mushroom on the LEFT and a MATURE mushroom on the RIGHT. Pure flat white background (#FFFFFF), no ground, no moss, no shadow on the background. Wide landscape canvas 2048×1024. The two mushrooms are clearly SEPARATE with a wide empty white gap between them (they do not touch or overlap); each one is whole, centered in its own half of the canvas and fills about 80% of the canvas height. Both at the same scale as in nature (the young one noticeably smaller).

COLORS — match real field photographs of this species, natural and slightly muted, do NOT oversaturate, no exaggerated gloss or water drops: cap orange-brown to tawny rust (#B5683C, #C07848); gills pale cream; stem yellow-orange, paler than the cap (#E0A050).

View for both: from the side and slightly from below, so the underside of the cap is visible.

LEFT — young: small convex orange-brown velvety cap on a short thick yellow-orange stem.

RIGHT — mature: fleshy flat, slightly sunken cap 10 cm, dry, velvety, orange-brown to tawny rust; underneath pale cream GILLS with abundant drops of white MILK, some already browning; thick yellow-orange stem, paler than the cap.

A little natural soil only at the very base of each stem. Soft neutral diffused daylight from the upper left, gentle natural shading, realistic textures, true-to-life colors, high detail, sharp focus. No text, no labels, no frame, no other objects.
```

