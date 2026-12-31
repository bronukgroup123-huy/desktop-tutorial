import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/features/safety/guardian/guardian_card.dart';
import 'package:flutter_client/features/safety/hike/compass_screen.dart';
import 'package:flutter_client/features/safety/hike/hike_on_map.dart';
import 'package:flutter_client/features/safety/safety_content.dart';
import 'package:flutter_client/features/safety/safety_device.dart';
import 'package:flutter_client/features/safety/safety_guides.dart';
import 'package:flutter_client/features/safety/safety_style.dart';
import 'package:flutter_client/features/safety/sos_screen.dart';
import 'package:flutter_client/core/ui.dart';
import '../../data/providers.dart';
import '../../data/api/session_identity.dart';
import 'hike/hike_archive_screen.dart';

/// Вкладка «Безпека» (ADR-022 §22.3): повітряна тривога й банер ДСНС, SOS (утримати 3 с),
/// небезпечна погода, похід (маршрут → трек → повернення), компас, мої координати, світловий
/// сигнал, «Заблукали?», «Отруєння», «Інші небезпеки», небезпечні гриби, чек-лист перед походом,
/// картка для рятувальників, екстрені номери. Усе працює без інтернету й без акаунта (гостю теж —
/// ADR-001, уточнення 2026-11-17); тексти — із сервера з копією на телефоні.
/// Оформлення — «туристична мапа» з трьома зонами (UI-046, `safety_style.dart`).
class SafetyScreen extends ConsumerWidget {
  const SafetyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final content = ref.watch(safetyContentProvider).valueOrNull;
    final done = ref.watch(checklistProvider).valueOrNull ?? const <String>{};
    final checklist = content?.checklist ?? const <({String id, String label})>[];
    final rescue = ref.watch(rescueCardProvider).valueOrNull;
    final guides = content?.guides ?? const <SafetyGuide>[];
    // Для кнопки архіву потрібні лише акаунт і право з сервера. Інші зміни
    // профілю не мають перебудовувати всю вкладку із SOS і картками.
    final (_, canArchive) = ref.watch(meProvider.select((value) {
      final me = value.valueOrNull;
      return (me?.id, me?.features.contains('gpx_tracks') == true);
    }));
    void open(Widget screen) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    // Зони (UI-046): «Біда зараз» → «У поході» → «Знати заздалегідь». Один список без
    // перемикачів, щоб SOS ніколи не опинився на іншій сторінці; попередження — над зонами.
    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      appBar: AppBar(
        title: Text('Безпека', style: AppTheme.appBarTitle),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: Stack(
        children: [
          const Positioned.fill(child: SafetyTopoBackground()),
          ListView(
            key: const ValueKey('safety-list'),
            // вкладка — під прозорою панеллю: останні картки не ховаються під нею
            padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              const AirAlertBanner(),
              for (final n in content?.notices ?? const <SafetyNotice>[]) SafetyNoticeBanner(notice: n),
              const WeatherHazardsCard(),
              const SafetyZoneHeader(key: ValueKey('zone-now'), color: kZoneDanger, title: 'Біда зараз', subtitle: 'Без інтернету · один дотик'),
              Container(
                key: const ValueKey('zone-now-panel'),
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
                decoration: BoxDecoration(color: kZoneDangerFill, borderRadius: BorderRadius.circular(22)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Ключ — щоб банери, що з'являються згодом, не скидали стан кнопки SOS посеред утримання.
                    const Center(key: ValueKey('sos-center'), child: SosHoldButton()),
                    const SizedBox(height: 8),
                    Text(
                      'Утримайте 3 секунди: сирена, ваші координати й дзвінок 112.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: AppTheme.textMuted),
                    ),
                    const SizedBox(height: 14),
                    const EmergencyNumbers(),
                    const SizedBox(height: 12),
                    const MyCoordinatesCard(autoLocate: false, display: true),
                    const SizedBox(height: 10),
                    AppTile(
                      key: const ValueKey('open-light-signal'),
                      icon: Icons.flashlight_on_rounded,
                      title: 'Світловий сигнал SOS',
                      subtitle: 'Екран і спалах блимають азбукою Морзе ··· — — — ··· — щоб вас побачили вночі',
                      onTap: () => open(const LightSignalScreen()),
                    ),
                  ],
                ),
              ),
              const SafetyZoneHeader(key: ValueKey('zone-hike'), color: kZoneHike, title: 'У поході', subtitle: 'Хтось знає, де ви, і ви знайдете дорогу назад'),
              // Сам похід — на «Карті» (PO 2026-12-21); тут — стан і посилання.
              const HikeMapLink(),
              const SizedBox(height: 12),
              const GuardianCard(),
              const SizedBox(height: 12),
              // Без Pro архіву немає, тож і кнопки немає (рішення власника 2026-12-31).
              if (canArchive) ...[
                AppTile(
                  key: const ValueKey('open-hike-archive'),
                  icon: Icons.history,
                  title: 'Архів походів',
                  subtitle: '30 днів і збереження GPX',
                  onTap: () => open(HikeArchiveScreen(session: sessionKey(ref.read(authRepositoryProvider).accessToken))),
                ),
                const SizedBox(height: 12),
              ],
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: SafetySquareTile(
                        key: const ValueKey('open-compass'),
                        icon: Icons.explore_rounded,
                        title: 'Компас',
                        subtitle: 'Працює без інтернету',
                        onTap: () => open(const CompassScreen()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SafetySquareTile(
                        key: const ValueKey('open-checklist'),
                        icon: Icons.checklist_rounded,
                        title: 'Чек-лист',
                        subtitle: checklist.isEmpty
                            ? 'Що взяти з собою'
                            : 'Готово ${done.where((d) => checklist.any((c) => c.id == d)).length} з ${checklist.length}',
                        onTap: () => open(const ChecklistScreen()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SafetySquareTile(
                        key: const ValueKey('open-rescue-card'),
                        icon: Icons.medical_information_rounded,
                        title: 'Картка',
                        subtitle: rescue == null || rescue.isEmpty ? 'Для рятувальників: кров, алергії' : 'Заповнено · видно на SOS',
                        onTap: () => open(const RescueCardScreen()),
                      ),
                    ),
                  ],
                ),
              ),
              const SafetyZoneHeader(key: ValueKey('zone-know'), color: kZoneKnow, title: 'Знати заздалегідь', subtitle: 'Прочитайте вдома — у лісі може не бути часу'),
              for (final (i, g) in guides.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SafetyGuideCard(
                    key: ValueKey('open-guide-${g.id}'),
                    number: i + 1,
                    title: g.title,
                    subtitle: g.subtitle,
                    onTap: () => open(SafetyGuideScreen(guide: g)),
                  ),
                ),
              SectionTitle('Небезпечні гриби', padding: const EdgeInsets.fromLTRB(2, 14, 2, 8)),
              const DangerousMushrooms(),
            ],
          ),
        ],
      ),
    );
  }
}

/// Велика кнопка SOS: утримати 3 с (кільце заповнюється) — щоб не натиснути випадково.
class SosHoldButton extends ConsumerStatefulWidget {
  const SosHoldButton({super.key, this.hold = const Duration(seconds: 3)});

  final Duration hold;

  @override
  ConsumerState<SosHoldButton> createState() => _SosHoldButtonState();
}

class _SosHoldButtonState extends ConsumerState<SosHoldButton> with SingleTickerProviderStateMixin {
  // Тривалість утримання — захист від випадкового SOS, а не декоративна анімація.
  // Android «менше анімацій» не має скорочувати необхідні три секунди.
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.hold,
    animationBehavior: AnimationBehavior.preserve,
  )
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _fire();
    });

  Future<void> _fire() async {
    HapticFeedback.heavyImpact();
    _c.reset();
    await Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const SosScreen()));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        key: const ValueKey('sos-hold'),
        onPointerDown: (_) {
          HapticFeedback.selectionClick();
          _c.forward(from: 0);
        },
        onPointerUp: (_) {
          if (mounted && _c.status != AnimationStatus.completed) _c.reverse();
        },
        onPointerCancel: (_) {
          if (mounted) _c.reverse();
        },
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => SizedBox(
            width: 176,
            height: 176,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Металевий обід, як в аварійної кнопки; під час утримання він заповнюється червоним.
                Container(
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xffeeeeea), Color(0xffb9b9b3), Color(0xff8f8f89)],
                    ),
                    boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 4))],
                  ),
                ),
                Container(
                  width: 158,
                  height: 158,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xff7d7d78)),
                ),
                SizedBox.expand(
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: CircularProgressIndicator(
                      value: _c.value,
                      strokeWidth: 7,
                      strokeCap: StrokeCap.round,
                      color: AppTheme.danger,
                      backgroundColor: Colors.transparent,
                    ),
                  ),
                ),
                Container(
                  width: 144,
                  height: 144,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      center: const Alignment(-0.35, -0.45),
                      radius: 0.95,
                      colors: [
                        Color.lerp(const Color(0xfff26b66), const Color(0xffd32f2f), _c.value)!,
                        Color.lerp(const Color(0xffe53935), const Color(0xffb71c1c), _c.value)!,
                        Color.lerp(const Color(0xffb71c1c), const Color(0xff8e1212), _c.value)!,
                      ],
                      stops: const [0, 0.55, 1],
                    ),
                    boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 3))],
                  ),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(16),
                  // Коло фіксованого розміру: з великим шрифтом напис зменшується, а не вилазить (UI-001).
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('SOS',
                            style: TextStyle(color: Colors.white, fontSize: 42, fontWeight: FontWeight.w900, letterSpacing: 3, shadows: [
                              Shadow(color: Color(0x55000000), blurRadius: 2, offset: Offset(0, 1)),
                            ])),
                        Text(_c.value > 0 ? 'Тримайте…' : 'Утримати 3 с',
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// 112, 101, 102, 103 — дотик відкриває набір номера (ADR-022 §22.3 п.15). Рядок кнопок одразу
/// під SOS (UI-046), а не внизу вкладки: у біді до них не треба гортати.
class EmergencyNumbers extends ConsumerWidget {
  const EmergencyNumbers({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Row(
        children: [
          for (final (i, n) in kEmergencyNumbers.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: _NumberButton(n: n, onTap: () => ref.read(safetyDeviceProvider).dial(n.number))),
          ],
        ],
      );
}

class _NumberButton extends StatelessWidget {
  const _NumberButton({required this.n, required this.onTap});

  final ({String number, String short, String title, String note}) n;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final main = n.number == '112';
    final fg = main ? Colors.white : AppTheme.darkGreen;
    return Semantics(
      button: true,
      label: 'Подзвонити ${n.number}, ${n.title}',
      excludeSemantics: true,
      child: Material(
        key: ValueKey('call-${n.number}'),
        color: main ? AppTheme.danger : Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: main ? BorderSide.none : const BorderSide(color: Color(0xffd2ded4)),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(n.number, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: fg)),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(n.short, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: main ? Colors.white : AppTheme.textMuted)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
