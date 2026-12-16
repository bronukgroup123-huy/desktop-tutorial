import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/profile/profile_header.dart';
import 'package:flutter_client/features/shop/spores_screen.dart';

/// Анімація нарахувань (PO 2026-12-16): спори злітають золотими монетками в банку, бали —
/// медовими краплями в шкалу рівня. Витрата — навпаки, монетки летять із банки до товару.
/// Шар над усім застосунком (`MaterialApp.builder`); нарахування — у черзі, одне за одним.
/// Гостям нічого не показується (у них немає ні спор, ні балів); «менше руху» — без польоту.

const kRewardCoinAsset = 'assets/rewards/coin.webp';
const kRewardDropAsset = 'assets/rewards/honey_drop.webp';

enum RewardCurrency { spores, points }

class RewardBurst {
  const RewardBurst({required this.currency, required this.amount, this.from, this.balanceAfter, this.label});

  final RewardCurrency currency;

  /// Скільки нараховано; від'ємне — витрата (монетки летять із банки до [from]).
  final int amount;

  /// Звідки летить (глобальні координати) — кнопка, кіт, результат тесту. `null` — центр екрана.
  final Offset? from;

  /// Баланс після нарахування, якщо сервер його повернув.
  final int? balanceAfter;

  /// Короткий підпис під лічильником («за сертифікат»).
  final String? label;
}

class RewardFxQueue extends Notifier<List<RewardBurst>> {
  @override
  List<RewardBurst> build() => const [];

  void fire(RewardBurst b) {
    if (b.amount == 0) return;
    state = [...state, b];
  }

  RewardBurst? take() {
    if (state.isEmpty) return null;
    final b = state.first;
    state = state.sublist(1);
    return b;
  }
}

final rewardFxProvider = NotifierProvider<RewardFxQueue, List<RewardBurst>>(RewardFxQueue.new);

/// Центр віджета [context] у глобальних координатах — звідки злітають монетки.
Offset? rewardOrigin(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize || !box.attached) return null;
  return box.localToGlobal(box.size.center(Offset.zero));
}

/// Показати нарахування з місця [context] (кнопка, картка). Без шару анімації — нічого не робить.
void showReward(BuildContext context, RewardCurrency currency, int amount, {int? balanceAfter, String? label}) {
  final ProviderContainer container;
  try {
    container = ProviderScope.containerOf(context, listen: false);
  } catch (_) {
    return; // поза ProviderScope (окремі тести віджетів) — без анімації
  }
  container.read(rewardFxProvider.notifier).fire(
        RewardBurst(currency: currency, amount: amount, from: rewardOrigin(context), balanceAfter: balanceAfter, label: label),
      );
}

/// Скільки монеток летить: 1–5 — по одній на спору, далі 6…8.
int rewardTokenCount(int amount) {
  final a = amount.abs();
  if (a <= 5) return a;
  if (a <= 10) return 6;
  if (a <= 20) return 7;
  return 8;
}

/// Розклад однієї анімації (мс): поява мішені, виліт кожної монетки, приліт, згасання.
class RewardTimeline {
  RewardTimeline(this.tokens);

  final int tokens;

  static const appear = 260;
  static const gap = 90;
  static const flight = 700;
  static const hold = 700;
  static const fade = 320;

  int launch(int i) => appear + i * gap;
  int arrive(int i) => launch(i) + flight;
  int get lastArrival => arrive(tokens - 1);
  int get total => lastArrival + hold + fade;

  /// Скільки монеток уже долетіло на мить [ms].
  int arrivedAt(double ms) {
    var n = 0;
    for (var i = 0; i < tokens; i++) {
      if (ms >= arrive(i)) n++;
    }
    return n;
  }
}

class RewardFxLayer extends ConsumerStatefulWidget {
  const RewardFxLayer({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<RewardFxLayer> createState() => _RewardFxLayerState();
}

class _Play {
  _Play({
    required this.burst,
    required this.timeline,
    required this.before,
    required this.after,
    required this.fillBefore,
    required this.fillAfter,
    required this.levelUp,
    required this.seed,
    this.levelName,
  });

  final RewardBurst burst;
  final RewardTimeline timeline;

  /// Лічильник до і після (баланс спор або бали); `null` — невідомо, показуємо лише «+N».
  final int? before;
  final int? after;

  /// Наповнення банки чи шкали до і після, 0…1.
  final double fillBefore;
  final double fillAfter;

  /// «Новий рівень: …» — бали перейшли межу рівня.
  final String? levelUp;
  final int seed;

  /// Назва поточного рівня — підпис під шкалою.
  final String? levelName;

  bool get spores => burst.currency == RewardCurrency.spores;
  bool get spend => burst.amount < 0;
}

class _RewardFxLayerState extends ConsumerState<RewardFxLayer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this)
    ..addListener(_tick)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _finish();
    });

  _Play? _play;
  int _arrived = 0;
  var _seed = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _next() {
    if (!mounted || _play != null) return;
    final burst = ref.read(rewardFxProvider.notifier).take();
    if (burst == null) return;
    final play = _prepare(burst);
    if (play == null) {
      _next();
      return;
    }
    _arrived = 0;
    setState(() => _play = play);
    final ms = MediaQuery.maybeDisableAnimationsOf(context) == true ? 1800 : play.timeline.total;
    _c.duration = Duration(milliseconds: ms);
    _c.forward(from: 0);
  }

  _Play? _prepare(RewardBurst b) {
    final me = ref.read(meProvider).valueOrNull;
    // гостям і без сесії — нічого: у них немає ні спор, ні балів
    if (me == null || me.isGuest) return null;
    final tl = RewardTimeline(rewardTokenCount(b.amount));
    _seed++;
    if (b.currency == RewardCurrency.spores) {
      int? after = b.balanceAfter;
      final cached = ref.read(sporesProvider).valueOrNull?.balance;
      after ??= cached == null ? null : cached + b.amount;
      final before = after == null ? null : after - b.amount;
      return _Play(
        burst: b,
        timeline: tl,
        before: before,
        after: after,
        fillBefore: sporeJarFill(before ?? 40),
        fillAfter: sporeJarFill(after ?? 40),
        levelUp: null,
        seed: _seed,
      );
    }
    // бали: з профілю, який ще не оновився (рахуємо «після» самі)
    final before = me.rating, after = me.rating + b.amount;
    final level = me.level;
    final up = level != null && level.to != null && after > level.to! && level.nextLabel != null;
    return _Play(
      burst: b,
      timeline: tl,
      before: before,
      after: after,
      fillBefore: level?.progress(before) ?? 0,
      fillAfter: up ? 1 : (level?.progress(after) ?? 0),
      levelUp: up ? level.nextLabel : null,
      seed: _seed,
      levelName: level?.label,
    );
  }

  void _tick() {
    final p = _play;
    if (p == null) return;
    final ms = _c.value * p.timeline.total;
    final n = _reduce ? p.timeline.tokens : p.timeline.arrivedAt(ms);
    if (n != _arrived) {
      _arrived = n;
      if (!_reduce) n == p.timeline.tokens ? HapticFeedback.lightImpact() : HapticFeedback.selectionClick();
    }
  }

  bool get _reduce => MediaQuery.maybeDisableAnimationsOf(context) == true;

  void _finish() {
    final p = _play;
    if (p != null && p.spores) ref.invalidate(sporesProvider);
    setState(() => _play = null);
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(rewardFxProvider, (_, next) {
      if (next.isNotEmpty && _play == null) WidgetsBinding.instance.addPostFrameCallback((_) => _next());
    });
    final p = _play;
    return Stack(fit: StackFit.expand, children: [
      widget.child,
      if (p != null)
        Positioned.fill(
          child: IgnorePointer(
            child: Material(
              type: MaterialType.transparency,
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, _) => _RewardScene(play: p, ms: _c.value * (_reduce ? 0 : p.timeline.total), reduce: _reduce, t: _c.value),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// Один кадр: мішень (банка чи дощечка), монетки в польоті, «+N».
class _RewardScene extends StatelessWidget {
  const _RewardScene({required this.play, required this.ms, required this.reduce, required this.t});

  final _Play play;
  final double ms;
  final bool reduce;
  final double t;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final size = c.biggest;
        final pad = MediaQuery.paddingOf(context);
        final tl = play.timeline;
        // поява й згасання мішені
        final double show;
        if (reduce) {
          show = t < 0.85 ? 1 : (1 - (t - 0.85) / 0.15);
        } else {
          final appear = (ms / RewardTimeline.appear).clamp(0.0, 1.0);
          final fade = ((ms - tl.lastArrival - RewardTimeline.hold) / RewardTimeline.fade).clamp(0.0, 1.0);
          show = Curves.easeOutBack.transform(appear).clamp(0.0, 1.2) * (1 - fade);
        }
        final arrived = reduce ? tl.tokens : tl.arrivedAt(ms);
        final k = tl.tokens == 0 ? 1.0 : arrived / tl.tokens;
        // витрата: лічильник зменшується, коли монетка вилітає з банки
        final launched = reduce ? tl.tokens : [for (var i = 0; i < tl.tokens; i++) if (ms >= tl.launch(i)) i].length;
        final kk = play.spend ? launched / math.max(1, tl.tokens) : k;
        final value = play.before == null ? null : (play.before! + (play.after! - play.before!) * kk).round();
        final fill = play.fillBefore + (play.fillAfter - play.fillBefore) * kk;
        // спалах на кожному прильоті
        var glow = 0.0;
        if (!reduce) {
          for (var i = 0; i < tl.tokens; i++) {
            final d = ms - (play.spend ? tl.launch(i) : tl.arrive(i));
            if (d >= 0 && d < 260) glow = math.max(glow, 1 - d / 260);
          }
        }
        final target = _target(size, pad);
        final from = play.burst.from ?? Offset(size.width / 2, size.height * 0.55);
        return Stack(clipBehavior: Clip.none, children: [
          if (show > 0)
            Positioned(
              left: target.rect.left,
              top: target.rect.top,
              width: target.rect.width,
              height: target.rect.height,
              child: Opacity(
                opacity: show.clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: 0.85 + 0.15 * show.clamp(0.0, 1.0) + 0.05 * glow,
                  child: play.spores
                      ? _JarTarget(fill: fill, glow: glow, value: value, play: play, done: k >= 1)
                      : _PlankTarget(fill: fill, glow: glow, value: value, play: play, done: k >= 1),
                ),
              ),
            ),
          if (!reduce)
            for (var i = 0; i < tl.tokens; i++)
              ..._token(i, play.spend ? target.mouth : from, play.spend ? from : target.mouth, size),
        ]);
      });

  ({Rect rect, Offset mouth}) _target(Size size, EdgeInsets pad) {
    if (play.spores) {
      const w = 196.0;
      final rect = Rect.fromLTWH(size.width - w - 12, pad.top + 10, w, _kJarH + 16);
      // горло банки — праворуч у мішені
      const jarW = _kJarH * SporeJar.aspect;
      return (rect: rect, mouth: Offset(rect.right - 10 - jarW / 2, rect.top + 8 + _kJarH * 0.4));
    }
    final w = math.min(300.0, size.width - 32);
    final rect = Rect.fromLTWH((size.width - w) / 2, pad.top + 10, w, 76);
    // краплі падають у край меду на шкалі
    return (rect: rect, mouth: Offset(rect.left + 14 + (w - 28) * play.fillAfter.clamp(0.08, 0.96), rect.top + 39));
  }

  /// Монетка (крапля) в польоті й іскристий слід за нею.
  List<Widget> _token(int i, Offset a, Offset b, Size size) {
    final tl = play.timeline;
    final p = ((ms - tl.launch(i)) / RewardTimeline.flight);
    if (p <= 0 || p >= 1) return const [];
    final r = math.Random(play.seed * 31 + i);
    // дуга: контрольна точка вгору й убік, щоб монетки не летіли однією ниткою
    final side = (r.nextDouble() - 0.5) * size.width * 0.45;
    final ctrl = Offset((a.dx + b.dx) / 2 + side, math.min(a.dy, b.dy) - 60 - r.nextDouble() * 90);
    Offset at(double t) {
      final u = 1 - t;
      return a * (u * u) + ctrl * (2 * u * t) + b * (t * t);
    }

    final e = Curves.easeInOutCubic.transform(p);
    final pos = at(e);
    final coin = play.spores;
    final big = coin ? 46.0 : 40.0, small = coin ? 24.0 : 22.0;
    final s = play.spend ? small + (big - small) * e : big - (big - small) * e;
    final out = <Widget>[];
    // слід: кілька іскорок позаду, що гаснуть
    for (var j = 1; j <= 5; j++) {
      final tp = (e - j * 0.035);
      if (tp <= 0) break;
      final q = at(tp);
      final a0 = (1 - j / 6) * 0.9;
      final rs = (coin ? 7.0 : 5.0) * (1 - j / 7);
      out.add(Positioned(
        left: q.dx - rs,
        top: q.dy - rs,
        width: rs * 2,
        height: rs * 2,
        child: CustomPaint(painter: _SparkPainter(coin ? const Color(0xFFFFE7A0) : const Color(0xFFFFC34D), a0)),
      ));
    }
    // монетка обертається (стискаємо по ширині), крапля лише гойдається
    final flip = coin ? math.cos(e * math.pi * 4).abs().clamp(0.18, 1.0) : 1.0;
    final tilt = coin ? 0.0 : math.sin(e * math.pi * 3) * 0.18;
    final aspect = coin ? 142 / 144 : 102 / 144;
    out.add(Positioned(
      left: pos.dx - s * aspect / 2,
      top: pos.dy - s / 2,
      width: s * aspect,
      height: s,
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.rotationZ(tilt)..multiply(Matrix4.diagonal3Values(flip, 1, 1)),
        child: Image.asset(coin ? kRewardCoinAsset : kRewardDropAsset, key: ValueKey('reward-token-$i'), gaplessPlayback: true),
      ),
    ));
    return out;
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.color, this.alpha);

  final Color color;
  final double alpha;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2, w = r * 0.25;
    canvas.drawPath(
      Path()
        ..moveTo(c.dx, c.dy - r)
        ..quadraticBezierTo(c.dx + w, c.dy - w, c.dx + r, c.dy)
        ..quadraticBezierTo(c.dx + w, c.dy + w, c.dx, c.dy + r)
        ..quadraticBezierTo(c.dx - w, c.dy + w, c.dx - r, c.dy)
        ..quadraticBezierTo(c.dx - w, c.dy - w, c.dx, c.dy - r)
        ..close(),
      Paint()..color = color.withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.alpha != alpha || old.color != color;
}

String _deltaLabel(_Play p) {
  final n = p.burst.amount.abs();
  final word = p.spores ? profilePlural(n, 'спора', 'спори', 'спор') : profilePlural(n, 'бал', 'бали', 'балів');
  return '${p.spend ? '−' : '+'}$n $word';
}

const _kJarH = 80.0;

/// Темна «скляна» плашка під банкою чи шкалою: відокремлює нарахування від будь-якого фону під ним,
/// медова облямівка спалахує на кожному прильоті.
BoxDecoration _kBadge(double glow) => BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      gradient: const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xF2402410), Color(0xF22A170A)],
      ),
      border: Border.all(color: Color.lerp(const Color(0x80E0A84A), const Color(0xFFFFD873), glow)!, width: 1.2),
      boxShadow: [
        const BoxShadow(color: Color(0x99000000), blurRadius: 14, offset: Offset(0, 4)),
        if (glow > 0) BoxShadow(color: const Color(0xFFFFC34D).withValues(alpha: 0.5 * glow), blurRadius: 18),
      ],
    );

/// Лічильник і «+N» — ліворуч від банки.
class _Counter extends StatelessWidget {
  const _Counter({required this.value, required this.play, required this.done});

  final int? value;
  final _Play play;
  final bool done;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (value != null)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('$value',
                  key: const ValueKey('reward-counter'),
                  style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 24, fontWeight: FontWeight.w800, color: kLevelInk, height: 1.1)),
            ),
          Text(_deltaLabel(play),
              key: const ValueKey('reward-delta'),
              style: TextStyle(
                fontSize: value == null ? 17 : 14,
                fontWeight: FontWeight.w800,
                color: play.spend ? const Color(0xFFFFC9A8) : const Color(0xFFFFD873),
                height: 1.15,
              )),
          if (play.burst.label != null && done)
            Text(play.burst.label!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: kLevelInk, height: 1.2)),
        ]);
}

class _JarTarget extends StatelessWidget {
  const _JarTarget({required this.fill, required this.glow, required this.value, required this.play, required this.done});

  final double fill;
  final double glow;
  final int? value;
  final _Play play;
  final bool done;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        label: _deltaLabel(play),
        child: Container(
          key: const ValueKey('reward-jar'),
          padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
          decoration: _kBadge(glow),
          child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          Expanded(child: _Counter(value: value, play: play, done: done)),
          const SizedBox(width: 8),
          Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
            // золоте світіння за банкою
            Positioned(
              left: -18,
              right: -18,
              top: -10,
              bottom: -10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [
                    const Color(0xFFFFD36B).withValues(alpha: 0.30 + 0.40 * glow),
                    const Color(0x00FFD36B),
                  ]),
                ),
              ),
            ),
            SporeJar(fill: fill, glow: glow, height: _kJarH),
          ]),
        ]),
        ),
      );
}

class _PlankTarget extends StatelessWidget {
  const _PlankTarget({required this.fill, required this.glow, required this.value, required this.play, required this.done});

  final double fill;
  final double glow;
  final int? value;
  final _Play play;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final up = play.levelUp != null && done;
    return Semantics(
      liveRegion: true,
      label: up ? '${_deltaLabel(play)}. Новий рівень: ${play.levelUp}' : _deltaLabel(play),
      child: Container(
        key: const ValueKey('reward-plank'),
        padding: const EdgeInsets.fromLTRB(12, 7, 12, 8),
        decoration: _kBadge(glow),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Image.asset(kRewardDropAsset, height: 18),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                up ? 'Новий рівень: ${play.levelUp}' : (value == null ? 'Бали' : '$value ${profilePlural(value!, 'бал', 'бали', 'балів')}'),
                key: const ValueKey('reward-counter'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.serif,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: up ? const Color(0xFFFFD873) : kLevelInk,
                ),
              ),
            ),
            Text(_deltaLabel(play),
                key: const ValueKey('reward-delta'),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFFFFD873))),
          ]),
          const SizedBox(height: 6),
          ProfileLevelBar(value: fill, label: play.levelName ?? '', accent: const Color(0xFFFFC34D)),
        ]),
      ),
    );
  }
}
