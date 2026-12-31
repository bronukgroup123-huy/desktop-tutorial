import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:flutter_client/core/app_theme.dart';

/// Живі прикраси магазину (PO 2026-12-11): мотузка із сушеними травами та грибами — від дотику пучок
/// розгойдується, як справжній, і за мить заспокоюється; ліхтар, компас, листівки на прищіпках.
/// Товари стоять прямо на стіні майстерні (PO 2026-12-14, без фону панелей). Малюнки — PO (`assets/shop/wall/`).
///
/// Швидкість: на Impeller будь-яка анімація перемальовує весь кадр, тому полум'я ліхтаря оновлюється
/// не частіше ніж [kGlintFps] разів на секунду (рух повільний — різниці не видно), а мотузка
/// анімується лише кілька секунд після дотику. «Зменшити анімацію» — усе нерухоме.
/// Скільки разів на секунду оновлюється полум'я ліхтаря.
const kGlintFps = 15;

/// Годинник «живих» елементів магазину (PERF, PO 2026-12-11: стабільні 30–40 кадрів/с).
///
/// Раніше відблиски й полум'я ліхтаря їхали на тікерах: тікер просить кадр на кожну вертикальну
/// розгортку (60/с), і кожен такий кадр телефон заново малював увесь екран (Impeller нічого не
/// кешує між кадрами), навіть коли фаза відблиску не мінялась. Тут — один таймер на всіх: кадр
/// просимо лише тоді, коли час справді зробив крок ([fps] разів на секунду), і всі панелі
/// оновлюються в тому самому кадрі. Таймер іде, лише поки є хоч один глядач ([attach]).
class FrameClock extends ChangeNotifier with WidgetsBindingObserver implements ValueListenable<double> {
  FrameClock(this.fps);

  final int fps;
  Timer? _timer;
  int _ticks = 0;
  int _users = 0;
  int _held = 0;

  /// Час у секундах, крок — 1/[fps].
  @override
  double get value => _ticks / fps;

  /// Чи йде зараз (для тестів).
  bool get isRunning => _timer != null;

  /// Завмерти на ≈1/6 с — кличуть на кожен рух списку: поки гортають, прикраси не забирають час у
  /// самого гортання. Стан сам спливає, тож годинник не може «застрягти».
  void hold() => _held = math.max(2, fps ~/ 6);

  void attach() {
    if (_users++ > 0) return;
    WidgetsBinding.instance.addObserver(this);
    _updateTimer(WidgetsBinding.instance.lifecycleState);
  }

  // Decorative animations only. Background location, alert delivery, SOS and
  // other domain timers never use this clock; their schedules remain unchanged.
  void _updateTimer(AppLifecycleState? state) {
    final run = _users > 0 &&
        (state == null || state == AppLifecycleState.resumed);
    if (run && _timer == null) {
      _timer = Timer.periodic(Duration(microseconds: 1000000 ~/ fps), (_) {
        // стоїть і сам час: рух продовжиться з того самого місця, без стрибка
        if (_held > 0) {
          _held--;
          return;
        }
        _ticks++;
        notifyListeners();
      });
    } else if (!run) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _updateTimer(state);

  void detach() {
    if (_users == 0 || --_users > 0) return;
    WidgetsBinding.instance.removeObserver(this);
    _updateTimer(null);
  }

  @override
  void dispose() {
    if (_users > 0) WidgetsBinding.instance.removeObserver(this);
    _users = 0;
    _updateTimer(null);
    super.dispose();
  }
}

/// Спільний годинник полум'я ліхтаря — усі живі елементи магазину в тих самих кадрах.
final shopGlintClock = FrameClock(kGlintFps);

/// Підписка стану на [FrameClock]: годинник іде, лише поки віджет на видимому екрані
/// ([TickerMode]), його екран — верхній (поверх нічого не відкрито) і не ввімкнено «зменшити анімацію».
mixin FrameClockUser<T extends StatefulWidget> on State<T> {
  FrameClock get clock;
  bool _attached = false;

  /// Чи віджет зараз «живий» (годинник для нього йде).
  bool get clockAttached => _attached;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // поверх відкрита картка товару чи діалог — стіна під затемненням стоїть: кадри йдуть лише
    // на те, що зверху (фото в картці)
    final run = TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (run == _attached) return;
    _attached = run;
    run ? clock.attach() : clock.detach();
  }

  @override
  void dispose() {
    if (_attached) clock.detach();
    _attached = false;
    super.dispose();
  }
}

/// Поки щось усередині [child] гортають, [clock] стоїть (PO 2026-12-31: «Прогноз» з анімацією гортався
/// гірше, ніж без неї).
class HoldClockOnScroll extends StatelessWidget {
  const HoldClockOnScroll({super.key, required this.clock, required this.child});

  final FrameClock clock;
  final Widget child;

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollNotification>(
        onNotification: (_) {
          clock.hold();
          return false;
        },
        child: child,
      );
}

/// Фаза циклу [period] на [clock] для одного віджета ([context]) — для анімацій у прокручуваних
/// списках («Прогноз», PO 2026-12-23). Кадр просимо, лише коли віджет справді на екрані: прокрутили
/// за край — годинник іде, а перемальовувань немає. З [cycles] — лише стільки циклів від [restart],
/// потім стоїть у спокої ([rest]). [value] — частка циклу 0…1.
class OnScreenPhase extends ChangeNotifier implements ValueListenable<double> {
  OnScreenPhase(this.clock, this.context, {required this.period, this.cycles, this.rest = 0}) : _value = rest;

  final FrameClock clock;
  final BuildContext context;
  final Duration period;
  final int? cycles;
  final double rest;

  double _start = 0;
  double _value;
  bool _done = false;
  bool _listening = false;

  @override
  double get value => _value;

  /// Чи цикли вже скінчились (лише з [cycles]).
  bool get done => _done;

  double get _periodS => period.inMicroseconds / 1e6;

  /// Слухати [clock] (годинник іде, лише поки його хтось [FrameClock.attach]).
  void listen() {
    if (_listening) return;
    _listening = true;
    clock.addListener(_tick);
  }

  /// Почати цикли наново (новий день, дотик).
  void restart() {
    _start = clock.value;
    _done = false;
    if (_value != rest) {
      _value = rest;
      notifyListeners();
    }
  }

  /// Зупинити в спокої ([rest]) до наступного [restart].
  void halt() {
    _done = true;
    if (_value != rest) {
      _value = rest;
      notifyListeners();
    }
  }

  bool _onScreen() {
    final el = context as Element;
    if (!el.mounted) return false;
    final box = el.renderObject;
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final r = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
    final view = View.of(context);
    return r.overlaps(Offset.zero & (view.physicalSize / view.devicePixelRatio));
  }

  void _tick() {
    if (_done) return;
    final elapsed = clock.value - _start;
    if (cycles != null && elapsed >= cycles! * _periodS) {
      _done = true;
      _value = rest;
      notifyListeners();
      return;
    }
    if (!_onScreen()) return;
    _value = (elapsed / _periodS + rest) % 1;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_listening) clock.removeListener(_tick);
    super.dispose();
  }
}

/// Річ на мотузці (пучок, листівка): картинка, де точка підвісу (петля, прищіпка) — частка ширини
/// зверху, і пропорції.
class ShopBundle {
  const ShopBundle(this.name, {required this.pivotX, required this.aspect, String? asset}) : _asset = asset;

  final String name;
  final double pivotX;
  final double aspect;
  final String? _asset;

  String get asset => _asset ?? 'assets/shop/wall/bundle_$name.webp';
}

const kShopBundles = [
  ShopBundle('lavender', pivotX: 0.516, aspect: 202 / 420),
  ShopBundle('yarrow', pivotX: 0.403, aspect: 188 / 420),
  ShopBundle('porcini', pivotX: 0.462, aspect: 132 / 420),
  ShopBundle('mint', pivotX: 0.477, aspect: 179 / 420),
  ShopBundle('chamomile', pivotX: 0.487, aspect: 207 / 420),
  ShopBundle('thyme', pivotX: 0.537, aspect: 172 / 420),
  ShopBundle('chanterelle', pivotX: 0.474, aspect: 180 / 420),
];

/// Листівки на прищіпках — живі елементи панелі «Листівки» (малюнки PO 2026-12-11).
const kShopPostcards = [
  ShopBundle('porcini', pivotX: 0.483, aspect: 180 / 293, asset: 'assets/shop/wall/card_porcini.webp'),
  ShopBundle('forest', pivotX: 0.487, aspect: 182 / 294, asset: 'assets/shop/wall/card_forest.webp'),
  ShopBundle('oak', pivotX: 0.49, aspect: 182 / 295, asset: 'assets/shop/wall/card_oak.webp'),
];

/// Як річ розгойдується від дотику: амплітуда (рад), період і час згасання (с), частка для сусідів.
class SwingStyle {
  const SwingStyle({required this.amplitude, required this.period, required this.decay, this.neighbour = 0.3});

  final double amplitude;
  final double period;
  final double decay;
  final double neighbour;

  double angle(double amplitude, double t) => swingAngle(amplitude, t, period: period, decay: decay);
}

/// Легкий пучок трав.
const kBundleSwing = SwingStyle(amplitude: 0.26, period: 0.9, decay: 0.55);

/// Листівка на прищіпці: легша й ширша — тріпоче швидше, сусідні відгукуються сильніше.
const kCardSwing = SwingStyle(amplitude: 0.2, period: 0.7, decay: 0.6, neighbour: 0.4);

/// Важкий кований ліхтар: гойдається повільно й довго.
const kLanternSwing = SwingStyle(amplitude: 0.16, period: 1.35, decay: 1.2, neighbour: 0);

/// Згасаюче коливання: кут (радіани) через [t] с після поштовху з амплітудою [amplitude].
/// Типово період ≈ 0,9 с, за ≈ 2 с майже стихає — як легкий пучок на нитці.
double swingAngle(double amplitude, double t, {double period = 0.9, double decay = 0.55}) {
  if (t < 0) return 0;
  return amplitude * math.exp(-t / decay) * math.sin(2 * math.pi * t / period);
}

/// Назва групи, випалена на стіні майстерні (пірографія, PO 2026-12-14): темні обвуглені літери з
/// рудуватим підпалом довкола, а дерево під написом ледь зачищене, світліше — щоб напис читався на
/// темних дошках. Без розмиття: підпал — зсунуті копії, зачищене місце — радіальний градієнт.
/// Статичне: малюється раз і кешується разом із групою.
class BurnedTitle extends StatelessWidget {
  const BurnedTitle(this.text, {super.key});

  final String text;

  static const _style = TextStyle(
    fontFamily: AppTheme.serif,
    fontSize: 20,
    fontWeight: FontWeight.w900,
    letterSpacing: 0.6,
    height: 1.2,
  );

  @override
  Widget build(BuildContext context) {
    Widget layer(Color c, {Offset shift = Offset.zero}) => Transform.translate(
          offset: shift,
          child: Text(text, textAlign: TextAlign.center, style: _style.copyWith(color: c)),
        );
    return Semantics(
      header: true,
      label: text,
      excludeSemantics: true,
      child: DecoratedBox(
        // зачищене світле дерево під написом
        // еліпс на всю ширину напису: коло градієнта розтягнуте по горизонталі
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            radius: 0.5,
            colors: [Color(0xB3F2CB92), Color(0x8CE8B97A), Color(0x00D49A5A)],
            stops: [0, 0.6, 1],
            transform: _StretchToWidth(),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          child: Stack(
            alignment: Alignment.center,
            children: [
              // рудуватий підпал — ширше
              for (final d in const [Offset(-2.2, 0), Offset(2.2, 0), Offset(0, -2.2), Offset(0, 2.2)])
                layer(const Color(0x40A0501A), shift: d),
              // обвуглений край — щільніше
              for (final d in const [Offset(-1.1, 0), Offset(1.1, 0), Offset(0, -1.1), Offset(0, 1.1)])
                layer(const Color(0x8C3A1806), shift: d),
              // сам напис — випалений до чорноти
              layer(const Color(0xF2160803)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Розтягує радіальний градієнт по горизонталі на всю ширину прямокутника (коло → еліпс).
class _StretchToWidth extends GradientTransform {
  const _StretchToWidth();

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final c = bounds.center;
    final k = bounds.height == 0 ? 1.0 : bounds.width / bounds.height;
    return Matrix4.identity()
      ..translateByDouble(c.dx, c.dy, 0, 1)
      ..scaleByDouble(k, 1, 1, 1)
      ..translateByDouble(-c.dx, -c.dy, 0, 1);
  }
}

/// Полиця на стіні магазину: дубова дошка в тон дощок майстерні — світла верхня площина, торець,
/// два коване кронштейни й м'яка тінь на стіні. Малюється кодом (без картинок і без розмиття —
/// на Impeller розмиття перемальовується щокадру під час прокрутки).
class PineWallShelf extends StatelessWidget {
  const PineWallShelf({super.key});

  static const height = 26.0;

  @override
  Widget build(BuildContext context) =>
      const SizedBox(height: height, width: double.infinity, child: CustomPaint(painter: PineShelfPainter()));
}

class PineShelfPainter extends CustomPainter {
  const PineShelfPainter();

  static const top = 5.0; // верхня площина (видно згори)
  static const front = 8.0; // торець

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    // тінь на стіні під полицею
    canvas.drawRect(
      Rect.fromLTWH(2, top + front, w - 4, 12),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x802A1405), Color(0x002A1405)],
        ).createShader(Rect.fromLTWH(0, top + front, w, 12)),
    );
    // кронштейни: темне коване залізо, трикутна косинка
    for (final x in [w * 0.12, w * 0.88]) {
      final path = Path()
        ..moveTo(x - 2, top + front)
        ..lineTo(x + 2, top + front)
        ..lineTo(x + 2, top + front + 12)
        ..lineTo(x - 2, top + front + 12)
        ..close()
        ..moveTo(x + 2, top + front)
        ..lineTo(x + 9, top + front)
        ..lineTo(x + 2, top + front + 8)
        ..close();
      canvas.drawPath(path, Paint()..color = const Color(0xFF4A3526));
    }
    // верхня площина — світла, із ледь помітним перспективним звуженням
    final topPath = Path()
      ..moveTo(4, 0)
      ..lineTo(w - 4, 0)
      ..lineTo(w, top)
      ..lineTo(0, top)
      ..close();
    canvas.drawPath(
      topPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFD9A066), Color(0xFFB97A3E)],
        ).createShader(Rect.fromLTWH(0, 0, w, top)),
    );
    // торець
    final edge = Rect.fromLTWH(0, top, w, front);
    canvas.drawRRect(
      RRect.fromRectAndCorners(edge, bottomLeft: const Radius.circular(2), bottomRight: const Radius.circular(2)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF8A4F22), Color(0xFF6A3814)],
        ).createShader(edge),
    );
    // світла кромка між площиною й торцем і тонкі волокна на торці
    canvas.drawLine(Offset(0, top), Offset(w, top), Paint()
      ..color = const Color(0xCCFFEBC4)
      ..strokeWidth = 1);
    final grain = Paint()
      ..color = const Color(0x268A5A2B)
      ..strokeWidth = 0.8;
    canvas.drawLine(Offset(w * 0.05, top + 3), Offset(w * 0.45, top + 3.4), grain);
    canvas.drawLine(Offset(w * 0.52, top + 5.2), Offset(w * 0.93, top + 4.8), grain);
  }

  @override
  bool shouldRepaint(PineShelfPainter oldDelegate) => false;
}

/// Мотузка з речами на всю ширину (пучки трав, листівки на прищіпках): дотик розгойдує річ,
/// сусідні ледь відгукуються — мотузка спільна.
class ShopGarland extends StatefulWidget {
  const ShopGarland({
    super.key,
    this.height = 150,
    this.items = kShopBundles,
    this.style = kBundleSwing,
    this.grip = 3,
    this.keyPrefix = 'shop-bundle',
  });

  final double height;
  final List<ShopBundle> items;
  final SwingStyle style;

  /// На скільки точка підвісу вище мотузки (прищіпка тримає мотузку серединкою).
  final double grip;

  /// Ключі речей: `<keyPrefix>-<name>` (для тестів).
  final String keyPrefix;

  @override
  State<ShopGarland> createState() => ShopGarlandState();
}

class ShopGarlandState extends State<ShopGarland> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);

  /// Час (с) з кадрів тікера: між запусками накопичується в [_offset]. Не Stopwatch —
  /// щоб у тестах час ішов разом із `pump`.
  double _offset = 0, _elapsed = 0;

  /// Поштовхи: (пучок, коли, амплітуда).
  final List<(int, double, double)> _pushes = [];

  double get _now => _offset + _elapsed;

  /// Поточний кут пучка [i] (для тестів).
  double angleOf(int i) {
    final now = _now;
    var a = 0.0;
    for (final (b, at, amp) in _pushes) {
      if (b == i) a += widget.style.angle(amp, now - at);
    }
    return a;
  }

  void _tick(Duration elapsed) {
    _elapsed = elapsed.inMicroseconds / 1e6;
    final now = _now;
    _pushes.removeWhere((p) => now - p.$2 > 3);
    if (_pushes.isEmpty) {
      _ticker.stop();
      _offset = now;
      _elapsed = 0;
    }
    setState(() {});
  }

  /// Чи анімується зараз мотузка (для тестів).
  bool get isSwinging => _ticker.isActive;

  /// Торкнулися пучка [i] з боку [fromLeft]: штовхає його в протилежний бік.
  void push(int i, {required bool fromLeft}) {
    HapticFeedback.selectionClick();
    if (MediaQuery.disableAnimationsOf(context)) return;
    final now = _now;
    final amp = fromLeft ? -widget.style.amplitude : widget.style.amplitude; // кут > 0 — низ речі йде ліворуч
    _pushes.add((i, now, amp));
    // мотузка спільна — сусіди ледь хитаються трохи згодом
    for (final n in [i - 1, i + 1]) {
      if (n >= 0 && n < widget.items.length && widget.style.neighbour > 0) {
        _pushes.add((n, now + 0.12, amp * widget.style.neighbour));
      }
    }
    if (!_ticker.isActive) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          const margin = 10.0, sag = 16.0, ropeTop = 10.0;
          double ropeY(double x) {
            final u = ((x - margin) / (w - 2 * margin)).clamp(0.0, 1.0);
            return ropeTop + sag * 4 * u * (1 - u);
          }

          final n = widget.items.length;
          final bundleH = widget.height - ropeTop - sag - 4;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              // мотузка лише малюється: дотики приймають самі пучки, решта проходить далі
              Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _RopePainter(margin: margin, ropeY: ropeY)))),
              for (var i = 0; i < n; i++)
                () {
                  final b = widget.items[i];
                  final x = margin + (w - 2 * margin) * (i + 0.5) / n;
                  final bw = bundleH * b.aspect;
                  return Positioned(
                    key: ValueKey('${widget.keyPrefix}-${b.name}'),
                    left: x - b.pivotX * bw,
                    top: ropeY(x) - widget.grip,
                    width: bw,
                    height: bundleH,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) => push(i, fromLeft: d.localPosition.dx < b.pivotX * bw),
                      child: Transform.rotate(
                        angle: angleOf(i),
                        alignment: Alignment(b.pivotX * 2 - 1, -1),
                        child: Image.asset(
                          b.asset,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.medium,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
                  );
                }(),
            ],
          );
        }),
      ),
    );
  }
}

class _RopePainter extends CustomPainter {
  _RopePainter({required this.margin, required this.ropeY});

  final double margin;
  final double Function(double x) ropeY;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..moveTo(margin, ropeY(margin));
    for (var x = margin; x <= size.width - margin; x += 6) {
      path.lineTo(x, ropeY(x));
    }
    path.lineTo(size.width - margin, ropeY(size.width - margin));
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = const Color(0x33000000)
          ..strokeCap = StrokeCap.round);
    canvas.drawPath(
        path.shift(const Offset(0, -1)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..color = const Color(0xFFB08550)
          ..strokeCap = StrokeCap.round);
    // цвяхи на кінцях
    for (final x in [margin, size.width - margin]) {
      canvas.drawCircle(Offset(x, ropeY(x)), 4.5, Paint()..color = const Color(0xFF5B3A1E));
      canvas.drawCircle(Offset(x - 1.2, ropeY(x) - 1.2), 1.6, Paint()..color = const Color(0x88FFFFFF));
    }
  }

  @override
  bool shouldRepaint(_RopePainter oldDelegate) => false;
}

/// Кований ліхтар на цвяху посередині панелі (малюнок PO 2026-12-11): свічка м'яко мерехтить і
/// кидає тепле світло на дошки; дотик — ліхтар повільно гойдається, світло ходить разом із ним.
/// Мерехтіння — 15 разів/с у тих самих кадрах, що й відблиски; гойдання — лише після дотику.
class ShopLantern extends StatefulWidget {
  const ShopLantern({super.key, this.height = 130});

  final double height;

  static const asset = 'assets/shop/wall/lantern_lit.webp';
  static const aspect = 154 / 387;

  /// Де свічка на малюнку (частки ширини й висоти).
  static const flame = Offset(0.5, 0.66);

  @override
  State<ShopLantern> createState() => ShopLanternState();
}

class ShopLanternState extends State<ShopLantern> with SingleTickerProviderStateMixin, FrameClockUser {
  /// Тікер — лише на час гойдання після дотику; полум'я — від спільного годинника.
  late final Ticker _ticker = createTicker(_tick);
  late final _flicker = _Flicker(shopGlintClock);
  double? _pushedAt;
  double _amp = 0;
  double _now = 0;
  bool _still = false;

  @override
  FrameClock get clock => shopGlintClock;

  /// Поточний кут ліхтаря (для тестів).
  double get angle => _pushedAt == null ? 0 : kLanternSwing.angle(_amp, _now - _pushedAt!);

  /// Чи гойдається зараз (для тестів).
  bool get isSwinging => _pushedAt != null;

  void _tick(Duration elapsed) {
    _now = elapsed.inMicroseconds / 1e6;
    if (_pushedAt != null && _now - _pushedAt! > 5) {
      _pushedAt = null;
      _ticker.stop();
    }
    setState(() {}); // гойдання — щокадру, поки гойдається
  }

  void push({required bool fromLeft}) {
    HapticFeedback.selectionClick();
    if (_still) return;
    _amp = fromLeft ? -kLanternSwing.amplitude : kLanternSwing.amplitude;
    if (!_ticker.isActive) {
      _now = 0;
      _ticker.start();
    }
    _pushedAt = _now;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still && _ticker.isActive) {
      _ticker.stop();
      _pushedAt = null;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const nailY = 12.0;
    final h = widget.height - nailY - 4;
    final w = h * ShopLantern.aspect;
    final a = angle;
    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        child: LayoutBuilder(builder: (context, box) {
          final pivot = Offset(box.maxWidth / 2, nailY);
          // свічка після повороту навколо цвяха — звідти й світло на дошках
          final rel = Offset((ShopLantern.flame.dx - 0.5) * w, ShopLantern.flame.dy * h);
          final flame = pivot +
              Offset(rel.dx * math.cos(a) - rel.dy * math.sin(a), rel.dx * math.sin(a) + rel.dy * math.cos(a));
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: IgnorePointer(child: CustomPaint(painter: LanternGlowPainter(flame, _flicker, still: _still))),
              ),
              Positioned.fill(child: CustomPaint(painter: _NailPainter(pivot))),
              Positioned(
                key: const ValueKey('shop-lantern'),
                left: pivot.dx - w / 2,
                top: nailY - 2,
                width: w,
                height: h,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => push(fromLeft: d.localPosition.dx < w / 2),
                  child: Transform.rotate(
                    angle: a,
                    alignment: Alignment.topCenter,
                    child: Image.asset(ShopLantern.asset,
                        fit: BoxFit.contain, filterQuality: FilterQuality.medium, excludeFromSemantics: true),
                  ),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}

/// «Живе» полум'я зі спільного годинника: кілька несумірних хвиль, без випадковості
/// (однакове в тестах), 0..1.
class _Flicker implements ValueListenable<double> {
  _Flicker(this.clock);

  final FrameClock clock;

  @override
  double get value {
    final t = clock.value;
    return 0.5 + 0.25 * math.sin(t * 7.3) + 0.15 * math.sin(t * 13.1 + 1.3) + 0.1 * math.sin(t * 23.7 + 0.4);
  }

  @override
  void addListener(VoidCallback listener) => clock.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => clock.removeListener(listener);
}

/// Тепле світло свічки на дошках: м'яка радіальна пляма, що «дихає» з полум'ям.
class LanternGlowPainter extends CustomPainter {
  LanternGlowPainter(this.flame, this.flicker, {this.still = false}) : super(repaint: flicker);

  final Offset flame;
  final ValueListenable<double> flicker;
  final bool still;

  @override
  void paint(Canvas canvas, Size size) {
    final f = still ? 0.5 : flicker.value.clamp(0.0, 1.0);
    final r = 64.0 + 8 * f;
    final rect = Rect.fromCircle(center: flame, radius: r);
    canvas.drawCircle(
      flame,
      r,
      Paint()
        ..shader = RadialGradient(colors: [
          const Color(0xFFFFC46A).withValues(alpha: 0.30 + 0.12 * f),
          const Color(0xFFFFC46A).withValues(alpha: 0.10 + 0.04 * f),
          const Color(0x00FFC46A),
        ], stops: const [0, 0.45, 1]).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(LanternGlowPainter oldDelegate) => oldDelegate.flame != flame || oldDelegate.still != still;
}

class _NailPainter extends CustomPainter {
  _NailPainter(this.at);

  final Offset at;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(at.translate(1, 1.5), 4.5, Paint()..color = const Color(0x33000000));
    canvas.drawCircle(at, 4.5, Paint()..color = const Color(0xFF5B3A1E));
    canvas.drawCircle(at.translate(-1.2, -1.2), 1.6, Paint()..color = const Color(0x88FFFFFF));
  }

  @override
  bool shouldRepaint(_NailPainter oldDelegate) => oldDelegate.at != at;
}

/// Кишеньковий компас на цвяху посередині панелі «Значок моїх точок» (малюнок PO 2026-12-11):
/// дотик — компас гойдається, а стрілка, як справжня, крутиться навколо півночі й заспокоюється.
/// Стрілка весь час показує на північ «у світі»: коли корпус хилиться, вона лишається на місці.
/// Без дотику — нерухомий (тікер працює лише кілька секунд після дотику).
class ShopCompass extends StatefulWidget {
  const ShopCompass({super.key, this.height = 165});

  final double height;

  static const bodyAsset = 'assets/shop/wall/compass_body.webp';
  static const needleAsset = 'assets/shop/wall/compass_needle.webp';
  static const capAsset = 'assets/shop/wall/compass_cap.webp';
  static const aspect = 240 / 480;

  /// Вісь стрілки на корпусі, розмір стрілки й ковпачка — частки корпусу; вісь на стрілці — частки стрілки.
  static const pivot = Offset(0.509, 0.738);
  static const needleSize = Size(0.1186, 0.2727);
  static const needlePivot = Offset(0.488, 0.518);
  static const capSize = 0.1172;

  @override
  State<ShopCompass> createState() => ShopCompassState();
}

/// Корпус гойдається легше за ліхтар; стрілка після поштовху розгойдується широко й довше.
const kCompassSwing = SwingStyle(amplitude: 0.14, period: 1.1, decay: 0.9, neighbour: 0);
const kNeedleSwing = SwingStyle(amplitude: 1.4, period: 0.85, decay: 0.8, neighbour: 0);

class ShopCompassState extends State<ShopCompass> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  double _elapsed = 0;
  double? _pushedAt;
  double _amp = 0;

  /// Кут корпусу й стрілки відносно корпусу (для тестів).
  double get bodyAngle => _pushedAt == null ? 0 : kCompassSwing.angle(_amp, _elapsed - _pushedAt!);
  double get needleAngle {
    if (_pushedAt == null) return 0;
    final t = _elapsed - _pushedAt!;
    // стрілка тримає північ (−кут корпусу) і сама коливається навколо неї
    return -bodyAngle + kNeedleSwing.angle(_amp.sign * kNeedleSwing.amplitude, t + 0.05);
  }

  bool get isSwinging => _pushedAt != null;

  void _tick(Duration elapsed) {
    _elapsed = elapsed.inMicroseconds / 1e6;
    if (_pushedAt != null && _elapsed - _pushedAt! > 5) {
      _pushedAt = null;
      _ticker.stop();
    }
    setState(() {});
  }

  void push({required bool fromLeft}) {
    HapticFeedback.selectionClick();
    if (MediaQuery.disableAnimationsOf(context)) return;
    _amp = fromLeft ? -kCompassSwing.amplitude : kCompassSwing.amplitude;
    if (!_ticker.isActive) {
      _elapsed = 0;
      _ticker.start();
    }
    _pushedAt = _elapsed;
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const nailY = 12.0;
    final h = widget.height - nailY - 4;
    final w = h * ShopCompass.aspect;
    final pivot = Offset(w * ShopCompass.pivot.dx, h * ShopCompass.pivot.dy);
    final nw = w * ShopCompass.needleSize.width, nh = h * ShopCompass.needleSize.height;
    final cap = w * ShopCompass.capSize;
    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        child: LayoutBuilder(builder: (context, box) {
          final nail = Offset(box.maxWidth / 2, nailY);
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(child: CustomPaint(painter: _NailPainter(nail))),
              Positioned(
                key: const ValueKey('shop-compass'),
                left: nail.dx - w / 2,
                top: nailY - 2,
                width: w,
                height: h,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => push(fromLeft: d.localPosition.dx < w / 2),
                  child: Transform.rotate(
                    angle: bodyAngle,
                    alignment: Alignment.topCenter,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: Image.asset(ShopCompass.bodyAsset,
                              fit: BoxFit.fill, filterQuality: FilterQuality.medium, excludeFromSemantics: true),
                        ),
                        Positioned(
                          left: pivot.dx - nw * ShopCompass.needlePivot.dx,
                          top: pivot.dy - nh * ShopCompass.needlePivot.dy,
                          width: nw,
                          height: nh,
                          child: Transform.rotate(
                            angle: needleAngle,
                            alignment: Alignment(ShopCompass.needlePivot.dx * 2 - 1, ShopCompass.needlePivot.dy * 2 - 1),
                            child: Image.asset(ShopCompass.needleAsset,
                                key: const ValueKey('shop-compass-needle'),
                                fit: BoxFit.fill,
                                filterQuality: FilterQuality.medium,
                                excludeFromSemantics: true),
                          ),
                        ),
                        // ковпачок осі — над стрілкою
                        Positioned(
                          left: pivot.dx - cap / 2,
                          top: pivot.dy - cap / 2,
                          width: cap,
                          height: cap,
                          child: Image.asset(ShopCompass.capAsset,
                              fit: BoxFit.fill, filterQuality: FilterQuality.medium, excludeFromSemantics: true),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}
