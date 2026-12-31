import 'dart:math';

import 'package:flutter/widgets.dart';

/// [BoxDecoration] під непрозорим вмістом: малюються лише краї, а середина, якої все одно не
/// видно, — ні (PO 2026-12-31: «Прогноз» гальмує й без анімації).
///
/// Імпелер нічого не кешує між кадрами, тож розмита тінь під аркушем на весь екран рахувалась для
/// кожного пікселя в кожному кадрі гортання, хоча видно лише смужку обабіч аркуша. Тут та сама
/// тінь малюється чотирма смугами вздовж країв — на екрані ті самі пікселі.
class HollowDecoration extends Decoration {
  const HollowDecoration(this.decoration, {required this.edge, this.fill});

  final BoxDecoration decoration;

  /// Поверх — цілком, без вирізу (папір над своєю тінню).
  final BoxDecoration? fill;

  /// Скільки від краю всередину ще малюємо: щонайменше заокруглення кутів того, що лежить зверху.
  final double edge;

  @override
  EdgeInsetsGeometry get padding => (fill ?? decoration).padding;

  @override
  bool get isComplex => true;

  @override
  Path getClipPath(Rect rect, TextDirection textDirection) => decoration.getClipPath(rect, textDirection);

  @override
  bool hitTest(Size size, Offset position, {TextDirection? textDirection}) =>
      decoration.hitTest(size, position, textDirection: textDirection);

  /// Чотири смуги, що разом укривають усе, крім схованої середини [rect]; без перекриттів.
  @visibleForTesting
  static List<Rect> strips(Rect rect, double edge, double reach) {
    final outer = rect.inflate(reach);
    final hole = rect.deflate(edge);
    if (hole.width <= 0 || hole.height <= 0) return [outer];
    return [
      Rect.fromLTRB(outer.left, outer.top, outer.right, hole.top),
      Rect.fromLTRB(outer.left, hole.bottom, outer.right, outer.bottom),
      Rect.fromLTRB(outer.left, hole.top, hole.left, hole.bottom),
      Rect.fromLTRB(hole.right, hole.top, outer.right, hole.bottom),
    ];
  }

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _HollowPainter(this, onChanged);

  @override
  bool operator ==(Object other) =>
      other is HollowDecoration && other.decoration == decoration && other.edge == edge && other.fill == fill;

  @override
  int get hashCode => Object.hash(decoration, edge, fill);
}

class _HollowPainter extends BoxPainter {
  _HollowPainter(this._d, super.onChanged)
      : _inner = _d.decoration.createBoxPainter(onChanged),
        _fill = _d.fill?.createBoxPainter(onChanged);

  final HollowDecoration _d;
  final BoxPainter _inner;
  final BoxPainter? _fill;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    var reach = 1.0;
    for (final s in _d.decoration.boxShadow ?? const <BoxShadow>[]) {
      reach = max(reach, s.blurRadius * 2 + s.spreadRadius + max(s.offset.dx.abs(), s.offset.dy.abs()));
    }
    final visible = canvas.getLocalClipBounds();
    for (final strip in HollowDecoration.strips(offset & size, _d.edge, reach)) {
      if (!strip.overlaps(visible)) continue;
      canvas
        ..save()
        // без згладжування: сусідні смуги діляться рівно по пікселях, без шва
        ..clipRect(strip, doAntiAlias: false);
      _inner.paint(canvas, offset, configuration);
      canvas.restore();
    }
    _fill?.paint(canvas, offset, configuration);
  }

  @override
  void dispose() {
    _inner.dispose();
    _fill?.dispose();
    super.dispose();
  }
}
