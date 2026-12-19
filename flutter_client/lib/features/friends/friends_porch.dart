import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:flutter_client/features/profile/cabin_window.dart' show CabinClock, CabinDayPart, cabinDayPartOf;
import 'package:flutter_client/features/profile/profile_cabin.dart' show CabinLantern, CabinTag;
import 'package:flutter_client/features/cat/cat_life.dart';
import 'package:flutter_client/features/cat/cat_stage.dart';
import 'package:flutter_client/features/shop/shop_wall.dart' show FrameClock, FrameClockUser;

/// Ґанок хатинки — вкладка «Друзі» (PO 2026-12-15): картина власника, на ній речі-кнопки.
/// Двері — запросити друга, скринька — вхідні запити, мотузка з листами — надіслані, книга гостей —
/// пошук за @ніком, мапа — точки від друзів, скриня із замком — заблоковані, вказівник — походи (скоро).
/// Кухлі з парою — мої друзі. Дзвіночок, ліхтар і кіт — для краси.
const kPorchClosed = 'assets/friends/porch_closed.webp';
const kPorchOpen = 'assets/friends/porch_open.webp';

/// Під ґанком — сходинки на лісову стежку (картина власника, колір підігнано під ґанок; верхні рядки — плавний
/// перехід із низу картини ґанку, тому вона наплива на ґанок на [kPorchStepsOverlap]).
const kPorchSteps = 'assets/friends/porch_steps.webp';
const kPorchStepsAspect = 1086 / 960;

/// Наскільки картина сходинок заходить на ґанок (частка ширини).
const kPorchStepsOverlap = 56 / 1086;

/// Земля нижче сходинок, якщо екран довший за картину.
const kPorchGround = Color(0xFF3A2812);

const kPorchDoormat = 'assets/friends/doormat.webp';

/// Пропорції картини ґанку (1086 × 1448).
const kPorchAspect = 1086 / 1448;

/// Колір балок над картиною (під панеллю з назвою) і дощок під нею.
const kPorchBeam = Color(0xFF3B1F0E);

/// Стріха над ґанком (PO 2026-12-19): крокви з гніздом ластівки під табличкою «Друзі». Обрізана там, де крокви лягають
/// на балку, — і накриває верх ґанку з обрізками крокв ([kPorchRoofSeam]), тож крокви стріхи стоять прямо на його балці.
const kPorchRoof = 'assets/friends/roof.webp';
const kPorchRoofAspect = 1086 / 333;

/// Частка висоти ґанку над його балкою (обрізки крокв), яку накриває стріха.
const kPorchRoofSeam = 62 / 1448;

/// Стріха на всю ширину; вища за малюнок (статус-бар на вузькому екрані) — зверху та сама темна стеля.
class PorchRoof extends StatelessWidget {
  const PorchRoof({super.key, required this.height});

  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: const DecoratedBox(
          decoration: BoxDecoration(
            color: kPorchBeam,
            image: DecorationImage(image: AssetImage(kPorchRoof), fit: BoxFit.fitWidth, alignment: Alignment.bottomCenter),
          ),
        ),
      );
}
const kPorchFloor = Color(0xFF5B3218);

/// Пара, світлячки — 15 кадрів/с на одному таймері (як спори в профілі).
final porchClock = FrameClock(15);

/// Річ на картині: місце (частки ширини й висоти картини) і пропорції картинки.
class PorchSpot {
  const PorchSpot(this.asset, {required this.left, required this.width, required this.aspect, this.top, this.bottom});

  final String asset;
  final double left;
  final double width;
  final double aspect;
  final double? top;
  final double? bottom;

  Rect rect(Size s) {
    final w = width * s.width, h = w / aspect;
    final t = top != null ? top! * s.height : bottom! * s.height - h;
    return Rect.fromLTWH(left * s.width, t, w, h);
  }
}

const kPorchBell = PorchSpot('assets/friends/bell.webp', left: 0.300, width: 0.118, aspect: 248 / 360, top: 0.122);
const kPorchLetters = PorchSpot('assets/friends/letters.webp', left: 0.430, width: 0.385, aspect: 640 / 303, top: 0.118);
const kPorchMailbox = PorchSpot('assets/friends/mailbox.webp', left: 0.300, width: 0.168, aspect: 324 / 380, top: 0.325);
const kPorchMailboxOpen = PorchSpot('assets/friends/mailbox_open.webp', left: 0.305, width: 0.156, aspect: 301 / 380, top: 0.325);
/// Мапа на стіні ґанку й на екрані «Точки від друзів» — одна річ, що перелітає між ними.
const kFriendsMapHero = 'friends-map';
const kPorchMap = PorchSpot('assets/friends/map.webp', left: 0.530, width: 0.265, aspect: 460 / 427, top: 0.300);
const kPorchMugs = PorchSpot('assets/friends/mugs.webp', left: 0.345, width: 0.170, aspect: 460 / 293, bottom: 0.690);

/// Стіл під кухлями й книгою гостей (частка висоти картини): до нього відкриваються панелі речей ґанку.
const kPorchTable = 0.705;
const kPorchGuestbook = PorchSpot('assets/friends/guestbook.webp', left: 0.640, width: 0.145, aspect: 340 / 380, bottom: 0.692);
const kPorchSignpost = PorchSpot('assets/friends/signpost.webp', left: 0.805, width: 0.195, aspect: 317 / 440, bottom: 0.845);
const kPorchChest = PorchSpot('assets/friends/chest.webp', left: 0.445, width: 0.150, aspect: 380 / 343, bottom: 0.838);

/// Двері (частки картини): дотик відчиняє їх — і відкривається «Запросити друга».
const kPorchDoor = Rect.fromLTRB(0.0, 0.15, 0.29, 0.81);

/// Ліхтар під балкою над стежкою і кіт перед дверима.
const _lantern = (left: 0.888, top: 0.072, width: 0.072);
/// Лінія лап кота — частка висоти сцени (місце на килимку — [kCatRooms]).
const _catGround = 0.975;

/// Вуличний килимок перед дверима — на ньому спить кіт. Лежить нижче ніжки лави й порогу дверей (ні на що не
/// налазить), на передній частині підлоги — вона продовжується на картині сходинок.
const _mat = (left: 0.0, bottom: 1.0, width: 0.536);

/// Смуга лісу праворуч — там увечері літають світлячки.
const _forest = Rect.fromLTRB(0.875, 0.20, 1.0, 0.84);

/// Найменша зона дотику (Android, UI-003).
const _minTap = 48.0;

class FriendsPorch extends StatefulWidget {
  const FriendsPorch({
    super.key,
    this.incoming = 0,
    this.outgoing = 0,
    this.blocked = 0,
    this.friends,
    this.floor = 0,
    this.floorChild,
    required this.onDoor,
    required this.onMailbox,
    required this.onLetters,
    required this.onGuestbook,
    required this.onMap,
    required this.onChest,
    required this.onSignpost,
    required this.onMugs,
    this.clock,
    this.onCatWake,
    this.cat = false,
  });

  /// Кота розбудили (третій дотик): подарунок спор; рядок — підпис над котом, коли подарунка немає.
  final Future<String?> Function(Offset at)? onCatWake;

  /// Чи тут може бути кіт (лише в акаунті — у гостя кота немає, PO 2026-12-17).
  final bool cat;

  final int incoming;
  final int outgoing;
  final int blocked;

  /// Скільки друзів (бирка біля кухлів); `null` — ще не відомо.
  final int? friends;

  /// Висота під ґанком — там сходинки на стежку (до низу екрана). Килимок і кіт лежать на передній частині
  /// підлоги, що вже на картині сходинок, тому ґанок і сходинки — одна сцена.
  final double floor;

  /// Що показати на сходинках (завантаження, помилка).
  final Widget? floorChild;

  /// Запросити друга: повертається, коли екран запрошення закрили (двері тоді зачиняються).
  final Future<void> Function() onDoor;
  final VoidCallback onMailbox;
  final VoidCallback onLetters;
  final VoidCallback onGuestbook;
  final VoidCallback onMap;
  final VoidCallback onChest;
  final VoidCallback onSignpost;

  /// Кухлі на лаві — мої друзі (PO 2026-12-15).
  final VoidCallback onMugs;

  /// Годинник для пори доби (ліхтар, світлячки) — для тестів і вітрини.
  final DateTime Function()? clock;

  @override
  State<FriendsPorch> createState() => _FriendsPorchState();
}

class _FriendsPorchState extends State<FriendsPorch> with TickerProviderStateMixin, FrameClockUser<FriendsPorch> {
  @override
  FrameClock get clock => porchClock;

  late final AnimationController _bell = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  /// Від дотику до кухлів пара на мить густішає.
  late final AnimationController _puff = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  bool _doorOpen = false;
  bool _entering = false;

  @override
  void initState() {
    super.initState();
    // нові запити — дзвіночок сам гойдається
    if (widget.incoming > 0) WidgetsBinding.instance.addPostFrameCallback((_) => _ring());
  }

  @override
  void didUpdateWidget(FriendsPorch old) {
    super.didUpdateWidget(old);
    if (widget.incoming > old.incoming) _ring();
  }

  @override
  void dispose() {
    _bell.dispose();
    _puff.dispose();
    super.dispose();
  }

  bool get _still => MediaQuery.disableAnimationsOf(context);

  void _ring() {
    if (!mounted || _still) return;
    _bell.forward(from: 0);
  }

  Future<void> _door() async {
    if (_entering) return;
    HapticFeedback.selectionClick();
    setState(() {
      _doorOpen = true;
      _entering = true;
    });
    if (_still) await _enter();
  }

  /// Двері відчинились (кінець переходу картини) — до екрана запрошення; назад — двері зачиняються.
  Future<void> _enter() async {
    await widget.onDoor();
    if (!mounted) return;
    setState(() {
      _doorOpen = false;
      _entering = false;
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth;
          final s = Size(w, w / kPorchAspect);
          final overlap = w * kPorchStepsOverlap;
          Rect frac(Rect r) => Rect.fromLTRB(r.left * s.width, r.top * s.height, r.right * s.width, r.bottom * s.height);
          final mugs = kPorchMugs.rect(s);
          final mailbox = (widget.incoming > 0 ? kPorchMailboxOpen : kPorchMailbox);
          return SizedBox(
            height: s.height + widget.floor,
            child: Stack(clipBehavior: Clip.hardEdge, children: [
            const Positioned.fill(child: ColoredBox(color: kPorchGround)),
            Positioned(left: 0, top: 0, width: w, height: s.height, child: const Image(image: AssetImage(kPorchClosed), fit: BoxFit.fill, gaplessPlayback: true)),
            Positioned(
              left: 0,
              top: 0,
              width: w,
              height: s.height,
              child: AnimatedOpacity(
                opacity: _doorOpen ? 1 : 0,
                duration: _still ? Duration.zero : const Duration(milliseconds: 260),
                onEnd: () {
                  if (_doorOpen && _entering && !_still) _enter();
                },
                child: const Image(image: AssetImage(kPorchOpen), fit: BoxFit.fill, gaplessPlayback: true),
              ),
            ),
            // сходинки на стежку: верхні рядки картини — плавний перехід із підлоги ґанку
            if (widget.floor > 0)
              Positioned(
                left: 0,
                top: s.height - overlap,
                width: w,
                height: w / kPorchStepsAspect,
                child: const ExcludeSemantics(child: Image(image: AssetImage(kPorchSteps), fit: BoxFit.fill)),
              ),
            Positioned(
              left: 0,
              right: 0,
              top: s.height,
              height: widget.floor,
              child: SizedBox(key: const ValueKey('porch-floor'), child: widget.floorChild == null ? null : Padding(padding: const EdgeInsets.all(16), child: widget.floorChild)),
            ),
            // світлячки над стежкою — лише ввечері й уночі
            CabinClock(
              clock: widget.clock,
              // удень — порожнє місце, але теж Positioned: не-Positioned дитина задавала б розмір усій сцені
              builder: (context, now) => cabinDayPartOf(now) == CabinDayPart.day
                  ? const Positioned(left: 0, top: 0, width: 0, height: 0, child: SizedBox.shrink())
                  : Positioned.fromRect(
                      rect: frac(_forest),
                      child: IgnorePointer(child: RepaintBoundary(child: CustomPaint(painter: _FirefliesPainter(porchClock)))),
                    ),
            ),
            _Thing(
              key: const ValueKey('porch-door'),
              rect: frac(kPorchDoor),
              label: 'Двері: запросити друга',
              onTap: _door,
              child: const SizedBox.expand(),
            ),
            // бирка на клямці: що за дверима
            Positioned(
              left: 0.05 * s.width,
              top: 0.548 * s.height,
              width: 0.22 * s.width,
              child: const IgnorePointer(
                child: ExcludeSemantics(
                  child: Align(alignment: Alignment.centerLeft, child: CabinTag(key: ValueKey('porch-door-tag'), label: 'Запросити', fontSize: 12, tilt: -0.06)),
                ),
              ),
            ),
            _Thing(
              key: const ValueKey('porch-letters'),
              rect: kPorchLetters.rect(s),
              label: widget.outgoing > 0 ? 'Надіслані запити: ${widget.outgoing}' : 'Надіслані запити',
              onTap: widget.onLetters,
              motion: _Motion.sway,
              child: Image.asset(kPorchLetters.asset, fit: BoxFit.contain),
            ),
            _Bell(rect: kPorchBell.rect(s), swing: _bell, onTap: _ring),
            _Thing(
              key: const ValueKey('porch-mailbox'),
              rect: mailbox.rect(s),
              label: widget.incoming > 0 ? 'Поштова скринька: нових запитів ${widget.incoming}' : 'Поштова скринька: запити в друзі',
              onTap: widget.onMailbox,
              child: Image.asset(mailbox.asset, fit: BoxFit.contain, gaplessPlayback: true),
            ),
            _Thing(
              key: const ValueKey('porch-map'),
              rect: kPorchMap.rect(s),
              label: 'Мапа: точки від друзів',
              onTap: widget.onMap,
              // мапа «перелітає» зі стіни ґанку на екран «Точки від друзів»
              child: Hero(tag: kFriendsMapHero, child: Image.asset(kPorchMap.asset, fit: BoxFit.contain)),
            ),
            if (widget.blocked > 0)
              _Thing(
                key: const ValueKey('porch-chest'),
                rect: kPorchChest.rect(s),
                label: 'Скриня: заблоковані (${widget.blocked})',
                onTap: widget.onChest,
                child: Image.asset(kPorchChest.asset, fit: BoxFit.contain),
              ),
            // пара — над кухлями, крізь неї видно стіну
            Positioned(
              left: mugs.left - mugs.width * 0.1,
              top: mugs.top - mugs.height * 1.55,
              width: mugs.width * 1.2,
              height: mugs.height * 1.85,
              child: IgnorePointer(
                child: RepaintBoundary(child: CustomPaint(painter: _SteamPainter(porchClock, _puff))),
              ),
            ),
            _Thing(
              key: const ValueKey('porch-mugs'),
              rect: mugs,
              label: widget.friends == null ? 'Кухлі: мої друзі' : 'Кухлі: мої друзі · ${widget.friends}',
              onTap: () {
                if (!_still) _puff.forward(from: 0);
                widget.onMugs();
              },
              child: Image.asset(kPorchMugs.asset, fit: BoxFit.contain),
            ),
            _Thing(
              key: const ValueKey('porch-guestbook'),
              rect: kPorchGuestbook.rect(s),
              label: 'Книга гостей: знайти друга за @ніком',
              onTap: widget.onGuestbook,
              child: Image.asset(kPorchGuestbook.asset, fit: BoxFit.contain),
            ),
            _Thing(
              key: const ValueKey('porch-signpost'),
              rect: kPorchSignpost.rect(s),
              label: 'Вказівник: групові походи — скоро',
              onTap: widget.onSignpost,
              motion: _Motion.sway,
              child: Image.asset(kPorchSignpost.asset, fit: BoxFit.contain),
            ),
            Positioned(
              left: _lantern.left * s.width,
              top: _lantern.top * s.height,
              width: _lantern.width * s.width,
              child: CabinClock(
                clock: widget.clock,
                builder: (context, now) => CabinLantern(lit: cabinDayPartOf(now) != CabinDayPart.day),
              ),
            ),
            Positioned(
              left: _mat.left * s.width,
              width: _mat.width * s.width,
              // від верху сцени: під ґанком ще сходинки, тож «низ» Stack — не низ ґанку
              top: _mat.bottom * s.height - _mat.width * s.width * 194 / 520,
              child: const IgnorePointer(
                child: ExcludeSemantics(child: AspectRatio(aspectRatio: 520 / 194, child: Image(image: AssetImage(kPorchDoormat), fit: BoxFit.contain))),
              ),
            ),
            if (widget.cat)
              Positioned.fill(
                child: CabinCatStage(
                  room: CatRoom.porch,
                  scale: s.width * kCatScale,
                  ground: _catGround * s.height,
                  onWake: widget.onCatWake,
                ),
              ),
            // бирки з кількістю — поверх речей
            if (widget.incoming > 0) _countTag(mailbox.rect(s), widget.incoming, 'porch-incoming-count'),
            if (widget.friends != null) _countTag(mugs, widget.friends!, 'porch-friends-count'),
            if (widget.outgoing > 0) _countTag(kPorchLetters.rect(s), widget.outgoing, 'porch-outgoing-count'),
          ]),
          );
        });

  Widget _countTag(Rect r, int n, String key) => Positioned(
        left: r.right - 22,
        top: r.bottom - 24,
        child: IgnorePointer(child: ExcludeSemantics(child: CabinTag(key: ValueKey(key), label: '$n', fontSize: 13, tilt: -0.08))),
      );
}

enum _Motion { pop, sway }

/// Річ-кнопка: від дотику підстрибує (або гойдається на мотузці) і тоді спрацьовує.
/// Зона дотику — щонайменше 48 × 48, навіть якщо річ на вузькому екрані менша.
class _Thing extends StatefulWidget {
  const _Thing({super.key, required this.rect, required this.label, required this.onTap, required this.child, this.motion = _Motion.pop});

  final Rect rect;
  final String label;
  final VoidCallback onTap;
  final Widget child;
  final _Motion motion;

  @override
  State<_Thing> createState() => _ThingState();
}

class _ThingState extends State<_Thing> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.rect;
    final hit = Rect.fromCenter(center: r.center, width: math.max(r.width, _minTap), height: math.max(r.height, _minTap));
    return Positioned.fromRect(
      rect: hit,
      child: Semantics(
        button: true,
        label: widget.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (!MediaQuery.disableAnimationsOf(context)) _a.forward(from: 0);
            widget.onTap();
          },
          child: ExcludeSemantics(
            child: Center(
              child: SizedBox(
                width: r.width,
                height: r.height,
                child: AnimatedBuilder(
                  animation: _a,
                  child: widget.child,
                  builder: (context, child) {
                    final t = _a.value;
                    if (t <= 0 || t >= 1) return child!;
                    if (widget.motion == _Motion.sway) {
                      return Transform.rotate(
                        angle: math.sin(t * math.pi * 4) * (1 - t) * 0.05,
                        alignment: Alignment.topCenter,
                        child: child,
                      );
                    }
                    return Transform.scale(scale: 1 + math.sin(t * math.pi) * 0.07, alignment: Alignment.bottomCenter, child: child);
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Дзвіночок на кронштейні: кронштейн нерухомий, сам дзвоник гойдається на кільці.
class _Bell extends StatelessWidget {
  const _Bell({required this.rect, required this.swing, required this.onTap});

  final Rect rect;
  final Animation<double> swing;
  final VoidCallback onTap;

  /// Точка підвісу (кільце) і межа рухомої частини — частки картинки.
  static const _pivot = Alignment(0.40, -0.64); // (0.70, 0.18)
  static const _moveLeft = 0.40, _moveTop = 0.215;

  @override
  Widget build(BuildContext context) {
    const img = Image(image: AssetImage('assets/friends/bell.webp'), fit: BoxFit.fill);
    return Positioned.fromRect(
      rect: rect,
      // прикраса — для екранного читача її немає
      child: ExcludeSemantics(
        child: GestureDetector(
          key: const ValueKey('porch-bell'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedBuilder(
            animation: swing,
            builder: (context, _) {
              final t = swing.value;
              final a = (t <= 0 || t >= 1) ? 0.0 : math.sin(t * math.pi * 6) * math.pow(1 - t, 1.4) * 0.16;
              return Stack(fit: StackFit.expand, children: [
                ClipPath(clipper: const _BellPart(moving: false, left: _moveLeft, top: _moveTop), child: img),
                Transform.rotate(
                  angle: a,
                  alignment: _pivot,
                  child: ClipPath(clipper: const _BellPart(moving: true, left: _moveLeft, top: _moveTop), child: img),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }
}

class _BellPart extends CustomClipper<Path> {
  const _BellPart({required this.moving, required this.left, required this.top});

  final bool moving;
  final double left;
  final double top;

  @override
  Path getClip(Size s) {
    final bell = Rect.fromLTRB(s.width * left, s.height * top, s.width, s.height);
    if (moving) return Path()..addRect(bell);
    return Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & s), Path()..addRect(bell));
  }

  @override
  bool shouldReclip(_BellPart old) => old.moving != moving || old.left != left || old.top != top;
}

/// Пара над кухлями: з кожного кухля — дві м'які кучеряві стрічки. Хвилі біжать знизу вгору, стрічка
/// розширюється й тане. Без розмиття: кожна стрічка — три накладені шари ліній (широкий прозорий,
/// середній, вузький густіший), тож краї виходять м'які.
class _SteamPainter extends CustomPainter {
  _SteamPainter(this.clock, this.puff) : super(repaint: Listenable.merge([clock, puff]));

  final FrameClock clock;
  final Animation<double> puff;

  /// Звідки йде пара (частки області малювання): передній і задній кухоль, ширина отвору.
  static const _mugs = [(x: 0.371, y: 0.975, w: 0.25, phase: 0.0), (x: 0.642, y: 0.885, w: 0.22, phase: 2.3)];

  /// Відрізків у стрічці.
  static const _steps = 22;

  /// Шари: товщина (частка ширини отвору) і густота.
  static const _layers = [(w: 0.30, a: 0.10), (w: 0.17, a: 0.20), (w: 0.08, a: 0.34)];

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final p = puff.value;
    final boost = (p <= 0 || p >= 1) ? 0.0 : math.sin(p * math.pi);
    final rise = size.height * (0.78 + boost * 0.18);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final m in _mugs) {
      final ox = m.x * size.width, oy = m.y * size.height, mw = m.w * size.width;
      for (var wisp = 0; wisp < 2; wisp++) {
        final ph = m.phase + wisp * 2.7;
        final side = wisp == 0 ? -0.16 : 0.18;
        // пара «дихає»: то густіша, то ледь видна — у кожної стрічки свій ритм
        final breath = 0.6 + 0.4 * math.sin(t * (0.55 + wisp * 0.17) + ph);
        Offset at(double h) {
          final wave = math.sin(h * math.pi * 2.6 - t * 1.7 + ph) * mw * 0.30 * (0.12 + h * 1.1);
          final drift = h * h * mw * 0.35 * math.sin(t * 0.23 + ph);
          return Offset(ox + mw * side * (1 - h) + wave + drift, oy - rise * h);
        }

        var prev = at(0);
        for (var i = 1; i <= _steps; i++) {
          final h = i / _steps;
          final next = at(h);
          // з'являється над напоєм, тане вгорі
          final fade = math.min(1.0, h / 0.14) * math.pow(1 - h, 1.6);
          final a = fade * breath * (1 + boost * 0.7);
          final grow = 1 + h * 1.8;
          for (final l in _layers) {
            line
              ..strokeWidth = mw * l.w * grow
              ..color = Color.fromRGBO(255, 250, 240, math.min(1.0, l.a * a));
            canvas.drawLine(prev, next, line);
          }
          prev = next;
        }
      }
    }
  }

  @override
  bool shouldRepaint(_SteamPainter old) => old.clock != clock || old.puff != puff;
}

/// Світлячки над стежкою: повільно пливуть, по черзі спалахують теплим жовто-зеленим.
class _FirefliesPainter extends CustomPainter {
  _FirefliesPainter(this.clock) : super(repaint: clock);

  final FrameClock clock;

  static final _flies = () {
    final r = math.Random(11);
    return [for (var i = 0; i < 12; i++) (x: r.nextDouble(), y: 0.1 + r.nextDouble() * 0.85, ph: r.nextDouble() * 6.28, sp: 0.25 + r.nextDouble() * 0.35)];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final glow = Paint();
    final core = Paint();
    for (final f in _flies) {
      final x = (f.x + math.sin(t * f.sp + f.ph) * 0.18) * size.width;
      final y = (f.y + math.cos(t * f.sp * 0.7 + f.ph) * 0.05) * size.height;
      final blink = math.max(0.0, math.sin(t * (0.8 + f.sp) + f.ph * 3));
      if (blink < 0.05) continue;
      final c = Offset(x, y);
      glow.shader = RadialGradient(colors: [
        Color.fromRGBO(236, 255, 140, 0.6 * blink),
        const Color.fromRGBO(220, 255, 120, 0),
      ]).createShader(Rect.fromCircle(center: c, radius: 9));
      canvas.drawCircle(c, 9, glow);
      core.color = Color.fromRGBO(255, 255, 200, 0.95 * blink);
      canvas.drawCircle(c, 1.8, core);
    }
  }

  @override
  bool shouldRepaint(_FirefliesPainter old) => old.clock != clock;
}
