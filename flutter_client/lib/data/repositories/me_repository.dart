import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../local/local_store.dart';
import '../local/offline_cache.dart';
import '../models/me.dart';
import '../models/avatars.dart';
import '../models/shop.dart';
import '../models/trophies.dart';

/// Профіль і онбординг (`/v1-me`). Рішення «який екран далі» приймає сервер.
///
/// Остання відповідь сервера зберігається на телефоні (разом з UUID користувача):
/// без інтернету застосунок відкривається з нею — гість не застрягає на заставці.
class MeRepository {
  MeRepository(this._api, {
    LocalStore? store,
    String? Function()? userId,
    Future<bool> Function()? mapOnDevice,
    OfflineCache? offlineCache,
  })  : _store = store,
        _userId = userId,
        _mapOnDevice = mapOnDevice,
        _offline = offlineCache ?? OfflineCache(store, () => userId?.call());

  final ApiClient _api;
  final LocalStore? _store;
  final String? Function()? _userId;

  /// Чи є на телефоні офлайн карта — сервер дозволяє змінити область без неї раз на 30 днів
  /// (ADR-016 §16.4.6). `null` (тести) — не повідомляємо, сервер вважає, що карта є.
  final Future<bool> Function()? _mapOnDevice;

  Future<bool?> _deviceHasMap() async {
    try {
      return await _mapOnDevice?.call();
    } catch (_) {
      return null; // не змогли перевірити — як старі збірки
    }
  }

  static const cacheKey = 'me_profile';

  /// Профіль із сервера (і зберегти на телефоні).
  Future<Me> fetchMe() async {
    final onDevice = await _deviceHasMap();
    return _save(await _api.get('/v1-me', query: onDevice == null ? null : {'map_on_device': onDevice ? '1' : '0'}));
  }

  /// Збережений профіль цього ж користувача; `null` — немає або належить іншому.
  Future<Me?> cached() async {
    final uid = _userId?.call();
    if (_store == null || uid == null) return null;
    final entry = await _store.read(cacheKey);
    final data = entry?.data;
    if (data is! Map || data['user_id'] != uid || data['me'] is! Map) return null;
    try {
      return Me.fromJson(Map<String, dynamic>.from(data['me'] as Map));
    } catch (_) {
      await _store.delete(cacheKey); // формат змінився — візьмемо з сервера
      return null;
    }
  }

  /// З сервера, а без інтернету — збережений профіль (якщо є).
  Future<Me> fetchMeOrCached() async {
    try {
      return await fetchMe();
    } on ApiException catch (e) {
      if (!e.isNetworkError) rethrow;
      return await cached() ?? (throw e);
    }
  }

  /// Забути збережений профіль (вихід з акаунта).
  Future<void> clearCache() async {
    await _offline.clear(); // друзі, навчання, точки, спори
    await _store?.delete(cacheKey);
    await _store?.delete(trophiesCacheKey);
    await _store?.delete(certifiedCacheKey);
  }

  /// Спільний крок онбордингу: область + згода з EULA/Privacy (план v8.2 §3.7).
  /// [termsVersion] — `onboarding.terms_version` з останньої відповіді `GET /v1-me`.
  Future<Me> completeOnboarding({
    required String regionSlug,
    required String termsVersion,
  }) =>
      _patch({'home_region_slug': regionSlug, 'accept_terms_version': termsVersion});

  /// Згода з EULA/Privacy без області — область обирається на вкладці «Карта»
  /// (ADR-016 §16.4, PO 2026-12-06).
  Future<Me> acceptTerms(String termsVersion) => _patch({'accept_terms_version': termsVersion});

  /// Перший вибір або зміна області (ADR-016). Дозвіл — у `me.regionChange.allowed`;
  /// інакше сервер відповість `403 region_change_not_allowed`.
  Future<Me> changeRegion(String regionSlug) => _patch({'home_region_slug': regionSlug});

  Future<Me> updateName(String name) => _patch({'name': name});

  /// Ім'я й нік (ADR-021 §21.2.1). 409 handle_taken / handle_change_too_soon — у [ApiException].
  Future<Me> updateIdentity({required String name, required String handle}) => _patch({'name': name, 'handle': handle});

  /// Трофеї-медальйони: сервер перераховує, записує нові й віддає каталог (за що й скільки).
  Future<TrophiesOverview> trophies() async {
    final raw = await _api.get('/v1-me', query: {'trophies': '1'}) as Map<String, dynamic>;
    final uid = _userId?.call();
    if (_store != null && uid != null) {
      try {
        // «нові трофеї» — лише в цій відповіді: зі збереженої копії вітання не повторюється
        await _store.write(trophiesCacheKey, {'user_id': uid, 'trophies': {...raw}..remove('new_labels')});
      } catch (_) {
        // Кеш — лише прискорення: збій запису не заважає шафі.
      }
    }
    return TrophiesOverview.fromJson(raw);
  }

  static const trophiesCacheKey = 'me_trophies';

  /// Збережені на телефоні трофеї цього ж користувача — шафа показує їх одразу при запуску, поки йде запит
  /// (PO 2026-12-14: «дошка постійно завантажується»). `null` — немає або інший акаунт.
  Future<TrophiesOverview?> cachedTrophies() async {
    final uid = _userId?.call();
    if (_store == null || uid == null) return null;
    try {
      final data = (await _store.read(trophiesCacheKey))?.data;
      if (data is! Map || data['user_id'] != uid || data['trophies'] is! Map) return null;
      return TrophiesOverview.fromJson(Map<String, dynamic>.from(data['trophies'] as Map));
    } catch (_) {
      return null;
    }
  }

  static const certifiedCacheKey = 'me_certified_at';

  /// Сертифікат знань на стіні хатинки (PO 2026-12-14): дата з сервера зберігається на телефоні для цього ж
  /// акаунта, щоб рамка не зникала без мережі й не «блимала» при запуску. Сертифікат не відкликається.
  Future<void> saveCertifiedAt(DateTime at) async {
    final uid = _userId?.call();
    if (_store == null || uid == null) return;
    try {
      await _store.write(certifiedCacheKey, {'user_id': uid, 'at': at.toUtc().toIso8601String()});
    } catch (_) {}
  }

  Future<DateTime?> cachedCertifiedAt() async {
    final uid = _userId?.call();
    if (_store == null || uid == null) return null;
    try {
      final data = (await _store.read(certifiedCacheKey))?.data;
      if (data is! Map || data['user_id'] != uid || data['at'] is! String) return null;
      return DateTime.tryParse(data['at'] as String)?.toLocal();
    } catch (_) {
      return null;
    }
  }

  /// Чи вільний нік — підказка під полем вводу.
  /// Готові аватари за рівнями із замками (ADR-021 §21.7).
  Future<AvatarChoices> avatars() => _offline.fetch('avatars', () => _api.get('/v1-me', query: {'avatars': '1'}),
      (r) => AvatarChoices.fromJson(r as Map<String, dynamic>));

  /// Без інтернету — останній список аватарів (PO 2026-12-20).
  final OfflineCache _offline;

  /// Вибрати готовий аватар; закритий — `403 avatar_locked` із причиною.
  Future<Me> setAvatar(String id) => _patch({'avatar': {'kind': 'preset', 'id': id}});

  Future<({bool available, String? reason})> checkHandle(String handle) async {
    final data = await _api.get('/v1-me', query: {'check_handle': handle}) as Map<String, dynamic>;
    return (available: data['available'] == true, reason: data['reason'] as String?);
  }

  /// Активувати код запрошення з Play Install Referrer (B9.5). Невдалий код — не помилка:
  /// сервер відповідає 200 з `referral: { applied: false, label }`.
  Future<({Me me, bool applied, String? label})> redeemReferral(String code) async {
    final raw = await _api.patch('/v1-me', body: {'referral_code': code}) as Map<String, dynamic>;
    final referral = raw['referral'] is Map ? Map<String, dynamic>.from(raw['referral'] as Map) : const <String, dynamic>{};
    return (me: await _save(raw), applied: referral['applied'] == true, label: referral['label'] as String?);
  }

  /// Завантаження для офлайну завершено (`basemap` / `catalog_photos` / `ai_model`) — бонус «спор»
  /// раз за кожне (PO 2026-12-06). Підпис для тосту — із сервера.
  Future<({Me me, bool awarded, int amount, String? label})> reportDownload(String item) async {
    final raw = await _api.patch('/v1-me', body: {'downloaded': item}) as Map<String, dynamic>;
    final bonus = raw['download_bonus'] is Map ? Map<String, dynamic>.from(raw['download_bonus'] as Map) : const <String, dynamic>{};
    return (
      me: await _save(raw),
      awarded: bonus['awarded'] == true,
      amount: (bonus['amount'] as num?)?.toInt() ?? 0,
      label: bonus['label'] as String?,
    );
  }

  /// Нові нарахування спор, яких застосунок ще не показав (UI-032): для анімації монеток.
  Future<RewardFeedPage> rewardFeed() async =>
      RewardFeedPage.fromJson(await _api.get('/v1-me', query: {'rewards': '1'}) as Map<String, dynamic>);

  /// Анімацію показано до [upto] включно.
  Future<void> rewardsSeen(int upto) async {
    await _api.post('/v1-me/rewards/seen', body: {'upto': upto});
  }

  /// Подія, якої сервер сам не бачить (листівку надіслано) — за першу є нагорода.
  /// Подарунок від кота (ADR-021 §21.6.4): забрати сьогоднішній. Повтор того ж дня — `awarded: false`
  /// з підписом; до часу подарунка — [ApiException] `not_ready`.
  Future<({bool awarded, int amount, String label})> claimCatGift() async {
    final r = await _api.post('/v1-me/cat-gift', body: const <String, Object?>{}) as Map<String, dynamic>;
    return (
      awarded: r['awarded'] == true,
      amount: (r['amount'] as num?)?.toInt() ?? 0,
      label: r['label'] as String? ?? '',
    );
  }

  Future<void> recordMilestone(String event) async {
    await _api.post('/v1-me/milestone', body: {'event': event});
  }

  /// Видалити акаунт назавжди (вимога Google Play).
  Future<void> deleteAccount() async {
    await _api.delete('/v1-me');
    await clearCache();
  }

  Future<Me> _patch(Map<String, Object> body) async {
    final onDevice = await _deviceHasMap();
    return _save(await _api.patch('/v1-me', body: {...body, if (onDevice != null) 'map_on_device': onDevice}));
  }

  Future<Me> _save(Object? raw) async {
    final json = raw as Map<String, dynamic>;
    final me = Me.fromJson(json);
    final uid = _userId?.call();
    if (_store != null && uid != null) {
      try {
        await _store.write(cacheKey, {'user_id': uid, 'me': json});
      } catch (_) {
        // не вдалося записати — працюємо без збереженої копії
      }
    }
    return me;
  }
}
