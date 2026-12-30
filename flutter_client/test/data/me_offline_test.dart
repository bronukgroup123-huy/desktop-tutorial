import 'dart:async';
import 'dart:io';

import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/local/local_store.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/auth_repository.dart';
import 'package:flutter_client/data/repositories/me_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_adapter.dart';
import 'models_test.dart' show meJson;

class FakeAuth implements AuthRepository {
  FakeAuth(this.userId);

  @override
  final String? userId;

  @override
  bool get isSignedIn => userId != null;

  @override
  String? get accessToken => userId == null ? null : 'token';

  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _me(String slug) => meJson(region: {'id': 10, 'slug': slug, 'name': slug});

void main() {
  late Directory dir;
  late LocalStore store;
  var online = true;
  var slug = 'kyivska';

  setUp(() {
    dir = Directory.systemTemp.createTempSync('mr_me_');
    store = LocalStore(dir);
    online = true;
    slug = 'kyivska';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  FakeResponse server(_) => online ? FakeResponse(200, {'data': _me(slug)}) : const FakeResponse.offline();

  MeRepository repo(String? uid) => MeRepository(makeClient(server).$1, store: store, userId: () => uid);

  group('MeRepository: профіль на телефоні', () {
    test('відповідь сервера зберігається і є без інтернету', () async {
      expect((await repo('u1').fetchMe()).homeRegion!.slug, 'kyivska');
      online = false;
      expect((await repo('u1').cached())!.homeRegion!.slug, 'kyivska');
      expect((await repo('u1').fetchMeOrCached()).homeRegion!.slug, 'kyivska');
    });

    test('cached Pro profile is never a fresh profile badge confirmation', () async {
      var active = true;
      final (api, _) = makeClient((_) => online
          ? FakeResponse(200, {'data': {..._me(slug), 'is_guest':false, 'is_pro':active, 'features':['badge_premium']}})
          : const FakeResponse.offline());
      final r = MeRepository(api, store: store, userId: () => 'u1');
      expect((await r.fetchMe()).showProBadge, isTrue);
      online = false;
      expect((await r.fetchMeOrCached()).showProBadge, isFalse);
      expect((await r.cached())!.showProBadge, isFalse);
      online = true;
      active = false;
      expect((await r.fetchMe()).showProBadge, isFalse);
      expect((await r.cached())!.showProBadge, isFalse);
    });

    test('профіль іншого користувача не віддається', () async {
      await repo('u1').fetchMe();
      expect(await repo('u2').cached(), isNull);
      online = false;
      await expectLater(repo('u2').fetchMeOrCached(), throwsA(anything));
    });

    test('зміна профілю (PATCH) теж оновлює збережену копію', () async {
      await repo('u1').fetchMe();
      slug = 'lvivska';
      await repo('u1').changeRegion('lvivska');
      expect((await repo('u1').cached())!.homeRegion!.slug, 'lvivska');
    });
  });

  group('Profile cache session boundary', () {
    test('a completed older profile request cannot replace the current profile', () async {
      var uid = 'test-a';
      final started = Completer<void>();
      final answer = Completer<FakeResponse>();
      final (api, _) = makeClient((_) {
        if (uid == 'test-a') {
          started.complete();
          return answer.future;
        }
        return FakeResponse(200, {'data': _me('lvivska')});
      });
      final repo = MeRepository(api, store: store, userId: () => uid);
      final pending = repo.fetchMe();
      final assertion = expectLater(pending,
          throwsA(isA<ApiException>().having((e) => e.code, 'code', 'session_changed')));
      await started.future;
      uid = 'test-b';
      expect((await repo.fetchMe()).homeRegion?.slug, 'lvivska');
      answer.complete(FakeResponse(200, {'data': _me('kyivska')}));
      await assertion;
      expect((await repo.cached())?.homeRegion?.slug, 'lvivska');
    });

    test('a certificate is saved only for its originating session', () async {
      var uid = 'test-a';
      final (api, _) = makeClient((_) => const FakeResponse.offline());
      final repo = MeRepository(api, store: store, userId: () => uid);
      final original = repo.captureCacheSession();
      uid = 'test-b';
      await repo.saveCertifiedAt(DateTime.utc(2026, 12, 14), scope: original);
      expect(await store.read(MeRepository.certifiedCacheKey), isNull);
    });
  });

  group('meProvider: вхід без інтернету', () {
    ProviderContainer container(String uid) => ProviderContainer(overrides: [
          authRepositoryProvider.overrideWithValue(FakeAuth(uid)),
          meRepositoryProvider.overrideWithValue(repo(uid)),
        ]);

    test('офлайн — застосунок відкривається зі збереженим профілем', () async {
      await repo('u1').fetchMe();
      online = false;
      final c = container('u1');
      addTearDown(c.dispose);
      final me = await c.read(meProvider.future);
      expect(me!.homeRegion!.slug, 'kyivska');
    });

    test('онлайн — збережений одразу, свіжий із сервера підміняє його у фоні', () async {
      await repo('u1').fetchMe();
      slug = 'lvivska';
      final c = container('u1');
      addTearDown(c.dispose);
      // Чекаємо саме події «прийшов свіжий профіль» (не фіксований час — на повільному CI фон довший).
      final fresh = Completer<void>();
      final sub = c.listen(meProvider, (_, next) {
        if (next.valueOrNull?.homeRegion?.slug == 'lvivska' && !fresh.isCompleted) fresh.complete();
      });
      addTearDown(sub.close);
      expect((await c.read(meProvider.future))!.homeRegion!.slug, 'kyivska');
      await fresh.future.timeout(const Duration(seconds: 10));
      expect(c.read(meProvider).value!.homeRegion!.slug, 'lvivska');
    });

    test('перший запуск без інтернету і без збереженого профілю — помилка й «Повторити»', () async {
      online = false;
      final c = container('u1');
      addTearDown(c.dispose);
      await expectLater(c.read(meProvider.future), throwsA(anything));
    });
  });

  group('MeRepository: трофеї на телефоні (PO 2026-12-14: шафа не «завантажується» при кожному запуску)', () {
    Map<String, dynamic> trophies({List<String> fresh = const []}) => {
          'trophies': [
            {'id': 'first_find', 'title': 'Перша знахідка', 'earned': true, 'group': 'finds'},
          ],
          'earned_count': 1,
          'total': 24,
          'new_labels': fresh,
        };
    MeRepository trophyRepo(String? uid) => MeRepository(
        makeClient((_) => online ? FakeResponse(200, {'data': trophies(fresh: ['Перша знахідка'])}) : const FakeResponse.offline()).$1,
        store: store,
        userId: () => uid);

    test('свіжі трофеї зберігаються; збережена копія — без «нових» (вітання не повторюється)', () async {
      expect(await trophyRepo('u1').cachedTrophies(), isNull);
      final fresh = await trophyRepo('u1').trophies();
      expect(fresh.newLabels, ['Перша знахідка']);
      online = false;
      final cached = await trophyRepo('u1').cachedTrophies();
      expect(cached!.earnedCount, 1);
      expect(cached.trophies.single.id, 'first_find');
      expect(cached.newLabels, isEmpty);
    });

    test('чужий акаунт збережених трофеїв не бачить; вихід — забуває', () async {
      await trophyRepo('u1').trophies();
      expect(await trophyRepo('u2').cachedTrophies(), isNull);
      await trophyRepo('u1').clearCache();
      expect(await trophyRepo('u1').cachedTrophies(), isNull);
    });
  });

  group('сертифікат знань (PO 2026-12-14)', () {
    test('дата зберігається для свого акаунта; чужий не бачить; вихід — забуває', () async {
      final at = DateTime.utc(2026, 12, 14, 10, 30);
      await repo('u1').saveCertifiedAt(at);
      expect((await repo('u1').cachedCertifiedAt())!.toUtc(), at);
      expect(await repo('u2').cachedCertifiedAt(), isNull);
      await repo('u1').clearCache();
      expect(await repo('u1').cachedCertifiedAt(), isNull);
    });
  });
}
