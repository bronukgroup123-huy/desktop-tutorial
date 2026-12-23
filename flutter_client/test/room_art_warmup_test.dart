// PO 2026-12-20: «довго відкривається інша вкладка … блимає білий фон» — картини кімнат декодуються
// заздалегідь, у фоні.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_client/features/map/map_wallpaper.dart' show mapWallpaperAsset;
import 'package:flutter_client/features/navigation/room_art_warmup.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart' show profileBgAsset;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('усі картини прогріву існують і є в pubspec (інакше прогрів мовчки пропустить кімнату)', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final a in [...kRoomArt, mapWallpaperAsset]) {
      expect(File(a).existsSync(), isTrue, reason: a);
      final dir = a.substring(0, a.lastIndexOf('/') + 1);
      expect(pubspec.contains(a) || pubspec.contains(dir), isTrue, reason: '$a не оголошено в pubspec.yaml');
    }
  });

  testWidgets('прогрів кладе картини кімнат у кеш і не повторюється', (tester) async {
    roomArtWarmupEnabled = true;
    resetRoomArtWarmup();
    addTearDown(() {
      roomArtWarmupEnabled = false;
      resetRoomArtWarmup();
    });
    imageCache.clear();
    late BuildContext ctx;
    await tester.pumpWidget(Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    }));
    await tester.runAsync(() async {
      // шпалера карти й вибраний фон профілю — першими; порожні й повтори — пропускає
      await warmRoomArt(ctx, delay: Duration.zero, first: [mapWallpaperAsset, null, profileBgAsset('bg_autumn'), kRoomArt.first]);
    });
    Future<bool> cached(String a) async =>
        (await tester.runAsync(() async => imageCache.containsKey(await AssetImage(a).obtainKey(ImageConfiguration.empty))))!;
    // одразу — лише головні вкладки (+ мох «Розпізнати» і вибране); кімнати профілю — ні (PERF, PO 2026-12-23)
    expect(await cached('assets/profile/cabin_scene_top.webp'), isTrue);
    expect(await cached(profileBgAsset('bg_autumn')!), isTrue);
    for (final a in kProfileRoomArt) {
      expect(await cached(a), isFalse, reason: '$a — лише коли відкрили «Профіль»');
    }
    final before = imageCache.currentSize;
    await tester.runAsync(() => warmRoomArt(ctx, delay: Duration.zero));
    expect(imageCache.currentSize, before);

    await tester.runAsync(() => warmProfileRooms(ctx, delay: Duration.zero));
    for (final a in kProfileRoomArt) {
      expect(await cached(a), isTrue, reason: a);
    }
    final after = imageCache.currentSize;
    await tester.runAsync(() => warmProfileRooms(ctx, delay: Duration.zero));
    expect(imageCache.currentSize, after, reason: 'не повторюється');
  });

  test('сертифікат не прогрівається: він на стіні лише в тих, хто його має', () {
    expect(kRoomArt.where((a) => a.contains('cert_')), isEmpty);
  });
}
