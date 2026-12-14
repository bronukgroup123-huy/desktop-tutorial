import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/data/local/local_store.dart';
import 'package:flutter_client/data/models/trophies.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/profile/trophies_view.dart';

/// Стандартна шафа трофеїв для всіх (PO 2026-12-03) — березова; інші — товари магазину.
const kDefaultCabinet = 'shelf_birch';

/// Фони профілю, для яких у застосунку є картинка (`assets/shop/profile_bg/<id>.webp`).
const kProfileBgArt = {
  'bg_birch_grove',
  'bg_pine_forest',
  'bg_misty_morning',
  'bg_mushroom_meadow',
  'bg_fireflies',
  'bg_autumn',
  'bg_winter',
  'bg_spring',
};

/// Картинка фону профілю для вибраного товару (невідомий застосунку — стандартний фон рівня).
String? profileBgAsset(String? id) => id != null && kProfileBgArt.contains(id) ? 'assets/shop/profile_bg/$id.webp' : null;

/// Мініатюра фону для полиці магазину (400 px, ≈ 30 КБ): у 10 разів менше роботи з розкодування,
/// ніж повний фон 1080×720 — магазин показує всі фони одразу (PERF, PO 2026-12-11).
String? profileBgThumbAsset(String? id) => profileBgAsset(id)?.replaceFirst('.webp', '_thumb.webp');

/// Шафа для вибраного товару (невідома застосунку — стандартна березова).
CabinetStyle cabinetFor(String? id) => CabinetStyle.shop(id != null && CabinetStyle.shopIds.contains(id) ? id : kDefaultCabinet);

/// Шафа-вітрина трофеїв із готової картинки (PO 2026-12-03): генератор малює шафу з рамкою й трьома однаковими
/// секціями (`docs/assets/shop_item_prompts.md`), а тут її складено з двох частин, щоб медальйони стояли точно
/// на полицях на будь-якому телефоні:
/// - `frame` — рамка з прозорою серединою, малюється дев'ятьма частинами (кути не тягнуться);
/// - `bay` — секція з середини шафи: задня стінка й полиця внизу; повторюється для кожного ряду;
/// - `wall` — смуга стіни без полиці — під заголовок.
class CabinetStyle {
  const CabinetStyle({
    required this.frame,
    required this.bay,
    required this.wall,
    this.shelfTop = 0.77,
    this.frameSlice = const Rect.fromLTRB(34, 39, 733, 479),
    this.frameScale = 2,
  });

  /// Товар магазину «Поличка трофеїв» → `assets/shop/trophy_shelf/<id>_frame|_bay|_wall.webp`
  /// (нарізає `scripts/shop/cut_cabinet.py`, він же друкує параметри нижче).
  factory CabinetStyle.shop(String id) {
    final p = _shopParams[id] ?? _shopParams['shelf_birch']!;
    return CabinetStyle(
      frame: 'assets/shop/trophy_shelf/${id}_frame.webp',
      bay: 'assets/shop/trophy_shelf/${id}_bay.webp',
      wall: 'assets/shop/trophy_shelf/${id}_wall.webp',
      shelfTop: p.shelfTop,
      frameSlice: p.frameSlice,
    );
  }

  static const _shopParams = <String, ({double shelfTop, Rect frameSlice})>{
    'shelf_birch': (shelfTop: 0.77, frameSlice: Rect.fromLTRB(34, 39, 733, 479)),
    'shelf_pine': (shelfTop: 0.74, frameSlice: Rect.fromLTRB(44, 41, 720, 480)),
    'shelf_oak': (shelfTop: 0.75, frameSlice: Rect.fromLTRB(48, 38, 718, 479)),
    'shelf_stone': (shelfTop: 0.75, frameSlice: Rect.fromLTRB(48, 40, 719, 480)),
  };

  /// Які шафи є в застосунку.
  static Iterable<String> get shopIds => _shopParams.keys;

  final String frame;
  final String bay;
  final String wall;

  /// Де у секції верхня поверхня полиці (частка висоти) — на неї стають медальйони.
  final double shelfTop;

  /// Середина рамки в пікселях картинки `frame` (усе поза нею — рамка).
  final Rect frameSlice;

  /// Скільки пікселів картинки на один логічний піксель екрана (товщина рамки = відступ / frameScale).
  final double frameScale;
}

/// Середина рамки для [DecorationImage.centerSlice]: у логічних одиницях картинки (пікселі / [CabinetStyle.frameScale]).
Rect frameCenterSlice(CabinetStyle style) {
  final s = style.frameSlice, k = style.frameScale;
  return Rect.fromLTRB(s.left / k, s.top / k, s.right / k, s.bottom / k);
}

const kMedalPad = 10.0, kMedalGap = 6.0;

/// Найменше місце під медальйон: найменший медальйон і 4 px повітря.
const kMinMedal = 60.0;

/// Скільки медальйонів видно на полиці (PO 2026-12-13: дві полиці, шафа на всю стіну — до п'яти; на вузькому
/// телефоні — чотири); решта — гортати.
const kShelfMedals = 5;

/// Ширина місця під медальйон на полиці: [kShelfMedals] у ряд (а якщо полиця вузька — стільки цілих, скільки
/// влазить, щонайменше [kMinMedal]), щоб останній видимий не обрізався краєм шафи; решта — гортати.
double cabinetMedalWidth(double shelfWidth) {
  final inner = shelfWidth - kMedalPad * 2;
  final n = ((inner + kMedalGap) / (kMinMedal + kMedalGap)).floor().clamp(1, kShelfMedals);
  return (inner - kMedalGap * (n - 1)) / n;
}

const kMinBadge = 56.0, kMaxBadge = 76.0;

/// Компактна полиця в хатинці (PO 2026-12-12, 2026-12-13): висота — скільки треба на підпис і медальйон.
const kProfileCabinetRow = 112.0;

/// Діаметр медальйона: якнайбільший, що влазить у місце на полиці по ширині (з повітрям 4 px)
/// і по висоті між підписом і дошкою, у межах [kMinBadge]…[kMaxBadge].
double cabinetBadgeSize({required double slotWidth, required double shelfY, required double textBottom}) {
  final byWidth = slotWidth - 4;
  final byHeight = shelfY + 4 - textBottom - 2;
  return math.min(byWidth, byHeight).clamp(kMinBadge, kMaxBadge).toDouble();
}

/// Полиця шафи: табличка на передній грані й медальйони.
typedef CabinetShelf = ({String label, List<TrophyShelfItem> items});

/// Шафа з трофеями. [lit] — нічна підсвітка (темна тема, UI-007): світлодіодна смуга під верхом кожної секції,
/// світло по задній стінці, сяйво отриманих медальйонів, відблиск скла.
class TrophyCabinet extends StatelessWidget {
  const TrophyCabinet(
      {super.key, required this.style, required this.header, required this.shelves, this.lit = false, this.rowHeight = 150, this.backWall = true});

  final CabinetStyle style;
  final Widget header;
  final List<CabinetShelf> shelves;
  final bool lit;
  final double rowHeight;

  /// Задня стінка (PO 2026-12-13): без неї лишаються рама й дошки полиць, а за трофеями видно стіну, на якій
  /// висить шафа (у своєму профілі — колоди хатинки). Перемикач — на рамі шафи, зберігається на телефоні.
  final bool backWall;

  @override
  Widget build(BuildContext context) {
    final s = style.frameSlice;
    final k = style.frameScale;
    final cabinet = DecoratedBox(
      decoration: BoxDecoration(
        image: DecorationImage(
          image: AssetImage(style.frame),
          // centerSlice — у логічних одиницях картинки (пікселі / scale): Flutter сам множить на scale.
          // Передавали пікселі — середина «виходила» за картинку, і на Impeller (Android) рамка з'їжджала.
          centerSlice: frameCenterSlice(style),
          scale: k,
          fit: BoxFit.fill,
          colorFilter: lit ? const ColorFilter.mode(Color(0xB3000000), BlendMode.srcATop) : null,
        ),
      ),
      child: Padding(
        // всередині рамки (картинка рамки 768×512: краї до середини)
        padding: EdgeInsets.fromLTRB(s.left / k, s.top / k, (768 - s.right) / k, (512 - s.bottom) / k),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Wall(image: style.wall, lit: lit, backWall: backWall, child: header),
            for (final shelf in shelves) _Bay(style: style, shelf: shelf, height: rowHeight, lit: lit, backWall: backWall),
          ],
        ),
      ),
    );
    if (!lit) return cabinet;
    // Відблиск скла: тонка діагональна смуга через усю шафу.
    return Stack(
      children: [
        cabinet,
        const Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment(-1, -1),
                  end: Alignment(1, 1),
                  colors: [Color(0x00FFFFFF), Color(0x00FFFFFF), Color(0x14FFFFFF), Color(0x00FFFFFF), Color(0x00FFFFFF)],
                  stops: [0, 0.38, 0.46, 0.54, 1],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Легка тінь там, де без задньої стінки: світлі підписи читаються, а стіну за шафою видно.
const kCabinetGlassShade = Color(0x73201006);

/// Лишає тільки те, що нижче [top] (дошку полиці).
class _BelowClipper extends CustomClipper<Rect> {
  const _BelowClipper(this.top);

  final double top;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, top.clamp(0, size.height), size.width, size.height);

  @override
  bool shouldReclip(_BelowClipper old) => old.top != top;
}

/// Смуга стіни під заголовок.
class _Wall extends StatelessWidget {
  const _Wall({required this.image, required this.lit, required this.child, this.backWall = true});

  final String image;
  final bool lit;
  final bool backWall;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        // без задньої стінки — лише легка тінь, щоб світлий заголовок читався на будь-якій стіні
        decoration: !backWall
            ? const BoxDecoration(color: kCabinetGlassShade)
            : BoxDecoration(
          image: DecorationImage(
            image: AssetImage(image),
            fit: BoxFit.cover,
            colorFilter: lit ? const ColorFilter.mode(Color(0xBF000000), BlendMode.srcATop) : null,
          ),
        ),
        child: Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 6), child: child),
      );
}

/// Секція: стіна з полицею; медальйони стоять на полиці, підписи — на стіні над ними; табличка — на передній грані.
class _Bay extends StatelessWidget {
  const _Bay({required this.style, required this.shelf, required this.height, required this.lit, this.backWall = true});

  final CabinetStyle style;
  final CabinetShelf shelf;
  final double height;
  final bool lit;
  final bool backWall;

  static const _badge = kMinBadge;
  static const _pad = kMedalPad, _gap = kMedalGap;

  @override
  Widget build(BuildContext context) {
    // Висота секції росте з розміром шрифту: підпис (до 2 рядків) і прогрес не налазять на медальйон.
    final scaler = MediaQuery.textScalerOf(context);
    // прогрес («3 з 10») — бирочкою на верхньому краї медальйона, окремого рядка під нього не треба
    final textBottom = 8 + scaler.scale(11) * 1.15 * 2 + 4;
    final height = math.max(this.height, (textBottom + _badge + 4) / style.shelfTop);
    final shelfY = style.shelfTop * height;
    return SizedBox(
      height: height,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          if (!backWall)
            // над полицею — легка тінь замість стінки: підписи читаються, стіну за шафою видно
            Positioned(left: 0, right: 0, top: 0, height: shelfY, child: const ColoredBox(color: kCabinetGlassShade)),
          Positioned.fill(
            child: ClipRect(
              // без задньої стінки — лише дошка полиці (низ тієї самої картинки секції)
              clipper: backWall ? null : _BelowClipper(shelfY - 3),
              child: DecoratedBox(
                decoration: BoxDecoration(image: DecorationImage(image: AssetImage(style.bay), fit: BoxFit.cover)),
              ),
            ),
          ),
          if (lit) ...[
            // темрява: стіна в тіні, верхня грань полиці освітлена
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: const [Color(0x38000000), Color(0xA8000000), Color(0xCC000000), Color(0x28000000), Color(0xB8000000)],
                    stops: [0, 0.4, style.shelfTop - 0.03, style.shelfTop + 0.01, 1],
                  ),
                ),
              ),
            ),
            // тепле світло конусом від смуги вниз по стіні
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0, -1.35),
                    radius: 1.25,
                    colors: [Color(0x8CFFB35C), Color(0x38FFB35C), Color(0x00FFB35C)],
                    stops: [0, 0.5, 1],
                  ),
                ),
              ),
            ),
            // відблиск світла на верхній грані полиці
            Positioned(
              left: 0,
              right: 0,
              top: shelfY,
              height: height * 0.06,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x66FFD08A), Color(0x00FFD08A)],
                  ),
                ),
              ),
            ),
            // світлодіодна смуга під верхом секції
            Positioned(
              left: 10,
              right: 10,
              top: 3,
              height: 2,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFFFFE6B5),
                  borderRadius: BorderRadius.circular(2),
                  boxShadow: [
                    BoxShadow(color: const Color(0xFFFFB04A).withValues(alpha: 0.95), blurRadius: 12, spreadRadius: 1.5),
                    BoxShadow(color: const Color(0xFFFF9A2E).withValues(alpha: 0.5), blurRadius: 26, spreadRadius: 4),
                  ],
                ),
              ),
            ),
          ],
          // медальйони: у ширину полиці вміщається ціла кількість (жоден не обрізаний краєм шафи), решта — гортати
          Positioned.fill(
            child: LayoutBuilder(builder: (context, c) {
              final w = cabinetMedalWidth(c.maxWidth);
              final badge = cabinetBadgeSize(slotWidth: w, shelfY: shelfY, textBottom: textBottom);
              // Обрізаємо по внутрішньому краю полиці: наступний медальйон не визирає з-за рамки.
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: _pad),
                child: ClipRect(
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: shelf.items.length,
                    separatorBuilder: (_, __) => const SizedBox(width: _gap),
                    itemBuilder: (_, i) => Align(
                        alignment: Alignment.topCenter,
                        child: _Medal(item: shelf.items[i], shelfY: shelfY, height: height, lit: lit, width: w, badge: badge)),
                  ),
                ),
              );
            }),
          ),
          // табличка на передній грані полиці
          Positioned(
            left: 0,
            right: 0,
            bottom: height * 0.025,
            child: Center(child: _Plaque(label: shelf.label)),
          ),
        ],
      ),
    );
  }
}

class _Medal extends StatelessWidget {
  const _Medal({
    required this.item,
    required this.shelfY,
    required this.height,
    required this.lit,
    required this.width,
    required this.badge,
  });

  final TrophyShelfItem item;
  final double shelfY;
  final double height;
  final bool lit;
  final double width;

  /// Діаметр медальйона ([cabinetBadgeSize]).
  final double badge;

  @override
  Widget build(BuildContext context) {
    final t = item;
    final ink = AppTheme.backgroundColor.withValues(alpha: t.earned ? 0.96 : (lit ? 0.5 : 0.72));
    const shadow = [Shadow(color: Color(0xCC1A0E05), blurRadius: 4, offset: Offset(0, 1))];
    return Semantics(
      container: true,
      button: t.onTap != null,
      label: [t.title, if (t.earned) 'отримано' else if (t.progressLabel != null) t.progressLabel! else 'ще не отримано'].join(', '),
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('trophy-${t.id}'),
        onTap: t.onTap,
        borderRadius: BorderRadius.circular(12),
        // зона натискання — підпис і медальйон, без полиці під ним (світла дошка — не тло для підпису)
        child: SizedBox(
          width: width,
          height: shelfY + 4,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 8,
                child: Column(
                  children: [
                    _title(t.title, TextStyle(
                        fontSize: 11,
                        height: 1.15,
                        fontWeight: t.earned ? FontWeight.w700 : FontWeight.w500,
                        color: ink,
                        shadows: shadow)),
                  ],
                ),
              ),
              Positioned(
                left: (width - badge) / 2,
                top: shelfY - badge + 4,
                child: DecoratedBox(
                  decoration: t.earned
                      ? BoxDecoration(shape: BoxShape.circle, boxShadow: [
                          BoxShadow(color: const Color(0xFFF9C66B).withValues(alpha: lit ? 0.75 : 0.45), blurRadius: lit ? 22 : 14),
                        ])
                      : const BoxDecoration(),
                  child: Opacity(opacity: !t.earned && lit ? 0.6 : 1, child: TrophyBadge(id: t.id, earned: t.earned, size: badge)),
                ),
              ),
              if (!t.earned && t.progressLabel != null)
                // прогрес — бирочка на верхньому краї медальйона (шафа нижча — PO 2026-12-13)
                Positioned(
                  left: 0,
                  right: 0,
                  top: shelfY - badge - 4,
                  child: Center(
                    child: Container(
                      key: ValueKey('trophy-progress-${t.id}'),
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xE63B2617),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0x99FFD98A), width: 0.8),
                      ),
                      child: Text(t.progressLabel!,
                          maxLines: 1,
                          style: const TextStyle(fontSize: 10, height: 1.2, fontWeight: FontWeight.w800, color: Color(0xFFFFD98A))),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Назва медальйона: до двох рядків; одне довге слово («Грибознавець») не рветься посередині,
/// а трохи зменшується в один рядок.
Widget _title(String title, TextStyle style) => title.trim().contains(' ')
    ? Text(title, maxLines: 2, textAlign: TextAlign.center, style: style)
    : FittedBox(fit: BoxFit.scaleDown, child: Text(title, maxLines: 1, softWrap: false, style: style));

/// Латунна табличка з назвою полиці.
class _Plaque extends StatelessWidget {
  const _Plaque({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFE9C77A), Color(0xFFB98A3A), Color(0xFFE2BC6C)]),
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: const Color(0xFF7A5420), width: 0.8),
          boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 2, offset: Offset(0, 1))],
        ),
        child: Text(label, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Color(0xFF3E2A10), letterSpacing: 0.3)),
      );
}

/// Дві тематичні полиці (PO 2026-12-13: шафа менша — дві полиці по чотири медальйони).
const _shelves = [
  ('ЗНАХІДКИ Й СЕЗОНИ', {'finds', 'species', 'seasons'}),
  ('ПОХОДИ, ДРУЗІ Й ЗНАННЯ', {'hikes', 'friends', 'knowledge'}),
];

/// Шафа в чужому профілі (PO 2026-12-06): ті самі тематичні полиці, але лише ті, де є хоча б один
/// отриманий трофей, і на них — лише отримані (без замків і прогресу, PO 2026-11-21).
/// Старий сервер без полиць — одна полиця «ОТРИМАНІ».
List<CabinetShelf> publicShelvesFor(List<({String id, String title, String group})> earned) {
  TrophyShelfItem item(({String id, String title, String group}) t) =>
      (id: t.id, title: t.title, earned: true, progressLabel: null, onTap: null);
  if (earned.isEmpty) return const [];
  if (earned.every((t) => t.group.isEmpty)) {
    return [(label: 'ОТРИМАНІ', items: [for (final t in earned) item(t)])];
  }
  final known = {for (final (_, groups) in _shelves) ...groups};
  final shelves = [
    for (final (i, (label, groups)) in _shelves.indexed)
      (
        label: label,
        items: [
          for (final t in earned)
            // невідома полиця — на останню (як у власній шафі)
            if (groups.contains(t.group) || (i == _shelves.length - 1 && !known.contains(t.group))) item(t)
        ]
      ),
  ];
  return [
    for (final s in shelves)
      if (s.items.isNotEmpty) s
  ];
}

/// Трофеї розкладені по двох полицях за темою (порядок усередині — як із сервера: отримані, найближчі).
List<CabinetShelf> shelvesFor(List<Trophy> trophies, void Function(Trophy) onTap) {
  TrophyShelfItem item(Trophy t) => (id: t.id, title: t.title, earned: t.earned, progressLabel: t.progressLabel, onTap: () => onTap(t));
  // Старий сервер без полиці — усе на одній.
  if (trophies.every((t) => t.group.isEmpty)) {
    return [
      (label: 'ТРОФЕЇ', items: [for (final t in trophies) item(t)])
    ];
  }
  final shelves = [
    for (final (label, groups) in _shelves)
      (
        label: label,
        items: [
          for (final t in trophies)
            if (groups.contains(t.group)) item(t)
        ]
      ),
  ];
  final rest = [
    for (final t in trophies)
      if (!_shelves.any((s) => s.$2.contains(t.group))) item(t)
  ];
  if (rest.isNotEmpty) shelves.last.items.addAll(rest);
  return [
    for (final s in shelves)
      if (s.items.isNotEmpty) s
  ];
}

const _ink = AppTheme.backgroundColor;
const _gold = Color(0xFFF9C66B);

/// Шапка шафи: «Трофеї» і лічильник.
class CabinetHeader extends StatelessWidget {
  const CabinetHeader({super.key, required this.title, this.count, this.message, this.endPadding = 0});

  final String title;
  final String? count;
  final String? message;

  /// Місце праворуч (під кнопку налаштувань на рамі).
  final double endPadding;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.emoji_events_rounded, size: 20, color: _gold),
              const SizedBox(width: 6),
              Flexible(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: _ink))),
              const Spacer(),
              if (count != null)
                Text(count!,
                    key: const ValueKey('profile-trophies-count'),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _gold)),
              SizedBox(width: endPadding),
            ],
          ),
          if (message != null) ...[
            const SizedBox(height: 8),
            Text(message!, style: TextStyle(fontSize: 13, color: _ink.withValues(alpha: 0.8))),
          ],
        ],
      );
}

/// Ключ локального налаштування «задня стінка шафи» (лише на цьому телефоні, PO 2026-12-13).
const cabinetBackWallKey = 'cabinet_back_wall';

/// Ключ локального налаштування «прибрати трофеї» (лише на цьому телефоні, PO 2026-12-13).
const cabinetHiddenKey = 'cabinet_hidden';

/// Чи показувати задню стінку своєї шафи (типово — так). Зберігається на телефоні; друзі бачать шафу як завжди.
final cabinetBackWallProvider = NotifierProvider<LocalFlag, bool>(() => LocalFlag(cabinetBackWallKey, initial: true));

/// Чи прибрано шафу з трофеями зі стіни (типово — ні): тоді видно всю стіну хатинки з віконцем і консервацією.
/// Зберігається на телефоні; друзі бачать шафу як завжди.
final cabinetHiddenProvider = NotifierProvider<LocalFlag, bool>(() => LocalFlag(cabinetHiddenKey, initial: false));

/// Чи висить сертифікат знавця грибів на стіні хатинки (типово — так, щойно його отримано; PO 2026-12-14).
const cabinCertificateKey = 'cabin_certificate_on_wall';
final cabinCertificateProvider = NotifierProvider<LocalFlag, bool>(() => LocalFlag(cabinCertificateKey, initial: true));

/// Налаштування-перемикач, що живе лише на цьому телефоні.
class LocalFlag extends Notifier<bool> {
  LocalFlag(this.key, {required this.initial});

  final String key;
  final bool initial;

  @override
  bool build() {
    _load();
    return initial;
  }

  LocalStore? get _store {
    try {
      return ref.read(localStoreProvider);
    } catch (_) {
      return null; // сховища немає (тести, вітрина) — лишається типове
    }
  }

  Future<void> _load() async {
    try {
      final v = (await _store?.read(key))?.data;
      if (v is bool) state = v;
    } catch (_) {}
  }

  Future<void> set(bool value) async {
    state = value;
    try {
      await _store?.write(key, value);
    } catch (_) {}
  }
}

/// Налаштування своєї шафи — знизу, з кнопки на рамі.
Future<void> showCabinetSettings(BuildContext context, {bool certified = false}) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => Consumer(
        builder: (context, ref, _) => SafeArea(
          key: const ValueKey('cabinet-settings'),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Text('Шафа трофеїв', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              ),
              SwitchListTile(
                key: const ValueKey('cabinet-hidden'),
                title: const Text('Прибрати трофеї'),
                subtitle: const Text('Шафа зникає зі стіни — видно віконце й полицю з консервацією. Лише на цьому телефоні — друзі бачать шафу як завжди.'),
                value: ref.watch(cabinetHiddenProvider),
                onChanged: (v) => ref.read(cabinetHiddenProvider.notifier).set(v),
              ),
              SwitchListTile(
                key: const ValueKey('cabinet-back-wall'),
                title: const Text('Задня стінка'),
                subtitle: const Text('Без неї за трофеями видно стіну хатинки. Лише на цьому телефоні — друзі бачать шафу як завжди.'),
                value: ref.watch(cabinetBackWallProvider),
                onChanged: (v) => ref.read(cabinetBackWallProvider.notifier).set(v),
              ),
              SwitchListTile(
                key: const ValueKey('cabin-certificate-switch'),
                title: const Text('Показувати сертифікат'),
                subtitle: Text(certified
                    ? 'Рамка з сертифікатом знавця грибів на стіні між ліхтарем і полицею. Видно, коли шафа без задньої стінки або прибрана. Лише на цьому телефоні.'
                    : 'З\'явиться, коли пройдете всі тести «Навчання».'),
                value: certified && ref.watch(cabinCertificateProvider),
                onChanged: certified ? (v) => ref.read(cabinCertificateProvider.notifier).set(v) : null,
              ),
            ]),
          ),
        ),
      ),
    );

/// Шафа трофеїв у своєму профілі: дві полиці за темою; деревина — вибрана в магазині (типово береза).
class ProfileTrophyCabinet extends ConsumerWidget {
  const ProfileTrophyCabinet({super.key, this.shelfId, this.rowHeight = 150, this.backWall = true, this.headerEndPadding = 0});

  final String? shelfId;
  final bool backWall;
  final double headerEndPadding;

  /// Висота полиці; у своєму профілі — компактніша ([kProfileCabinetRow]).
  final double rowHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(trophiesProvider);
    ref.listen(trophiesProvider, (prev, next) {
      final labels = next.valueOrNull?.newLabels ?? const [];
      if (labels.isNotEmpty && prev?.valueOrNull?.newLabels != labels) showToast(context, labels.join('\n'));
    });
    // поки свіжі трофеї вантажаться (і без мережі) — збережені на телефоні: шафа не «блимає» при запуску
    final data = async.valueOrNull ?? ref.watch(cachedTrophiesProvider).valueOrNull;
    return TrophyCabinet(
      style: cabinetFor(shelfId),
      header: CabinetHeader(
        title: 'Трофеї',
        count: data == null ? null : '${data.earnedCount} з ${data.total}',
        message: data != null ? null : (async.isLoading ? 'Завантажуємо трофеї…' : 'Трофеї покажемо, щойно з\'явиться інтернет'),
        endPadding: headerEndPadding,
      ),
      shelves: data == null ? const [] : shelvesFor(data.trophies, (t) => showTrophySheet(context, t)),
      rowHeight: rowHeight,
      backWall: backWall,
    );
  }
}
