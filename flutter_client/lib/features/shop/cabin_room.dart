import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/features/profile/cabin_sheet.dart' show kSheetPaper;
import 'package:flutter_client/features/profile/profile_header.dart' show kLevelInk, kLevelPlank;
import 'package:flutter_client/features/shop/shop_wall.dart' show ShopGarland, kShopBundles;

/// Лавка грибника (PO 2026-12-17) — тло магазину. Картина власника 934×1684, дощана стіна надставлена до 934×2004
/// (≈ пропорція телефона), щоб ліхтар і дзвіночок по краях не обрізались.
const kLavkaAsset = 'assets/spores/lavka.webp';

/// Майстерня грибника (PO 2026-12-14; з 2026-12-17 — тло «Налаштувань», а не магазину).
const kWorkshopAsset = 'assets/spores/workshop.webp';

/// Де на картині кімнати висить мотузка з пучками: розмір картини, низ балки, вільна стіна між речами.
typedef CabinBeam = ({double imgW, double imgH, double bottom, double left, double right});

/// Лавка: між дзвіночком і ліхтарем.
const CabinBeam kLavkaBeam = (imgW: 934, imgH: 2004, bottom: 134, left: 175, right: 765);

/// Майстерня: між вішаком з інструментами й ліхтарем.
const CabinBeam kWorkshopBeam = (imgW: 852, imgH: 1846, bottom: 128, left: 235, right: 690);

/// Кімната хатинки (PO 2026-12-14): горище для «Спор», лавка для магазину, майстерня для «Налаштувань» — картина власника на весь
/// екран, прив'язана до екрана; угорі прозора панель з кнопкою «назад» і дерев'яною табличкою-назвою.
/// Вміст гортається під панеллю (обрізаний по ній), картина стоїть.
class CabinRoom extends StatelessWidget {
  const CabinRoom({
    super.key,
    required this.asset,
    required this.title,
    required this.child,
    this.actions = const [],
    this.backgroundKey,
    this.scenery,
    this.overlay,
    this.contentTop,
  });

  final String asset;
  final String title;
  final Widget child;
  final List<Widget> actions;
  final Key? backgroundKey;

  /// Нерухомі речі на картині (банка на балці горища): малюються поверх картини на весь екран.
  final Widget? scenery;

  /// Речі перед вмістом (мотузка з пучками під балкою майстерні): вміст гортається позаду них.
  /// Дотики приймають лише самі речі — решта проходить до вмісту.
  final Widget? overlay;

  /// Звідки починається вміст (від верху екрана), якщо не одразу під панеллю: розмір екрана → відступ.
  final double Function(Size screen)? contentTop;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF5A3518),
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          titleSpacing: 0,
          foregroundColor: kLevelInk,
          iconTheme: const IconThemeData(color: kLevelInk, shadows: [Shadow(color: Color(0xCC000000), offset: Offset(0, 1.5))]),
          title: CabinSign(title),
          actions: actions,
        ),
        body: LayoutBuilder(builder: (context, c) {
          final bar = MediaQuery.paddingOf(context).top + kToolbarHeight;
          final top = math.max(bar, contentTop?.call(c.biggest) ?? bar);
          return Stack(children: [
            Positioned.fill(
              child: Image(key: backgroundKey, image: AssetImage(asset), fit: BoxFit.cover, alignment: Alignment.topCenter),
            ),
            if (scenery != null) Positioned.fill(child: scenery!),
            Padding(
              padding: EdgeInsets.only(top: top),
              child: ClipRect(child: MediaQuery.removePadding(context: context, removeTop: true, child: child)),
            ),
            if (overlay != null) Positioned.fill(child: overlay!),
          ]);
        }),
      );
}

/// Назва екрана — дерев'яна табличка (як шкала рівня в профілі).
class CabinSign extends StatelessWidget {
  const CabinSign(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Container(
          key: const ValueKey('cabin-sign'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: kLevelPlank,
          child: Text(text, style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 17, fontWeight: FontWeight.w800, color: kLevelInk)),
        ),
      );
}

class CabinNail extends StatelessWidget {
  const CabinNail({super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: 6,
        height: 6,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(center: Alignment(-0.4, -0.4), colors: [Color(0xFFD9C3A0), Color(0xFF4A3424)]),
        ),
      );
}

/// Латунна табличка з гвинтиками — примітка сервера внизу.
class BrassPlate extends StatelessWidget {
  const BrassPlate(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        
        padding: const EdgeInsets.fromLTRB(22, 10, 22, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFE8CC85), Color(0xFFC09A4A), Color(0xFF9A7832)],
          ),
          border: Border.all(color: const Color(0xFF5E4518)),
          boxShadow: const [BoxShadow(color: Color(0x66000000), offset: Offset(0, 2))],
        ),
        child: Stack(clipBehavior: Clip.none, children: [
          SizedBox(
            width: double.infinity,
            child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, height: 1.3, color: Color(0xFF3B2A0E))),
          ),
          const Positioned(left: -15, top: 0, bottom: 0, child: Center(child: CabinNail())),
          const Positioned(right: -15, top: 0, bottom: 0, child: Center(child: CabinNail())),
        ]),
      );
}

/// Мотузка з пучками трав і грибів під балкою кімнати (PO 2026-12-14): кінці прив'язані до балки на картині,
/// тож координати — з масштабу картини (cover, по центру вгорі). Вміст гортається позаду неї.
class CabinGarland extends StatelessWidget {
  const CabinGarland({super.key, required this.beam});

  final CabinBeam beam;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth, h = c.maxHeight;
        final scale = math.max(w / beam.imgW, h / beam.imgH);
        final dx = (w - beam.imgW * scale) / 2;
        return Stack(children: [
          Positioned(
            left: dx + beam.left * scale,
            width: (beam.right - beam.left) * scale,
            top: beam.bottom * scale - 12,
            // прикраса: від дотику лише гойдається — читачеві екрана її не показуємо
            child: ExcludeSemantics(
              child: ShopGarland(key: const ValueKey('shop-garland'), height: 118, items: kShopBundles.sublist(0, 5)),
            ),
          ),
        ]);
      });
}

/// Записка на стіні кімнати: пергамент на цвяху (помилка, порожній магазин, розділ налаштувань).
class CabinWallNote extends StatelessWidget {
  const CabinWallNote({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(16, 20, 16, 12)});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
        Container(
          margin: const EdgeInsets.only(top: 4),
          padding: padding,
          decoration: const BoxDecoration(
            borderRadius: BorderRadius.all(Radius.circular(6)),
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: kSheetPaper, stops: [0, 0.55, 1]),
            boxShadow: [BoxShadow(color: Color(0x662A1405), offset: Offset(0, 3))],
          ),
          child: child,
        ),
        const Positioned(top: 8, child: CabinNail()),
      ]);
}
