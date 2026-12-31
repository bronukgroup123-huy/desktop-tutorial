import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/data/models/guardian.dart';
import 'package:flutter_client/features/safety/guardian/guardian_session.dart';
import 'package:flutter_client/features/safety/safety_device.dart';
import 'package:flutter_client/features/safety/safety_guides.dart' show RescueCardView;
import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter_client/core/app_theme.dart';

const _sosRed = AppTheme.danger;

/// Екран SOS (ADR-022 §22.3 п.1): сирена вмикається одразу, «Подзвонити 112», мої координати
/// великими цифрами, світловий сигнал. Похід із Наглядачем — тривога Наглядачам (push +
/// Telegram, без координат, §22.2). Працює без інтернету й без акаунта.
class SosScreen extends ConsumerStatefulWidget {
  const SosScreen({super.key, this.sirenOnStart = true});

  final bool sirenOnStart;

  @override
  ConsumerState<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends ConsumerState<SosScreen> {
  late final SafetyDevice _device = ref.read(safetyDeviceProvider);
  bool _siren = false;

  @override
  void initState() {
    super.initState();
    _device.keepAwake(true);
    if (widget.sirenOnStart) _setSiren(true);
    unawaited(_sendSos());
    // Поверх SOS не має лишатися сторонніх повідомлень: ні напису, ні кнопки, що веде з цього екрана.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
    });
  }

  String? _hikeId;
  int? _revision;
  OwnerHike? _beforeAttempt;
  bool _sending = true;
  SosResult? _result;

  Future<void> _sendSos({bool retry = false}) async {
    if (retry && _sending) return;
    final controller = ref.read(guardianSessionProvider.notifier);
    if (retry) setState(() => _sending = true);
    await controller.restored;
    // Наглядача ще не підключено (старт без зв'язку) — саме час спробувати ще раз.
    if (mounted && ref.read(guardianSessionProvider).pendingStart != null) await controller.sync();
    if (!mounted) return;
    final session = ref.read(guardianSessionProvider);
    if (!retry || _hikeId == null) {
      setState(() {
        _hikeId = session.hikeId;
        _revision = session.sosRevision;
      });
    }
    if (_hikeId == null || _hikeId != session.hikeId || _revision != session.sosRevision) {
      setState(() => _sending = false);
      return;
    }
    _beforeAttempt = session.view;
    final result = await controller.sos();
    if (!mounted) return;
    setState(() {
      _result = result;
      _sending = false;
    });
  }

  Widget _guardianStatus(GuardianSessionState session) {
    final hike = session.view;
    final sameHike = session.hikeId == _hikeId && session.sosRevision == _revision;
    final confirmed = hike != null && hike.sos && !identical(hike, _beforeAttempt);
    var retry = false;
    final String message;
    if (_sending) {
      message = _hikeId == null ? 'Перевіряємо стан походу…' : 'Надсилаємо SOS…';
    } else if (_hikeId == null && session.pendingStart != null) {
      retry = true;
      message = 'Наглядача ще не підключено: немає зв’язку із сервером. Телефонуйте 112.';
    } else if (_hikeId == null) {
      message = 'Немає активного походу з Наглядачем. SOS працює лише на телефоні.';
    } else if (!sameHike || _result == SosResult.changed) {
      message = 'Стан походу змінився. Перевірте картку походу.';
    } else if (confirmed) {
      final at = hike.sosAt;
      final time = at == null ? '' : ' о ${TimeOfDay.fromDateTime(at).format(context)}';
      final detail = switch (hike.sosDispatch) {
        'no_guardians' => 'У поході немає Наглядачів.',
        'provider_accepted' => 'Сервіс сповіщень прийняв повідомлення. Отримання Наглядачем не підтверджено.',
        _ => hike.guardians.isEmpty ? 'У поході немає Наглядачів.' : 'Отримання Наглядачем не підтверджено.',
      };
      message = 'Сервер прийняв SOS$time. $detail';
    } else {
      retry = _result == SosResult.unconfirmed || _result == SosResult.rejected;
      message = _result == SosResult.rejected
          ? 'Сервер відхилив SOS. Перевірте стан походу.'
          : 'Немає підтвердження від сервера. Перевірте зв’язок.';
    }
    return Semantics(
      liveRegion: true,
      child: Column(
        children: [
          Text(message,
              key: const ValueKey('sos-guardian'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
          if (retry)
            OutlinedButton(
              key: const ValueKey('sos-retry'),
              onPressed: () => _sendSos(retry: true),
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white)),
              child: const Text('Повторити SOS'),
            ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }

  Future<void> _setSiren(bool on) async {
    setState(() => _siren = on);
    try {
      await _device.siren(on);
    } catch (_) {
      if (mounted) setState(() => _siren = false);
    }
  }

  @override
  void dispose() {
    _device.siren(false);
    _device.keepAwake(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        key: const ValueKey('sos-screen'),
        backgroundColor: _sosRed,
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            children: [
              const Text('SOS',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 56, fontWeight: FontWeight.w900, letterSpacing: 6)),
              const Text('Залишайтеся на місці. Бережіть батарею.',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 15)),
              const SizedBox(height: 20),
              SizedBox(
                height: 72,
                child: FilledButton.icon(
                  key: const ValueKey('sos-call-112'),
                  onPressed: () => _device.dial('112'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: _sosRed,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  icon: const Icon(Icons.call_rounded, size: 30),
                  label: const Text('Подзвонити 112', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                ),
              ),
              const SizedBox(height: 14),
              _guardianStatus(ref.watch(guardianSessionProvider)),
              const MyCoordinatesCard(dark: true),
              // Картка для рятувальників (ADR-022 §22.3 п.16) — якщо заповнена.
              const RescueCardView(),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _SosToggle(
                      key: const ValueKey('sos-siren'),
                      icon: _siren ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                      label: _siren ? 'Сирена увімкнена' : 'Сирена',
                      active: _siren,
                      onTap: () => _setSiren(!_siren),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _SosToggle(
                      key: const ValueKey('sos-light'),
                      icon: Icons.flashlight_on_rounded,
                      label: 'Світловий сигнал',
                      active: false,
                      onTap: () async {
                        if (_siren) await _setSiren(false);
                        if (!context.mounted) return;
                        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LightSignalScreen(fromSos: true)));
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              if (_hikeId != null)
                const Text('Закриття екрана не скасовує SOS. Скасувати його можна в картці походу.',
                    textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
              OutlinedButton(
                key: const ValueKey('sos-close'),
                onPressed: () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white70),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('Закрити екран', style: TextStyle(fontSize: 16)),
              ),
            ],
          ),
        ),
      );
}

class _SosToggle extends StatelessWidget {
  const _SosToggle({super.key, required this.icon, required this.label, required this.active, required this.onTap});

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: active ? Colors.white : Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
            child: Column(
              children: [
                Icon(icon, color: active ? _sosRed : Colors.white, size: 30),
                const SizedBox(height: 6),
                Text(label,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: active ? _sosRed : Colors.white, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      );
}

/// Поле й цифри «екрана GPS» для [MyCoordinatesCard.display].
const kGpsScreen = Color(0xff18281e);
const kGpsInk = Color(0xffc4f5cc);

/// «Мої координати» (ADR-022 §22.3 п.8): великими цифрами, щоб продиктувати 112; «Скопіювати»;
/// погана точність — попередження про можливі збої GPS (§22.5 п.5).
class MyCoordinatesCard extends ConsumerStatefulWidget {
  const MyCoordinatesCard({super.key, this.dark = false, this.autoLocate = true, this.display = false});

  /// На червоному екрані SOS.
  final bool dark;

  /// Як екран GPS-навігатора: світлі цифри на темному полі (вкладка «Безпека», UI-046) —
  /// видно на сонці, легко продиктувати рятувальнику.
  final bool display;
  final bool autoLocate;

  @override
  ConsumerState<MyCoordinatesCard> createState() => _MyCoordinatesCardState();
}

class _MyCoordinatesCardState extends ConsumerState<MyCoordinatesCard> {
  SafetyFix? _fix;
  LocateError? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.autoLocate) WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
  }

  Future<void> _locate() async {
    if (_busy) return;
    setState(() => _busy = true);
    final r = await ref.read(safetyDeviceProvider).locate();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _fix = r.fix ?? _fix;
      _error = r.fix == null ? r.error : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final light = widget.dark || widget.display;
    final fg = widget.display ? kGpsInk : (widget.dark ? Colors.white : AppTheme.darkGreen);
    final dim = fg.withValues(alpha: 0.75);
    final fix = _fix;
    return Container(
      key: const ValueKey('my-coordinates'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: BoxDecoration(
        color: widget.display ? kGpsScreen : (widget.dark ? Colors.white.withValues(alpha: 0.15) : Colors.white),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.my_location_rounded, color: fg, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text('Мої координати', style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: 16))),
              if (_busy)
                SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
              else
                IconButton(
                  key: const ValueKey('coords-refresh'),
                  onPressed: _locate,
                  icon: Icon(Icons.refresh_rounded, color: fg),
                  tooltip: 'Оновити координати',
                ),
            ],
          ),
          if (fix != null) ...[
            const SizedBox(height: 4),
            SelectableText(fix.decimal,
                key: const ValueKey('coords-decimal'),
                style: TextStyle(color: fg, fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 0.5)),
            Text(fix.dms, style: TextStyle(color: dim, fontSize: 13)),
            if (fix.ageLabel(clock.now()) case final age?)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Це останнє відоме місце ($age), а не те, де ви зараз. Рятувальникам скажіть, коли ви там були.',
                  key: const ValueKey('coords-last-known'),
                  style: TextStyle(color: light ? const Color(0xffffe082) : AppTheme.warning, fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            const SizedBox(height: 4),
            Text(
              fix.lowAccuracy
                  ? 'Точність низька (±${fix.accuracyM.round()} м) — можливі збої GPS. Вийдіть на відкрите місце й оновіть.'
                  : 'Точність ±${fix.accuracyM.round()} м',
              key: const ValueKey('coords-accuracy'),
              style: TextStyle(
                color: fix.lowAccuracy ? (light ? const Color(0xffffe082) : AppTheme.warning) : dim,
                fontSize: 13,
                fontWeight: fix.lowAccuracy ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const ValueKey('coords-copy'),
                onPressed: () async {
                  await ref.read(safetyDeviceProvider).copy(fix.decimal);
                  if (!context.mounted) return;
                  ScaffoldMessenger.maybeOf(context)
                    ?..hideCurrentSnackBar()
                    ..showSnackBar(const SnackBar(content: Text('Координати скопійовано')));
                },
                style: TextButton.styleFrom(foregroundColor: fg),
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Скопіювати'),
              ),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                switch (_error) {
                  LocateError.denied => 'Дозвольте доступ до геолокації, щоб бачити свої координати.',
                  LocateError.unavailable => 'Не вдалося визначити місце. Вийдіть на відкрите місце й оновіть.',
                  null => _busy ? 'Визначаємо місце…' : 'Натисніть ⟳, щоб визначити місце.',
                },
                key: const ValueKey('coords-status'),
                style: TextStyle(color: dim),
              ),
            ),
        ],
      ),
    );
  }
}

/// Світловий сигнал SOS (ADR-022 §22.3 п.17): екран і спалах блимають азбукою Морзе
/// (··· — — — ···), екран не гасне. Дотик — вийти.
class LightSignalScreen extends ConsumerStatefulWidget {
  const LightSignalScreen({super.key, this.fromSos = false});

  /// Відкрито з екрана SOS: після виходу екран і далі не гасне.
  final bool fromSos;

  @override
  ConsumerState<LightSignalScreen> createState() => _LightSignalScreenState();
}

class _LightSignalScreenState extends ConsumerState<LightSignalScreen> {
  late final SafetyDevice _device = ref.read(safetyDeviceProvider);
  final _steps = morseSos();
  Timer? _timer;
  int _i = 0;
  bool _on = false;
  bool _torch = true;

  @override
  void initState() {
    super.initState();
    _device.keepAwake(true);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _step();
  }

  void _step() {
    final s = _steps[_i];
    setState(() => _on = s.on);
    if (_torch) {
      _device.torch(s.on).then((ok) {
        if (!ok && mounted) setState(() => _torch = false); // немає спалаху — лише екран
      });
    }
    _timer = Timer(s.d, () {
      if (!mounted) return;
      _i = (_i + 1) % _steps.length;
      _step();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _device.torchOff();
    _device.keepAwake(widget.fromSos);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        key: const ValueKey('light-signal'),
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).pop(),
        child: ColoredBox(
          color: _on ? Colors.white : Colors.black,
          child: SizedBox.expand(
            child: SafeArea(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: Text(
                    '··· — — — ···  Торкніться, щоб вийти',
                    style: TextStyle(color: _on ? Colors.black54 : Colors.white54, fontSize: 14, decoration: TextDecoration.none),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
