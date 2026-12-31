import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/analysis/forest_area.dart';

typedef ForestContour = List<List<List<double>>>;

/// Контур лісу навколо публічної точки: з ним сервер показує її приблизне місце в цьому ж лісі (ADR-019 §19.6).
/// Лісів на телефоні немає або вони не відкрилися — `null`: точка публікується зі звичайним зсувом.
final pickForestContourProvider = Provider<Future<ForestContour?> Function(LatLng)>((ref) => (point) async {
      final slugs = ref.read(meProvider).valueOrNull?.retainedRegionSlugs ?? const <String>{};
      for (final slug in slugs) {
        try {
          final forests = regionForestsProvider(slug);
          final load = ref.read(forests).valueOrNull ?? await ref.read(forests.future).timeout(const Duration(seconds: 8));
          final contour = forestContourAround(load.zones, point);
          if (contour != null) return contour;
        } catch (_) {
          // ліси цієї області недоступні
        }
      }
      return null;
    });
