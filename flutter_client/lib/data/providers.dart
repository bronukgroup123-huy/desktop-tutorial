import 'dart:async';

import 'dart:io' show Directory;

import 'package:flutter_client/core/app_clock.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/supabase_config.dart';
import 'api/api_client.dart';
import 'api/session_identity.dart';
import 'local/local_store.dart';
import 'local/offline_cache.dart';
import 'local/offline_result.dart';
import 'models/analysis.dart';
import 'models/avatars.dart';
import 'models/catalog.dart';
import 'models/forecast.dart';
import 'models/friends.dart';
import 'models/guardian.dart';
import 'models/me.dart';
import 'models/pick.dart';
import 'models/region.dart';
import 'models/quiz.dart';
import 'models/shop.dart';
import 'models/trophies.dart';
import 'repositories/analysis_repository.dart';
import 'repositories/auth_repository.dart';
import 'repositories/basemap_repository.dart';
import 'repositories/trails_repository.dart';
import 'repositories/forecast_repository.dart';
import 'repositories/forest_zones_repository.dart';
import 'repositories/friends_repository.dart';
import 'repositories/guardian_repository.dart';
export 'repositories/forest_zones_repository.dart' show ForestLoad;
import 'repositories/me_repository.dart';
import 'repositories/picks_repository.dart';
import 'repositories/quiz_repository.dart';
import 'repositories/shop_repository.dart';
import 'repositories/regions_repository.dart';

// ─── Інфраструктура ─────────────────────────────────────────────────────────

/// Supabase Auth. У тестах перевизначається.
final goTrueClientProvider = Provider<GoTrueClient>((ref) => Supabase.instance.client.auth);

final authRepositoryProvider = Provider<AuthRepository>((ref) => AuthRepository(ref.watch(goTrueClientProvider)));

final apiClientProvider = Provider<ApiClient>((ref) {
  final auth = ref.watch(authRepositoryProvider);
  final client = ApiClient(
    dio: Dio(BaseOptions(
      baseUrl: SupabaseConfig.functionsUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
    )),
    publishableKey: SupabaseConfig.publishableKey,
    accessToken: () => auth.accessToken,
    refreshSession: auth.refreshSession,
  );
  ref.onDispose(client.dispose);
  return client;
});

/// Сховище на телефоні (офлайн-режим). Створюється в main() і перевизначається.
final localStoreProvider = Provider<LocalStore>(
  (ref) => throw UnimplementedError('localStoreProvider must be overridden in main()'),
);

final meRepositoryProvider = Provider((ref) {
  final auth = ref.watch(authRepositoryProvider);
  final basemaps = ref.watch(basemapRepositoryProvider);
  return MeRepository(
    ref.watch(apiClientProvider),
    store: ref.watch(localStoreProvider),
    userId: () => auth.userId,
    mapOnDevice: basemaps.hasAnyOnDevice,
    offlineCache: ref.watch(offlineCacheProvider),
  );
});
final regionsRepositoryProvider = Provider(
  (ref) => RegionsRepository(ref.watch(apiClientProvider), ref.watch(localStoreProvider)),
);
final forestZonesRepositoryProvider = Provider(
  (ref) => ForestZonesRepository(
    ref.watch(apiClientProvider),
    ref.watch(localStoreProvider),
    files: Dio(BaseOptions(connectTimeout: const Duration(seconds: 15))),
  ),
);
final basemapRepositoryProvider = Provider(
  (ref) => BasemapRepository(
    ref.watch(localStoreProvider),
    files: Dio(BaseOptions(connectTimeout: const Duration(seconds: 15))),
    directory: () async => Directory('${(await getApplicationSupportDirectory()).path}/basemaps'),
  ),
);

/// Карта області на телефоні (`null` — ще не завантажена).
final localBasemapProvider = FutureProvider.family<LocalBasemap?, String>(
  (ref, slug) => ref.watch(basemapRepositoryProvider).local(slug),
);

final trailsRepositoryProvider = Provider(
  (ref) => TrailsRepository(
    ref.watch(localStoreProvider),
    files: Dio(BaseOptions(connectTimeout: const Duration(seconds: 15))),
    directory: () async => Directory('${(await getApplicationSupportDirectory()).path}/trails'),
  ),
);

/// Опис офлайн карти області на сервері — розмір для кнопки «Завантажити»; `null` — карти для
/// області ще немає (404); помилка — немає мережі.
final remoteBasemapProvider = FutureProvider.autoDispose.family<BasemapMeta?, String>((ref, slug) async {
  final files = (await ref.watch(regionGeometryProvider(slug).future)).basemap;
  if (files == null) return null;
  return ref.watch(basemapRepositoryProvider).remote(files);
});

final forecastRepositoryProvider = Provider(
  (ref) => ForecastRepository(ref.watch(apiClientProvider), ref.watch(localStoreProvider)),
);
/// Остання відповідь сервера на телефоні (окремо для кожного акаунта) — розділи працюють без інтернету
/// (PO 2026-12-20: навчання, друзі, точки від друзів, спори).
final offlineCacheProvider = Provider((ref) {
  final auth = ref.watch(authRepositoryProvider);
  final cache = OfflineCache(
    ref.watch(localStoreProvider),
    () => auth.userId,
    // Та сама межа, що й в ApiClient: новий вхід скасовує незавершені відповіді,
    // звичайне оновлення токена — ні. Токен не зберігаємо.
    session: () => sessionKey(auth.accessToken),
  );
  ref.onDispose(cache.invalidateSession);
  return cache;
});
final picksRepositoryProvider = Provider(
  (ref) => PicksRepository(
    ref.watch(apiClientProvider),
    uploads: Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 90),
      receiveTimeout: const Duration(seconds: 30),
    )),
    cache: ref.watch(offlineCacheProvider),
  ),
);
final friendsRepositoryProvider =
    Provider((ref) => FriendsRepository(ref.watch(apiClientProvider), cache: ref.watch(offlineCacheProvider)));

/// Мій код запрошення (`GET /v1-friends/invite`) — екран «Запросити друга».
final myInviteProvider = FutureProvider.autoDispose<MyInvite>((ref) {
  ref.watch(meProvider.select((m) => m.valueOrNull?.id));
  return ref.watch(friendsRepositoryProvider).invite();
});

/// Друзі, запити, заблоковані (`GET /v1-friends`). Оновлюється після кожної дії й «потягнути вниз».
/// Залежить від акаунта: вийшли / увійшли іншим — список перечитується.
final friendsProvider = FutureProvider.autoDispose<FriendsOverview>((ref) {
  ref.watch(meProvider.select((m) => m.valueOrNull?.id));
  return ref.watch(friendsRepositoryProvider).overview();
});

/// Трофеї (`GET /v1-me?trophies=1`): лише в акаунті з ніком; у гостя — `null` (ADR-001).
final trophiesProvider = FutureProvider.autoDispose<TrophiesOverview?>((ref) async {
  final me = await ref.watch(meProvider.future);
  if (me == null || me.isGuest || me.handle == null) return null;
  return ref.watch(meRepositoryProvider).trophies();
});

/// Трофеї, збережені на телефоні після останнього запиту — шафа показує їх, поки [trophiesProvider] вантажить
/// свіжі (без мережі — теж).
final cachedTrophiesProvider = FutureProvider.autoDispose<TrophiesOverview?>((ref) async {
  try {
    return await ref.watch(meRepositoryProvider).cachedTrophies();
  } catch (_) {
    return null;
  }
});

/// Вибір готового аватара (`GET v1-me?avatars=1`).
final avatarChoicesProvider = FutureProvider.autoDispose<AvatarChoices>((ref) => ref.watch(meRepositoryProvider).avatars());

final guardianRepositoryProvider = Provider((ref) => GuardianRepository(ref.watch(apiClientProvider)));

/// Наглядач (`GET /v1-guardian`): мої Наглядачі, прохання, походи друзів. Лише для акаунта —
/// у гостя `null` (ADR-001).
final guardianProvider = FutureProvider.autoDispose<GuardianOverview?>((ref) async {
  final me = await ref.watch(meProvider.future);
  if (me == null || me.isGuest || me.handle == null) return null;
  return ref.watch(guardianRepositoryProvider).overview();
});

/// Тести знань (ADR-023).
final quizRepositoryProvider =
    Provider((ref) => QuizRepository(ref.watch(apiClientProvider), cache: ref.watch(offlineCacheProvider)));
final quizOverviewProvider = FutureProvider.autoDispose<QuizOverview>((ref) => ref.watch(quizRepositoryProvider).overview());

/// Коли отримано сертифікат знань (усі модулі «Навчання» пройдено — вирішує сервер, `certified_at`); `null` — ще ні.
/// Свіжа дата з сервера зберігається на телефоні; без мережі — збережена (PO 2026-12-14). Після тесту
/// «Навчання» оновлює [quizOverviewProvider] — сертифікат з'являється на стіні одразу.
final certifiedAtProvider = FutureProvider.autoDispose<DateTime?>((ref) async {
  final repo = ref.watch(meRepositoryProvider);
  final scope = repo.captureCacheSession();
  try {
    final at = (await ref.watch(quizOverviewProvider.future)).certifiedAt;
    if (!scope.isCurrent()) return null;
    if (at != null) await repo.saveCertifiedAt(at, scope: scope);
    return scope.isCurrent() ? at : null;
  } catch (_) {
    return repo.cachedCertifiedAt(scope: scope);
  }
});

/// Збережена на телефоні дата сертифіката — поки йде запит.
final cachedCertifiedAtProvider = FutureProvider.autoDispose<DateTime?>((ref) async {
  try {
    return await ref.watch(meRepositoryProvider).cachedCertifiedAt();
  } catch (_) {
    return null;
  }
});

/// Магазин за «спори» і екран «Спори» (B9.6c).
final shopRepositoryProvider = Provider((ref) {
  final auth = ref.watch(authRepositoryProvider);
  return ShopRepository(ref.watch(apiClientProvider),
      store: ref.watch(localStoreProvider), userId: () => auth.userId, cache: ref.watch(offlineCacheProvider));
});

/// Магазин: спершу — збережений на телефоні (миттєво), потім — свіжий із сервера (PERF, PO 2026-12-11).
/// Без збереженого — звичайне очікування; збій мережі при збереженому — лишається збережений.
final shopProvider = StreamProvider.autoDispose<ShopOverview>((ref) async* {
  final repo = ref.watch(shopRepositoryProvider);
  final cached = await repo.cachedShop();
  if (cached != null) yield cached;
  try {
    yield await repo.shop();
  } catch (_) {
    if (cached == null) rethrow;
  }
});

/// Куплені фони профілю — для швидкого перемикання біля фото в шапці профілю (PO 2026-12-12).
/// Із магазину (спершу збереженого на телефоні); без мережі й без збереженого — порожньо.
final ownedProfileBgsProvider = FutureProvider.autoDispose<List<String>>((ref) async {
  try {
    final shop = await ref.watch(shopProvider.future);
    return [
      for (final s in shop.shelves)
        if (s.kind == ShopKind.profileBg)
          for (final i in s.items)
            if (i.owned) i.id,
    ];
  } catch (_) {
    return const [];
  }
});
final sporesProvider = FutureProvider.autoDispose<SporesOverview>((ref) => ref.watch(shopRepositoryProvider).spores());

final analysisRepositoryProvider = Provider(
  (ref) => AnalysisRepository(ref.watch(apiClientProvider), ref.watch(localStoreProvider)),
);

// ─── Стан ───────────────────────────────────────────────────────────────────

/// Зміни сесії Supabase (вхід, вихід, оновлення токена).
final authStateProvider = StreamProvider<AuthState>(
  (ref) => ref.watch(authRepositoryProvider).authStateChanges,
);

/// Профіль поточного користувача; `null` — немає сесії.
/// Перезавантажується при вході/виході.
final meProvider = AsyncNotifierProvider<MeNotifier, Me?>(MeNotifier.new);

class MeNotifier extends AsyncNotifier<Me?> {
  @override
  Future<Me?> build() async {
    // Гість → акаунт (linkIdentity): той самий id, але інший профіль (ім'я, нік) — перечитати.
    ref.watch(authStateProvider.select((s) => (s.valueOrNull?.session?.user.id, s.valueOrNull?.session?.user.isAnonymous)));
    if (!ref.read(authRepositoryProvider).isSignedIn) return null;
    final repo = ref.read(meRepositoryProvider);

    // Збережений профіль — одразу (застосунок відкривається і без інтернету),
    // а свіжий із сервера підміняє його у фоні, коли з'явиться зв'язок.
    final cached = await repo.cached();
    if (cached == null) return repo.fetchMe();
    var alive = true;
    ref.onDispose(() => alive = false);
    unawaited(Future(() async {
      try {
        final fresh = await repo.fetchMe();
        await future;
        if (alive) state = AsyncData(fresh);
      } catch (_) {
        // немає мережі — лишається збережений профіль
      }
    }));
    return cached;
  }

  /// Область + згода з умовами одним запитом. Помилку сервера передаємо в UI.
  Future<void> completeOnboarding(String regionSlug) async {
    final current = state.valueOrNull;
    if (current == null) throw StateError('No profile loaded');
    final updated = await ref.read(meRepositoryProvider).completeOnboarding(
          regionSlug: regionSlug,
          termsVersion: current.onboarding.termsVersion,
        );
    state = AsyncData(updated);
  }

  /// Крок онбордингу «accept_terms»: лише згода, без області.
  Future<void> acceptTerms() async {
    final current = state.valueOrNull;
    if (current == null) throw StateError('No profile loaded');
    state = AsyncData(await ref.read(meRepositoryProvider).acceptTerms(current.onboarding.termsVersion));
  }

  /// Вибір області на вкладці «Карта» (перший або зміна, ADR-016 §16.4).
  Future<void> chooseRegion(String slug) async {
    state = AsyncData(await ref.read(meRepositoryProvider).changeRegion(slug));
  }

  Future<void> chooseExtraRegion(String slug) async {
    state = AsyncData(await ref.read(meRepositoryProvider).chooseExtraRegion(slug));
  }

  /// Ім'я й нік — крок онбордингу «profile» і редагування в «Профілі».
  Future<void> updateIdentity({required String name, required String handle}) async {
    state = AsyncData(await ref.read(meRepositoryProvider).updateIdentity(name: name, handle: handle));
  }

  /// Вибрати готовий аватар (ADR-021 §21.7).
  Future<void> setAvatar(String id) async {
    state = AsyncData(await ref.read(meRepositoryProvider).setAvatar(id));
  }


  /// Свіжий профіль, який повернув сервер в іншій дії (код запрошення).
  void replace(Me me) => state = AsyncData(me);

  /// Видалити акаунт і вийти.
  Future<void> deleteAccount() async {
    await ref.read(meRepositoryProvider).deleteAccount();
    try {
      await ref.read(authRepositoryProvider).signOut();
    } catch (_) {
      // Акаунта на сервері вже немає; головне, щоб сесії не лишилося на телефоні.
      if (ref.read(authRepositoryProvider).isSignedIn) rethrow;
    }
    state = const AsyncData(null);
  }

  /// «Повторити» на заставці: з сервера, а без інтернету — збережений профіль.
  Future<void> refresh() async {
    state = const AsyncLoading<Me?>().copyWithPrevious(state);
    state = await AsyncValue.guard(() async {
      if (!ref.read(authRepositoryProvider).isSignedIn) return null;
      return ref.read(meRepositoryProvider).fetchMeOrCached();
    });
  }
}

/// Довідник областей для онбордингу.
final regionsProvider = FutureProvider<List<RegionSummary>>(
  (ref) => ref.watch(regionsRepositoryProvider).fetchRegions(),
);

/// Only the account and server-confirmed region assignments can invalidate
/// geographic resources. Sets and deserialized Me/HomeRegion use identity,
/// whereas records compare their scalar fields by value.
final _regionResourceScopeProvider = Provider((ref) => ref.watch(meProvider.select((state) {
  final me = state.valueOrNull;
  return (
    user: me?.id,
    home: me?.homeRegion?.slug,
    extra: me?.extraRegion?.slug,
    extraActive: me?.extraRegionActive == true,
  );
})));

/// Дані області, що не завантажилися (не було інтернету), повторюємо, щойно із сервера прийшов свіжий
/// профіль: зв'язок є. Завантажене профіль не перезапускає; профіль, що прийшов посеред завантаження, чекає
/// на його кінець — і повторює один раз, лише коли воно не вдалося.
class _FreshProfileRetry {
  _FreshProfileRetry(this._ref) {
    _ref.listen(meProvider, (_, next) {
      final me = next.valueOrNull;
      if (next is! AsyncData || me == null || me.fromCache) return;
      if (_incomplete) {
        _ref.invalidateSelf();
      } else {
        _arrived = true;
      }
    });
    _ref.onDispose(() => _disposed = true);
  }

  final Ref _ref;
  bool _incomplete = false, _arrived = false, _disposed = false;

  /// Завантаження скінчилось не повністю.
  void failed() {
    _incomplete = true;
    if (_arrived && !_disposed) _ref.invalidateSelf();
  }
}

/// Кордон області (маска «острова»).
final regionGeometryProvider = FutureProvider.family<RegionGeometry, String>((ref, slug) async {
  final scope = ref.watch(_regionResourceScopeProvider);
  final repo = ref.watch(regionsRepositoryProvider);
  final retry = _FreshProfileRetry(ref);
  try {
    return await repo.fetchGeometry(slug, retainSlugs: {
      if (scope.home != null) scope.home!,
      if (scope.extra != null) scope.extra!,
    });
  } catch (_) {
    retry.failed();
    rethrow;
  }
});

/// Ліси всієї Home Region — файлом області (один раз, далі з телефону), а якщо
/// файлу ще немає — плитками з сервера. Кожна подія — усі ліси, що вже є.
final regionForestsProvider = StreamProvider.family<ForestLoad, String>((ref, slug) async* {
  final scope = ref.watch(_regionResourceScopeProvider);
  // The previous scope may have left a visible value in AsyncLoading. Publish
  // an explicit empty value on loss of access rather than retain those zones.
  final extra = scope.extra == slug;
  if (scope.user == null || (slug != scope.home && !(extra && scope.extraActive))) {
    yield const ForestLoad(zones: [], done: 0, total: 0, failed: 0, offline: false);
    return;
  }
  final repo = ref.watch(forestZonesRepositoryProvider);
  final retry = _FreshProfileRetry(ref);
  final geometry = await ref.watch(regionGeometryProvider(slug).future);
  try {
    ForestLoad? last;
    await for (final load in repo.loadRegion(slug, geometry.bounds, files: geometry.forests,
        regionId: extra ? geometry.id : null, retainSlugs: {
          if (scope.home != null) scope.home!,
          if (scope.extra != null) scope.extra!,
        })) {
      last = load;
      yield load;
    }
    // Лише після завершення: завантаження, що ще триває, не обриваємо.
    if (last == null || last.offline || last.failed > 0) retry.failed();
  } catch (_) {
    retry.failed();
    rethrow;
  }
});

// ─── Прогноз ────────────────────────────────────────────────────────────────

/// Точка, обрана на карті (тап по лісу). Прогноз з'являється ТІЛЬКИ після вибору
/// точки (план v8.2 §3.1).
class ForecastPoint {
  const ForecastPoint({
    required this.lat,
    required this.lng,
    this.forestType,
    this.title,
  });

  final double lat;
  final double lng;

  /// Тип лісу полігону, по якому тапнули (сервер уточнює прогноз).
  final String? forestType;

  /// Підпис місця для заголовка (наприклад, «Сосновий ліс»).
  final String? title;

  @override
  bool operator ==(Object other) =>
      other is ForecastPoint && other.lat == lat && other.lng == lng && other.forestType == forestType;

  @override
  int get hashCode => Object.hash(lat, lng, forestType);
}

/// Остання обрана точка — її показує вкладка «Прогноз».
final selectedPointProvider = StateProvider<ForecastPoint?>((ref) => null);

/// Прогноз для точки на сьогодні; без інтернету — останній збережений.
final forecastProvider = FutureProvider.autoDispose.family<OfflineResult<Forecast>, ForecastPoint>(
  (ref, p) => ref.watch(forecastRepositoryProvider).fetchForecast(
        lat: p.lat,
        lng: p.lng,
        date: clock.now(),
        forestType: p.forestType,
      ),
);

// ─── Тук-туки ───────────────────────────────────────────────────────────────

/// Перемикач «Приватні точки» на карті (ADR-018 §18.2).
final showPrivatePicksProvider = StateProvider<bool>((ref) => false);

/// Explicit per-account UI selection; denied/expired extra region always falls back home.
final selectedMapRegionProvider = StateProvider.family<String?, String>((ref, uid) => null);
final mapRegionProvider = Provider<HomeRegion?>((ref) {
  // HomeRegion itself has identity equality. Stable scalar records prevent
  // unrelated profile updates from restarting point/card requests.
  final scope = ref.watch(meProvider.select((state) {
    final me = state.valueOrNull;
    final home = me?.homeRegion;
    final extra = me?.extraRegion;
    return (
      user: me?.id,
      home: home == null ? null : (id: home.id, slug: home.slug, name: home.name),
      extra: extra == null ? null : (id: extra.id, slug: extra.slug, name: extra.name),
      extraActive: me?.extraRegionActive == true,
    );
  }));
  final user = scope.user;
  if (user == null) return null;
  final selected = ref.watch(selectedMapRegionProvider(user));
  final region = scope.extraActive && scope.extra?.slug == selected ? scope.extra : scope.home;
  return region == null ? null : HomeRegion(id: region.id, slug: region.slug, name: region.name);
});

/// Точки на карті Home Region: публічні інших людей + власні.
/// Перезавантажується при зміні області, перемикача або після створення точки.
final picksMapProvider = FutureProvider.autoDispose<PicksMap>((ref) {
  final region = ref.watch(mapRegionProvider);
  if (region == null) return PicksMap.empty;
  final home = ref.watch(meProvider.select((me) => me.valueOrNull?.homeRegion?.id));
  final mine = ref.watch(showPrivatePicksProvider);
  return ref.watch(picksRepositoryProvider).fetchMap(mine: mine, regionId: region.id == home ? null : region.id, cacheRegionId: region.id);
});

/// Картка точки (тап по маркеру).
final pickCardProvider = FutureProvider.autoDispose.family<PickCard, String>(
  (ref, id) {
    final region = ref.watch(mapRegionProvider);
    final home = ref.watch(meProvider.select((m) => m.valueOrNull?.homeRegion?.id));
    return ref.watch(picksRepositoryProvider).fetchCard(id, regionId: region?.id == home ? null : region?.id);
  },
);

/// Точки, якими з вами поділилися друзі (B9.4) — список у Профілі.
final sharedPicksProvider = FutureProvider.autoDispose<List<SharedPick>>(
  (ref) => ref.watch(picksRepositoryProvider).fetchShared(),
);

/// Довідник видів для вибору назви — завантажується один раз за сеанс.
final pickSpeciesProvider = FutureProvider<SpeciesList>(
  (ref) => ref.watch(picksRepositoryProvider).fetchSpecies(),
);

/// Довідник грибів (вкладка «Розпізнати», «Переглянути в довіднику») — вбудований у застосунок.
final catalogProvider = FutureProvider<Catalog>((ref) => Catalog.load());

// ─── Аналіз ділянки ─────────────────────────────────────────────────────────

/// Доступні розміри ділянки, збережена ділянка і ліміт аналізів на сьогодні.
/// Ділянки аналізу користувача з останніми результатами (ADR-015 §15.4).
/// Спільні для карти (квадрати ділянок) і вкладки «Прогноз»; без мережі — копія з телефону.
final analysisOverviewProvider = FutureProvider<AnalysisOverview>((ref) {
  final userId = ref.watch(meProvider.select((m) => m.valueOrNull?.id));
  // Область обирається вже в застосунку (вкладка «Карта») — після вибору ділянки перечитуються.
  ref.watch(meProvider.select((m) => m.valueOrNull?.homeRegion?.slug));
  return ref.watch(analysisRepositoryProvider).fetchOverview(userId: userId);
});

/// Ділянка, відкрита у вкладці «Прогноз» (`null` — перша з наявних).
final selectedAreaIdProvider = StateProvider<String?>((ref) => null);

/// Запит «показати ділянку на карті»: карта наводить камеру й скидає запит.
final mapFocusAreaProvider = StateProvider<AnalysisArea?>((ref) => null);
