import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:flutter_client/features/cat/cat_clip.dart';
import 'package:flutter_client/features/cat/cat_clips.g.dart';
import 'package:flutter_client/features/cat/cat_frames.dart';
import 'package:flutter_client/features/cat/cat_life.dart';
import 'package:flutter_client/features/profile/profile_cabin.dart' show CabinTag;
import 'package:flutter_client/features/shop/shop_wall.dart' show FrameClock;

/// Кадри кота — 24 на секунду (як у роликах кроку). Годинник іде, лише поки кіт на видимому екрані
/// рухається; сплячий кіт нерухомий — жодного таймера кадрів.
final cabinCatClock = FrameClock(24);

/// Скільки показувати підпис над котом.
const kCatNoteFor = Duration(milliseconds: 3200);

/// Між дотиками до сплячого — не довше, інакше рахунок знову з першого.
const kCatTapWindow = Duration(seconds: 6);

/// Кіт у кімнаті хатинки (PROD-004, PO 2026-12-17). Кіт один на весь застосунок ([CatLife]) — тут він лише
/// тоді, коли живе саме в цій кімнаті; спить нерухомо, сам прокидається, проходиться, сідає, вмивається, іде.
/// Сплячого: перші два дотики — ворушиться, третій — прокидається ([onWake]: подарунок) і йде в іншу кімнату.
/// Кіт, що йде, від дотику раз нявкає. Займає всю нижню частину кімнати; дотики ловить лише там, де кіт.
class CabinCatStage extends StatefulWidget {
  const CabinCatStage({
    super.key,
    required this.room,
    required this.scale,
    required this.ground,
    this.onWake,
    this.clips = kCatClips,
    this.load,
    this.life,
  });

  final CatRoom room;

  /// Пікселів екрана на одиницю ролика (ref).
  final double scale;

  /// Лінія підлоги — від верху сцени.
  final double ground;

  /// Третій дотик: кіт прокидається. [at] — середина кота на екрані (звідти летять спори).
  /// Повертає підпис над котом (напр. «Сьогодні кіт уже приніс подарунок») або null.
  final Future<String?> Function(Offset at)? onWake;

  final Map<CatClipId, CatClip> clips;
  final CatCodecLoader? load;

  /// Типово — [CatLife.instance].
  final CatLife? life;

  @override
  State<CabinCatStage> createState() => CabinCatStageState();
}

class CabinCatStageState extends State<CabinCatStage> with WidgetsBindingObserver {
  late final CatFrames _frames = CatFrames(load: widget.load);
  late CatLife _life = widget.life ?? CatLife.instance;
  final _repaint = ValueNotifier<int>(0);
  String? _note;
  Timer? _noteTimer;
  Timer? _wakeTimer;
  bool _visible = false;
  bool _foreground = true;

  bool _isForeground(AppLifecycleState? state) =>
      state == null || state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;
  bool _still = false;
  bool _ticking = false;

  /// Дотики до сплячого й коли — ворушіння.
  int _taps = 0;
  int _lastTap = 0;
  int? _stirAt;

  CatLife get life => _life;

  /// Для тестів: що зараз малюємо.
  CatPose? get pose => _pose;
  CatPose? _pose;

  /// Скільки дотиків уже є до пробудження (0–2).
  int get taps => _taps;

  /// Для тестів: чи йде годинник кадрів саме для цього кота.
  bool get ticking => _ticking;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);
    _life.addListener(_sync);
    _frames.addListener(_bump);
  }

  @override
  void didUpdateWidget(CabinCatStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.life ?? CatLife.instance;
    if (next != _life) {
      _life.removeListener(_sync);
      _life = next..addListener(_sync);
    }
    _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // поверх відкрито інше (картка, діалог) чи вкладку сховано — кіт не малюється заново
    _visible = TickerMode.valuesOf(context).enabled && (ModalRoute.isCurrentOf(context) ?? true);
    _still = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = _isForeground(state);
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _life.removeListener(_sync);
    _setTicking(false);
    _wakeTimer?.cancel();
    _frames.removeListener(_bump);
    _frames.dispose();
    _repaint.dispose();
    _noteTimer?.cancel();
    super.dispose();
  }

  void _bump() => _repaint.value++;

  void _setTicking(bool on) {
    if (on == _ticking) return;
    _ticking = on;
    if (on) {
      cabinCatClock
        ..addListener(_tick)
        ..attach();
    } else {
      cabinCatClock
        ..removeListener(_tick)
        ..detach();
    }
  }

  bool _stirringAt(int t) => _stirAt != null && t - _stirAt! < widget.clips[CatClipId.stir]!.totalMs;

  /// Що кіт робить зараз; годинник кадрів — лише коли рухається; інакше — таймер до наступної зміни.
  void _sync() {
    if (!mounted) return;
    // Keep the last painted frame while another route covers the cat.
    // CatLife preserves wall-clock movement; catch up immediately on return.
    if (!_visible || !_foreground) {
      _setTicking(false);
      _wakeTimer?.cancel();
      _wakeTimer = null;
      return;
    }
    final t = _life.now();
    _update(t);
    final moving = !_still && (_life.animatingIn(widget.room, t) || _stirringAt(t));
    _setTicking(moving);
    _wakeTimer?.cancel();
    _wakeTimer = null;
    if (_visible && !moving) {
      final wait = math.max(16, _life.nextChange(t) - t);
      _wakeTimer = Timer(Duration(milliseconds: wait), _sync);
    }
  }

  void _tick() {
    if (!mounted) return;
    final t = _life.now();
    _update(t);
    if (!_life.animatingIn(widget.room, t) && !_stirringAt(t)) _sync();
  }

  void _update(int t) {
    var p = _life.poseAt(widget.room, t, still: _still);
    if (p != null && p.clip == CatClipId.sleep && _stirringAt(t) && !_still) {
      final stir = widget.clips[CatClipId.stir]!;
      var e = t - _stirAt!;
      var f = 0;
      while (f < stir.frames - 1 && e >= stir.ms[f]) {
        e -= stir.ms[f];
        f++;
      }
      p = CatPose(CatClipId.stir, f, p.x, facingLeft: p.facingLeft);
    } else if (_stirAt != null && !_stirringAt(t)) {
      _stirAt = null;
    }
    final old = _pose;
    final changed = p?.clip != old?.clip || p?.frame != old?.frame || p?.x != old?.x || p?.facingLeft != old?.facingLeft;
    final kind = (p == null, p?.clip == CatClipId.sleep || p?.clip == CatClipId.stir);
    final oldKind = (old == null, old?.clip == CatClipId.sleep || old?.clip == CatClipId.stir);
    _pose = p;
    if (p != null) _frames.request(widget.clips[p.clip]!.asset, p.frame);
    if (changed) _bump();
    // з'явився / зник / заснув — змінюються кнопка для читача екрана й підпис
    if (kind != oldKind && mounted) setState(() {});
  }

  /// Де кіт зараз на сцені (полотно поточного кадру); null — кота тут немає.
  Rect? catRect() {
    final p = _pose;
    if (p == null) return null;
    return _rect(widget.clips[p.clip]!, p.x, p.facingLeft);
  }

  /// Видима частина сплячого кота.
  Rect? sleepingBody() {
    final p = _pose;
    if (p == null || (p.clip != CatClipId.sleep && p.clip != CatClipId.stir)) return null;
    final k = widget.scale;
    final r = catRect()!;
    final (a, b) = kCatSleepSpan;
    final l = p.facingLeft ? p.x - b : p.x + a;
    return Rect.fromLTRB(l * k, r.top, (l + b - a) * k, r.bottom);
  }

  Rect _rect(CatClip c, double x, bool left) {
    final k = widget.scale;
    // дивиться ліворуч — дзеркально: полотно [x - left - width, x - left]; праворуч — [x + left, x + left + width]
    final l = left ? x - c.left - c.width : x + c.left;
    return Rect.fromLTWH(l * k, widget.ground + c.top * k, c.width * k, c.height * k);
  }

  void tap() {
    final t = _life.now();
    final p = _pose;
    if (p == null) return;
    if (p.clip == CatClipId.sleep || p.clip == CatClipId.stir) {
      if (t - _lastTap > kCatTapWindow.inMilliseconds) _taps = 0;
      _lastTap = t;
      _taps++;
      if (_taps < 3) {
        _stirAt = t;
        _sync();
        return;
      }
      _taps = 0;
      _stirAt = null;
      final body = sleepingBody();
      if (!_life.wake(widget.room, t)) return;
      final box = context.findRenderObject() as RenderBox?;
      final at = body != null && box != null && box.hasSize ? box.localToGlobal(body.center) : Offset.zero;
      final wake = widget.onWake;
      if (wake == null) return;
      unawaited(wake(at).then((note) {
        if (!mounted || note == null || note.isEmpty) return;
        setState(() => _note = note);
        _noteTimer?.cancel();
        _noteTimer = Timer(kCatNoteFor, () {
          if (mounted) setState(() => _note = null);
        });
      }));
    } else if (p.clip == CatClipId.walk) {
      _life.meow(widget.room, t);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final width = c.maxWidth;
        final body = sleepingBody();
        final rect = catRect();
        return Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.deferToChild,
              // читач екрана — через кнопку на сплячому коті нижче, а не через усю сцену
              excludeFromSemantics: true,
              onTapUp: (_) => tap(),
              child: RepaintBoundary(
                child: CustomPaint(
                  key: const ValueKey('cabin-cat'),
                  painter: _CatPainter(this),
                ),
              ),
            ),
          ),
          // для читача екрана — кнопка на сплячому коті (не менше 48×48)
          if (body != null)
            Positioned.fromRect(
              rect: Rect.fromCenter(center: body.center, width: math.max(48, body.width * 0.7), height: math.max(48, body.height * 0.5)),
              child: Semantics(
                button: true,
                label: 'Кіт спить',
                hint: 'Торкніться тричі, щоб розбудити',
                onTap: tap,
                child: const SizedBox.expand(),
              ),
            ),
          if (_note != null && rect != null)
            Positioned(
              left: 0,
              right: 0,
              top: rect.top - 22,
              child: IgnorePointer(
                child: Align(
                  alignment: Alignment((rect.center.dx / math.max(1, width)) * 2 - 1, 0),
                  child: CabinTag(key: const ValueKey('cabin-cat-note'), label: _note!),
                ),
              ),
            ),
        ]);
      });
}

class _CatPainter extends CustomPainter {
  _CatPainter(this.s) : super(repaint: s._repaint);

  final CabinCatStageState s;

  @override
  void paint(Canvas canvas, Size size) {
    final p = s._pose;
    final img = s._frames.image;
    if (p == null || img == null) return;
    // малюємо кадр, який уже є, у рамці його кліпу (поки новий розкодовується — попередній)
    final shownAsset = s._frames.shown.$1;
    final clip = s.widget.clips.values.firstWhere((c) => c.asset == shownAsset, orElse: () => s.widget.clips[p.clip]!);
    final r = s._rect(clip, p.x, p.facingLeft);
    canvas.save();
    if (p.facingLeft) {
      // кіт у роликах дивиться праворуч — ліворуч малюємо дзеркально
      canvas.translate(r.left + r.width, r.top);
      canvas.scale(-1, 1);
    } else {
      canvas.translate(r.left, r.top);
    }
    canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), Offset.zero & r.size,
        Paint()..filterQuality = ui.FilterQuality.medium);
    canvas.restore();
  }

  @override
  bool? hitTest(Offset position) {
    // сплячий — лише видима частина клубочка; полотно ширше за кота — ловимо середину
    final body = s.sleepingBody();
    if (body != null) return body.inflate(6).contains(position);
    final r = s.catRect();
    if (r == null) return false;
    return r.deflate(math.min(r.width, r.height) * 0.12).contains(position);
  }

  @override
  bool shouldRepaint(_CatPainter old) => old.s != s;
}
