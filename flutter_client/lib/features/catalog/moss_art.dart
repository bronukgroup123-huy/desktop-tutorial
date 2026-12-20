import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Мох вкладки «Розпізнати» (PO 2026-12-20): фон-плитка і кромки моху мінікарток.
///
/// Розпаковується одразу в тому розмірі, в якому видно на екрані (а не в повному розмірі файлу):
/// плитка займає ≈ 360 dp — на телефоні це 940–1080 px, а не 1254. Вигляд той самий, пам'яті менше
/// (PO: «Мох на фоні 6 Мб?»). Ті самі [ImageProvider] прогріваються заздалегідь (room_art_warmup) —
/// ключ кешу збігається, тож вкладка не розпаковує мох удруге.
const kMossAsset = 'assets/textures/moss.webp';
const kMossFringeAsset = 'assets/textures/moss_fringe.webp';
const kMossSideAsset = 'assets/textures/moss_side.webp';

/// Тінь моху: під плиткою, поки вона вантажиться, і тло закріпленої шапки над картками.
const kMossShade = Color(0xFF1F3510);

/// Розмір файлів (px) — більше не розпаковуємо.
const kMossTilePx = 1254;
const kMossFringePx = 1200;
const kMossSidePx = 130; // висота смуги

/// Плитка моху на екрані, dp.
const kMossTileDp = 360.0;

int _px(double dp, double dpr, int max) => math.min((dp * dpr).ceil(), max);

/// Ширина плитки моху після розпакування, px.
int mossTileWidth(double dpr) => _px(kMossTileDp, dpr, kMossTilePx);

ImageProvider mossTile(double dpr) => ResizeImage(const AssetImage(kMossAsset), width: mossTileWidth(dpr));

/// Масштаб плитки: px картинки на dp — плитка завжди ≈ [kMossTileDp].
double mossTileScale(double dpr) => mossTileWidth(dpr) / kMossTileDp;

/// Кромка моху під/над карткою: ширина картки (дві в ряд) + виступи.
ImageProvider mossFringe(double dpr, double screenWidth) =>
    ResizeImage(const AssetImage(kMossFringeAsset), width: _px(screenWidth / 2 + 8, dpr, kMossFringePx));

/// Бічна смуга: тайлиться по висоті смуги [sideDp].
ImageProvider mossSide(double dpr, double sideDp) =>
    ResizeImage(const AssetImage(kMossSideAsset), height: _px(sideDp, dpr, kMossSidePx));
