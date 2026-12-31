import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import '../../data/api/api_exception.dart';
import '../../data/api/session_identity.dart';
import '../../data/models/geo.dart';
import '../../data/models/region.dart';
import '../../data/providers.dart';
import '../pro/pro_screen.dart';

/// Boundary-only canvas, deliberately independent of MapLibre, offline-region
/// providers, forest/pick/forecast layers and geolocation or write controls.
class UkraineOverviewScreen extends ConsumerStatefulWidget {
  const UkraineOverviewScreen({
    super.key,
    required this.session,
    required this.onExit,
  });
  final Object session;
  final VoidCallback onExit;
  @override
  ConsumerState<UkraineOverviewScreen> createState() =>
      _UkraineOverviewScreenState();
}

class _UkraineOverviewScreenState extends ConsumerState<UkraineOverviewScreen> {
  UkraineOverview? _overview;
  String? _error;
  bool _loading = true;

  bool get _sameSession =>
      widget.session ==
      sessionKey(ref.read(authRepositoryProvider).accessToken);

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    if (!mounted || !_sameSession) return;
    setState(() {
      _loading = true;
      _error = null;
      _overview = null;
    });
    try {
      final data = await ref
          .read(regionsRepositoryProvider)
          .fetchUkraineOverview();
      if (!mounted || !_sameSession) return;
      setState(() => _overview = data);
    } on ApiException catch (e) {
      if (!mounted || !_sameSession) return;
      setState(() => _error = e.userMessage);
      if (e.code == 'pro_required') showProHint(context, e.userMessage);
    } catch (_) {
      if (mounted && _sameSession) {
        setState(() => _error = 'Не вдалося завантажити межі України.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(authStateProvider);
    final me = ref.watch(meProvider).valueOrNull;
    final allowed =
        _sameSession &&
        (me == null || me.fromCache || me.features.contains('map_all_ukraine'));
    final data = allowed ? _overview : null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onExit();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'До своєї області',
            icon: const Icon(Icons.arrow_back),
            onPressed: widget.onExit,
          ),
          title: const Text('Вся Україна'),
        ),
        body: !allowed
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Доступ змінився. Поверніться до своєї області.',
                      ),
                      TextButton(
                        onPressed: widget.onExit,
                        child: const Text('До області'),
                      ),
                    ],
                  ),
                ),
              )
            : _loading
            ? const Center(child: CircularProgressIndicator())
            : data == null
            ? ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(_error ?? 'Межі недоступні.'),
                  TextButton(onPressed: _load, child: const Text('Повторити')),
                ],
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'Лише огляд адміністративних меж. Тут немає лісів, знахідок, прогнозу або створення ділянок.',
                  ),
                  const SizedBox(height: 10),
                  const Text('Північ ↑ · Збільшуйте та рухайте карту.'),
                  const SizedBox(height: 8),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xffeef1e8),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: AspectRatio(
                        aspectRatio: 1.35,
                        child: InteractiveViewer(
                          minScale: 1,
                          maxScale: 5,
                          boundaryMargin: const EdgeInsets.all(16),
                          child: Semantics(
                            label:
                                'Огляд меж України, ${data.regions.length} адміністративних одиниць. Список назв нижче.',
                            child: CustomPaint(
                              key: const ValueKey('ukraine-boundaries-canvas'),
                              painter: _BoundaryPainter(data),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    data.sourceLabel,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  ExpansionTile(
                    title: Text(
                      'Адміністративні одиниці (${data.regions.length})',
                    ),
                    children: [
                      for (final r in ([
                        ...data.regions,
                      ]..sort((a, b) => a.name.compareTo(b.name))))
                        ListTile(title: Text(r.name)),
                    ],
                  ),
                  OutlinedButton(
                    onPressed: widget.onExit,
                    child: const Text('До своєї області'),
                  ),
                ],
              ),
      ),
    );
  }
}

class _BoundaryPainter extends CustomPainter {
  const _BoundaryPainter(this.data);
  final UkraineOverview data;
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = data.bounds, sw = bounds.southWest, ne = bounds.northEast;
    final xScale = math.cos((sw.latitude + ne.latitude) * math.pi / 360).abs();
    final dx = (ne.longitude - sw.longitude) * xScale,
        dy = ne.latitude - sw.latitude;
    if (dx <= 0 ||
        dy <= 0 ||
        !dx.isFinite ||
        !dy.isFinite ||
        size.width < 12 ||
        size.height < 12) {
      return;
    }
    final scale = math.min((size.width - 12) / dx, (size.height - 12) / dy);
    final left = (size.width - dx * scale) / 2,
        top = (size.height - dy * scale) / 2;
    final fill = Paint()..color = const Color(0xffc4d3b1);
    final line = Paint()
      ..color = const Color(0xff496343)
      ..strokeWidth = 0.9
      ..style = PaintingStyle.stroke;
    for (final region in data.regions) {
      final path = Path()..fillType = PathFillType.evenOdd;
      void ring(List<LatLng> points) {
        if (points.isEmpty) return;
        final positions = points
            .map(
              (p) => Offset(
                left + (p.longitude - sw.longitude) * xScale * scale,
                top + (ne.latitude - p.latitude) * scale,
              ),
            )
            .toList();
        if (positions.any((p) => !p.dx.isFinite || !p.dy.isFinite)) return;
        path.moveTo(positions.first.dx, positions.first.dy);
        for (final p in positions.skip(1)) {
          path.lineTo(p.dx, p.dy);
        }
        path.close();
      }

      for (final GeoPolygon p in region.polygons) {
        ring(p.outer);
        for (final h in p.holes) {
          ring(h);
        }
      }
      canvas.drawPath(path, fill);
      canvas.drawPath(path, line);
    }
  }

  @override
  bool shouldRepaint(covariant _BoundaryPainter oldDelegate) =>
      oldDelegate.data != data;
}
