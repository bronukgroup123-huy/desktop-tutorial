// Макет вкладки «Розпізнати» для PO (не підключений до застосунку), 2026-12-12:
//   - пошук на місці заголовка; праворуч — «лісове око» (ШІ), кошик (категорії), рюкзак (усі фото на телефон);
//   - шапка закріплена: під час гортання стає напівпрозорою, кнопки трохи менші;
//   - кадри анімацій кнопок — для відео (out/mock/anim_rec/fNN.png).
//   FLUTTER_ROOT=… flutter test --update-goldens tool/screens/mock_recognize_test.dart
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/features/shop/shop_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _weights = ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold', 'Black'];

Future<void> _fonts() async {
  for (final family in ['Inter', 'Merriweather']) {
    final l = FontLoader(family);
    for (final w in _weights) {
      final f = File('assets/fonts/$family-$w.ttf');
      if (f.existsSync()) l.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await l.load();
  }
  final icons = File('${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
}

const _plate = Color(0xFFFFFBF0);
const _ink = AppTheme.darkGreen;

double _ease(double x) => x <= 0 ? 0 : (x >= 1 ? 1 : 0.5 - 0.5 * math.cos(math.pi * x));

/// Стан кнопок у момент часу [s] (секунди) для відео; для статичних кадрів — задано вручну.
class ButtonsState {
  const ButtonsState({
    this.aperture = 1,
    this.glint,
    this.basketDy = 0,
    this.handle = 0,
    this.mushrooms = 0,
    this.dropY,
    this.tagSwing = 0,
    this.arrowDy = 0,
    this.progress,
    this.done = false,
    this.packDy = 0,
  });

  final double aperture; // 1 — відкрита діафрагма, 0 — закрита
  final double? glint; // 0..1 — відблиск біжить по лінзі
  final double basketDy, handle; // підскок кошика, гойдання ручки (радіани)
  final int mushrooms; // скільки фільтрів — стільки грибів у кошику
  final double? dropY; // гриб падає в кошик: 0 — угорі, 1 — у кошику
  final double tagSwing;
  final double arrowDy; // стрілка над рюкзаком
  final double? progress; // наповнення рюкзака
  final bool done;
  final double packDy;

  static ButtonsState at(double s) {
    double win(double a, double b) => ((s - a) / (b - a)).clamp(0.0, 1.0);
    // око: «кліп» 0.6–1.0 с, відблиск 1.0–1.7 с, дотик 5.2 с — затвор
    var ap = 1.0;
    if (s >= 0.6 && s < 1.0) ap = 1 - 0.85 * math.sin(math.pi * win(0.6, 1.0));
    if (s >= 5.2 && s < 5.9) ap = s < 5.45 ? 1 - _ease(win(5.2, 5.45)) : (s < 5.6 ? 0 : _ease(win(5.6, 5.9)));
    final glint = s >= 1.0 && s < 1.7 ? win(1.0, 1.7) : null;
    // кошик: дотик 2.0 с — підскок і гойдання ручки; 2.3 с — гриб падає; бирка гойдається
    final bt = s - 2.0;
    final basketDy = bt > 0 && bt < 0.4 ? -6 * math.sin(math.pi * bt / 0.4) : 0.0;
    final handle = bt > 0 ? 0.35 * math.exp(-3 * bt) * math.sin(14 * bt) : 0.0;
    final dropY = s >= 2.3 && s < 2.65 ? _ease(win(2.3, 2.65)) : null;
    final mushrooms = s >= 2.65 ? 1 : 0;
    final tt = s - 2.65;
    final tagSwing = tt > 0 ? 0.5 * math.exp(-3 * tt) * math.sin(12 * tt) : 0.0;
    // рюкзак: стрілка підстрибує раз (0–0.8 с), завантаження 3.0–4.8 с, готово — підскок
    final arrowDy = s < 0.8 ? -4 * math.sin(math.pi * 2 * s / 0.8).abs() : 0.0;
    final progress = s >= 3.0 && s < 4.8 ? win(3.0, 4.8) : null;
    final done = s >= 4.8;
    final dt = s - 4.8;
    final packDy = dt > 0 && dt < 0.35 ? -5 * math.sin(math.pi * dt / 0.35) : 0.0;
    return ButtonsState(
        aperture: ap, glint: glint, basketDy: basketDy, handle: handle, mushrooms: mushrooms, dropY: dropY, tagSwing: tagSwing,
        arrowDy: arrowDy, progress: progress, done: done, packDy: packDy);
  }
}

// ─── «Лісове око»: лінза в дерев'яній оправі з діафрагмою ─────────────────────

class EyePainter extends CustomPainter {
  EyePainter(this.aperture, this.glint);

  final double aperture;
  final double? glint;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    // чітка тінь
    canvas.drawCircle(c + const Offset(0, 2.5), r, Paint()..color = const Color(0x40000000));
    // оправа — дерево
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFD9A867), Color(0xFF8A5527)])
              .createShader(Rect.fromCircle(center: c, radius: r)));
    canvas.drawCircle(c, r * 0.86, Paint()..color = const Color(0xFF5A3417));
    // лінза
    final lr = r * 0.78;
    final lens = Rect.fromCircle(center: c, radius: lr);
    canvas.drawCircle(
        c,
        lr,
        Paint()
          ..shader = const RadialGradient(center: Alignment(-0.3, -0.4), colors: [Color(0xFF3E7D62), Color(0xFF123526), Color(0xFF07160F)], stops: [0, 0.6, 1])
              .createShader(lens));
    // діафрагма: 6 пелюсток навколо шестикутного отвору
    final open = lr * (0.18 + 0.52 * aperture);
    canvas.save();
    canvas.clipPath(Path()..addOval(lens));
    final blade = Paint()..color = const Color(0xFF2B2F2C);
    final edge = Paint()
      ..color = const Color(0xFF6E756F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;
    const n = 6;
    final rot = (1 - aperture) * 0.6;
    for (var i = 0; i < n; i++) {
      final a0 = rot + i * 2 * math.pi / n, a1 = rot + (i + 1) * 2 * math.pi / n;
      final p0 = c + Offset(math.cos(a0), math.sin(a0)) * open;
      final p1 = c + Offset(math.cos(a1), math.sin(a1)) * open;
      // пелюстка: від ребра отвору — по дотичній до краю лінзи
      final t0 = p0 + Offset(math.cos(a0 + math.pi / 2), math.sin(a0 + math.pi / 2)) * lr * 1.6;
      final path = Path()
        ..moveTo(p0.dx, p0.dy)
        ..lineTo(p1.dx, p1.dy)
        ..lineTo(c.dx + math.cos(a1) * lr * 1.4, c.dy + math.sin(a1) * lr * 1.4)
        ..lineTo(t0.dx, t0.dy)
        ..close();
      canvas.drawPath(path, blade..color = Color.lerp(const Color(0xFF262A27), const Color(0xFF3A403B), i.isEven ? 0 : 1)!);
      canvas.drawLine(p0, t0, edge);
    }
    // зіниця — відблиск лісу в отворі
    canvas.drawPath(
        Path()
          ..addPolygon([
            for (var i = 0; i < n; i++) c + Offset(math.cos(rot + i * 2 * math.pi / n), math.sin(rot + i * 2 * math.pi / n)) * open,
          ], true),
        Paint()..shader = const RadialGradient(colors: [Color(0xFF7FD3A0), Color(0xFF2E6B4C)]).createShader(Rect.fromCircle(center: c, radius: open)));
    // відблиск, що біжить по склу
    if (glint != null) {
      final x = c.dx - lr * 1.6 + glint! * lr * 3.2;
      canvas.drawPath(
          Path()
            ..moveTo(x - 4, c.dy - lr)
            ..lineTo(x + 6, c.dy - lr)
            ..lineTo(x - 4, c.dy + lr)
            ..lineTo(x - 14, c.dy + lr)
            ..close(),
          Paint()..color = const Color(0x66FFFFFF));
    }
    canvas.restore();
    // постійний блік угорі ліворуч
    canvas.drawArc(Rect.fromCircle(center: c, radius: lr * 0.78), math.pi * 1.1, math.pi * 0.35, false,
        Paint()
          ..color = const Color(0x88FFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round);
    // іскорка ШІ
    final sp = c + Offset(r * 0.72, -r * 0.72);
    final star = Path();
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4 - math.pi / 2;
      final rr = i.isEven ? 6.5 : 2.2;
      final p = sp + Offset(math.cos(a), math.sin(a)) * rr;
      i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
    }
    star.close();
    canvas.drawPath(star.shift(const Offset(0, 1)), Paint()..color = const Color(0x55000000));
    canvas.drawPath(star, Paint()..color = const Color(0xFFFFD36B));
  }

  @override
  bool shouldRepaint(EyePainter old) => old.aperture != aperture || old.glint != glint;
}

// ─── Кошик грибника ────────────────────────────────────────────────────────

class BasketPainter extends CustomPainter {
  BasketPainter({required this.handle, required this.mushrooms, this.dropY});

  final double handle;
  final int mushrooms;
  final double? dropY;

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final rimY = h * 0.50;
    // ручка (гойдається навколо кріплень)
    canvas.save();
    canvas.translate(w / 2, rimY);
    canvas.rotate(handle);
    canvas.drawArc(Rect.fromCenter(center: Offset(0, 0), width: w * 0.62, height: h * 0.72), math.pi, math.pi, false,
        Paint()
          ..color = const Color(0xFF8A5A2B)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.4
          ..strokeCap = StrokeCap.round);
    canvas.drawArc(Rect.fromCenter(center: Offset(0, 0), width: w * 0.62, height: h * 0.72), math.pi * 1.15, math.pi * 0.5, false,
        Paint()
          ..color = const Color(0xFFD7A766)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2);
    canvas.restore();
    // гриби в кошику (по одному на фільтр) і той, що падає
    void mushroom(Offset at, double k, Color cap) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: at + Offset(0, 3 * k), width: 4 * k, height: 7 * k), Radius.circular(2 * k)),
          Paint()..color = const Color(0xFFF2E6CE));
      canvas.drawPath(
          Path()
            ..moveTo(at.dx - 6 * k, at.dy)
            ..quadraticBezierTo(at.dx, at.dy - 9 * k, at.dx + 6 * k, at.dy)
            ..close(),
          Paint()..color = cap);
    }

    const caps = [Color(0xFF9B4A22), Color(0xFFC9342A), Color(0xFFB5762E), Color(0xFF7A4A28)];
    for (var i = 0; i < math.min(mushrooms, 3); i++) {
      mushroom(Offset(w * (0.34 + i * 0.16), rimY - 1), 0.95, caps[i % caps.length]);
    }
    if (dropY != null) mushroom(Offset(w * 0.5, rimY - 22 + dropY! * 21), 0.95, caps[mushrooms % caps.length]);
    // тіло кошика — плетіння
    final body = Path()
      ..moveTo(w * 0.12, rimY)
      ..lineTo(w * 0.88, rimY)
      ..lineTo(w * 0.78, h * 0.90)
      ..quadraticBezierTo(w * 0.5, h * 0.98, w * 0.22, h * 0.90)
      ..close();
    canvas.drawPath(body.shift(const Offset(0, 2)), Paint()..color = const Color(0x33000000));
    canvas.drawPath(
        body,
        Paint()
          ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFE2B677), Color(0xFFB07A3E)])
              .createShader(Rect.fromLTWH(0, rimY, w, h - rimY)));
    canvas.save();
    canvas.clipPath(body);
    final weave = Paint()
      ..color = const Color(0x667A4A1E)
      ..strokeWidth = 1.1;
    for (var y = rimY + 4; y < h; y += 4.2) {
      canvas.drawLine(Offset(0, y), Offset(w, y), weave);
    }
    for (var row = 0; row * 4.2 + rimY < h; row++) {
      final y = rimY + row * 4.2;
      for (var x = (row.isEven ? 0.0 : 3.0); x < w; x += 6) {
        canvas.drawLine(Offset(x, y), Offset(x, y + 4.2), weave);
      }
    }
    canvas.restore();
    // обідок
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(w * 0.08, rimY - 2.5, w * 0.92, rimY + 3), const Radius.circular(3)),
        Paint()..color = const Color(0xFF8A5A2B));
    canvas.drawLine(Offset(w * 0.11, rimY - 1.2), Offset(w * 0.89, rimY - 1.2), Paint()
      ..color = const Color(0xFFD7A766)
      ..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(BasketPainter old) => old.handle != handle || old.mushrooms != mushrooms || old.dropY != dropY;
}

// ─── Рюкзак у ліс ──────────────────────────────────────────────────────────

class PackPainter extends CustomPainter {
  PackPainter({this.progress, required this.done});

  final double? progress;
  final bool done;

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final body = RRect.fromRectAndCorners(Rect.fromLTRB(w * 0.20, h * 0.26, w * 0.80, h * 0.92),
        topLeft: Radius.circular(w * 0.22), topRight: Radius.circular(w * 0.22), bottomLeft: const Radius.circular(5), bottomRight: const Radius.circular(5));
    // лямки збоку
    final strap = Paint()
      ..color = const Color(0xFF3F5A30)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(w * 0.20, h * 0.42), Offset(w * 0.13, h * 0.80), strap);
    canvas.drawLine(Offset(w * 0.80, h * 0.42), Offset(w * 0.87, h * 0.80), strap);
    // петля зверху
    canvas.drawArc(Rect.fromCenter(center: Offset(w / 2, h * 0.27), width: w * 0.22, height: h * 0.18), math.pi, math.pi, false, strap);
    canvas.drawRRect(body.shift(const Offset(0, 2)), Paint()..color = const Color(0x33000000));
    canvas.drawRRect(
        body,
        Paint()
          ..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7FA05E), Color(0xFF4E6E3A)])
              .createShader(body.outerRect));
    // наповнення під час завантаження — золотистий рівень
    final fill = done ? 1.0 : (progress ?? 0);
    if (fill > 0) {
      canvas.save();
      canvas.clipRRect(body);
      final top = body.bottom - (body.height) * fill;
      canvas.drawRect(Rect.fromLTRB(body.left, top, body.right, body.bottom), Paint()..color = const Color(0x99F1C565));
      canvas.drawLine(Offset(body.left, top), Offset(body.right, top), Paint()
        ..color = const Color(0xCCFFE3A1)
        ..strokeWidth = 1.2);
      canvas.restore();
    }
    // клапан і кишеня
    final flap = Path()
      ..moveTo(body.left + 1, h * 0.40)
      ..quadraticBezierTo(w / 2, h * 0.56, body.right - 1, h * 0.40)
      ..lineTo(body.right - 1, h * 0.36)
      ..quadraticBezierTo(w / 2, h * 0.24, body.left + 1, h * 0.36)
      ..close();
    canvas.drawPath(flap, Paint()..color = const Color(0xFF3F5A30));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(w * 0.31, h * 0.62, w * 0.69, h * 0.86), const Radius.circular(4)),
        Paint()
          ..color = const Color(0x553F5A30)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3);
    // застібка
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(w / 2, h * 0.47), width: 7, height: 5), const Radius.circular(1.5)),
        Paint()..color = done ? const Color(0xFFFFD36B) : const Color(0xFFC9A55A));
  }

  @override
  bool shouldRepaint(PackPainter old) => old.progress != progress || old.done != done;
}

// ─── Кнопки ────────────────────────────────────────────────────────────────

class _Plate extends StatelessWidget {
  const _Plate({required this.size, required this.child});

  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: _plate,
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFD8B98A), width: 1.2),
          boxShadow: kCrispShadow,
        ),
        child: child,
      );
}

class _Buttons extends StatelessWidget {
  const _Buttons({required this.st, this.size = 48});

  final ButtonsState st;
  final double size;

  @override
  Widget build(BuildContext context) {
    final k = size / 48;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      // око — сама лінза, без підкладки
      SizedBox(width: size, height: size, child: CustomPaint(painter: EyePainter(st.aperture, st.glint))),
      SizedBox(width: 8 * k),
      Transform.translate(
        offset: Offset(0, st.basketDy * k),
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(clipBehavior: Clip.none, children: [
            _Plate(size: size, child: Padding(padding: EdgeInsets.all(6 * k), child: CustomPaint(painter: BasketPainter(handle: st.handle, mushrooms: st.mushrooms, dropY: st.dropY)))),
            if (st.mushrooms > 0)
              Positioned(
                right: -4 * k,
                top: -3 * k,
                child: Transform.rotate(
                  angle: st.tagSwing,
                  alignment: Alignment.topCenter,
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 5 * k, vertical: 1 * k),
                    decoration: BoxDecoration(
                      color: const Color(0xFFB07A3E),
                      borderRadius: BorderRadius.circular(4 * k),
                      border: Border.all(color: const Color(0xFF6E4520), width: 1),
                    ),
                    child: Text('${st.mushrooms}', style: TextStyle(fontSize: 11 * k, fontWeight: FontWeight.w800, color: Colors.white)),
                  ),
                ),
              ),
          ]),
        ),
      ),
      SizedBox(width: 8 * k),
      Transform.translate(
        offset: Offset(0, st.packDy * k),
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(clipBehavior: Clip.none, children: [
            _Plate(size: size, child: Padding(padding: EdgeInsets.all(6 * k), child: CustomPaint(painter: PackPainter(progress: st.progress, done: st.done)))),
            if (!st.done && st.progress == null)
              Positioned(
                left: 0,
                right: 0,
                top: (-3 + st.arrowDy) * k,
                child: Icon(Icons.arrow_downward_rounded, size: 15 * k, color: const Color(0xFFB0662A)),
              ),
            if (st.progress != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: -5 * k,
                child: Center(
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 4 * k),
                    decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(6)),
                    child: Text('${(st.progress! * 100).round()}%', style: TextStyle(fontSize: 9.5 * k, fontWeight: FontWeight.w800, color: Colors.white)),
                  ),
                ),
              ),
            if (st.done)
              Positioned(
                right: -3 * k,
                bottom: -3 * k,
                child: Container(
                  width: 17 * k,
                  height: 17 * k,
                  decoration: BoxDecoration(color: _ink, shape: BoxShape.circle, border: Border.all(color: const Color(0xFFE0A050), width: 1.5)),
                  child: Icon(Icons.check_rounded, size: 12 * k, color: Colors.white),
                ),
              ),
          ]),
        ),
      ),
    ]);
  }
}

class _Search extends StatelessWidget {
  const _Search({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: PineFrame(
          wood: 3,
          mat: 0,
          radius: 14,
          shadowDy: 3,
          child: Container(
            color: _plate,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: const Row(children: [
              Icon(Icons.search_rounded, color: _ink, size: 22),
              SizedBox(width: 6),
              Expanded(child: Text('Пошук гриба...', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: Color(0xFF6B7B6E)))),
            ]),
          ),
        ),
      );
}

/// Шапка: [t] 0 — угорі сторінки, 1 — під час гортання.
class _Header extends StatelessWidget {
  const _Header({required this.t, required this.st, this.filters = const []});

  final double t;
  final ButtonsState st;
  final List<String> filters;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final size = 48 - 8 * t;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.backgroundColor.withValues(alpha: 1 - 0.28 * t),
        border: Border(bottom: BorderSide(color: _ink.withValues(alpha: 0.10 * t))),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, top + 8 - 2 * t, 16, 10 - 4 * t),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Expanded(child: _Search(height: size)),
            const SizedBox(width: 10),
            _Buttons(st: st, size: size),
          ]),
          if (filters.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(children: [
              for (final f in filters)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
                    decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(16)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(f, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 3),
                      const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                    ]),
                  ),
                ),
              const Spacer(),
              const Text('12 видів', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
            ]),
          ],
        ]),
      ),
    );
  }
}

final _photos = [for (var i = 0; i < 6; i++) File('tool/screens/mock_recognize/p$i.jpg').readAsBytesSync()];

const _cards = [
  ('Іноцибе звичайний', 'Inocybe geophylla', false),
  ('Їжовик жовтуватий', 'Hydnum repandum', true),
  ('Їжовик рудуватий', 'Hydnum rufescens', true),
  ('Їжовик ямчастий', 'Hydnum umbilicatum', true),
  ('Альбатрел злитий', 'Albatrellus confluens', true),
  ('Альбатрел овечий', 'Albatrellus ovinus', true),
];

class _Card extends StatelessWidget {
  const _Card(this.i);

  final int i;

  @override
  Widget build(BuildContext context) {
    final (name, latin, edible) = _cards[i % _cards.length];
    final c = edible ? const Color(0xFF2E7D4F) : const Color(0xFFC62828);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Image.memory(_photos[i % 6], fit: BoxFit.cover, width: double.infinity)),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, color: _ink)),
            Text(latin, maxLines: 1, style: const TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: AppTheme.textMuted)),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
              child: Text(edible ? 'Їстівний' : 'Отруйний', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: c)),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({required this.scrolled});

  final bool scrolled;

  @override
  Widget build(BuildContext context) {
    final grid = GridView.builder(
      padding: EdgeInsets.fromLTRB(16, scrolled ? 0 : 0, 16, 24),
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 10,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.74),
      itemBuilder: (_, i) => _Card(scrolled ? i + 3 : i),
    );
    final header = scrolled
        ? const _Header(t: 1, st: ButtonsState(mushrooms: 2, progress: 0.64), filters: ['Осінь', 'Береза'])
        : const _Header(t: 0, st: ButtonsState());
    return Scaffold(
      body: scrolled
          // під шапкою пропливають картки: сітка зсунута вгору, шапка зверху напівпрозора
          ? Stack(children: [
              Positioned.fill(top: -150, child: grid),
              Positioned(left: 0, right: 0, top: 0, child: header),
            ])
          : Column(children: [header, const SizedBox(height: 4), Expanded(child: grid)]),
    );
  }
}

void main() {
  setUpAll(_fonts);

  Future<void> pump(WidgetTester tester, Widget home, Size size) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(top: 24 * 2);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: AppTheme.lightTheme, home: home));
    await tester.runAsync(() async {
      for (final b in _photos) {
        await precacheImage(MemoryImage(b), tester.element(find.byType(Scaffold).first));
      }
    });
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  for (final (name, scrolled) in [('recognize_top', false), ('recognize_scrolled', true)]) {
    testWidgets(name, (tester) async {
      await pump(tester, _Page(scrolled: scrolled), const Size(412, 892));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/mock/$name.png'));
    });
  }

  // Кадри анімацій кнопок (15 кадрів/с, 6.4 с) — для відео; кнопки збільшені вдвічі, щоб було видно.
  testWidgets('recognize_anim', (tester) async {
    for (var f = 0; f < 96; f++) {
      final s = f / 15;
      await pump(
        tester,
        Scaffold(
          backgroundColor: AppTheme.backgroundColor,
          body: Center(child: Transform.scale(scale: 2.2, child: _Buttons(st: ButtonsState.at(s)))),
        ),
        const Size(412, 180),
      );
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/mock/anim_rec/f${f.toString().padLeft(2, '0')}.png'));
    }
  });
}
