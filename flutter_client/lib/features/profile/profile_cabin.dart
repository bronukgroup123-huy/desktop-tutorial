import 'package:flutter/material.dart';

import 'package:flutter_client/features/shop/shop_widgets.dart' show kCrispShadow;

/// «Хатинка грибника» (PO 2026-12-12): вкладка «Профіль» — кімната всередині лісової хатинки.
///
/// Дві згенеровані картинки власника, розрізані так, щоб підлаштуватися під будь-яку висоту вмісту:
/// * стіна з віконцем і полицею — за шафою трофеїв (верх із балкою й ліхтарем зрізаний); шафа своєї звичайної висоти, а якщо вона
///   вища за картинку — стіна подовжується смугою колод (від шва до шва, тож повтор не видно);
/// * стіл — під скринею: верх столу (стіна й задній край стільниці) підкладено ще під низ шафи — шов зі стіною
///   ховається за шафою, а з боків верх столу плавно проступає крізь колоди (прозорість запечена в картинку);
///   низ (передній край, ніжки, кошик, чоботи, піч, килимок) — як є, середина стільниці тягнеться на висоту скрині.
/// Картинки гортаються разом зі сторінкою й малюються як звичайні зображення — без анімації.

const kCabinWall = 'assets/profile/cabin_wall.webp';
const kCabinWallBand = 'assets/profile/cabin_wall_band.webp';
const kCabinTableTop = 'assets/profile/cabin_table_top.webp';
const kCabinTableMid = 'assets/profile/cabin_table_mid.webp';
const kCabinTableBottom = 'assets/profile/cabin_table_bottom.webp';

/// Колір колод — поки картинки розкодовуються, і за межами сторінки.
const kCabinColor = Color(0xFF5A2E12);

// розміри частин у пікселях картинок — для пропорцій
const _wallW = 941.0, _wallH = 1563.0;
const _tableW = 1254.0, _tableTopH = 330.0, _tableBottomH = 639.0;

/// Верх картинки стіни (балка, трави й ліхтар) зрізаний (PO 2026-12-12): шафа починається одразу під шапкою.
/// [kCabinWallCut] — скільки верху картинки сховано (частка ширини), [kCabinCabinetTop] — відступ шафи від верху;
/// [kCabinSide] — відступи шафи з боків, щоб виднілися віконце й полиця.
const kCabinWallCut = 0.26, kCabinCabinetTop = 0.025, kCabinSide = 0.085;

/// Скільки верху столу видно під шафою (частка висоти верху столу); решта — за шафою, разом зі швом.
const kCabinTableUnderCabinet = 0.12;

double _tableTop(double w) => _tableTopH * w / _tableW;

Widget _part(String asset, {double? height}) => SizedBox(
      height: height,
      width: double.infinity,
      child: Image.asset(asset, fit: BoxFit.fill, gaplessPlayback: true),
    );

/// Стіна хатинки, на якій висить [child] (шафа трофеїв).
class CabinWall extends StatelessWidget {
  const CabinWall({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        final wallH = _wallH * w / _wallW;
        final tableTop = _tableTop(w);
        return Stack(
          key: const ValueKey('profile-cabin-wall'),
          children: [
            // тло кімнати: колоди, поверх — стіна (зверху), поверх — верх столу (знизу, з прозорим
            // краєм). Шафа має свою звичайну висоту, стіл підтягується прямо під неї: зайве в картинці стіни
            // ховається під верхом столу, а якщо шафа вища за стіну — між ними колоди.
            Positioned.fill(
              child: ClipRect(
                child: Stack(children: [
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: kCabinColor,
                        image: DecorationImage(
                            image: AssetImage(kCabinWallBand), fit: BoxFit.fitWidth, repeat: ImageRepeat.repeatY, alignment: Alignment.topCenter),
                      ),
                    ),
                  ),
                  Positioned(top: -w * kCabinWallCut, left: 0, right: 0, child: _part(kCabinWall, height: wallH)),
                  Positioned(bottom: 0, left: 0, right: 0, child: _part(kCabinTableTop, height: tableTop)),
                ]),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(w * kCabinSide, w * kCabinCabinetTop, w * kCabinSide, tableTop * kCabinTableUnderCabinet),
              // шафа висить на стіні — чітка тінь на колодах (без розмиття)
              child: DecoratedBox(decoration: const BoxDecoration(boxShadow: kCrispShadow), child: child),
            ),
          ],
        );
      });
}

/// Стіл хатинки (продовжує [CabinWall], верх столу вже намальований там): [child] (скриня) лежить на стільниці,
/// під столом — кошик, чоботи, піч і килимок.
class CabinTable extends StatelessWidget {
  const CabinTable({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        final k = w / _tableW;
        final bottom = _tableBottomH * k;
        return Stack(
          key: const ValueKey('profile-cabin-table'),
          children: [
            Positioned.fill(
              child: Column(children: [
                Expanded(child: _part(kCabinTableMid)),
                _part(kCabinTableBottom, height: bottom),
              ]),
            ),
            Padding(
              // спили — на стільниці: від заднього краю до переднього
              padding: EdgeInsets.fromLTRB(w * 0.1, 4, w * 0.1, bottom - 8 * k),
              child: child,
            ),
          ],
        );
      });
}
