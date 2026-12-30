import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_client/data/api/api_client.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/api/session_identity.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_adapter.dart';

// Synthetic SDK-shaped claims; the test adapter never authenticates a token.
String _fixtureToken(String session, int version, {bool guest = false}) {
  final claims = base64Url.encode(utf8.encode(jsonEncode({
    'iss': 'https://fixture.invalid/auth/v1',
    'sub': 'fixture-user',
    'session_id': session,
    'is_anonymous': guest,
    'version': version,
  })));
  return 'fixture-header.$claims.fixture-signature';
}

class _ResponseFixture {
  _ResponseFixture(this.token) {
    adapter = FakeAdapter((_) {
      started.complete();
      return answer.future;
    });
    final dio = Dio(BaseOptions(baseUrl: 'https://fixture.invalid'))..httpClientAdapter = adapter;
    api = ApiClient(dio: dio, publishableKey: 'fixture-key', accessToken: () => token);
  }

  String? token;
  final started = Completer<void>();
  final answer = Completer<FakeResponse>();
  late final FakeAdapter adapter;
  late final ApiClient api;
}

void main() {
  test('додає apikey і Bearer, розгортає { data }', () async {
    final (api, adapter) = makeClient((_) => const FakeResponse(200, {'data': {'ok': true}}));
    final data = await api.get('/v1-me');
    expect(data, {'ok': true});
    final h = adapter.requests.single.headers;
    expect(h['apikey'], 'pk-test');
    expect(h['Authorization'], 'Bearer jwt-123');
  });

  test('без сесії — без Authorization', () async {
    final (api, adapter) = makeClient((_) => const FakeResponse(200, {'data': []}), token: null);
    await api.get('/regions');
    expect(adapter.requests.single.headers.containsKey('Authorization'), isFalse);
  });

  test('waiting request is cancelled if its session changed', () async {
    final gate = Completer<void>();
    final paused = Completer<void>();
    var token = 'synthetic-session-one';
    final adapter = FakeAdapter((_) => const FakeResponse(200, {'data': {'ok': true}}));
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))..httpClientAdapter = adapter;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) async {
      if (!paused.isCompleted) {
        paused.complete();
        await gate.future;
      }
      handler.next(options);
    }));
    final api = ApiClient(dio: dio, publishableKey: 'pk-test', accessToken: () => token);
    final pending = api.post('/fixture', body: {'ok': true});
    final outcome = expectLater(
      pending,
      throwsA(isA<ApiException>().having((e) => e.code, 'code', ApiException.sessionChanged)),
    );
    await paused.future;
    token = 'synthetic-session-two';
    gate.complete();
    await outcome;
    expect(adapter.requests, isEmpty);

    expect(await api.post('/fixture', body: {'ok': true}), {'ok': true});
    expect(adapter.requests.single.headers['Authorization'], 'Bearer synthetic-session-two');
  });

  test('unsigned requests never inherit a default Authorization header', () async {
    final adapter = FakeAdapter((_) => const FakeResponse(200, {'data': []}));
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test', headers: {
      'authorization': 'Bearer ignored-test-header',
    }))..httpClientAdapter = adapter;
    final api = ApiClient(dio: dio, publishableKey: 'pk-test', accessToken: () => null);
    await api.get('/fixture');
    expect(adapter.requests.single.headers.keys.map((key) => key.toLowerCase()), isNot(contains('authorization')));
  });

  test('conditional reads preserve the ETag and initial authorization', () async {
    final (api, adapter) = makeClient((_) => const FakeResponse(304, null, headers: {'etag': 'stored-v1'}));
    final result = await api.getConditional('/fixture', etag: 'stored-v1');
    expect(result.notModified, isTrue);
    expect(result.etag, 'stored-v1');
    expect(adapter.requests.single.headers['If-None-Match'], 'stored-v1');
    expect(adapter.requests.single.headers['Authorization'], 'Bearer jwt-123');
  });

  test('discard a conditional response after sign-out', () async {
    final f = _ResponseFixture(_fixtureToken('session-one', 1));
    addTearDown(f.api.dispose);
    final result = f.api.getConditional('/fixture', etag: 'v1');
    final check = expectLater(result,
        throwsA(isA<ApiException>().having((e) => e.code, 'code', ApiException.sessionChanged)));
    await f.started.future;
    f.token = null;
    f.answer.complete(const FakeResponse(304, null, headers: {'etag': 'v1'}));
    await check;
  });

  test('keep the response when the same session only refreshes its token', () async {
    final f = _ResponseFixture(_fixtureToken('session-one', 1));
    addTearDown(f.api.dispose);
    final result = f.api.get('/fixture');
    await f.started.future;
    f.token = _fixtureToken('session-one', 2);
    f.answer.complete(const FakeResponse(200, {'data': 'current session'}));
    expect(await result, 'current session');
  });

  test('a new login for the same user does not receive the previous response', () async {
    final f = _ResponseFixture(_fixtureToken('session-one', 1));
    addTearDown(f.api.dispose);
    final result = f.api.get('/fixture');
    final check = expectLater(result,
        throwsA(isA<ApiException>().having((e) => e.code, 'code', ApiException.sessionChanged)));
    await f.started.future;
    f.token = _fixtureToken('session-two', 2);
    f.answer.complete(const FakeResponse(200, {'data': 'previous session'}));
    await check;
  });

  test('sent mutation does not publish a reward event into the new session', () async {
    final f = _ResponseFixture(_fixtureToken('session-one', 1, guest: true));
    addTearDown(f.api.dispose);
    final events = <String>[];
    final sub = f.api.mutations.listen(events.add);
    addTearDown(sub.cancel);
    final result = f.api.post('/fixture', body: {'test': true});
    final check = expectLater(result,
        throwsA(isA<ApiException>().having((e) => e.code, 'code', ApiException.sessionChangedAfterDispatch)));
    await f.started.future;
    f.token = _fixtureToken('session-one', 2);
    f.answer.complete(const FakeResponse(200, {'data': 'previous session result'}));
    await check;
    expect(f.adapter.requests, hasLength(1));
    await Future<void>.delayed(Duration.zero);
    expect(events, isEmpty);
  });

  test('pro_required route carries an originating session guard', () async {
    final f = _ResponseFixture(_fixtureToken('session-one', 1));
    final event=f.api.proRequired.first;
    final result=f.api.get('/v1-analysis');
    final assertion=expectLater(result,throwsA(isA<ApiException>().having((e)=>e.code,'code','pro_required')));
    await f.started.future;
    f.answer.complete(const FakeResponse(403,{'error':'pro_required','message':'Pro'}));
    await assertion;
    final (reason,guard)=await event;
    expect(reason,'Pro');guard();
    f.token=_fixtureToken('session-two',2);
    expect(guard,throwsA(isA<ApiException>().having((e)=>e.code,'code',ApiException.sessionChanged)));
  });

  group('401: токен прострочено', () {
    late List<RequestOptions> seen;
    late int refreshes;
    late String token;

    // Сервер приймає лише оновлений токен (version 2).
    ApiClient client({String Function()? next}) {
      seen = [];
      refreshes = 0;
      token = _fixtureToken('session-one', 1);
      final dio = Dio(BaseOptions(baseUrl: 'https://fixture.invalid'))
        ..httpClientAdapter = FakeAdapter((r) {
          seen.add(r);
          return r.headers['Authorization'] == 'Bearer ${_fixtureToken('session-one', 2)}'
              ? const FakeResponse(200, {'data': 'ok'})
              : const FakeResponse(401, {'error': 'unauthorized', 'message': 'expired'});
        });
      return ApiClient(
        dio: dio,
        publishableKey: 'fixture-key',
        accessToken: () => token,
        refreshSession: () async {
          refreshes++;
          await Future<void>.delayed(Duration.zero);
          token = next?.call() ?? _fixtureToken('session-one', 2);
        },
      );
    }

    test('одне оновлення на кілька запитів, кожен повторено один раз', () async {
      final api = client();
      expect(await Future.wait([api.post('/a', body: {'n': 1}), api.get('/b')]), ['ok', 'ok']);
      expect(refreshes, 1);
      expect(seen.length, 4);
    });

    test('оновити не вдалося — одна помилка, без циклу', () async {
      final api = client(next: () => _fixtureToken('session-one', 1));
      await expectLater(api.get('/a'), throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401)));
      expect([refreshes, seen.length], [1, 1]);
    });

    test('новий токен теж відхилено — повтор лише один', () async {
      final api = client(next: () => _fixtureToken('session-one', 3));
      await expectLater(api.get('/a'), throwsA(isA<ApiException>()));
      expect([refreshes, seen.length], [1, 2]);
    });

    test('увійшов інший акаунт — запит не повторюється від його імені', () async {
      final api = client(next: () => _fixtureToken('session-two', 2));
      await expectLater(api.post('/a'), throwsA(isA<ApiException>()));
      expect(seen.length, 1);
    });
  });

  test('кеш і API мають одну межу сесії: оновлення токена її не змінює', () {
    expect(sessionKey(_fixtureToken('one', 1)), sessionKey(_fixtureToken('one', 2)));
    expect(sessionKey(_fixtureToken('one', 1)), isNot(sessionKey(_fixtureToken('two', 1))));
    expect(sessionKey('opaque'), 'opaque');
    expect(sessionKey(null), isNull);
  });

  test('a transport failure after a session change is not an ordinary retryable network error', () async {
    final f = _ResponseFixture('opaque-session-one');
    addTearDown(f.api.dispose);
    final result = f.api.delete('/fixture');
    final check = expectLater(result,
        throwsA(isA<ApiException>().having((e) => e.code, 'code', ApiException.sessionChangedAfterDispatch)));
    await f.started.future;
    f.token = 'opaque-session-two';
    f.answer.complete(const FakeResponse.offline());
    await check;
    expect(f.adapter.requests, hasLength(1));
  });

  test('помилка сервера → ApiException з кодом і текстом із сервера', () async {
    final (api, _) = makeClient((_) => const FakeResponse(
          403,
          {'error': 'outside_home_region', 'message': 'Точка поза вашою областю.'},
        ));
    await expectLater(
      api.post('/v1-forecast', body: {}),
      throwsA(isA<ApiException>()
          .having((e) => e.code, 'code', 'outside_home_region')
          .having((e) => e.statusCode, 'status', 403)
          .having((e) => e.userMessage, 'userMessage', 'Точка поза вашою областю.')),
    );
  });

  test('429 → retryAfter із заголовка', () async {
    final (api, _) = makeClient((_) => const FakeResponse(
          429,
          {'error': 'rate_limited', 'message': 'Забагато запитів'},
          headers: {'retry-after': '60'},
        ));
    await expectLater(
      api.get('/v1-forest-zones'),
      throwsA(isA<ApiException>().having((e) => e.retryAfter, 'retryAfter', 60).having((e) => e.isRateLimited, 'rl', true)),
    );
  });

  test('немає мережі → network_error з людським текстом', () async {
    final (api, _) = makeClient((_) => const FakeResponse.offline());
    await expectLater(
      api.get('/v1-me'),
      throwsA(isA<ApiException>()
          .having((e) => e.isNetworkError, 'network', true)
          .having((e) => e.userMessage, 'msg', contains('інтернет'))),
    );
  });

  test('2xx без конверта { data } → invalid_response', () async {
    final (api, _) = makeClient((_) => const FakeResponse(200, {'foo': 1}));
    await expectLater(api.get('/v1-me'), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'invalid_response')));
  });

  test('помилка без JSON-коду → http_<status>', () async {
    final (api, _) = makeClient((_) => const FakeResponse(502, 'Bad gateway'));
    await expectLater(api.get('/v1-me'), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'http_502')));
  });
}
