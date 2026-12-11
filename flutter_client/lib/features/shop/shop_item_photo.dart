import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart';
import 'package:flutter_client/features/shop/share_card_frame.dart';
import 'package:flutter_client/features/shop/shop_wall.dart';
import 'package:flutter_client/features/shop/shop_widgets.dart';

/// Тривалість одного «вдиху» фото в картці товару (PO 2026-12-11).
const kItemPhotoCycle = Duration(seconds: 6);

/// Стан анімації фото у фазі [t] (0..1 циклу): нахил рамки на цвяху, наближення й зсув фото,
/// відблиск по склу (0..1 — де він проходить; null — відблиску в цій фазі немає).
({double sway, double zoom, Offset pan, double? glint}) itemPhotoPose(double t) {
  final w = 2 * math.pi * t;
  final g = (t - 0.15) / 0.30;
  return (
    sway: -0.022 + 0.010 * math.sin(w),
    // запас наближення завжди більший за зсув — краї фото ніколи не визирають з паспарту
    zoom: 1.10 + 0.03 * math.sin(w),
    pan: Offset(3 * math.cos(w), 2 * math.sin(w)),
    glint: g > 0 && g < 1 ? g : null,
  );
}

/// Фото товару в картці: як картина в сосновій рамці з паспарту, що висить на стіні магазину.
///
/// Мінімальна «жива» анімація (6 с по колу): рамка ледь гойдається на цвяху, фото повільно
/// «дихає», раз за цикл по склу пробігає відблиск. Крутиться лише поки картка відкрита;
/// у «зменшити анімацію» — нерухома поза t = 0.
class ShopItemPhoto extends StatefulWidget {
  const ShopItemPhoto({super.key, required this.kind, required this.itemId, required this.width});

  final ShopKind kind;
  final String itemId;
  final double width;

  static const aspect = 196 / 152;

  @override
  State<ShopItemPhoto> createState() => _ShopItemPhotoState();
}

class _ShopItemPhotoState extends State<ShopItemPhoto> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: kItemPhotoCycle);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c
        ..stop()
        ..value = 0;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width;
    final h = w / ShopItemPhoto.aspect;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
    final photo = _photoAsset();
    // фото розкодовується один раз під розмір рамки (з запасом на наближення), а не 1080 px
    final inner = (w * 1.15 * dpr).ceil();
    final content = photo != null
        ? Image(
            image: ResizeImage(AssetImage(photo), width: inner, policy: ResizeImagePolicy.fit),
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
          )
        : _goods(h);
    return RepaintBoundary(
      child: SizedBox(
        width: w,
        height: h,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final p = itemPhotoPose(_c.value);
            return Transform.rotate(
              angle: p.sway,
              alignment: const Alignment(0, -1.15),
              child: _Frame(
                shadowDx: -p.sway * 60,
                child: Stack(fit: StackFit.expand, children: [
                  if (photo != null)
                    Transform.translate(offset: p.pan, child: Transform.scale(scale: p.zoom, child: content))
                  else
                    content,
                  if (p.glint != null) _Glint(p.glint!),
                ]),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Велике фото товару, якщо воно є в застосунку (фон профілю — повна картинка 1080 px).
  String? _photoAsset() => switch (widget.kind) {
        ShopKind.profileBg => profileBgAsset(widget.itemId),
        _ => null,
      };

  /// Інші товари — на кремовому паспарту, як на поличці магазину, тільки більші.
  Widget _goods(double h) {
    final card = widget.kind == ShopKind.shareCard ? shareCardFrame(widget.itemId) : null;
    final size = card != null ? h * 0.74 : h * 0.56;
    return ColoredBox(
      color: const Color(0xFFF3EAD2),
      child: Center(child: ShopGoods(kind: widget.kind, itemId: widget.itemId, size: size)),
    );
  }
}

/// Соснова рамка зі стіни магазину + кремове паспарту.
class _Frame extends StatelessWidget {
  const _Frame({required this.child, required this.shadowDx});

  final Widget child;
  final double shadowDx;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          image: const DecorationImage(
            image: ResizeImage(AssetImage(kShopWallAsset), width: 512),
            fit: BoxFit.cover,
            alignment: Alignment(0, 0.2),
          ),
          boxShadow: [BoxShadow(color: const Color(0x553E2410), blurRadius: 10, offset: Offset(shadowDx, 5))],
          border: Border.all(color: const Color(0x8C8A5A2B)),
        ),
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xFFFBF6E8),
            borderRadius: BorderRadius.circular(7),
            boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 2, offset: Offset(0, 1))],
          ),
          child: ClipRRect(borderRadius: BorderRadius.circular(5), child: child),
        ),
      );
}

/// М'яка смуга світла, що пробігає по склу зліва направо ([g] — 0..1 проходу).
class _Glint extends StatelessWidget {
  const _Glint(this.g);

  final double g;

  @override
  Widget build(BuildContext context) {
    final x = -1.6 + 3.2 * g;
    return IgnorePointer(
      child: Opacity(
        opacity: math.sin(math.pi * g) * 0.55,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(x - 0.5, -1),
              end: Alignment(x + 0.5, 1),
              colors: const [Color(0x00FFFFFF), Color(0xAAFFFBEA), Color(0x00FFFFFF)],
            ),
          ),
        ),
      ),
    );
  }
}
