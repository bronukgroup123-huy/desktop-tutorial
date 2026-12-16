import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/rewards/reward_fx.dart';

/// Що завантажено для офлайну (PO 2026-12-06): +10 «спор» раз за кожне.
enum DownloadItem {
  basemap('basemap'),
  catalogPhotos('catalog_photos'),
  aiModel('ai_model');

  const DownloadItem(this.wire);
  final String wire;
}

/// Повідомити сервер про завершене завантаження. Нараховане — монетками в банку (шар [RewardFxLayer]);
/// стан — підпис для тосту, коли нараховано без суми чи не нараховано (гостю: «увійдіть, щоб отримати…»),
/// його показує нижня навігація; `null` — показувати нічого.
/// Без інтернету чи при збої — мовчки: файл уже на телефоні, бонус не головне.
///
/// Викликається там, де застосунок і так бачить «завантажено» (карта, модель, фото) — тож і для
/// завантаженого до появи бонусу. Повідомляє один раз на (користувач, вид): у пам'яті на сеанс
/// і позначкою в локальному сховищі; сервер усе одно нараховує лише раз.
class DownloadBonusNotifier extends Notifier<String?> {
  final _seen = <String>{};

  @override
  String? build() => null;

  static String storeKey(String userId, DownloadItem item) => 'download_bonus_${item.wire}_${userId.toLowerCase()}';

  Future<void> report(DownloadItem item) async {
    String? seenKey;
    try {
      final auth = ref.read(authRepositoryProvider);
      final userId = auth.userId;
      if (!auth.isSignedIn || userId == null) return;
      seenKey = '$userId:${item.wire}';
      if (!_seen.add(seenKey)) return;
      final store = ref.read(localStoreProvider);
      if ((await store.read(storeKey(userId, item)))?.data == true) return;
      final r = await ref.read(meRepositoryProvider).reportDownload(item.wire);
      await store.write(storeKey(userId, item), true);
      ref.read(meProvider.notifier).replace(r.me);
      if (r.awarded && r.amount > 0) {
        // баланс до нарахування — лише якщо екран зі спорами вже його знає (не тягнемо зайвий запит)
        final cached = ref.exists(sporesProvider) ? ref.read(sporesProvider).valueOrNull?.balance : null;
        ref.read(rewardFxProvider.notifier).fire(RewardBurst(
              currency: RewardCurrency.spores,
              amount: r.amount,
              balanceAfter: cached == null ? null : cached + r.amount,
              label: 'за завантаження',
            ));
        ref.invalidate(sporesProvider);
        return;
      }
      if (r.awarded) ref.invalidate(sporesProvider);
      if (r.label != null && r.label!.isNotEmpty) state = r.label;
    } catch (_) {
      // без інтернету — спробуємо ще раз пізніше (позначку не записано)
      if (seenKey != null) _seen.remove(seenKey);
    }
  }

  /// Тост показано.
  void shown() => state = null;
}

final downloadBonusProvider = NotifierProvider<DownloadBonusNotifier, String?>(DownloadBonusNotifier.new);
