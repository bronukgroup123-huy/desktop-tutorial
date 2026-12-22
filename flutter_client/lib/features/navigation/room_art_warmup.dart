import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:flutter_client/features/catalog/catalog_browser.dart' show kMossSideWidth;
import 'package:flutter_client/features/catalog/moss_art.dart';
import 'package:flutter_client/features/forecast/forecast_planshet.dart' show kPlanshetArt;

/// Великі картини кімнат хатинки (по ~6 МБ розпакованими). Без попереднього декодування кожна кімната
/// при першому відкритті кілька кадрів стояла порожньою — «довго відкривається» й «блимає білий фон»
/// (PO 2026-12-20). Декодуємо їх заздалегідь, у фоні, по одній — і вкладки відкриваються одразу.
const kRoomArt = <String>[
  // планшет лісника (прогноз) — шматки фону, мох і трава
  ...kPlanshetArt,
  // хатинка (профіль)
  'assets/profile/cabin_scene_top.webp',
  'assets/profile/cabin_scene_band.webp',
  'assets/profile/cabin_scene_bottom.webp',
  // ґанок (друзі)
  'assets/friends/roof.webp',
  'assets/friends/porch_closed.webp',
  'assets/friends/porch_open.webp',
  'assets/friends/porch_steps.webp',
  'assets/friends/doormat.webp',
  'assets/friends/mugs.webp',
  'assets/friends/map.webp',
  'assets/friends/logs.webp',
  // бібліотека (навчання)
  'assets/learn/library.webp',
  'assets/learn/notebook_top.webp',
  'assets/learn/notebook_mid.webp',
  'assets/learn/notebook_bottom.webp',
  // горище («Спори»)
  'assets/spores/attic.webp',
  'assets/spores/jar.webp',
  // крамниця
  'assets/shop/vitrina/bg.webp',
  'assets/shop/vitrina/wall.webp',
  'assets/shop/vitrina/paintings.webp',
  // сертифікат
  'assets/profile/cert_frame.webp',
  'assets/profile/cert_paper.webp',
];

/// Вимкнено в тестах (test/flutter_test_config.dart) — щоб фонове декодування не тримало таймери.
bool roomArtWarmupEnabled = true;

/// Декодувати картини кімнат у фоні: через [delay] після старту, по одній, з паузою між ними,
/// щоб не забирати кадри в анімацій. [first] — картини головних вкладок і вибране людиною
/// (шпалера карти, фон профілю, шафа трофеїв) — ідуть першими. Повторний виклик нічого не робить.
Future<void> warmRoomArt(BuildContext context,
    {Iterable<String?> first = const [], Duration delay = const Duration(milliseconds: 800)}) async {
  if (!roomArtWarmupEnabled || _started) return;
  _started = true;
  final mq = MediaQuery.of(context);
  await Future<void>.delayed(delay);
  final assets = <String>{for (final a in first) if (a != null) a, ...kRoomArt};
  // «Розпізнати» — головна вкладка: мох у тому самому розмірі, що на екрані (той самий ключ кешу, PO 2026-12-20)
  final images = <ImageProvider>[
    mossTile(mq.devicePixelRatio),
    mossFringe(mq.devicePixelRatio, mq.size.width),
    mossSide(mq.devicePixelRatio, kMossSideWidth),
    for (final a in assets) AssetImage(a),
  ];
  for (final image in images) {
    if (!context.mounted) return;
    try {
      await precacheImage(image, context);
    } catch (_) {
      // картини немає чи не декодувалась — кімната завантажить її сама, як раніше
    }
    await Future<void>.delayed(const Duration(milliseconds: 16));
  }
}

bool _started = false;

/// Для тестів: дозволити ще один прогрів.
@visibleForTesting
void resetRoomArtWarmup() => _started = false;
