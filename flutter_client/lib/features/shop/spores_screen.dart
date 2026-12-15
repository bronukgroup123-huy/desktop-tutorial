import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/profile/cabin_sheet.dart';
import 'package:flutter_client/features/profile/profile_header.dart' show kLevelInk, kLevelPlank;
import 'package:flutter_client/features/shop/cabin_room.dart';
import 'package:flutter_client/features/shop/shop_wall.dart' show FrameClock, FrameClockUser;
import 'package:flutter_client/features/shop/shop_widgets.dart';

/// Горище-сушарня (PO 2026-12-14): тло екрана «Спори» — картина власника, прив'язана до екрана.
const kAtticAsset = 'assets/spores/attic.webp';

/// Порожня скляна банка; спори в ній малює застосунок — чим більший баланс, тим повніша.
const kSporeJarAsset = 'assets/spores/jar.webp';

/// Малюнок до способу заробити (за `id` правила із сервера).
String? sporesEarnArt(String id) => switch (id) {
      'safe_hike' => 'assets/spores/earn_boots.webp',
      'checklist' => 'assets/spores/earn_checklist.webp',
      'trophy' => 'assets/spores/earn_medal.webp',
      'referral' => 'assets/spores/earn_friends.webp',
      'certificate' => 'assets/spores/earn_certificate.webp',
      'download' => 'assets/spores/earn_map.webp',
      _ => null,
    };

/// Наскільки повна банка: швидко росте на перших спорах, далі повільніше; ніколи не порожня й не через край.
double sporeJarFill(int balance) => balance <= 0 ? 0.06 : (0.12 + 0.8 * (1 - math.exp(-balance / 180))).clamp(0.12, 0.92);

/// «Спори» (B9.6c, ADR-021 §21.6.1): гаманець, що нараховується (після перевірок і витримки),
/// за що можна отримати, історія й що не зараховано — з причиною. Усе — із сервера
/// (`GET v1-me?spores=1`); нараховує лише сервер ланцюжками перевірок (docs/REWARD_CHAINS.md).
/// Оформлення — горище-сушарня в стилі хатинки (PO 2026-12-14).
class SporesScreen extends ConsumerWidget {
  const SporesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spores = ref.watch(sporesProvider);
    final balance = spores.valueOrNull;
    return CabinRoom(
      asset: kAtticAsset,
      title: 'Спори',
      backgroundKey: const ValueKey('spores-attic'),
      // банка стоїть на балці горища на місці колишнього віконця; список — під дощечкою з балансом
      scenery: balance == null ? null : SporeJarScene(balance: balance.balance, balanceLabel: balance.balanceLabel),
      contentTop: balance == null ? null : (screen) => AtticLayout(screen).contentTop,
      child: RefreshIndicator(
        onRefresh: () => ref.refresh(sporesProvider.future),
        child: spores.when(
          loading: () => const Center(child: CircularProgressIndicator(color: kLevelInk)),
          error: (e, _) => ListView(
            padding: EdgeInsets.fromLTRB(24, 110, 24, 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              _Parchment(
                child: Column(children: [
                  Text(
                    e is ApiException ? e.userMessage : 'Не вдалося отримати спори. Перевірте інтернет.',
                    key: const ValueKey('spores-error'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: kSheetInk, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => ref.invalidate(sporesProvider),
                    style: TextButton.styleFrom(foregroundColor: const Color(0xFF9A5A1E)),
                    child: const Text('Повторити'),
                  ),
                ]),
              ),
            ],
          ),
          data: (s) => _SporesBody(s: s),
        ),
      ),
    );
  }
}

class _SporesBody extends StatelessWidget {
  const _SporesBody({required this.s});

  final SporesOverview s;

  @override
  Widget build(BuildContext context) {
    return ListView(
      key: const ValueKey('spores-list'),
      padding: EdgeInsets.fromLTRB(16, 0, 16, 32 + MediaQuery.paddingOf(context).bottom),
      children: [
        if (s.pending.isNotEmpty) ...[
          const _PlankTitle('Нараховується'),
          _PinnedNote(
            key: const ValueKey('spores-pending'),
            paper: const Color(0xFFEBD3A6),
            tilt: 0.008,
            children: [
              for (final p in s.pending)
                _NoteLine(icon: Icons.hourglass_top_rounded, title: p.label, subtitle: p.statusLabel, amount: p.amountLabel),
            ],
          ),
        ],
        const _PlankTitle('Як заробити'),
        for (final (i, w) in s.earn.indexed) ...[
          _EarnSheet(key: ValueKey('spores-earn-${w.id}'), way: w, index: i),
          const SizedBox(height: 10),
        ],
        const _PlankTitle('Історія'),
        _Ledger(entries: s.history),
        if (s.rejected.isNotEmpty) ...[
          const _PlankTitle('Не зараховано'),
          _PinnedNote(
            key: const ValueKey('spores-rejected'),
            paper: const Color(0xFFFFF2C6),
            tilt: -0.012,
            children: [
              for (final r in s.rejected)
                _NoteLine(
                  icon: Icons.info_outline_rounded,
                  title: r.label,
                  subtitle: [r.statusLabel, if (r.dateLabel != null) r.dateLabel!].join(' · '),
                ),
            ],
          ),
        ],
        if (s.note != null) ...[
          const SizedBox(height: 18),
          BrassPlate(s.note!, key: const ValueKey('spores-note')),
        ],
      ],
    );
  }
}


/// Де на картині горища балка (у пікселях картини 852 × 1846) — під неї ставимо банку й баланс.
class AtticLayout {
  AtticLayout(this.screen) : scale = math.max(screen.width / 852, screen.height / 1846);

  final Size screen;

  /// Масштаб картини: `BoxFit.cover`, прив'язка до верху.
  final double scale;

  double get _dx => (screen.width - 852 * scale) / 2;

  /// Верх балки — на ній стоїть банка.
  double get beamTop => 318 * scale;

  /// Низ балки — під нею дощечка з балансом.
  double get beamBottom => 372 * scale;

  /// Центр колишнього віконця по горизонталі.
  double get centerX => _dx + 428 * scale;

  double get jarHeight => (beamTop - 34).clamp(96.0, 150.0);

  /// Звідки починається список: під дощечкою з балансом.
  double get contentTop => beamBottom + 50;
}

/// Банка на балці горища (на місці віконця) із золотим світінням і баланс на дощечці під балкою.
/// Дотик — банка хитається, пилок спалахує.
class SporeJarScene extends StatefulWidget {
  const SporeJarScene({super.key, required this.balance, required this.balanceLabel});

  final int balance;
  final String balanceLabel;

  @override
  State<SporeJarScene> createState() => _SporeJarSceneState();
}

class _SporeJarSceneState extends State<SporeJarScene> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _tap() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _c.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final l = AtticLayout(c.biggest);
        final h = l.jarHeight, w = h * SporeJar.aspect;
        final glow = h * 2.3;
        return Stack(key: const ValueKey('spores-balance'), clipBehavior: Clip.none, children: [
          // золоте світіння за банкою — радіальний градієнт, без розмиття
          Positioned(
            left: l.centerX - glow / 2,
            top: l.beamTop - h / 2 - glow / 2,
            width: glow,
            height: glow,
            child: const IgnorePointer(
              child: DecoratedBox(
                key: ValueKey('spores-jar-glow'),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [Color(0xF2FFE08A), Color(0xB3FFC24A), Color(0x55F2A93B), Color(0x00F2A93B)],
                    stops: [0, 0.3, 0.6, 1],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: l.centerX - w / 2,
            top: l.beamTop - h + 6,
            width: w,
            height: h,
            child: GestureDetector(
              onTap: _tap,
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, _) {
                  final t = _c.value;
                  final swing = _c.isAnimating ? math.sin(t * math.pi * 5) * 0.07 * (1 - t) : 0.0;
                  return Transform.rotate(
                    key: const ValueKey('spores-jar-swing'),
                    angle: swing,
                    alignment: Alignment.bottomCenter,
                    child: SporeJar(fill: sporeJarFill(widget.balance), glow: _c.isAnimating ? 1 - t : 0, height: h),
                  );
                },
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            top: l.beamBottom + 4,
            child: Center(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                decoration: kLevelPlank,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const SporeCoin(size: 22),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      widget.balanceLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 21, fontWeight: FontWeight.w900, color: kLevelInk),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text('у банці', style: TextStyle(fontSize: 12, color: Color(0xCCFFF1D6))),
                ]),
              ),
            ),
          ),
        ]);
      });
}

/// Годинник мерехтіння пилку в банці (15 кадрів/с, як спори в шапці профілю).
final sporeJarClock = FrameClock(15);

/// Скляна банка власника; всередині — золотий зоряний пилок, що мерехтить; рівень залежить від [fill].
class SporeJar extends StatefulWidget {
  const SporeJar({super.key, required this.fill, this.glow = 0, this.height = 150});

  /// Пропорції картинки банки (516 × 700).
  static const aspect = 516 / 700;

  /// 0…1 — до якої висоти скла насипано пилку.
  final double fill;

  /// 0…1 — короткий спалах після дотику.
  final double glow;
  final double height;

  @override
  State<SporeJar> createState() => _SporeJarState();
}

class _SporeJarState extends State<SporeJar> with FrameClockUser<SporeJar> {
  @override
  FrameClock get clock => sporeJarClock;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: widget.height,
        width: widget.height * SporeJar.aspect,
        child: Stack(fit: StackFit.expand, children: [
          const Image(image: AssetImage(kSporeJarAsset), fit: BoxFit.contain),
          // скло на картинці матове — пилок малюємо поверх, обрізаний по внутрішності банки; окремий шар
          RepaintBoundary(
            child: CustomPaint(painter: _JarPollenPainter(clock: sporeJarClock, fill: widget.fill, glow: widget.glow)),
          ),
        ]),
      );
}

/// Пилок: золотава імла, дрібний пил і чотирипроменеві зірочки, що по черзі спалахують.
class _JarPollenPainter extends CustomPainter {
  _JarPollenPainter({required this.clock, required this.fill, required this.glow}) : super(repaint: clock);

  final FrameClock clock;
  final double fill;
  final double glow;

  static final _stars = _seed(7);

  static List<(double, double, double, double, double)> _seed(int s) {
    final r = math.Random(s);
    // x, y (0…1 у насипі), розмір, фаза, швидкість мерехтіння
    return [for (var i = 0; i < 90; i++) (r.nextDouble(), r.nextDouble(), r.nextDouble(), r.nextDouble(), 0.35 + r.nextDouble() * 0.6)];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final left = size.width * 0.09, right = size.width * 0.81;
    final bottom = size.height * 0.92, shoulder = size.height * 0.30;
    final top = bottom - (bottom - shoulder) * fill;
    final mound = size.height * 0.035;
    final top0 = top - mound;
    final body = Path()
      ..moveTo(left, top + mound)
      ..quadraticBezierTo((left + right) / 2, top - mound, right, top + mound)
      ..lineTo(right, bottom - size.width * 0.1)
      ..quadraticBezierTo(right, bottom, right - size.width * 0.1, bottom)
      ..lineTo(left + size.width * 0.1, bottom)
      ..quadraticBezierTo(left, bottom, left, bottom - size.width * 0.1)
      ..close();
    final rect = Rect.fromLTRB(left, top0, right, bottom);
    canvas.save();
    canvas.clipPath(body);
    // золотава імла насипу
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xB3FFE7A0), Color(0xD9F0B54A), Color(0xEBC47A24)],
        ).createShader(rect),
    );
    final dust = Paint()..color = const Color(0xCCFFF3C4);
    final star = Paint();
    final count = (30 + 60 * fill).round();
    for (var i = 0; i < count; i++) {
      final (x, y, s, phase, speed) = _stars[i];
      final p = Offset(left + x * (right - left), top0 + y * (bottom - top0));
      final tw = 0.5 + 0.5 * math.sin((t * speed + phase) * 2 * math.pi);
      if (i.isEven) {
        // дрібний пил — сталий
        canvas.drawCircle(p, size.width * 0.007 * (1 + s), dust);
        continue;
      }
      // зірочка: розмір і яскравість дихають
      final r = size.width * (0.03 + 0.05 * s) * (0.4 + 0.8 * tw) * (1 + glow * 0.5);
      star.color = Color.lerp(const Color(0xFFFFD36B), const Color(0xFFFFFFFF), tw)!.withValues(alpha: 0.55 + 0.45 * math.max(tw, glow));
      canvas.drawPath(_sparkle(p, r), star);
    }
    canvas.restore();
    // сяйво над насипом
    final halo = Rect.fromCenter(center: Offset(size.width * 0.45, top), width: size.width * 0.95, height: size.height * 0.32);
    canvas.drawOval(
      halo,
      Paint()
        ..shader = RadialGradient(colors: [
          const Color(0xFFFFE6A0).withValues(alpha: 0.35 + 0.45 * glow),
          const Color(0x00FFE6A0),
        ]).createShader(halo),
    );
  }

  /// Чотирипроменева зірочка з тонкими променями.
  static Path _sparkle(Offset c, double r) {
    final w = r * 0.22;
    return Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + w * 0.3, c.dy - w * 0.3, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + w * 0.3, c.dy + w * 0.3, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - w * 0.3, c.dy + w * 0.3, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - w * 0.3, c.dy - w * 0.3, c.dx, c.dy - r)
      ..close();
  }

  @override
  bool shouldRepaint(_JarPollenPainter old) => old.fill != fill || old.glow != glow;
}

/// Заголовок розділу — маленька дерев'яна дощечка на стіні.
class _PlankTitle extends StatelessWidget {
  const _PlankTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 10),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            header: true,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 5, 14, 5),
              decoration: kLevelPlank,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const CabinNail(),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(text,
                      style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 16, fontWeight: FontWeight.w800, color: kLevelInk)),
                ),
                const SizedBox(width: 8),
                const CabinNail(),
              ]),
            ),
          ),
        ),
      );
}


/// Пергамент із тонкою темною кромкою й чіткою тінню.
class _Parchment extends StatelessWidget {
  const _Parchment({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: kSheetPaper),
          border: Border.all(color: const Color(0xFFB98A55)),
          boxShadow: const [BoxShadow(color: Color(0x66000000), offset: Offset(0, 3))],
        ),
        child: child,
      );
}

/// Папір аркуша «Як заробити» — по черзі різний, щоб стіна не була одноманітною (PO 2026-12-14).
enum EarnPaper {
  /// Сторінка із записника: лінійки, червоне поле, рваний нижній край, латунна кнопка.
  notebook,

  /// Крафт-папір на двох смужках зеленої клейкої стрічки.
  kraft,

  /// Старий пергамент з обпаленими краями на залізному цвяху.
  parchment,
}

/// Аркуш із записника грибника на стіні горища: малюнок, за що, обмеження, сума на латунному жетоні.
class _EarnSheet extends StatelessWidget {
  const _EarnSheet({super.key, required this.way, required this.index});

  final SporesEarnWay way;
  final int index;

  @override
  Widget build(BuildContext context) {
    final art = sporesEarnArt(way.id);
    final paper = EarnPaper.values[index % EarnPaper.values.length];
    final content = Padding(
      padding: EdgeInsets.fromLTRB(paper == EarnPaper.notebook ? 30 : 14, 14, 12, paper == EarnPaper.notebook ? 16 : 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        SizedBox(
          width: 54,
          height: 54,
          child: art == null
              ? const Icon(Icons.auto_awesome_rounded, color: Color(0xFF9A5A1E), size: 32)
              : Image(image: ResizeImage(AssetImage(art), width: 160), fit: BoxFit.contain),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(way.label,
                style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 14.5, height: 1.25, fontWeight: FontWeight.w700, color: kSheetInk)),
            if (way.limitLabel != null) ...[
              const SizedBox(height: 4),
              Text(way.limitLabel!, style: const TextStyle(fontSize: 12.5, height: 1.25, color: kSheetInkMuted)),
            ],
          ]),
        ),
        const SizedBox(width: 10),
        SporeToken(way.amountLabel),
      ]),
    );
    final tilt = switch (paper) { EarnPaper.notebook => -0.010, EarnPaper.kraft => 0.007, EarnPaper.parchment => -0.004 };
    return Transform.rotate(
      angle: tilt,
      child: Stack(clipBehavior: Clip.none, children: [
        CustomPaint(key: ValueKey('earn-paper-${paper.name}'), painter: _PaperPainter(paper), child: content),
        ...switch (paper) {
          EarnPaper.notebook => const [Positioned(top: -4, left: 0, right: 0, child: Center(child: _Pin(color: Color(0xFFC9A044))))],
          EarnPaper.kraft => [
              Positioned(top: -7, left: 10, child: Transform.rotate(angle: -0.35, child: const _Tape())),
              Positioned(top: -7, right: 10, child: Transform.rotate(angle: 0.35, child: const _Tape())),
            ],
          EarnPaper.parchment => const [Positioned(top: -4, left: 0, right: 0, child: Center(child: _Pin(color: Color(0xFF4A3424))))],
        },
      ]),
    );
  }
}

/// Смужка напівпрозорої зеленої клейкої стрічки.
class _Tape extends StatelessWidget {
  const _Tape();

  @override
  Widget build(BuildContext context) => Container(
        width: 44,
        height: 15,
        decoration: BoxDecoration(
          color: const Color(0xB38FAE6B),
          border: Border.symmetric(vertical: BorderSide(color: const Color(0xFF6E8E4E).withValues(alpha: 0.6))),
        ),
      );
}

/// Фон аркуша: тінь, папір і візерунок паперу — одним малюнком, без розмиття.
class _PaperPainter extends CustomPainter {
  const _PaperPainter(this.paper);

  final EarnPaper paper;

  Path _shape(Size s) {
    if (paper != EarnPaper.notebook) return Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(4)));
    // рваний нижній край сторінки записника
    final p = Path()..moveTo(0, 0)..lineTo(s.width, 0)..lineTo(s.width, s.height - 4);
    final r = math.Random(11);
    for (var x = s.width; x > 0; x -= 7) {
      p.lineTo(math.max(0, x - 3.5), s.height - 4 + r.nextDouble() * 4);
      p.lineTo(math.max(0, x - 7), s.height - 4 - r.nextDouble() * 2);
    }
    return p..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final shape = _shape(size);
    canvas.drawPath(shape.shift(const Offset(0, 3)), Paint()..color = const Color(0x66000000));
    final rect = Offset.zero & size;
    final colors = switch (paper) {
      EarnPaper.notebook => const [Color(0xFFFBF5E6), Color(0xFFF3E8CE)],
      EarnPaper.kraft => const [Color(0xFFE6C995), Color(0xFFCFA772)],
      EarnPaper.parchment => kSheetPaper,
    };
    canvas.drawPath(
      shape,
      Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors).createShader(rect),
    );
    canvas.save();
    canvas.clipPath(shape);
    switch (paper) {
      case EarnPaper.notebook:
        final line = Paint()
          ..color = const Color(0x557A9BB5)
          ..strokeWidth = 1;
        for (var y = 22.0; y < size.height - 4; y += 18) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
        }
        canvas.drawLine(const Offset(22, 0), Offset(22, size.height), Paint()
          ..color = const Color(0x99C0392B)
          ..strokeWidth = 1.2);
      case EarnPaper.kraft:
        // волокна крафту
        final r = math.Random(3);
        final fiber = Paint()
          ..color = const Color(0x22704A1E)
          ..strokeWidth = 0.8;
        for (var i = 0; i < 40; i++) {
          final x = r.nextDouble() * size.width, y = r.nextDouble() * size.height;
          canvas.drawLine(Offset(x, y), Offset(x + 6 + r.nextDouble() * 10, y + r.nextDouble() * 2 - 1), fiber);
        }
      case EarnPaper.parchment:
        // обпалені краї: темніша облямівка градієнтом
        canvas.drawRect(
          rect,
          Paint()
            ..shader = const RadialGradient(
              radius: 0.9,
              colors: [Color(0x00000000), Color(0x00000000), Color(0x55603A16)],
              stops: [0, 0.7, 1],
            ).createShader(Rect.fromCenter(center: rect.center, width: size.width * 1.1, height: size.width * 1.1)),
        );
    }
    canvas.restore();
    canvas.drawPath(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = paper == EarnPaper.parchment ? const Color(0xFF9A6A3A) : const Color(0x66704A1E),
    );
  }

  @override
  bool shouldRepaint(_PaperPainter old) => old.paper != paper;
}

/// Сума — на латунному жетоні з вирізаною спорою, як латунні таблички цін у магазині (PO 2026-12-15:
/// червоні печатки «не в тему»).
class SporeToken extends StatelessWidget {
  const SporeToken(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
        padding: const EdgeInsets.fromLTRB(6, 7, 6, 6),
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: Alignment(-0.35, -0.4),
            colors: [Color(0xFFF6DE94), Color(0xFFD2A24A), Color(0xFF94661F)],
            stops: [0, 0.6, 1],
          ),
          border: Border.fromBorderSide(BorderSide(color: Color(0xFF6E4612), width: 1.5)),
          boxShadow: [BoxShadow(color: Color(0x73000000), offset: Offset(0, 2))],
        ),
        alignment: Alignment.center,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const EngravedSpore(size: 15),
          const SizedBox(height: 2),
          EngravedText(label, key: const ValueKey('spores-token'), size: 15, letterSpacing: 0.2),
        ]),
      );
}

class _Pin extends StatelessWidget {
  const _Pin({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(center: const Alignment(-0.4, -0.4), colors: [Color.lerp(color, Colors.white, 0.55)!, color]),
          boxShadow: const [BoxShadow(color: Color(0x88000000), offset: Offset(0, 1.5))],
        ),
      );
}

/// Амбарна книга: лінований папір, дата на полях за червоною лінією, плюс — зеленим чорнилом, мінус — червоним.
class _Ledger extends StatelessWidget {
  const _Ledger({required this.entries});

  final List<SporesEntry> entries;

  static const _rule = Color(0x557A9BB5), _margin = Color(0x99C0392B);

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('spores-ledger'),
        decoration: BoxDecoration(
          color: const Color(0xFFF7EDD6),
          borderRadius: BorderRadius.circular(4),
          border: const Border(left: BorderSide(color: Color(0xFF5A3A1E), width: 6)),
          boxShadow: const [BoxShadow(color: Color(0x66000000), offset: Offset(0, 3))],
        ),
        child: entries.isEmpty
            ? const Padding(
                key: ValueKey('spores-history-empty'),
                padding: EdgeInsets.all(16),
                child: Text('Поки нічого. Перший безпечний похід — і тут з\'являться спори.',
                    style: TextStyle(fontStyle: FontStyle.italic, color: kSheetInkMuted)),
              )
            : Column(children: [
                for (final h in entries)
                  Container(
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _rule))),
                    child: IntrinsicHeight(
                      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Container(
                          width: 64,
                          padding: const EdgeInsets.fromLTRB(8, 10, 6, 8),
                          decoration: const BoxDecoration(border: Border(right: BorderSide(color: _margin))),
                          child: Text(h.dateLabel ?? '', style: const TextStyle(fontSize: 11.5, color: kSheetInkMuted)),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(10, 10, 8, 8),
                            child: Text(h.label, style: const TextStyle(fontSize: 14, color: kSheetInk)),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(0, 9, 12, 8),
                          child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(h.deltaLabel,
                                // Merriweather не має знака «−» — суми шрифтом Inter
                                style: TextStyle(
                                  fontFamily: AppTheme.sans,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  color: h.delta < 0 ? const Color(0xFFB03A2E) : const Color(0xFF2F6B2A),
                                )),
                            const SizedBox(width: 4),
                            const Padding(padding: EdgeInsets.only(top: 2), child: SporeCoin(size: 14)),
                          ]),
                        ),
                      ]),
                    ),
                  ),
              ]),
      );
}

/// Записка, приколота кнопкою: що в дорозі або що не зараховано — з причиною.
class _PinnedNote extends StatelessWidget {
  const _PinnedNote({super.key, required this.paper, required this.tilt, required this.children});

  final Color paper;
  final double tilt;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: tilt,
        child: Stack(clipBehavior: Clip.none, children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 10),
            decoration: BoxDecoration(
              color: paper,
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: const Color(0x667A5534)),
              boxShadow: const [BoxShadow(color: Color(0x66000000), offset: Offset(0, 3))],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
          ),
          const Positioned(top: -5, left: 0, right: 0, child: Center(child: _Pin(color: Color(0xFFC0392B)))),
        ]),
      );
}

class _NoteLine extends StatelessWidget {
  const _NoteLine({required this.icon, required this.title, required this.subtitle, this.amount});

  final IconData icon;
  final String title;
  final String subtitle;
  final String? amount;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 2), child: Icon(icon, size: 18, color: kSheetInkMuted)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 14, fontWeight: FontWeight.w700, color: kSheetInk)),
              Text(subtitle, style: const TextStyle(fontSize: 12.5, height: 1.25, color: kSheetInkMuted)),
            ]),
          ),
          if (amount != null) ...[
            const SizedBox(width: 8),
            Text(amount!, style: const TextStyle(fontFamily: AppTheme.sans, fontWeight: FontWeight.w900, color: Color(0xFF9A5A1E))),
            const SizedBox(width: 3),
            const SporeCoin(size: 13),
          ],
        ]),
      );
}

