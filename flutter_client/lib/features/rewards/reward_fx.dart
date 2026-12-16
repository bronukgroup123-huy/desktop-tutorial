import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/profile/profile_header.dart';
import 'package:flutter_client/features/shop/spores_screen.dart';

/// Анімація нарахувань (PO 2026-12-16): спори злітають золотими монетками, бали — медовими краплями.
///
/// Куди летять — у те, що вже є на екрані ([RewardTarget]): бали — у шкалу рівня в профілі, спори — у
/// табличку балансу в магазині (там же й віднімаються при купівлі). Якщо для спор такого місця на екрані
/// немає — зліва знизу з'являється банка. Бали без видимої шкали чекають у черзі, доки шкала з'явиться
/// (тест → назад у профіль → краплі долітають). Шар над усім застосунком (`MaterialApp.builder`);
/// нарахування — по черзі. Гостям нічого (у них немає ні спор, ні балів); «менше руху» — без польоту.

const kRewardCoinAsset = 'assets/rewards/coin.webp';
const kRewardDropAsset = 'assets/rewards/honey_drop.webp';

enum RewardCurrency { spores, points }

class RewardBurst {
  const RewardBurst({required this.currency, required this.amount, this.from, this.balanceAfter, this.ratingBefore, this.label});

  final RewardCurrency currency;

  /// Скільки нараховано; від'ємне — витрата (монетки летять до [from]).
  final int amount;

  /// Звідки летить (глобальні координати) — кнопка, кіт, результат тесту. `null` — центр екрана.
  final Offset? from;

  /// Баланс спор після нарахування, якщо сервер його повернув.
  final int? balanceAfter;

  /// Бали до нарахування (знімок профілю в мить нарахування: поки краплі чекають шкалу, профіль уже оновиться).
  final int? ratingBefore;

  /// Короткий підпис під лічильником банки («за сертифікат»).
  final String? label;
}

class RewardFxQueue extends Notifier<List<RewardBurst>> {
  @override
  List<RewardBurst> build() => const [];

  void fire(RewardBurst b) {
    if (b.amount == 0) return;
    state = [...state, b];
  }

  /// Перше нарахування, яке можна показати зараз ([can]); решта лишається в черзі.
  RewardBurst? take([bool Function(RewardBurst)? can]) {
    for (var i = 0; i < state.length; i++) {
      final b = state[i];
      if (can != null && !can(b)) continue;
      state = [...state.sublist(0, i), ...state.sublist(i + 1)];
      return b;
    }
    return null;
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
  container.read(rewardFxProvider.notifier).fire(RewardBurst(
        currency: currency,
        amount: amount,
        from: rewardOrigin(context),
        balanceAfter: balanceAfter,
        ratingBefore: currency == RewardCurrency.points ? container.read(meProvider).valueOrNull?.rating : null,
        label: label,
      ));
}

/// Скільки монеток летить: 1–5 — по одній на спору, далі 6…8.
int rewardTokenCount(int amount) {
  final a = amount.abs();
  if (a <= 5) return a;
  if (a <= 10) return 6;
  if (a <= 20) return 7;
  return 8;
}

/// Розклад однієї анімації (мс): поява, виліт кожної монетки, приліт, згасання.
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

  /// Скільки вже вилетіло (витрата: лічильник зменшується на вильоті).
  int launchedAt(double ms) {
    var n = 0;
    for (var i = 0; i < tokens; i++) {
      if (ms >= launch(i)) n++;
    }
    return n;
  }
}

// ─── Мішені: те, що вже є на екрані ─────────────────────────────────────────

/// Що показує мішень під час нарахування: лічильник, наповнення (шкала), спалах і примітка
/// («Новий рівень: …»). `null` — звичайний вигляд.
class RewardLive {
  const RewardLive({this.value, required this.fill, required this.glow, this.note});

  final int? value;
  final double fill;
  final double glow;
  final String? note;
}

/// Місце на екрані, куди летять монетки чи краплі: шкала рівня в профілі, табличка спор у магазині.
/// Під час нарахування [builder] отримує [RewardLive] (лічильник росте, шкала наливається), навколо —
/// медовий спалах на кожному прильоті. Мішень рахується, лише поки її видно (вкладка активна, зверху
/// не відкрито інший екран).
class RewardTarget extends StatefulWidget {
  const RewardTarget({super.key, required this.currency, required this.builder, this.radius = 10}) : slot = false;

  /// Порожнє місце, де шар сам показує банку (профіль: ліворуч від фото, під «Слідопит»). Береться й тоді,
  /// коли над екраном відкрито діалог (сертифікат) — банку видно поверх затемнення.
  const RewardTarget.jarSlot({super.key})
      : currency = RewardCurrency.spores,
        builder = _empty,
        radius = 0,
        slot = true;

  static Widget _empty(BuildContext context, RewardLive? live) => const SizedBox.expand();

  final RewardCurrency currency;
  final Widget Function(BuildContext context, RewardLive? live) builder;
  final double radius;
  final bool slot;

  @override
  State<RewardTarget> createState() => _RewardTargetState();
}

/// Усі мішені застосунку; шар слухає, щоб показати бали, які чекали на шкалу.
class _Targets extends ChangeNotifier {
  final _all = <_RewardTargetState>{};

  void changed() => notifyListeners();

  /// Спершу — мішень на верхньому екрані; далі — місце для банки на екрані під діалогом.
  _RewardTargetState? visible(RewardCurrency c, Size screen) {
    bool fits(_RewardTargetState t) {
      final r = t.rect;
      if (r == null || r.isEmpty) return false;
      return !(r.bottom < 0 || r.top > screen.height || r.right < 0 || r.left > screen.width);
    }

    for (final t in _all) {
      if (t.widget.currency == c && t._onstage && t._current && fits(t)) return t;
    }
    for (final t in _all) {
      if (t.widget.currency == c && t.widget.slot && t._onstage && fits(t)) return t;
    }
    return null;
  }
}

final _targets = _Targets();

class _RewardTargetState extends State<RewardTarget> {
  final live = ValueNotifier<RewardLive?>(null);
  bool _onstage = false;
  bool _current = false;

  Rect? get rect {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  void initState() {
    super.initState();
    _targets._all.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // вкладка активна й екран не закритий іншим (непрозорим) — TickerMode; зверху нічого — поточний маршрут
    final onstage = TickerMode.valuesOf(context).enabled, current = ModalRoute.isCurrentOf(context) ?? true;
    if (onstage == _onstage && current == _current) return;
    _onstage = onstage;
    _current = current;
    // після кадру: розмір і місце вже відомі
    WidgetsBinding.instance.addPostFrameCallback((_) => _targets.changed());
  }

  @override
  void dispose() {
    _targets._all.remove(this);
    live.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<RewardLive?>(
        valueListenable: live,
        builder: (context, l, _) {
          final child = widget.builder(context, l);
          // місце для банки світиться саме (сяйво за банкою), тут рамки не треба
          if (l == null || l.glow <= 0 || widget.slot) return child;
          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.radius),
              boxShadow: [BoxShadow(color: const Color(0xFFFFC34D).withValues(alpha: 0.6 * l.glow), blurRadius: 16, spreadRadius: 1)],
            ),
            child: child,
          );
        },
      );
}

// ─── Шар ────────────────────────────────────────────────────────────────────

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
    required this.target,
    required this.before,
    required this.after,
    required this.fillBefore,
    required this.fillAfter,
    required this.note,
    required this.seed,
  });

  final RewardBurst burst;
  final RewardTimeline timeline;

  /// Мішень на екрані; `null` — банка зліва знизу (лише для спор).
  final _RewardTargetState? target;

  /// Лічильник до і після; `null` — невідомо, показуємо лише «+N».
  final int? before;
  final int? after;

  /// Наповнення банки чи шкали до і після, 0…1.
  final double fillBefore;
  final double fillAfter;

  /// «Новий рівень: …».
  final String? note;
  final int seed;

  bool get spores => burst.currency == RewardCurrency.spores;
  bool get spend => burst.amount < 0;
}

/// Стан кадру: скільки долетіло (частка), лічильник, наповнення, спалах.
typedef _Frame = ({double k, int? value, double fill, double glow, bool done});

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
    _targets.addListener(_schedule);
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  @override
  void dispose() {
    _targets.removeListener(_schedule);
    _c.dispose();
    super.dispose();
  }

  void _schedule() {
    if (_play != null || ref.read(rewardFxProvider).isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
    WidgetsBinding.instance.scheduleFrame();
  }

  Size get _screen => MediaQuery.sizeOf(context);

  bool get _reduce => MediaQuery.maybeDisableAnimationsOf(context) == true;

  void _next() {
    if (!mounted || _play != null) return;
    final me = ref.read(meProvider).valueOrNull;
    final queue = ref.read(rewardFxProvider.notifier);
    // гостям і без сесії — нічого: у них немає ні спор, ні балів
    if (me == null || me.isGuest) {
      while (queue.take() != null) {}
      return;
    }
    // бали — лише коли видно шкалу рівня; спори — завжди (без таблички — банка)
    final burst = queue.take((b) => b.currency == RewardCurrency.spores || _targets.visible(b.currency, _screen) != null);
    if (burst == null) return;
    final play = _prepare(burst);
    _arrived = 0;
    setState(() => _play = play);
    _c.duration = Duration(milliseconds: _reduce ? 1800 : play.timeline.total);
    _c.forward(from: 0);
  }

  _Play _prepare(RewardBurst b) {
    final tl = RewardTimeline(rewardTokenCount(b.amount));
    final target = _targets.visible(b.currency, _screen);
    _seed++;
    if (b.currency == RewardCurrency.spores) {
      var after = b.balanceAfter;
      final cached = ref.read(sporesProvider).valueOrNull?.balance;
      after ??= cached == null ? null : cached + b.amount;
      final before = after == null ? null : after - b.amount;
      return _Play(
        burst: b,
        timeline: tl,
        target: target,
        before: before,
        after: after,
        fillBefore: sporeJarFill(before ?? 40),
        fillAfter: sporeJarFill(after ?? 40),
        note: null,
        seed: _seed,
      );
    }
    final me = ref.read(meProvider).valueOrNull!;
    final level = me.level;
    final before = b.ratingBefore ?? me.rating - b.amount, after = before + b.amount;
    double fb, fa;
    String? note;
    if (level == null) {
      fb = fa = 0;
    } else if (before < level.from) {
      // профіль уже оновився й рівень новий: шкала наливається з нуля
      fb = 0;
      fa = level.progress(after);
      note = 'Новий рівень: ${level.label}';
    } else if (level.to != null && after > level.to!) {
      fb = level.progress(before);
      fa = 1;
      note = level.nextLabel == null ? null : 'Новий рівень: ${level.nextLabel}';
    } else {
      fb = level.progress(before);
      fa = level.progress(after);
    }
    return _Play(burst: b, timeline: tl, target: target, before: before, after: after, fillBefore: fb, fillAfter: fa, note: note, seed: _seed);
  }

  _Frame _frame(_Play p, double ms) {
    final tl = p.timeline;
    final n = _reduce ? tl.tokens : (p.spend ? tl.launchedAt(ms) : tl.arrivedAt(ms));
    final k = tl.tokens == 0 ? 1.0 : n / tl.tokens;
    final value = p.before == null ? null : (p.before! + (p.after! - p.before!) * k).round();
    var glow = 0.0;
    if (!_reduce) {
      for (var i = 0; i < tl.tokens; i++) {
        final d = ms - (p.spend ? tl.launch(i) : tl.arrive(i));
        if (d >= 0 && d < 260) glow = math.max(glow, 1 - d / 260);
      }
    }
    return (k: k, value: value, fill: p.fillBefore + (p.fillAfter - p.fillBefore) * k, glow: glow, done: k >= 1);
  }

  double get _ms => _c.value * (_play?.timeline.total ?? 0);

  void _tick() {
    final p = _play;
    if (p == null) return;
    final f = _frame(p, _reduce ? 0 : _ms);
    p.target?.live.value = RewardLive(value: f.value, fill: f.fill, glow: f.glow, note: f.done ? p.note : null);
    final n = (f.k * p.timeline.tokens).round();
    if (n != _arrived) {
      _arrived = n;
      if (!_reduce) n == p.timeline.tokens ? HapticFeedback.lightImpact() : HapticFeedback.selectionClick();
    }
  }

  void _finish() {
    final p = _play;
    if (p != null) {
      if (p.target != null && p.target!.mounted) p.target!.live.value = null;
      if (p.spores) ref.invalidate(sporesProvider);
      // бали: профіль ще старий — підтягнути, щоб шкала не стрибнула назад
      final me = ref.read(meProvider).valueOrNull;
      if (!p.spores && me != null && p.after != null && me.rating < p.after!) ref.read(meProvider.notifier).refresh().ignore();
    }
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
                builder: (context, _) => _RewardScene(play: p, ms: _reduce ? 0 : _ms, t: _c.value, reduce: _reduce, frame: _frame(p, _reduce ? 0 : _ms)),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// Один кадр: банка (якщо немає мішені), монетки в польоті, «+N» над мішенню.
class _RewardScene extends StatelessWidget {
  const _RewardScene({required this.play, required this.ms, required this.t, required this.reduce, required this.frame});

  final _Play play;
  final double ms;
  final double t;
  final bool reduce;
  final _Frame frame;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final size = c.biggest;
        final pad = MediaQuery.paddingOf(context);
        final tl = play.timeline;
        final double show;
        if (reduce) {
          show = t < 0.85 ? 1 : (1 - (t - 0.85) / 0.15);
        } else {
          final appear = (ms / RewardTimeline.appear).clamp(0.0, 1.0);
          final fade = ((ms - tl.lastArrival - RewardTimeline.hold) / RewardTimeline.fade).clamp(0.0, 1.0);
          show = Curves.easeOutBack.transform(appear) * (1 - fade);
        }
        final slot = play.target?.widget.slot ?? false;
        final target = slot ? null : play.target?.rect;
        final slotRect = slot ? play.target?.rect : null;
        final jar = target == null && slotRect == null ? _jarRect(size, pad) : null;
        final Offset mouth;
        if (target != null) {
          mouth = _anchor(target);
        } else if (slotRect != null) {
          final jh = _slotJarHeight(slotRect);
          mouth = Offset(slotRect.center.dx - jh * SporeJar.aspect * 0.05, slotRect.top + jh * 0.42);
        } else {
          mouth = jar!.topLeft + const Offset(10 + _kJarH * SporeJar.aspect / 2, 8 + _kJarH * 0.4);
        }
        final from = play.burst.from ?? Offset(size.width / 2, size.height * 0.55);
        return Stack(clipBehavior: Clip.none, children: [
          if (jar != null && show > 0)
            Positioned.fromRect(
              rect: jar,
              child: Opacity(
                opacity: show.clamp(0.0, 1.0),
                child: Transform.scale(
                  alignment: Alignment.bottomLeft,
                  scale: 0.85 + 0.15 * show.clamp(0.0, 1.0) + 0.05 * frame.glow,
                  child: _JarBadge(frame: frame, play: play),
                ),
              ),
            ),
          if (slotRect != null && show > 0)
            Positioned(
              left: slotRect.left,
              top: slotRect.top,
              width: slotRect.width,
              child: Opacity(
                opacity: show.clamp(0.0, 1.0),
                child: Transform.scale(
                  alignment: Alignment.topCenter,
                  scale: 0.85 + 0.15 * show.clamp(0.0, 1.0) + 0.05 * frame.glow,
                  child: _JarInPlace(frame: frame, play: play, jarHeight: _slotJarHeight(slotRect)),
                ),
              ),
            ),
          // «+N» над мішенню: спливає й гасне
          if (target != null && show > 0) _floatingDelta(target),
          if (!reduce)
            for (var i = 0; i < tl.tokens; i++) ..._token(i, play.spend ? mouth : from, play.spend ? from : mouth, size),
        ]);
      });

  /// Банка в місці профілю: до 96 заввишки, лишаючи місце під лічильник.
  static double _slotJarHeight(Rect r) => math.min(96.0, math.max(56.0, r.height - 52));

  /// Банка зліва знизу, над нижньою панеллю (екрани без таблички спор і без місця для банки).
  static Rect _jarRect(Size size, EdgeInsets pad) {
    const w = 200.0, h = _kJarH + 16;
    return Rect.fromLTWH(12, size.height - pad.bottom - 72 - 14 - h, math.min(w, size.width - 24), h);
  }

  /// Куди саме падає: у шкалі — у край меду, на табличці спор — у монетку зліва.
  Offset _anchor(Rect r) => play.spores
      ? Offset(r.left + 18, r.center.dy)
      : Offset(r.left + r.width * play.fillAfter.clamp(0.04, 0.96), r.top + 5);

  Widget _floatingDelta(Rect r) {
    final rise = (ms - RewardTimeline.appear) / (play.timeline.total - RewardTimeline.appear);
    // над мішенню; якщо вона під самим верхом екрана (табличка в заголовку) — під нею, спливає вниз
    final below = r.top < 60;
    final drift = 18 * rise.clamp(0.0, 1.0);
    final y = below ? r.bottom + 28 + drift : r.top - 6 - drift;
    final hold = reduce ? 1.0 : (1 - ((rise - 0.75) / 0.25).clamp(0.0, 1.0));
    return Positioned(
      left: r.left,
      width: r.width,
      top: y - 22,
      height: 22,
      child: Opacity(
        opacity: (frame.k > 0 || reduce ? hold : 0.0).clamp(0.0, 1.0),
        child: Center(
          child: Text(
            _deltaLabel(play),
            key: const ValueKey('reward-delta'),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: play.spend ? const Color(0xFFFFC9A8) : const Color(0xFFFFD873),
              shadows: const [Shadow(color: Color(0xCC000000), blurRadius: 4, offset: Offset(0, 1))],
            ),
          ),
        ),
      ),
    );
  }

  /// Монетка (крапля) в польоті й іскристий слід за нею.
  List<Widget> _token(int i, Offset a, Offset b, Size size) {
    final tl = play.timeline;
    final p = (ms - tl.launch(i)) / RewardTimeline.flight;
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
    final big = coin ? 46.0 : 40.0, small = coin ? 22.0 : 20.0;
    final s = play.spend ? small + (big - small) * e : big - (big - small) * e;
    final out = <Widget>[];
    for (var j = 1; j <= 5; j++) {
      final tp = e - j * 0.035;
      if (tp <= 0) break;
      final q = at(tp);
      final rs = (coin ? 7.0 : 5.0) * (1 - j / 7);
      out.add(Positioned(
        left: q.dx - rs,
        top: q.dy - rs,
        width: rs * 2,
        height: rs * 2,
        child: CustomPaint(painter: _SparkPainter(coin ? const Color(0xFFFFE7A0) : const Color(0xFFFFC34D), (1 - j / 6) * 0.9)),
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

const _kInkShadow = [Shadow(color: Color(0xE6000000), blurRadius: 6, offset: Offset(0, 1))];

/// Банка просто на тлі профілю (без плашки): золоте сяйво, під нею лічильник, «+N спор» і підпис.
class _JarInPlace extends StatelessWidget {
  const _JarInPlace({required this.frame, required this.play, required this.jarHeight});

  final _Frame frame;
  final _Play play;
  final double jarHeight;

  @override
  Widget build(BuildContext context) {
    final glow = frame.glow;
    return Semantics(
      liveRegion: true,
      label: _deltaLabel(play),
      child: Column(key: const ValueKey('reward-jar'), mainAxisSize: MainAxisSize.min, children: [
        Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
          Positioned(
            left: -jarHeight * 0.45,
            right: -jarHeight * 0.45,
            top: -jarHeight * 0.2,
            bottom: -jarHeight * 0.2,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [
                  const Color(0xFFFFD36B).withValues(alpha: 0.35 + 0.45 * glow),
                  const Color(0x00FFD36B),
                ]),
              ),
            ),
          ),
          SporeJar(fill: frame.fill, glow: glow, height: jarHeight),
        ]),
        const SizedBox(height: 2),
        if (frame.value != null)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('${frame.value}',
                key: const ValueKey('reward-counter'),
                style: const TextStyle(
                    fontFamily: AppTheme.serif, fontSize: 21, fontWeight: FontWeight.w800, color: kLevelInk, height: 1.1, shadows: _kInkShadow)),
          ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(_deltaLabel(play),
              key: const ValueKey('reward-delta'),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: play.spend ? const Color(0xFFFFC9A8) : const Color(0xFFFFD873),
                height: 1.15,
                shadows: _kInkShadow,
              )),
        ),
        if (play.burst.label != null && frame.done)
          Text(play.burst.label!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: kLevelInk, height: 1.2, shadows: _kInkShadow)),
      ]),
    );
  }
}

/// Банка спор зліва знизу на темній «скляній» плашці з медовою облямівкою, що спалахує на кожному прильоті;
/// праворуч — лічильник, «+N спор» і підпис.
class _JarBadge extends StatelessWidget {
  const _JarBadge({required this.frame, required this.play});

  final _Frame frame;
  final _Play play;

  @override
  Widget build(BuildContext context) {
    final glow = frame.glow;
    return Semantics(
      liveRegion: true,
      label: _deltaLabel(play),
      child: Container(
        key: const ValueKey('reward-jar'),
        padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
        decoration: BoxDecoration(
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
        ),
        child: Row(children: [
          Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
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
            SporeJar(fill: frame.fill, glow: glow, height: _kJarH),
          ]),
          const SizedBox(width: 10),
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (frame.value != null)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('${frame.value}',
                      key: const ValueKey('reward-counter'),
                      style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 24, fontWeight: FontWeight.w800, color: kLevelInk, height: 1.1)),
                ),
              Text(_deltaLabel(play),
                  key: const ValueKey('reward-delta'),
                  style: TextStyle(
                    fontSize: frame.value == null ? 17 : 14,
                    fontWeight: FontWeight.w800,
                    color: play.spend ? const Color(0xFFFFC9A8) : const Color(0xFFFFD873),
                    height: 1.15,
                  )),
              if (play.burst.label != null && frame.done)
                Text(play.burst.label!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: kLevelInk, height: 1.2)),
            ]),
          ),
        ]),
      ),
    );
  }
}
