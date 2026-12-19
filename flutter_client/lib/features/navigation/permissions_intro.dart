import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/device_permissions.dart';
import 'package:flutter_client/core/push.dart';
import 'package:flutter_client/data/local/local_store.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/profile/app_prefs.dart';
import 'package:flutter_client/features/profile/cabin_sheet.dart';

/// Перший запит дозволів (PO 2026-12-19): одразу після входу — одна панель з поясненням, навіщо сповіщення й
/// місцезнаходження, далі системні вікна. Лише раз; змінити — «Профіль → Налаштування → Сповіщення й дозволи».
/// Спитати немає чого (усе вже дозволено чи заборонено, або телефон не відповів) — панелі немає.
Future<void> maybeAskPermissions(BuildContext context, WidgetRef ref) async {
  final LocalStore store;
  try {
    store = ref.read(localStoreProvider);
    if ((await store.read(kPermissionsAskedKey))?.data == true) return;
  } catch (_) {
    return; // без сховища (тести, вітрина) — не питаємо
  }
  final device = ref.read(devicePermissionsProvider);
  bool registered;
  try {
    final me = await ref.read(meProvider.future).timeout(const Duration(seconds: 10));
    registered = me != null && !me.isGuest;
  } catch (_) {
    registered = false;
  }
  final askPush = registered && PushService.available && await device.pushAccess() == Access.ask;
  final askLocation = await device.locationAccess() == Access.ask;
  if (!askPush && !askLocation) return;
  if (!context.mounted) return;
  final allow = await showCabinSheet<bool>(context, isScrollControlled: true, builder: (_) => PermissionsIntro(push: askPush, location: askLocation));
  try {
    await store.write(kPermissionsAskedKey, true);
  } catch (_) {}
  if (allow != true) return;
  if (askPush && await device.requestPush() == Access.granted) {
    await ref.read(pushOnProvider.notifier).set(true);
    final token = await device.pushToken();
    if (token != null) unawaited(ref.read(friendsRepositoryProvider).registerPush(token, device.platform).then((_) {}, onError: (_) {}));
  }
  if (askLocation) await device.requestLocation();
}

/// Панель «Щоб нічого не пропустити»: що й навіщо просимо, «Дозволити» / «Пізніше».
class PermissionsIntro extends StatelessWidget {
  const PermissionsIntro({super.key, required this.push, required this.location});

  final bool push;
  final bool location;

  @override
  Widget build(BuildContext context) => SafeArea(
        key: const ValueKey('permissions-intro'),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const CabinSheetTitle('Щоб нічого не пропустити'),
            const CabinSheetDivider(),
            if (push)
              const _Why(
                icon: Icons.notifications_none_rounded,
                title: 'Сповіщення',
                text: 'Запити в друзі, тривоги від тих, кого ви наглядаєте, і початок хвилі на ваших ділянках. '
                    'Без координат у тексті сповіщення.',
              ),
            if (location)
              const _Why(
                icon: Icons.location_on_outlined,
                title: 'Місцезнаходження',
                text: 'Щоб поставити точку там, де ви стоїте, вести похід і передати координати в SOS. '
                    'Лише коли ви користуєтесь застосунком.',
              ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: Text(
                'Вимкнути чи ввімкнути знову можна будь-коли: Профіль → Налаштування → Сповіщення й дозволи.',
                style: TextStyle(fontSize: 13, height: 1.35, color: kSheetInkMuted),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: FilledButton(
                key: const ValueKey('permissions-allow'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF7A4622),
                  foregroundColor: const Color(0xFFFFF4DF),
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Дозволити', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
              ),
            ),
            const SizedBox(height: 4),
            TextButton(
              key: const ValueKey('permissions-later'),
              style: TextButton.styleFrom(foregroundColor: kSheetInkMuted, minimumSize: const Size.fromHeight(44)),
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Пізніше'),
            ),
          ]),
        ),
      );
}

class _Why extends StatelessWidget {
  const _Why({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 28, color: const Color(0xFF7A4622)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: kSheetInk)),
              const SizedBox(height: 2),
              Text(text, style: const TextStyle(fontSize: 13.5, height: 1.35, color: kSheetInk)),
            ]),
          ),
        ]),
      );
}
