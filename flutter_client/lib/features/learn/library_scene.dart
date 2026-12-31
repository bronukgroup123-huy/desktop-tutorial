import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:flutter_client/features/cat/cat_life.dart';
import 'package:flutter_client/features/cat/cat_stage.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/models/quiz.dart';
import 'package:flutter_client/features/profile/cabin_sheet.dart' show kSheetInk, kSheetInkMuted, kSheetPaper;
import 'package:flutter_client/features/shop/cabin_room.dart' show CabinNail;
import 'package:flutter_client/features/shop/shop_wall.dart' show FrameClock, FrameClockUser;

/// «Бібліотека грибника» — вкладка «Навчання» (PO 2026-12-16): картина власника, шафа з книгами-модулями.
/// Книга — модуль: номер на табличці, назва золотим тисненням. Пройдено — зелена сургучна печатка,
/// відкритий — золота закладка звисає з полиці, закритий чи ще готується — замок, перев'язаний мотузкою.
/// Табличка «Пройдено N з 7» — на карнизі шафи; у нижній полиці — записка з поясненнями.
/// Унизу килимок і підлога — під прозорою панеллю (і місце для кота).
const kLibraryBackdrop = 'assets/learn/library.webp';

/// Пропорції картини (852 × 1846).
const kLibraryAspect = 852 / 1846;

/// Лінія лап кота — у пікселях картини (місце на плетеному килимку — [kCatRooms]).
const _catGround = 1565.0;
const _w = 852.0;

/// Колір підлоги — якщо екран ширший за картину й під нею лишається місце.
const kLibraryFloor = Color(0xFF7A3A18);

/// Обкладинки по черзі модулів — від першого до сьомого.
const kLibraryBooks = ['green', 'brown', 'red', 'blue', 'gold', 'teal', 'purple'];

String libraryBookAsset(int i) => 'assets/learn/book_${kLibraryBooks[i % kLibraryBooks.length]}.webp';
const kLibraryPadlock = 'assets/learn/padlock.webp';
const kLibraryRibbon = 'assets/learn/ribbon.webp';
const kLibrarySeal = 'assets/learn/seal.webp';

/// Полиці шафи (у пікселях картини): верх відділення й лінія, на якій стоять книги.
const _shelves = [(top: 331.0, base: 559.0), (top: 595.0, base: 844.0), (top: 873.0, base: 1147.0)];

/// Нижнє низьке відділення — для записки.
const _note = Rect.fromLTRB(170, 1180, 682, 1318);

/// Межі шафи всередині (ліва й права стійки).
const _innerLeft = 153.0, _innerRight = 699.0;

/// Книга: висота в пікселях картини й пропорції обкладинки (300 × 425).
const _bookH = 208.0;
const _bookAspect = 300 / 425;

/// Карниз шафи під різьбленням — для таблички.
const _plaqueY = 314.0;

/// Ліхтар праворуч і свічка ліворуч — від них тепле світло мерехтить.
const _lanternGlow = Offset(795, 395);
const _candleGlow = Offset(36, 1010);

/// Мерехтіння світла й закладки — 15 кадрів/с на одному таймері.
final libraryClock = FrameClock(15);

/// Скільки книг на кожній полиці: сім — 3 / 2 / 2.
List<int> libraryRows(int n) {
  final count = math.min(n, 9);
  if (count <= 3) return [count];
  final rest = count - 3;
  final second = math.min(3, (rest + 1) ~/ 2);
  return [3, second, math.min(3, rest - second)];
}

/// Місця книг у пікселях картини.
List<Rect> libraryBookRects(int n) {
  final bw = _bookH * _bookAspect;
  final out = <Rect>[];
  final rows = libraryRows(n);
  for (final (r, k) in rows.indexed) {
    if (k == 0) continue;
    final shelf = _shelves[r];
    // три книги — рівні проміжки; менше — ближче до середини, як поставили б руками
    final span = _innerRight - _innerLeft;
    final gap = k == 3 ? (span - 3 * bw) / 4 : 34.0;
    final total = k * bw + (k - 1) * gap;
    var x = _innerLeft + (span - total) / 2;
    for (var i = 0; i < k; i++) {
      out.add(Rect.fromLTWH(x, shelf.base - _bookH, bw, _bookH));
      x += bw + gap;
    }
  }
  return out;
}

const _roman = ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX'];

class LibraryScene extends StatefulWidget {
  const LibraryScene({super.key, required this.overview, required this.onBook, this.onCatWake, this.cat = false});

  /// Поки не завантажено — порожня шафа.
  final QuizOverview? overview;
  final void Function(QuizModule module) onBook;

  /// Кота розбудили (третій дотик): подарунок спор; рядок — підпис над котом, коли подарунка немає.
  final Future<String?> Function(Offset at)? onCatWake;

  /// Чи тут може бути кіт (лише в акаунті — у гостя кота немає, PO 2026-12-17).
  final bool cat;

  @override
  State<LibraryScene> createState() => _LibrarySceneState();
}

class _LibrarySceneState extends State<LibraryScene> with FrameClockUser<LibraryScene> {
  @override
  FrameClock get clock => libraryClock;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final s = c.maxWidth / _w;
        Rect px(Rect r) => Rect.fromLTRB(r.left * s, r.top * s, r.right * s, r.bottom * s);
        final o = widget.overview;
        final modules = o?.modules ?? const <QuizModule>[];
        final rects = libraryBookRects(modules.length);
        final still = !clockAttached;
        return Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(child: Image.asset(kLibraryBackdrop, fit: BoxFit.fill, gaplessPlayback: true)),
          if (!still)
            Positioned.fill(
              child: IgnorePointer(child: RepaintBoundary(child: CustomPaint(painter: _GlowPainter(libraryClock, s)))),
            ),
          // закладки звисають з полиці перед книгами — під ними, тож книга їх не перекриває
          for (final (i, r) in rects.indexed)
            if (modules[i].status == QuizModuleStatus.open) _Ribbon(rect: px(r), still: still),
          for (final (i, r) in rects.indexed)
            Positioned.fromRect(
              rect: px(r),
              child: _Book(module: modules[i], index: i, onTap: () => widget.onBook(modules[i])),
            ),
          if (o != null)
            Positioned(
              left: 0,
              right: 0,
              top: _plaqueY * s - 13,
              child: Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: c.maxWidth * 0.62), child: _Plaque(overview: o))),
            ),
          if (o != null) Positioned.fromRect(rect: px(_note), child: _Note(overview: o)),
          // кіт (PROD-004), коли він у бібліотеці: улюблене місце — посередині плетеного килимка
          if (widget.cat)
            Positioned.fill(
              child: CabinCatStage(
                room: CatRoom.library,
                scale: c.maxWidth * kCatScale,
                ground: _catGround * s,
                onWake: widget.onCatWake,
              ),
            ),
        ]);
      });
}

/// Книга на полиці: обкладинка, римський номер на табличці, назва тисненням, стан.
class _Book extends StatelessWidget {
  const _Book({required this.module, required this.index, required this.onTap});

  final QuizModule module;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final m = module;
    final closed = m.status == QuizModuleStatus.locked || m.status == QuizModuleStatus.soon;
    // на відкритій золотій обкладинці тиснення темне; притемнена закрита — світле, як на решті
    final gold = kLibraryBooks[index % kLibraryBooks.length] == 'gold' && !closed;
    final foil = gold ? const Color(0xFF4A2A0C) : const Color(0xFFF6DC94);
    final foilShadow = gold ? const Color(0x55FFF3C8) : const Color(0xCC1A0E04);
    return Semantics(
      button: true,
      label: '${m.title}. ${libraryStatusLabel(m)}',
      child: GestureDetector(
        key: ValueKey('learn-module-${m.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth, h = c.maxHeight;
          // Preserve every physical screen pixel, without decoding the complete
          // 300 px source for the considerably smaller shelf slot.
          final pxWidth = math.max(1, (w * MediaQuery.devicePixelRatioOf(context)).ceil());
          Widget cover = Image.asset(libraryBookAsset(index),
              cacheWidth: pxWidth, fit: BoxFit.fill, gaplessPlayback: true);
          // закрита книга — притемнена, наче в тіні
          if (closed) {
            cover = ColorFiltered(
              colorFilter: const ColorFilter.matrix([
                0.62, 0.08, 0.02, 0, 0, //
                0.05, 0.6, 0.03, 0, 0,
                0.03, 0.05, 0.52, 0, 0,
                0, 0, 0, 1, 0,
              ]),
              child: cover,
            );
          }
          return Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(child: DecoratedBox(
              decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x66000000), offset: Offset(2, 2), blurRadius: 3)]),
              child: cover,
            )),
            // номер — на кремовій табличці
            Positioned(
              left: w * 0.27,
              width: w * 0.55,
              top: h * 0.27,
              height: h * 0.14,
              child: Center(
                child: FittedBox(
                  child: Text(
                    _roman[index % _roman.length],
                    style: TextStyle(
                      fontFamily: AppTheme.serif,
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                      color: closed ? const Color(0xFF6E5A40) : const Color(0xFF4A2A0C),
                    ),
                  ),
                ),
              ),
            ),
            // назва — тиснення під табличкою
            Positioned(
              left: w * 0.19,
              width: w * 0.72,
              top: h * 0.45,
              height: h * 0.29,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SizedBox(
                    width: w * 0.72,
                    child: Text(
                      m.title,
                      textAlign: TextAlign.center,
                      maxLines: 4,
                      style: TextStyle(
                        fontFamily: AppTheme.serif,
                        fontWeight: FontWeight.w800,
                        fontSize: w * 0.118,
                        height: 1.12,
                        color: closed ? foil.withValues(alpha: 0.72) : foil,
                        shadows: [Shadow(color: foilShadow, offset: const Offset(0, 0.8), blurRadius: 0.6)],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (m.status == QuizModuleStatus.passed)
              Positioned(
                right: -w * 0.14,
                bottom: -h * 0.04,
                width: w * 0.44,
                child: Transform.rotate(angle: -0.22, child: Image.asset(kLibrarySeal, gaplessPlayback: true)),
              ),
            if (closed)
              Positioned(
                // замок перев'язано мотузкою внизу книги — звисає на край полиці, назву не закриває
                left: w * 0.29,
                width: w * 0.52,
                top: h * 0.74,
                child: Image.asset(kLibraryPadlock, gaplessPlayback: true),
              ),
          ]);
        }),
      ),
    );
  }
}

/// Стан модуля словами — для читача з екрана й панелі книги.
String libraryStatusLabel(QuizModule m) => switch (m.status) {
      QuizModuleStatus.passed => 'Зараховано · ${m.bestPercent ?? 0} % · +${m.points} балів',
      QuizModuleStatus.open => '${m.summary} · ${m.points} балів',
      QuizModuleStatus.locked => 'Спершу пройдіть попередній модуль',
      QuizModuleStatus.soon => 'Готується',
    };

/// Золота закладка: виходить з-під книги й звисає з полиці, ледь гойдається.
class _Ribbon extends StatelessWidget {
  const _Ribbon({required this.rect, required this.still});

  final Rect rect;
  final bool still;

  @override
  Widget build(BuildContext context) {
    final w = rect.width * 0.22;
    final h = w * 384 / 110;
    final ribbon = Image.asset(kLibraryRibbon, width: w, height: h, fit: BoxFit.fill, gaplessPlayback: true);
    return Positioned(
      left: rect.left + rect.width * 0.66,
      top: rect.bottom - h * 0.42,
      width: w,
      height: h,
      child: IgnorePointer(
        child: still
            ? ribbon
            : AnimatedBuilder(
                animation: libraryClock,
                builder: (_, child) => Transform.rotate(
                  alignment: Alignment.topCenter,
                  angle: 0.045 * math.sin(libraryClock.value * 1.6),
                  child: child,
                ),
                child: ribbon,
              ),
      ),
    );
  }
}

/// Латунна табличка на карнизі шафи: «Пройдено N з 7» або «Сертифікат знань отримано».
class _Plaque extends StatelessWidget {
  const _Plaque({required this.overview});

  final QuizOverview overview;

  @override
  Widget build(BuildContext context) {
    final o = overview;
    final certified = o.certifiedAt != null;
    return Container(
      key: const ValueKey('learn-progress'),
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(5),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF0D894), Color(0xFFC9A24E), Color(0xFF9A7430)],
        ),
        border: Border.all(color: const Color(0xFF5E4518)),
        boxShadow: const [BoxShadow(color: Color(0x88000000), offset: Offset(0, 2), blurRadius: 2)],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const CabinNail(),
        const SizedBox(width: 8),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              certified ? 'Сертифікат знань отримано' : 'Пройдено ${o.passedCount} з ${o.total}',
              maxLines: 1,
              style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF3B2A0E)),
            ),
          ),
        ),
        const SizedBox(width: 8),
        const CabinNail(),
      ]),
    );
  }
}

/// Записка в нижній полиці: як отримати сертифікат, для гостя — про бали, застереження.
class _Note extends StatelessWidget {
  const _Note({required this.overview});

  final QuizOverview overview;

  @override
  Widget build(BuildContext context) {
    final o = overview;
    final certified = o.certifiedAt != null;
    return Transform.rotate(
      angle: -0.012,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 10, 6),
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: kSheetPaper),
          borderRadius: BorderRadius.all(Radius.circular(2)),
          boxShadow: [BoxShadow(color: Color(0x88000000), offset: Offset(1.5, 2.5), blurRadius: 2)],
        ),
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 236,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  if (o.guestLabel != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(o.guestLabel!, key: const ValueKey('learn-guest'),
                          style: const TextStyle(fontSize: 11, height: 1.25, fontWeight: FontWeight.w700, color: kSheetInk)),
                    ),
                  Text(
                    certified
                        ? 'Ви пройшли всі модулі — рівень із позначкою «Досвідчений»'
                        : 'Пройдіть усі модулі — сертифікат знань і рівень «Грибознавець»',
                    style: const TextStyle(fontSize: 11, height: 1.25, color: kSheetInk),
                  ),
                  if (o.disclaimerLabel != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(o.disclaimerLabel!,
                          style: const TextStyle(fontSize: 10.5, height: 1.25, fontStyle: FontStyle.italic, color: kSheetInkMuted)),
                    ),
                ]),
              ),
            ),
          ),
          // прикріплена цвяшком до задньої стінки
          const Positioned(top: -5, left: 0, right: 0, child: Center(child: CabinNail())),
        ]),
      ),
    );
  }
}

/// Тепле світло ліхтаря й свічки — м'яко дихає.
class _GlowPainter extends CustomPainter {
  _GlowPainter(this.clock, this.scale) : super(repaint: clock);

  final FrameClock clock;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    void glow(Offset at, double r, double phase, double base) {
      final flicker = base + 0.05 * math.sin(t * 2.3 + phase) + 0.03 * math.sin(t * 5.1 + phase * 2);
      final c = at * scale;
      final rad = r * scale;
      canvas.drawCircle(
        c,
        rad,
        Paint()
          ..shader = RadialGradient(colors: [
            const Color(0xFFFFC46B).withValues(alpha: flicker.clamp(0, 1)),
            const Color(0x00FFC46B),
          ]).createShader(Rect.fromCircle(center: c, radius: rad)),
      );
    }

    glow(_lanternGlow, 170, 0, 0.16);
    glow(_candleGlow, 120, 1.7, 0.14);
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.clock != clock || old.scale != scale;
}
