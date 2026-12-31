import 'package:flutter_client/data/models/analysis.dart';
import 'package:flutter_client/features/map/map_focus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

AnalysisArea _area({
  String id = 'a',
  int slot = 1,
  int sizeKm = 5,
  int regionId = 1,
  LatLng center = const LatLng(50, 30),
  String? label,
}) => AnalysisArea(
  id: id, slot: slot, regionId: regionId, center: center,
  sizeKm: sizeKm, sizeLabel: '$sizeKm км', label: label,
);

void main() {
  test('identical map geometry does not resubmit overlays after unrelated rebuilds', () {
    List<AnalysisArea>? pushed;
    var submissions = 0;
    void rebuild(List<AnalysisArea> areas) {
      // The actual map build filters overview.areas into a fresh list each time.
      final visible = areas.where((a) => a.regionId == 1).toList();
      if (!sameMapAreas(pushed, visible)) {
        submissions++;
        pushed = visible;
      }
    }

    for (var i = 0; i < 4; i++) {
      rebuild([_area(label: 'updated profile/forecast $i'), _area(id: 'different-region', regionId: 2)]);
    }
    expect(submissions, 1);
    rebuild([]);
    expect(submissions, 2, reason: 'area removal must clear native overlay');
    pushed = null;
    rebuild([]);
    expect(submissions, 3, reason: 'style reload must resubmit even an empty overlay');
  });

  test('every field drawn by native geometry and its order is considered', () {
    final original = [_area(), _area(id: 'b', slot: 2)];
    for (final changed in [
      [_area(id: 'new'), original[1]],
      [_area(slot: 3), original[1]],
      [_area(sizeKm: 10), original[1]],
      [_area(center: const LatLng(51, 30)), original[1]],
      [_area(center: const LatLng(50, 31)), original[1]],
      [_area(regionId: 2), original[1]],
      [original[1], original[0]],
      [original[0]],
      <AnalysisArea>[],
    ]) {
      expect(sameMapAreas(original, changed), isFalse);
    }
    expect(sameMapAreas(null, []), isFalse);
  });
}
