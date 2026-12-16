import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Сторінка зошита грибника (PO 2026-12-16): тест і розбір — на лінованому аркуші з олівцевими
/// грибами по кутах. Аркуш — три смуги: верх і низ із малюнками (пропорції зберігаються), середина
/// з лініями розтягується на висоту екрана.
const kNotebookTop = 'assets/learn/notebook_top.webp';
const kNotebookMid = 'assets/learn/notebook_mid.webp';
const kNotebookBottom = 'assets/learn/notebook_bottom.webp';

/// Ширина картинки й висоти смуг (852 × 240 / 1320 / 286).
const _srcW = 852.0, _topH = 240.0, _bottomH = 286.0;

/// Ліве поле — за червоною лінією (x = 80 на картинці).
const _marginLine = 80.0;

/// Темне дерево під аркушем.
const kNotebookDesk = [Color(0xFF3B2314), Color(0xFF5A3418)];

/// Чорнило й олівець на аркуші.
const kPageInk = Color(0xFF3A2616);
const kPagePencil = Color(0xFF7A6248);
const kPageGreen = Color(0xFF3F6B2A);
const kPageRed = Color(0xFF9A2A1A);

/// Виділення маркером (обрана відповідь).
const kPageMarker = Color(0x40E0A030);

class NotebookPage extends StatelessWidget {
  const NotebookPage({super.key, required this.child});

  /// Вміст — уже з відступами від полів ([pagePadding]).
  final Widget child;

  /// Висоти верхньої й нижньої смуг на аркуші розміру [size]: за шириною, але разом не більше 70 % висоти
  /// (альбомна орієнтація, великий шрифт) — тоді малюнки трохи сплющено.
  static (double, double) capsFor(Size size) {
    final k = size.width / _srcW;
    var top = _topH * k, bottom = _bottomH * k;
    if (size.height.isFinite && top + bottom > size.height * 0.7) {
      final f = size.height * 0.7 / (top + bottom);
      top *= f;
      bottom *= f;
    }
    return (top, bottom);
  }

  /// Поля вмісту на аркуші розміру [size]: ліве — за червоною лінією, зверху й знизу — між малюнками кутів.
  static EdgeInsets pagePadding(Size size, {double extraTop = 0, double extraBottom = 0}) {
    final k = size.width / _srcW;
    final (top, bottom) = capsFor(size);
    return EdgeInsets.fromLTRB(_marginLine * k + 12, math.max(8, top * 0.62 + extraTop), 26 * k + 10, math.max(8, bottom * 0.8 + extraBottom));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final (top, bottom) = capsFor(c.biggest);
        return DecoratedBox(
          decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x66000000), offset: Offset(0, 3), blurRadius: 6)]),
          child: Stack(fit: StackFit.expand, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(height: top, child: Image.asset(kNotebookTop, fit: BoxFit.fill, gaplessPlayback: true)),
              Expanded(child: Image.asset(kNotebookMid, fit: BoxFit.fill, gaplessPlayback: true)),
              SizedBox(height: bottom, child: Image.asset(kNotebookBottom, fit: BoxFit.fill, gaplessPlayback: true)),
            ]),
            DefaultTextStyle.merge(style: const TextStyle(color: kPageInk), child: child),
          ]),
        );
      });
}

/// Головна кнопка під аркушем — темне дерево з кремовим написом.
final kPageWoodButton = FilledButton.styleFrom(
  backgroundColor: const Color(0xFF8A5229),
  foregroundColor: const Color(0xFFFFF1D6),
  disabledBackgroundColor: const Color(0xFF5E3A20),
  disabledForegroundColor: const Color(0x88FFF1D6),
  minimumSize: const Size(128, 48),
  side: const BorderSide(color: Color(0xFF2A160A)),
);

/// Друга кнопка — пергамент із коричневою кромкою.
final kPagePaperButton = OutlinedButton.styleFrom(
  backgroundColor: const Color(0xFFF3E2C0),
  foregroundColor: kPageInk,
  side: const BorderSide(color: Color(0xFF7A4622), width: 1.2),
  minimumSize: const Size(96, 48),
);

/// Олівцева риска між записами.
class PageRule extends StatelessWidget {
  const PageRule({super.key});

  @override
  Widget build(BuildContext context) => Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 8), color: const Color(0x557A5534));
}

/// Текст, що гортається, м'яко зникає біля малюнків угорі й унизу аркуша (а не налазить на них).
class PageFade extends StatelessWidget {
  const PageFade({super.key, required this.padding, required this.child});

  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final h = c.maxHeight;
        if (!h.isFinite || h <= padding.vertical) return child;
        double at(double y) => (y / h).clamp(0.0, 1.0);
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (r) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [Color(0x00000000), Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
            stops: [at(padding.top - 26), at(padding.top), at(h - padding.bottom), at(h - padding.bottom + 30)],
          ).createShader(r),
          child: child,
        );
      });
}
