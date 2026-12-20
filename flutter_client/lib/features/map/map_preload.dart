import 'dart:async';

import 'package:flutter/widgets.dart';

/// Через скільки після старту запускати карту у фоні (PO 2026-12-20: «зроби так, щоб карта запускалась
/// заздалегідь»): перший екран встигає намалюватись, а коли людина відкриє «Карту» — рушій, стиль і шари
/// вже готові.
const kMapPreloadDelay = Duration(seconds: 2);

/// Вимкнено в тестах (test/flutter_test_config.dart): карта — лише коли вкладку відкрито.
bool mapPreloadEnabled = true;

/// Вкладка «Карта» створюється разом із застосунком (гілка з `preload`), але сама карта ([child]) —
/// через [kMapPreloadDelay] у фоні, поза екраном і без анімацій; відкрили вкладку раніше — одразу.
class MapPreloadGate extends StatefulWidget {
  const MapPreloadGate({super.key, required this.child, this.delay = kMapPreloadDelay});

  final Widget child;
  final Duration delay;

  @override
  State<MapPreloadGate> createState() => _MapPreloadGateState();
}

class _MapPreloadGateState extends State<MapPreloadGate> {
  bool _ready = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (mapPreloadEnabled) _timer = Timer(widget.delay, _start);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // вкладку відкрили (тікери ввімкнено лише на видимій) — карта потрібна вже
    if (!_ready && TickerMode.valuesOf(context).enabled) _ready = true;
  }

  void _start() {
    if (mounted && !_ready) setState(() => _ready = true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ready ? widget.child : const SizedBox.expand();
}
