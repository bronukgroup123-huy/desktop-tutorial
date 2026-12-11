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
              boxShadow: [BoxShadow(color: const Color(0xFF6B3F0A).withValues(alpha: 0.35), blurRadius: 2, offset: const Offset(0, 1))],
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
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 6, offset: const Offset(0, 4))],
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
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 6, offset: const Offset(0, 4))],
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
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 6, offset: const Offset(0, 4))],
      ),
      child: Icon(icon, size: size * 0.5, color: Colors.white),
    );
  }
}

/// Паперовий цінник: «спора» і ціна; куплене — «Ваше».
class PriceTag extends StatelessWidget {
  const PriceTag({super.key, required this.item});

  final ShopItem item;

  @override
  Widget build(BuildContext context) {
    final owned = item.owned;
    return Transform.rotate(
      angle: -0.04,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: owned ? const Color(0xFFDCEBDD) : const Color(0xFFF6EBD3),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: const Color(0xFF8A5A2B).withValues(alpha: 0.45)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 3, offset: const Offset(0, 2))],
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: owned
                ? [
                    Icon(item.equipped ? Icons.check_circle_rounded : Icons.inventory_2_rounded, size: 13, color: AppTheme.darkGreen),
                    const SizedBox(width: 3),
                    Text(item.equipped ? 'Вибрано' : 'Ваше',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppTheme.darkGreen)),
                  ]
                : [
                    const SporeCoin(size: 13),
                    const SizedBox(width: 4),
                    Text('${item.price}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF4A2C12))),
                  ],
          ),
        ),
      ),
    );
  }
}
