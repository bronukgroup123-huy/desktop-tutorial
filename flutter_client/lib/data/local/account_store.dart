import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'legacy_owner.dart';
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

/// Чиї дані без власника — рішення, прийняте під час першого запуску нової версії (порожньо — невідомо чиї).
const legacyOwnerKey = 'legacy_owner';

/// Раніше приватні дані лежали без власника. Під час запуску віддаємо їх тому, чий профіль збережено на телефоні
/// (ним користувались останнім). Профілю немає — чиї вони, невідомо (зараз міг увійти хтось інший), тож видаляємо:
/// показати чужу медичну картку чи маршрут гірше, ніж утратити свою.
///
/// Рішення записуємо до перенесення. Якщо щось не перенеслось, наступний запуск закінчить із тим самим власником,
/// хоч би хто ввійшов між запусками. Не записалось і рішення — власника пам'ятає сам профіль ([legacyOwnerOf]).
Future<void> adoptLegacyPrivateData(LocalStore store, Directory recognitions) async {
  final Uint8List? saved;
  final List<String> left;
  final bool photos;
  try {
    saved = await store.readBytes(legacyOwnerKey);
    left = [for (final key in AccountStore.keys) if (await store.has(key)) key];
    photos = await recognitions.exists();
  } catch (_) {
    return; // сховище не відповідає — нічого не чіпаємо й нікому не віддаємо
  }
  if (left.isEmpty && !photos) {
    if (saved != null) await _quietly(() => store.delete(legacyOwnerKey));
    return;
  }

  String? owner;
  if (saved != null) {
    owner = utf8.decode(saved, allowMalformed: true);
  } else {
    try {
      owner = await legacyOwnerOf(store);
    } catch (_) {
      return; // профіль не читається — власника ще може бути видно наступного разу
    }
  }
  if (!_uuid.hasMatch(owner)) owner = null;
  // Не записалось (диск переповнено) — усе одно переносимо: перейменування місця не потребує.
  if (saved == null) await _quietly(() => store.writeBytes(legacyOwnerKey, utf8.encode(owner ?? '')));

  var done = true;
  for (final key in left) {
    final mine = owner == null ? null : AccountStore.keyFor(key, owner);
    done &= await _quietly(() async {
      if (mine != null && !await store.has(mine)) return store.move(key, mine);
      await store.delete(key);
    });
  }
  if (photos) {
    done &= await _quietly(() async {
      final mine = owner == null ? null : Directory(recognitionsDir(recognitions.path, owner));
      if (mine != null && !await mine.exists()) {
        await recognitions.rename(mine.path);
      } else {
        await recognitions.delete(recursive: true);
      }
    });
  }
  if (done) await _quietly(() => store.delete(legacyOwnerKey));
}

final _uuid = RegExp(r'^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$');

/// `false` — не вдалося: спробуємо під час наступного запуску.
Future<bool> _quietly(Future<void> Function() job) async {
  try {
    await job();
    return true;
  } catch (_) {
    return false;
  }
}
