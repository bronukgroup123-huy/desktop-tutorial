import 'package:flutter/material.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/features/picks/mushroom_marker.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart';
import 'package:flutter_client/features/shop/share_card_frame.dart';

/// «Спора» — монетка магазину: золота кулька зі світлими цятками (як спори в шапці профілю).
class SporeCoin extends StatelessWidget {
  const SporeCoin({super.key, this.size = 18});

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SizedBox(
          width: size,
          height: size,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                center: Alignment(-0.35, -0.4),
                colors: [Color(0xFFFFE7A3), Color(0xFFE2A93B), Color(0xFFA86A12)],
                stops: [0, 0.55, 1],
              ),
              boxShadow: const [BoxShadow(color: Color(0x596B3F0A), offset: Offset(0, 1))],
            ),
            child: CustomPaint(painter: _SporeDots()),
          ),
        ),
      );
}

class _SporeDots extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..color = const Color(0xFFFFF6DA).withValues(alpha: 0.9);
    final r = s.width * 0.075;
    for (final o in const [Offset(0.38, 0.36), Offset(0.62, 0.45), Offset(0.45, 0.64), Offset(0.66, 0.68)]) {
      canvas.drawCircle(Offset(o.dx * s.width, o.dy * s.height), r, p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Вигляд товару, доки немає картинки (B9.6d): іконка виду на кольоровому «пакунку».
/// Колір значка точок — за назвою товару (червоний, синій, золотий, білий гриб, лисичка).
class ShopGoods extends StatelessWidget {
  const ShopGoods({super.key, required this.kind, required this.itemId, this.size = 72});

  final ShopKind kind;
  final String itemId;
  final double size;

  static const _markerColors = {
    'red': AppTheme.danger,
    'blue': Color(0xFF1565C0),
    'gold': Color(0xFFD4A017),
    'porcini': Color(0xFF7A4A21),
    'chanterelle': Color(0xFFE08A00),
  };

  (IconData, List<Color>) _look() {
    switch (kind) {
      case ShopKind.profileBg:
        final seasonal = itemId.contains('winter')
            ? const [Color(0xFF8FB3C9), Color(0xFF3E6A85)]
            : itemId.contains('autumn')
                ? const [Color(0xFFE3A04A), Color(0xFF9A4E12)]
                : itemId.contains('fireflies')
                    ? const [Color(0xFF34406B), Color(0xFF151A33)]
                    : const [Color(0xFF7BB07F), Color(0xFF2F6B3A)];
        return (Icons.landscape_rounded, seasonal);
      case ShopKind.trophyShelf:
        final stone = itemId.contains('stone');
        return (Icons.shelves, stone ? const [Color(0xFFB5B1A8), Color(0xFF6E6A62)] : const [Color(0xFFD9B27C), Color(0xFF8A5A2B)]);
      case ShopKind.pickMarker:
        final c =
            _markerColors.entries.firstWhere((e) => itemId.contains(e.key), orElse: () => const MapEntry('', AppTheme.darkGreen)).value;
        return (Icons.location_on_rounded, [Color.lerp(c, Colors.white, 0.35)!, c]);
      case ShopKind.shareCard:
        return (Icons.style_rounded, const [Color(0xFFF3E3C3), Color(0xFFC79A55)]);
      case ShopKind.unknown:
        return (Icons.redeem_rounded, const [Color(0xFF9CC4A4), AppTheme.darkGreen]);
    }
  }

  /// Картинка товару, якщо вона вже є в застосунку (фони профілю, шафи; значки — окремо вище); інакше — іконка виду.
  String? get _art => switch (kind) {
        ShopKind.profileBg => profileBgThumbAsset(itemId),
        ShopKind.trophyShelf => CabinetStyle.shopIds.contains(itemId) ? 'assets/shop/trophy_shelf/${itemId}_thumb.webp' : null,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    // значок точок — сам шпилька з прозорим тлом: стоїть на поличці без рамки
    final marker = kind == ShopKind.pickMarker ? pickMarkerAsset(itemId) : null;
    if (marker != null) {
      return SizedBox(
        width: size,
        height: size,
        child: Image.asset(
          marker.replaceFirst('.webp', '_thumb.webp'),
          cacheWidth: (size * (MediaQuery.maybeDevicePixelRatioOf(context) ?? 2)).ceil(),
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          excludeFromSemantics: true,
        ),
      );
    }
    final card = kind == ShopKind.shareCard ? shareCardFrame(itemId) : null;
    if (card != null) {
      // листівка — вертикальна: показуємо всю рамку, а не середину (там чисте поле)
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
      return Container(
        width: size * ShareCardFrame.aspect,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.08),
          image: DecorationImage(image: ResizeImage(AssetImage(card.thumb), width: (size * ShareCardFrame.aspect * dpr).ceil()), fit: BoxFit.cover),
          boxShadow: kCrispShadow,
        ),
      );
    }
    final art = _art;
    if (art != null) {
      // Розкодувати під розмір мініатюри, а не всю картинку (фон профілю — 1080×720 ≈ 3 МБ у пам'яті кожен;
      // вісім одразу при відкритті магазину давали ривки).
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
      return Container(
        width: size * 1.35,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.14),
          image: DecorationImage(image: ResizeImage(AssetImage(art), width: (size * 1.35 * dpr).ceil()), fit: BoxFit.cover),
          border: Border.all(color: Colors.white.withValues(alpha: 0.6), width: 1.5),
          boxShadow: kCrispShadow,
        ),
      );
    }
    final (icon, colors) = _look();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.2),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
        border: Border.all(color: Colors.white.withValues(alpha: 0.55), width: 1.5),
        boxShadow: kCrispShadow,
      ),
      child: Icon(icon, size: size * 0.5, color: Colors.white),
    );
  }
}

/// Латунна табличка на краю полиці (PO 2026-12-14, малюнок PO): прибита двома цвяшками, ціна ніби вирізана
/// в латуні шрифтом Old Standard; куплене — «Ваше», вибране — «Вибрано». [title] — назва товару під
/// полицею світлими літерами з темною облямівкою (на полиці; у картці назва вже є заголовком).
class PriceTag extends StatelessWidget {
  const PriceTag({super.key, required this.item, this.title = false, this.width = 108, this.titleSize = 11.5});

  final ShopItem item;
  final bool title;
  final double width;

  /// Розмір назви під табличкою.
  final double titleSize;

  static const asset = 'assets/shop/wall/price_plate.webp';
  static const aspect = 600 / 186;

  @override
  Widget build(BuildContext context) {
    final owned = item.owned;
    final h = width / aspect;
    final size = h * 0.5;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
    final text = owned ? (item.equipped ? 'Вибрано' : 'Ваше') : '${item.price}';
    final plate = SizedBox(
      width: width,
      height: h,
      child: Stack(fit: StackFit.expand, children: [
        Image(
          image: ResizeImage(const AssetImage(asset), width: (width * dpr).ceil()),
          fit: BoxFit.fill,
          filterQuality: FilterQuality.medium,
          excludeFromSemantics: true,
        ),
        // поле між цвяшками
        Padding(
          padding: EdgeInsets.symmetric(horizontal: width * 0.13),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (!owned) ...[EngravedSpore(size: size * 0.9), SizedBox(width: size * 0.22)],
              if (owned && item.equipped) ...[
                // галочка вирізана так само: світла кромка знизу, темна борозна
                Stack(children: [
                  Transform.translate(offset: Offset(0, size * 0.06), child: Icon(Icons.check_rounded, size: size, color: const Color(0xCCFFF1BF))),
                  Icon(Icons.check_rounded, size: size, color: const Color(0xFF2E1A06)),
                ]),
                SizedBox(width: size * 0.1),
              ],
              EngravedText(text, size: owned ? size * 0.82 : size, letterSpacing: owned ? 0.3 : 1.2),
            ]),
          ),
        ),
      ]),
    );
    if (!title) return plate;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      plate,
      const SizedBox(height: 5),
      Text(
        item.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(fontFamily: AppTheme.serif, fontSize: titleSize, height: 1.2, fontWeight: FontWeight.w700, color: kWallInk, shadows: kWallInkHalo),
      ),
    ]);
  }
}

/// Світлі літери на дошках майстерні з темною облямівкою — без розмиття (розмиття тексту на Impeller — щокадру).
const kWallInk = Color(0xFFF8E7C6);
const kWallInkHalo = [
  Shadow(color: Color(0xE62A1405), offset: Offset(0, 1.2)),
  Shadow(color: Color(0xB32A1405), offset: Offset(1, 0)),
  Shadow(color: Color(0xB32A1405), offset: Offset(-1, 0)),
  Shadow(color: Color(0xB32A1405), offset: Offset(0, -1)),
];

/// Текст, вирізаний у латуні: темна борозна, світла кромка знизу (світло з-під верхнього краю) і тінь
/// по верхньому краю всередині. Шари — зсунуті копії, без розмиття.
class EngravedText extends StatelessWidget {
  const EngravedText(this.text, {super.key, required this.size, this.letterSpacing = 0.5});

  final String text;
  final double size;
  final double letterSpacing;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontFamily: AppTheme.engraved, fontSize: size, height: 1.0, fontWeight: FontWeight.w700, letterSpacing: letterSpacing);
    final scaler = MediaQuery.textScalerOf(context);
    // кромки й дно — RichText (оформлення), сам напис — один Text: його й знаходять, і читають
    Widget layer(Color c, Offset o) => Transform.translate(
          offset: o,
          child: RichText(textScaler: scaler, text: TextSpan(text: text, style: style.copyWith(color: c))),
        );
    return Stack(children: [
      layer(const Color(0xCCFFF1BF), Offset(0, size * 0.06)), // світла кромка знизу
      Text(text, style: style.copyWith(color: const Color(0xFF2E1A06))), // борозна
      layer(const Color(0x8C5A3A12), Offset(0, -size * 0.03)), // тінь верхнього краю
      layer(const Color(0x66A9771E), Offset(0, size * 0.025)), // дно борозни — метал усередині
    ]);
  }
}

/// Спора-монетка, вирізана в латуні: коло-борозна і п'ять крапок, як на [SporeCoin].
class EngravedSpore extends StatelessWidget {
  const EngravedSpore({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: const _EngravedSporePainter());
}

class _EngravedSporePainter extends CustomPainter {
  const _EngravedSporePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final c = Offset(r, r);
    void ring(Offset o, Color color) => canvas.drawCircle(o, r * 0.82, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.22
      ..color = color);
    ring(c + Offset(0, r * 0.1), const Color(0xCCFFF1BF));
    ring(c, const Color(0xFF2E1A06));
    final dots = [Offset.zero, const Offset(-0.32, -0.3), const Offset(0.32, -0.3), const Offset(-0.3, 0.32), const Offset(0.3, 0.32)];
    for (final d in dots) {
      final p = c + d * r;
      canvas.drawCircle(p + Offset(0, r * 0.08), r * 0.13, Paint()..color = const Color(0xCCFFF1BF));
      canvas.drawCircle(p, r * 0.13, Paint()..color = const Color(0xFF2E1A06));
    }
  }

  @override
  bool shouldRepaint(_EngravedSporePainter oldDelegate) => false;
}

/// Рамка для фото товару. Типово — світла соснова з кремовим паспарту (довідник, картка товару);
/// [oak] — темна медово-дубова з латунною кромкою, у тон стіни майстерні (полиці магазину, PO 2026-12-14).
/// Дерево намальоване градієнтом — без картинки.
class PineFrame extends StatelessWidget {
  const PineFrame({
    super.key,
    required this.child,
    this.wood = 7,
    this.mat = 4,
    this.radius = 12,
    this.shadowDx = 0,
    this.shadowDy = 5,
    this.oak = false,
  });

  final Widget child;

  /// Ширина дерев'яної рамки і паспарту.
  final double wood, mat;
  final double radius;
  final double shadowDx, shadowDy;
  final bool oak;

  static const _pine = [Color(0xFFEBCB94), Color(0xFFD5AA6A), Color(0xFFE6C287), Color(0xFFCB9D5D)];
  static const _oakWood = [Color(0xFF9A5C2C), Color(0xFF6E3B17), Color(0xFF8E5326), Color(0xFF5E3112)];

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.all(wood),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: oak ? _oakWood : _pine,
            stops: const [0, 0.35, 0.7, 1],
          ),
          boxShadow: [
            BoxShadow(color: Color(oak ? 0x592A1405 : 0x2E3E2410), offset: Offset(shadowDx, shadowDy * 0.5)),
            BoxShadow(color: Color(oak ? 0x332A1405 : 0x1F3E2410), offset: Offset(shadowDx * 1.6, shadowDy)),
          ],
          border: Border.all(color: oak ? const Color(0xFF3A1E0B) : const Color(0x8C8A5A2B)),
        ),
        child: Container(
          padding: EdgeInsets.all(oak ? 1.5 : mat),
          decoration: BoxDecoration(
            color: oak ? const Color(0xFFC9A05A) : const Color(0xFFFBF6E8),
            borderRadius: BorderRadius.circular(radius * 0.58),
            border: const Border(bottom: BorderSide(color: Color(0x33000000))),
          ),
          child: ClipRRect(borderRadius: BorderRadius.circular(radius * 0.42), child: child),
        ),
      );
}

/// Товар на полиці магазину (PO 2026-12-11): фон профілю, поличка трофеїв і листівка — у маленькій
/// дубовій рамці (PO 2026-12-14); значок — сам по собі, без рамки; невідомий застосунку — запасна мініатюра.
class ShelfGoods extends StatelessWidget {
  const ShelfGoods({super.key, required this.kind, required this.itemId, this.scale = 1});

  final ShopKind kind;
  final String itemId;

  /// У скільки разів більший за базовий розмір: на полиці товар займає всю свою комірку (PO 2026-12-17).
  final double scale;

  /// Базова ширина найширшого товару виду — від неї рахується [scale] для комірки.
  static double baseWidth(ShopKind kind) => switch (kind) {
        ShopKind.profileBg || ShopKind.trophyShelf => 96,
        ShopKind.pickMarker => 70,
        _ => 72,
      };

  /// Масштаб, з яким товар займає частку [fill] комірки ширини [cell] (не менше базового й не більше ×1.5).
  static double scaleFor(ShopKind kind, double cell, {double fill = 0.9}) =>
      (cell * fill / baseWidth(kind)).clamp(1.0, 1.5);

  /// Найбільша висота товару над дошкою.
  static const height = 92.0;

  /// Висота ряду над дошкою для виду товарів: за найвищим товаром виду (+ трохи місця згори),
  /// тож полиця стоїть одразу під товарами, без порожнечі над ними (PO 2026-12-14).
  static double rowHeight(ShopKind kind) => switch (kind) {
        ShopKind.profileBg => 78,
        ShopKind.trophyShelf => 72,
        ShopKind.pickMarker => 74,
        ShopKind.shareCard => height,
        _ => 76,
      };

  static Size _size(ShopKind kind, String itemId) => switch (kind) {
        ShopKind.profileBg when profileBgThumbAsset(itemId) != null => const Size(96, 74),
        ShopKind.trophyShelf when CabinetStyle.shopIds.contains(itemId) => const Size(96, 68),
        ShopKind.shareCard when shareCardFrame(itemId) != null => const Size(72, height),
        ShopKind.pickMarker when pickMarkerAsset(itemId) != null => const Size(70, 70),
        _ => const Size(72, 72),
      };

  String? get _art => switch (kind) {
        ShopKind.profileBg => profileBgThumbAsset(itemId),
        ShopKind.trophyShelf => CabinetStyle.shopIds.contains(itemId) ? 'assets/shop/trophy_shelf/${itemId}_thumb.webp' : null,
        ShopKind.shareCard => shareCardFrame(itemId)?.thumb,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final size = _size(kind, itemId) * scale;
    final art = _art;
    if (art == null) {
      // значок — уже з прозорим тлом, стоїть на дошці сам; невідомий — іконка виду
      return ShopGoods(kind: kind, itemId: itemId, size: size.height);
    }
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
    return SizedBox.fromSize(
      size: size,
      child: PineFrame(
        oak: true,
        wood: 5,
        mat: 2.5,
        radius: 7,
        shadowDy: 3,
        child: Image(
          image: ResizeImage(AssetImage(art), width: (size.width * dpr).ceil()),
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}

/// Тінь без розмиття (PERF, PO 2026-12-11: 30–40 кадрів/с): дві зсунуті напівпрозорі копії форми —
/// на око м'яко, а розмиття на Impeller рахується заново в кожному кадрі.
const kCrispShadow = [
  BoxShadow(color: Color(0x2E3E2410), offset: Offset(0, 2)),
  BoxShadow(color: Color(0x1F3E2410), offset: Offset(0, 4)),
];
