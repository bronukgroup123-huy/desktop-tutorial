import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/device_permissions.dart';
import 'package:flutter_client/core/push.dart';
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/forecast/home_widget_sync.dart';
import 'package:flutter_client/features/profile/app_prefs.dart';
import 'package:flutter_client/features/safety/guardian/watched_hikes.dart';

/// Поки сервер не прийняв токен — пробуємо знову.
@visibleForTesting
const pushSyncRetry = Duration(minutes: 1);

/// Сервер завжди знає, куди слати тривоги: токен реєструється під час кожного запуску, після його заміни
/// й після повернення в застосунок, а не лише коли відкрили «Друзі». Дозвіл забрали в телефоні — пристрій
/// знімається, і друг бачить, що тривога сюди не дійде. Сповіщення з відкритим застосунком показуємо самі.
final pushSyncProvider = Provider<void>((ref) {
  final who = ref.watch(meProvider.select((m) {
    final me = m.valueOrNull;
    return me == null || me.isGuest || me.handle == null ? null : me.id;
  }));
  if (who == null) return;

  final device = ref.watch(devicePermissionsProvider);
  final friends = ref.watch(friendsRepositoryProvider);
  final subs = <StreamSubscription<dynamic>>[];
  var alive = true;
  var busy = false;
  var again = false;
  Timer? retry;
  (String, bool)? done;

  Future<void> sync() async {
    if (!alive) return;
    if (busy) {
      again = true;
      return;
    }
    busy = true;
    retry?.cancel();
    try {
      do {
        again = false;
        if (await pushTurnedOff(ref.read)) {
          await _releasePending(ref);
          return;
        }
        final access = await device.pushAccess();
        if (access != Access.granted && access != Access.blocked) return;
        final token = await device.pushToken();
        final on = access == Access.granted;
        if (token == null || !alive || done == (token, on)) return;
        on ? await friends.registerPush(token, device.platform) : await friends.unregisterPush(token);
        done = (token, on);
        if (alive) ref.invalidate(guardianProvider);
      } while (again && alive);
    } catch (_) {
      if (alive) retry = Timer(pushSyncRetry, sync);
    } finally {
      busy = false;
    }
  }

  final life = AppLifecycleListener(onResume: sync);
  unawaited(device.pushReady().then((_) {
    if (!alive || !PushService.available) return;
    subs
      ..add(device.pushTokenChanges().listen((_) => sync()))
      ..add(device.foregroundPushes().listen((note) {
        unawaited(device.showPush(note));
        if (note.type.startsWith('friend_')) ref.invalidate(friendsProvider);
        if (note.type.startsWith('hike_') || note.type.startsWith('guardian_')) {
          ref.invalidate(guardianProvider);
          ref.invalidate(watchedHikesProvider);
        }
      }));
    unawaited(sync());
  }));

  ref.onDispose(() {
    alive = false;
    retry?.cancel();
    life.dispose();
    for (final s in subs) {
      unawaited(s.cancel());
    }
  });
});

/// «Вимкнути сповіщення» без зв'язку: зняти той самий токен, щойно сервер доступний. Токен іншого акаунта
/// чіпати нічим: сервер знімає лише свій.
Future<void> _releasePending(Ref ref) async {
  final store = ref.read(localStoreProvider);
  final saved = (await store.read(kPushReleaseKey))?.data;
  final token = saved is Map ? saved['token'] : null;
  if (token is! String || (saved as Map)['owner'] != ref.read(accountOwnerProvider)) return;
  await ref.read(friendsRepositoryProvider).unregisterPush(token);
  await store.delete(kPushReleaseKey);
}

/// Вийти з акаунта: спершу прибрати цей телефон зі сповіщень (тривоги цього акаунта не мають приходити тому,
/// хто ввійде тут після нього), потім — сесію. Без мережі вихід не затримуємо.
final signOutProvider = Provider<Future<void> Function()>((ref) => () async {
      await releasePushDevice(ref.read(devicePermissionsProvider), ref.read(friendsRepositoryProvider).unregisterPush);
      await PushService.forget();
      try {
        await ref.read(authRepositoryProvider).signOut();
      } finally {
        ref.read(accountOwnerProvider.notifier).release();
        await HomeWidgetSync.clear();
      }
    });

/// Зняти пристрій на сервері; не вдалося — стерти сам токен, щоб він перестав діяти.
Future<void> releasePushDevice(DevicePermissions device, Future<void> Function(String token) unregister) async {
  if (!PushService.available) return;
  try {
    final token = await device.pushToken().timeout(const Duration(seconds: 3));
    if (token != null) await unregister(token).timeout(const Duration(seconds: 3));
  } catch (_) {
    await device.deletePushToken().timeout(const Duration(seconds: 3), onTimeout: () {});
  }
}
