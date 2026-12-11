import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:flutter_client/core/app_theme.dart';

/// «Жива» стіна магазину (PO 2026-12-11): світлі соснові дошки з сонячними відблисками, що
/// повільно «дихають», і мотузка із сушеними травами та грибами — від дотику пучок
/// розгойдується, як справжній, і за мить заспокоюється. Малюнки — PO (`assets/shop/wall/`).
///
/// Швидкість: на Impeller будь-яка анімація перемальовує весь кадр, тому відблиски оновлюються
/// не частіше ніж [kGlintFps] разів на секунду (рух повільний — різниці не видно), а мотузка
/// анімується лише кілька секунд після дотику. «Зменшити анімацію» — усе нерухоме.
const kShopWallAsset = 'assets/shop/wall/shop_wall.webp';

/// Колір дошок — поки картинка розкодовується, і під нею.
const kShopWallColor = Color(0xFFE6C994);

/// Скільки разів на секунду оновлюються відблиски.
const kGlintFps = 15;

/// Годинник «живих» елементів магазину (PERF, PO 2026-12-11: стабільні 30–40 кадрів/с).
///
/// Раніше відблиски й полум'я ліхтаря їхали на тікерах: тікер просить кадр на кожну вертикальну
/// розгортку (60/с), і кожен такий кадр телефон заново малював увесь екран (Impeller нічого не
/// кешує між кадрами), навіть коли фаза відблиску не мінялась. Тут — один таймер на всіх: кадр
/// просимо лише тоді, коли час справді зробив крок ([fps] разів на секунду), і всі панелі
/// оновлюються в тому самому кадрі. Таймер іде, лише поки є хоч один глядач ([attach]).
class FrameClock extends ChangeNotifier implements ValueListenable<double> {
  FrameClock(this.fps);

  final int fps;
  Timer? _timer;
  int _ticks = 0;
  int _users = 0;

  /// Час у секундах, крок — 1/[fps].
  @override
  double get value => _ticks / fps;

  /// Чи йде зараз (для тестів).
  bool get isRunning => _timer != null;

  void attach() {
    if (_users++ > 0) return;
    _timer = Timer.periodic(Duration(microseconds: 1000000 ~/ fps), (_) {
      _ticks++;
      notifyListeners();
    });
  }

  void detach() {
    if (_users == 0 || --_users > 0) return;
    _timer?.cancel();
    _timer = null;
  }
}

/// Спільний годинник відблисків і полум'я — усі панелі магазину в тих самих кадрах.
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

/// Панель однієї групи товарів: власний шматок стіни (малюнок майже в оригінальному масштабі —
/// на ширину панелі, без розтягування на весь магазин), над ним — живі елементи групи [top]
/// (напр. мотузка з пучками), далі вміст [child]. Кожна група — окрема панель, тож кожній можна дати
/// свої анімовані прикраси.
class ShopWallPanel extends StatelessWidget {
  const ShopWallPanel({super.key, this.top, required this.child});

  final Widget? top;
  final Widget child;

  static const radius = 16.0;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(radius)),
        boxShadow: [BoxShadow(color: Color(0x2E3E2410), offset: Offset(0, 3))],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(radius)),
        child: Stack(
          children: [
            const Positioned.fill(child: ShopWall()),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (top != null) top!,
                Padding(padding: EdgeInsets.fromLTRB(12, top == null ? 40 : 2, 12, 4), child: child),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Шматок стіни з відблисками на всю панель. Малюнок — на ширину панелі (≈ 1:1 на телефоні,
/// без розтягування) і «підлаштовується» під висоту, як справжня стіна: угорі завжди дубове листя,
/// унизу — мох у кутах, а посередині стільки дощок, скільки треба ([WallPainter]).
class ShopWall extends StatefulWidget {
  const ShopWall({super.key});

  @override
  State<ShopWall> createState() => _ShopWallState();
}

class _ShopWallState extends State<ShopWall> {
  ImageStream? _stream;
  ui.Image? _image;
  int _width = 0;
  late final _listener = ImageStreamListener(_onImage);

  void _onImage(ImageInfo info, bool sync) {
    final old = _image;
    final next = info.image.clone();
    info.dispose();
    if (sync) {
      _image = next;
    } else if (mounted) {
      setState(() => _image = next);
    } else {
      next.dispose();
      return;
    }
    old?.dispose();
  }

  void _resolve(int width) {
    if (width == _width) return;
    _width = width;
    final stream = ResizeImage(const AssetImage(kShopWallAsset), width: width, allowUpscaling: false)
        .resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth.isFinite ? box.maxWidth : MediaQuery.sizeOf(context).width;
      // не більше пікселів, ніж на екрані (малюнок 1024×1536)
      _resolve(math.max(1, math.min(kShopWallWidth, (w * dpr).ceil())));
      return Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: CustomPaint(painter: WallPainter(_image))),
          const RepaintBoundary(child: SunGlints()),
        ],
      );
    });
  }
}

/// Ширина й висота малюнка стіни та межі його частин (рядки — по швах між дошками):
/// верх із листям [0, 709), смуга дощок для повтору [709, 1205), низ із мохом [1205, 1536).
const kShopWallWidth = 1024;
const kShopWallHeight = 1536;
const kWallTopEnd = 709;
const kWallBottomStart = 1205;

/// Малює стіну на ширину панелі: верх, дошки посередині (кожна друга смуга віддзеркалена, щоб
/// сучки не повторювалися), низ. Панель нижча за малюнок — середина просто коротша.
class WallPainter extends CustomPainter {
  WallPainter(this.image);

  final ui.Image? image;

  /// Частини, які треба намалювати: (рядок малюнка від, до, де на панелі, віддзеркалити).
  /// Окремо — для тестів. [panelHeight] і результат — у рядках малюнка (масштаб 1:1).
  static List<(double, double, double, bool)> pieces(double panelHeight) {
    const top = kWallTopEnd * 1.0, bottom = (kShopWallHeight - kWallBottomStart) * 1.0;
    const band = (kWallBottomStart - kWallTopEnd) * 1.0;
    final out = <(double, double, double, bool)>[];
    final bottomAt = panelHeight - bottom;
    // верх (обрізається, якщо панель зовсім низька)
    out.add((0, math.min(top, math.max(0, bottomAt)), 0, false));
    var y = top;
    var flip = false;
    while (y < bottomAt) {
      final len = math.min(band, bottomAt - y);
      out.add((kWallTopEnd * 1.0, kWallTopEnd + len, y, flip));
      y += len;
      flip = !flip;
    }
    out.add((kWallBottomStart * 1.0, kShopWallHeight * 1.0, bottomAt, false));
    return out;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = kShopWallColor);
    final img = image;
    if (img == null || size.width <= 0) return;
    final k = size.width / kShopWallWidth; // логічні пікселі на рядок малюнка
    final src = img.width / kShopWallWidth; // пікселі картинки на рядок (картинка зменшена під екран)
    final paint = Paint()..filterQuality = FilterQuality.medium;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final (from, to, at, flip) in pieces(size.height / k)) {
      if (to <= from) continue;
      final dst = Rect.fromLTWH(0, at * k, size.width, (to - from) * k + 0.5); // +0,5 — без щілин між частинами
      final s = Rect.fromLTRB(0, from * src, img.width.toDouble(), math.min(img.height.toDouble(), to * src));
      if (flip) {
        canvas.save();
        canvas.translate(size.width, 0);
        canvas.scale(-1, 1);
        canvas.drawImageRect(img, s, dst, paint);
        canvas.restore();
      } else {
        canvas.drawImageRect(img, s, dst, paint);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(WallPainter oldDelegate) => oldDelegate.image != image;
}

/// Назва групи, «випалена» на дошках (пірографія), — частина стіни: обпалений м'який ореол,
/// темні літери з ледь прозорістю (крізь них видно волокна) і світла нижня кромка, як у
/// заглиблених літер. Статичне: малюється раз і кешується разом із панеллю.
class BurnedTitle extends StatelessWidget {
  const BurnedTitle(this.text, {super.key});

  final String text;

  static const _style = TextStyle(
    fontFamily: AppTheme.serif,
    fontSize: 19,
    fontWeight: FontWeight.w900,
    letterSpacing: 0.6,
    height: 1.2,
  );

  @override
  Widget build(BuildContext context) {
    Widget layer(Paint paint, {Offset shift = Offset.zero}) => Transform.translate(
          offset: shift,
          child: Text(text, textAlign: TextAlign.center, style: _style.copyWith(foreground: paint)),
        );
    return Semantics(
      header: true,
      label: text,
      excludeSemantics: true,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // обпалене дерево довкола літер — кілька зсунутих копій замість розмиття
          // (розмиття на Impeller рахується щокадру)
          for (final d in const [Offset(-1.1, 0), Offset(1.1, 0), Offset(0, -1.1), Offset(0, 1.6)])
            layer(Paint()..color = const Color(0x2E5A2E0C), shift: d),
          // світла кромка знизу — літери заглиблені в дошку
          layer(Paint()..color = const Color(0x8CFFF0CF), shift: const Offset(0, 1.1)),
          // сам напис — темний, але не суцільний: волокна дощок проступають
          layer(Paint()..color = const Color(0xE0442509)),
        ],
      ),
    );
  }
}

/// Полиця на стіні магазину: соснова дошка в тон стіни — світла верхня площина, торець,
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
          colors: [Color(0x553E2410), Color(0x003E2410)],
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
          colors: [Color(0xFFF3D9A6), Color(0xFFE2BA7C)],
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
          colors: [Color(0xFFBF8A4C), Color(0xFF9A6430)],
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

/// Сонячні плями на дошках: кілька м'яких косих відблисків повільно дрейфують і «дихають».
/// Плями — частки розміру панелі.
class SunGlints extends StatefulWidget {
  const SunGlints({super.key});

  @override
  State<SunGlints> createState() => _SunGlintsState();
}

class _SunGlintsState extends State<SunGlints> with FrameClockUser {
  @override
  FrameClock get clock => shopGlintClock;

  @override
  Widget build(BuildContext context) => IgnorePointer(child: CustomPaint(painter: GlintPainter(shopGlintClock)));
}

/// Малює відблиски на час [time] (с). Окремо від віджета — для тестів.
class GlintPainter extends CustomPainter {
  GlintPainter(this.time) : super(repaint: time);

  final ValueListenable<double> time;

  // центр (частки екрана), розмір (частки ширини), фаза, період «дихання» (с)
  static const _spots = [
    (0.30, 0.18, 0.55, 0.0, 9.0),
    (0.78, 0.30, 0.45, 1.7, 11.0),
    (0.22, 0.55, 0.50, 3.1, 10.0),
    (0.70, 0.72, 0.60, 4.4, 12.5),
    (0.45, 0.92, 0.40, 5.6, 8.5),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    for (final (cx, cy, r, phase, period) in _spots) {
      final w = 2 * math.pi * t / period + phase;
      final glow = 0.55 + 0.45 * math.sin(w); // «дихання»
      // повільний дрейф — як тінь листя від вітерця
      final dx = math.sin(w * 0.6) * size.width * 0.025;
      final dy = math.cos(w * 0.45) * size.width * 0.015;
      final center = Offset(cx * size.width + dx, cy * size.height + dy);
      final radius = r * size.width;
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(-0.55); // косі промені, як на малюнку
      canvas.scale(1.0, 0.38);
      final rect = Rect.fromCircle(center: Offset.zero, radius: radius);
      canvas.drawOval(
        rect,
        // звичайне накладання, а не «екран»: складні режими змішування на Impeller читають
        // уже намальоване й коштують окремого проходу на кожну пляму
        Paint()
          ..shader = RadialGradient(
            colors: [const Color(0xFFFFF4D6).withValues(alpha: 0.26 * glow), const Color(0x00FFF4D6)],
          ).createShader(rect),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(GlintPainter oldDelegate) => oldDelegate.time != time;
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
              Positioned.fill(child: CustomPaint(painter: _RopePainter(margin: margin, ropeY: ropeY))),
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
