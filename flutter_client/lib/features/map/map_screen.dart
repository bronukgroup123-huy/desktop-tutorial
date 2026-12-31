import '../pro/pro_screen.dart';
import 'ukraine_overview_screen.dart';
import '../../data/api/session_identity.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' show Point, cos;
import 'dart:typed_data';

import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import 'package:flutter_client/features/map/forest_summary.dart';
import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/download_bonus.dart';
import 'package:flutter_client/data/models/analysis.dart';
import 'package:flutter_client/data/models/forest_lod.dart';
import 'package:flutter_client/data/models/forest_zone.dart';
import 'package:flutter_client/data/models/geo.dart';
import 'package:flutter_client/data/models/pick.dart';
import 'package:flutter_client/data/models/region.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/analysis/forest_area.dart';
import 'package:flutter_client/features/analysis/analysis_square.dart';
import 'package:flutter_client/features/map/basemap_style.dart';
import 'package:flutter_client/features/map/map_backdrop.dart';
import 'package:flutter_client/features/map/map_wallpaper.dart';
import 'package:flutter_client/features/map/offline_glyphs.dart';
import 'package:flutter_client/features/map/region_camera.dart';
import 'package:flutter_client/features/map/region_picker.dart';
import 'package:flutter_client/features/picks/mushroom_marker.dart';
import 'package:flutter_client/features/picks/pick_drafts.dart';
import 'package:flutter_client/features/picks/new_pick_screen.dart';
import 'package:flutter_client/features/picks/pick_card_sheet.dart';
import 'package:flutter_client/features/safety/hike/compass_screen.dart' show routePath;
import 'package:flutter_client/features/safety/hike/hike_controller.dart';
import 'package:flutter_client/features/safety/hike/hike_on_map.dart';
import 'package:flutter_client/features/safety/guardian/watched_hikes.dart';
import 'package:flutter_client/features/map/map_focus.dart';
import 'package:flutter_client/data/models/guardian.dart';

/// Country mode replaces (not overlays) the region map, so its layer providers are not watched.
final ukraineOverviewModeProvider=StateProvider.autoDispose.family<Object?,String>((ref,userId)=>null);

/// Карта Home Region (план v8.2 §3.2, ADR-015 §15.2).
///
/// Усе, що стосується області, приходить із сервера:
///   * кордон і маска «острова», центр, масштаб — `GET /v1-regions/{slug}/geometry`;
///   * полігони лісів (тільки своєї області) з підписами й кольорами — `GET /v1-forest-zones`;
///   * тук-туки: публічні точки інших людей і власні — `GET /v1-picks/map` (ADR-018);
///   * аналіз ділянки 5×5 / 10×10 км — `/v1-analysis` (ADR-015).
/// Клік по пустому місцю точку не створює — тільки FAB «Тук-тук».
class MapScreen extends ConsumerWidget {
  const MapScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).valueOrNull;
    if (me == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final countrySession=ref.watch(ukraineOverviewModeProvider(me.id));
    if(countrySession!=null) {
      return UkraineOverviewScreen(key:ValueKey((me.id,countrySession)),session:countrySession,
        onExit:()=>ref.read(ukraineOverviewModeProvider(me.id).notifier).state=null);
    }
    final region = ref.watch(mapRegionProvider);
    if (region == null) {
      // Область обирається тут, перед завантаженням офлайн карти (ADR-016 §16.4, PO 2026-12-06).
      return const Scaffold(body: RegionPicker());
    }
    final geometry = ref.watch(regionGeometryProvider(region.slug));
    final content = geometry.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(e is ApiException ? e.userMessage : 'Не вдалося завантажити карту області.'),
              TextButton(
                onPressed: () => ref.invalidate(regionGeometryProvider(region.slug)),
                child: const Text('Повторити'),
              ),
            ],
          ),
        ),
      ),
      data: (g) => _OfflineMapGate(key: ValueKey('${me.id}:${g.slug}'), geometry: g),
    );
    // The map always displays a single authorised region at a time; both offline files are retained.
    // Без Pro смуги з його кнопками немає (рішення власника 2026-12-31); замок — лише коли друга область уже була.
    final canOverview = me.features.contains('map_all_ukraine');
    final canAddRegion = me.extraRegion == null && me.features.contains('second_region');
    if (!canOverview && !canAddRegion && me.extraRegion == null) return content;
    return Scaffold(
      appBar: AppBar(
        title: DropdownButton<String>(
          isExpanded: true,
          value: region.slug,
          items: [
            DropdownMenuItem(value: me.homeRegion!.slug, child: Text(me.homeRegion!.name, overflow: TextOverflow.ellipsis)),
            if (me.extraRegionActive && me.extraRegion != null)
              DropdownMenuItem(value: me.extraRegion!.slug, child: Text(me.extraRegion!.name, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (value) => ref.read(selectedMapRegionProvider(me.id).notifier).state = value,
        ),
        actions: [
          if (canOverview) IconButton(
            key: const ValueKey('open-ukraine-overview'),
            tooltip:'Вся Україна',
            icon:const Icon(Icons.public),
            onPressed:(){
              final session=sessionKey(ref.read(authRepositoryProvider).accessToken);
              if(session==null){showToast(context,'Увійдіть, щоб переглянути карту.');return;}
              ref.read(ukraineOverviewModeProvider(me.id).notifier).state=session;
            },
          ),
          if (canAddRegion)
            IconButton(
              tooltip: 'Обрати додаткову область',
              icon: const Icon(Icons.add_location_alt_outlined),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => Scaffold(
                  appBar: AppBar(),
                  body: RegionPicker(currentSlug: me.homeRegion!.slug, extra: true, onDone: () {
                    final fresh = ref.read(meProvider).valueOrNull;
                    if (fresh?.id == me.id) ref.read(selectedMapRegionProvider(me.id).notifier).state = fresh?.extraRegion?.slug;
                    Navigator.of(context).pop();
                  }),
                )));
              },
            ),
          if (!me.extraRegionActive && me.extraRegion != null)
            IconButton(tooltip:'Додаткова область потребує Pro',icon:const Icon(Icons.lock_outline),
              onPressed:()=>showProHint(context,'Друга область — у Pro. Її дані збережено.')),
        ],
      ),
      body: content,
    );
  }
}

Future<Set<String>> _confirmedRetainedRegions(WidgetRef ref, String slug) async {
  final me = ref.read(meProvider).valueOrNull;
  if (me == null) throw const ApiException(code: 'registration_required');
  if (slug == me.homeRegion?.slug) return me.retainedRegionSlugs;
  final fresh = await ref.read(meRepositoryProvider).fetchMe();
  if (fresh.id != me.id || !fresh.extraRegionActive || fresh.extraRegion?.slug != slug) {
    throw const ApiException(code:'pro_required',statusCode:403,
      serverMessage:'Додаткова область доступна лише з чинним Pro');
  }
  return fresh.retainedRegionSlugs;
}

/// Карта показується лише з офлайн карти області (ADR-020): серверних плиток немає.
/// Поки офлайн карту не завантажено — на екрані лише пропозиція завантажити її.
class _OfflineMapGate extends ConsumerWidget {
  const _OfflineMapGate({super.key, required this.geometry});

  final RegionGeometry geometry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = ref.watch(localBasemapProvider(geometry.slug));
    final file = local.valueOrNull;
    if (local.isLoading && file == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (file == null) return _OfflineMapPrompt(geometry: geometry);
    // Карта на телефоні — +10 спор за офлайн карту (раз на акаунт; і для завантаженої раніше).
    Future.microtask(() => ref.read(downloadBonusProvider.notifier).report(DownloadItem.basemap));
    final glyphs = ref.watch(_glyphsProvider);
    return glyphs.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, _) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => ref.invalidate(_glyphsProvider),
            child: const Text('Не вдалося підготувати карту. Повторити'),
          ),
        ),
      ),
      data: (glyphsDir) => _RegionMap(
        // Нова версія файлу — нова карта (MapLibre перечитує файл і скидає кеш).
        key: ValueKey('${file.path}@${file.meta.version}'),
        geometry: geometry,
        pmtilesPath: file.path,
        glyphsDir: glyphsDir,
        basemapVersion: file.meta.version,
      ),
    );
  }
}

/// «Офлайн карта»: по центру екрана — лише ця пропозиція; після завантаження з'являється
/// карта разом з усім іншим.
class _OfflineMapPrompt extends ConsumerStatefulWidget {
  const _OfflineMapPrompt({required this.geometry});

  final RegionGeometry geometry;

  @override
  ConsumerState<_OfflineMapPrompt> createState() => _OfflineMapPromptState();
}

class _OfflineMapPromptState extends ConsumerState<_OfflineMapPrompt> {
  double? _progress;
  String? _error;

  String get _slug => widget.geometry.slug;

  Future<void> _download() async {
    final files = widget.geometry.basemap;
    if (files == null || _progress != null) return;
    setState(() {
      _progress = 0;
      _error = null;
    });
    final repo = ref.read(basemapRepositoryProvider);
    try {
      final retained = await _confirmedRetainedRegions(ref,_slug);
      await for (final p in repo.download(_slug, files, retainSlugs: retained)) {
        if (mounted) setState(() => _progress = p);
      }
      ref.invalidate(localBasemapProvider(_slug));
    } catch (e) {
      if (mounted) {
        setState(() => _error = e is ApiException ? e.userMessage : e is FormatException
            ? e.message
            : 'Не вдалося завантажити. Перевірте інтернет і спробуйте ще раз.');
      }
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final remote = ref.watch(remoteBasemapProvider(_slug));
    final meta = remote.valueOrNull;
    final progress = _progress;
    final muted = AppTheme.textMuted;

    final Widget action;
    if (progress != null) {
      action = Column(
        children: [
          LinearProgressIndicator(value: progress, minHeight: 6, borderRadius: BorderRadius.circular(3)),
          const SizedBox(height: 8),
          Text('Завантаження… ${(progress * 100).round()}%', style: TextStyle(color: muted)),
        ],
      );
    } else if (remote.isLoading) {
      action = const CircularProgressIndicator();
    } else if (remote.hasError) {
      action = Column(
        children: [
          Text('Потрібен інтернет, щоб завантажити офлайн карту.', textAlign: TextAlign.center, style: TextStyle(color: muted)),
          TextButton(onPressed: () => ref.invalidate(remoteBasemapProvider(_slug)), child: const Text('Повторити')),
        ],
      );
    } else if (meta == null) {
      action = Text(
        'Офлайн карта для вашої області ще готується. Спробуйте пізніше.',
        textAlign: TextAlign.center,
        style: TextStyle(color: muted),
      );
    } else {
      action = FilledButton.icon(
        onPressed: _download,
        style: FilledButton.styleFrom(backgroundColor: AppTheme.darkGreen, minimumSize: const Size.fromHeight(50)),
        icon: const Icon(Icons.download_rounded),
        label: Text('Завантажити · ${meta.sizeLabel}'),
      );
    }

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.map_rounded, size: 64, color: AppTheme.darkGreen),
                const SizedBox(height: 16),
                Text(
                  'Офлайн карта',
                  style: AppTheme.screenTitle,
                ),
                const SizedBox(height: 10),
                _ChosenRegion(name: widget.geometry.name, slug: _slug, busy: progress != null),
                const SizedBox(height: 10),
                Text(
                  'Карта «${widget.geometry.name}» завантажується один раз і далі працює без '
                  'інтернету — і в лісі теж. Краще через Wi-Fi.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                action,
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: Colors.red.shade700)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Обрана область над кнопкою «Завантажити» і «Змінити», поки сервер дозволяє (ADR-016).
class _ChosenRegion extends ConsumerWidget {
  const _ChosenRegion({required this.name, required this.slug, required this.busy});

  final String name;
  final String slug;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).valueOrNull;
    final change = me?.homeRegion?.slug == slug ? me?.regionChange : null;
    return Container(
      key: const ValueKey('map-chosen-region'),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(color: AppTheme.tint, borderRadius: BorderRadius.circular(AppTheme.radiusField)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.place_rounded, color: AppTheme.darkGreen, size: 20),
              const SizedBox(width: 6),
              Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w700))),
              if (change?.allowed == true)
                TextButton(
                  key: const ValueKey('map-change-region'),
                  onPressed: busy
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => ChangeRegionScreen(currentSlug: slug)),
                          ),
                  child: const Text('Змінити'),
                ),
            ],
          ),
          if (change != null && change.reasonLabel.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 6, bottom: 4),
              child: Text(change.reasonLabel, style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
            ),
        ],
      ),
    );
  }
}

class _RegionMap extends ConsumerStatefulWidget {
  const _RegionMap({
    super.key,
    required this.geometry,
    required this.pmtilesPath,
    required this.glyphsDir,
    required this.basemapVersion,
  });

  final RegionGeometry geometry;

  /// Файл офлайн карти області на телефоні (PMTiles: підкладка + ліси).
  final String pmtilesPath;

  /// Тека з гліфами шрифту підписів на телефоні.
  final String glyphsDir;

  /// Версія офлайн карти на телефоні (для «Оновити офлайн карту»).
  final String basemapVersion;

  @override
  ConsumerState<_RegionMap> createState() => _RegionMapState();
}

class _RegionMapState extends ConsumerState<_RegionMap> {
  /// Карта MapLibre (малює відеокарта телефона); `null` — ще створюється.
  ml.MapLibreMapController? _ml;

  /// Стиль готовий — можна оновлювати шари застосунку (тук-туки, ділянки…).
  bool _styleReady = false;

  /// Стиль — один рядок на весь час життя карти (інакше MapLibre перезавантажує стиль).
  late final String _style = jsonEncode(offlineMapStyle(
    pmtilesPath: widget.pmtilesPath,
    glyphsDir: widget.glyphsDir,
    region: widget.geometry.polygons,
    transparentOutside: _wallpaper,
  ));

  /// Шпалери за прозорою картою (Android) замість фону-полотна під картою (BLK-021).
  final bool _wallpaper = mapWallpaperSupported;

  // Що вже передано в шари карти — оновлюємо лише змінене.
  Object? _pushedPicks;
  List<AnalysisArea>? _pushedAreas;
  Object? _pushedAnalysis;
  Object? _pushedPin;
  Object? _pushedRoute;
  Object? _pushedTrack;
  Object? _pushedWatched;
  final Set<String> _icons = {};
  bool _locating = false;
  bool _startingPick = false;

  // Аналіз ділянки (ADR-015): центр обирається дотиком до карти.
  bool _analysisMode = false;
  bool _analyzing = false;
  int _analysisSizeKm = 5;
  LatLng? _analysisCenter;

  /// Визначник лісу: тип лісу, по якому торкнулися, і де показати підпис.
  ({LatLng point, ForestZone zone})? _forestLabel;

  ({LatLng center, double zoom})? _fit;
  Size? _fitSize;
  double? _constraintZoom;

  // Ліси МАЛЮЄ офлайн карта (шар `forests` у файлі карти). Тут — лише ліси з файлу лісів
  // і їхній індекс для визначника, аналізу ділянки й уточнення.
  List<ForestZone>? _lodFor;
  ForestLod? _lod;

  /// Оновлення офлайн карти: частка 0…1; `null` — не качаємо.
  double? _updateProgress;

  RegionGeometry get _g => widget.geometry;

  // Точки від друзів (PO 2026-12-19): золоте світіння під ними «дихає» кілька вдихів ([SharedGlowBreath]),
  // далі рівне; після «Показати на карті» від точки кілька секунд розходяться кільця. Лише поки вкладку
  // видно й анімацію не вимкнено; ~11 кадрів/с.
  Timer? _pulse;
  final _pulseClock = Stopwatch();
  bool _pulseBusy = false;
  bool _animate = true;
  final _breath = SharedGlowBreath();
  String? _ringPick;
  DateTime _ringUntil = DateTime(0);
  bool _ringShown = false;
  Timer? _ringStop;

  bool get _ringActive => _ringPick != null && _ringUntil.isAfter(clock.now());

  @override
  void dispose() {
    _pulse?.cancel();
    _ringStop?.cancel();
    super.dispose();
  }

  /// Камера на точку з іншої вкладки; точка від друга — ближче й з кільцями.
  void _focusPoint(LatLng p) {
    if (_ml == null || !_styleReady) return; // карта ще створюється — наведемо, коли стиль буде готовий
    ref.read(mapFocusPointProvider.notifier).state = null;
    final pick = ref.read(mapHighlightPickProvider);
    if (pick == null) {
      _moveTo(p, 15);
      return;
    }
    ref.read(mapHighlightPickProvider.notifier).state = null;
    final b = _g.bounds;
    final inside = p.latitude >= b.southWest.latitude &&
        p.latitude <= b.northEast.latitude &&
        p.longitude >= b.southWest.longitude &&
        p.longitude <= b.northEast.longitude;
    if (!inside) {
      showToast(context, 'Ця точка в іншій області — на вашій карті її не видно. Відкрийте її в Google Картах.', isError: true);
      return;
    }
    _moveTo(p, 16);
    _breath.restart();
    _ringPick = pick;
    _ringUntil = clock.now().add(kPickHighlightFor);
    _ringShown = false;
    _ringStop?.cancel();
    _ringStop = Timer(kPickHighlightFor, () => unawaited(_hideRing()));
    _updatePulse();
  }

  /// Запустити чи зупинити «дихання» залежно від того, чи є що й чи можна анімувати.
  void _updatePulse() {
    if (!mounted) return;
    final run = _animate && _styleReady && (_breath.breathing || _ringActive);
    if (run && _pulse == null) {
      _pulseClock
        ..reset()
        ..start();
      _pulse = Timer.periodic(const Duration(milliseconds: 90), (_) => unawaited(_tick()));
    } else if (!run && _pulse != null) {
      _pulse!.cancel();
      _pulse = null;
      _pulseClock.stop();
      unawaited(_rest());
    } else if (!run) {
      unawaited(_rest());
    }
  }

  /// Значок стоїть низом картинки на точці, а під ніжкою гриба ще 6 px відступу — світіння під саму ніжку.
  static const _underStem = [0, -6];

  static ml.CircleLayerProperties _glowProps(double radius, double opacity) => ml.CircleLayerProperties(
        circleColor: kSharedGlowColor,
        circleRadius: radius,
        circleOpacity: opacity,
        circleBlur: 0.55,
        circleTranslate: _underStem,
        circlePitchAlignment: 'map',
      );

  static ml.CircleLayerProperties _ringProps(double radius, double opacity) => ml.CircleLayerProperties(
        circleColor: kSharedGlowColor,
        circleOpacity: 0,
        circleRadius: radius,
        circleStrokeColor: kSharedGlowColor,
        circleStrokeWidth: 3.5,
        circleStrokeOpacity: opacity,
        circleTranslate: _underStem,
        circlePitchAlignment: 'map',
      );

  Future<void> _showRing() async {
    if (_ringShown) return;
    await _ml?.setLayerFilter(MapLayers.focusRing, ['==', ['get', 'pick_id'], _ringPick]);
    _ringShown = true;
  }

  Future<void> _hideRing() async {
    _ringPick = null;
    if (!_ringShown) return;
    _ringShown = false;
    try {
      await _ml?.setLayerFilter(MapLayers.focusRing, ['==', ['get', 'pick_id'], '']);
    } catch (_) {}
  }

  Future<void> _tick() async {
    final c = _ml;
    if (c == null || _pulseBusy || !mounted) return;
    _pulseBusy = true;
    try {
      final t = _pulseClock.elapsedMilliseconds / 1000;
      if (_breath.breathing) {
        final b = 0.5 - 0.5 * cos(t * 2 * pi / (SharedGlowBreath.breath.inMilliseconds / 1000)); // вдих-видих
        await c.setLayerProperties(MapLayers.sharedGlow, _glowProps(14 + 10 * b, 0.5 + 0.35 * b));
      }
      if (_ringActive) {
        await _showRing();
        final q = (t % 1.3) / 1.3; // кільце розходиться й тане
        await c.setLayerProperties(MapLayers.focusRing, _ringProps(12 + 34 * q, 1 - q));
      } else if (_ringPick != null) {
        await _hideRing();
      }
    } catch (_) {
      // стиль перезавантажується — наступний кадр спробує знову
    } finally {
      _pulseBusy = false;
    }
    if (!_breath.breathing && !_ringActive) _updatePulse();
  }

  /// Без анімації: світіння рівне, кільце підсвіченої точки — нерухоме, доки не мине час.
  Future<void> _rest() async {
    final c = _ml;
    if (c == null || !_styleReady) return;
    try {
      await c.setLayerProperties(MapLayers.sharedGlow, _glowProps(18, 0.6));
      if (_ringActive) {
        await _showRing();
        await c.setLayerProperties(MapLayers.focusRing, _ringProps(24, 0.9));
      }
    } catch (_) {}
  }

  /// «Оновити офлайн карту»: нова версія (щомісяця — нові ліси й дороги) замінює стару.
  Future<void> _updateBasemap() async {
    final files = _g.basemap;
    if (files == null || _updateProgress != null) return;
    setState(() => _updateProgress = 0);
    try {
      final retained = await _confirmedRetainedRegions(ref,_g.slug);
      if (!mounted) return;
      await for (final p in ref.read(basemapRepositoryProvider).download(_g.slug, files, retainSlugs: retained)) {
        if (mounted) setState(() => _updateProgress = p);
      }
      ref.invalidate(localBasemapProvider(_g.slug));
      ref.invalidate(remoteBasemapProvider(_g.slug));
      if (mounted) showToast(context, 'Офлайн карту оновлено');
    } catch (e) {
      if (mounted) {
        showToast(context, e is ApiException ? e.userMessage : e is FormatException ? e.message : 'Не вдалося оновити карту. Спробуйте пізніше.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _updateProgress = null);
    }
  }

  @override
  void initState() {
    super.initState();
    // «Показати на карті» з вкладки «Прогноз», якщо карта ще не була відкрита.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final area = ref.read(mapFocusAreaProvider);
      if (mounted && area != null) _focusArea(area);
    });
  }

  /// Навести камеру на ділянку і скинути запит.
  void _focusArea(AnalysisArea area) {
    final c = _ml;
    if (c == null) return; // карта ще створюється — наведемо, коли буде готова
    final b = boundsOf(squareAround(area.center, area.sizeKm));
    c.animateCamera(ml.CameraUpdate.newLatLngBounds(
      ml.LatLngBounds(southwest: _mlLatLng(b.southWest), northeast: _mlLatLng(b.northEast)),
      left: regionPadding.left,
      top: regionPadding.top,
      right: regionPadding.right,
      bottom: regionPadding.bottom + 80,
    ));
    ref.read(mapFocusAreaProvider.notifier).state = null;
  }

  static ml.LatLng _mlLatLng(LatLng p) => ml.LatLng(p.latitude, p.longitude);

  void _moveTo(LatLng p, double zoom) => _ml?.animateCamera(ml.CameraUpdate.newLatLngZoom(_mlLatLng(p), zoom));

  /// Індекс лісів для тапу (визначник лісу) — один раз на набір лісів. Повний файл області
  /// вже підготовлено в ізоляті; запасні плитки — тут.
  void _ensureLod(ForestLoad? load) {
    final zones = load?.zones ?? const <ForestZone>[];
    if (identical(zones, _lodFor)) return;
    _lodFor = zones;
    _lod = load?.lod ?? buildForestLod(zones);
  }

  /// Тап по карті MapLibre: спершу тук-тук чи підпис ділянки під пальцем, далі — як раніше.
  Future<void> _onMapClick(Point<double> screen, ml.LatLng at) async {
    final point = LatLng(at.latitude, at.longitude);
    // «Створити маршрут на карті» (ADR-022 §22.3 п.4): дотик — нова точка маршруту.
    if (ref.read(routeEditProvider)) {
      final ctrl = ref.read(hikeProvider.notifier);
      if (!ref.read(routeAutoProvider) || ref.read(hikeProvider).route.isEmpty) {
        ctrl.addPoint(at.latitude, at.longitude);
        return;
      }
      final found = await ctrl.addAutoPoint(at.latitude, at.longitude);
      if (!mounted) return;
      if (found == null) {
        showToast(context, 'Стежок області ще немає на телефоні — з\'єднали прямою. Оновіть офлайн-карту.', isError: true);
      } else if (!found) {
        showToast(context, 'Поруч немає доріг і стежок — з\'єднали прямою', isError: true);
      }
      return;
    }
    final c = _ml;
    if (c != null && _styleReady && !_analysisMode) {
      try {
        final hits = await c.queryRenderedFeatures(screen, [MapLayers.picks, MapLayers.areaLabels], null);
        for (final h in hits) {
          final props = _propsOf(h);
          final pickId = props['pick_id'];
          if (pickId is String) {
            if (mounted) showPickCard(context, pickId, onMap: true);
            return;
          }
          final areaId = props['area_id'];
          if (areaId is String) {
            final area = ref.read(analysisOverviewProvider).valueOrNull?.areaById(areaId);
            if (area != null) _openArea(area);
            return;
          }
        }
      } catch (_) {
        // запит до карти не вдався — обробляємо тап як звичайний
      }
    }
    if (mounted) _onMapTap(point);
  }

  static Map<String, dynamic> _propsOf(Object? feature) {
    final f = feature is String ? jsonDecode(feature) : feature;
    final props = f is Map ? f['properties'] : null;
    return props is Map ? props.cast<String, dynamic>() : const {};
  }

  /// Тап по карті: у режимі аналізу — центр ділянки; інакше — визначник лісу
  /// (підпис типу на лісі). Прогноз — лише для ділянки аналізу, не для точки.
  void _onMapTap(LatLng point) {
    if (_analysisMode) {
      _setAnalysisCenter(point);
      return;
    }
    final zones = _lodFor;
    final hits = (zones == null || _lod == null)
        ? const <ForestZone>[]
        : _lod!.zonesAt(point, zones, level: forestLodLevelFor(_ml?.cameraPosition?.zoom ?? 12));
    if (hits.isEmpty) {
      if (_forestLabel != null) setState(() => _forestLabel = null);
      return;
    }
    // Під пальцем може бути кілька контурів OSM — беремо найдостовірніший і найточніший.
    setState(() => _forestLabel = (point: point, zone: pickForestAt(hits)));
  }

  /// Масштаб «вся область» під поточний розмір карти. При повороті екрана
  /// перераховується; поточне місце на карті зберігається, лише якщо воно
  /// стало далі за нову межу — повертаємо до всієї області.
  ({LatLng center, double zoom}) _fitFor(Size size, GeoBounds bounds) {
    if (_fit != null && _fitSize == size) return _fit!;
    final rotated = _fit != null;
    _fitSize = size;
    final fit = _fit = fitRegion(bounds, size);
    if (rotated) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if ((_ml?.cameraPosition?.zoom ?? fit.zoom) < fit.zoom) _moveTo(fit.center, fit.zoom);
      });
    }
    return fit;
  }

  /// Після pinch-zoom розширюємо або звужуємо допустимі позиції центру.
  /// Оновлення лише після зупинки камери не створює rebuild на кожному кадрі.
  void _updateCameraConstraint() {
    final zoom = _ml?.cameraPosition?.zoom;
    if (!mounted || zoom == null || !zoom.isFinite || (_constraintZoom != null && (zoom - _constraintZoom!).abs() < 0.01)) {
      return;
    }
    setState(() => _constraintZoom = zoom);
  }

  /// Кнопка «Вся область».
  void _showWholeRegion() {
    final fit = _fit;
    if (fit != null) _moveTo(fit.center, fit.zoom);
  }

  /// Місцезнаходження телефона. `null` — недоступне (пояснення вже показано).
  Future<LatLng?> _currentPosition() async => (await _currentFix())?.point;

  /// Місце телефона разом з ознакою підміни (для тук-тука). `null` — недоступне (пояснення вже показано).
  Future<PickFix?> _currentFix() async {
    try {
      return await currentPickFix();
    } on PickLocationException catch (e) {
      if (mounted) showToast(context, e.message, isError: true);
      return null;
    } catch (_) {
      if (mounted) showToast(context, 'Не вдалося визначити місцезнаходження', isError: true);
      return null;
    }
  }

  Future<void> _onMyLocationPressed() async {
    setState(() => _locating = true);
    try {
      final here = await _currentPosition();
      if (here == null || !mounted) return;
      if (!isInsideRegion(here, _g.polygons)) {
        showToast(context, 'Ви поза своєю областю (${_g.name})');
        return;
      }
      _moveTo(here, 14);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  /// «Тук-тук»: місце з телефона → камера (один кадр, без галереї) → форма.
  /// Точка поза своєю областю не створюється (ADR-015 §15.2).
  Future<void> _onAddPickPressed() async {
    if (_startingPick) return;
    setState(() => _startingPick = true);
    try {
      final fix = await _currentFix();
      if (fix == null || !mounted) return;
      final here = fix.point;
      if (!isInsideRegion(here, _g.polygons)) {
        showToast(context, 'Тук-тук можна створити лише у своїй області (${_g.name})', isError: true);
        return;
      }
      final photo = await takePickPhoto();
      if (photo == null || !mounted) return;
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => NewPickScreen(photo: photo, point: here, locationMocked: fix.mocked, capturedAt: clock.now()),
        ),
      );
      if (mounted) ref.invalidate(picksMapProvider);
    } catch (_) {
      if (mounted) showToast(context, 'Не вдалося відкрити камеру', isError: true);
    } finally {
      if (mounted) setState(() => _startingPick = false);
    }
  }

  /// «Не надіслано»: вибрати чернетку → та сама форма.
  Future<void> _openDrafts() async {
    final draft = await showPickDrafts(context);
    if (draft == null || !mounted) return;
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => NewPickScreen.draft(draft)));
    if (mounted) ref.invalidate(picksMapProvider);
  }

  // ─── Аналіз ділянки ────────────────────────────────────────────────────────

  /// Картка походу знизу карти; «На карті» — ставити точки маршруту.
  void _openHike() {
    if (!mounted) return;
    showHikeSheet(context, onRouteOnMap: () => ref.read(routeEditProvider.notifier).state = true);
  }

  void _toggleAnalysisMode() {
    setState(() {
      _analysisMode = !_analysisMode;
      _analysisCenter = null;
      _forestLabel = null;
    });
  }

  /// «Прогноз для цього місця» з картки лісу: режим аналізу з центром ділянки тут.
  void _analyzeAt(LatLng point) {
    setState(() {
      _analysisMode = true;
      _forestLabel = null;
      _analysisCenter = null;
    });
    _setAnalysisCenter(point);
  }

  void _setAnalysisCenter(LatLng point) {
    if (!isInsideRegion(point, _g.polygons)) {
      showToast(context, 'Оберіть місце в межах своєї області');
      return;
    }
    setState(() => _analysisCenter = point);
  }

  void _setAnalysisSize(AnalysisSizeOption option) {
    if (!option.available) {
      // Чи доступний розмір — вирішує сервер; показуємо його пояснення.
      showProHint(context, '${option.label}: ${option.lockLabel ?? 'Недоступно'}');
      return;
    }
    setState(() => _analysisSizeKm = option.sizeKm);
  }

  /// Створити ділянку в обраному місці й одразу проаналізувати. Пересунути
  /// ділянку потім не можна (ADR-015 §15.4) — результат і подальша робота з нею
  /// у вкладці «Прогноз».
  Future<void> _createArea() async {
    final center = _analysisCenter;
    if (center == null || _analyzing) return;
    setState(() => _analyzing = true);
    try {
      // Ліс у квадраті — з тих самих полігонів, що на карті (у БД сервера є не всі
      // області; раніше через це під видимим лісом приходило «лісів немає»).
      final zones = ref.read(regionForestsProvider(_g.slug)).valueOrNull?.zones ?? const <ForestZone>[];
      final forest = zones.isEmpty ? null : forestInSquare(zones, squareAround(center, _analysisSizeKm)).toJson();
      final result = await ref
          .read(analysisRepositoryProvider)
          .createArea(center: center, sizeKm: _analysisSizeKm, forest: forest);
      if (!mounted) return;
      ref.read(selectedAreaIdProvider.notifier).state = result.area.id;
      ref.invalidate(analysisOverviewProvider);
      setState(() {
        _analysisMode = false;
        _analysisCenter = null;
      });
      context.go('/forecast');
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'pro_required') { showProHint(context, e.userMessage); }
      else { showToast(context, e.userMessage, isError: true); }
      if (e.code == 'area_limit_reached') ref.invalidate(analysisOverviewProvider);
    } catch (_) {
      if (mounted) showToast(context, 'Не вдалося виконати аналіз. Спробуйте ще раз.', isError: true);
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  /// Відкрити ділянку у вкладці «Прогноз».
  void _openArea(AnalysisArea area) {
    ref.read(selectedAreaIdProvider.notifier).state = area.id;
    context.go('/forecast');
  }

  // ─── Шари застосунку на карті (GeoJSON) ────────────────────────────────────

  static List<List<double>> _ring(List<LatLng> corners) =>
      [for (final p in [...corners, corners.first]) [p.longitude, p.latitude]];

  static String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  Map<String, dynamic> _areasGeoJson(List<AnalysisArea> areas) => {
        'type': 'FeatureCollection',
        'features': [
          for (final a in areas) ...[
            {
              'type': 'Feature',
              'properties': {'area_id': a.id},
              'geometry': {
                'type': 'Polygon',
                'coordinates': [_ring(squareAround(a.center, a.sizeKm))],
              },
            },
            {
              'type': 'Feature',
              // північно-західний кут — підпис «Ділянка N · прогноз» (тап — відкрити прогноз)
              'properties': {'area_id': a.id, 'label': 'Ділянка ${a.slot} · прогноз'},
              'geometry': {
                'type': 'Point',
                'coordinates': [squareAround(a.center, a.sizeKm)[3].longitude, squareAround(a.center, a.sizeKm)[3].latitude],
              },
            },
          ],
        ],
      };

  Map<String, dynamic> _squareGeoJson(List<LatLng>? square) => square == null
      ? emptyFeatureCollection
      : {
          'type': 'Feature',
          'properties': <String, Object>{},
          'geometry': {
            'type': 'Polygon',
            'coordinates': [_ring(square)],
          },
        };

  Map<String, dynamic> _pinGeoJson(({LatLng point, ForestZone zone})? label) => label == null
      ? emptyFeatureCollection
      : {
          'type': 'Feature',
          'properties': {'color': _hex(label.zone.typeColor)},
          'geometry': {
            'type': 'Point',
            'coordinates': [label.point.longitude, label.point.latitude],
          },
        };

  static String _iconName(MapPick p) =>
      'pick-${p.markerColor.toARGB32()}-${p.isShared ? 2 : p.visibility == PickVisibility.private ? 1 : 0}'
      '${pickMarkerAsset(p.markerItem) == null ? '' : '-${p.markerItem}'}';

  Future<Map<String, dynamic>> _picksGeoJson(List<MapPick> picks) async {
    final c = _ml!;
    for (final p in picks) {
      final name = _iconName(p);
      if (_icons.add(name)) {
        final isPrivate = p.visibility == PickVisibility.private;
        // значок автора з крамниці (B9.6) — на своїй / поширеній мені приватній точці; інакше гриб
        final asset = pickMarkerAsset(p.markerItem);
        Uint8List? png;
        if (asset != null) {
          try {
            final bytes = (await rootBundle.load(asset)).buffer.asUint8List();
            png = await shopMarkerPng(bytes: bytes, color: p.markerColor, isPrivate: isPrivate, isShared: p.isShared);
          } catch (e) {
            debugPrint('[map] shop marker $asset failed: $e');
          }
        }
        png ??= await mushroomMarkerPng(color: p.markerColor, isPrivate: isPrivate, isShared: p.isShared);
        await c.addImage(name, png, false, 3);
      }
    }
    return {
      'type': 'FeatureCollection',
      'features': [
        for (final p in picks)
          {
            'type': 'Feature',
            'properties': {'pick_id': p.id, 'icon': _iconName(p), 'shared': p.isShared},
            'geometry': {
              'type': 'Point',
              'coordinates': [p.point.longitude, p.point.latitude],
            },
          },
      ],
    };
  }

  /// Фон поза областю — ОДНЕ полотно, прив'язане до землі (PO 2026-12-10): наближається
  /// разом з картою, нічого не перемикається й не зникає (див. `mapBackdropLayout`). Лежить
  /// під «землею» області й даними карти; файл карти обрізано по межі області (ADR-020 §8).
  Future<void> _loadMapBackdrop() async {
    final controller = _ml;
    if (controller == null || !_styleReady || _wallpaper) return;
    try {
      final screen = _fitSize ?? MediaQuery.sizeOf(context);
      final backdrop = await buildMapBackdropImage(_g.bounds, screen);
      if (!mounted || !_styleReady || !identical(controller, _ml)) return;
      final corners = mapBackdropCorners(backdrop.layout);
      final nw = corners.northWest, se = corners.southEast;
      await controller.addImageSource(
        mapBackdropSource,
        backdrop.png,
        ml.LatLngQuad(
          topLeft: ml.LatLng(nw.latitude, nw.longitude),
          topRight: ml.LatLng(nw.latitude, se.longitude),
          bottomRight: ml.LatLng(se.latitude, se.longitude),
          bottomLeft: ml.LatLng(se.latitude, nw.longitude),
        ),
      );
      await controller.addRasterLayer(
        mapBackdropSource,
        mapBackdropLayer,
        const ml.RasterLayerProperties(rasterOpacity: mapBackdropOpacity, rasterFadeDuration: 0),
        belowLayerId: regionGroundLayer,
      );
    } catch (e) {
      // Декор не повинен завадити роботі карти: поза областю лишається шавлієва заливка.
      debugPrint('[map] forest backdrop failed: $e');
    }
  }

  /// Передати в карту лише те, що змінилося (без перемальовування всього щокадру).
  Future<void> _syncOverlays({
    required List<MapPick> picks,
    required List<AnalysisArea> areas,
    required List<LatLng>? square,
    required ({LatLng point, ForestZone zone})? pin,
    required HikeState hike,
    required List<HikeDetail> watched,
  }) async {
    final c = _ml;
    if (c == null || !_styleReady || !mounted) return;
    try {
      if (!identical(picks, _pushedPicks)) {
        _pushedPicks = picks;
        await c.setGeoJsonSource(MapSources.picks, await _picksGeoJson(picks));
      }
      if (!sameMapAreas(_pushedAreas, areas)) {
        _pushedAreas = areas;
        try {
          await c.setGeoJsonSource(MapSources.areas, _areasGeoJson(areas));
        } catch (_) {
          // Не запам'ятовуємо невдалий запис: наступна перебудова повторить його.
          if (identical(_pushedAreas, areas)) _pushedAreas = null;
          rethrow;
        }
      }
      final squareKey = square == null ? null : '${square.first}${square[2]}';
      if (squareKey != _pushedAnalysis) {
        _pushedAnalysis = squareKey;
        await c.setGeoJsonSource(MapSources.analysis, _squareGeoJson(square));
      }
      if (!identical(pin, _pushedPin)) {
        _pushedPin = pin;
        await c.setGeoJsonSource(MapSources.forestPin, _pinGeoJson(pin));
      }
      // Похід: маршрут і пройдений трек.
      // Лінія — те, чим веде компас: шлях додому стежками або маршрут (стежками / прямими).
      final routeKey = (hike.route, hike.routeLegs, hike.returnMode == ReturnMode.auto ? hike.home : null);
      if (routeKey != _pushedRoute) {
        _pushedRoute = routeKey;
        final home = routeKey.$3;
        final path = home != null ? home.points : (hike.route.length > 1 ? routePath(hike).points : null);
        await c.setGeoJsonSource(MapSources.route, routeGeoJson(hike.route, path: path));
      }
      if (!identical(hike.track, _pushedTrack)) {
        _pushedTrack = hike.track;
        await c.setGeoJsonSource(MapSources.track, trackGeoJson([for (final p in hike.track) (lat: p.lat, lng: p.lng)]));
      }
      // Наглядач: походи друзів (маршрут, трек, останнє місце).
      if (!identical(watched, _pushedWatched)) {
        _pushedWatched = watched;
        await c.setGeoJsonSource(MapSources.watched, watchedGeoJson([
          for (final d in watched)
            (
              handle: d.summary.owner.handle,
              status: d.summary.statusLabel,
              alarm: d.summary.alarm,
              route: [for (final p in d.route) (lat: p.lat, lng: p.lng)],
              track: [for (final p in d.track) if (!p.lowAccuracy) (lat: p.lat, lng: p.lng)],
              last: d.summary.last == null ? null : (lat: d.summary.last!.lat, lng: d.summary.last!.lng),
            ),
        ]));
      }
    } catch (e) {
      debugPrint('[map] overlay sync failed: $e');
    }
  }

  void _onStyleLoaded() {
    _styleReady = true;
    _pushedAreas = null;
    _pushedPicks = _pushedAnalysis = _pushedPin = _pushedRoute = _pushedTrack = _pushedWatched = null;
    _icons.clear();
    if (!mounted) return;
    unawaited(_loadMapBackdrop());
    setState(() {}); // перебудова передасть шари застосунку
    final area = ref.read(mapFocusAreaProvider);
    if (area != null) _focusArea(area);
    _ringShown = false; // новий стиль — фільтр кілець знову порожній
    final point = ref.read(mapFocusPointProvider);
    if (point != null) _focusPoint(point);
    _updatePulse();
  }

  @override
  Widget build(BuildContext context) {
    // Ліси всієї області — з телефону; мережа лише раз на добу (офлайн-карта).
    final forests = ref.watch(regionForestsProvider(_g.slug));
    final load = forests.valueOrNull;
    _ensureLod(load);
    // Нова версія офлайн карти (щомісяця) — пропонуємо оновити; без мережі — нічого.
    final remoteMap = ref.watch(remoteBasemapProvider(_g.slug)).valueOrNull;
    final mapUpdate = remoteMap != null && remoteMap.version != widget.basemapVersion ? remoteMap : null;
    final offline = load?.offline ?? false;
    final loading = forests.isLoading || (load != null && !load.complete);
    final showError = (forests.hasError && !forests.isLoading) ||
        (load != null && load.complete && load.failed > 0);
    final bounds = _g.bounds;
    final picks = ref.watch(picksMapProvider).valueOrNull?.points ?? const <MapPick>[];
    final showPrivate = ref.watch(showPrivatePicksProvider);
    // Публічні сервер ще не дозволяє (рівень / ліміт) — кнопка одразу «Приватний тук-тук» (ADR-018 §18.2)
    final publicAllowed = ref.watch(meProvider.select((m) => m.valueOrNull?.picks?.publicAllowed)) ?? true;
    final center = _analysisCenter;
    final square = _analysisMode && center != null ? squareAround(center, _analysisSizeKm) : null;
    final overview = ref.watch(analysisOverviewProvider);
    final areas = (overview.valueOrNull?.areas ?? const <AnalysisArea>[]).where((a) => a.regionId == null || a.regionId == _g.id).toList();
    final forestLabel = _forestLabel;
    final hike = ref.watch(hikeProvider);
    final drafts = ref.watch(pickDraftsProvider).valueOrNull?.length ?? 0;
    final routeEdit = ref.watch(routeEditProvider);
    // «Похід» з «Безпеки» — відкрити картку походу, щойно карта на екрані.
    if (ref.watch(hikeSheetRequestProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !ref.read(hikeSheetRequestProvider)) return;
        ref.read(hikeSheetRequestProvider.notifier).state = false;
        _openHike();
      });
    }
    // Мережа стежок області — тихо разом з офлайн-картою (маршрут «Додому» без інтернету).
    ref.watch(trailsSyncProvider(_g.slug));
    ref.listen(mapFocusAreaProvider, (_, area) {
      if (area != null) _focusArea(area);
    });
    final watched = ref.watch(watchedHikesProvider).valueOrNull ?? const <HikeDetail>[];
    ref.listen(mapFocusPointProvider, (_, p) {
      if (p != null) _focusPoint(p);
    });
    _animate = TickerMode.valuesOf(context).enabled && !MediaQuery.disableAnimationsOf(context);
    _breath.update(visible: _animate, shared: picks.where((p) => p.isShared).length);
    // Шари застосунку на карті — після кадру й лише змінене.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) {
        _syncOverlays(picks: picks, areas: areas, square: square, pin: forestLabel, hike: hike, watched: watched);
        _updatePulse();
      },
    );

    return Scaffold(
      body: Stack(
        children: [
          if (_wallpaper) const Positioned.fill(child: MapWallpaper()),
          LayoutBuilder(builder: (context, box) {
            final fit = _fitFor(box.biggest, bounds);
            final constraintZoom = (_constraintZoom ?? fit.zoom).clamp(fit.zoom, 17.0).toDouble();
            final centerBounds = containedCameraCenterBounds(bounds, box.biggest, constraintZoom);
            return ml.MapLibreMap(
              styleString: _style,
              // Прозора поза областю — щоб було видно шпалери (повільніша за SurfaceView;
              // плавність перевіряється на пристрої, BLK-010).
              androidView: _wallpaper
                  ? const ml.AndroidMapView(surface: ml.AndroidMapSurface.translucentTextureView)
                  : null,
              initialCameraPosition: ml.CameraPosition(target: _mlLatLng(fit.center), zoom: fit.zoom),
              // Віддалитися далі, ніж уміщується вся область, не можна; ближче z17 — без сенсу.
              minMaxZoomPreference: ml.MinMaxZoomPreference(fit.zoom, 17),
              // MapLibre обмежує лише центр, тому використовуємо viewport-залежний
              // bbox допустимих центрів, а не сирий bbox області.
              cameraTargetBounds: ml.CameraTargetBounds(
                ml.LatLngBounds(
                  southwest: _mlLatLng(centerBounds.southWest),
                  northeast: _mlLatLng(centerBounds.northEast),
                ),
              ),
              // Без випадкового обертання й нахилу — північ завжди вгорі.
              rotateGesturesEnabled: false,
              tiltGesturesEnabled: false,
              compassEnabled: false,
              trackCameraPosition: true,
              attributionButtonPosition: ml.AttributionButtonPosition.bottomLeft,
              attributionButtonMargins: const Point(12, 8),
              onMapCreated: (c) => _ml = c,
              onStyleLoadedCallback: _onStyleLoaded,
              onCameraIdle: _updateCameraConstraint,
              // У режимі аналізу дотик обирає центр ділянки; інакше — тук-тук, ділянка або ліс.
              onMapClick: _onMapClick,
            );
          }),
          if (forestLabel != null)
            Positioned(
              left: 16,
              right: 80,
              top: MediaQuery.of(context).padding.top + (showError ? 136 : 76),
              child: ForestSummaryCard(
                zone: forestLabel.zone,
                species: forestSeasonSpecies(
                  ref.watch(catalogProvider).valueOrNull?.species ?? const [],
                  forestLabel.zone.forestType,
                  clock.now().month,
                ),
                onClose: () => setState(() => _forestLabel = null),
                onSpecies: (id) => context.push('/catalog/$id'),
                onAnalyze: () => _analyzeAt(forestLabel.point),
              ),
            ),
          _Header(title: _g.name, loading: loading, offline: offline),
          if (forests.hasError && !forests.isLoading)
            _ErrorBanner(
              message: forests.error is ApiException
                  ? (forests.error as ApiException).userMessage
                  : 'Не вдалося завантажити ліси',
              onRetry: () => ref.invalidate(regionForestsProvider(_g.slug)),
            )
          else if (load != null && load.complete && load.failed > 0)
            _ErrorBanner(
              message: offline
                  ? 'Немає інтернету — частину лісів не завантажено'
                  : 'Частину лісів не вдалося завантажити',
              onRetry: () => ref.invalidate(regionForestsProvider(_g.slug)),
            ),
          // Інструменти карти — праворуч під заголовком, однакового вигляду.
          Positioned(
            right: 16,
            // під банером помилки, якщо він показаний
            top: MediaQuery.of(context).padding.top + (showError ? 136 : 76),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _MapToolButton(
                  heroTag: 'whole_region',
                  tooltip: 'Вся область',
                  icon: Icons.zoom_out_map_rounded,
                  onPressed: _showWholeRegion,
                ),
                const SizedBox(height: 10),
                _MapToolButton(
                  heroTag: 'my_location',
                  tooltip: 'Моє місцезнаходження',
                  icon: Icons.my_location_rounded,
                  busy: _locating,
                  onPressed: _locating ? null : _onMyLocationPressed,
                ),
              ],
            ),
          ),
          if (routeEdit)
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: _RoutePanel(
                route: hike.route,
                auto: ref.watch(routeAutoProvider),
                onAuto: (v) => ref.read(routeAutoProvider.notifier).state = v,
                onUndo: ref.read(hikeProvider.notifier).removeLast,
                onDone: () {
                  ref.read(routeEditProvider.notifier).state = false;
                  // маршрут готовий — назад до картки походу («Почати похід»)
                  _openHike();
                },
              ),
            )
          else if (_analysisMode)
            Positioned(
              left: 16,
              right: 16,
              bottom: 60,
              child: _AnalysisPanel(
                overview: overview,
                sizeKm: _analysisSizeKm,
                centerSelected: _analysisCenter != null,
                busy: _analyzing,
                onSize: _setAnalysisSize,
                onAnalyze: _createArea,
                onClose: _toggleAnalysisMode,
                onRetry: () => ref.invalidate(analysisOverviewProvider),
                onOpenAreas: () => context.go('/forecast'),
              ),
            )
          else ...[
            // Режими карти — внизу ліворуч, з підписами.
            Positioned(
              left: 16,
              bottom: 60,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Похід (PO 2026-12-21: переїхав сюди з «Безпеки») — маршрут, запис шляху, «Додому».
                  // час походу — щохвилини, навіть коли людина стоїть і GPS мовчить
                  MinuteTicker(
                    enabled: hike.active,
                    builder: (_) => _MapPill(
                      key: const ValueKey('map-hike'),
                      icon: hike.active ? Icons.hiking_rounded : Icons.route_rounded,
                      label: hikePillLabel(hike),
                      active: hike.active,
                      activeColor: AppTheme.accentOrange,
                      onPressed: _openHike,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (mapUpdate != null) ...[
                    _MapPill(
                      icon: Icons.system_update_alt_rounded,
                      label: _updateProgress == null
                          ? 'Оновити офлайн карту · ${mapUpdate.sizeLabel}'
                          : 'Оновлення карти… ${(_updateProgress! * 100).round()}%',
                      onPressed: _updateBasemap,
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (drafts > 0) ...[
                    _MapPill(
                      key: const ValueKey('map-drafts'),
                      icon: Icons.outbox_rounded,
                      label: 'Не надіслано: $drafts',
                      active: true,
                      activeColor: AppTheme.accentOrange,
                      onPressed: _openDrafts,
                    ),
                    const SizedBox(height: 8),
                  ],
                  _MapPill(
                    icon: Icons.crop_free_rounded,
                    label: 'Аналіз ділянки',
                    onPressed: _toggleAnalysisMode,
                  ),
                  const SizedBox(height: 8),
                  _MapPill(
                    icon: showPrivate ? Icons.lock_rounded : Icons.lock_open_rounded,
                    label: 'Приватні точки',
                    active: showPrivate,
                    onPressed: () => ref.read(showPrivatePicksProvider.notifier).state = !showPrivate,
                  ),
                ],
              ),
            ),
            // Головна дія — окремо, внизу праворуч.
            Positioned(
              right: 16,
              bottom: 24,
              child: FloatingActionButton.extended(
                heroTag: 'add_pick',
                onPressed: _startingPick ? null : _onAddPickPressed,
                backgroundColor: AppTheme.darkGreen,
                foregroundColor: Colors.white,
                icon: _startingPick
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.photo_camera_rounded),
                label: Text(showPrivate || !publicAllowed ? 'Приватний тук-тук' : 'Тук-тук'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.loading, this.offline = false});

  final String title;
  final bool loading;

  /// Немає інтернету — ліси показано зі збереженої копії.
  final bool offline;

  @override
  Widget build(BuildContext context) => Positioned(
        top: MediaQuery.of(context).padding.top + 12,
        left: 16,
        right: 16,
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.backgroundColor.withValues(alpha: 0.95),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(color: AppTheme.darkGreen.withValues(alpha: 0.1), blurRadius: 8),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.forest_rounded, size: 20, color: AppTheme.darkGreen),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: TextStyle(fontFamily: AppTheme.serif, fontWeight: FontWeight.bold, color: AppTheme.darkGreen),
                ),
                if (loading) ...[
                  const SizedBox(width: 10),
                  const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                ],
                if (offline) ...[
                  const SizedBox(width: 10),
                  const Icon(Icons.cloud_off_rounded, size: 18, color: AppTheme.accentOrange),
                  const SizedBox(width: 4),
                  const Text('офлайн', style: TextStyle(color: AppTheme.accentOrange, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
      );
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Positioned(
        top: MediaQuery.of(context).padding.top + 64,
        left: 16,
        right: 16,
        child: Material(
          color: AppTheme.errorRed,
          borderRadius: BorderRadius.circular(12),
          child: ListTile(
            dense: true,
            textColor: Colors.white,
            title: Text(message),
            trailing: TextButton(
              onPressed: onRetry,
              child: const Text('Повторити', style: TextStyle(color: Colors.white)),
            ),
          ),
        ),
      );
}

/// Кругла кнопка-інструмент карти (бежева з зеленою іконкою).
class _MapToolButton extends StatelessWidget {
  const _MapToolButton({
    required this.heroTag,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.busy = false,
  });

  final String heroTag;
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) => FloatingActionButton.small(
        heroTag: heroTag,
        tooltip: tooltip,
        onPressed: onPressed,
        backgroundColor: AppTheme.backgroundColor,
        foregroundColor: AppTheme.darkGreen,
        elevation: 3,
        child: busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.darkGreen),
              )
            : Icon(icon),
      );
}

/// Кнопка режиму карти з підписом (бежева; активна — зелена).
class _MapPill extends StatelessWidget {
  const _MapPill({super.key, required this.icon, required this.label, required this.onPressed, this.active = false, this.activeColor = AppTheme.darkGreen});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool active;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    final background = active ? activeColor : AppTheme.backgroundColor;
    final foreground = active ? Colors.white : AppTheme.darkGreen;
    return Material(
      color: background,
      elevation: 3,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: foreground),
              const SizedBox(width: 8),
              Text(label, style: TextStyle(color: foreground, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Панель аналізу ділянки: підказка, розміри, ліміт на сьогодні, кнопка запуску.
/// Розміри, їхня доступність («Доступно в Pro») і ліміт приходять із сервера.
class _AnalysisPanel extends StatelessWidget {
  const _AnalysisPanel({
    required this.overview,
    required this.sizeKm,
    required this.centerSelected,
    required this.busy,
    required this.onSize,
    required this.onAnalyze,
    required this.onClose,
    required this.onRetry,
    required this.onOpenAreas,
  });

  final AsyncValue<AnalysisOverview> overview;
  final int sizeKm;
  final bool centerSelected;
  final bool busy;
  final ValueChanged<AnalysisSizeOption> onSize;
  final VoidCallback onAnalyze;
  final VoidCallback onClose;
  final VoidCallback onRetry;
  final VoidCallback onOpenAreas;

  @override
  Widget build(BuildContext context) {
    final data = overview.valueOrNull;
    final muted = AppTheme.textMuted;
    return Material(
      color: AppTheme.backgroundColor,
      elevation: 6,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.crop_free_rounded, color: AppTheme.darkGreen),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Аналіз ділянки',
                    style: TextStyle(fontFamily: AppTheme.serif, fontWeight: FontWeight.bold, color: AppTheme.darkGreen),
                  ),
                ),
                IconButton(
                  tooltip: 'Закрити',
                  onPressed: onClose,
                  icon: const Icon(Icons.close_rounded, color: AppTheme.darkGreen),
                ),
              ],
            ),
            if (data == null && overview.isLoading)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (data == null)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        overview.error is ApiException
                            ? (overview.error as ApiException).userMessage
                            : 'Не вдалося завантажити налаштування аналізу.',
                      ),
                    ),
                    TextButton(onPressed: onRetry, child: const Text('Повторити')),
                  ],
                ),
              )
            else if (!data.canCreate) ...[
              // Ділянку не пересувають: нова — лише після видалення старої (або в Pro).
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(data.createHintLabel ?? 'Вільного місця для нової ділянки немає.'),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilledButton.icon(
                  onPressed: onOpenAreas,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.darkGreen,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  icon: const Icon(Icons.insights_rounded),
                  label: const Text('Мої ділянки'),
                ),
              ),
            ] else ...[
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  centerSelected
                      ? 'Центр обрано. Перед створенням його можна змінити — торкніться іншого місця. '
                          'Після створення ділянку пересунути не можна.'
                      : data.hintLabel,
                  style: TextStyle(color: muted),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final option in data.sizes)
                    ChoiceChip(
                      avatar: option.available ? null : const Icon(Icons.lock_outline_rounded, size: 16),
                      label: Text(option.available ? option.label : '${option.label} · ${option.lockLabel ?? ''}'),
                      selected: option.available && option.sizeKm == sizeKm,
                      onSelected: busy ? null : (_) => onSize(option),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilledButton.icon(
                  onPressed: centerSelected && !busy ? onAnalyze : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.darkGreen,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.insights_rounded),
                  label: Text(busy ? 'Аналізуємо…' : 'Створити ділянку й аналізувати'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Гліфи шрифту підписів офлайн карти — на диску (копіюються з ресурсів один раз).
final _glyphsProvider = offlineGlyphsProvider;

/// Визначник лісу: тип (і вік), площа, звідки тип. Тап — закрити.
/// Режим «Створити маршрут на карті» (ADR-022 §22.3 п.4): підказка, кількість точок,
/// «Скасувати останню», «Готово» — назад до картки походу.
class _RoutePanel extends StatelessWidget {
  const _RoutePanel({required this.route, required this.auto, required this.onAuto, required this.onUndo, required this.onDone});

  final List<RoutePoint> route;

  /// «Стежками» — між точками шлях прокладається автоматично; «Власний» — прямі.
  final bool auto;
  final ValueChanged<bool> onAuto;
  final VoidCallback onUndo;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Material(
        key: const ValueKey('route-panel'),
        elevation: 4,
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Маршрут походу', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: AppTheme.darkGreen)),
              const SizedBox(height: 4),
              Text(
                route.isEmpty
                    ? 'Торкніться карти там, де лишаєте машину або входите в ліс, — це старт.'
                    : 'Точок: ${route.length}. Додайте ще місця дотиком або натисніть «Готово».',
                style: TextStyle(color: AppTheme.textMuted),
              ),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                key: const ValueKey('route-mode'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: true, label: Text('Автоматичний'), icon: Icon(Icons.alt_route_rounded)),
                  ButtonSegment(value: false, label: Text('Власний'), icon: Icon(Icons.timeline_rounded)),
                ],
                selected: {auto},
                onSelectionChanged: (s) => onAuto(s.first),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  auto ? 'Між точками — дорогами й стежками, в обхід води й боліт' : 'Між точками — прямі лінії, як ви поставили',
                  style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  TextButton.icon(
                    key: const ValueKey('route-undo'),
                    onPressed: route.isEmpty ? null : onUndo,
                    icon: const Icon(Icons.undo_rounded, size: 18),
                    label: const Text('Скасувати останню'),
                  ),
                  const Spacer(),
                  FilledButton(
                    key: const ValueKey('route-done'),
                    onPressed: onDone,
                    style: FilledButton.styleFrom(backgroundColor: AppTheme.darkGreen),
                    child: const Text('Готово'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}
