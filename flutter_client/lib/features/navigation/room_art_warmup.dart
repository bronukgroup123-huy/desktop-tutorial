import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:flutter_client/features/catalog/catalog_browser.dart' show kMossSideWidth;
import 'package:flutter_client/features/catalog/moss_art.dart';
import 'package:flutter_client/features/forecast/forecast_planshet.dart' show kPlanshetArt;

// Великі картини кімнат хатинки (по ~6 МБ розпакованими). Без попереднього декодування кожна кімната
// при першому відкритті кілька кадрів стояла порожньою — «довго відкривається» й «блимає білий фон»
// (PO 2026-12-20). Декодуємо їх заздалегідь, у фоні, по одній — і вкладки відкриваються одразу.

/// Картини головних вкладок — прогріваються одразу після старту.
const kMainRoomArt = <String>[
  // планшет лісника (прогноз) — шматки фону, мох і трава
  ...kPlanshetArt,
  // хатинка (профіль)
  'assets/profile/cabin_scene_top.webp',
  'assets/profile/cabin_scene_band.webp',
  'assets/profile/cabin_scene_bottom.webp',
];

/// Кімнати, що відкриваються з профілю, — прогріваються, лише коли людина вперше відкрила «Профіль»
/// ([warmProfileRooms]; PERF, PO 2026-12-23): хто профіль не відкривав, не тримає ≈45 МБ картин у пам'яті,
/// і перші секунди після старту телефон не зайнятий їх декодуванням. Порядок — за тим, що відкривають частіше.
/// Сертифікат тут не прогрівається: він висить на стіні лише в тих, хто його має, і хатинка завантажує його сама.
const kProfileRoomArt = <String>[
  // ґанок (друзі)
  'assets/friends/roof.webp',
  'assets/friends/porch_closed.webp',
  'assets/friends/porch_open.webp',
  'assets/friends/porch_steps.webp',
  'assets/friends/doormat.webp',
  'assets/friends/mugs.webp',
  'assets/friends/map.webp',
  'assets/friends/logs.webp',
  // крамниця
  'assets/shop/vitrina/bg.webp',
  'assets/shop/vitrina/wall.webp',
  'assets/shop/vitrina/paintings.webp',
  // бібліотека (навчання)
  'assets/learn/library.webp',
  'assets/learn/notebook_top.webp',
  'assets/learn/notebook_mid.webp',
  'assets/learn/notebook_bottom.webp',
  // горище («Спори»)
  'assets/spores/attic.webp',
  'assets/spores/jar.webp',
];

/// Усі картини кімнат, що прогріваються.
const kRoomArt = <String>[...kMainRoomArt, ...kProfileRoomArt];

/// Вимкнено в тестах (test/flutter_test_config.dart) — щоб фонове декодування не тримало таймери.
bool roomArtWarmupEnabled = true;

/// Декодувати картини головних вкладок у фоні: через [delay] після старту, по одній, з паузою між ними,
/// щоб не забирати кадри в анімацій. [first] — картини головних вкладок і вибране людиною
/// (шпалера карти, фон профілю, шафа трофеїв) — ідуть першими. Повторний виклик нічого не робить.
Future<void> warmRoomArt(BuildContext context,
    {Iterable<String?> first = const [], Duration delay = const Duration(milliseconds: 800)}) async {
  if (!roomArtWarmupEnabled || _started) return;
  _started = true;
  final mq = MediaQuery.of(context);
  await Future<void>.delayed(delay);
  if (!context.mounted) return;
  // «Розпізнати» — головна вкладка: мох у тому самому розмірі, що на екрані (той самий ключ кешу, PO 2026-12-20)
  await _warm(context, [
    mossTile(mq.devicePixelRatio),
    mossFringe(mq.devicePixelRatio, mq.size.width),
    mossSide(mq.devicePixelRatio, kMossSideWidth),
    for (final a in <String>{for (final a in first) if (a != null) a, ...kMainRoomArt}) AssetImage(a),
  ]);
}

/// Кімнати профілю — коли «Профіль» відкрили вперше ([kProfileRoomArt]). Повторний виклик нічого не робить.
Future<void> warmProfileRooms(BuildContext context, {Duration delay = const Duration(milliseconds: 300)}) async {
  if (!roomArtWarmupEnabled || _profileStarted) return;
  _profileStarted = true;
  await Future<void>.delayed(delay);
  if (!context.mounted) return;
  await _warm(context, [for (final a in kProfileRoomArt) AssetImage(a)]);
}

Future<void> _warm(BuildContext context, List<ImageProvider> images) async {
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
bool _profileStarted = false;

/// Для тестів: дозволити ще один прогрів.
@visibleForTesting
void resetRoomArtWarmup() {
  _started = false;
  _profileStarted = false;
}
