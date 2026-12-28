import '../pro/pro_screen.dart';
import 'dart:async';

import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter/material.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/models/analysis.dart';
import 'package:flutter_client/data/models/forecast.dart' show IdentifyCard;
import 'package:flutter_client/features/analysis/mushroom_stickers.dart';
import 'package:flutter_client/features/analysis/weather_insight_view.dart';
import 'package:flutter_client/features/analysis/weather_scene.dart';
import 'package:flutter_client/features/forecast/forecast_planshet.dart';
import 'package:flutter_client/features/forecast/forecast_view.dart';
import 'package:flutter_client/core/perf_lab.dart';
import 'package:flutter_client/core/ui.dart' show WholeWordsText;

/// ▶ «Хвиля по днях» ззовні: значок стоїть у верхньому рядку «Прогнозу» поруч з
/// оновленням, картою й видаленням (ADR-015 §15.9).
class WeekPlayController extends ChangeNotifier {
  bool _playing = false;
  VoidCallback? _onPress;

  /// Зараз прокручуються дні.
  bool get playing => _playing;

  /// Натиснули ▶ / ⏸.
  void press() => _onPress?.call();

  void _set(bool v) {
    if (_playing == v) return;
    _playing = v;
    notifyListeners();
  }
}

/// Аналіз зроблено до появи анімації тижня — підказати оновити.
const kWeekAnimationStaleLabel = 'Анімація тижня з\'явиться після оновлення аналізу — натисніть ⟳ угорі.';

/// Результат аналізу ділянки (ADR-015): ліси в квадраті, погода, Top-1 / Top-2.
/// Лише рівні з готовими підписами із сервера — без відсотків.
/// Показується повноцінним екраном у вкладці «Прогноз» (див. ForecastScreen).
///
/// Смужка днів (ADR-015 §15.7): усі дні вже у відповіді — перемикання без запитів і без
/// списання аналізів, працює й без інтернету.
class AnalysisResultView extends StatefulWidget {
  const AnalysisResultView({
    super.key,
    required this.result,
    this.scrollController,
    this.onRefineForest,
    this.refineHintLabel,
    this.miniMapBuilder,
    this.playController,
    this.header,
    this.top,
    this.onRefresh,
    this.refreshing = false,
    this.staleLabel,
    this.onShowOnMap,
    this.onShare,
  });

  /// «Поділитися прогнозом» — під ⟳ праворуч від днів.
  final VoidCallback? onShare;

  /// ⟳ «Оновити аналіз» у записці дня; `null` — не можна (без мережі) або немає де.
  final VoidCallback? onRefresh;

  /// Аналіз саме оновлюється — замість ⟳ крутиться коло.
  final bool refreshing;

  /// Прогноз застарів і не оновився («Старий аналіз», «Прогноз від 12.11») — у записці замість дня.
  final String? staleLabel;

  /// ⤢ на мінікарті — відкрити ділянку на великій карті.
  final VoidCallback? onShowOnMap;

  final AnalysisResult result;

  /// Перший рядок аркуша: заголовок вкладки обабіч затискача.
  final Widget? top;

  /// Верх аркуша над картою: ділянки, дії, плашки (вкладка «Прогноз»).
  final Widget? header;

  /// ▶ у верхньому рядку екрана; `null` — значок стоїть над мінікартою.
  final WeekPlayController? playController;

  /// Мінікарта ділянки з грибами обраного дня (ADR-015 §15.9); `null` — без мінікарти.
  final Widget Function(List<StickerSpecies> species)? miniMapBuilder;
  final ScrollController? scrollController;

  /// «Уточнити ліс» (ADR-015 §15.6); `null` — кнопки немає (ліміт, офлайн, лісів немає).
  final VoidCallback? onRefineForest;

  /// «Уточнити ліс сьогодні можна ще 1 раз» — із сервера.
  final String? refineHintLabel;

  @override
  State<AnalysisResultView> createState() => _AnalysisResultViewState();
}

class _AnalysisResultViewState extends State<AnalysisResultView> {
  late String _selected = widget.result.date;

  /// Легенда лісу під картою розгорнута.
  bool _forestOpen = false;

  /// ▶ — прокрутити дні: на мінікарті видно, як росте й спадає хвиля.
  Timer? _play;

  @override
  void initState() {
    super.initState();
    widget.playController?._onPress = _onPlayPressed;
  }

  @override
  void dispose() {
    _play?.cancel();
    final c = widget.playController;
    if (c != null && c._onPress == _onPlayPressed) {
      c._onPress = null;
      c._playing = false; // без notify: екран теж може саме розбиратися
    }
    super.dispose();
  }

  void _stopPlay() {
    _play?.cancel();
    _play = null;
    widget.playController?._set(false);
  }

  void _togglePlay() {
    if (_play != null) {
      setState(_stopPlay);
      return;
    }
    final days = widget.result.days;
    if (days.length < 2) return;
    var i = 0;
    setState(() => _selected = days.first.date);
    _play = Timer.periodic(const Duration(milliseconds: 1300), (t) {
      i++;
      if (!mounted || i >= days.length) {
        t.cancel();
        if (mounted) setState(_stopPlay);
        return;
      }
      setState(() => _selected = days[i].date);
    });
    widget.playController?._set(true);
    setState(() {});
  }

  /// Гриби обраного дня для кошика мінікарти: усі зі шансом (старий результат — найкращий
  /// і альтернатива).
  List<StickerSpecies> _stickers(AnalysisResult r) {
    final basket = r.basket;
    if (basket != null) {
      return [
        for (final b in basket)
          StickerSpecies(
            type: b.type,
            name: b.name,
            level: b.level,
            levelLabel: b.levelLabel,
            color: b.levelColor,
            whenLabel: b.whenLabel,
          ),
      ];
    }
    return [
      for (final s in [r.top1, r.alternative])
        if (s != null)
          StickerSpecies(
            type: s.species.mushroomType,
            name: s.species.nameUa,
            level: s.species.level,
            levelLabel: s.species.levelLabel,
            color: s.species.levelColor,
            whenLabel: s.species.whenLabel,
          ),
    ];
  }

  /// ▶ натиснуто: є доступ (Pro / «Слідопит») — прокрутити дні; немає — пояснення.
  void _onPlayPressed() {
    final w = widget.result.weekAnimation;
    final String? message = w == null || widget.result.days.length < 2
        ? kWeekAnimationStaleLabel
        : (!w.allowed ? (w.lockedLabel ?? 'Анімація тижня недоступна') : null);
    if (message != null) {
      if(w!=null&&!w.allowed){openPro(context,message);return;}
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    _togglePlay();
  }

  AnalysisDay? get _day {
    for (final d in widget.result.days) {
      if (d.date == _selected) return d;
    }
    return null;
  }

  @override
  void didUpdateWidget(AnalysisResultView old) {
    super.didUpdateWidget(old);
    if (old.playController != widget.playController) {
      if (old.playController?._onPress == _onPlayPressed) old.playController!._onPress = null;
      widget.playController?._onPress = _onPlayPressed;
      widget.playController?._set(_play != null);
    }
    // Новий аналіз — обраний день лишається, якщо він є серед нових днів.
    if (!widget.result.days.any((d) => d.date == _selected)) _selected = widget.result.date;
  }

  void _showLocked() {
    final label = widget.result.lockedLabel;
    if (label == null) return;
    openPro(context,label);
  }

  @override
  Widget build(BuildContext context) {
    final day = _day;
    final r = day == null ? widget.result : widget.result.forDay(day);
    final muted = kPlanshetMuted;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final hasMap = widget.miniMapBuilder != null;
    final forestChip = _ForestChip(
      result: r,
      open: _forestOpen,
      onTap: () => setState(() => _forestOpen = !_forestOpen),
    );
    final canRefine = widget.onRefineForest != null || widget.refineHintLabel != null;
    final refine = canRefine ? _RefineButton(onRefine: widget.onRefineForest, hintLabel: widget.refineHintLabel) : null;
    final refineCompact =
        canRefine ? _RefineButton(onRefine: widget.onRefineForest, hintLabel: widget.refineHintLabel, compact: true) : null;
    final note = day != null || r.weather != null
        ? _VerdictNote(
            day: day,
            weather: r.weather,
            staleLabel: widget.staleLabel,
            nowHour: _nowHourIfToday(r.date),
            insight: widget.result.weatherInsight,
            selected: _selected,
            selectable: {for (final d in widget.result.days) d.date},
            onSelect: (date) => setState(() {
              _stopPlay();
              _selected = date;
            }),
          )
        : null;
    // ⟳ «Оновити аналіз» — праворуч від днів (PO 2026-12-25): оновлюються саме вони.
    final Widget? refreshButton = widget.onRefresh == null && !widget.refreshing
        ? null
        : IconButton(
            key: const ValueKey('reanalyze'),
            tooltip: 'Оновити аналіз',
            onPressed: widget.refreshing ? null : widget.onRefresh,
            color: widget.staleLabel != null ? AppTheme.accentOrange : kPlanshetInk,
            icon: widget.refreshing
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4, color: kPlanshetInk),
                  )
                : const Icon(Icons.refresh_rounded, size: 28),
          );
    // ⟳ і «Поділитися» — стовпчиком праворуч від днів.
    final Widget? refresh = refreshButton == null && widget.onShare == null
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (refreshButton != null) refreshButton,
              if (widget.onShare != null)
                IconButton(
                  key: const ValueKey('share-forecast'),
                  tooltip: 'Поділитися прогнозом',
                  onPressed: widget.onShare,
                  color: kPlanshetInk,
                  icon: const Icon(Icons.ios_share_rounded, size: 24),
                ),
            ],
          );
    // «Планшет лісника» (UI-048): усе — на аркуші, що гортається поверх лісової підстилки. Кожен
    // блок — окремий елемент списку (PO 2026-12-24: будуються й малюються лише ті, що на екрані).
    // Записка з головним (день, ймовірність, погода) — перед мапою, щоб її видно було одразу.
    final blocks = <Widget>[
      if (widget.header != null) widget.header!,
      // Дні — одразу під ділянками (PO 2026-12-25: на першому екрані видно дні, записку й усю мапу).
      if (widget.result.days.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: AnalysisDayStrip(
            days: widget.result.days,
            lockedDays: widget.result.lockedDays,
            selected: _selected,
            bestDate: widget.result.bestDay?.date,
            bestLabel: widget.result.bestDay?.label,
            trailing: refresh,
            onSelect: (date) => setState(() {
              _stopPlay();
              _selected = date;
            }),
            onLocked: _showLocked,
          ),
        )
      else if (refresh != null || (note == null && widget.staleLabel != null))
        // старий результат без днів: ⟳ праворуч, а стан прогнозу — тут, бо записки немає
        Row(
          children: [
            Expanded(
              child: note == null && widget.staleLabel != null
                  ? Text(widget.staleLabel!,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.accentOrange))
                  : const SizedBox.shrink(),
            ),
            if (refresh != null) refresh,
          ],
        ),
      if (note != null) Padding(padding: const EdgeInsets.only(top: 4, bottom: 10), child: note),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasMap)
            // Ліс і «Уточнити ліс» — поверх карти; легенда лісу розгортається під нею (PO 2026-12-22).
            // Уся мапа — над навігаційною панеллю на першому екрані (PO 2026-12-25).
            FitAboveBar(
              resetKey: '${widget.result.date}|${widget.staleLabel}|${widget.result.days.length}',
              child: WoodFrame(
              child: Stack(
                children: [
                  PerfLabBuilder(
                    builder: (context, lab) => lab.miniMap
                        ? widget.miniMapBuilder!(_stickers(r))
                        // лабораторія продуктивності: без мінікарти — порожній квадрат того самого розміру
                        : const AspectRatio(aspectRatio: 1, child: ColoredBox(color: Color(0xfff3f1ec))),
                  ),
                  // «Ліс» і ✎ «Уточнити ліс» — одним рядком ліворуч; праворуч лишається місце для ⤢ і ⓘ,
                  // тож на вузькій мапі нічого не налазить (PO 2026-12-25).
                  Positioned(
                    left: 6,
                    top: 0,
                    right: 54,
                    // на дуже вузькій мапі рядок трохи зменшується, а не вилазить за край
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [forestChip, if (refineCompact != null) refineCompact],
                      ),
                    ),
                  ),
                  // Кнопки мапи — на мапі (PO 2026-12-25): ⤢ — на велику карту, ▶ — хвиля по днях.
                  if (widget.onShowOnMap != null)
                    Positioned(
                      right: 0,
                      top: 0,
                      child: _MapIconButton(
                        tooltip: 'Показати на карті',
                        icon: Icons.open_in_full_rounded,
                        onPressed: widget.onShowOnMap!,
                      ),
                    ),
                  Positioned(
                    left: 6,
                    bottom: 6,
                    child: _MapPill(
                      key: const ValueKey('play-days'),
                      tooltip: _play == null ? 'Хвиля по днях' : 'Пауза',
                      icon: _play == null ? Icons.play_arrow_rounded : Icons.pause_rounded,
                      label: _play == null ? 'По днях' : 'Пауза',
                      onPressed: _onPlayPressed,
                    ),
                  ),
                  // День, який зараз на мінікарті, — під час «хвилі по днях».
                  if (_play != null && day != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 10,
                      child: Center(child: _MapTag(text: day.dayLabel, key: const ValueKey('minimap-day'))),
                    ),
                ],
              ),
            ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                forestChip,
                if (refine != null) refine,
                // без мінікарти «По днях» — тут, поруч (прокручує вкладки днів або пояснює, чому ні)
                _MapPill(
                  key: const ValueKey('play-days'),
                  tooltip: _play == null ? 'Хвиля по днях' : 'Пауза',
                  icon: _play == null ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  label: _play == null ? 'По днях' : 'Пауза',
                  onPressed: _onPlayPressed,
                ),
                if (widget.onShowOnMap != null)
                  _MapIconButton(tooltip: 'Показати на карті', icon: Icons.map_outlined, onPressed: widget.onShowOnMap!),
              ],
            ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: _forestOpen ? _ForestLegend(result: r) : const SizedBox(width: double.infinity),
          ),
        ],
      ),
      // Старий результат без днів — лише дата прогнозу.
      if (widget.result.days.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text('Прогноз на ${r.date}', style: TextStyle(fontSize: 13, color: muted)),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text('Що шукати',
            style: TextStyle(fontFamily: AppTheme.serif, fontSize: 18, fontWeight: FontWeight.bold, color: kPlanshetInk)),
      ),
      if (r.top1 == null)
        ForecastInfoCard(
          icon: Icons.eco_outlined,
          text: r.noDataReason ?? 'Цього дня немає видів, для яких склалися умови.',
        )
      else ...[
        _SpeciesBlock(item: r.top1!, primary: true, identify: r.identify[r.top1!.species.mushroomType]),
        if (r.alternative != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _SpeciesBlock(item: r.alternative!, identify: r.identify[r.alternative!.species.mushroomType]),
          ),
      ],
      // «Інші гриби сезону» — лише після натискання (рішення PO 2026-11-15).
      if (r.others.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: OtherSpeciesBlock(others: r.others)),
      for (final w in r.warnings)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: ForecastInfoCard(icon: Icons.warning_amber_rounded, text: w, color: AppTheme.accentOrange),
        ),
    ];
    return CustomScrollView(
      controller: widget.scrollController,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(kPlanshetMargin, widget.top == null ? 4 : 0, kPlanshetMargin, 24 + bottom),
          sliver: PlanshetSliver(
            titled: widget.top != null,
            children: [if (widget.top != null) widget.top!, ...blocks],
          ),
        ),
      ],
    );
  }
}

/// Вкладки днів (UI-048): дата («Ср 11») і позначка «сьогодні» / «завтра» замість обрізаного «Сьог»;
/// смужка кольору рівня згори, рівень словом і значком, погода. Дні під замком Pro — бліді з 🔒.
/// Висота смужки днів (PO 2026-12-25: 104 → 90 — без порожнього місця під написами).
const kDayStripHeight = 90.0;

class AnalysisDayStrip extends StatelessWidget {
  const AnalysisDayStrip({
    super.key,
    required this.days,
    required this.lockedDays,
    required this.selected,
    required this.onSelect,
    required this.onLocked,
    this.bestDate,
    this.bestLabel,
    this.trailing,
  });

  final List<AnalysisDay> days;
  final List<({String date, String dayLabel})> lockedDays;
  final String selected;
  final ValueChanged<String> onSelect;
  final VoidCallback onLocked;

  /// Найкращий день — ★ на його вкладці (PO 2026-12-25: замість окремого рядка під смужкою).
  final String? bestDate;
  final String? bestLabel;

  /// Праворуч від смужки, не гортається з нею (⟳ «Оновити аналіз»).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final list = SizedBox(
        height: kDayStripHeight,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final d in days)
              _DayTile(
                key: ValueKey('day-${d.date}'),
                date: d.date,
                fallbackLabel: d.dayLabel,
                levelColor: d.levelColor,
                best: d.date == bestDate ? (bestLabel ?? 'Найкращий день') : null,
                selected: d.date == selected,
                onTap: () => onSelect(d.date),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Рівень — не лише кольором, а й значком (для тих, хто погано розрізняє кольори).
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(levelIcon(d.level), size: 13, color: _ink(d.levelColor)),
                        const SizedBox(width: 1),
                        Text(
                          d.levelShortLabel,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _ink(d.levelColor)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(weatherIcon(d.weather?.icon), size: 17, color: const Color(0xFFC46A1E)),
                        if (d.approximate) const Text(' ≈', style: TextStyle(fontSize: 12, color: kPlanshetMuted)),
                      ],
                    ),
                  ],
                ),
              ),
            for (final l in lockedDays)
              _DayTile(
                key: ValueKey('locked-${l.date}'),
                date: l.date,
                fallbackLabel: l.dayLabel,
                selected: false,
                locked: true,
                onTap: onLocked,
                child: const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.lock_outline_rounded, size: 18, color: kPlanshetMuted),
                    Text('Pro', style: TextStyle(fontSize: 11, color: kPlanshetMuted)),
                  ],
                ),
              ),
          ],
        ),
      );
    return trailing == null ? list : Row(children: [Expanded(child: list), trailing!]);
  }
}

/// Колір рівня, затемнений до читабельного на папері (світло-зелений / жовтий інакше губляться).
Color _ink(Color c) => Color.lerp(c, kPlanshetInk, 0.5)!;

const _weekdays = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Нд'];

String _isoDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// «Ср 11» з дати; не дата — підпис із сервера.
String dayTabLabel(String date, String fallback) {
  final d = DateTime.tryParse(date);
  return d == null ? fallback : '${_weekdays[d.weekday - 1]} ${d.day}';
}

/// «сьогодні» / «завтра» за годинником телефона; інакше `null`.
String? dayTabMark(String date) {
  final n = clock.now();
  final today = DateTime(n.year, n.month, n.day);
  if (date == _isoDay(today)) return 'сьогодні';
  if (date == _isoDay(today.add(const Duration(days: 1)))) return 'завтра';
  return null;
}

class _DayTile extends StatelessWidget {
  const _DayTile({
    super.key,
    required this.date,
    required this.fallbackLabel,
    required this.selected,
    required this.onTap,
    required this.child,
    this.levelColor,
    this.locked = false,
    this.best,
  });

  /// Підпис найкращого дня — ★ у куті вкладки; `null` — звичайний день.
  final String? best;

  final String date;
  final String fallbackLabel;
  final Color? levelColor;
  final bool selected;
  final bool locked;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mark = dayTabMark(date);
    final fg = locked ? kPlanshetMuted : kPlanshetInk;
    final tile = Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: locked ? const Color(0xFFEFE5CF) : (selected ? Colors.white : const Color(0xFFFBF5E7)),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: selected ? kPlanshetInk : kPlanshetLine, width: selected ? 2 : 1),
        ),
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 72,
            child: Column(
              children: [
                // смужка кольору рівня — як кольоровий язичок картотеки
                Container(height: 6, color: levelColor ?? const Color(0xFFCDBF9F)),
                Expanded(
                  // великий шрифт: плитка фіксованої висоти — вміст зменшується, а не вилазить
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(3, 4, 3, 4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            dayTabLabel(date, fallbackLabel),
                            style: TextStyle(fontSize: 15, fontWeight: selected ? FontWeight.w800 : FontWeight.w600, color: fg),
                          ),
                          Text(
                            mark ?? ' ',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: mark == null ? fg : const Color(0xFF9A5B14)),
                          ),
                          const SizedBox(height: 2),
                          child,
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (best == null) return tile;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        tile,
        Positioned(
          top: 8,
          right: 9,
          // зірка не ловить дотиків — натискання йде на саму вкладку
          child: IgnorePointer(
            child: Semantics(
              label: best,
              child: const Icon(Icons.star_rounded, key: ValueKey('best-day'), size: 18, color: Color(0xFFD9822B)),
            ),
          ),
        ),
      ],
    );
  }
}

/// Значок рівня — щоб рівень було видно не лише кольором.
IconData levelIcon(String? level) => switch (level) {
      'peak' => Icons.keyboard_double_arrow_up_rounded,
      'high' => Icons.keyboard_arrow_up_rounded,
      'medium' => Icons.remove_rounded,
      'low' => Icons.keyboard_arrow_down_rounded,
      _ => Icons.help_outline_rounded,
    };

IconData weatherIcon(String? icon) => switch (icon) {
      'rain' => Icons.water_drop_rounded,
      'cloud' => Icons.cloud_rounded,
      'sun' => Icons.wb_sunny_rounded,
      'snow' => Icons.ac_unit_rounded,
      'fog' => Icons.foggy,
      _ => Icons.thermostat_rounded,
    };

/// «Інші гриби сезону»: кнопка, під нею — види в сезоні без шансу цього дня і чому.
class OtherSpeciesBlock extends StatefulWidget {
  const OtherSpeciesBlock({super.key, required this.others});

  final List<OtherSpecies> others;

  @override
  State<OtherSpeciesBlock> createState() => _OtherSpeciesBlockState();
}

class _OtherSpeciesBlockState extends State<OtherSpeciesBlock> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final muted = AppTheme.textMuted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          key: const ValueKey('other-species'),
          onPressed: () => setState(() => _open = !_open),
          style: TextButton.styleFrom(foregroundColor: AppTheme.darkGreen),
          icon: Icon(_open ? Icons.expand_less_rounded : Icons.spa_outlined, size: 20),
          label: Text(_open ? 'Сховати інші гриби' : 'Інші гриби (${widget.others.length})'),
        ),
        if (_open)
          Container(
            key: const ValueKey('other-species-list'),
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppTheme.radiusCard)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (group, title) in const [
                  ('today', 'У сезоні, але сьогодні без шансу'),
                  ('season', 'Дерева для них є, але сезон минув або ще не почався'),
                ])
                  if (widget.others.any((o) => o.group == group)) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 2),
                      child: Text(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: muted)),
                    ),
                    for (final o in widget.others.where((o) => o.group == group)) _OtherRow(other: o),
                  ],
              ],
            ),
          ),
      ],
    );
  }
}

class _OtherRow extends StatelessWidget {
  const _OtherRow({required this.other});

  final OtherSpecies other;

  @override
  Widget build(BuildContext context) {
    final muted = AppTheme.textMuted;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Сірий стікер — шансу цього дня немає.
          ColorFiltered(
            colorFilter: const ColorFilter.matrix(<double>[
              0.33, 0.33, 0.33, 0, 0, 0.33, 0.33, 0.33, 0, 0, 0.33, 0.33, 0.33, 0, 0, 0, 0, 0, 1, 0,
            ]),
            child: SpeciesIcon(type: other.type, fallbackColor: const Color(0xff94a3b8), size: 30),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(other.name, style: const TextStyle(fontWeight: FontWeight.w600, color: AppTheme.darkGreen)),
                Text(other.reason, style: TextStyle(fontSize: 13, color: muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SpeciesBlock extends StatelessWidget {
  const _SpeciesBlock({required this.item, this.primary = false, this.identify});

  final AnalysisSpecies item;
  final bool primary;
  final IdentifyCard? identify;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ForecastSpeciesCard(species: item.species, primary: primary, identify: identify),
        ],
      );
}

/// «Ліс ⌄» поверх карти (PO 2026-12-22): легенда лісу займала багато місця — тепер розгортається
/// під картою за натисканням. Кружечки — кольори порід ділянки, як на карті.
class _ForestChip extends StatelessWidget {
  const _ForestChip({required this.result, required this.open, required this.onTap});

  final AnalysisResult result;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final types = result.forestTypes;
    // Зона натискання — 48 px заввишки (a11y), сама плашка — тонша.
    return _TapPill(
      key: const ValueKey('forest-chip'),
      onTap: onTap,
      color: kPlanshetPaper.withValues(alpha: 0.95),
      border: const BorderSide(color: Color(0xFF8C7556)),
      child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.forest_rounded, size: 18, color: kPlanshetInk),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  types.isEmpty ? 'Лісів немає' : 'Ліс',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: kPlanshetInk),
                ),
              ),
              for (final t in types.take(3))
                Container(
                  width: 10,
                  height: 10,
                  margin: const EdgeInsets.only(left: 4),
                  decoration: BoxDecoration(
                    color: t.typeColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.2),
                  ),
                ),
              Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20, color: kPlanshetInk),
            ],
          ),
        ),
    );
  }
}

/// Плашка-кнопка поверх карти: видима частина тонка, зона натискання — не менша за 48 px.
/// «▶ По днях» — плашка на мінікарті, як «Ліс ⌄» (PO 2026-12-25: кнопки мапи — на мапі).
class _MapPill extends StatelessWidget {
  const _MapPill({super.key, required this.tooltip, required this.icon, required this.label, required this.onPressed});

  final String tooltip;
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: _TapPill(
          onTap: onPressed,
          color: kPlanshetPaper.withValues(alpha: 0.95),
          border: const BorderSide(color: Color(0xFF8C7556)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 22, color: kPlanshetInk),
                const SizedBox(width: 2),
                Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: kPlanshetInk)),
              ],
            ),
          ),
        ),
      );
}

/// Кругла кнопка-значок на мінікарті (⤢ «на велику карту»).
class _MapIconButton extends StatelessWidget {
  const _MapIconButton({required this.tooltip, required this.icon, required this.onPressed});

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: _TapPill(
          onTap: onPressed,
          color: kPlanshetPaper.withValues(alpha: 0.95),
          border: const BorderSide(color: Color(0xFF8C7556)),
          child: Padding(padding: const EdgeInsets.all(6), child: Icon(icon, size: 20, color: kPlanshetInk)),
        ),
      );
}

class _TapPill extends StatelessWidget {
  const _TapPill({super.key, required this.onTap, required this.color, required this.child, this.border = BorderSide.none});

  final VoidCallback onTap;
  final Color color;
  final BorderSide border;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Center(
              widthFactor: 1,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: color,
                  shape: StadiumBorder(side: border),
                  shadows: const [BoxShadow(color: Color(0x40000000), blurRadius: 3, offset: Offset(0, 1))],
                ),
                child: child,
              ),
            ),
          ),
        ),
      );
}

/// «Уточнити ліс» поверх карти; без можливості (ліміт) — пояснення з сервера.
class _RefineButton extends StatelessWidget {
  const _RefineButton({this.onRefine, this.hintLabel, this.compact = false});

  final VoidCallback? onRefine;
  final String? hintLabel;

  /// На мапі — лише ✎ (з підказкою «Уточнити ліс»), щоб не налазити на «Ліс».
  final bool compact;

  @override
  Widget build(BuildContext context) => compact
      ? Tooltip(
          message: 'Уточнити ліс',
          child: Semantics(
            button: true,
            label: 'Уточнити ліс',
            excludeSemantics: true,
            child: _TapPill(
              key: const ValueKey('refine-forest'),
              color: kPlanshetBoard.withValues(alpha: onRefine == null ? 0.8 : 0.95),
              onTap: _onTap(context),
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.edit_rounded, size: 18, color: Color(0xFFF2C46B)),
              ),
            ),
          ),
        )
      : _full(context);

  VoidCallback _onTap(BuildContext context) =>
      onRefine ??
      () => ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(hintLabel!)));

  Widget _full(BuildContext context) => _TapPill(
        key: const ValueKey('refine-forest'),
        color: kPlanshetBoard.withValues(alpha: onRefine == null ? 0.8 : 0.95),
        // Пояснення про уточнення й ліміт — у вікні «Уточнити ліс», не на головному екрані.
        onTap: _onTap(context),
        child: const Padding(
          padding: EdgeInsets.fromLTRB(10, 7, 12, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.edit_rounded, size: 16, color: Color(0xFFF2C46B)),
              SizedBox(width: 6),
              Flexible(
                child: Text('Уточнити ліс',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFFF7EEDA))),
              ),
            ],
          ),
        ),
      );
}

/// Невелика паперова табличка на карті (день під час «хвилі по днях»).
class _MapTag extends StatelessWidget {
  const _MapTag({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: kPlanshetPaper.withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFF8C7556)),
        ),
        child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: kPlanshetInk)),
      );
}

/// Легенда лісу (розгорнута «Ліс ⌄»): скільки лісу, рельєф і ґрунт, породи з віком і площею.
class _ForestLegend extends StatelessWidget {
  const _ForestLegend({required this.result});

  final AnalysisResult result;

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('forest-legend'),
        width: double.infinity,
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(
          color: const Color(0xFFFBF6EA),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kPlanshetLine),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(result.forestSummaryLabel, style: const TextStyle(fontWeight: FontWeight.w700, color: kPlanshetInk)),
            // Рельєф і ґрунт ділянки — коротко, дрібно.
            if (result.terrainLabel != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.terrain_rounded, size: 16, color: kPlanshetMuted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        result.terrainLabel!,
                        key: const ValueKey('terrain-label'),
                        style: const TextStyle(fontSize: 13, color: kPlanshetMuted),
                      ),
                    ),
                  ],
                ),
              ),
            for (final t in result.forestTypes)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(color: t.typeColor, shape: BoxShape.circle),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.ageLabel == null ? t.typeLabel : '${t.typeLabel}, ${t.ageLabel}',
                              style: const TextStyle(color: kPlanshetInk)),
                          if (t.speciesLabel != null)
                            Text(t.speciesLabel!, style: const TextStyle(fontSize: 13, color: AppTheme.darkGreen)),
                        ],
                      ),
                    ),
                    Text(t.areaLabel, style: const TextStyle(color: kPlanshetMuted)),
                  ],
                ),
              ),
            for (final e in result.forestExtra)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    const Icon(Icons.add_circle_outline_rounded, size: 14, color: AppTheme.darkGreen),
                    const SizedBox(width: 8),
                    Expanded(child: Text(e.label, style: const TextStyle(color: kPlanshetInk))),
                    Text(e.presenceLabel, style: const TextStyle(fontSize: 13, color: AppTheme.darkGreen)),
                  ],
                ),
              ),
          ],
        ),
      );
}

/// Година зараз, якщо [date] — сьогодні (за годинником телефона); інакше `null`.
int? _nowHourIfToday(String date) {
  final n = clock.now();
  final today = '${n.year.toString().padLeft(4, '0')}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  return date == today ? n.hour : null;
}

IconData _sceneIcon(String scene) => switch (scene) {
      'rain' || 'heavy_rain' => Icons.water_drop_rounded,
      'snow' || 'frost' => Icons.ac_unit_rounded,
      'fog' => Icons.foggy,
      'sunny' || 'heat' => Icons.wb_sunny_rounded,
      'partly_cloudy' => Icons.wb_cloudy_outlined,
      _ => Icons.cloud_rounded,
    };

/// Ніч · ранок · день · вечір (рішення PO 2026-11-17): сьогодні частина, що триває, — виділена,
/// минулі — бліді.
class _DayParts extends StatelessWidget {
  const _DayParts({required this.parts, this.nowHour});

  final List<WeatherPart> parts;
  final int? nowHour;

  @override
  Widget build(BuildContext context) => Row(
        key: const ValueKey('weather-parts'),
        children: [
          for (final p in parts)
            Expanded(
              child: Builder(builder: (context) {
                final current = nowHour != null && nowHour! >= p.fromHour && nowHour! < p.toHour;
                final past = nowHour != null && nowHour! >= p.toHour;
                final color = past ? kPlanshetMuted : kPlanshetInk;
                return Tooltip(
                  message: '${p.label}: ${p.sceneLabel}',
                  child: Container(
                    key: ValueKey('weather-part-${p.key}'),
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: current ? AppTheme.darkGreen.withValues(alpha: 0.1) : null,
                      borderRadius: BorderRadius.circular(10),
                      border: current ? Border.all(color: AppTheme.darkGreen.withValues(alpha: 0.35)) : null,
                    ),
                    child: Column(
                      children: [
                        Text(current ? 'Зараз' : p.label,
                            style: TextStyle(fontSize: 11, fontWeight: current ? FontWeight.w800 : FontWeight.w500, color: color)),
                        const SizedBox(height: 2),
                        Icon(_sceneIcon(p.scene), size: 18, color: past ? color : AppTheme.accentOrange),
                        const SizedBox(height: 2),
                        Text(p.tempLabel, style: TextStyle(fontSize: 12, color: color)),
                      ],
                    ),
                  ),
                );
              }),
            ),
        ],
      );
}

/// Записка на аркуші (UI-048): головне за секунду — день і ймовірність великими літерами, погода
/// від руки й анімована сцена з грибом-маскотом на фото; небезпечна погода й висновок для грибів —
/// завжди видно; частини доби, опади, «Коли їхати» й аналітика — за «Погода докладно».
/// Частка ширини записки під «фото» погоди і межі його ширини.
const kWeatherPhotoShare = 0.54, kWeatherPhotoMin = 132.0, kWeatherPhotoMax = 250.0;

/// Наскільки «фото» погоди заходить у правий відступ записки (PO 2026-12-25: «праворуч є місце»).
const kWeatherPhotoBleed = 10.0;

class _VerdictNote extends StatefulWidget {
  const _VerdictNote({
    required this.day,
    required this.weather,
    required this.selected,
    required this.onSelect,
    this.insight,
    this.selectable = const {},
    this.nowHour,
    this.staleLabel,
  });

  final AnalysisDay? day;
  final AnalysisWeather? weather;

  /// Прогноз застарів — помаранчевим над рівнем («Старий аналіз», «Прогноз від 12.11», «Збережений прогноз»).
  final String? staleLabel;

  /// Година зараз, якщо показано сьогоднішній день (сцена — за частиною доби); інакше `null`.
  final int? nowHour;
  final WeatherInsight? insight;
  final String selected;
  final Set<String> selectable;
  final ValueChanged<String> onSelect;

  @override
  State<_VerdictNote> createState() => _VerdictNoteState();
}

class _VerdictNoteState extends State<_VerdictNote> {
  bool _advanced = false;

  void _toggle() => setState(() => _advanced = !_advanced);

  static const _tone = {
    'good': (Color(0xFF2E6B2F), Icons.check_circle_rounded),
    'bad': (Color(0xffb93d0c), Icons.warning_amber_rounded),
    'neutral': (Color(0xff5a5240), Icons.info_outline_rounded),
  };

  @override
  Widget build(BuildContext context) {
    final day = widget.day;
    final weather = widget.weather;
    // Сьогодні — сцена частини доби, що триває (а не найгірша погода за всю добу).
    final now = weather == null || widget.nowHour == null ? null : weather.partAt(widget.nowHour!);
    final scene = weather == null ? null : parseWeatherScene(now?.scene ?? weather.scene);
    final subtitle = weather == null
        ? null
        : (now != null ? 'Зараз: ${now.sceneLabel.toLowerCase()}, ${now.tempLabel}' : weather.sceneLabel);
    final rainAhead = weather?.rainAhead(widget.nowHour);
    final tone = _tone[weather?.verdictTone] ?? _tone['neutral']!;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // День видно на смужці днів над запискою; тут — лише стан прогнозу, коли він не свіжий.
        if (widget.staleLabel != null)
          Padding(padding: const EdgeInsets.only(bottom: 2), child: _dayLine(day)),
        if (day != null) ...[
          WholeWordsText(
            day.levelLabel,
            key: const ValueKey('day-verdict'),
            style: TextStyle(
              fontFamily: AppTheme.serif,
              fontSize: 20,
              height: 1.2,
              fontWeight: FontWeight.bold,
              color: _ink(day.levelColor),
            ),
          ),
          const SizedBox(height: 6),
        ],
        if (subtitle != null)
          Text(
            subtitle,
            key: const ValueKey('weather-now'),
            style: const TextStyle(fontFamily: AppTheme.hand, fontSize: 23, height: 1.1, fontWeight: FontWeight.w600, color: kPlanshetInk),
          ),
        if (weather != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                // Лише діапазон («0°…9°») — в один рядок; «у середньому за тиждень» — у «Погода докладно» (PO 2026-12-25).
                Flexible(
                  child: Text(tempRange(weather.tempLabel),
                      key: const ValueKey('weather-temp'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, color: kPlanshetMuted)),
                ),
                // «Погода докладно» — натиснути на записку; стрілка лише підказує (PO 2026-12-25).
                Semantics(
                  button: true,
                  label: _advanced ? 'Сховати подробиці' : 'Погода докладно',
                  onTap: _toggle,
                  child: Icon(
                    _advanced ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    key: const ValueKey('weather-advanced'),
                    size: 24,
                    color: kPlanshetInk,
                  ),
                ),
              ],
            ),
          ),
        if (day?.approximateLabel case final approx?)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(approx, style: const TextStyle(fontSize: 13, color: kPlanshetMuted)),
          ),
        // Порада погоди — поруч із «фото», а не окремим рядком на всю ширину.
        if (weather?.verdictLabel != null)
          Padding(
            key: const ValueKey('weather-verdict'),
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(padding: const EdgeInsets.only(top: 1), child: Icon(tone.$2, size: 18, color: tone.$1)),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(weather!.verdictLabel!,
                      style: TextStyle(fontSize: 14, height: 1.2, color: tone.$1, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
      ],
    );
    // «Фото» погоди — ≈45 % ширини записки (PO 2026-12-24, варіант Б): анімацію добре видно.
    Widget? photo(double width) => weather == null
        ? null
        : scene != null
            ? _Polaroid(
                // лабораторія продуктивності: без анімації — сцена нерухома, як із «Менше анімації»
                child: PerfLabBuilder(
                  builder: (context, lab) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      disableAnimations: !lab.weatherAnim || MediaQuery.disableAnimationsOf(context),
                    ),
                    child: WeatherScene(
                      kind: scene,
                      sprouts: sproutCount(weather.sprouts),
                      height: ((width - 10) * 0.84).roundToDouble(),
                    ),
                  ),
                ),
              )
            // Старий результат без сцени — значок погоди.
            : Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(color: AppTheme.accentOrange.withValues(alpha: 0.14), shape: BoxShape.circle),
                child: Icon(weatherIcon(weather.icon), size: 34, color: const Color(0xFFC46A1E)),
              );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Натиснути на записку (на «фото» погоди) — теж «Погода докладно».
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: weather == null ? null : _toggle,
          child: Container(
          key: const ValueKey('weather-card'),
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 16, 12, 4),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFF4C4), Color(0xFFF8E7A6)],
            ),
            borderRadius: BorderRadius.circular(3),
            boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 8, offset: Offset(1, 4))],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(builder: (context, box) {
                final w = kWeatherPhotoShare * (box.maxWidth + kWeatherPhotoBleed);
                // Старий результат без сцени — лише значок, йому досить вузької колонки.
                final width = scene == null ? 72.0 : w.clamp(kWeatherPhotoMin, kWeatherPhotoMax).toDouble();
                final p = photo(width);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: text),
                    if (p != null) ...[
                      // «Фото» — до самого правого краю записки, трохи заходячи на поле: місце під нього
                      // береться з проміжку перед ним, а малюється зсунутим праворуч.
                      SizedBox(width: scene == null ? 10 : 10 - kWeatherPhotoBleed),
                      Transform.translate(
                        offset: Offset(scene == null ? 0 : kWeatherPhotoBleed, 0),
                        child: SizedBox(key: const ValueKey('weather-photo'), width: width, child: Center(child: p)),
                      ),
                    ],
                  ],
                );
              }),
              // Небезпечна погода (ADR-022 §22.3 п.12): гроза з годинами, спека, мороз — завжди видно.
              for (final h in weather?.hazards ?? const <String>[])
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.warning_amber_rounded, size: 17, color: Color(0xffb93d0c)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(h,
                            key: const ValueKey('weather-hazard'),
                            style: const TextStyle(fontSize: 14, color: Color(0xffb93d0c), fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
              if (weather != null && _advanced) _details(weather, rainAhead),
              const SizedBox(height: 10),
            ],
          ),
        ),
        ),
        // кнопка-шпилька, що тримає записку
        const Positioned(
          top: -7,
          left: 0,
          right: 0,
          child: IgnorePointer(child: Center(child: _Pin())),
        ),
      ],
    );
  }

  Widget _dayLine(AnalysisDay? day) {
    final stale = widget.staleLabel;
    return Text(
      stale ?? day?.dayLabel ?? '',
      key: const ValueKey('note-day'),
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: stale != null ? const Color(0xffb93d0c) : kPlanshetMuted,
      ),
    );
  }

  Widget _details(AnalysisWeather weather, String? rainAhead) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (weather.dayLabel != null)
              Text(weather.dayLabel!, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: kPlanshetInk)),
            if (tempRest(weather.tempLabel) case final rest?)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(rest, key: const ValueKey('weather-temp-rest'), style: const TextStyle(fontSize: 13, color: kPlanshetMuted)),
              ),
            if (weather.parts.isNotEmpty) ...[
              const SizedBox(height: 6),
              _DayParts(parts: weather.parts, nowHour: widget.nowHour),
            ],
            if (rainAhead != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Row(
                  children: [
                    const Icon(Icons.water_drop_outlined, size: 16, color: kPlanshetMuted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(rainAhead,
                          key: const ValueKey('weather-rain-ahead'),
                          style: const TextStyle(fontSize: 13, color: kPlanshetMuted)),
                    ),
                  ],
                ),
              ),
            // Дні 5–7 — діапазон за кількома моделями погоди.
            if (weather.rangeLabel != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Row(
                  children: [
                    const Icon(Icons.stacked_line_chart_rounded, size: 16, color: kPlanshetMuted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        weather.rangeLabel!,
                        key: const ValueKey('weather-range'),
                        style: const TextStyle(fontSize: 13, color: kPlanshetMuted),
                      ),
                    ),
                  ],
                ),
              ),
            // «Коли їхати»: світловий день і що взяти (рішення PO 2026-11-15).
            if (weather.sunLabel != null || weather.takeLabel != null) ...[
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  key: const ValueKey('weather-when'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Коли їхати', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: kPlanshetMuted)),
                    if (weather.sunLabel != null) _WeatherDetail(icon: Icons.wb_twilight_rounded, text: weather.sunLabel!),
                    if (weather.takeLabel != null) _WeatherDetail(icon: Icons.backpack_outlined, text: weather.takeLabel!),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (widget.insight != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: WeatherInsightView(
                  insight: widget.insight!,
                  selected: widget.selected,
                  selectable: widget.selectable,
                  onSelect: widget.onSelect,
                ),
              )
            else ...[
              // Старий результат — цифри тижня, як раніше.
              _WeatherDetail(icon: Icons.thermostat_rounded, text: weather.tempLabel),
              _WeatherDetail(icon: Icons.water_drop_outlined, text: weather.rainLabel),
              _WeatherDetail(icon: Icons.opacity_rounded, text: weather.humidityLabel),
            ],
          ],
        ),
      );
}

/// Фото в білій рамці, приклеєне скотчем, — для анімованої сцени погоди.
class _Polaroid extends StatelessWidget {
  const _Polaroid({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: 0.035,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(5, 5, 5, 12),
              decoration: const BoxDecoration(
                color: Color(0xFFFDFBF5),
                boxShadow: [BoxShadow(color: Color(0x47000000), blurRadius: 5, offset: Offset(1, 3))],
              ),
              child: ClipRect(child: child),
            ),
            // смужка скотчу
            Positioned(
              top: -7,
              left: 0,
              right: 0,
              child: Center(
                child: Transform.rotate(
                  angle: -0.1,
                  child: Container(width: 46, height: 14, color: const Color(0x99F3EEDC)),
                ),
              ),
            ),
          ],
        ),
      );
}

class _Pin extends StatelessWidget {
  const _Pin();

  @override
  Widget build(BuildContext context) => Container(
        width: 16,
        height: 16,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: Alignment(-0.35, -0.35),
            colors: [Color(0xFFF07A6A), Color(0xFFB3261E), Color(0xFF7A140F)],
            stops: [0, 0.6, 1],
          ),
          boxShadow: [BoxShadow(color: Color(0x55000000), blurRadius: 3, offset: Offset(1, 2))],
        ),
      );
}

class _WeatherDetail extends StatelessWidget {
  const _WeatherDetail({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 15, color: kPlanshetMuted),
            const SizedBox(width: 6),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 13, color: kPlanshetMuted))),
          ],
        ),
      );
}

/// Квадрат (мапа ділянки в рамці), що на першому екрані закінчується над навігаційною панеллю
/// (PO 2026-12-25): на коротких екранах він зменшується рівно настільки, щоб уміститися; на довгих —
/// на всю ширину. Якщо довелося б зменшити нижче [minSide] (дуже низький екран) — теж на всю ширину.
///
/// Межу міряє один раз після розкладки — для розміру екрана й [resetKey]. Розгорнута «Погода
/// докладно» чи легенда лісу мапу не зменшують.
class FitAboveBar extends StatefulWidget {
  const FitAboveBar({super.key, required this.child, this.resetKey, this.minSide = 180, this.gap = 6});

  final Widget child;
  final Object? resetKey;
  final double minSide;

  /// Проміжок між мапою й панеллю.
  final double gap;

  @override
  State<FitAboveBar> createState() => _FitAboveBarState();
}

class _FitAboveBarState extends State<FitAboveBar> {
  double? _limit;
  Object? _measuredFor;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final key = (mq.size, mq.padding.bottom, widget.resetKey);
    if (_measuredFor != key) WidgetsBinding.instance.addPostFrameCallback((_) => _measure(key));
    return LayoutBuilder(builder: (context, box) {
      final full = box.maxWidth;
      final limit = _limit;
      // Перший кадр — порожній квадрат на всю ширину, поки міряємо: мапа будується один раз уже з
      // остаточним розміром (інакше знімок мапи не підходив за розміром і MapLibre вантажилась удруге).
      if (limit == null) return SizedBox(key: const ValueKey('fit-above-bar-measuring'), width: full, height: full);
      // Не вміщається навіть зменшеною (дуже низький екран) — на всю ширину: її однаково догортають,
      // а дрібна мапа посередині нікому не допомогла б.
      final side = limit >= full || limit < widget.minSide ? full : limit;
      return Center(child: SizedBox(width: side, child: widget.child));
    });
  }

  void _measure(Object key) {
    if (!mounted || _measuredFor == key) return;
    final box = context.findRenderObject() as RenderBox?;
    final scrollable = Scrollable.maybeOf(context);
    final viewport = scrollable?.context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || viewport == null || !viewport.hasSize) return;
    // Верх квадрата, коли аркуш не прокручено.
    final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy + scrollable!.position.pixels;
    final bottom = viewport.size.height - MediaQuery.paddingOf(context).bottom - widget.gap;
    _measuredFor = key;
    final limit = bottom - top;
    if (_limit == null || (limit - _limit!).abs() > 1) setState(() => _limit = limit);
  }
}

/// «0°…9°, у середньому 4° за тиждень» → «0°…9°»: у записці — один рядок.
String tempRange(String label) {
  final i = label.indexOf(', ');
  return i < 0 ? label : label.substring(0, i);
}

/// Решта підпису температури («у середньому 4° за тиждень», з великої) — у «Погода докладно».
String? tempRest(String label) {
  final i = label.indexOf(', ');
  if (i < 0) return null;
  final rest = label.substring(i + 2).trim();
  return rest.isEmpty ? null : rest[0].toUpperCase() + rest.substring(1);
}
