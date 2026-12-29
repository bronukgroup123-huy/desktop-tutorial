import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/features/safety/guardian/guardian_session.dart';
import 'package:flutter_client/features/safety/hike/hike_card.dart';
import 'package:flutter_client/features/safety/hike/hike_controller.dart';
import 'package:flutter_client/features/safety/hike/hike_geo.dart';

/// «Похід» живе на вкладці «Карта» (PO 2026-12-21): кнопка «Похід» на карті відкриває знизу картку
/// походу (маршрут → почати → повернутися). У «Безпеці» лишається лише рядок-посилання зі станом походу —
/// від походу залежать тривоги Наглядачеві, тож про нього там нагадуємо.

/// Попросити карту відкрити картку походу (з «Безпеки»). Прапорець, а не подія: карта могла ще не
/// побудуватися — відкриє, щойно з'явиться.
final hikeSheetRequestProvider = StateProvider<bool>((ref) => false);

/// Перейти на карту й відкрити там картку походу.
void openHikeOnMap(BuildContext context, WidgetRef ref) {
  ref.read(hikeSheetRequestProvider.notifier).state = true;
  context.go('/map');
}

/// Перебудовує [builder] щохвилини, поки [enabled] — час походу на кнопці й у рядку «Безпеки» йде,
/// навіть коли людина стоїть на місці (GPS тоді нових точок не дає й стан походу не змінюється).
class MinuteTicker extends StatefulWidget {
  const MinuteTicker({super.key, required this.enabled, required this.builder});

  final bool enabled;
  final WidgetBuilder builder;

  @override
  State<MinuteTicker> createState() => _MinuteTickerState();
}

class _MinuteTickerState extends State<MinuteTicker> {
  Timer? _t;

  void _sync() {
    if (widget.enabled && _t == null) {
      _t = Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!widget.enabled) {
      _t?.cancel();
      _t = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(MinuteTicker old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

String _dur(Duration d) => d.inHours > 0 ? '${d.inHours} год ${d.inMinutes % 60} хв' : '${d.inMinutes} хв';

/// Підпис кнопки «Похід» на карті: триває — з часом.
String hikePillLabel(HikeState hike) {
  if (!hike.active) return hike.hasRoute ? 'Похід · маршрут готовий' : 'Похід';
  final started = hike.startedAt;
  return started == null ? 'Похід триває' : 'Похід · ${_dur(HikeController.now().difference(started))}';
}

/// Картка походу знизу карти. [onRouteOnMap] — «На карті»: закрити картку й ставити точки маршруту.
Future<void> showHikeSheet(BuildContext context, {required VoidCallback onRouteOnMap}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppTheme.backgroundColor,
      builder: (sheet) => HikeSheet(
        onRouteOnMap: () {
          Navigator.of(sheet).pop();
          onRouteOnMap();
        },
      ),
    );

class HikeSheet extends StatelessWidget {
  const HikeSheet({super.key, required this.onRouteOnMap});

  final VoidCallback onRouteOnMap;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
          child: SingleChildScrollView(
            key: const ValueKey('hike-sheet'),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HikeCard(onRouteOnMap: onRouteOnMap),
                const SizedBox(height: 8),
                const Text(
                  'Маршрут і шлях видно на карті. Повернутися допоможе «Додому» — без інтернету.',
                  style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Рядок у «Безпеці»: похід триває — час, пройдене й «Відкрити»; ні — куди переїхав похід.
class HikeMapLink extends ConsumerWidget {
  const HikeMapLink({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      MinuteTicker(enabled: ref.watch(hikeProvider.select((h) => h.active)), builder: (context) => _build(context, ref));

  Widget _build(BuildContext context, WidgetRef ref) {
    final hike = ref.watch(hikeProvider);
    final pending = ref.watch(guardianSessionProvider.select((s) => s.pendingFinish != null));
    final active = hike.active;
    final started = hike.startedAt;
    final subtitle = active
        ? [if (started != null) _dur(HikeController.now().difference(started)), 'пройдено ${distanceLabel(hike.walkedM)}'].join(' · ')
        : pending
            ? 'Повідомимо Наглядача, що ви вдома, щойно з\'явиться інтернет'
            : 'Маршрут, запис шляху й дорога назад — на вкладці «Карта»';
    return Material(
      key: const ValueKey('hike-map-link'),
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: active ? const BorderSide(color: AppTheme.accentOrange, width: 1.5) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openHikeOnMap(context, ref),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: active ? const Color(0xfffdecd7) : AppTheme.tint, shape: BoxShape.circle),
                child: Icon(active ? Icons.hiking_rounded : Icons.route_rounded, color: active ? AppTheme.accentOrange : AppTheme.darkGreen, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(active ? 'Похід триває' : 'Похід',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppTheme.darkGreen)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: const TextStyle(fontSize: 13, color: AppTheme.textMuted, height: 1.3)),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // малий екран і великий шрифт: підпис переноситься, а не виходить за край
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.35),
                    child: Text('На карті',
                        textAlign: TextAlign.end,
                        style: TextStyle(fontWeight: FontWeight.w700, color: active ? AppTheme.accentOrange : AppTheme.darkGreen)),
                  ),
                  Icon(Icons.chevron_right_rounded, color: active ? AppTheme.accentOrange : AppTheme.darkGreen),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
