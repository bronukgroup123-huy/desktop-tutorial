import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:flutter_client/core/app_theme.dart';

/// Спільні будівельні блоки інтерфейсу (UI-004): однакові картки, плитки й заголовки розділів на всіх
/// вкладках. Екран не малює власну «картку» чи «плитку» — бере ці.

/// Біла картка: радіус [AppTheme.radiusCard], без тіні; з [onTap] — натискається.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(14), this.color = AppTheme.surface});

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final Color color;

  @override
  Widget build(BuildContext context) => Material(
        color: color,
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      );
}

/// Фірмова іконка плитки (`assets/icons/tile/<name>.svg`) — у стилі іконок вкладок: кремове коло, дві зелені,
/// помаранчевий акцент. Для плиток, що є «обличчям» розділу (профіль, налаштування).
class BrandIcon extends StatelessWidget {
  const BrandIcon(this.name, {super.key, this.size = 44});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) =>
      SvgPicture.asset('assets/icons/tile/$name.svg', width: size, height: size, excludeFromSemantics: true);
}

/// Іконка плитки: у м'якому зеленому колі (небезпечна дія — у червоному).
class TileIcon extends StatelessWidget {
  const TileIcon(this.icon, {super.key, this.danger = false, this.size = 40});

  final IconData icon;
  final bool danger;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: danger ? AppTheme.tintDanger : AppTheme.tint,
        ),
        child: Icon(icon, size: size * 0.55, color: danger ? AppTheme.errorRed : AppTheme.darkGreen),
      );
}

/// Рядок-кнопка: іконка, назва, підпис, лічильник, стрілка — однаковий на всіх вкладках.
class AppTile extends StatelessWidget {
  const AppTile({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    this.subtitle,
    this.onTap,
    this.danger = false,
    this.trailing,
    this.badge,
  });

  final IconData? icon;

  /// Власна іконка замість [icon] (аватар, кольоровий значок).
  final Widget? leading;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool danger;

  /// Замість стрілки (перемикач, значок стану).
  final Widget? trailing;

  /// Число в кружечку (нові запити тощо).
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final paper = PaperInk.of(context);
    final ink = danger ? AppTheme.errorRed : (paper ? PaperInk.ink : AppTheme.darkGreen);
    final muted = paper ? PaperInk.muted : AppTheme.textMuted;
    return AppCard(
      color: paper ? Colors.transparent : AppTheme.surface,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
      child: Row(
        children: [
          leading ?? (icon == null ? const SizedBox.shrink() : TileIcon(icon!, danger: danger)),
          if (leading != null || icon != null) const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(fontFamily: paper ? AppTheme.serif : null, fontSize: 15, fontWeight: FontWeight.w700, color: ink)),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle!, style: TextStyle(fontSize: 13, color: muted)),
                  ),
              ],
            ),
          ),
          if (badge != null && badge! > 0)
            Container(
              margin: const EdgeInsets.only(right: 4),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(color: AppTheme.accentOrange, borderRadius: BorderRadius.circular(10)),
              child: Text('$badge', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
            ),
          trailing ?? (onTap == null ? const SizedBox.shrink() : Icon(Icons.chevron_right_rounded, color: muted)),
        ],
      ),
    );
  }
}

/// Плитки на аркуші паперу хатинки (PO 2026-12-17, «Налаштування» в майстерні): без білої картки, коричневим
/// чорнилом — як записка на стіні. Кольори — ті самі, що в `cabin_sheet.dart`.
class PaperInk extends InheritedWidget {
  const PaperInk({super.key, required super.child});

  /// Темне чорнило на пергаменті.
  static const ink = Color(0xFF3E2512);

  /// Приглушене чорнило — пояснення.
  static const muted = Color(0xFF7A5534);

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<PaperInk>() != null;

  @override
  bool updateShouldNotify(PaperInk oldWidget) => false;
}

/// Заголовок розділу всередині екрана: Merriweather 17, жирний ([AppTheme.sectionTitle]).
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing, this.padding = const EdgeInsets.fromLTRB(2, 20, 2, 8)});

  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Row(
          children: [
            Expanded(child: Text(title, style: AppTheme.sectionTitle)),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

/// Текст, у якому слова не рвуться посередині (PO 2026-12-25: «ймовірніст-ь», «Ділянк-а» на вузькому
/// екрані чи з великим шрифтом). Якщо найдовше слово ширше за місце, шрифт зменшується рівно настільки,
/// але не менше [minScale]. Власний render-об'єкт (а не LayoutBuilder) — працює й усередині
/// IntrinsicHeight (рядок ділянок).
class WholeWordsText extends StatelessWidget {
  const WholeWordsText(this.text, {super.key, this.style, this.maxLines, this.overflow, this.minScale = 0.7});

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final double minScale;

  @override
  Widget build(BuildContext context) => _WholeWords(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
        scaler: MediaQuery.textScalerOf(context),
        direction: Directionality.of(context),
        maxLines: maxLines,
        ellipsis: overflow == TextOverflow.ellipsis,
        minScale: minScale,
      );
}

class _WholeWords extends LeafRenderObjectWidget {
  const _WholeWords({
    required this.text,
    required this.style,
    required this.scaler,
    required this.direction,
    required this.maxLines,
    required this.ellipsis,
    required this.minScale,
  });

  final String text;
  final TextStyle style;
  final TextScaler scaler;
  final TextDirection direction;
  final int? maxLines;
  final bool ellipsis;
  final double minScale;

  @override
  RenderWholeWords createRenderObject(BuildContext context) => RenderWholeWords()..set(this);

  @override
  void updateRenderObject(BuildContext context, RenderWholeWords renderObject) => renderObject.set(this);
}

/// Розкладка [WholeWordsText]: міряє найдовше слово й зменшує шрифт, щоб воно вміщалося в рядок.
class RenderWholeWords extends RenderBox {
  _WholeWords? _cfg;
  final TextPainter _tp = TextPainter();

  /// Множник шрифту після останньої розкладки (1 — без зменшення).
  double scale = 1;

  void set(covariant Object cfg0) {
    final cfg = cfg0 as _WholeWords;
    final old = _cfg;
    _cfg = cfg;
    if (old == null ||
        old.text != cfg.text ||
        old.style != cfg.style ||
        old.scaler != cfg.scaler ||
        old.direction != cfg.direction ||
        old.maxLines != cfg.maxLines ||
        old.ellipsis != cfg.ellipsis ||
        old.minScale != cfg.minScale) {
      markNeedsLayout();
      markNeedsSemanticsUpdate();
    }
  }

  double _widestWord(TextStyle style) {
    final c = _cfg!;
    var widest = 0.0;
    for (final word in c.text.split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      final tp = TextPainter(text: TextSpan(text: word, style: style), textDirection: c.direction, textScaler: c.scaler, maxLines: 1)
        ..layout();
      if (tp.width > widest) widest = tp.width;
      tp.dispose();
    }
    return widest;
  }

  void _layoutFor(double maxWidth) {
    final c = _cfg!;
    final widest = maxWidth.isFinite ? _widestWord(c.style) : 0.0;
    scale = widest > maxWidth ? (maxWidth / widest * 0.98).clamp(c.minScale, 1.0) : 1.0;
    final st = scale == 1.0 || c.style.fontSize == null ? c.style : c.style.copyWith(fontSize: c.style.fontSize! * scale);
    _tp
      ..text = TextSpan(text: c.text, style: st)
      ..textDirection = c.direction
      ..textScaler = c.scaler
      ..maxLines = c.maxLines
      ..ellipsis = c.ellipsis ? '…' : null
      ..layout(maxWidth: maxWidth);
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    _layoutFor(double.infinity);
    return _tp.minIntrinsicWidth;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    _layoutFor(double.infinity);
    return _tp.maxIntrinsicWidth;
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    _layoutFor(width);
    return _tp.height;
  }

  @override
  double computeMaxIntrinsicHeight(double width) => computeMinIntrinsicHeight(width);

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    _layoutFor(constraints.maxWidth);
    return constraints.constrain(Size(_tp.width, _tp.height));
  }

  @override
  void performLayout() {
    _layoutFor(constraints.maxWidth);
    size = constraints.constrain(Size(_tp.width, _tp.height));
  }

  @override
  void paint(PaintingContext context, Offset offset) => _tp.paint(context.canvas, offset);

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..label = _cfg?.text ?? ''
      ..textDirection = _cfg?.direction;
  }

  @override
  void dispose() {
    _tp.dispose();
    super.dispose();
  }
}
