import 'local_store.dart';

/// Збережений профіль — єдиний свідок того, чиї на телефоні дані попередньої версії (у них самих власника немає).
const profileKey = 'me_profile';

/// Поле профілю: хто користувався попередньою версією; порожньо — невідомо. Профіль самої попередньої версії його не має.
const legacyOwnerField = 'legacy_owner';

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
