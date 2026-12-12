import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/features/catalog/catalog_motion.dart' show reduceMotion;
import 'package:flutter_client/features/catalog/catalog_offline.dart';
import 'package:flutter_client/features/recognize/ai_model.dart';
import 'package:flutter_client/features/recognize/recognize_banner.dart';
import 'package:flutter_client/features/recognize/recognize_screen.dart' show RecognitionHistorySheet;
import 'package:flutter_client/features/shop/shop_widgets.dart' show kCrispShadow;

// Кнопки шапки «Розпізнати» (PO 2026-12-12): «лісове око» — ШІ-розпізнавання, кошик грибника — категорії й
// фільтри, рюкзак — усі фото довідника на телефон. Анімації — короткі, від дотику чи зміни стану (око ще
// зрідка «кліпає»); у спокої нічого не перемальовується; «зменшити анімацію» — усе нерухоме.

const _plate = Color(0xFFFFFBF0);

double _ease(double x) => x <= 0 ? 0 : (x >= 1 ? 1 : 0.5 - 0.5 * math.cos(math.pi * x));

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


/// Кругла кремова підкладка кнопки (кошик, рюкзак) — щільна, читається над напівпрозорою шапкою.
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

/// Чи можна зараз анімувати: вкладка на екрані, не прикрита іншим екраном, без «зменшити анімацію».
bool _canAnimate(BuildContext context) =>
    !reduceMotion(context) && TickerMode.valuesOf(context).enabled && (ModalRoute.isCurrentOf(context) ?? true);

// ─── «Лісове око» ───────────────────────────────────────────────────────────

/// Як часто око «кліпає» само.
const kEyeBlinkEvery = Duration(seconds: 9);

/// ШІ-розпізнавання: лінза з діафрагмою. Зрідка «кліпає» з відблиском; дотик — затвор і панель ШІ.
/// Моделі ще немає — стрілка ↓ на лінзі; модель завантажується — кільце прогресу навколо оправи.
class ForestEyeButton extends ConsumerStatefulWidget {
  const ForestEyeButton({super.key, required this.size, required this.onTap});

  final double size;
  final VoidCallback onTap;

  @override
  ConsumerState<ForestEyeButton> createState() => _ForestEyeButtonState();
}

class _ForestEyeButtonState extends ConsumerState<ForestEyeButton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  Timer? _timer;
  bool _shutter = false; // поточна анімація — затвор після дотику (інакше — «кліп» з відблиском)

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(kEyeBlinkEvery, (_) {
      if (mounted && !_c.isAnimating && _canAnimate(context)) {
        _shutter = false;
        _c.forward(from: 0);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    if (_canAnimate(context)) {
      _shutter = true;
      _c.duration = const Duration(milliseconds: 420);
      await _c.forward(from: 0).orCancel.catchError((_) {});
      _c.duration = const Duration(milliseconds: 1100);
    }
    if (mounted) widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final ai = ref.watch(aiModelProvider);
    final missing = ai.checked && !ai.ready && !ai.downloading;
    final progress = ai.downloading ? (ai.bytesTotal == 0 ? null : ai.bytesDone / ai.bytesTotal) : -1.0;
    return Semantics(
      button: true,
      label: ai.ready ? 'ШІ-розпізнавання: сфотографувати гриб' : 'ШІ-розпізнавання: завантажити модель',
      child: GestureDetector(
        key: const ValueKey('ai-eye'),
        behavior: HitTestBehavior.opaque,
        onTap: _tap,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _c,
                  builder: (context, _) {
                    final v = _c.value;
                    double aperture;
                    double? glint;
                    if (!_c.isAnimating && v == 0 || v == 1) {
                      aperture = 1;
                    } else if (_shutter) {
                      aperture = 1 - math.sin(math.pi * v);
                    } else {
                      // «кліп» за перші 35 % часу, далі — відблиск по склу
                      aperture = v < 0.35 ? 1 - 0.85 * math.sin(math.pi * v / 0.35) : 1;
                      glint = v >= 0.35 ? (v - 0.35) / 0.65 : null;
                    }
                    return CustomPaint(painter: EyePainter(aperture, glint));
                  },
                ),
              ),
            ),
            if (progress == null || progress >= 0)
              Positioned.fill(
                child: CircularProgressIndicator(
                  key: const ValueKey('ai-eye-progress'),
                  value: progress,
                  strokeWidth: 3,
                  color: const Color(0xFFFFD36B),
                  backgroundColor: Colors.white24,
                ),
              ),
            if (missing)
              Positioned(
                right: -2,
                bottom: -2,
                child: Container(
                  key: const ValueKey('ai-eye-missing'),
                  width: widget.size * 0.38,
                  height: widget.size * 0.38,
                  decoration: BoxDecoration(color: const Color(0xFFB0662A), shape: BoxShape.circle, border: Border.all(color: _plate, width: 1.5)),
                  child: Icon(Icons.arrow_downward_rounded, size: widget.size * 0.26, color: Colors.white),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Панель ШІ з ока: банер-камера (завантаження моделі, «Зробити 3 фото», оновлення й видалення) та історія.
class RecognizeAiSheet extends StatelessWidget {
  const RecognizeAiSheet({super.key});

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('ai-sheet'),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const RecognizeBanner(),
            ListTile(
              key: const ValueKey('history-open'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: const Icon(Icons.history_rounded, color: AppTheme.darkGreen),
              title: const Text('Історія розпізнавань', style: TextStyle(fontWeight: FontWeight.w700, color: AppTheme.darkGreen)),
              subtitle: const Text('Зберігається лише на цьому телефоні'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () {
                final nav = Navigator.of(context);
                nav.pop();
                showModalBottomSheet<void>(
                  context: nav.context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  backgroundColor: AppTheme.backgroundColor,
                  builder: (_) => const RecognitionHistorySheet(),
                );
              },
            ),
          ]),
        ),
      );
}

// ─── Кошик грибника ─────────────────────────────────────────────────────────

/// Категорії й фільтри: кошик. Дотик — підскок, ручка гойдається; скільки фільтрів — стільки грибів у кошику
/// й число на бирці; новий фільтр — гриб «падає» в кошик, бирка гойдається.
class BasketButton extends StatefulWidget {
  const BasketButton({super.key, required this.size, required this.count, required this.onTap});

  final double size;
  final int count;
  final VoidCallback onTap;

  @override
  State<BasketButton> createState() => _BasketButtonState();
}

class _BasketButtonState extends State<BasketButton> with TickerProviderStateMixin {
  late final AnimationController _bounce = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  late final AnimationController _drop = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void didUpdateWidget(BasketButton old) {
    super.didUpdateWidget(old);
    if (widget.count > old.count && _canAnimate(context)) _drop.forward(from: 0);
  }

  @override
  void dispose() {
    _bounce.dispose();
    _drop.dispose();
    super.dispose();
  }

  void _tap() {
    if (_canAnimate(context)) _bounce.forward(from: 0);
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.size / 48;
    return Semantics(
      button: true,
      label: widget.count == 0 ? 'Категорії й фільтри' : 'Категорії й фільтри, вибрано ${widget.count}',
      child: GestureDetector(
        key: const ValueKey('catalog-filters'),
        behavior: HitTestBehavior.opaque,
        onTap: _tap,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: Listenable.merge([_bounce, _drop]),
            builder: (context, _) {
              final bt = _bounce.isAnimating ? _bounce.value * 1.1 : 2.0; // секунди від дотику
              final dy = bt < 0.4 ? -6 * math.sin(math.pi * bt / 0.4) : 0.0;
              final handle = bt < 1.1 ? 0.35 * math.exp(-3 * bt) * math.sin(14 * bt) : 0.0;
              final dv = _drop.isAnimating ? _drop.value : 1.0;
              final falling = _drop.isAnimating && dv < 0.32;
              final shown = falling ? widget.count - 1 : widget.count;
              final tt = _drop.isAnimating ? (dv - 0.32) * 1.1 : 2.0;
              final tag = tt > 0 && tt < 1 ? 0.5 * math.exp(-3 * tt) * math.sin(12 * tt) : 0.0;
              return Transform.translate(
                offset: Offset(0, dy * k),
                child: SizedBox(
                  width: widget.size,
                  height: widget.size,
                  child: Stack(clipBehavior: Clip.none, children: [
                    _Plate(
                      size: widget.size,
                      child: Padding(
                        padding: EdgeInsets.all(6 * k),
                        child: CustomPaint(painter: BasketPainter(handle: handle, mushrooms: shown, dropY: falling ? _ease(dv / 0.32) : null)),
                      ),
                    ),
                    if (widget.count > 0)
                      Positioned(
                        right: -4 * k,
                        top: -3 * k,
                        child: Transform.rotate(
                          angle: tag,
                          alignment: Alignment.topCenter,
                          child: Container(
                            key: const ValueKey('catalog-filters-count'),
                            padding: EdgeInsets.symmetric(horizontal: 5 * k, vertical: 1 * k),
                            decoration: BoxDecoration(
                              color: const Color(0xFF8A5A2B),
                              borderRadius: BorderRadius.circular(4 * k),
                              border: Border.all(color: const Color(0xFF5A3417)),
                            ),
                            child: Text('${widget.count}', style: TextStyle(fontSize: 11 * k, fontWeight: FontWeight.w800, color: Colors.white)),
                          ),
                        ),
                      ),
                  ]),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

// ─── Рюкзак у ліс ───────────────────────────────────────────────────────────

/// Усі фото довідника на телефон: рюкзак. Фото ще не на телефоні — стрілка ↓ (підстрибує раз, коли
/// вкладку відкрили); завантаження — рюкзак наповнюється, під ним відсотки; готово — підскок і галочка.
class BackpackButton extends ConsumerStatefulWidget {
  const BackpackButton({super.key, required this.size, required this.onTap});

  final double size;
  final VoidCallback onTap;

  @override
  ConsumerState<BackpackButton> createState() => _BackpackButtonState();
}

class _BackpackButtonState extends ConsumerState<BackpackButton> with TickerProviderStateMixin {
  late final AnimationController _arrow = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));
  late final AnimationController _hop = AnimationController(vsync: this, duration: const Duration(milliseconds: 350));
  bool _arrowShown = false;

  @override
  void dispose() {
    _arrow.dispose();
    _hop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(catalogOfflineProvider);
    ref.listen(catalogOfflineProvider, (prev, next) {
      if (prev != null && !prev.complete && next.complete && _canAnimate(context)) _hop.forward(from: 0);
    });
    final done = s.complete && !s.downloading;
    final progress = s.downloading ? (s.planned == 0 ? 0.0 : s.done / s.planned) : null;
    final missing = s.checked && !done && !s.downloading;
    if (missing && !_arrowShown) {
      _arrowShown = true;
      if (_canAnimate(context)) _arrow.forward(from: 0);
    }
    final k = widget.size / 48;
    return Semantics(
      button: true,
      label: done
          ? 'Усі фото на телефоні'
          : progress != null
              ? 'Завантаження фото: ${(progress * 100).round()}%'
              : 'Завантажити всі фото для лісу без інтернету',
      child: GestureDetector(
        key: const ValueKey('catalog-offline-open'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: Listenable.merge([_arrow, _hop]),
            builder: (context, _) {
              final arrowDy = _arrow.isAnimating ? -4 * math.sin(math.pi * 2 * _arrow.value).abs() : 0.0;
              final hop = _hop.isAnimating ? -5 * math.sin(math.pi * _hop.value) : 0.0;
              return Transform.translate(
                offset: Offset(0, hop * k),
                child: SizedBox(
                  width: widget.size,
                  height: widget.size,
                  child: Stack(clipBehavior: Clip.none, children: [
                    _Plate(
                      size: widget.size,
                      child: Padding(padding: EdgeInsets.all(6 * k), child: CustomPaint(painter: PackPainter(progress: progress, done: done))),
                    ),
                    if (missing)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: (-3 + arrowDy) * k,
                        child: Icon(Icons.arrow_downward_rounded, key: const ValueKey('catalog-offline-missing'), size: 15 * k, color: const Color(0xFFB0662A)),
                      ),
                    if (progress != null)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: -5 * k,
                        child: Center(
                          child: Container(
                            padding: EdgeInsets.symmetric(horizontal: 4 * k),
                            decoration: BoxDecoration(color: AppTheme.darkGreen, borderRadius: BorderRadius.circular(6)),
                            child: Text('${(progress * 100).round()}%',
                                key: const ValueKey('catalog-offline-percent'),
                                style: TextStyle(fontSize: 9.5 * k, fontWeight: FontWeight.w800, color: Colors.white)),
                          ),
                        ),
                      ),
                    if (done)
                      Positioned(
                        right: -3 * k,
                        bottom: -3 * k,
                        child: Container(
                          key: const ValueKey('catalog-offline-done'),
                          width: 17 * k,
                          height: 17 * k,
                          decoration: BoxDecoration(color: AppTheme.darkGreen, shape: BoxShape.circle, border: Border.all(color: const Color(0xFFE0A050), width: 1.5)),
                          child: Icon(Icons.check_rounded, size: 12 * k, color: Colors.white),
                        ),
                      ),
                  ]),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Панель з рюкзака: «Фото без інтернету» — розмір, завантаження, прогрес; готово — «Усі фото збережено».
class CatalogOfflineSheet extends StatelessWidget {
  const CatalogOfflineSheet({super.key});

  @override
  Widget build(BuildContext context) => const SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: CatalogOfflineCard(inSheet: true),
        ),
      );
}
