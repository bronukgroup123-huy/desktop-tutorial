import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/rewards/reward_feed.dart';

/// Подарунок не вдалося забрати (немає зв'язку) — він чекає до кінця доби.
const kCatGiftLaterNote = 'Немає зв\'язку — подарунок кота чекатиме, розбудіть його пізніше';

/// Кота розбудили трьома дотиками (PO 2026-12-16) — сьогоднішній подарунок (перше пробудження за добу, PO 2026-12-20): спори летять від кота в банку
/// (стрічка нарахувань). Підпис над котом — коли подарунка немає: ще не час або сьогодні вже був.
/// Гостю — нічого: у гостя немає ні спор, ні кота.
Future<String?> wakeCatGift(WidgetRef ref, Offset at) async {
  final me = ref.read(meProvider).valueOrNull;
  // у гостя кота немає зовсім (PO 2026-12-17); про всяк випадок — нічого
  if (me == null || me.isGuest) return null;
  try {
    final r = await ref.read(meRepositoryProvider).claimCatGift();
    if (r.awarded) {
      ref.read(rewardFeedProvider.notifier)
        ..fromPoint(at)
        ..check(force: true).ignore();
      return null;
    }
    return r.label.isEmpty ? null : r.label;
  } on ApiException catch (e) {
    return switch (e.code) {
      'not_ready' => 'Кіт ще нічого не знайшов — зазирніть пізніше',
      'reward_disabled' => null,
      // немає зв'язку чи збій — подарунок не пропав: сервер віддасть його при наступному пробудженні сьогодні
      _ => kCatGiftLaterNote,
    };
  } catch (_) {
    return kCatGiftLaterNote;
  }
}
