import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart' show LocalFlag;

/// Налаштування цього телефону (PO 2026-12-19), зберігаються лише локально.

/// «Менше анімації»: увімкнено — застосунок поводиться так, ніби в телефоні вимкнено анімацію
/// (фон не рухається, речі не оживають, кіт лише лежить).
const kReduceMotionKey = 'pref_reduce_motion';
final reduceMotionProvider = NotifierProvider<LocalFlag, bool>(() => LocalFlag(kReduceMotionKey, initial: false));

/// Сповіщення на цьому телефоні (запити в друзі, тривоги Наглядача, хвилі). Вимкнули — токен стерто,
/// і застосунок сам його більше не реєструє, доки не ввімкнуть знову.
const kPushOnKey = 'pref_push_on';
final pushOnProvider = NotifierProvider<LocalFlag, bool>(() => LocalFlag(kPushOnKey, initial: true));

/// Сповіщення вимкнули без зв'язку: сервер ще вважає цей телефон доступним для тривог, і друг не бачить, що
/// вони сюди не дійдуть. Токен і його власник — доки сервер не підтвердить.
const kPushReleaseKey = 'pref_push_release';

/// Перший запит дозволів (одразу після входу) уже показано.
const kPermissionsAskedKey = 'pref_permissions_asked';

/// Чи вимкнув користувач сповіщення в налаштуваннях — читається прямо зі сховища (провайдер вантажиться
/// асинхронно, а реєстрація токена буває одразу після відкриття екрана). Немає сховища — не вимикав.
Future<bool> pushTurnedOff(T Function<T>(ProviderListenable<T>) read) async {
  try {
    return (await read(localStoreProvider).read(kPushOnKey))?.data == false;
  } catch (_) {
    return false;
  }
}

/// Над усім застосунком: «Менше анімації» діє так само, як вимкнена анімація в телефоні
/// (усі живі речі вже слухають `MediaQuery.disableAnimationsOf`).
class ReduceMotionScope extends ConsumerWidget {
  const ReduceMotionScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // обгортка завжди та сама: інакше перемикач змінив би дерево, і застосунок скинувся б на початковий екран
    final mq = MediaQuery.of(context);
    return MediaQuery(data: mq.copyWith(disableAnimations: mq.disableAnimations || ref.watch(reduceMotionProvider)), child: child);
  }
}
