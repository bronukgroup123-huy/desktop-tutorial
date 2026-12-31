import 'package:flutter_client/data/models/analysis.dart';
import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Точка, яку карта підсвічує кільцями після «Показати на карті» з картки (PO 2026-12-19):
/// камера наводиться через `mapFocusPointProvider`, а ця точка кілька секунд «дзвенить» кільцями.
final mapHighlightPickProvider = StateProvider<String?>((ref) => null);

/// Скільки дзвенить підсвічена точка.
const kPickHighlightFor = Duration(seconds: 7);

/// Коли «дихає» золоте світіння під точками від друзів (PERF, PO 2026-12-23). Раніше дихало безкінечно,
/// поки на карті була хоч одна така точка: 11 разів на секунду команда в MapLibre і перемальовування
/// всієї карти. Тепер — [breaths] вдихи після того, як вкладку відкрили, з'явилась нова точка від друга
/// чи до точки перейшли з картки ([restart]); далі світіння рівне.
class SharedGlowBreath {
  SharedGlowBreath({DateTime Function()? now}) : _now = now ?? clock.now;

  /// Один вдих-видих.
  static const breath = Duration(milliseconds: 2400);

  /// Скільки вдихів, перш ніж світіння завмре.
  static const breaths = 3;

  final DateTime Function() _now;
  DateTime _until = DateTime(0);
  bool _visible = false;
  int _shared = 0;

  /// Стан карти: чи видно вкладку й чи можна анімувати ([visible]) і скільки точок від друзів ([shared]).
  void update({required bool visible, required int shared}) {
    final again = (visible && !_visible) || shared > _shared;
    _visible = visible;
    _shared = shared;
    if (again) restart();
  }

  /// Подихати знову (перейшли до точки з картки).
  void restart() => _until = _now().add(breath * breaths);

  /// Чи зараз дихає.
  bool get breathing => _visible && _shared > 0 && _until.isAfter(_now());
}

/// Порівнюємо тільки поля, які потрапляють у GeoJSON ділянок.
/// Свіжий прогноз або профіль можуть створити нові об'єкти з незмінною геометрією.
bool sameMapAreas(List<AnalysisArea>? previous, List<AnalysisArea> current) {
  if (identical(previous, current)) return true;
  if (previous == null || previous.length != current.length) return false;
  for (var i = 0; i < current.length; i++) {
    final a = previous[i], b = current[i];
    if (a.id != b.id ||
        a.regionId != b.regionId ||
        a.slot != b.slot ||
        a.sizeKm != b.sizeKm ||
        a.center.latitude != b.center.latitude ||
        a.center.longitude != b.center.longitude) {
      return false;
    }
  }
  return true;
}
