import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:flutter_client/core/app_theme.dart';

/// «Лісова скриня» (PO 2026-12-12) — кнопки вкладки «Профіль» замість списку плиток: дерев'яні спили з
/// намальованими речами грибника. Від дотику річ коротко оживає (торбинка підстрибує й дзенькає спорами,
/// кришка подарунка підскакує, гриб махає шапкою, карта розгортається, книга гортає сторінку, ніж відкидає
/// лезо) — і відкривається потрібний екран. У спокої нічого не малюється заново; у «зменшити анімацію» —
/// одразу перехід, без руху.

/// Що намальовано на спилі.
enum ChestItem { shop, gifts, friends, sharedPicks, learn, settings }

/// Колір підписів під спилами.
const kChestInk = Color(0xFF3B2617);

/// Скільки триває оживання від дотику.
const kChestTapAnim = Duration(milliseconds: 650);

/// Через скільки після дотику відкривається екран (річ встигає зрушити).
const kChestNavDelay = Duration(milliseconds: 260);

/// Одна кнопка скрині.
class ChestEntry {
  const ChestEntry({required this.key, required this.item, required this.label, required this.semantics, required this.onTap, this.badge, this.tag});

  final Key key;
  final ChestItem item;
  final String label;
  final String semantics;
  final VoidCallback onTap;

  /// Число на бирці (нові запити в друзі).
  final int? badge;

  /// Маленький напис під підписом («скоро»).
  final String? tag;
}

/// Сітка 3 × N дерев'яних спилів.
class ProfileChest extends StatelessWidget {
  const ProfileChest({super.key, required this.entries});

  final List<ChestEntry> entries;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        const cols = 3, gap = 8.0;
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          key: const ValueKey('profile-chest'),
          spacing: gap,
          runSpacing: 6,
          children: [for (final e in entries) SizedBox(width: w, child: ChestButton(key: e.key, entry: e))],
        );
      });
}

class ChestButton extends StatefulWidget {
  const ChestButton({super.key, required this.entry});

  final ChestEntry entry;

  @override
  State<ChestButton> createState() => _ChestButtonState();
}

class _ChestButtonState extends State<ChestButton> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: kChestTapAnim);

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    if (MediaQuery.disableAnimationsOf(context)) {
      widget.entry.onTap();
      return;
    }
    _a.forward(from: 0);
    await Future<void>.delayed(kChestNavDelay);
    if (mounted) widget.entry.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    return Semantics(
      button: true,
      label: e.semantics,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _tap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              width: 82,
              height: 82,
              child: Stack(clipBehavior: Clip.none, children: [
                Positioned.fill(
                  child: RepaintBoundary(child: CustomPaint(painter: ChestPainter(e.item, _a))),
                ),
                if ((e.badge ?? 0) > 0)
                  Positioned(
                    right: 0,
                    top: 2,
                    child: Container(
                      key: ValueKey('chest-badge-${e.item.name}'),
                      constraints: const BoxConstraints(minWidth: 22),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppTheme.errorRed,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: const Color(0xFFFFF4DF), width: 1.5),
                      ),
                      child: Text('${e.badge}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.white)),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 4),
            // підпис — на кремовій табличці: читається на будь-якому відтінку коричневого тла
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xF2FFF4DF),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: const Color(0x553B2617)),
              ),
              child: Text(e.label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, height: 1.15, fontWeight: FontWeight.w700, color: kChestInk)),
            ),
            if (e.tag != null)
              Container(
                margin: const EdgeInsets.only(top: 2),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: const Color(0xD9FFF4DF), borderRadius: BorderRadius.circular(8)),
                child: Text(e.tag!, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: kChestInk)),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Спил і річ на ньому; [t] — оживання від дотику (0 → 1).
class ChestPainter extends CustomPainter {
  ChestPainter(this.item, this.t) : super(repaint: t);

  final ChestItem item;
  final Animation<double> t;

  // спільні кольори
  static const _bark = Color(0xFF5E3B22), _barkDark = Color(0xFF3E2414);
  static const _woodLight = Color(0xFFEFD3A4), _woodDark = Color(0xFFD3A66C), _ring = Color(0xFFB7844C);
  static const _cream = Color(0xFFFFF4DF), _ink = Color(0xFF3B2617);

  @override
  void paint(Canvas canvas, Size size) {
    final v = t.value;
    // «підскок»: 0 → 1 → 0 за першу половину, далі затухаюче коливання
    final hop = v < 0.5 ? math.sin(v / 0.5 * math.pi) : 0.0;
    final wobble = math.sin(v * math.pi * 4) * (1 - v);
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 2;
    _slice(canvas, c, r);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    final k = r / 40; // малюємо в одиницях «радіус 40»
    canvas.scale(k);
    switch (item) {
      case ChestItem.shop:
        _pouch(canvas, hop, v);
      case ChestItem.gifts:
        _gift(canvas, hop, wobble);
      case ChestItem.friends:
        _friends(canvas, hop, wobble);
      case ChestItem.sharedPicks:
        _map(canvas, hop);
      case ChestItem.learn:
        _book(canvas, v);
      case ChestItem.settings:
        _knife(canvas, v);
    }
    canvas.restore();
  }

  /// Спил: кора, світла деревина з річними кільцями, тріщинка; чітка тінь (без розмиття).
  void _slice(Canvas canvas, Offset c, double r) {
    canvas.drawCircle(c + const Offset(0, 3), r, Paint()..color = const Color(0x33000000));
    canvas.drawCircle(c, r, Paint()..color = _bark);
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = _barkDark);
    final inner = r * 0.86;
    canvas.drawCircle(
      c,
      inner,
      Paint()
        ..shader = RadialGradient(colors: const [_woodLight, _woodDark], center: const Alignment(-0.2, -0.3))
            .createShader(Rect.fromCircle(center: c, radius: inner)),
    );
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = _ring.withValues(alpha: 0.45);
    for (var i = 1; i <= 4; i++) {
      final rr = inner * i / 4.6;
      canvas.drawOval(Rect.fromCenter(center: c + Offset(i * 0.6, -i * 0.4), width: rr * 2.06, height: rr * 1.94), ring);
    }
    canvas.drawLine(c + Offset(inner * 0.15, inner * 0.1), c + Offset(inner * 0.85, inner * 0.42), ring..strokeWidth = 1.1);
  }

  Paint _fill(Color color) => Paint()..color = color;
  Paint _stroke(Color color, double w) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// Магазин — торбинка зі спорами: підстрибує, монетки-спори вискакують по черзі.
  void _pouch(Canvas canvas, double hop, double v) {
    canvas.save();
    canvas.translate(-3, -hop * 6);
    final body = Path()
      ..moveTo(-8, -12)
      ..cubicTo(-22, -6, -24, 18, -10, 22)
      ..lineTo(10, 22)
      ..cubicTo(24, 18, 22, -6, 8, -12)
      ..close();
    canvas.drawPath(body, _fill(const Color(0xFF8A5A2E)));
    canvas.drawPath(
        Path()
          ..moveTo(-12, -2)
          ..cubicTo(-16, 8, -14, 16, -8, 19),
        _stroke(const Color(0xFFB07A44), 2.4));
    canvas.drawPath(body, _stroke(_barkDark, 1.2));
    // горловина й зав'язка
    // зібрана горловина — м'які складки тканини над зав'язкою
    final neck = Path()
      ..moveTo(-8, -12)
      ..quadraticBezierTo(-12, -17, -9, -20)
      ..quadraticBezierTo(-5, -17, -3, -20)
      ..quadraticBezierTo(0, -17, 3, -20)
      ..quadraticBezierTo(5, -17, 9, -20)
      ..quadraticBezierTo(12, -17, 8, -12)
      ..close();
    canvas.drawPath(neck, _fill(const Color(0xFF9C6A38)));
    canvas.drawPath(neck, _stroke(_barkDark, 1));
    canvas.drawLine(const Offset(-9, -12), const Offset(9, -12), _stroke(const Color(0xFFE6C47E), 2.2));
    canvas.drawPath(
        Path()
          ..moveTo(6, -12)
          ..quadraticBezierTo(14, -10, 13, -3),
        _stroke(const Color(0xFFE6C47E), 1.6));
    // спора на торбинці
    canvas.drawCircle(const Offset(0, 6), 5, _fill(const Color(0xFFE7B54A)));
    canvas.drawCircle(const Offset(0, 6), 5, _stroke(const Color(0xFF9A6A16), 1));
    canvas.restore();
    // монетки-спори біля торбинки (від дотику вискакують по черзі)
    for (var i = 0; i < 3; i++) {
      final start = 0.08 * i;
      final p = ((v - start) / 0.5).clamp(0.0, 1.0);
      final jump = math.sin(p * math.pi) * (9 - i * 2);
      final o = Offset(15 + i * 5.5, 20 - i * 3 - jump);
      canvas.drawCircle(o, 4.2, _fill(const Color(0xFFF2C14E)));
      canvas.drawCircle(o, 4.2, _stroke(const Color(0xFF9A6A16), 1));
      canvas.drawCircle(o + const Offset(-1.2, -1.2), 1.2, _fill(const Color(0xFFFFE9A8)));
    }
  }

  /// Подарунки — коробка з бантом: кришка підскакує й привідкривається.
  void _gift(Canvas canvas, double hop, double wobble) {
    const box = Color(0xFFB4553C), boxDark = Color(0xFF8B3B27), ribbon = Color(0xFFF1DDA6);
    final body = Rect.fromLTWH(-17, -4, 34, 26);
    canvas.drawRRect(RRect.fromRectAndRadius(body, const Radius.circular(2.5)), _fill(box));
    canvas.drawRect(Rect.fromLTWH(-17, -4, 34, 4), _fill(boxDark.withValues(alpha: 0.5)));
    canvas.drawRect(Rect.fromLTWH(-3, -4, 6, 26), _fill(ribbon));
    canvas.drawRRect(RRect.fromRectAndRadius(body, const Radius.circular(2.5)), _stroke(boxDark, 1.1));
    // кришка з бантом
    canvas.save();
    canvas.translate(0, -6 - hop * 9);
    canvas.rotate(wobble * 0.18 - hop * 0.12);
    final lid = Rect.fromLTWH(-20, -5, 40, 8);
    canvas.drawRRect(RRect.fromRectAndRadius(lid, const Radius.circular(2.5)), _fill(box));
    canvas.drawRect(Rect.fromLTWH(-3, -5, 6, 8), _fill(ribbon));
    canvas.drawRRect(RRect.fromRectAndRadius(lid, const Radius.circular(2.5)), _stroke(boxDark, 1.1));
    for (final dir in [-1.0, 1.0]) {
      final loop = Path()
        ..moveTo(0, -5)
        ..cubicTo(dir * 6, -18, dir * 16, -14, dir * 11, -6)
        ..close();
      canvas.drawPath(loop, _fill(ribbon));
      canvas.drawPath(loop, _stroke(const Color(0xFFC9A55E), 1));
    }
    canvas.drawCircle(const Offset(0, -6), 2.6, _fill(const Color(0xFFE2C27A)));
    canvas.restore();
  }

  /// Гриб: ніжка й шапка (шапку можна нахилити — «махає»).
  void _mushroom(Canvas canvas, Offset base, double h, double capW, Color cap, double tilt, double lift) {
    final stem = Path()
      ..moveTo(base.dx - capW * 0.18, base.dy)
      ..quadraticBezierTo(base.dx - capW * 0.26, base.dy - h * 0.5, base.dx - capW * 0.14, base.dy - h)
      ..lineTo(base.dx + capW * 0.14, base.dy - h)
      ..quadraticBezierTo(base.dx + capW * 0.26, base.dy - h * 0.5, base.dx + capW * 0.18, base.dy)
      ..close();
    canvas.drawPath(stem, _fill(const Color(0xFFF3E6CC)));
    canvas.drawPath(stem, _stroke(const Color(0xFF9C7A52), 1));
    // очі й усмішка — дружній гриб
    final face = base + Offset(0, -h * 0.55);
    canvas.drawCircle(face + Offset(-capW * 0.07, 0), 0.9, _fill(_ink));
    canvas.drawCircle(face + Offset(capW * 0.07, 0), 0.9, _fill(_ink));
    canvas.drawArc(Rect.fromCenter(center: face + const Offset(0, 1.6), width: capW * 0.14, height: 2.4), 0.2, math.pi - 0.4, false,
        _stroke(_ink, 0.8));
    canvas.save();
    canvas.translate(base.dx, base.dy - h - lift);
    canvas.rotate(tilt);
    final capPath = Path()
      ..moveTo(-capW / 2, 1.5)
      ..cubicTo(-capW / 2, -capW * 0.55, capW / 2, -capW * 0.55, capW / 2, 1.5)
      ..quadraticBezierTo(0, 4, -capW / 2, 1.5)
      ..close();
    canvas.drawPath(capPath, _fill(cap));
    canvas.drawPath(
        Path()
          ..moveTo(-capW * 0.3, -capW * 0.2)
          ..quadraticBezierTo(-capW * 0.1, -capW * 0.36, capW * 0.12, -capW * 0.33),
        _stroke(Colors.white.withValues(alpha: 0.35), 1.6));
    canvas.drawPath(capPath, _stroke(_barkDark, 1));
    canvas.restore();
  }

  /// Друзі — два грибочки поруч; менший від дотику підіймає й нахиляє шапку, ніби вітається.
  void _friends(Canvas canvas, double hop, double wobble) {
    canvas.drawOval(Rect.fromCenter(center: const Offset(0, 21), width: 46, height: 6), _fill(const Color(0x40553A20)));
    _mushroom(canvas, const Offset(-8, 21), 22, 30, const Color(0xFF8E4F27), 0, 0);
    _mushroom(canvas, const Offset(13, 21), 14, 20, const Color(0xFFB0713A), -hop * 0.55 + wobble * 0.15, hop * 5);
  }

  /// Точки від друзів — карта з печаткою: від дотику розгортається й згортається.
  void _map(Canvas canvas, double hop) {
    final open = 0.62 + 0.38 * hop; // частка розгорнутої карти
    const left = -20.0, top = -15.0, h = 30.0;
    final w = 40 * open;
    final sheet = Rect.fromLTWH(left, top, w, h);
    canvas.drawRect(sheet, _fill(const Color(0xFFF2E1B9)));
    canvas.save();
    canvas.clipRect(sheet);
    // річка, стежка й хрестик
    canvas.drawPath(
        Path()
          ..moveTo(left, top + 20)
          ..cubicTo(left + 10, top + 14, left + 18, top + 26, left + 40, top + 18),
        _stroke(const Color(0xFF7FA7B5), 2));
    final dash = _stroke(const Color(0xFF9A5B2E), 1.4);
    for (var i = 0; i < 6; i++) {
      final x = left + 4 + i * 5.5;
      canvas.drawLine(Offset(x, top + 9 + (i % 2) * 1.5), Offset(x + 2.6, top + 9 + ((i + 1) % 2) * 1.5), dash);
    }
    canvas.drawLine(Offset(left + 33, top + 6), Offset(left + 38, top + 11), _stroke(const Color(0xFFB2392B), 1.8));
    canvas.drawLine(Offset(left + 38, top + 6), Offset(left + 33, top + 11), _stroke(const Color(0xFFB2392B), 1.8));
    canvas.restore();
    canvas.drawRect(sheet, _stroke(const Color(0xFFA77E48), 1));
    // згорток праворуч
    final roll = RRect.fromRectAndRadius(Rect.fromLTWH(left + w - 3, top - 2, 7, h + 4), const Radius.circular(3.5));
    canvas.drawRRect(roll, _fill(const Color(0xFFE6CC98)));
    canvas.drawRRect(roll, _stroke(const Color(0xFFA77E48), 1));
    // сургучна печатка
    final seal = Offset(left + 7, top + h - 1);
    canvas.drawCircle(seal, 5.5, _fill(const Color(0xFFA8322A)));
    canvas.drawCircle(seal, 3.2, _stroke(const Color(0xFFD6655A), 1));
  }

  /// Навчання — розгорнута книга-визначник: від дотику гортає сторінку.
  void _book(Canvas canvas, double v) {
    const cover = Color(0xFF3F6A45), page = Color(0xFFFFF8E8), line = Color(0xFFBFA782);
    canvas.drawPath(
        Path()
          ..moveTo(-23, -12)
          ..lineTo(0, -9)
          ..lineTo(23, -12)
          ..lineTo(23, 16)
          ..lineTo(0, 19)
          ..lineTo(-23, 16)
          ..close(),
        _fill(cover));
    Path pagePath(double dir) => Path()
      ..moveTo(0, -11)
      ..quadraticBezierTo(dir * 10, -16, dir * 21, -13)
      ..lineTo(dir * 21, 14)
      ..quadraticBezierTo(dir * 10, 11, 0, 16)
      ..close();
    for (final dir in [-1.0, 1.0]) {
      canvas.drawPath(pagePath(dir), _fill(page));
      canvas.drawPath(pagePath(dir), _stroke(line, 0.8));
      for (var i = 0; i < 4; i++) {
        final y = -6.0 + i * 5;
        canvas.drawLine(Offset(dir * 4, y), Offset(dir * 17, y - 1), _stroke(line, 0.9));
      }
    }
    // маленький грибочок-ілюстрація на правій сторінці
    canvas.drawCircle(const Offset(12, 8), 3.2, _fill(const Color(0xFF8E4F27)));
    canvas.drawRect(const Rect.fromLTWH(11, 8, 2, 4), _fill(const Color(0xFFE9D8B4)));
    // сторінка, що гортається: справа наліво (ширина — косинус)
    if (v > 0 && v < 1) {
      final f = math.cos(v * math.pi); // 1 → −1
      final p = Path()
        ..moveTo(0, -11)
        ..quadraticBezierTo(f * 10, -16 - (1 - f.abs()) * 3, f * 21, -13)
        ..lineTo(f * 21, 14)
        ..quadraticBezierTo(f * 10, 11, 0, 16)
        ..close();
      canvas.drawPath(p, _fill(f > 0 ? const Color(0xFFF7EBD2) : page));
      canvas.drawPath(p, _stroke(line, 0.9));
    }
    canvas.drawLine(const Offset(0, -11), const Offset(0, 16), _stroke(const Color(0xFF9C8460), 1));
  }

  /// Налаштування — кишеньковий ніж грибника: від дотику лезо складається й знову відкидається.
  void _knife(Canvas canvas, double v) {
    final fold = v > 0 && v < 1 ? math.sin(v * math.pi) : 0.0;
    canvas.save();
    canvas.translate(4, 6);
    canvas.rotate(-0.55);
    // лезо (обертається навколо осі на кінці руків'я)
    const pivot = Offset(-6, 0);
    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(math.pi - fold * 2.7);
    final blade = Path()
      ..moveTo(0, -3.2)
      ..lineTo(24, -3.6)
      ..quadraticBezierTo(29, -2, 30, 2.6)
      ..lineTo(0, 3.2)
      ..close();
    canvas.drawPath(blade, _fill(const Color(0xFFD9DEE1)));
    canvas.drawLine(const Offset(2, -1.6), const Offset(23, -2), _stroke(Colors.white.withValues(alpha: 0.8), 1));
    canvas.drawPath(blade, _stroke(const Color(0xFF6E7880), 1));
    canvas.restore();
    // руків'я
    final handle = RRect.fromRectAndRadius(const Rect.fromLTWH(-8, -5, 32, 10), const Radius.circular(5));
    canvas.drawRRect(handle, _fill(const Color(0xFF8A5530)));
    canvas.drawLine(const Offset(-3, -2.2), const Offset(19, -2.2), _stroke(const Color(0xFFB27A4B), 1.3));
    canvas.drawRRect(handle, _stroke(_barkDark, 1.1));
    canvas.drawCircle(pivot, 1.8, _fill(const Color(0xFFCBB27A)));
    canvas.drawCircle(const Offset(19, 0), 1.6, _fill(const Color(0xFFCBB27A)));
    // щіточка для чищення грибів на кінці
    for (var i = 0; i < 4; i++) {
      canvas.drawLine(Offset(24, -3 + i * 2), Offset(28.5, -3.6 + i * 2.4), _stroke(_cream, 1));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ChestPainter old) => old.item != item;
}

/// Стіл грибника (PO 2026-12-12, «Хатинка грибника»): стільниця з дощок, вигляд згори, а на ній — спили скрині.
/// Малюється один раз (без анімації), з чіткою тінню на стіні.
class ChestTable extends StatelessWidget {
  const ChestTable({super.key, required this.entries});

  final List<ChestEntry> entries;

  @override
  Widget build(BuildContext context) => CustomPaint(
        key: const ValueKey('profile-table'),
        painter: const TableTopPainter(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 14, 10, 26),
          child: ProfileChest(entries: entries),
        ),
      );
}

/// Стільниця: чотири дошки вздовж, волокна й сучки (однакові щоразу — фіксоване зерно), шпари між дошками,
/// передній край — темніша планка.
class TableTopPainter extends CustomPainter {
  const TableTopPainter();

  static const _planks = [Color(0xFFD9A86C), Color(0xFFCD9A5E), Color(0xFFD6A466), Color(0xFFC99358)];

  @override
  void paint(Canvas canvas, Size size) {
    const edge = 14.0, radius = Radius.circular(10);
    final top = Rect.fromLTWH(0, 0, size.width, size.height - edge);
    // тінь столу на стіні
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, radius).shift(const Offset(0, 4)), Paint()..color = const Color(0x40000000));
    // передній край
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, size.height - edge - 6, size.width, edge + 6), radius), Paint()..color = const Color(0xFF7A4B28));
    canvas.drawLine(Offset(8, size.height - edge + 1), Offset(size.width - 8, size.height - edge + 1),
        Paint()
          ..color = const Color(0x66F2C98E)
          ..strokeWidth = 1.2);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndCorners(top, topLeft: radius, topRight: radius));
    final rnd = math.Random(21);
    final n = _planks.length;
    final h = top.height / n;
    for (var i = 0; i < n; i++) {
      final r = Rect.fromLTWH(0, i * h, size.width, h);
      canvas.drawRect(
        r,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(_planks[i], Colors.white, 0.10)!, _planks[i], Color.lerp(_planks[i], Colors.black, 0.10)!],
          ).createShader(r),
      );
      // волокна: хвилясті тонкі лінії вздовж дошки
      final grain = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8;
      for (var g = 0; g < 7; g++) {
        final y = r.top + h * (0.12 + g * 0.12) + rnd.nextDouble() * 3;
        final amp = 1 + rnd.nextDouble() * 2.5, freq = 0.012 + rnd.nextDouble() * 0.02, ph = rnd.nextDouble() * 6;
        final path = Path()..moveTo(0, y);
        for (var x = 0.0; x <= size.width; x += 8) {
          path.lineTo(x, y + math.sin(x * freq + ph) * amp);
        }
        grain.color = const Color(0xFF8A5A30).withValues(alpha: 0.10 + rnd.nextDouble() * 0.14);
        canvas.drawPath(path, grain);
      }
      // сучок
      if (rnd.nextBool()) {
        final c = Offset(size.width * (0.15 + rnd.nextDouble() * 0.7), r.top + h * (0.35 + rnd.nextDouble() * 0.3));
        for (var k = 3; k >= 1; k--) {
          canvas.drawOval(Rect.fromCenter(center: c, width: 9.0 * k, height: 4.5 * k),
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 0.9
                ..color = const Color(0xFF8A5A30).withValues(alpha: 0.25));
        }
        canvas.drawOval(Rect.fromCenter(center: c, width: 7, height: 3.5), Paint()..color = const Color(0xAA7A4B28));
      }
      // шпара між дошками
      if (i > 0) {
        canvas.drawLine(Offset(0, r.top), Offset(size.width, r.top),
            Paint()
              ..color = const Color(0xFF6E4424)
              ..strokeWidth = 1.6);
        canvas.drawLine(Offset(0, r.top + 1.6), Offset(size.width, r.top + 1.6),
            Paint()
              ..color = const Color(0x33FFFFFF)
              ..strokeWidth = 1);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(TableTopPainter old) => false;
}
