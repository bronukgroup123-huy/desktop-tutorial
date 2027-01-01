import 'dart:convert';

import 'local_store.dart';

/// Збережений профіль — єдиний свідок того, чиї на телефоні дані попередньої версії (у них самих власника немає).
const profileKey = 'me_profile';

/// Поле профілю: хто користувався попередньою версією; порожньо — невідомо. Профіль самої попередньої версії його не має.
const legacyOwnerField = 'legacy_owner';

/// Чиї дані без власника — рішення, прийняте під час першого запуску нової версії (порожньо — невідомо чиї).
const legacyOwnerKey = 'legacy_owner';

/// Акаунт [account] видалено: його профіль стираємо. Якщо профіль ще пам'ятає, що на телефоні лежать дані попередньої
/// версії іншої людини, лишаємо саму цю відповідь — інакше наступний запуск видалив би чужі дані як нічиї. Власні дані
/// [account] без власника, навпаки, стають нічиїми: наступний запуск їх видалить.
Future<void> eraseProfile(LocalStore store, String? account) async {
  bool mine(String owner) => account != null && owner.toLowerCase() == account.toLowerCase();
  var witness = '';
  try {
    witness = await legacyOwnerOf(store);
  } catch (_) {
    // Профіль не читається — видалити його важливіше.
  }
  if (witness.isEmpty || mine(witness)) {
    await store.delete(profileKey);
  } else {
    try {
      await store.write(profileKey, {legacyOwnerField: witness});
    } catch (_) {
      await store.delete(profileKey);
    }
  }
  try {
    final decided = await store.readBytes(legacyOwnerKey);
    if (decided != null && mine(utf8.decode(decided, allowMalformed: true))) await store.writeBytes(legacyOwnerKey, const []);
  } catch (_) {
    // Вихід після видалення акаунта через це не зупиняємо.
  }
}

/// Чиї дані без власника, судячи з профілю на телефоні; порожньо — невідомо.
///
/// Профіль переписують щоразу, як хтось входить, тому кожен запис переносить цю відповідь далі: новий акаунт не стає
/// власником чужих даних, навіть якщо їх досі не вдалося ні перенести, ні видалити, ні записати рішення окремо.
/// Сховище не відповідає — виняток: такий профіль не можна переписувати.
Future<String> legacyOwnerOf(LocalStore store) async {
  final data = (await store.read(profileKey))?.data;
  if (data is! Map) return '';
  final owner = data.containsKey(legacyOwnerField) ? data[legacyOwnerField] : data['user_id'];
  return owner is String ? owner : '';
}
