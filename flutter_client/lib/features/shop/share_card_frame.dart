import 'package:flutter/widgets.dart';

/// Оформлення листівки «Поділитися» з магазину (товари `share_card`, ADR-021 §21.6.1).
///
/// Рамка — картинка 1070×1470 (малюнки PO 2026-12-11); [inset] — частки ширини/висоти, де
/// всередині рамки чисте поле для вмісту листівки.
class ShareCardFrame {
  const ShareCardFrame({required this.id, required this.inset});

  final String id;
  final EdgeInsets inset;

  /// Ширина / висота рамки.
  static const aspect = 1070 / 1470;

  String get asset => 'assets/shop/share_card/$id.webp';
  String get thumb => 'assets/shop/share_card/${id}_thumb.webp';
}

const kShareCardFrames = <String, ShareCardFrame>{
  // Лісова: мох, папороть, боровики й лисички; внизу — смужка під підпис.
  'card_forest': ShareCardFrame(id: 'card_forest', inset: EdgeInsets.fromLTRB(0.17, 0.09, 0.17, 0.15)),
  // Зимова: ялиця в інеї, горобина, опеньки під снігом.
  'card_winter': ShareCardFrame(id: 'card_winter', inset: EdgeInsets.fromLTRB(0.17, 0.11, 0.17, 0.12)),
  // Осіння: кленове й дубове листя, горобина, опеньки.
  'card_autumn': ShareCardFrame(id: 'card_autumn', inset: EdgeInsets.fromLTRB(0.19, 0.10, 0.17, 0.11)),
};

/// Назви листівок, якщо магазин ще не завантажений.
const kShareCardFallbackTitles = <String, String>{'card_forest': 'Лісова', 'card_winter': 'Зимова', 'card_autumn': 'Осіння'};

ShareCardFrame? shareCardFrame(String? id) => id == null ? null : kShareCardFrames[id];

/// Листівка в рамці: [child] — у чистому полі рамки, зменшується, якщо не вміщується.
class FramedShareCard extends StatelessWidget {
  const FramedShareCard({super.key, required this.frame, required this.width, required this.child, this.layoutWidth});

  final ShareCardFrame frame;
  final double width;
  final Widget child;

  /// Ширина, на якій верстається вміст (як у білої листівки 340 − поля 2×14).
  static const contentWidth = 312.0;

  /// Своя ширина верстки вмісту замість [contentWidth] — напр. рівно ширина поля рамки, щоб вузький вміст
  /// (листівка-запрошення) не зменшувався зайвий раз.
  final double? layoutWidth;

  @override
  Widget build(BuildContext context) {
    final height = width / ShareCardFrame.aspect;
    final i = frame.inset;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
    return SizedBox(
      key: ValueKey('share-frame-${frame.id}'),
      width: width,
      height: height,
      child: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              frame.asset,
              fit: BoxFit.fill,
              // Листівка рендериться в картинку з pixelRatio 3 — не менше за це.
              cacheWidth: (width * (dpr < 3 ? 3 : dpr)).ceil(),
              filterQuality: FilterQuality.medium,
              excludeFromSemantics: true,
            ),
          ),
          Positioned(
            left: width * i.left,
            right: width * i.right,
            top: height * i.top,
            bottom: height * i.bottom,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.center,
              // Вміст верстається на ширині звичайної листівки й пропорційно зменшується в полі рамки.
              child: SizedBox(width: layoutWidth ?? contentWidth, child: child),
            ),
          ),
        ],
      ),
    );
  }
}
