import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/features/cat/cat_stage.dart';
import 'package:flutter_client/features/profile/cabin_window.dart';
import 'package:flutter_client/features/profile/profile_chest.dart' show ChestEntry, ChestItem, kChestInk, kChestNavDelay, kChestTapAnim;
import 'package:flutter_client/features/shop/shop_widgets.dart' show kCrispShadow;

/// «Хатинка грибника» (PO 2026-12-12): вкладка «Профіль» — одна цілісна картина кімнати (згенерована власником):
/// стіна з колод з віконцем і полицею, стіл, під столом кошик, чоботи й піч, унизу килимок.
///
/// * Картина підганяється за шириною екрана. Шафа трофеїв висить на стіні: якщо шафа вища за стіну на картині,
///   стіна подовжується смугою колод (від шва до шва, за шафою — тож повтор не видно, з боків лише колоди).
/// * Кнопки профілю — справжні речі грибника, що лежать на стільниці у два ряди (задній ряд трохи менший —
///   перспектива): торбинка спор, подарунок, боровики, карта, визначник, ніж. Під кожною — бирка з крафтового паперу.
/// * Поверх картини — живі деталі: ліхтар біля віконця (від дотику гойдається, полум'я спалахує) і рудий кіт
///   на килимку (від дотику прокидається й дивиться, потім знову засинає).
/// Анімації — лише після дотику; у спокої нічого не малюється заново, у «зменшити анімацію» — без руху.

const kCabinSceneTop = 'assets/profile/cabin_scene_top.webp';
const kCabinSceneBand = 'assets/profile/cabin_scene_band.webp';
const kCabinSceneBottom = 'assets/profile/cabin_scene_bottom.webp';
const kCabinLantern = 'assets/profile/lantern_lit.webp';

/// Погашений ліхтар — удень (PO 2026-12-13: світить, щойно вечір).
const kCabinLanternOff = 'assets/profile/lantern_unlit.webp';

String cabinObjectAsset(ChestItem item) => 'assets/profile/obj_${item.name}.webp';

/// Колір колод — поки картинки розкодовуються.
const kCabinColor = Color(0xFF5A2E12);

// Розміри частин картини в її пікселях (ширина 941): верх стіни (до 642), низ — стіл і підлога (з 730); між ними
// смуга колод 642–730 повторюється стільки, скільки треба.
const _w = 941.0, _topH = 642.0, _bottomH = 942.0;

/// Місце віконця на стіні (у пікселях картини стіни шириною [_w]).
const _winLeft = 30.0, _winTop = 64.0, _winW = 330.0;

/// Рамка сертифіката на стіні: частки ширини хатинки — між ліхтарем і полицею з консервацією.
const kCertLeft = 0.535, kCertWidth = 0.25;

/// Задній край стільниці — на скільки рядків нижче початку нижньої частини: тут закінчується шафа.
const _tableBack = 12.0;

/// Відступ шафи від верху.
const kCabinCabinetTop = 6.0;

/// Відступ шафи з боків (PO 2026-12-13): шафа на всю стіну — закриває віконце й полицю з консервацією, зате нижча
/// (до п'яти медальйонів на полиці). Побачити віконце — «Прибрати трофеї» в налаштуваннях шафи.
double cabinSide(double w) => w * 0.02;

/// Місце в заголовку шафи під кнопку налаштувань на рамі.
const kCabinSettingsInset = 26.0;


const kCabinCatSleep = 'assets/profile/cat_sleep.webp';
const kCabinCatAwake = 'assets/profile/cat_awake.webp';
/// Скільки триває «прокидання» кота.
const kCabinCatAwakeFor = Duration(milliseconds: 2600);

/// Кіт хатинки (PO 2026-12-16): розмір — пікселів екрана на одиницю ролика, частка ширини сцени;
/// лінія підлоги під лапами — у пікселях нижньої картини (941×942); правий край сплячого кота — біля буржуйки.
const kCabinCatScale = 0.00058;
const kCabinCatGround = 800.0;
const kCabinCatSleepRight = 0.95;

/// Речі лежать на стільниці в шаховому порядку (PO 2026-12-13): зліва направо по черзі задній і передній ряд —
/// сусіди зсунуті, тож речі можна зробити більшими. Верх речі й розмір — у рядках нижньої частини картини (від 730),
/// x — частка ширини. Річ разом із биркою — лише на стільниці (рядки 742…995 картини): нічого не визирає з-за
/// столу й не звисає з краю; задні речі — не ближче до кутів, ніж задній край стільниці.
const _back = (top: 10.0, size: 123.0), _front = (top: 110.0, size: 123.0);
const _slots = [
  (x: 0.15, back: true),
  (x: 0.29, back: false),
  (x: 0.43, back: true),
  (x: 0.57, back: false),
  (x: 0.71, back: true),
  (x: 0.85, back: false),
];

/// Місця для [n] речей: шість — [_slots]; менше — по центру з тим самим кроком, задній і передній ряд по черзі
/// (одна річ — у передньому ряду).
List<({double x, bool back})> slotsFor(int n) {
  if (n >= _slots.length) return _slots;
  final step = n <= 4 ? 0.21 : 0.17;
  return [for (var i = 0; i < n; i++) (x: 0.5 + (i - (n - 1) / 2) * step, back: n > 1 && i.isEven)];
}

/// Ширина місця під річ і бирку (частка ширини): між сусідами одного ряду — 0.28.
const _slotBox = 0.27;

/// На скільки бирка з підписом опускається нижче речі (решта бирки лежить на нижньому краї речі).
const kCabinLabelDrop = 13.0;

/// Уся кімната: стіна з [cabinet] (шафа трофеїв), стіл із речами-кнопками [entries], деталі.
class CabinScene extends StatelessWidget {
  const CabinScene(
      {super.key,
      required this.cabinet,
      required this.entries,
      this.onCabinetSettings,
      this.cabinetHidden = false,
      this.cabinetBackWall = true,
      this.clock,
      this.wallCertificate,
      this.onCatWake});

  final Widget cabinet;
  final List<ChestEntry> entries;

  /// «Прибрати трофеї» (PO 2026-12-13): шафи на стіні немає — видно віконце й полицю з консервацією;
  /// лишається лише кнопка налаштувань, щоб шафу можна було повернути.
  final bool cabinetHidden;

  /// Задня стінка шафи. Без неї крізь шафу видно стіну хатинки — разом із віконцем і ліхтарем (PO 2026-12-14).
  final bool cabinetBackWall;

  /// Сертифікат у рамці на стіні між ліхтарем і полицею з консервацією (PO 2026-12-14); видно, як і віконце,
  /// коли шафа без задньої стінки або прибрана.
  final Widget? wallCertificate;

  /// Годинник для віконця й ліхтаря (типово — телефона); для тестів і вітрини.
  final DateTime Function()? clock;

  /// Кнопка налаштувань шафи на правому верхньому куті рами.
  final VoidCallback? onCabinetSettings;

  /// Кота розбудили (третій дотик) — подарунок (лише свій профіль); див. [CabinCatStage.onWake].
  final Future<String?> Function(Offset at)? onCatWake;

  @override
  Widget build(BuildContext context) => CabinClock(clock: clock, builder: (context, now) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        final lit = cabinLanternLit(now);
        final k = w / _w;
        final side = cabinSide(w);
        final bottomH = _bottomH * k;
        final lowerH = bottomH - _tableBack * k;
        // шість речей — шахові місця; менше (стіл друга) — по центру стільниці, теж у шаховому порядку
        final slots = slotsFor(entries.length);
        return Stack(
          key: const ValueKey('profile-cabin'),
          children: [
            // тло: верх стіни, смуга колод (скільки треба), низ — стіл і підлога
            Positioned.fill(
              child: Column(children: [
                _img(kCabinSceneTop, _topH * k),
                const Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: kCabinColor,
                      image: DecorationImage(
                          image: AssetImage(kCabinSceneBand), fit: BoxFit.fitWidth, repeat: ImageRepeat.repeatY, alignment: Alignment.topCenter),
                    ),
                    child: SizedBox.expand(),
                  ),
                ),
                _img(kCabinSceneBottom, bottomH),
              ]),
            ),
            // верх стіни м'яко виходить із темних колод — плавний перехід від шапки профілю до хатинки
            const Positioned(left: 0, right: 0, top: 0, height: kCabinSeam, child: CabinSeamFade(down: false)),
            // віконце з краєвидом за порою року й доби і ліхтар поруч — на стіні, за шафою. Шафа із задньою стінкою
            // закриває їх повністю (PO 2026-12-13); без стінки чи без шафи — видно (PO 2026-12-14)
            if (cabinetHidden || !cabinetBackWall) ...[
              Positioned(left: _winLeft * k, top: _winTop * k, width: _winW * k, child: CabinWindow(now: now)),
              Positioned(left: (_winLeft + _winW + 10) * k, top: 4, width: 40, child: CabinLantern(lit: lit)),
              if (wallCertificate != null)
                Positioned(left: w * kCertLeft, top: _winTop * k - 4, width: w * kCertWidth, child: wallCertificate!),
            ],
            Column(children: [
              SizedBox(height: kCabinCabinetTop, width: w),
              ConstrainedBox(
                // стіна на всю висоту картини — стіл завжди на своєму місці; шафа — угорі стіни
                constraints: BoxConstraints(minHeight: math.max(0, _topH * k + _tableBack * k - kCabinCabinetTop)),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: side),
                  child: cabinetHidden
                      ? Align(
                          alignment: Alignment.topRight,
                          child: onCabinetSettings == null ? const SizedBox.shrink() : _CabinetSettingsButton(onTap: onCabinetSettings!),
                        )
                      : Align(
                          // шафа висить угорі стіни (PO 2026-12-13: вище); коротка — під нею видно колоди
                          alignment: Alignment.topCenter,
                          child: Stack(clipBehavior: Clip.none, children: [
                            // шафа висить на стіні — чітка тінь на колодах (без розмиття)
                            DecoratedBox(decoration: const BoxDecoration(boxShadow: kCrispShadow), child: cabinet),
                            if (onCabinetSettings != null)
                              Positioned(right: 0, top: 0, child: _CabinetSettingsButton(onTap: onCabinetSettings!)),
                          ]),
                        ),
                ),
              ),
              SizedBox(
                height: lowerH,
                width: w,
                child: Stack(clipBehavior: Clip.none, children: [
                  // кіт (PO 2026-12-16): спить біля буржуйки на верхньому краї килимка, ходить по підлозі
                  Positioned.fill(
                    child: CabinCatStage(
                      scale: w * kCabinCatScale,
                      ground: lowerH - (_bottomH - kCabinCatGround) * k,
                      sleepRight: w * kCabinCatSleepRight,
                      onWake: onCatWake,
                    ),
                  ),
                  // спершу передній ряд, потім задній — бирки задніх речей завжди зверху
                  for (final back in [false, true])
                    for (var i = 0; i < slots.length && i < entries.length; i++)
                      if (slots[i].back == back) _placed(entries[i], slots[i], k, w, i),
                ]),
              ),
            ]),
          ],
        );
      }));

  Widget _placed(ChestEntry e, ({double x, bool back}) slot, double k, double w, int i) {
    final row = slot.back ? _back : _front;
    final box = math.max(w * _slotBox, 56.0);
    return Positioned(
      left: w * slot.x - box / 2,
      top: (row.top - _tableBack) * k,
      width: box,
      child: CabinObject(key: e.key, entry: e, size: row.size * k),
    );
  }
}

/// Шестерня на куті рами шафи: зона дотику 48×48, сама кнопка — маленька кругла бляшка.
class _CabinetSettingsButton extends StatelessWidget {
  const _CabinetSettingsButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Налаштування шафи трофеїв',
        excludeSemantics: true,
        child: GestureDetector(
          key: const ValueKey('cabinet-settings-button'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Align(
              alignment: const Alignment(0.35, -0.35),
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xF2FFF4DF),
                  border: Border.all(color: const Color(0x993B2617)),
                  boxShadow: kCrispShadow,
                ),
                child: const Icon(Icons.tune_rounded, size: 16, color: kChestInk),
              ),
            ),
          ),
        ),
      );
}

Widget _img(String asset, double h) =>
    SizedBox(height: h, width: double.infinity, child: Image.asset(asset, fit: BoxFit.fill, gaplessPlayback: true));

/// Річ на столі — кнопка профілю: від дотику коротко оживає, потім відкривається екран.
class CabinObject extends StatefulWidget {
  const CabinObject({super.key, required this.entry, required this.size, this.tilt = 0});

  final ChestEntry entry;
  final double size;

  /// Нахил бирки (радіани). На столі бирки лежать рівно, паралельно краю стільниці (PO 2026-12-13).
  final double tilt;

  @override
  State<CabinObject> createState() => _CabinObjectState();
}

class _CabinObjectState extends State<CabinObject> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: kChestTapAnim);

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    if (MediaQuery.disableAnimationsOf(context)) {
      widget.entry.onTap();
      return;
    }
    _a.forward(from: 0);
    await Future<void>.delayed(kChestNavDelay);
    if (mounted) widget.entry.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final s = widget.size;
    return Semantics(
      button: true,
      label: e.semantics,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _tap,
        // бирка лежить на нижньому краї речі — так обидві вміщаються на стільниці
        child: SizedBox(
          height: s + kCabinLabelDrop,
          child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
          SizedBox(
            height: s,
            child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
              AnimatedBuilder(
                animation: _a,
                builder: (context, child) {
                  final m = _motion(e.item, _a.value);
                  return Transform.translate(
                    offset: Offset(0, m.dy * s),
                    child: Transform.rotate(angle: m.angle, child: Transform.scale(scaleX: m.sx, scaleY: m.sy, child: child)),
                  );
                },
                child: Image.asset(cabinObjectAsset(e.item), height: s, fit: BoxFit.contain, gaplessPlayback: true),
              ),
              if (e.tag != null)
                Positioned(
                  right: 0,
                  top: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF4DF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0x663B2617)),
                    ),
                    child: Text(e.tag!, style: const TextStyle(fontSize: 9.5, height: 1.1, fontWeight: FontWeight.w800, color: Color(0xFF8A5A2B))),
                  ),
                ),
              if ((e.badge ?? 0) > 0)
                Positioned(
                  right: 0,
                  top: 0,
                  child: Container(
                    key: ValueKey('chest-badge-${e.item.name}'),
                    constraints: const BoxConstraints(minWidth: 22),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppTheme.errorRed,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: const Color(0xFFFFF4DF), width: 1.5),
                    ),
                    child: Text('${e.badge}',
                        textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.white)),
                  ),
                ),
            ]),
          ),
          // бирка з крафтового паперу на мотузку
          Positioned(left: 0, right: 0, bottom: 0, child: Center(child: CabinTag(label: e.label, tilt: widget.tilt))),
        ]),
        ),
      ),
    );
  }
}

/// Рух речі у фазі оживання [t] (0..1): зсув (частка розміру), поворот, масштаб.
({double dy, double angle, double sx, double sy}) _motion(ChestItem item, double t) {
  if (t <= 0 || t >= 1) return (dy: 0, angle: 0, sx: 1, sy: 1);
  final fade = 1 - t;
  final wave = math.sin(t * math.pi * 4) * fade;
  final hop = math.sin(t * math.pi);
  switch (item) {
    case ChestItem.shop: // торбинка підстрибує
      return (dy: -0.18 * hop * fade, angle: 0.08 * wave, sx: 1 + 0.06 * wave, sy: 1 - 0.06 * wave);
    case ChestItem.gifts: // коробка підскакує
      return (dy: -0.14 * hop, angle: 0, sx: 1 - 0.05 * wave, sy: 1 + 0.07 * wave);
    case ChestItem.friends: // гриби хитаються
      return (dy: 0, angle: 0.14 * wave, sx: 1, sy: 1);
    case ChestItem.sharedPicks: // карта розгортається
      return (dy: 0, angle: 0, sx: 1 + 0.1 * hop * fade, sy: 1);
    case ChestItem.learn: // книга нахиляється
      return (dy: -0.06 * hop, angle: -0.1 * wave, sx: 1, sy: 1);
    case ChestItem.settings: // ніж повертається
      return (dy: 0, angle: 0.28 * wave, sx: 1, sy: 1);
    case ChestItem.guardian: // ліхтар гойдається
      return (dy: -0.04 * hop, angle: 0.12 * wave, sx: 1, sy: 1);
    case ChestItem.trip: // рюкзак підстрибує й присідає
      return (dy: -0.12 * hop * fade, angle: 0.05 * wave, sx: 1 + 0.05 * wave, sy: 1 - 0.05 * wave);
  }
}

/// Ліхтар на ланцюжку: від дотику гойдається, полум'я на мить спалахує яскравіше.
class CabinLantern extends StatefulWidget {
  const CabinLantern({super.key, this.lit = true});

  /// Удень ліхтар погашений: без полум'я й теплого світла (PO 2026-12-13).
  final bool lit;

  @override
  State<CabinLantern> createState() => _CabinLanternState();
}

class _CabinLanternState extends State<CabinLantern> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  // прикраса — для екранного читача її немає (кнопки профілю — речі на столі)
  Widget build(BuildContext context) => ExcludeSemantics(
        child: GestureDetector(
          key: const ValueKey('cabin-lantern'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (!MediaQuery.disableAnimationsOf(context)) _a.forward(from: 0);
          },
          child: AnimatedBuilder(
            animation: _a,
            builder: (context, child) {
              final t = _a.value;
              final swing = (t <= 0 || t >= 1) ? 0.0 : math.sin(t * math.pi * 5) * (1 - t) * 0.22;
              final flare = (t <= 0 || t >= 1) ? 0.0 : math.sin(t * math.pi) * 0.5;
              if (!widget.lit) return Transform.rotate(angle: swing, alignment: Alignment.topCenter, child: child);
              return Transform.rotate(
                angle: swing,
                alignment: Alignment.topCenter,
                child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                  // тепле світло довкола скла — дешевий радіальний градієнт, без розмиття
                  Positioned(
                    left: -14,
                    right: -14,
                    top: null,
                    bottom: -6,
                    height: 74,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(colors: [
                          Color.fromRGBO(255, 196, 92, 0.30 + flare * 0.4),
                          const Color.fromRGBO(255, 170, 60, 0),
                        ]),
                      ),
                    ),
                  ),
                  child!,
                ]),
              );
            },
            // пропорції картинки — щоб ліхтар мав розмір ще до розкодування
            child: AspectRatio(aspectRatio: 175 / 420, child: Image.asset(widget.lit ? kCabinLantern : kCabinLanternOff, fit: BoxFit.contain, gaplessPlayback: true)),
          ),
        ),
      );
}

/// Рудий кіт на килимку ґанку: спить; від дотику підводить голову й дивиться, потім знову засинає.
/// (Кімната профілю — живий кіт [CabinCatStage]; ґанок перейде на нього наступним кроком.)
class CabinCat extends StatefulWidget {
  const CabinCat({super.key});

  @override
  State<CabinCat> createState() => _CabinCatState();
}

class _CabinCatState extends State<CabinCat> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: kCabinCatAwakeFor);

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: GestureDetector(
          key: const ValueKey('cabin-cat'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (!MediaQuery.disableAnimationsOf(context) && !_a.isAnimating) _a.forward(from: 0);
          },
          child: AnimatedBuilder(
            animation: _a,
            builder: (context, _) {
              final t = _a.value;
              final awake = t > 0 && t < 1;
              final pop = awake && t < 0.15 ? math.sin(t / 0.15 * math.pi) * 0.04 : 0.0;
              return AspectRatio(
                aspectRatio: 396 / 293,
                child: Transform.scale(
                scale: 1 + pop,
                alignment: Alignment.bottomCenter,
                child: Image.asset(awake ? kCabinCatAwake : kCabinCatSleep, fit: BoxFit.contain, alignment: Alignment.bottomCenter, gaplessPlayback: true),
              ),
              );
            },
          ),
        ),
      );
}

/// Бирка з крафтового паперу: тепла коричнева, з темнішою кромкою, дірочкою й шматочком мотузки; лежить рівно.
/// Підпис — шрифтом із засічками, як від руки на старій бирці.
class CabinTag extends StatelessWidget {
  const CabinTag({super.key, required this.label, this.tilt = 0, this.fontSize = 10.5});

  final String label;
  final double tilt;

  /// Розмір підпису (бирка з @ніком у шапці друга — більша).
  final double fontSize;

  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: tilt,
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 2, 7, 2),
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.horizontal(left: Radius.circular(8), right: Radius.circular(3)),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFEBD3A6), Color(0xFFD7B47F)],
            ),
            border: Border.all(color: const Color(0xFF7A5530), width: 0.8),
            boxShadow: const [BoxShadow(color: Color(0x59000000), offset: Offset(0, 1.5))],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            // дірочка з мотузком
            Container(
              width: 6,
              height: 6,
              margin: const EdgeInsets.only(right: 4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF6B4423),
                border: Border.all(color: const Color(0xFFF3E2BF), width: 1),
              ),
            ),
            // один рядок; довге — трохи зменшується, а не рветься
            Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: _labelStyle.copyWith(fontSize: fontSize)))),
          ]),
        ),
      );
}

const _labelStyle = TextStyle(fontFamily: AppTheme.serif, fontSize: 10.5, height: 1.2, fontWeight: FontWeight.w700, color: Color(0xFF3E2512));

/// Висота плавного переходу між шапкою профілю й хатинкою.
const kCabinSeam = 26.0;

/// Градієнт шва між шапкою профілю й хатинкою: [down] — низ шапки темніє до колод хатинки; інакше — верх хатинки
/// виходить із того самого кольору. Обидва профілі (власний і друга) з'єднуються без різкої межі.
class CabinSeamFade extends StatelessWidget {
  const CabinSeamFade({super.key, this.down = true, this.strength = 1});

  final bool down;

  /// 0..1 — наскільки щільний перехід (у власній шапці слабшає під час гортання).
  final double strength;

  @override
  Widget build(BuildContext context) {
    final c = kCabinColor.withValues(alpha: 0.92 * strength);
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: down ? [c.withValues(alpha: 0), c] : [c, c.withValues(alpha: 0)],
          ),
        ),
      ),
    );
  }
}
