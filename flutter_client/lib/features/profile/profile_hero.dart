import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/features/shop/shop_wall.dart' show FrameClock;

/// Оформлення вкладки «Профіль» у стилі аватарів (PO 2026-11-21): шапка — ліс у світлі, що
/// змінюється з рівнем (як рамки аватарів: береза → дуб → мох → камінь → бронза → золото);
/// вітрина трофеїв — дубова поличка. Решта вкладки — спільні картки й плитки (core/ui.dart, UI-004).
/// Лише вигляд — тексти й дані приходять із сервера.

const heroCream = AppTheme.backgroundColor;
const heroGold = Color(0xFFF9C66B);

/// Непрозорість тла шапки: зверху — легше, знизу (де ім'я, бали) — щільніше.
const heroOpacityTop = 0.78;
const heroOpacityBottom = 0.92;

/// Палітра шапки для рівня.
class HeroPalette {
  const HeroPalette({
    required this.top,
    required this.bottom,
    required this.glow,
    required this.spore,
    required this.accent,
    required this.badge,
    required this.badgeText,
    this.rays = 0.10,
  });

  final Color top;
  final Color bottom;

  /// Світіння за аватаром.
  final Color glow;
  final Color spore;

  /// Облямівка плиток і смужка прогресу.
  final Color accent;

  /// Значок рівня (як рамка аватарів рівня).
  final List<Color> badge;
  final Color badgeText;
  final double rays;
}

HeroPalette heroPalette(String? levelId) => switch (levelId) {
      // Слідопит — дубовий ліс, тепле бурштинове світло
      'tracker' => const HeroPalette(
          top: Color(0xFF4A3A22), bottom: Color(0xFF1C2414), glow: Color(0xFFF2B861), spore: Color(0xFFFFCF7A), accent: Color(0xFFE0A050),
          badge: [Color(0xFF9A6634), Color(0xFF6B4423)], badgeText: Colors.white),
      // Грибознавець — живий мох, зелено-золоте світло
      'expert' => const HeroPalette(
          top: Color(0xFF2F5A1E), bottom: Color(0xFF0F2A12), glow: Color(0xFFD7E36B), spore: Color(0xFFE8F08C), accent: Color(0xFFB9D25A),
          badge: [Color(0xFF6B8E23), Color(0xFF3F6212)], badgeText: Colors.white),
      // Лісовик — туманний камінь, сріблясте світло
      'forester' => const HeroPalette(
          top: Color(0xFF4A5650), bottom: Color(0xFF1A221E), glow: Color(0xFFE8E2CF), spore: Color(0xFFF1EEDF), accent: Color(0xFFC9C3AE),
          badge: [Color(0xFF9CA3A0), Color(0xFF5F6662)], badgeText: Colors.white),
      // Хранитель лісу — бронза з патиною, бурштин
      'keeper' => const HeroPalette(
          top: Color(0xFF24504A), bottom: Color(0xFF0D2321), glow: Color(0xFFE6A85A), spore: Color(0xFFFFC46B), accent: Color(0xFFD9A15A),
          badge: [Color(0xFFB7843F), Color(0xFF4F7A68)], badgeText: Colors.white, rays: 0.13),
      // Грибний Майстер — золото, сяйво
      'master' => const HeroPalette(
          top: Color(0xFF4A3410), bottom: Color(0xFF1A1205), glow: Color(0xFFFFD45E), spore: Color(0xFFFFE08A), accent: Color(0xFFF6C744),
          badge: [Color(0xFFF6C744), Color(0xFFC98A0C)], badgeText: Color(0xFF3B2A06), rays: 0.18),
      // Мандрівник — березовий гай уранці
      _ => const HeroPalette(
          top: Color(0xFF3E5E3A), bottom: Color(0xFF16301C), glow: Color(0xFFF6E3A8), spore: Color(0xFFFFF0C2), accent: Color(0xFFF0D58C),
          badge: [Color(0xFFF3EBD6), Color(0xFFD9CBA6)], badgeText: Color(0xFF4A3B1F)),
    };

/// Тепло-коричневий, до якого приглушується шапка у вкладці «Профіль» (PO 2026-12-12: «насичений зелений сильно
/// кидається в очі»).
const _mutedBrown = Color(0xFF5C4634);

extension HeroPaletteMuted on HeroPalette {
  /// Та сама палітра рівня, але спокійніша: тло наполовину зведене до теплого коричневого, світіння м'якше.
  HeroPalette muted() => HeroPalette(
        top: Color.lerp(top, _mutedBrown, 0.55)!,
        bottom: Color.lerp(bottom, const Color(0xFF2E2117), 0.55)!,
        glow: Color.lerp(glow, const Color(0xFFF1DDB8), 0.35)!,
        spore: spore,
        accent: accent,
        badge: badge,
        badgeText: badgeText,
        rays: rays * 0.7,
      );
}

/// Скільки разів на секунду пливуть спори (як відблиски в магазині — PERF-003).
const kSporesFps = 15;

/// Спільний годинник спор: шапка профілю й профіль друга — у тих самих кадрах.
final profileSporesClock = FrameClock(kSporesFps);

/// Тло шапки: ліс у світлі рівня, світіння за аватаром, промені; спори в повітрі повільно
/// пливуть угору й мерехтять (PO 2026-11-21). Анімований лише шар спор — окремим
/// `RepaintBoundary`, решта малюється раз; у вимкнених анімаціях системи — нерухомо.
class ProfileHeroBackground extends StatefulWidget {
  const ProfileHeroBackground({
    super.key,
    required this.child,
    this.levelId,
    this.glowCenterY = 0.36,
    this.image,
    this.muted = false,
    this.animate = true,
    this.opacity = 1,
    this.radius = const BorderRadius.all(Radius.circular(26)),
  });

  final Widget child;
  final String? levelId;

  /// Фон із магазину (B9.6, `assets/shop/profile_bg/<id>.webp`); null — стандартний фон рівня.
  final String? image;

  /// Де світіння по вертикалі (0 — верх, 1 — низ), щоб воно стояло за аватаром.
  final double glowCenterY;

  /// Спокійніші кольори ([HeroPaletteMuted.muted]) — шапка вкладки «Профіль».
  final bool muted;

  /// Чи пливуть спори (шапка зупиняє їх, коли сторінку прогорнуто — під шапкою тоді полиця).
  final bool animate;

  /// Непрозорість тла (напівпрозора закріплена шапка) — вкладається в кольори, без шару Opacity.
  final double opacity;

  final BorderRadius radius;

  @override
  State<ProfileHeroBackground> createState() => _ProfileHeroBackgroundState();
}

class _ProfileHeroBackgroundState extends State<ProfileHeroBackground> with WidgetsBindingObserver {
  bool _attached = false;
  bool _visible = true;
  bool _foreground = true;

  bool _isForeground(AppLifecycleState? state) =>
      state == null || state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = _isForeground(state);
    _sync();
  }

  void _sync() {
    final run = _foreground && _visible && widget.animate;
    if (run == _attached) return;
    _attached = run;
    run ? profileSporesClock.attach() : profileSporesClock.detach();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // спори пливуть, лише поки екран видимий і зверху нічого не відкрито; у «зменшити анімацію» — нерухомо
    _visible = TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _sync();
  }

  @override
  void didUpdateWidget(ProfileHeroBackground old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_attached) profileSporesClock.detach();
    _attached = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = heroPalette(widget.levelId);
    final p = widget.muted ? base.muted() : base;
    final o = widget.opacity;
    final image = widget.image;
    final spores = Positioned.fill(
      child: RepaintBoundary(
        child: IgnorePointer(child: CustomPaint(painter: _SporesPainter(profileSporesClock, p.spore.withValues(alpha: o)))),
      ),
    );
    if (image != null) {
      // Фон-картина: знизу темніше — там ім'я й рівень; світіння за аватаром і спори — як завжди.
      return ClipRRect(
        borderRadius: widget.radius,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: p.bottom.withValues(alpha: o),
            image: DecorationImage(image: AssetImage(image), fit: BoxFit.cover, opacity: o),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.08 * o),
                  Colors.black.withValues(alpha: 0.20 * o),
                  Colors.black.withValues(alpha: 0.70 * o),
                ],
                stops: const [0, 0.45, 1],
              ),
            ),
            child: Stack(children: [spores, widget.child]),
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: widget.radius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          // Трохи прозоре (PO 2026-11-26): крізь ліс проступає фон застосунку; знизу щільніше — там текст.
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [p.top.withValues(alpha: heroOpacityTop * o), p.bottom.withValues(alpha: heroOpacityBottom * o)],
          ),
        ),
        child: CustomPaint(
          painter: _HeroPainter(widget.glowCenterY, p, o),
          child: Stack(children: [spores, widget.child]),
        ),
      ),
    );
  }
}

class _HeroPainter extends CustomPainter {
  _HeroPainter(this.glowY, this.p, [this.o = 1]);

  final double glowY;
  final HeroPalette p;
  final double o;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * glowY);
    final r = size.width * 0.6;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(colors: [
          p.glow.withValues(alpha: 0.55 * o),
          p.glow.withValues(alpha: 0.16 * o),
          Colors.transparent,
        ], stops: const [0, 0.45, 1]).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    // промені з лівого верхнього кута (світло в аватарах — зліва згори)
    final ray = Paint()..blendMode = BlendMode.plus;
    final src = Offset(-size.width * 0.1, -size.height * 0.15);
    final far = size.longestSide * 1.6;
    for (var i = 0; i < 5; i++) {
      final a = 0.55 + i * 0.16;
      final w = 0.05 + (i % 2) * 0.03;
      final path = Path()
        ..moveTo(src.dx, src.dy)
        ..lineTo(src.dx + math.cos(a - w) * far, src.dy + math.sin(a - w) * far)
        ..lineTo(src.dx + math.cos(a + w) * far, src.dy + math.sin(a + w) * far)
        ..close();
      ray.shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [p.glow.withValues(alpha: p.rays * o), Colors.transparent],
      ).createShader(Offset.zero & size);
      canvas.drawPath(path, ray);
    }
    // темніше знизу — щоб текст читався
    final low = Rect.fromLTWH(0, size.height * 0.55, size.width, size.height * 0.45);
    canvas.drawRect(
      low,
      Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, p.bottom.withValues(alpha: 0.7 * o)]).createShader(low),
    );
  }

  @override
  bool shouldRepaint(_HeroPainter old) => old.glowY != glowY || old.p != p || old.o != o;
}

/// Спори: кожна пливе вгору зі своєю швидкістю, трохи гойдається і мерехтить; за верхнім
/// краєм з'являється знизу знову.
class _SporesPainter extends CustomPainter {
  _SporesPainter(this.t, this.color) : super(repaint: t);

  /// Секунди спільного годинника; один повний цикл — 14 с.
  final ValueListenable<double> t;
  final Color color;

  static final List<({double x, double y, double r, double speed, double sway, double phase, double a})> _spores = () {
    final rnd = math.Random(7);
    return [
      for (var i = 0; i < 34; i++)
        (
          x: rnd.nextDouble(),
          y: rnd.nextDouble(),
          r: 0.8 + rnd.nextDouble() * 2.2,
          speed: 1 + rnd.nextInt(2).toDouble(), // проходить висоту 1–2 рази за цикл
          sway: 4 + rnd.nextDouble() * 10,
          phase: rnd.nextDouble() * math.pi * 2,
          a: 0.25 + rnd.nextDouble() * 0.45,
        ),
    ];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final v = (t.value / 14) % 1.0;
    final dot = Paint();
    final halo = Paint();
    for (final s in _spores) {
      final y = ((s.y - v * s.speed * 0.5) % 1.0 + 1.0) % 1.0;
      final angle = v * math.pi * 2 * s.speed + s.phase;
      final o = Offset(s.x * size.width + math.sin(angle) * s.sway, y * size.height);
      final twinkle = 0.6 + 0.4 * math.sin(angle * 2);
      dot.color = color.withValues(alpha: s.a * twinkle);
      canvas.drawCircle(o, s.r, dot);
      if (s.r > 2.2) {
        halo.color = color.withValues(alpha: 0.07 * twinkle);
        canvas.drawCircle(o, s.r * 3, halo);
      }
    }
  }

  @override
  bool shouldRepaint(_SporesPainter old) => old.color != color;
}

/// Значок рівня — стрічка в кольорі рамки рівня.
class LevelBadge extends StatelessWidget {
  const LevelBadge({super.key, required this.levelId, required this.label});

  final String? levelId;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = heroPalette(levelId);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: p.badge, begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.eco_rounded, size: 15, color: p.badgeText),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontFamily: AppTheme.serif, fontSize: 13, fontWeight: FontWeight.w700, color: p.badgeText)),
        ],
      ),
    );
  }
}

/// Показник у шапці: число й підпис в одному рядку, на напівпрозорому склі.
class HeroStat extends StatelessWidget {
  const HeroStat({super.key, required this.icon, required this.value, required this.label, required this.accent});

  final IconData icon;
  final String value;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: accent.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: accent),
            const SizedBox(width: 5),
            Text(value, style: TextStyle(fontFamily: AppTheme.serif, fontSize: 14, fontWeight: FontWeight.w800, color: heroCream)),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 12, color: heroCream.withValues(alpha: 0.75))),
          ],
        ),
      );
}

/// Смужка прогресу рівня — у кольорі рівня, з відблиском, на темному тлі.
class HeroProgress extends StatelessWidget {
  const HeroProgress({super.key, required this.value, required this.label, required this.accent});

  final double value;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 8,
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: value.clamp(0.0, 1.0),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [Color.lerp(accent, Colors.white, 0.35)!, accent]),
                  borderRadius: BorderRadius.circular(6),
                  boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.5), blurRadius: 8)],
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: heroCream.withValues(alpha: 0.82))),
        ],
      );
}

// ─── Решта вкладки: пергамент, медальйони, вітрина ──────────────────────────

/// Деревина вітрини трофеїв: задня стінка (темна, щоб читались медальйони) і дошка (світліша — полиці й
/// рамка). Морений дуб — стандартна вітрина; товари магазину — готові шафи (`trophy_cabinet.dart`).
class ShelfStyle {
  const ShelfStyle({required this.back, required this.plank});

  final String back;
  final String plank;

  static const oak = ShelfStyle(back: 'assets/textures/oak_dark.webp', plank: 'assets/textures/oak_plank.webp');
}

/// Яку деревину беруть полиці всередині вітрини.
class ShelfTheme extends InheritedWidget {
  const ShelfTheme({super.key, required this.style, required super.child});

  final ShelfStyle style;

  static ShelfStyle of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShelfTheme>()?.style ?? ShelfStyle.oak;

  @override
  bool updateShouldNotify(ShelfTheme oldWidget) => oldWidget.style != style;
}

/// Вітрина трофеїв — шафа з полицями (PO 2026-11-21; деревина — [ShelfStyle], типово морений дуб): задня стінка
/// з дошок (текстура `back`), рамка з дошки (`plank`, ще темніша, з фаскою), внутрішня тінь від рамки.
class TrophyShowcase extends StatelessWidget {
  const TrophyShowcase({super.key, required this.child, this.style = ShelfStyle.oak});

  final Widget child;
  final ShelfStyle style;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: const Color(0xFF2A190C),
          image: DecorationImage(
            image: AssetImage(style.plank),
            fit: BoxFit.cover,
            // srcATop, а не darken: на око те саме, але без окремого проміжного малювання щокадру
            colorFilter: const ColorFilter.mode(Color(0x99140A03), BlendMode.srcATop),
          ),
          boxShadow: [BoxShadow(color: const Color(0xFF1E1208).withValues(alpha: 0.45), blurRadius: 16, offset: const Offset(0, 6))],
        ),
        padding: const EdgeInsets.all(6), // рамка
        child: DecoratedBox(
          // фаска рамки: світла кромка згори, темна знизу
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: const Color(0xFF9C6B3C).withValues(alpha: 0.55)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFF3A2414),
                image: DecorationImage(image: AssetImage(style.back), fit: BoxFit.cover),
              ),
              child: DecoratedBox(
                // тінь від рамки всередину
                decoration: const BoxDecoration(
                  gradient: RadialGradient(radius: 1.05, colors: [Colors.transparent, Color(0x66140A03)], stops: [0.6, 1]),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                  child: ShelfTheme(style: style, child: child),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Полиця під медальйонами (деревина — [ShelfTheme], типово дуб): верхня грань світліша (на неї падає світло),
/// передня — темніша, під полицею — тінь на задню стінку.
class OakShelfPlank extends StatelessWidget {
  const OakShelfPlank({super.key});

  @override
  Widget build(BuildContext context) {
    final plank = ShelfTheme.of(context).plank;
    final wood = DecorationImage(image: AssetImage(plank), fit: BoxFit.cover);
    return Column(
        children: [
          Container(
            height: 7,
            decoration: BoxDecoration(
              color: const Color(0xFF6E4524),
              image: DecorationImage(
                image: AssetImage(plank),
                fit: BoxFit.cover,
                colorFilter: const ColorFilter.mode(Color(0x40F2C48A), BlendMode.srcATop),
              ),
            ),
          ),
          Container(
            height: 1,
            color: const Color(0xFFD9A86A).withValues(alpha: 0.55), // кромка
          ),
          // Тінь під полицею — градієнтом, а не розмитою тінню: на Impeller розмиття перемальовується
          // щокадру під час прокрутки (у магазині таких полиць десяток), градієнт — майже безкоштовний.
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                height: 10,
                decoration: BoxDecoration(color: const Color(0xFF3A2414), image: wood),
                foregroundDecoration: const BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x22000000), Color(0x88140A03)]),
                ),
              ),
              const Positioned(
                left: 0,
                right: 0,
                top: 10,
                height: 12,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                          begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x80000000), Color(0x00000000)]),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
  }
}
