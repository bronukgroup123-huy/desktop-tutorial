import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/rewards/reward_feed.dart';

/// Кота розбудили трьома дотиками (PO 2026-12-16) — сьогоднішній подарунок: спори летять від кота в банку
/// (стрічка нарахувань). Підпис над котом — коли подарунка немає: ще не час або сьогодні вже був.
/// Гостю — лише підпис [kCatGuestNote] (у гостя немає спор).
/// Підпис над котом для гостя.
const kCatGuestNote = 'Подарунки кота — після входу';

Future<String?> wakeCatGift(WidgetRef ref, Offset at) async {
  final me = ref.read(meProvider).valueOrNull;
  if (me == null) return null;
  // у гостя немає спор (PO 2026-12-17) — лише підказка
  if (me.isGuest) return kCatGuestNote;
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
    return e.code == 'not_ready' ? 'Кіт ще нічого не знайшов — зазирніть пізніше' : null;
  } catch (_) {
    return null;
  }
}
