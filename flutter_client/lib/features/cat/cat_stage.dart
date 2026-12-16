import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:flutter_client/features/cat/cat_brain.dart';
import 'package:flutter_client/features/cat/cat_clip.dart';
import 'package:flutter_client/features/cat/cat_clips.g.dart';
import 'package:flutter_client/features/cat/cat_frames.dart';
import 'package:flutter_client/features/profile/profile_cabin.dart' show CabinTag;
import 'package:flutter_client/features/shop/shop_wall.dart' show FrameClock, FrameClockUser;

/// Кадри кота — 24 на секунду (як у роликах кроку); кадр просимо лише тоді, коли час справді зробив крок.
final cabinCatClock = FrameClock(24);

/// Скільки показувати підпис над котом.
const kCatNoteFor = Duration(milliseconds: 3200);

/// Кіт у кімнаті хатинки (PROD-004, PO 2026-12-16): спить біля буржуйки; перші два дотики — ворушиться,
/// третій — прокидається ([onWake]: тут нараховується подарунок), іде геть, згодом повертається.
/// Займає всю нижню частину кімнати; дотики ловить лише там, де кіт, — решта кнопок під ним працює.
class CabinCatStage extends StatefulWidget {
  const CabinCatStage({
    super.key,
    required this.scale,
    required this.ground,
    required this.sleepRight,
    this.onWake,
    this.clips = kCatClips,
    this.load,
    this.random,
  });

  /// Пікселів екрана на одиницю ролика (ref).
  final double scale;

  /// Лінія підлоги — від верху сцени.
  final double ground;

  /// Правий край сплячого кота (біля буржуйки) — від лівого краю сцени.
  final double sleepRight;

  /// Третій дотик: кіт прокидається. [at] — середина кота на екрані (звідти летять спори).
  /// Повертає підпис над котом (напр. «Сьогодні кіт уже приніс подарунок») або null.
  final Future<String?> Function(Offset at)? onWake;

  final Map<CatClipId, CatClip> clips;
  final CatCodecLoader? load;
  final math.Random? random;

  @override
  State<CabinCatStage> createState() => CabinCatStageState();
}

class CabinCatStageState extends State<CabinCatStage> with FrameClockUser<CabinCatStage> {
  late final CatFrames _frames = CatFrames(load: widget.load);
  final _repaint = ValueNotifier<int>(0);
  CatBrain? _brain;
  double _width = 0;
  final _watch = Stopwatch();
  int _lastMs = 0;
  String? _note;
  Timer? _noteTimer;

  @override
  FrameClock get clock => cabinCatClock;

  /// Для тестів.
  CatBrain? get brain => _brain;

  @override
  void initState() {
    super.initState();
    cabinCatClock.addListener(_tick);
    _frames.addListener(_bump);
  }

  @override
  void dispose() {
    cabinCatClock.removeListener(_tick);
    _frames.removeListener(_bump);
    _frames.dispose();
    _repaint.dispose();
    _noteTimer?.cancel();
    super.dispose();
  }

  void _bump() => _repaint.value++;

  CatBrain _make(double width) {
    final k = widget.scale;
    final sleepSpan = kCatSleepSpan;
    final walk = widget.clips[CatClipId.walk]!;
    // кіт дивиться ліворуч: видима частина — [x - span.2, x - span.1]
    final sleepX = widget.sleepRight / k + sleepSpan.$1;
    return CatBrain(
      clips: widget.clips,
      sleepX: sleepX,
      exitX: walk.left - 4,
      entryX: width / k + walk.left + walk.width + 4,
      random: widget.random,
    );
  }

  void _tick() {
    final b = _brain;
    if (b == null || !mounted) return;
    if (!_watch.isRunning) _watch.start();
    final now = _watch.elapsedMilliseconds;
    // після паузи (інша вкладка) не доганяємо пропущене
    final dt = (now - _lastMs).clamp(0, 200);
    _lastMs = now;
    b.advance(dt);
    _request();
  }

  void _request() {
    final p = _brain!.pose;
    if (!p.visible) {
      _bump();
      return;
    }
    _frames.request(widget.clips[p.clip]!.asset, p.frame);
    _bump();
  }

  /// Де кіт зараз на сцені (полотно поточного кадру).
  Rect? catRect() {
    final b = _brain;
    if (b == null || !b.pose.visible) return null;
    return _rect(widget.clips[b.pose.clip]!, b.pose.x);
  }

  Rect _rect(CatClip c, double x) {
    final k = widget.scale;
    // дзеркально: полотно [x - left - width, x - left]
    return Rect.fromLTWH((x - c.left - c.width) * k, widget.ground + c.top * k, c.width * k, c.height * k);
  }

  void tap() {
    final b = _brain;
    if (b == null) return;
    final r = b.tap();
    if (r != CatTap.wake) return;
    final rect = catRect();
    final box = context.findRenderObject() as RenderBox?;
    final at = rect != null && box != null && box.hasSize ? box.localToGlobal(rect.center) : Offset.zero;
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
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final width = c.maxWidth;
        if (_brain == null || (width - _width).abs() > 1) {
          _width = width;
          _brain = _make(width);
          _request();
        }
        final sleepRect = _rect(widget.clips[CatClipId.sleep]!, _brain!.sleepX);
        final rect = catRect();
        return Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.deferToChild,
              // читач екрана — через кнопку біля буржуйки нижче, а не через усю сцену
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
          // для читача екрана — кнопка там, де кіт спить
          Positioned.fromRect(
            // не менше 48×48 — правила зони натискання
            rect: Rect.fromCenter(
              center: sleepRect.center,
              width: math.max(48, sleepRect.width * 0.7),
              height: math.max(48, sleepRect.height * 0.7),
            ),
            child: Semantics(
              button: true,
              label: 'Кіт біля буржуйки',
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
    final b = s._brain;
    final img = s._frames.image;
    if (b == null || img == null || !b.pose.visible) return;
    // малюємо кадр, який уже є, у рамці його кліпу (поки новий розкодовується — попередній)
    final shownAsset = s._frames.shown.$1;
    final clip = s.widget.clips.values.firstWhere((c) => c.asset == shownAsset, orElse: () => s.widget.clips[b.pose.clip]!);
    final r = s._rect(clip, b.pose.x);
    canvas.save();
    // кіт дивиться ліворуч — дзеркально
    canvas.translate(r.left + r.width, r.top);
    canvas.scale(-1, 1);
    canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), Offset.zero & r.size,
        Paint()..filterQuality = ui.FilterQuality.medium);
    canvas.restore();
  }

  @override
  bool? hitTest(Offset position) {
    final r = s.catRect();
    if (r == null) return false;
    // полотно ширше за кота — ловимо середину
    return r.deflate(math.min(r.width, r.height) * 0.12).contains(position);
  }

  @override
  bool shouldRepaint(_CatPainter old) => old.s != s;
}
