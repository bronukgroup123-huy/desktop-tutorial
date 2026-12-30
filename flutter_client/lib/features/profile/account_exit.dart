import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/push.dart';
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/forecast/home_widget_sync.dart';
import 'package:flutter_client/features/picks/pick_drafts.dart';
import 'package:flutter_client/features/recognize/recognition_history.dart';
import 'package:flutter_client/features/safety/guardian/guardian_session.dart';
import 'package:flutter_client/features/safety/hike/hike_controller.dart';

/// Похід триває або «Я вдома» ще не дійшло до сервера: вихід зупинить і запис, і зв'язок із Наглядачем, а
/// той отримає хибну тривогу. `true` — можна виходити.
Future<bool> confirmLeaveDuringHike(BuildContext context, WidgetRef ref) async {
  await ref.read(guardianSessionProvider.notifier).restored; // після запуску — з пам'яті телефону
  final session = ref.read(guardianSessionProvider);
  final waiting = session.pendingFinish != null;
  if (!waiting && !session.active && !ref.read(hikeProvider).active) return true;
  if (!context.mounted) return false;
  return await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          key: const ValueKey('leave-hike'),
          title: Text(waiting ? '«Я вдома» ще не надіслано' : 'Похід ще триває'),
          content: Text(waiting
              ? 'Наглядач ще не знає, що ви вдома. Зачекайте, доки з\'явиться інтернет, інакше він може отримати хибну тривогу.'
              : 'Спершу натисніть «Я вдома» на картці походу. Інакше запис зупиниться, а Наглядач не бачитиме, '
                  'де ви, і може отримати хибну тривогу.'),
          actions: [
            TextButton(
              key: const ValueKey('leave-hike-yes'),
              style: TextButton.styleFrom(foregroundColor: AppTheme.danger),
              onPressed: () => Navigator.of(c).pop(true),
              child: const Text('Вийти все одно'),
            ),
            FilledButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Залишитися')),
          ],
        ),
      ) ??
      false;
}

/// Видалити акаунт на сервері, а потім — усе приватне з цього телефону: маршрут і трек, картку для
/// рятувальників, чек-лист, історію розпізнавань, ненадіслані знахідки, підписи віджета.
final deleteAccountProvider = Provider<Future<void> Function()>((ref) => () async {
      final data = ref.read(accountStoreProvider);
      final history = ref.read(recognitionStoreProvider);
      final drafts = ref.read(pickDraftStoreProvider);
      await ref.read(meProvider.notifier).deleteAccount();
      await PushService.forget();
      await ref.read(hikeProvider.notifier).finish();
      ref.read(accountOwnerProvider.notifier).release();
      await data.wipe();
      await history.clear();
      await drafts.wipe();
      await HomeWidgetSync.clear();
    });
