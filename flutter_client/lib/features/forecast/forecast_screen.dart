import '../pro/pro_screen.dart';
import 'area_compare_screen.dart';
import 'extended_weather_screen.dart';
import '../../data/api/session_identity.dart';
import '../../data/local/account_store.dart';
import 'dart:async';
import 'dart:math' show max;

import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/analysis.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/analysis/analysis_result_view.dart';
import 'package:flutter_client/features/analysis/area_mini_map.dart';
import 'package:flutter_client/features/analysis/analysis_square.dart';
import 'package:flutter_client/features/analysis/forest_area.dart';
import 'package:flutter_client/features/analysis/forest_refine_sheet.dart';
import 'package:flutter_client/features/analysis/weather_scene.dart' show weatherSceneClock;
import 'package:flutter_client/features/forecast/forecast_planshet.dart';
import 'package:flutter_client/features/forecast/forecast_view.dart' show ForecastInfoCard;
import 'package:flutter_client/core/push.dart';
import 'package:flutter_client/features/profile/app_prefs.dart';
import 'package:flutter_client/features/shop/shop_wall.dart' show HoldClockOnScroll;
import 'package:flutter_client/features/forecast/home_widget_sync.dart';
import 'package:flutter_client/features/forecast/share_forecast.dart';
import 'package:flutter_client/core/perf_lab.dart';
import 'package:flutter_client/core/ui.dart' show WholeWordsText;

/// Вкладка «Прогноз» — робота з ділянками аналізу (ADR-015 §15.4).
///
/// Ділянку створюють на карті; тут — її результат, повторний аналіз, показ на
/// карті й видалення. Змінити (пересунути) ділянку не можна: щоб обрати інше
/// місце, стару видаляють і створюють нову (у Pro можна мати кілька).
class ForecastScreen extends ConsumerWidget {
  const ForecastScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final noRegion = ref.watch(meProvider.select((m) => m.valueOrNull != null && m.valueOrNull!.homeRegion == null));
    final overview = ref.watch(analysisOverviewProvider);
    final data = overview.valueOrNull;
    final selectedId = ref.watch(selectedAreaIdProvider);
    final area = data?.areaById(selectedId) ?? (data == null || data.areas.isEmpty ? null : data.areas.first);

    final Widget body = noRegion
        ? _MessagePage(
            child: _Message(
              icon: Icons.map_rounded,
              title: 'Спочатку оберіть область',
              text: 'Прогноз рахується для ділянок у вашій області. Оберіть її на вкладці «Карта».',
              action: FilledButton(
                key: const ValueKey('forecast-pick-region'),
                onPressed: () => context.go('/map'),
                style: _boardButton,
                child: const Text('Обрати на карті'),
              ),
            ),
          )
        : data == null
            ? (overview.hasError
                ? _MessagePage(
                    child: _Message(
                      icon: Icons.cloud_off_rounded,
                      title: 'Не вдалося завантажити ділянки',
                      text: overview.error is ApiException
                          ? (overview.error as ApiException).userMessage
                          : 'Спробуйте ще раз.',
                      action: FilledButton(
                        onPressed: () => ref.invalidate(analysisOverviewProvider),
                        style: _boardButton,
                        child: const Text('Повторити'),
                      ),
                    ),
                  )
                : const _MessagePage(
                    child: Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator(color: kPlanshetInk)),
                    ),
                  ))
            : data.areas.isEmpty
                ? _MessagePage(
                    child: _Message(
                      icon: Icons.crop_free_rounded,
                      title: 'Оберіть ділянку на карті',
                      text: 'На карті натисніть «Аналіз ділянки», торкніться місця в лісі та запустіть аналіз — '
                          'тут з\'явиться прогноз для ділянки: ліси, погода, які гриби ростуть і чому.',
                      action: FilledButton.icon(
                        onPressed: () => context.go('/map'),
                        style: _boardButton,
                        icon: const Icon(Icons.map_rounded),
                        label: const Text('Відкрити карту'),
                      ),
                    ),
                  )
                : _AreaPage(overview: data, area: area!);

    // «Планшет лісника» (UI-048): лісова підстилка під аркушем і навігаційною панеллю. Заголовок
    // «Прогноз» — не окремою смугою, а над аркушем обабіч затискача (PO 2026-12-24: «зверху багато
    // пустого місця»); гортається разом з аркушем.
    return Scaffold(
      backgroundColor: kForecastBgFill,
      body: Stack(
        children: [
          // лабораторія продуктивності: фон можна вимкнути, лишається однотонна заливка
          Positioned.fill(child: PerfLabBuilder(builder: (_, lab) => lab.backdrop ? const ForecastBackdrop() : const SizedBox.shrink())),
          Builder(builder: (context) {
            final mq = MediaQuery.of(context);
            return Padding(
              padding: EdgeInsets.only(top: mq.padding.top),
              child: ClipRect(
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: HoldClockOnScroll(clock: weatherSceneClock, child: body),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

/// Заголовок «Прогноз» на папері ліворуч від затискача (PO 2026-12-25: без окремої смуги над аркушем,
/// щоб на першому екрані вмістилися ділянки, дні, записка й уся мапа). «Поділитися» — біля днів.
class ForecastTitleRow extends StatelessWidget {
  const ForecastTitleRow({super.key});

  /// Висота рядка — під затискачем, що заходить на папір (з проміжком до ділянок).
  static const height = 34.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => ConstrainedBox(
          key: const ValueKey('forecast-title'),
          constraints: const BoxConstraints(minHeight: height),
          child: Align(
            alignment: Alignment.centerLeft,
            // Лише ліворуч від затискача; з великим шрифтом заголовок зменшується, а не налазить на нього.
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: max(0, (box.maxWidth - kPlanshetClipSize.width) / 2 - 4)),
              child: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Прогноз', style: _titleStyle),
              ),
            ),
          ),
        ),
      );
}

/// Заголовок на папері — чорнилом, як написи на аркуші.
const _titleStyle = TextStyle(
  fontFamily: AppTheme.serif,
  fontSize: 22,
  fontWeight: FontWeight.bold,
  color: kPlanshetInk,
);

/// Основні кнопки на аркуші — темна «дошка», як активна ділянка.
final _boardButton = FilledButton.styleFrom(backgroundColor: kPlanshetBoard, foregroundColor: kPlanshetPaper);

/// Повідомлення без ділянки — теж на аркуші планшета.
class _MessagePage extends StatelessWidget {
  const _MessagePage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bottom = 24 + MediaQuery.paddingOf(context).bottom;
    // Аркуш — щонайменше на весь екран: середина фону під ним не показується.
    return LayoutBuilder(
      builder: (context, box) => ListView(
        padding: EdgeInsets.fromLTRB(kPlanshetMargin, 0, kPlanshetMargin, bottom),
        children: [
          PlanshetSheet(
            minHeight: max(0, box.maxHeight - bottom),
            titled: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [const ForecastTitleRow(), const SizedBox(height: 28), child],
            ),
          ),
        ],
      ),
    );
  }
}

class _AreaPage extends ConsumerStatefulWidget {
  const _AreaPage({required this.overview, required this.area});

  final AnalysisOverview overview;
  final AnalysisArea area;

  @override
  ConsumerState<_AreaPage> createState() => _AreaPageState();
}

class _AreaPageState extends ConsumerState<_AreaPage> {
  bool _busy = false;

  /// ▶ «Хвиля по днях» у верхньому рядку значків (ADR-015 §15.9).
  final _play = WeekPlayController();

  /// Щоденне безкоштовне оновлення: для яких ділянок уже пробували в цій сесії.
  final Set<String> _autoTried = {};
  bool _autoRefreshing = false;
  bool _autoFailed = false;
  bool _weatherOnly = false;

  /// Картку «Сповіщати про хвилі» закрито або вже ввімкнено (на телефоні, LocalStore).
  bool _pushHidden = true;

  @override
  void initState() {
    super.initState();
    // Картка — лише коли push налаштовано в збірці і її ще не закривали.
    if (!PushService.available) return;
    try {
      ref.read(localStoreProvider).read(_pushKey).then((v) {
        if (mounted) setState(() => _pushHidden = v?.data == true);
      }, onError: (_) {});
    } catch (_) {
      // Немає сховища (тести) — картку не показуємо.
    }
  }

  static const _pushKey = 'wave_alerts_card_done';

  Future<void> _enablePush() async {
    final res = await PushService.enable(ref.read(apiClientProvider));
    if (!mounted) return;
    if (res == null) {
      _snack('Сповіщення не ввімкнено — дозвольте їх у налаштуваннях телефону.');
      return;
    }
    setState(() => _pushHidden = true);
    // увімкнули хвилі — отже, сповіщення на цьому телефоні знову ввімкнені (якщо вимикали в налаштуваннях)
    unawaited(ref.read(pushOnProvider.notifier).set(true));
    try {
      await ref.read(localStoreProvider).write(_pushKey, true);
    } catch (_) {}
    if (!mounted) return;
    if(res.allowed) {
      _snack('Готово: повідомимо, коли на ділянці почнеться хвиля.');
    } else {
      showProHint(context, res.lockedLabel ?? 'Сповіщення про хвилі — у Pro або з рівня «Слідопит»');
    }
  }

  static String _today() {
    final n = clock.now();
    return '${n.year.toString().padLeft(4, '0')}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  }

  /// Аналіз не на сьогодні або до оновлення застосунку — оновити безкоштовно (раз на добу);
  /// погоді понад 3 години — оновити лише погоду (теж безкоштовно, гриби лишаються).
  void _maybeAutoRefresh(AnalysisResult? result, bool offline) {
    if (result == null || offline || _busy || _autoRefreshing || !_allowsNewAnalysis) return;
    if (result.isStale(_today())) {
      if (!_autoTried.add(_area.id)) return;
      final id = _area.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _area.id == id) _autoRefresh();
      });
    } else if (result.weatherStale(clock.now())) {
      if (!_autoTried.add('${_area.id}@${result.weatherFreshUntil}')) return;
      final id = _area.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _area.id == id) _autoRefresh(weatherOnly: true);
      });
    }
  }

  Future<void> _autoRefresh({bool weatherOnly = false}) async {
    if (!mounted || !_allowsNewAnalysis || widget.overview.offlineSince != null) return;
    setState(() {
      _autoRefreshing = true;
      _weatherOnly = weatherOnly;
      _autoFailed = false;
    });
    try {
      final repo = ref.read(analysisRepositoryProvider);
      final fresh = weatherOnly
          ? await repo.weatherRefresh(_area.id, forest: _forestHint())
          : await repo.dailyRefresh(_area.id, forest: _forestHint());
      if (fresh != null) ref.invalidate(analysisOverviewProvider);
    } on ApiException catch (e) {
      if (mounted && e.code == 'pro_required') ref.invalidate(meProvider);
      if (mounted && !weatherOnly) setState(() => _autoFailed = true);
    } catch (_) {
      // Погода не оновилась — лишається попередня, без банера.
      if (mounted && !weatherOnly) setState(() => _autoFailed = true);
    } finally {
      if (mounted) setState(() => _autoRefreshing = false);
    }
  }

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// Підписати ділянку: «Назва ділянки», до [AnalysisOverview.labelMax] символів, зберігається на сервері.
  Future<void> _rename(AnalysisArea area) async {
    if (widget.overview.offlineSince != null) {
      _snack('Без інтернету назву змінити не можна.');
      return;
    }
    final label = await showDialog<_RenameResult>(
      context: context,
      builder: (_) => _RenameDialog(initial: area.label ?? '', maxLength: widget.overview.labelMax, slot: area.slot),
    );
    if (label == null || !mounted) return;
    try {
      await ref.read(analysisRepositoryProvider).renameArea(area.id, label.value);
      ref.invalidate(analysisOverviewProvider);
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.userMessage, isError: true);
    }
  }

  void _onSlotTap(AnalysisSlot slot) {
    switch (slot.state) {
      case AnalysisSlotState.area:
        ref.read(selectedAreaIdProvider.notifier).state = slot.areaId;
      case AnalysisSlotState.empty:
        context.go('/map');
      case AnalysisSlotState.locked:
        showProHint(context, slot.lockedLabel ?? 'Додаткові ділянки — у Pro');
    }
  }

  AnalysisArea get _area => widget.area;
  bool get _regionAllowsNewActions {
    final me = ref.read(meProvider).valueOrNull;
    return _area.regionId == null || (me != null && (_area.regionId == me.homeRegion?.id ||
      (_area.regionId == me.extraRegion?.id && me.extraRegionActive && !me.fromCache)));
  }

  bool get _allowsNewAnalysis {
    if (!_regionAllowsNewActions) return false;
    if (_area.slot == 1 && _area.sizeKm <= 5) return true;
    final me = ref.read(meProvider).valueOrNull;
    return me?.isPro == true && me?.fromCache != true && me?.features.contains('analysis_pro') == true;
  }

  /// Ліс у квадраті — з полігонів, які видно на карті (сервер має не всі області).
  Map<String, dynamic>? _forestHint() {
    final slug = ref.read(meProvider).valueOrNull?.slugForRegion(_area.regionId);
    if (slug == null) return null;
    final zones = ref.read(regionForestsProvider(slug)).valueOrNull?.zones;
    if (zones == null || zones.isEmpty) return null;
    return forestInSquare(zones, squareAround(_area.center, _area.sizeKm)).toJson();
  }

  /// «Оновити аналіз» — спершу запитати: це витрачає один з аналізів на сьогодні
  /// (рішення PO 2026-11-15: щоб не натискали випадково і з першого разу зрозуміли, що це).
  Future<void> _confirmReanalyze() async {
    final usage = _area.usage;
    final left = usage == null ? null : (usage.limit - usage.used).clamp(0, usage.limit);
    if (left == 0) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Аналізи на сьогодні закінчились'),
          content: Text('${usage!.label}. Нові аналізи з\'являться після півночі.'),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Зрозуміло'))],
        ),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Оновити аналіз?'),
        content: Text(
          'Прогноз ділянки й так оновлюється автоматично раз на день. Оновити зараз — '
          'перерахувати за найсвіжішою погодою.'
          '${left == null ? '' : ' Буде використано 1 аналіз — сьогодні лишилось $left з ${usage!.limit}.'}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Скасувати')),
          FilledButton(
            key: const ValueKey('reanalyze-confirm'),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.darkGreen),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Оновити'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) await _reanalyze();
  }

  Future<void> _reanalyze() async {
    if (!_allowsNewAnalysis) { showProHint(context, 'Новий аналіз цієї ділянки — у Pro'); return; }
    setState(() => _busy = true);
    try {
      await ref.read(analysisRepositoryProvider).analyzeArea(_area.id, forest: _forestHint());
      ref.invalidate(analysisOverviewProvider);
    } on ApiException catch (e) {
      if (mounted && e.code == 'pro_required') { showProHint(context, e.userMessage); }
      else if (mounted) { showToast(context, e.userMessage, isError: true); }
    } catch (_) {
      if (mounted) showToast(context, 'Не вдалося виконати аналіз. Спробуйте ще раз.', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(AnalysisArea area) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Видалити «${area.title}»?'),
        content: const Text(
          'Ділянку й її результати буде видалено. Після цього на карті можна створити нову. '
          'Ліміт аналізів на сьогодні не зміниться.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Скасувати')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Видалити'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(analysisRepositoryProvider).deleteArea(area.id);
      ref.read(selectedAreaIdProvider.notifier).state = null;
      ref.invalidate(analysisOverviewProvider);
      if (mounted) showToast(context, 'Ділянку видалено. Нову можна створити на карті.');
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.userMessage, isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// «Уточнити ліс» (ADR-015 §15.6): породи зі списку → одразу переаналіз ділянки.
  Future<void> _refineForest(AnalysisResult result, ForestEditOptions options) async {
    if (!_allowsNewAnalysis) { showProHint(context, 'Новий аналіз цієї ділянки — у Pro'); return; }
    final choice = await showForestRefineSheet(
      context,
      result: result,
      options: options,
      current: _area.forestOverride,
      usageLabel: _area.forestEdit?.label,
    );
    if (choice == null || !mounted) return;
    if (!_allowsNewAnalysis) { showProHint(context, 'Новий аналіз цієї ділянки — у Pro'); return; }
    setState(() => _busy = true);
    try {
      await ref.read(analysisRepositoryProvider).refineForest(_area.id, choice.override, forest: _forestHint());
      ref.invalidate(analysisOverviewProvider);
      if (mounted) {
        showToast(context, choice.override == null ? 'Ліс повернуто як на карті' : 'Ліс уточнено — прогноз оновлено');
      }
    } on ApiException catch (e) {
      if (mounted && e.code == 'pro_required') { showProHint(context, e.userMessage); }
      else if (mounted) { showToast(context, e.userMessage, isError: true); }
      if (e.code == 'forest_edit_limit_reached') ref.invalidate(analysisOverviewProvider);
    } catch (_) {
      if (mounted) showToast(context, 'Не вдалося уточнити ліс. Спробуйте ще раз.', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showOnMap() {
    if (!_regionAllowsNewActions) { showProHint(context, 'Додаткова область — у Pro'); return; }
    final me = ref.read(meProvider).valueOrNull;
    if (me != null && _area.regionId == me.extraRegion?.id && me.extraRegionActive) {
      ref.read(selectedMapRegionProvider(me.id).notifier).state = me.extraRegion?.slug;
    } else if (me != null) {
      ref.read(selectedMapRegionProvider(me.id).notifier).state = me.homeRegion?.slug;
    }
    ref.read(mapFocusAreaProvider.notifier).state = _area;
    context.go('/map');
  }

  Object? _widgetSession() {
    try {
      return sessionKey(ref.read(authRepositoryProvider).accessToken);
    } catch (_) {
      // In tests / an unavailable auth service there is no verified session.
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.overview;
    final offline = o.offlineSince != null;
    final result = _area.lastResult;
    // Rebuild only on actual forecast-access changes, not rating/avatar/profile refreshes.
    final me = ref.watch(meProvider.select((m) {
      final value = m.valueOrNull;
      return (
        account: value?.id,
        homeRegionId: value?.homeRegion?.id,
        extraRegionId: value?.extraRegion?.id,
        extraRegionActive: value?.extraRegionActive == true,
        fromCache: value?.fromCache,
        isPro: value?.isPro == true,
        canAnalyze: value?.features.contains('analysis_pro') == true,
        canCompare: value?.features.contains('compare_areas') == true,
        canWeather: value?.features.contains('weather_maps') == true,
      );
    }));
    final lockedArea = !_allowsNewAnalysis;
    final canCompare = me.canCompare;
    final canWeather = me.canWeather && !lockedArea;
    _maybeAutoRefresh(result, offline);
    // Віджет на головному екрані — свіжі підписи ділянки.
    if (result != null) {
      final area = _area;
      final session = _widgetSession();
      if (session != null && me.account != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !identical(_area.lastResult, result) || _area.id != area.id ||
              ref.read(meProvider).valueOrNull?.id != me.account ||
              ref.read(accountOwnerProvider) != me.account || _widgetSession() != session) {
            return;
          }
          HomeWidgetSync.update(area, result);
        });
      }
    }
    final stale = result != null && result.isStale(_today());

    // Верх аркуша: ділянки, дії, плашки — гортається разом з результатом.
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AreaSlotsRow(
          slots: o.slots,
          selectedAreaId: _area.id,
          onTap: _onSlotTap,
          onRename: (slot) {
            final a = o.areaById(slot.areaId);
            if (a != null) _rename(a);
          },
          // Видалення — у меню олівця ділянки (PO 2026-12-22), а не окремим кошиком у рядку дій.
          onDelete: _busy || offline
              ? null
              : (slot) {
                  final a = o.areaById(slot.areaId);
                  if (a != null) _delete(a);
                },
        ),
        // Без Pro цих кнопок немає: самі по собі вони нічого не роблять (рішення власника 2026-12-31).
        if (!offline && (canCompare || canWeather))
          Row(children: [
            if (canCompare)
              Expanded(child: Tooltip(
                message: 'Порівняти ділянки',
                child: TextButton.icon(
                  key: const ValueKey('forecast-compare'),
                  style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
                  icon: const Icon(Icons.compare_arrows, size: 18),
                  label: const Text('Порівняти', maxLines: 1, overflow: TextOverflow.ellipsis),
                  onPressed: _busy ? null : () {
                    final areas = o.areas.where((a) => a.regionId == null || a.regionId == me.homeRegionId ||
                      (a.regionId == me.extraRegionId && me.extraRegionActive)).toList();
                    if (areas.length < 2) {
                      showToast(context, 'Для порівняння створіть дві або три ділянки.'); return;
                    }
                    final session = sessionKey(ref.read(authRepositoryProvider).accessToken);
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AreaCompareScreen(areas: areas, dates: o.compareDates, session: session)));
                  },
                ),
              )),
            if (canWeather)
              Expanded(child: Tooltip(
                message: 'Розширена погода й карти',
                child: TextButton.icon(
                  key: const ValueKey('forecast-extended-weather'),
                  style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
                  icon: const Icon(Icons.layers_outlined, size: 18),
                  label: const Text('Погода й карти', maxLines: 1, overflow: TextOverflow.ellipsis),
                  onPressed: _busy ? null : () {
                    final session = sessionKey(ref.read(authRepositoryProvider).accessToken);
                    final areaId = _area.id;
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ExtendedWeatherScreen(areaId: areaId, session: session)));
                  },
                ),
              )),
          ]),
        // Дії — там, де ними користуються (PO 2026-12-25, «ергономіка»): «Оновити» — у записці дня,
        // «По днях» і «На карті» — на мінікарті. Тут лишаються, лише поки аналізу ще немає.
        if (result == null)
          Align(
            alignment: Alignment.centerRight,
            child: _ToolButton(
              tooltip: 'Показати на карті',
              label: 'На карті',
              onPressed: _showOnMap,
              icon: const Icon(Icons.map_outlined),
            ),
          )
        else
          const SizedBox(height: 6),
        if (lockedArea)
          const ForecastInfoCard(icon: Icons.lock_outline, color: AppTheme.accentOrange,
            text: 'Збережені дані цієї ділянки доступні. Новий аналіз — лише з чинним Pro.'),
        if (result != null && PushService.available && !_pushHidden)
          _WaveAlertsCard(
            onEnable: _enablePush,
            onClose: () => setState(() => _pushHidden = true),
          ),
        if (_autoRefreshing && !lockedArea)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              key: const ValueKey('auto-refreshing'),
              children: [
                const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: kPlanshetInk)),
                const SizedBox(width: 8),
                Text(_weatherOnly ? 'Оновлюємо погоду…' : 'Оновлюємо прогноз на сьогодні…',
                    style: const TextStyle(fontSize: 13, color: kPlanshetInk)),
              ],
            ),
          ),
        // Без інтернету й без аналізу — плашка; з аналізом про це каже записка дня.
        if (offline && result == null)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: ForecastInfoCard(
              icon: Icons.cloud_off_rounded,
              color: AppTheme.accentOrange,
              text: 'Немає інтернету — показано збережений результат.',
            ),
          ),
      ],
    );

    if (result == null) {
      return _MessagePage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            _Message(
              icon: Icons.insights_rounded,
              title: 'Аналізу ще немає',
              text: 'Натисніть «Аналізувати ділянку», щоб отримати прогноз.',
              action: FilledButton.icon(
                onPressed: _busy || offline || lockedArea ? null : _reanalyze,
                style: FilledButton.styleFrom(
                  backgroundColor: kPlanshetBoard,
                  foregroundColor: kPlanshetPaper,
                  minimumSize: const Size(220, 46),
                ),
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.insights_rounded),
                label: Text(_busy ? 'Аналізуємо…' : 'Аналізувати ділянку'),
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      // Потягнути вниз — оновити ділянки з сервера (без нового аналізу).
      color: kPlanshetInk,
      onRefresh: () => ref.refresh(analysisOverviewProvider.future),
      child: AnalysisResultView(
        key: ValueKey('result-${_area.id}'),
        result: result,
        playController: _play,
        header: header,
        // Старий прогноз — коротко в записці дня, поруч із ⟳ (PO 2026-12-25), а не окремою плашкою.
        // Без інтернету — «Збережений прогноз» там само, замість окремої плашки.
        staleLabel: offline || lockedArea
            ? 'Збережений прогноз'
            : stale && _autoFailed
                ? (result.resultVersion < kExpectedResultVersion
                    ? 'Старий аналіз'
                    : 'Прогноз від ${result.date.substring(8, 10)}.${result.date.substring(5, 7)}')
                : null,
        onRefresh: offline || lockedArea ? null : _confirmReanalyze,
        refreshing: _busy,
        onShowOnMap: _showOnMap,
        top: const ForecastTitleRow(),
        onShare: () => showShareForecast(context, areaTitle: _area.title, result: result),
        miniMapBuilder: result.area.bounds == null
            ? null
            : (species) => AreaMiniMap(
              regionId: _area.regionId,
                  areaId: result.area.id,
                  bounds: result.area.bounds!,
                  species: species,
                  analyzedAt: _area.lastAnalyzedAt,
                  history: result.finds?.lastYear ?? const [],
                ),
        refineHintLabel: result.forestTypes.isEmpty ? null : _area.forestEdit?.label,
        // Уточнювати є що, лише коли в ділянці є ліс; без мережі й понад ліміт — ні.
        onRefineForest: o.forestEditOptions != null &&
                result.forestTypes.isNotEmpty &&
                (_area.forestEdit?.canEdit ?? false) &&
                !_busy &&
                !offline && !lockedArea
            ? () => _refineForest(result, o.forestEditOptions!)
            : null,
      ),
    );
  }
}

/// Значок дії з коротким підписом під ним.
class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.icon, required this.label, required this.tooltip, required this.onPressed});

  final Widget icon;
  final String label;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final color = onPressed == null ? kPlanshetMuted.withValues(alpha: 0.6) : kPlanshetInk;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 58, minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconTheme(data: IconThemeData(color: color, size: 26), child: icon),
                Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.text, this.action});

  final IconData icon;
  final String title;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: kPlanshetInk),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTheme.blockTitle.copyWith(color: kPlanshetInk),
            ),
            const SizedBox(height: 8),
            Text(text, textAlign: TextAlign.center, style: const TextStyle(color: kPlanshetInk)),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      );
}

/// Ділянки — язички на аркуші (UI-048): активна — темна «дошка» з кремовим текстом, вільна (Pro) —
/// «+ Нова ділянка», під замком — бліда з 🔒. Олівець відкриває меню «Перейменувати / Видалити ділянку»
/// (PO 2026-12-22); довге натискання — одразу «Назва ділянки».
class AreaSlotsRow extends StatelessWidget {
  const AreaSlotsRow({
    super.key,
    required this.slots,
    required this.selectedAreaId,
    required this.onTap,
    required this.onRename,
    this.onDelete,
  });

  final List<AnalysisSlot> slots;
  final String? selectedAreaId;
  final ValueChanged<AnalysisSlot> onTap;
  final ValueChanged<AnalysisSlot> onRename;

  /// `null` — видалити зараз не можна (без мережі, триває дія): пункт меню неактивний.
  final ValueChanged<AnalysisSlot>? onDelete;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        // Звичайно 54 px; з великим шрифтом плитки ростуть разом із текстом (UI-001).
        child: IntrinsicHeight(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < slots.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _SlotTile(
                      slot: slots[i],
                      selected: slots[i].areaId != null && slots[i].areaId == selectedAreaId,
                      onTap: () => onTap(slots[i]),
                      onRename: () => onRename(slots[i]),
                      onDelete: onDelete == null ? null : () => onDelete!(slots[i]),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
}

enum _SlotAction { rename, delete }

class _SlotTile extends StatelessWidget {
  const _SlotTile({
    required this.slot,
    required this.selected,
    required this.onTap,
    required this.onRename,
    this.onDelete,
  });

  final AnalysisSlot slot;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final locked = slot.state == AnalysisSlotState.locked;
    final fg = selected ? kPlanshetPaper : (locked ? kPlanshetMuted : kPlanshetInk);
    final Widget body = switch (slot.state) {
      AnalysisSlotState.area => Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 28, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  WholeWordsText(
                    slot.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, height: 1.15, fontWeight: FontWeight.w700, color: fg),
                  ),
                  if (slot.subtitle != null)
                    Text(slot.subtitle!, style: TextStyle(fontSize: 12, color: selected ? const Color(0xFFE2D6B8) : kPlanshetMuted)),
                ],
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: PopupMenuButton<_SlotAction>(
                key: ValueKey('rename-slot-${slot.slot}'),
                tooltip: 'Назва ділянки',
                padding: EdgeInsets.zero,
                iconSize: 18,
                constraints: const BoxConstraints(minWidth: 190),
                color: kPlanshetPaper,
                icon: Icon(Icons.edit_rounded, color: selected ? const Color(0xFFF2C46B) : kPlanshetMuted),
                onSelected: (a) => a == _SlotAction.rename ? onRename() : onDelete?.call(),
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: _SlotAction.rename,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.edit_outlined, color: kPlanshetInk),
                      title: Text('Перейменувати', style: TextStyle(color: kPlanshetInk)),
                    ),
                  ),
                  PopupMenuItem(
                    key: const ValueKey('delete-area'),
                    value: _SlotAction.delete,
                    enabled: onDelete != null,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.delete_outline_rounded, color: Colors.red.shade800),
                      title: Text('Видалити ділянку', style: TextStyle(color: Colors.red.shade800)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      AnalysisSlotState.empty => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.add_rounded, size: 18, color: kPlanshetInk),
            const SizedBox(width: 2),
            Flexible(
              child: Text(
                slot.title,
                maxLines: 2,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: kPlanshetInk),
              ),
            ),
          ],
        ),
      AnalysisSlotState.locked => Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_outline_rounded, size: 18, color: kPlanshetMuted),
            const SizedBox(height: 2),
            Text(slot.title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: kPlanshetMuted)),
          ],
        ),
    };
    return Material(
      key: ValueKey('slot-${slot.slot}'),
      color: selected ? kPlanshetBoard : (locked ? const Color(0xFFEFE5CF) : const Color(0xFFFBF5E7)),
      elevation: selected ? 2 : 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: selected ? kPlanshetBoard : kPlanshetLine),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        onLongPress: slot.state == AnalysisSlotState.area ? onRename : null,
        child: SizedBox.expand(child: body),
      ),
    );
  }
}

/// Результат діалогу назви: [value] `null` — повернути «Ділянка N».
class _RenameResult {
  const _RenameResult(this.value);
  final String? value;
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initial, required this.maxLength, required this.slot});

  final String initial;
  final int maxLength;
  final int slot;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final v = _text.text.trim();
    Navigator.pop(context, _RenameResult(v.isEmpty ? null : v));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Назва ділянки'),
        content: TextField(
          key: const ValueKey('area-label-field'),
          controller: _text,
          autofocus: true,
          maxLength: widget.maxLength,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: 'Наприклад: Біля Броників', helperText: 'Порожньо — «Ділянка ${widget.slot}»'),
          onSubmitted: (_) => _save(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Скасувати')),
          FilledButton(
            key: const ValueKey('area-label-save'),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.darkGreen),
            onPressed: _save,
            child: const Text('Зберегти'),
          ),
        ],
      );
}

/// «Сповіщати, коли почнеться хвиля?» — лише якщо push налаштовано в збірці.
class _WaveAlertsCard extends StatelessWidget {
  const _WaveAlertsCard({required this.onEnable, required this.onClose});

  final VoidCallback onEnable;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    const text = Text('Сповіщати, коли на ділянці почнеться хвиля?', style: TextStyle(fontSize: 13, color: AppTheme.darkGreen));
    final enable = TextButton(key: const ValueKey('wave-alerts-enable'), onPressed: onEnable, child: const Text('Увімкнути'));
    // Великий шрифт: кнопка під текстом, інакше вона стискає його до літери в рядку й виходить за край.
    final largeText = MediaQuery.textScalerOf(context).scale(13) > 13 * 1.2;
    return Padding(
        key: const ValueKey('wave-alerts-card'),
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
          decoration: BoxDecoration(
            color: const Color(0xFFFBF5E7),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: kPlanshetLine),
          ),
          child: Row(
            children: [
              const Icon(Icons.notifications_active_outlined, color: AppTheme.darkGreen, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: largeText
                    ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [text, enable])
                    : Row(children: [const Expanded(child: text), enable]),
              ),
              IconButton(
                tooltip: 'Не зараз',
                onPressed: onClose,
                icon: Icon(Icons.close_rounded, size: 18, color: AppTheme.textMuted),
              ),
            ],
          ),
        ),
      );
  }
}
