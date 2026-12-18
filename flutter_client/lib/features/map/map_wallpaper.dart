import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Фон-«шпалери» за картою (PO 2026-12-10, BLK-021): одна картинка розміром з екран.
///
/// Карта поза областю прозора (Android `translucentTextureView`), тож картинка видна там,
/// де немає «землі» області. Вона не масштабується разом з картою — чітка на будь-якому
/// наближенні й ніколи не змінюється; лише трохи зсувається від помітного нахилу телефона (дрібний рух — ні).
const mapWallpaperAsset = 'assets/textures/map_wallpaper.webp';

/// Запас для руху: картинка більша за екран на цю частку з кожного боку.
const mapWallpaperMargin = 0.04;

/// Мертва зона (м/с² різниці прискорення): ≈ 6° від звичного положення. Тремтіння руки, кроки й легке
/// погойдування фон не зсувають — він рухається лише від помітного нахилу (PO 2026-12-17).
const mapWallpaperDeadZoneMs2 = 1.0;

/// Нахил, що дає повний зсув: ≈ 20° від звичного положення.
const mapWallpaperFullTiltMs2 = 3.4;

/// Шпалери — лише на Android: прозора карта є тільки там (на iOS — фон-полотно під картою).
bool get mapWallpaperSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Зсув шпалер (частки −1…1 по осях) з поточного нахилу [fast] відносно звичного [rest].
///
/// [rest] повільно наздоганяє [fast], тож будь-яке звичне положення телефона — це «центр»,
/// а фон відгукується лише на рух і плавно повертається на місце.
///
/// Нахил до [mapWallpaperDeadZoneMs2] — нуль; далі зсув м'яко (без ривка) росте до повного при
/// [mapWallpaperFullTiltMs2].
Offset mapWallpaperShift({required Offset fast, required Offset rest}) {
  double axis(double v) {
    final t = ((v.abs() - mapWallpaperDeadZoneMs2) / (mapWallpaperFullTiltMs2 - mapWallpaperDeadZoneMs2)).clamp(0.0, 1.0);
    if (t == 0) return 0;
    return v.sign * t * t * (3 - 2 * t);
  }

  // Нахил праворуч (x датчика зменшується) — фон зсувається ліворуч, як глибший шар.
  return Offset(axis(fast.dx - rest.dx), -axis(fast.dy - rest.dy));
}

class MapWallpaper extends StatefulWidget {
  const MapWallpaper({super.key, this.events});

  /// Джерело нахилу (для тестів); за замовчуванням — акселерометр.
  final Stream<AccelerometerEvent>? events;

  @override
  State<MapWallpaper> createState() => _MapWallpaperState();
}

class _MapWallpaperState extends State<MapWallpaper> with WidgetsBindingObserver {
  StreamSubscription<AccelerometerEvent>? _sub;
  Offset? _fast, _rest;
  Offset _shift = Offset.zero;
  bool _wantMotion = false;
  bool _resumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Без руху: системне «зменшити анімацію» або вкладка не на екрані (TickerMode).
    _wantMotion = !MediaQuery.disableAnimationsOf(context) && TickerMode.valuesOf(context).enabled;
    _syncSensor();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _syncSensor();
  }

  void _syncSensor() {
    final on = _wantMotion && _resumed;
    if (on && _sub == null) {
      final stream = widget.events ?? accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval);
      _sub = stream.listen(_onTilt, onError: (Object _) => _stop(), cancelOnError: true);
    } else if (!on && _sub != null) {
      _stop();
    }
  }

  void _stop() {
    _sub?.cancel();
    _sub = null;
    _fast = _rest = null;
    if (_shift != Offset.zero && mounted) setState(() => _shift = Offset.zero);
  }

  void _onTilt(AccelerometerEvent e) {
    final v = Offset(e.x, e.y);
    // сильніше згладжування: одиночний поштовх датчика (крок, удар) не смикає фон
    final fast = _fast = _fast == null ? v : Offset.lerp(_fast, v, 0.12)!;
    final rest = _rest = _rest == null ? v : Offset.lerp(_rest, fast, 0.02)!;
    final next = mapWallpaperShift(fast: fast, rest: rest);
    // Перебудова лише помітних змін (≈ 0,5 % зсуву), щоб не навантажувати кадри.
    if ((next - _shift).distance > 0.005 && mounted) setState(() => _shift = next);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final size = box.biggest;
      final dx = size.width * mapWallpaperMargin, dy = size.height * mapWallpaperMargin;
      return ClipRect(
        child: OverflowBox(
          maxWidth: size.width + 2 * dx,
          maxHeight: size.height + 2 * dy,
          child: Transform.translate(
            offset: Offset(_shift.dx * dx, _shift.dy * dy),
            child: RepaintBoundary(
              child: Image.asset(
                mapWallpaperAsset,
                width: size.width + 2 * dx,
                height: size.height + 2 * dy,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
                excludeFromSemantics: true,
              ),
            ),
          ),
        ),
      );
    });
  }
}
