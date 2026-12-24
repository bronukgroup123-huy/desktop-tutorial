import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/features/shop/shop_wall.dart' show FrameClock, FrameClockUser, OnScreenPhase;

/// Оформлення вкладки «Безпека» (UI-046, власник 2026-12-21): своя тема — «туристична мапа».
/// Палітра — та сама, що й була: кремовий, темно-зелений, червоний (+ помаранчевий акцент).
/// Без великих картинок і без анімації у спокої: вкладку відкривають у біді, на телефоні з 5 %
/// батареї, тож усе читається за секунду й малюється кодом.

/// Кольори зон — мітки «лісового маркування» (смужка фарби на корі).
const kZoneDanger = AppTheme.danger;
const kZoneHike = AppTheme.darkGreen;
const kZoneKnow = AppTheme.accentOrange;

/// Підкладка зони «Біда зараз».
const kZoneDangerFill = Color(0xfffdeeeb);

/// Кора під міткою.
const _kBark = Color(0xff785c42);

/// Лінії горизонталей на фоні.
const kTopoLine = Color(0x2a4f8a5b);
const kTopoIndexLine = Color(0x3a3f7a4b);

/// Фон вкладки: кремовий папір з ледь помітними горизонталями, як на туристичній мапі.
/// Малюється один раз (лінії рахуються під розмір екрана й кешуються), не рухається з прокруткою.
class SafetyTopoBackground extends StatelessWidget {
  const SafetyTopoBackground({super.key});

  @override
  Widget build(BuildContext context) => const IgnorePointer(
        child: RepaintBoundary(
          child: ColoredBox(
            color: AppTheme.backgroundColor,
            child: CustomPaint(key: ValueKey('safety-topo'), painter: TopoPainter(), child: SizedBox.expand()),
          ),
        ),
      );
}

/// Горизонталі «рельєфу» — ізолінії гладкого поля, знайдені квадратами, що марширують
/// (marching squares). Поле — сума кількох синусоїд: однакове на кожному запуску, без шуму.
class TopoPainter extends CustomPainter {
  const TopoPainter();

  static Size? _cachedSize;
  static (Path, Path)? _cached;

  /// Висота «рельєфу» в точці (dp).
  static double height(double x, double y) =>
      math.sin(x / 61 + 0.7) * math.cos(y / 83 - 1.1) +
      0.6 * math.sin((x + y) / 47 + 2.3) +
      0.45 * math.cos((x - 1.7 * y) / 71) +
      0.3 * math.sin(x / 23 - y / 37 + 0.5);

  static const _step = 10.0;
  static const _levels = 16;

  /// Лінії під розмір: (звичайні, кожна п'ята — товща).
  static (Path, Path) contours(Size size) {
    final cols = (size.width / _step).ceil() + 1;
    final rows = (size.height / _step).ceil() + 1;
    final v = List.generate(rows + 1, (r) => List.generate(cols + 1, (c) => height(c * _step, r * _step)));
    const lo = -2.35, hi = 2.35;
    final thin = Path(), thick = Path();
    for (var l = 1; l < _levels; l++) {
      final iso = lo + (hi - lo) * l / _levels;
      final path = l % 5 == 0 ? thick : thin;
      for (var r = 0; r < rows; r++) {
        for (var c = 0; c < cols; c++) {
          final a = v[r][c], b = v[r][c + 1], d = v[r + 1][c + 1], e = v[r + 1][c];
          final x = c * _step, y = r * _step;
          double t(double p, double q) => (iso - p) / (q - p);
          final pts = <Offset>[];
          if ((a < iso) != (b < iso)) pts.add(Offset(x + _step * t(a, b), y));
          if ((b < iso) != (d < iso)) pts.add(Offset(x + _step, y + _step * t(b, d)));
          if ((e < iso) != (d < iso)) pts.add(Offset(x + _step * t(e, d), y + _step));
          if ((a < iso) != (e < iso)) pts.add(Offset(x, y + _step * t(a, e)));
          for (var i = 0; i + 1 < pts.length; i += 2) {
            path
              ..moveTo(pts[i].dx, pts[i].dy)
              ..lineTo(pts[i + 1].dx, pts[i + 1].dy);
          }
        }
      }
    }
    return (thin, thick);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (_cachedSize != size) {
      _cached = contours(size);
      _cachedSize = size;
    }
    final (thin, thick) = _cached!;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    canvas.drawPath(thin, p..color = kTopoLine..strokeWidth = 1);
    canvas.drawPath(thick, p..color = kTopoIndexLine..strokeWidth = 1.6);
  }

  @override
  bool shouldRepaint(TopoPainter oldDelegate) => false;
}

/// Мітка «лісового маркування»: біла-кольорова-біла смужка фарби на шматку кори.
class TrailBlaze extends StatelessWidget {
  const TrailBlaze({super.key, required this.color, this.size = 30});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        padding: EdgeInsets.symmetric(horizontal: size * 0.13, vertical: size * 0.16),
        decoration: BoxDecoration(color: _kBark, borderRadius: BorderRadius.circular(size * 0.14)),
        child: Column(
          children: [
            Expanded(child: Container(color: Colors.white)),
            Expanded(child: Container(color: color)),
            Expanded(child: Container(color: Colors.white)),
          ],
        ),
      );
}

/// Заголовок зони: мітка, назва й короткий підпис.
class SafetyZoneHeader extends StatelessWidget {
  const SafetyZoneHeader({super.key, required this.color, required this.title, required this.subtitle});

  final Color color;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 10),
        child: Semantics(
          header: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(padding: const EdgeInsets.only(top: 2), child: TrailBlaze(color: color)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTheme.sectionTitle.copyWith(fontSize: 21, height: 1.15)),
                    Text(subtitle, style: const TextStyle(fontSize: 13, color: AppTheme.textMuted)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

/// Плитка в рядку з трьох (компас, чек-лист, картка для рятувальників).
class SafetySquareTile extends StatelessWidget {
  const SafetySquareTile({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: const BoxDecoration(color: AppTheme.tint, shape: BoxShape.circle),
                  child: Icon(icon, color: AppTheme.darkGreen, size: 21),
                ),
                const SizedBox(height: 8),
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppTheme.darkGreen)),
                const SizedBox(height: 2),
                Text(subtitle, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted, height: 1.25)),
              ],
            ),
          ),
        ),
      );
}

/// Картка «Що робити, якщо…»: номер і помаранчевий корінець, як у ламінованих інструкціях.
class SafetyGuideCard extends StatelessWidget {
  const SafetyGuideCard({super.key, required this.number, required this.title, required this.subtitle, required this.onTap});

  final int number;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 6, color: kZoneKnow),
                const SizedBox(width: 12),
                Center(
                  child: Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(color: Color(0xfffdecd7), shape: BoxShape.circle),
                    child: Text('$number', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: kZoneKnow)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppTheme.darkGreen)),
                        const SizedBox(height: 2),
                        Text(subtitle, style: const TextStyle(fontSize: 13, color: AppTheme.textMuted, height: 1.3)),
                      ],
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(left: 4, right: 10),
                  child: Icon(Icons.chevron_right_rounded, color: AppTheme.darkGreen),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Пульсація під час повітряної тривоги: біла точка й кільця, що розходяться. Працює лише поки
/// віджет на екрані (тобто лише під час тривоги); «зменшити анімацію» — нерухома.
///
/// Швидкість (PERF, PO 2026-12-23): тривога триває годинами, а під панеллю вкладки — розмите скло,
/// тож кожен кадр пульсу заново розмивав увесь низ екрана. Тепер кадри — не частіше [kAirAlertPulseFps]/с
/// зі спільного годинника й лише поки пульс видно (прокрутили нижче — стоїть).
class AirAlertPulse extends StatefulWidget {
  const AirAlertPulse({super.key, this.size = 30});

  final double size;

  @override
  State<AirAlertPulse> createState() => _AirAlertPulseState();
}

/// Скільки разів на секунду оновлюється пульс тривоги: кільця розходяться повільно — плавно й так.
const kAirAlertPulseFps = 20;

/// Спільний годинник пульсу тривоги.
final airAlertClock = FrameClock(kAirAlertPulseFps);

class _AirAlertPulseState extends State<AirAlertPulse> with FrameClockUser<AirAlertPulse> {
  @override
  FrameClock get clock => airAlertClock;

  /// Без анімацій — нерухомі кільця з цієї частки циклу.
  late final OnScreenPhase _c =
      OnScreenPhase(airAlertClock, context, period: const Duration(milliseconds: 1600), rest: 0.35)..listen();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(
          key: const ValueKey('air-alert-pulse'),
          size: Size.square(widget.size),
          painter: _PulsePainter(_c),
        ),
      );
}

class _PulsePainter extends CustomPainter {
  _PulsePainter(this.t) : super(repaint: t);

  final ValueListenable<double> t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    for (final phase in const [0.0, 0.5]) {
      final p = (t.value + phase) % 1;
      canvas.drawCircle(
        c,
        r * (0.3 + 0.7 * p),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white.withValues(alpha: 0.85 * (1 - p)),
      );
    }
    canvas.drawCircle(c, r * 0.28, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_PulsePainter oldDelegate) => false;
}

/// Знак «Увага» для оголошень: жовтий трикутник із темною рамкою й знаком оклику.
class WarningSign extends StatelessWidget {
  const WarningSign({super.key, this.size = 34});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: const _WarningSignPainter());
}

class _WarningSignPainter extends CustomPainter {
  const _WarningSignPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final tri = Path()
      ..moveTo(w / 2, h * 0.08)
      ..lineTo(w * 0.97, h * 0.9)
      ..lineTo(w * 0.03, h * 0.9)
      ..close();
    canvas.drawPath(tri, Paint()..color = const Color(0xfffacc15));
    canvas.drawPath(
        tri,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.07
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0xff1f1f1f));
    final ink = Paint()..color = const Color(0xff1f1f1f);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(w * 0.455, h * 0.36, w * 0.545, h * 0.64), Radius.circular(w * 0.04)), ink);
    canvas.drawCircle(Offset(w / 2, h * 0.75), w * 0.055, ink);
  }

  @override
  bool shouldRepaint(_WarningSignPainter oldDelegate) => false;
}
