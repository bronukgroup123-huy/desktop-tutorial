import 'dart:math';

import 'package:flutter/material.dart';

/// «Планшет лісника» — оформлення вкладки «Прогноз» (UI-048, PO 2026-12-22): лісова підстилка з мохом,
/// на ній паперовий аркуш на планшеті з затискачем; мох і трава заходять на краї аркуша.

/// Колір моху під аркушем — видно лише в кінці прокрутки, між шматками фону.
const kForecastBgFill = Color(0xFF353B17);

/// Папір аркуша.
const kPlanshetPaper = Color(0xFFF7EEDA);

/// Чорнило: основний текст і активні елементи (темний зелено-коричневий).
const kPlanshetInk = Color(0xFF2E3A1E);

/// Другорядний текст на папері — темніший за звичайний сірий, щоб читався на кремовому (≈5,5:1).
const kPlanshetMuted = Color(0xFF66563F);

/// Тонкі лінії й рамки на папері.
const kPlanshetLine = Color(0xFFD9C9A8);

/// Темна дошка: активна ділянка, кнопка «Уточнити ліс».
const kPlanshetBoard = Color(0xFF2E3A1E);

/// Відступ аркуша від країв екрана — між ним і краєм видно фон.
const kPlanshetMargin = 14.0;

/// Фон вкладки: лісова підстилка, лише ті шматки, які видно (PO 2026-12-22) — смуга вгорі (під
/// заголовком), унизу (під навігаційною панеллю) і вузькі смуги з боків. Середину закриває аркуш,
/// тож там лише крихітна розмита копія картини (92×170) — без різкого прямокутника, якщо аркуш
/// коротший за екран. Бічні смуги — лише 56 px картини (між аркушем і краєм екрана видно 14 dp,
/// це ≈26–48 px картини на телефоні й планшеті); нижня — у 0,6 розміру: її майже всю ховає розмита
/// навігаційна панель (PO 2026-12-23). Розпакованими шматки — ≈1,7 МБ замість ≈6,3 МБ цілої картини.
class ForecastBackdrop extends StatelessWidget {
  const ForecastBackdrop({super.key});

  // Розміри цілої картини і шматків, у пікселях картини.
  static const _w = 922.0, _h = 1706.0, _top = 240.0, _bottom = 220.0, _side = 56.0;

  static const assets = [
    'assets/forecast/bg_top.webp',
    'assets/forecast/bg_bottom.webp',
    'assets/forecast/bg_left.webp',
    'assets/forecast/bg_right.webp',
    'assets/forecast/bg_blur.webp',
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        // Як BoxFit.cover для цілої картини — шматки стають рівно на свої місця.
        final s = max(box.maxWidth / _w, box.maxHeight / _h);
        final dx = (box.maxWidth - _w * s) / 2;
        final dy = (box.maxHeight - _h * s) / 2;
        Widget piece(String asset, double x, double y, double w, double h) => Positioned(
              left: dx + x * s,
              top: dy + y * s,
              // пів пікселя внахлест — без волосяних щілин між шматками
              width: w * s + 0.5,
              height: h * s + 0.5,
              child: Image.asset(asset, fit: BoxFit.fill, gaplessPlayback: true, filterQuality: FilterQuality.medium),
            );
        return ColoredBox(
          key: const ValueKey('forecast-backdrop'),
          color: kForecastBgFill,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              piece(assets[4], 0, 0, _w, _h),
              piece(assets[2], 0, _top, _side, _h - _top - _bottom),
              piece(assets[3], _w - _side, _top, _side, _h - _top - _bottom),
              piece(assets[0], 0, 0, _w, _top),
              piece(assets[1], 0, _h - _bottom, _w, _bottom),
            ],
          ),
        );
      });
}

/// Шматки моху й трави, що заходять на аркуш з боку: [top] — від верху паперу, [length] — уздовж
/// краю, [thickness] — наскільки виростає (з них [kDecorOutside] — за краєм аркуша).
typedef _Tuft = ({double top, double length, double thickness, String asset, bool left, bool flip});

const _moss = 'assets/forecast/moss_edge.webp';
const _grass1 = 'assets/forecast/grass_1.webp';
const _grass2 = 'assets/forecast/grass_2.webp';
const _grass3 = 'assets/forecast/grass_3.webp';
const _corner = 'assets/forecast/moss_corner.webp';

/// Скільки кожна купка стоїть за краєм аркуша.
const kDecorOutside = 14.0;

/// Візерунок уздовж країв на [_period] пікселів аркуша; на довгому аркуші повторюється. Мох і трава
/// чергуються: де з одного боку мох — з іншого трава (PO 2026-12-22: «де моху немає — травичка»).
const _period = 1320.0;
const List<_Tuft> _pattern = [
  (top: 90, length: 240, thickness: 40, asset: _moss, left: true, flip: false),
  (top: 176, length: 150, thickness: 44, asset: _grass1, left: false, flip: false),
  (top: 250, length: 220, thickness: 38, asset: _moss, left: false, flip: true),
  (top: 330, length: 140, thickness: 46, asset: _grass1, left: true, flip: true),
  (top: 448, length: 160, thickness: 46, asset: _grass2, left: false, flip: false),
  (top: 480, length: 200, thickness: 36, asset: _moss, left: true, flip: true),
  (top: 620, length: 260, thickness: 40, asset: _moss, left: false, flip: false),
  (top: 690, length: 150, thickness: 38, asset: _grass2, left: true, flip: false),
  (top: 790, length: 260, thickness: 40, asset: _moss, left: true, flip: false),
  (top: 900, length: 110, thickness: 40, asset: _grass3, left: false, flip: true),
  (top: 960, length: 200, thickness: 36, asset: _moss, left: false, flip: true),
  (top: 1060, length: 130, thickness: 44, asset: _grass3, left: true, flip: false),
  (top: 1110, length: 220, thickness: 38, asset: _moss, left: true, flip: true),
  (top: 1180, length: 150, thickness: 42, asset: _grass1, left: false, flip: true),
];

/// Усі картинки оформлення — для попереднього декодування.
const kPlanshetArt = [...ForecastBackdrop.assets, _moss, _grass1, _grass2, _grass3, _corner];

/// Паперовий аркуш на планшеті: затискач угорі, мох по кутах і вздовж країв.
class PlanshetSheet extends StatelessWidget {
  const PlanshetSheet({super.key, required this.child, this.minHeight = 0});

  final Widget child;

  /// Аркуш не нижчий за це (разом із затискачем) — щоб на короткому аркуші не видно було середини фону.
  final double minHeight;

  /// Затискач виступає над папером.
  static const clipOverhang = 16.0;

  @override
  Widget build(BuildContext context) => Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            key: const ValueKey('planshet-paper'),
            width: double.infinity,
            constraints: BoxConstraints(minHeight: max(0, minHeight - clipOverhang)),
            margin: const EdgeInsets.only(top: clipOverhang),
            padding: const EdgeInsets.fromLTRB(14, 36, 14, 20),
            decoration: BoxDecoration(
              color: kPlanshetPaper,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFE6D6B4)),
              gradient: const RadialGradient(
                center: Alignment(0, -0.3),
                radius: 1.25,
                colors: [Color(0xFFFAF3E2), kPlanshetPaper, Color(0xFFEFE2C6)],
                stops: [0, 0.6, 1],
              ),
              boxShadow: const [
                BoxShadow(color: Color(0x66000000), blurRadius: 14, offset: Offset(0, 6)),
              ],
            ),
            child: child,
          ),
          // Мох і трава — поверх паперу, але не ловлять дотики.
          const Positioned.fill(top: clipOverhang, child: IgnorePointer(child: _EdgeDecor())),
          const Positioned(top: 0, left: 0, right: 0, child: Center(child: PlanshetClip())),
        ],
      );
}

class _EdgeDecor extends StatelessWidget {
  const _EdgeDecor();

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final h = box.maxHeight;
        final tufts = <Widget>[];
        for (var base = 0.0; base < h; base += _period) {
          for (final t in _pattern) {
            final top = base + t.top;
            // не нижче за аркуш (з запасом — щоб купка не звисала за нижній край)
            if (top + t.length > h - 24) continue;
            tufts.add(_tuft(t, top));
          }
        }
        return Stack(
          key: const ValueKey('planshet-decor'),
          clipBehavior: Clip.none,
          children: [
            ...tufts,
            // Купки моху звисають на верхні кути аркуша, обабіч затискача.
            Positioned(
              left: -22,
              top: -22,
              width: 74,
              height: 74,
              child: Transform.flip(flipY: true, child: Image.asset(_corner, gaplessPlayback: true)),
            ),
            Positioned(
              right: -22,
              top: -22,
              width: 74,
              height: 74,
              child: Transform.flip(flipX: true, flipY: true, child: Image.asset(_corner, gaplessPlayback: true)),
            ),
          ],
        );
      });

  Widget _tuft(_Tuft t, double top) {
    // Картинки — горизонтальні смуги, що ростуть угору; повертаємо так, щоб основа була за краєм аркуша.
    Widget img = Image.asset(t.asset, fit: BoxFit.fill, gaplessPlayback: true, filterQuality: FilterQuality.medium);
    if (t.flip) img = Transform.flip(flipX: true, child: img);
    return Positioned(
      top: top,
      left: t.left ? -kDecorOutside : null,
      right: t.left ? null : -kDecorOutside,
      width: t.thickness,
      height: t.length,
      child: RotatedBox(quarterTurns: t.left ? 1 : 3, child: img),
    );
  }
}

/// Металевий затискач планшета.
class PlanshetClip extends StatelessWidget {
  const PlanshetClip({super.key});

  @override
  Widget build(BuildContext context) =>
      const SizedBox(key: ValueKey('planshet-clip'), width: 124, height: 42, child: CustomPaint(painter: _ClipPainter()));
}

class _ClipPainter extends CustomPainter {
  const _ClipPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final body = RRect.fromRectAndRadius(Rect.fromLTWH(0, 6, size.width, size.height - 6), const Radius.circular(8));
    canvas.drawRRect(
      body.shift(const Offset(0, 3)),
      Paint()
        ..color = const Color(0x55000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFE4E6E6), Color(0xFFA9AEB0), Color(0xFF7D8386)],
          stops: [0, 0.55, 1],
        ).createShader(body.outerRect),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFF5F6568),
    );
    // Дужка-ручка зверху.
    final handle = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width * 0.18, 0, size.width * 0.64, 16),
      const Radius.circular(7),
    );
    canvas.drawRRect(
      handle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = const Color(0xFF8A9093),
    );
    canvas.drawRRect(
      handle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0xFFE9ECEC),
    );
    // Відблиск і заклепки.
    canvas.drawLine(
      Offset(8, 10),
      Offset(size.width - 8, 10),
      Paint()
        ..strokeWidth = 1.2
        ..color = const Color(0xCCFFFFFF),
    );
    for (final x in [size.width * 0.12, size.width * 0.88]) {
      final c = Offset(x, size.height * 0.62);
      canvas.drawCircle(c, 4, Paint()..color = const Color(0xFF5E6467));
      canvas.drawCircle(c.translate(-0.8, -0.8), 2, Paint()..color = const Color(0xFFD9DCDD));
    }
  }

  @override
  bool shouldRepaint(_ClipPainter old) => false;
}

/// Дерев'яна рамка мінікарти з латунними куточками (PO 2026-12-22: «ділянку — в рамку»).
class WoodFrame extends StatelessWidget {
  const WoodFrame({super.key, required this.child, this.width = 10});

  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('map-frame'),
        decoration: BoxDecoration(
          color: const Color(0xFF6E4524),
          image: const DecorationImage(
            image: AssetImage('assets/textures/oak_plank.webp'),
            fit: BoxFit.cover,
            colorFilter: ColorFilter.mode(Color(0x33000000), BlendMode.darken),
          ),
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: const Color(0xFF402814)),
          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 3))],
        ),
        padding: EdgeInsets.all(width),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(border: Border.all(color: const Color(0xFF34210F), width: 2)),
              child: child,
            ),
            // латунні куточки — поверх рамки, не ловлять дотиків
            Positioned.fill(
              left: -width,
              top: -width,
              right: -width,
              bottom: -width,
              child: const IgnorePointer(child: CustomPaint(painter: _BrassCorners())),
            ),
          ],
        ),
      );
}

class _BrassCorners extends CustomPainter {
  const _BrassCorners();

  @override
  void paint(Canvas canvas, Size size) {
    const l = 22.0, t = 7.0;
    final fill = Paint()..color = const Color(0xFFBA9448);
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFF7A5A28);
    final shine = Paint()
      ..strokeWidth = 1
      ..color = const Color(0xFFE8CE8C);
    final screw = Paint()..color = const Color(0xFF6E5428);
    for (final (cx, cy, sx, sy) in [
      (0.0, 0.0, 1.0, 1.0),
      (size.width, 0.0, -1.0, 1.0),
      (0.0, size.height, 1.0, -1.0),
      (size.width, size.height, -1.0, -1.0),
    ]) {
      final path = Path()
        ..moveTo(cx, cy)
        ..lineTo(cx + sx * l, cy)
        ..lineTo(cx + sx * l, cy + sy * t)
        ..lineTo(cx + sx * t, cy + sy * t)
        ..lineTo(cx + sx * t, cy + sy * l)
        ..lineTo(cx, cy + sy * l)
        ..close();
      canvas.drawPath(path, fill);
      canvas.drawPath(path, edge);
      canvas.drawLine(Offset(cx + sx * 2, cy + sy * 2), Offset(cx + sx * (l - 3), cy + sy * 2), shine);
      canvas.drawCircle(Offset(cx + sx * 4, cy + sy * 4), 1.8, screw);
    }
  }

  @override
  bool shouldRepaint(_BrassCorners old) => false;
}
