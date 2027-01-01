import '../api/api_client.dart';
import '../models/guardian.dart';

/// Наглядач (`/v1-guardian`, ADR-022): згода друга, похід, трек, «Все добре?», SOS.
class GuardianRepository {
  GuardianRepository(this._api);

  final ApiClient _api;

  Future<GuardianOverview> overview() async => GuardianOverview.fromJson(await _api.get('/v1-guardian') as Map<String, dynamic>);

  Future<HikeDetail> hike(String id, {DateTime? since}) async {
    final data = await _api.get('/v1-guardian', query: {
      'hike': id,
      if (since != null) 'since': since.toUtc().toIso8601String(),
    }) as Map<String, dynamic>;
    return HikeDetail.fromJson(data['hike'] as Map<String, dynamic>);
  }

  Future<HikeArchivePage> archive({Map<String,dynamic>? cursor}) async =>
      HikeArchivePage.fromJson(await _api.get('/v1-guardian/archive',query:cursor) as Map<String,dynamic>);
  Future<HikeGpxFile> gpx(String hikeId) async =>
      HikeGpxFile.fromJson(await _api.get('/v1-guardian/archive/$hikeId/gpx') as Map<String,dynamic>);

  Future<Map<String, dynamic>> _post(Map<String, dynamic> body) async => await _api.post('/v1-guardian', body: body) as Map<String, dynamic>;

  /// invite | accept_invite | decline_invite | remove | resign → текст для підказки.
  Future<String?> person(String action, String userId) async => (await _post({'action': action, 'user_id': userId}))['done_label'] as String?;

  Future<OwnerHike> start({
    required List<({double lat, double lng, String label})> route,
    required DateTime expectedReturn,
    required List<String> guardianIds,
    required String clientId,
    bool checklistDone = false,
  }) async {
    final data = await _post({
      'action': 'start',
      'checklist_done': checklistDone,
      'route': [for (final p in route) {'lat': p.lat, 'lng': p.lng, 'label': p.label}],
      'expected_return': expectedReturn.toUtc().toIso8601String(),
      'guardian_ids': guardianIds,
      'client_id': clientId,
    });
    return OwnerHike.fromJson(data['hike'] as Map<String, dynamic>);
  }

  /// Скасувати старт, на який не було відповіді: наявний похід закриється, а той, що ще в дорозі, не створиться.
  Future<void> cancelStart(String clientId) => _post({'action': 'cancel_start', 'client_id': clientId});

  /// Точки треку й батарея; відповідь — актуальний стан походу (чи питати «Все добре?»).
  /// [newestAge] — скільки тому телефон отримав останню точку: сервер не покладається на годинник телефону.
  /// [here] — де телефон зараз і скільки тому це виміряно: людина, що стоїть на місці, нових точок не дає.
  /// [seq] — номер пакета, щоразу більший: той самий або старіший пакет, що дійшов згодом, місця не змінить.
  Future<OwnerHike> track(String hikeId, List<({double lat, double lng, DateTime t, double acc})> points,
      {required int seq, int? battery, Duration? newestAge, ({double lat, double lng, double acc, DateTime t, Duration age})? here}) async {
    final data = await _post({
      'action': 'track',
      'hike_id': hikeId,
      'seq': seq,
      'points': [for (final p in points) {'lat': p.lat, 'lng': p.lng, 't': p.t.toUtc().toIso8601String(), 'acc': p.acc}],
      'battery': ?battery,
      'newest_age_s': ?newestAge?.inSeconds,
      if (here != null) 'here': {'lat': here.lat, 'lng': here.lng, 't': here.t.toUtc().toIso8601String(), 'acc': here.acc, 'age_s': here.age.inSeconds},
    });
    return OwnerHike.fromJson(data['hike'] as Map<String, dynamic>);
  }

  /// ok | extend | sos | sos_cancel | finish. Після finish — `hike: null`.
  /// [usedHomeNav] — для finish: повернулися за допомогою «Додому» (трофей «Своїм слідом»).
  Future<({OwnerHike? hike, String? done})> hikeAction(String action, String hikeId, {bool? usedHomeNav, int? sosRevision}) async {
    final data = await _post({
      'action': action,
      'hike_id': hikeId,
      'used_home_nav': ?usedHomeNav,
      'sos_revision': ?sosRevision,
    });
    final h = data['hike'];
    return (hike: h == null ? null : OwnerHike.fromJson(h as Map<String, dynamic>), done: data['done_label'] as String?);
  }

  /// Пробна тривога самому собі тими самими каналами, що й справжня.
  /// [token] — саме цей телефон: інакше перевірка могла б пройти на іншому пристрої акаунта.
  /// [token] — цей телефон; порожній — сповіщень на ньому немає (тоді лише Telegram).
  Future<String?> testAlert(String token) async =>
      (await _post({'action': 'test_alert', 'token': token}))['done_label'] as String?;

  Future<String> telegramLink() async => (await _post({'action': 'telegram_link'}))['url'] as String;

  Future<void> telegramUnlink() => _post({'action': 'telegram_unlink'});
}
