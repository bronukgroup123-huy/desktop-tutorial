import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/features/profile/profile_cabin.dart' show CabinTag;

/// Вітрина лавки (PO 2026-12-18): одна картина — балка, дощана стіна, прилавок, підлога — і на ній речі-кнопки,
/// як у профілі. Картини на стіні — фони профілю, на прилавку — поличка (шафи трофеїв), скринька зі спорами,
/// бляшанка зі значками й обертова стійка з листівками; на гаку під балкою — торбинка «Мої покупки». Дотик — річ оживає й відкриває свої товари.
const kVitrinaAsset = 'assets/shop/vitrina/bg.webp';

/// Дощана стіна з тієї ж картини — тло панелі з товарами.
const kVitrinaWallAsset = 'assets/shop/vitrina/wall.webp';

/// Ліва половина гака, вирізана з тієї ж картини, і її місце на картині.
const kHookFrontAsset = 'assets/shop/vitrina/hook_front.webp';
const kHookFront = Rect.fromLTWH(680, 192, 28, 36);

/// Розмір картини у пікселях: місця речей нижче — у цих координатах.
const kVitrinaSize = Size(830, 1896);

/// Де на картині верх прилавка: речі стоять на ньому.
const kVitrinaCounter = 1268.0;

/// Місце речі на картині (пікселі [kVitrinaSize]): лівий край, ширина, низ; висота — з пропорцій картинки.
typedef VitrinaSpot = ({double left, double width, double bottom, double aspect});

/// Що стоїть на вітрині.
enum VitrinaThing {
  // ліворуч від гака з торбинкою (x≈705), нижче балки
  paintings('assets/shop/vitrina/paintings.webp', 'Фони профілю', (left: 40, width: 556, bottom: 690, aspect: 940 / 597)),
  // торбинка петлею на гаку картини (PO 2026-12-18 — замість ліхтаря): петля по центру гака (x 705), її внутрішній
  // край лежить на дні гака (y≈217) — верх петлі на 5.5 px вище
  bag('assets/shop/vitrina/bag.webp', 'Мої покупки', (left: 635, width: 140, bottom: 211.5 + 140 * 427 / 230, aspect: 230 / 427)),
  shelf('assets/shop/vitrina/shelf.webp', 'Шафи трофеїв', (left: 40, width: 240, bottom: kVitrinaCounter, aspect: 370 / 401)),
  spores('assets/shop/vitrina/spores.webp', 'Спори', (left: 284, width: 132, bottom: kVitrinaCounter, aspect: 210 / 288)),
  pins('assets/shop/vitrina/pins.webp', 'Значки', (left: 420, width: 200, bottom: kVitrinaCounter, aspect: 310 / 287)),
  postcards('assets/shop/vitrina/postcards.webp', 'Листівки', (left: 624, width: 166, bottom: kVitrinaCounter, aspect: 260 / 550));

  const VitrinaThing(this.asset, this.tag, this.spot);
  final String asset;

  /// Коротка бирка під річчю (повна назва групи — для екранного читача й у панелі).
  final String tag;
  final VitrinaSpot spot;

  /// Річ для групи товарів; невідомий вид — без речі.
  static VitrinaThing? forKind(ShopKind kind) => switch (kind) {
        ShopKind.profileBg => paintings,
        ShopKind.trophyShelf => shelf,
        ShopKind.pickMarker => pins,
        ShopKind.shareCard => postcards,
        ShopKind.unknown => null,
      };
}

/// Перетворення координат картини в екранні: картина — «cover» від верху по центру, як у [CabinRoom].
class VitrinaFit {
  VitrinaFit(Size screen)
      : k = math.max(screen.width / kVitrinaSize.width, screen.height / kVitrinaSize.height),
        dx = (screen.width - kVitrinaSize.width * math.max(screen.width / kVitrinaSize.width, screen.height / kVitrinaSize.height)) / 2;

  final double k;
  final double dx;

  double x(double px) => dx + px * k;
  double y(double px) => px * k;
  double len(double px) => px * k;
}

/// Речі вітрини на весь екран (поверх картини; дотики — лише самі речі).
class ShopVitrina extends StatelessWidget {
  const ShopVitrina({
    super.key,
    required this.shop,
    required this.onShelf,
    required this.onSpores,
    required this.onPurchases,
    this.wallNote,
    this.counterNote,
  });

  final ShopOverview shop;
  final void Function(ShopShelf shelf) onShelf;
  final VoidCallback onSpores;

  /// Торбинка «Мої покупки».
  final VoidCallback onPurchases;

  /// Записка на стіні між картинами й прилавком (гість, порожні полиці).
  final Widget? wallNote;

  /// Табличка на передній стінці прилавка (примітка сервера).
  final Widget? counterNote;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final f = VitrinaFit(c.biggest);
        final shelves = {for (final s in shop.shelves) if (VitrinaThing.forKind(s.kind) case final t?) t: s};
        final others = [for (final s in shop.shelves) if (VitrinaThing.forKind(s.kind) == null && s.items.isNotEmpty) s];

        Widget thing(VitrinaThing t, {required String semantics, required VoidCallback onTap}) {
          final s = t.spot;
          final w = f.len(s.width);
          final h = w / s.aspect;
          // бирка може бути ширша за вузьку річ (скринька): місце ширше, річ — по центру
          final box = math.max(w, 120.0);
          return Positioned(
            left: f.x(s.left) + (w - box) / 2,
            top: f.y(s.bottom) - h,
            width: box,
            child: VitrinaObject(
              key: ValueKey('shop-scene-${t.name}'),
              thing: t,
              width: w,
              height: h,
              label: t.tag,
              semantics: semantics,
              onTap: onTap,
            ),
          );
        }

        return Stack(clipBehavior: Clip.none, children: [
          for (final MapEntry(key: t, value: s) in shelves.entries)
            thing(t, semantics: '${s.title}: ${_count(s.items.length)}', onTap: () => onShelf(s)),
          thing(VitrinaThing.spores, semantics: 'Спори: як заробити', onTap: onSpores),
          thing(VitrinaThing.bag, semantics: 'Мої покупки: вибрати куплене', onTap: onPurchases),
          // ліва половина гака (з вістрям) — поверх мотузки: петля проходить крізь гак, а не висить перед ним
          Positioned(
            left: f.x(kHookFront.left),
            top: f.y(kHookFront.top),
            width: f.len(kHookFront.width),
            height: f.len(kHookFront.height),
            child: const IgnorePointer(child: Image(image: AssetImage(kHookFrontAsset), fit: BoxFit.fill)),
          ),
          if (wallNote != null || others.isNotEmpty)
            Positioned(
              left: f.x(70),
              right: c.maxWidth - f.x(760),
              top: f.y(735),
              height: f.y(VitrinaThing.postcards.spot.bottom - VitrinaThing.postcards.spot.width / VitrinaThing.postcards.spot.aspect - 745),
              child: Align(
                alignment: Alignment.topCenter,
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (wallNote != null) wallNote!,
                    // новий вид товарів, для якого ще нема речі: бирка на стіні
                    if (others.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(spacing: 8, runSpacing: 6, alignment: WrapAlignment.center, children: [
                          for (final s in others)
                            Semantics(
                              button: true,
                              label: s.title,
                              excludeSemantics: true,
                              child: GestureDetector(
                                key: ValueKey('shop-scene-other-${s.kindWire}'),
                                onTap: () => onShelf(s),
                                child: CabinTag(label: s.title, fontSize: 12),
                              ),
                            ),
                        ]),
                      ),
                  ]),
                ),
              ),
            ),
          if (counterNote != null)
            Positioned(left: f.x(60), right: c.maxWidth - f.x(770), top: f.y(1338), child: counterNote!),
        ]);
      });
}

String _count(int n) {
  final m10 = n % 10, m100 = n % 100;
  final w = m10 == 1 && m100 != 11
      ? 'товар'
      : (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14))
          ? 'товари'
          : 'товарів';
  return '$n $w';
}

/// Час, за який річ «оживає» від дотику, і коли відкривається її панель.
const kVitrinaTapAnim = Duration(milliseconds: 600);
const kVitrinaOpenDelay = Duration(milliseconds: 240);

/// Річ на вітрині: картинка з біркою під нею; дотик — коротко оживає й відкриває товари.
/// Зі «зменшеним рухом» — відкриває одразу.
class VitrinaObject extends StatefulWidget {
  const VitrinaObject({
    super.key,
    required this.thing,
    required this.width,
    required this.height,
    required this.label,
    required this.semantics,
    required this.onTap,
  });

  final VitrinaThing thing;
  final double width;
  final double height;
  final String label;
  final String semantics;
  final VoidCallback onTap;

  @override
  State<VitrinaObject> createState() => _VitrinaObjectState();
}

class _VitrinaObjectState extends State<VitrinaObject> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: kVitrinaTapAnim);
  bool _busy = false;

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    if (_busy) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      widget.onTap();
      return;
    }
    _busy = true;
    _a.forward(from: 0);
    await Future<void>.delayed(kVitrinaOpenDelay);
    _busy = false;
    if (mounted) widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.thing;
    final h = widget.height;
    // картини й торбинка висять — гойдаються від верху; решта стоїть на прилавку — від низу
    final pivot = t == VitrinaThing.paintings || t == VitrinaThing.bag ? Alignment.topCenter : Alignment.bottomCenter;
    // дотики — лише сама річ і її бирка: порожнє місце довкола вузької речі не заступає сусідів
    return Semantics(
      button: true,
      label: widget.semantics,
      excludeSemantics: true,
      onTap: _tap,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _tap,
          child: SizedBox(
            height: h,
            width: widget.width,
            child: AnimatedBuilder(
              animation: _a,
              builder: (context, child) {
                final m = _motion(t, _a.value);
                return Transform.translate(
                  offset: Offset(0, m.dy * h),
                  child: Transform(
                    alignment: pivot,
                    transform: Matrix4.identity()
                      ..rotateZ(m.angle)
                      ..scaleByDouble(m.sx, m.sy, 1, 1),
                    child: child,
                  ),
                );
              },
              child: Image.asset(t.asset, height: h, fit: BoxFit.contain, gaplessPlayback: true),
            ),
          ),
        ),
        // бирка лежить на краю прилавка (у картин — під рамами)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _tap,
          child: Transform.translate(offset: const Offset(0, -4), child: CabinTag(label: widget.label, fontSize: 11.5)),
        ),
      ]),
    );
  }
}

/// Рух речі у фазі [t] (0..1): зсув (частка висоти), поворот, масштаб.
({double dy, double angle, double sx, double sy}) _motion(VitrinaThing thing, double t) {
  if (t <= 0 || t >= 1) return (dy: 0, angle: 0, sx: 1, sy: 1);
  final fade = 1 - t;
  final wave = math.sin(t * math.pi * 4) * fade;
  final hop = math.sin(t * math.pi);
  return switch (thing) {
    // картини гойдаються на мотузках
    VitrinaThing.paintings => (dy: 0, angle: 0.035 * wave, sx: 1, sy: 1),
    // торбинка розгойдується на гаку
    VitrinaThing.bag => (dy: 0, angle: 0.12 * wave, sx: 1, sy: 1),
    // поличка ледь підстрибує
    VitrinaThing.shelf => (dy: -0.05 * hop * fade, angle: 0.03 * wave, sx: 1, sy: 1),
    // скринька підскакує, ніби спори всередині ворушаться
    VitrinaThing.spores => (dy: -0.12 * hop * fade, angle: 0, sx: 1 - 0.05 * wave, sy: 1 + 0.07 * wave),
    // бляшанка брязкає
    VitrinaThing.pins => (dy: -0.06 * hop * fade, angle: 0.06 * wave, sx: 1, sy: 1),
    // стійка з листівками крутиться
    VitrinaThing.postcards => (dy: 0, angle: 0, sx: 1 - 0.35 * math.sin(t * math.pi * 2).abs() * fade, sy: 1),
  };
}
