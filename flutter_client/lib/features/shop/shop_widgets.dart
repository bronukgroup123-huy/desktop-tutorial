import 'dart:math' as math;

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

/// Крафтова бирка на мотузці під полицею (PO 2026-12-14 — у тон майстерні): висить за дірочку з латунним
/// вічком, на ній чорнилом шрифтом із засічками — назва ([title]) і ціна зі спорою; куплене — «Ваше»,
/// вибране — «Вибрано» зеленим, ніби проштамповане.
class PriceTag extends StatelessWidget {
  const PriceTag({super.key, required this.item, this.twine = true, this.title = false});

  final ShopItem item;

  /// Мотузочка над биркою (на полиці — так; у картці товару бирка лежить сама).
  final bool twine;

  /// Назва товару на бирці (на полиці; у картці назва вже є заголовком).
  final bool title;

  /// Довжина мотузочки — від дошки полиці до вічка.
  static const twineLength = 15.0;

  static const _kraft = [Color(0xFFEACB97), Color(0xFFD7B077), Color(0xFFCFA46A)];
  static const ink = Color(0xFF3B2210);
  static const stampGreen = Color(0xFF2F5A22);

  @override
  Widget build(BuildContext context) {
    final owned = item.owned;
    const priceStyle = TextStyle(fontFamily: AppTheme.serif, fontSize: 15, height: 1.1, fontWeight: FontWeight.w700, color: ink);
    final price = Row(
      mainAxisSize: MainAxisSize.min,
      children: owned
          ? [
              Icon(item.equipped ? Icons.check_circle_rounded : Icons.inventory_2_rounded, size: 13, color: item.equipped ? stampGreen : ink),
              const SizedBox(width: 3),
              Text(item.equipped ? 'Вибрано' : 'Ваше',
                  style: priceStyle.copyWith(fontSize: 12.5, color: item.equipped ? stampGreen : ink)),
            ]
          : [
              const SporeCoin(size: 14),
              const SizedBox(width: 4),
              Text('${item.price}', style: priceStyle),
            ],
    );
    final tag = CustomPaint(
      painter: const _KraftTagPainter(),
      child: Padding(
        padding: EdgeInsets.fromLTRB(8, _KraftTagPainter.holeZone, 8, title ? 6 : 5),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (title) ...[
            Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 11, height: 1.15, fontWeight: FontWeight.w400, color: ink),
            ),
            // тонка пунктирна лінія, як на справжній бирці
            const Padding(padding: EdgeInsets.symmetric(vertical: 3), child: SizedBox(height: 1, width: 46, child: CustomPaint(painter: _DashPainter()))),
          ],
          FittedBox(fit: BoxFit.scaleDown, child: price),
        ]),
      ),
    );
    return Transform.rotate(
      angle: -0.03,
      alignment: Alignment.topCenter,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (twine) Container(width: 1.6, height: twineLength, color: const Color(0xFF8C6A3E)),
        ConstrainedBox(constraints: BoxConstraints(minWidth: title ? 84 : 64, maxWidth: 118), child: tag),
      ]),
    );
  }
}

/// Бирка: крафтовий папір зі зрізаними верхніми кутами, дірочка з латунним вічком угорі посередині,
/// темна кромка; тінь без розмиття.
class _KraftTagPainter extends CustomPainter {
  const _KraftTagPainter();

  /// Місце під вічком зверху.
  static const holeZone = 12.0;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    const c = 8.0;
    final path = Path()
      ..moveTo(c, 0)
      ..lineTo(w - c, 0)
      ..lineTo(w, c)
      ..lineTo(w, h - 3)
      ..quadraticBezierTo(w, h, w - 3, h)
      ..lineTo(3, h)
      ..quadraticBezierTo(0, h, 0, h - 3)
      ..lineTo(0, c)
      ..close();
    canvas.drawPath(path.shift(const Offset(1, 2)), Paint()..color = const Color(0x662A1405));
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: PriceTag._kraft)
            .createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xB37A5228),
    );
    final hole = Offset(w / 2, 6);
    canvas.drawCircle(hole, 3.4, Paint()..color = const Color(0xFFC09852));
    canvas.drawCircle(hole, 3.4, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = const Color(0xFF7A5A26));
    canvas.drawCircle(hole, 1.8, Paint()..color = const Color(0xFF3A2410));
  }

  @override
  bool shouldRepaint(_KraftTagPainter oldDelegate) => false;
}

class _DashPainter extends CustomPainter {
  const _DashPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0x803B2210)
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 4) {
      canvas.drawLine(Offset(x, 0), Offset(math.min(x + 2, size.width), 0), p);
    }
  }

  @override
  bool shouldRepaint(_DashPainter oldDelegate) => false;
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
  const ShelfGoods({super.key, required this.kind, required this.itemId});

  final ShopKind kind;
  final String itemId;

  /// Висота місця для товару над дошкою.
  static const height = 92.0;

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
    final size = _size(kind, itemId);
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
