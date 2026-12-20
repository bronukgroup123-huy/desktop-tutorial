// QA-011: увесь набір тестів можна прогнати «в іншій даті».
//   TEST_NOW='2027-07-15 12:00' flutter test
// Годинник застосунку (`clock.now()` з core/app_clock.dart) стартує з цієї
// місцевої дати й далі йде. Без TEST_NOW — звичайний час.
import 'dart:async';
import 'dart:io';

import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter_client/features/map/map_preload.dart';
import 'package:flutter_client/features/navigation/room_art_warmup.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final at = Platform.environment['TEST_NOW'];
  if (at != null && at.isNotEmpty) debugTimeShift = DateTime.parse(at).difference(DateTime.now());
  // фонове декодування картин кімнат — лише в застосунку (тест сам вмикає, коли перевіряє)
  roomArtWarmupEnabled = false;
  // і карта — лише коли вкладку відкрито
  mapPreloadEnabled = false;
  await testMain();
}
