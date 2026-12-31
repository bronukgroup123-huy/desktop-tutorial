import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'local_store.dart';

/// Чиї приватні дані зараз показує телефон (UUID акаунта); `null` — нічиї.
///
/// Коли сесія зникла сама (сервер її відкликав), власник лишається: запис походу не можна обірвати посеред
/// лісу. Інший акаунт або «Вийти» — власник змінюється, і всі, хто залежить від нього, починають з чистого.
final accountOwnerProvider = NotifierProvider<AccountOwner, String?>(AccountOwner.new);

class AccountOwner extends Notifier<String?> {
  @override
  String? build() {
    ref.listen(authStateProvider, (_, next) {
      final id = next.valueOrNull?.session?.user.id;
      if (id != null && id != state) state = id; // той самий рядок з іншого токена — не зміна
    });
    try {
      return ref.read(authRepositoryProvider).userId;
    } catch (_) {
      return null; // вхід недоступний — нічого приватного не показуємо й не зберігаємо
    }
  }

  /// Людина вийшла з акаунта.
  void release() => state = null;
}

final accountStoreProvider = Provider<AccountStore>((ref) {
  final owner = ref.watch(accountOwnerProvider);
  try {
    return AccountStore(ref.watch(localStoreProvider), owner);
  } catch (_) {
    return AccountStore(null, null); // без сховища SOS і похід усе одно працюють — лише нічого не зберігають
  }
});

/// Приватні записи на телефоні (похід, картка для рятувальників, чек-лист) — окремо для кожного акаунта:
/// наступний, хто ввійде на цьому телефоні, їх не бачить, а власник після повернення знаходить свої.
class AccountStore {
  AccountStore(this._store, this.owner);

  final LocalStore? _store;
  final String? owner;

  /// Записи йдуть по черзі: пізній не обганяє ранній і не повертає дані після [wipe].
  Future<void> _tail = Future.value();
  bool _wiped = false;

  Future<void> _enqueue(Future<void> Function() job) {
    final done = _tail.then((_) => job());
    _tail = done.catchError((_) {});
    return done;
  }

  static const hike = 'hike';
  static const guardian = 'guardian_hike';
  static const rescueCard = 'rescue_card';
  static const checklist = 'safety_checklist';
  static const billingPending = 'billing_pending';
  static const keys = [hike, guardian, rescueCard, checklist, billingPending];

  static String keyFor(String key, String owner) => '$key.${owner.toLowerCase()}';

  Future<StoredEntry?> read(String key) async => owner == null ? null : _store?.read(keyFor(key, owner!));

  Future<void> write(String key, Object? data) async {
    if (owner == null) return;
    await _enqueue(() async {
      if (!_wiped) await _store?.write(keyFor(key, owner!), data);
    });
  }

  /// Акаунт видалено — на телефоні теж нічого не лишається.
  Future<void> wipe() async {
    if (owner == null) return;
    await _enqueue(() async {
      _wiped = true;
      for (final key in keys) {
        await _store?.delete(keyFor(key, owner!));
      }
    });
  }
}

/// Тека історії розпізнавань цього акаунта поряд зі старою спільною.
String recognitionsDir(String base, String owner) => '$base.${owner.toLowerCase()}';

/// Раніше приватні дані лежали без власника. Один раз під час запуску віддаємо їх тому, чий профіль збережено
/// на телефоні (ним користувались останнім), а якщо профілю немає — тому, хто ввійшов зараз. Власника не визначити — видаляємо: показати чужу
/// медичну картку чи маршрут гірше, ніж утратити свою.
Future<void> adoptLegacyPrivateData(LocalStore store, Directory recognitions, {required String? sessionUserId}) async {
  String? owner;
  try {
    owner = ((await store.read('me_profile'))?.data as Map?)?['user_id'] as String?;
  } catch (_) {}
  owner ??= sessionUserId;
  for (final key in AccountStore.keys) {
    try {
      final old = await store.read(key);
      if (old == null) continue;
      if (owner != null && await store.read(AccountStore.keyFor(key, owner)) == null) {
        await store.write(AccountStore.keyFor(key, owner), old.data, savedAt: old.savedAt);
      }
      await store.delete(key);
    } catch (_) {
      // не вдалося зараз — спробуємо під час наступного запуску
    }
  }
  try {
    if (!await recognitions.exists()) return;
    final mine = owner == null ? null : Directory(recognitionsDir(recognitions.path, owner));
    if (mine != null && !await mine.exists()) {
      await recognitions.rename(mine.path);
    } else {
      await recognitions.delete(recursive: true);
    }
  } catch (_) {}
}
