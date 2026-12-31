import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/device_permissions.dart';
import 'package:flutter_client/core/push.dart';
import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/core/ui.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/navigation/push_sync.dart';
import 'package:flutter_client/features/profile/app_prefs.dart';

/// Медовий акцент на папері налаштувань (перемикачі).
const _honey = Color(0xFFD9842A);
const _honeyDark = Color(0xFF9A5414);

/// Іконка рядка тим самим коричневим чорнилом, що й «штампи» налаштувань (для дозволів малюнків немає).
class InkGlyph extends StatelessWidget {
  const InkGlyph(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) =>
      // кружок як у штампів-малюнків поруч (InkStamp)
      Container(
        width: 40,
        height: 40,
        decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFE1D1B6)),
        child: Icon(icon, size: 22, color: const Color(0xFF5A3418)),
      );
}

/// Перемикач у кольорах паперу: медовий, коли ввімкнено.
class PaperSwitch extends StatelessWidget {
  const PaperSwitch({super.key, required this.value, required this.onChanged, required this.label});

  final bool value;
  final ValueChanged<bool>? onChanged;

  /// Що вмикає — для TalkBack (сам перемикач без тексту).
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
        label: label,
        child: Switch(
        value: value,
        onChanged: onChanged,
        activeThumbColor: const Color(0xFFFFF6E2),
        activeTrackColor: _honey,
        inactiveThumbColor: const Color(0xFF9A7650),
        inactiveTrackColor: const Color(0xFFEAD6B0),
        trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? _honeyDark : const Color(0xFF9A7650)),
        ),
      );
}

/// «Сповіщення й дозволи» (PO 2026-12-19): сповіщення можна вимкнути й увімкнути знову, місцезнаходження —
/// видно стан і як змінити. Стан телефону перечитується, коли повертаються з його налаштувань.
class PermissionRows extends ConsumerStatefulWidget {
  const PermissionRows({super.key, required this.registered, required this.divider});

  /// Сповіщення є лише в акаунті (друзі, Наглядач, хвилі) — гостю лише місцезнаходження.
  final bool registered;

  /// Лінія між рядками (як в інших розділах налаштувань).
  final Widget divider;

  @override
  ConsumerState<PermissionRows> createState() => _PermissionRowsState();
}

class _PermissionRowsState extends ConsumerState<PermissionRows> with WidgetsBindingObserver {
  Access _push = Access.unknown;
  Access _location = Access.unknown;
  bool _busy = false;

  DevicePermissions get _device => ref.read(devicePermissionsProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // повернулись із налаштувань телефону — там могли змінити дозволи
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final device = _device;
    final push = await device.pushAccess();
    final location = await device.locationAccess();
    if (!mounted) return;
    setState(() {
      _push = push;
      _location = location;
    });
  }

  bool get _pushRow => widget.registered && PushService.available;

  Future<void> _setPush(bool on) async {
    if (_busy) return;
    if (!on) {
      if (!await _confirmPushOff(context)) return;
      if (!mounted) return;
      setState(() => _busy = true);
      // Екран можуть закрити посеред — усе потрібне беремо до першого очікування.
      final owner = ref.read(accountOwnerProvider);
      final store = ref.read(localStoreProvider);
      final friends = ref.read(friendsRepositoryProvider);
      await ref.read(pushOnProvider.notifier).set(false);
      final token = await _device.pushToken();
      if (token != null) {
        try {
          await store.write(kPushReleaseKey, {'token': token, 'owner': owner});
        } catch (_) {}
        try {
          // Друзі, чий ви Наглядач, одразу побачать, що тривога сюди не дійде.
          await friends.unregisterPush(token).timeout(const Duration(seconds: 5));
          await store.delete(kPushReleaseKey);
        } catch (_) {
          // без зв'язку — знімемо пізніше (`pushSyncProvider`)
          if (mounted) ref.invalidate(pushSyncProvider);
        }
      }
      await _device.deletePushToken();
      if (mounted) setState(() => _busy = false);
      return;
    }
    setState(() => _busy = true);
    try {
      if (_push == Access.blocked) {
        // телефон уже заборонив — системне вікно не з'явиться, лише його налаштування
        await _device.openAppSettings();
        return;
      }
      final access = await _device.requestPush();
      if (access != Access.granted) {
        if (mounted) showToast(context, 'Сповіщення заборонені в телефоні — дозвольте їх у налаштуваннях телефону.');
        return;
      }
      await ref.read(pushOnProvider.notifier).set(true);
      final token = await _device.pushToken();
      if (token != null) {
        try {
          await ref.read(friendsRepositoryProvider).registerPush(token, _device.platform);
        } catch (_) {
          // сервер недоступний — зареєструється сам (`pushSyncProvider`)
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  /// «Перевірити сповіщення»: сервер шле пробну тривогу на цей телефон, собі самому (ADR-022 §22.2).
  Future<void> _testPush() async {
    if (_busy) return;
    final friends = ref.read(friendsRepositoryProvider);
    final guardian = ref.read(guardianRepositoryProvider);
    final owner = ref.read(accountOwnerProvider);
    // Увійшов інший акаунт: його телефон не прив'язуємо й чужого результату не показуємо.
    bool sameOwner() => mounted && ref.read(accountOwnerProvider) == owner;
    setState(() => _busy = true);
    String? error;
    String? done;
    try {
      final token = await _device.pushToken().timeout(const Duration(seconds: 10), onTimeout: () => null);
      if (!sameOwner()) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      if (token == null) {
        error = 'Телефон не підключився до служби сповіщень. Перевірте інтернет і сервіси Google Play та спробуйте ще раз.';
      } else {
        // спершу саме цей телефон: інакше сервер надіслав би лише на інший і сказав «надіслано»
        await friends.registerPush(token, _device.platform);
        if (!sameOwner()) {
          if (mounted) setState(() => _busy = false);
          return;
        }
        done = await guardian.testAlert(token) ?? 'Пробну тривогу надіслано';
      }
    } on ApiException catch (e) {
      error = e.userMessage;
    } catch (_) {
      error = 'Не вдалося перевірити сповіщення. Спробуйте ще раз.';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!sameOwner()) return;
    showToast(context, error ?? done!, isError: error != null);
  }

  Future<void> _tapLocation() async {
    if (_location == Access.ask) {
      await _device.requestLocation();
      await _refresh();
    } else {
      // дозволено (вимкнути) або заборонено (дозволити) — лише в налаштуваннях телефону
      await _device.openAppSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = ref.watch(pushOnProvider);
    final pushShown = on && _push == Access.granted;
    final rows = <Widget>[
      if (_pushRow)
        AppTile(
          key: const ValueKey('settings-push'),
          leading: const InkGlyph(Icons.notifications_none_rounded),
          title: 'Сповіщення',
          subtitle: !on
              ? 'Вимкнено на цьому телефоні'
              : switch (_push) {
                  Access.blocked => 'Заборонено в налаштуваннях телефону — торкніться, щоб відкрити',
                  Access.ask => 'Ще не дозволено — торкніться, щоб дозволити',
                  _ => 'Запити в друзі, тривоги Наглядача, хвилі на ділянках',
                },
          onTap: _busy ? null : () => on && _push == Access.blocked ? _device.openAppSettings() : _setPush(!pushShown),
          trailing: PaperSwitch(key: const ValueKey('settings-push-switch'), label: 'Сповіщення', value: pushShown, onChanged: _busy ? null : _setPush),
        ),
      if (_pushRow && pushShown)
        AppTile(
          key: const ValueKey('settings-push-test'),
          leading: const InkGlyph(Icons.notifications_active_outlined),
          title: 'Перевірити сповіщення',
          subtitle: _busy ? 'Надсилаємо…' : 'Надіслати пробну тривогу собі. Друзям нічого не піде',
          onTap: _busy ? null : _testPush,
        ),
      AppTile(
        key: const ValueKey('settings-location'),
        leading: const InkGlyph(Icons.location_on_outlined),
        title: 'Місцезнаходження',
        subtitle: switch (_location) {
          Access.granted => 'Дозволено — для точок, походу й SOS. Вимкнути — в налаштуваннях телефону',
          Access.ask => 'Не дозволено — торкніться, щоб дозволити',
          Access.blocked => 'Заборонено в налаштуваннях телефону — торкніться, щоб відкрити',
          Access.unknown => 'Змінити — в налаштуваннях телефону',
        },
        onTap: _tapLocation,
        trailing: Text(
          switch (_location) { Access.granted => 'Дозволено', Access.ask => 'Дозволити', _ => 'Змінити' },
          key: const ValueKey('settings-location-state'),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13.5,
            color: _location == Access.granted ? PaperInk.muted : _honeyDark,
          ),
        ),
      ),
    ];
    return Column(children: [
      for (var i = 0; i < rows.length; i++) ...[if (i > 0) widget.divider, rows[i]],
    ]);
  }
}

Future<bool> _confirmPushOff(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const ValueKey('push-off-confirm'),
        title: const Text('Вимкнути сповіщення?'),
        content: const Text(
          'На цей телефон не прийдуть запити в друзі, сповіщення про хвилі й тривоги від тих, кого ви наглядаєте '
          '(SOS і «не повернувся вчасно»). Увімкнути знову можна тут же.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Залишити')),
          TextButton(key: const ValueKey('push-off-yes'), onPressed: () => Navigator.of(c).pop(true), child: const Text('Вимкнути')),
        ],
      ),
    ) ==
    true;

/// «Менше анімації»: фон не рухається, речі не оживають, без відблисків. Якщо в телефоні вже вимкнено
/// анімацію — діє завжди, перемикач лише показує це.
class ReduceMotionTile extends ConsumerWidget {
  const ReduceMotionTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(reduceMotionProvider);
    // системне налаштування — до нашого перемикача (MyApp додає наш поверх системного)
    final system = View.of(context).platformDispatcher.accessibilityFeatures.disableAnimations;
    return AppTile(
      key: const ValueKey('settings-reduce-motion'),
      leading: const InkGlyph(Icons.motion_photos_off_outlined),
      title: 'Менше анімації',
      subtitle: system
          ? 'У телефоні вимкнено анімацію — діє завжди'
          : 'Фон не рухається, речі й кіт не оживають, без відблисків',
      onTap: system ? null : () => ref.read(reduceMotionProvider.notifier).set(!mine),
      trailing: PaperSwitch(
        key: const ValueKey('settings-reduce-motion-switch'),
        label: 'Менше анімації',
        value: system || mine,
        onChanged: system ? null : (v) => ref.read(reduceMotionProvider.notifier).set(v),
      ),
    );
  }
}
