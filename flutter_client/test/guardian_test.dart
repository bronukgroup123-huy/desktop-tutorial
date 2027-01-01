import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter_client/core/device_permissions.dart';
import 'package:flutter_client/data/models/guardian.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/guardian_repository.dart';
import 'package:flutter_client/features/safety/guardian/guardian_card.dart';
import 'package:flutter_client/features/safety/guardian/guardian_session.dart';
import 'package:flutter_client/features/safety/guardian/guardian_start_sheet.dart';
import 'package:flutter_client/features/safety/guardian/watched_hikes.dart';
import 'package:flutter_client/features/safety/hike/hike_card.dart';
import 'package:flutter_client/features/safety/hike/hike_controller.dart';
import 'package:flutter_client/features/safety/hike/hike_device.dart';
import 'package:flutter_client/features/safety/safety_device.dart';
import 'package:flutter_client/features/safety/sos_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'data/fake_adapter.dart';
import 'profile_test.dart' show FakeMe, registered;
import 'safety_hike_test.dart' show FakeHikeDevice, walk;
import 'safety_test.dart' show FakeDevice, frames;
import 'support/memory_store.dart';
import 'support/account.dart';

/// Телефон віддає токен, коли скаже тест.
class _SlowTokenDevice extends DevicePermissions {
  final token = Completer<String?>();
  @override
  Future<String?> pushToken() => token.future;
}

const petro = '22222222-2222-4222-8222-222222222222';
const olena = '11111111-1111-4111-8111-111111111111';
const hikeId = '99999999-9999-4999-8999-999999999999';
const avatar = {'kind': 'preset', 'id': 'traveler_01'};

Map<String, dynamic> person(String id, String handle, {String? status}) => {
      'id': id,
      'handle': handle,
      'name': handle,
      'avatar': avatar,
      'status': status,
      'status_label': status == 'accepted' ? 'Наглядач' : null,
      'actions': [
        {'id': 'remove', 'label': 'Прибрати з Наглядачів', 'style': 'secondary'},
      ],
    };

Map<String, dynamic> ownerHike({bool ask = false}) => {
      'id': hikeId,
      'status': ask ? 'check' : 'active',
      'status_label': ask ? 'Питаємо «Все добре?»' : 'У поході',
      'detail_label': ask ? 'Час повернення настав. Без відповіді за 15 хв сповістимо Наглядача' : 'Повернення до 17:00',
      'ask_ok': ask,
      'expected_return': '2026-11-20T15:00:00Z',
      'guardians': [person(petro, 'Петро')],
      'actions': ask
          ? [
              {'id': 'ok', 'label': 'Так, все добре', 'style': 'primary'},
              {'id': 'extend', 'label': 'Продовжити на годину', 'style': 'secondary'},
              {'id': 'finish', 'label': 'Я вдома', 'style': 'secondary'},
            ]
          : [
              {'id': 'extend', 'label': 'Продовжити на годину', 'style': 'secondary'},
              {'id': 'finish', 'label': 'Я вдома', 'style': 'primary'},
            ],
    };

Map<String, dynamic> watched({bool alarm = true}) => {
      'hike_id': hikeId,
      'owner': person(olena, 'Олена_лісова'),
      'status': alarm ? 'sos' : 'active',
      'status_label': alarm ? 'SOS' : 'У поході',
      'detail_label': alarm ? 'Натиснуто SOS' : 'Повернення до 17:00',
      'alarm': alarm,
      'battery_label': 'Батарея 64 %',
      'last_signal_label': 'Останній сигнал 4 хв тому',
      'no_signal': false,
      'gps_issue_label': null,
      'last': {'lat': 50.41234, 'lng': 28.61234, 'accuracy': 12, 'at': '2026-11-20T09:55:00Z'},
    };

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  tearDown(() => HikeController.now = clock.now);

  test('Розбір: огляд Наглядача, мій похід із «Все добре?», картка з текстом для 112', () {
    final o = GuardianOverview.fromJson({
      'guardians': [person(petro, 'Петро', status: 'accepted'), person(olena, 'Олена', status: 'pending')],
      'invites': [],
      'watching': [],
      'hike': ownerHike(ask: true),
      'watched': [watched()],
      'limits': {'max_guardians_per_hike': 1, 'label': '1 Наглядач у поході · до 3 — у Pro'},
      'telegram': {'available': true, 'linked': false},
    });
    expect(o.acceptedGuardians.map((g) => g.handle), ['Петро']);
    expect(o.hike!.askOk, isTrue);
    expect(o.hike!.actions.first.id, 'ok');
    expect(o.watched.single.alarm, isTrue);
    expect(o.watched.single.last!.lat, 50.41234);
    expect(o.telegramAvailable, isTrue);

    final d = HikeDetail.fromJson({
      ...watched(),
      'route': [{'lat': 50.4, 'lng': 28.6, 'label': 'Машина'}],
      'track': [{'lat': 50.41, 'lng': 28.61, 'accuracy': 9, 'low_accuracy': false, 't': '2026-11-20T09:00:00Z'}],
      'rescue': {'coords_label': '50.41234, 28.61234', 'at_label': 'Останнє місце о 11:55', 'sms_text': 'Потрібна допомога…'},
      'server_time': '2026-11-20T10:00:00Z',
    });
    expect(d.route.single.label, 'Машина');
    expect(d.rescueCoords, '50.41234, 28.61234');
    final more = d.withMore(HikeDetail.fromJson({
      ...watched(),
      'track': [{'lat': 50.42, 'lng': 28.62, 'low_accuracy': true, 't': '2026-11-20T09:01:00Z'}],
    }));
    expect(more.track.length, 2);
  });

  group('SOS Наглядачу', () {
    late MemoryStore store;
    late FakeDevice device;
    late List<Map<String, dynamic>> requests;

    Future<GuardianSessionController> open(WidgetTester tester, FutureOr<FakeResponse> Function(RequestOptions) respond,
        {bool active = true}) async {
      store = MemoryStore();
      if (active) store.data[AccountStore.keyFor(GuardianSessionController.storeKey, testOwner)] = {'hike_id': hikeId, 'sos_revision': 3};
      device = FakeDevice(fix: const SafetyFix(lat: 50.45, lng: 30.52, accuracyM: 8));
      requests = [];
      final (api, _) = makeClient((r) {
        requests.add((r.data is String ? jsonDecode(r.data as String) : r.data) as Map<String, dynamic>);
        return respond(r);
      });
      await tester.pumpWidget(ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          accountOwnerProvider.overrideWith(TestOwner.new),
          guardianRepositoryProvider.overrideWithValue(GuardianRepository(api)),
          safetyDeviceProvider.overrideWithValue(device),
        ],
        child: const MaterialApp(home: SosScreen()),
      ));
      await frames(tester);
      return ProviderScope.containerOf(tester.element(find.byType(SosScreen)), listen: false).read(guardianSessionProvider.notifier);
    }

    FakeResponse accepted(String dispatch) => FakeResponse(200, {
          'data': {
            'hike': {
              ...ownerHike(),
              'status': 'sos',
              'sos_revision': 3,
              'sos_at': '2026-12-25T12:34:00Z',
              'sos_dispatch': dispatch,
              if (dispatch == 'no_guardians') 'guardians': [],
            },
          },
        });

    testWidgets('без походу доступні місцеві засоби, запитів немає', (tester) async {
      await open(tester, (_) => const FakeResponse.offline(), active: false);
      expect(requests, isEmpty);
      expect(find.textContaining('лише на телефоні'), findsOneWidget);
      expect(find.text('Повторити SOS'), findsNothing);
      expect(device.sirens, [true]);
      expect(find.text('50.45000, 30.52000'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('офлайн → ручний повтор тієї ж редакції → сервіс прийняв, отримання невідоме', (tester) async {
      final reply = Completer<FakeResponse>();
      await open(tester, (_) => requests.length == 1 ? const FakeResponse.offline() : reply.future);
      expect(find.textContaining('Немає підтвердження'), findsOneWidget);
      expect(find.textContaining('Сервер прийняв'), findsNothing);
      expect(find.text('50.45000, 30.52000'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sos-call-112')));
      expect(device.dialed, ['112']);
      expect(requests.single, {'action': 'sos', 'hike_id': hikeId, 'sos_revision': 3});
      await tester.tap(find.byKey(const ValueKey('sos-retry')));
      await frames(tester);
      expect(requests, hasLength(2));
      expect(requests.last, requests.first);
      expect(find.text('Надсилаємо SOS…'), findsOneWidget);
      expect(find.text('Повторити SOS'), findsNothing);
      reply.complete(accepted('provider_accepted'));
      await frames(tester);
      expect(find.textContaining('Сервер прийняв SOS о '), findsOneWidget);
      expect(find.textContaining('Сервіс сповіщень прийняв'), findsOneWidget);
      expect(find.textContaining('Отримання Наглядачем не підтверджено'), findsOneWidget);
      expect(find.textContaining('Наглядача сповіщено'), findsNothing);
      expect(find.text('Повторити SOS'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('тайм-аут, відмова і порожня відповідь не видаються за успіх', (tester) async {
      await open(tester, (r) {
        if (requests.length == 1) throw DioException(requestOptions: r, type: DioExceptionType.receiveTimeout);
        if (requests.length == 2) return const FakeResponse(403, {'error': 'registration_required'});
        return const FakeResponse(200, {'data': {'hike': null}});
      });
      expect(find.textContaining('Немає підтвердження'), findsOneWidget);
      await tester.tap(find.text('Повторити SOS'));
      await frames(tester);
      expect(find.textContaining('Сервер відхилив'), findsOneWidget);
      await tester.tap(find.text('Повторити SOS'));
      await frames(tester);
      expect(find.textContaining('Немає підтвердження'), findsOneWidget);
      expect(find.textContaining('Сервер прийняв'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('тривога без адресатів не показує підтвердження від Наглядача', (tester) async {
      await open(tester, (_) => accepted('no_guardians'));
      expect(find.textContaining('У поході немає Наглядачів'), findsOneWidget);
      expect(find.textContaining('Сервіс сповіщень прийняв'), findsNothing);
      expect(find.text('Повторити SOS'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('після скасування запізніла відповідь не відновлює SOS', (tester) async {
      final lateReply = Completer<FakeResponse>();
      final session = await open(tester, (_) {
        if (requests.length == 1) return lateReply.future;
        return FakeResponse(200, {
          'data': {
            'hike': {...ownerHike(), 'sos_revision': 4},
          },
        });
      });
      expect(find.text('Надсилаємо SOS…'), findsOneWidget);
      // Dio планує роботу перехоплювачів у тестовому часі.
      final cancellation = session.act('sos_cancel');
      await frames(tester);
      await cancellation;
      expect(requests.last, {'action': 'sos_cancel', 'hike_id': hikeId, 'sos_revision': 3});
      lateReply.complete(accepted('unconfirmed'));
      await frames(tester);
      final saved = store.data[AccountStore.keyFor(GuardianSessionController.storeKey, testOwner)] as Map<String, dynamic>;
      expect(saved['sos_revision'], 4);
      expect(find.textContaining('Стан походу змінився'), findsOneWidget);
      expect(find.textContaining('Сервер прийняв'), findsNothing);
      expect(find.text('Повторити SOS'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('Похід із Наглядачем', () {
    late FakeHikeDevice device;
    late List<Map<String, dynamic>> posted;
    late bool askOk;
    late bool offline;
    late bool noGuardian;
    late bool forgotten;

    Widget app(Widget home, {bool expiredPro = false}) {
      // Пристрій — у зоні тесту (інакше скасування потоку GPS завершиться поза fake-часом).
      device = FakeHikeDevice();
      posted = [];
      askOk = false;
      offline = false;
      noGuardian = false;
      forgotten = false;
      final (api, _) = makeClient((RequestOptions r) {
        if (r.method == 'POST') {
          final body = (r.data is String ? jsonDecode(r.data as String) : r.data) as Map<String, dynamic>;
          if (offline) return const FakeResponse.offline();
          posted.add(body);
          if (expiredPro && body['action'] == 'start' && (body['guardian_ids'] as List).length > 1) {
            return const FakeResponse(403, {'error': 'pro_required'});
          }
          if (body['action'] == 'finish') {
            forgotten = false;
            return const FakeResponse(200, {'data': {'hike': null, 'done_label': 'Гарного відпочинку!'}});
          }
          if (body['action'] == 'ok') {
            askOk = false;
            return FakeResponse(200, {'data': {'hike': ownerHike(), 'done_label': 'Добре! Спитаємо ще раз о 17:30'}});
          }
          return FakeResponse(200, {'data': {'hike': {...ownerHike(ask: askOk), if (noGuardian) 'guardians': []}, 'accepted': 0}});
        }
        return FakeResponse(200, {
          'data': {
            'guardians': [person(petro, 'Петро', status: 'accepted'), if (expiredPro) person(olena, 'Олена', status: 'accepted')],
            'invites': [],
            'watching': [],
            'hike': forgotten ? {...ownerHike(), 'status': 'sos'} : null,
            'watched': [],
            'limits': {'max_guardians_per_hike': expiredPro ? 3 : 1, 'label': '1 Наглядач у поході · до 3 — у Pro'},
            'telegram': {'available': false, 'linked': false},
          },
        });
      });
      return ProviderScope(
        overrides: [
          hikeDeviceProvider.overrideWithValue(device),
          safetyDeviceProvider.overrideWithValue(FakeDevice()),
          localStoreProvider.overrideWithValue(MemoryStore()),
          meProvider.overrideWith(() => FakeMe(Me.fromJson(registered()))),
          guardianRepositoryProvider.overrideWithValue(GuardianRepository(api)),
        ],
        child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: home))),
      );
    }

    testWidgets('Expired Pro: choose one Guardian before starting the hike', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      HikeController.now = () => DateTime(2026, 11, 20, 10);
      await tester.pumpWidget(app(const HikeCard(), expiredPro: true));
      await frames(tester);
      final c = ProviderScope.containerOf(tester.element(find.byType(HikeCard)));
      c.read(hikeProvider.notifier).addPoint(50.4, 28.6, label: 'Машина');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('hike-start')));
      await frames(tester);
      await tester.tap(find.byKey(const ValueKey('start-guardian-$olena')));
      await tester.tap(find.byKey(const ValueKey('start-with-guardian')));
      await frames(tester);
      expect(c.read(hikeProvider).active, isFalse);
      expect(find.byKey(const ValueKey('guardian-start-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('start-with-guardian')));
      await frames(tester);
      final starts = posted.where((b) => b['action'] == 'start').toList();
      expect(starts, hasLength(2));
      expect(starts.last['guardian_ids'], hasLength(1));
      expect(c.read(hikeProvider).active, isTrue);
      expect(c.read(guardianSessionProvider).active, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Expired Pro: cancelling the single Guardian choice leaves route, no hike', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(const HikeCard(), expiredPro: true));
      await frames(tester);
      final c = ProviderScope.containerOf(tester.element(find.byType(HikeCard)));
      c.read(hikeProvider.notifier).addPoint(50.4, 28.6, label: 'Машина');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('hike-start')));
      await frames(tester);
      await tester.tap(find.byKey(const ValueKey('start-guardian-$olena')));
      await tester.tap(find.byKey(const ValueKey('start-with-guardian')));
      await frames(tester);
      expect(find.byKey(const ValueKey('guardian-start-sheet')), findsOneWidget);
      Navigator.of(tester.element(find.byKey(const ValueKey('guardian-start-sheet')))).pop();
      await frames(tester);
      expect(c.read(hikeProvider).active, isFalse);
      expect(c.read(hikeProvider).route, hasLength(1));
      expect(c.read(guardianSessionProvider).active, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Expired Pro: local-only hike requires a separate explicit confirmation', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(const HikeCard(), expiredPro: true));
      await frames(tester);
      final c = ProviderScope.containerOf(tester.element(find.byType(HikeCard)));
      c.read(hikeProvider.notifier).addPoint(50.4, 28.6, label: 'Машина');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('hike-start')));
      await frames(tester);
      await tester.tap(find.byKey(const ValueKey('start-guardian-$olena')));
      await tester.tap(find.byKey(const ValueKey('start-with-guardian')));
      await frames(tester);
      await tester.tap(find.byKey(const ValueKey('start-without-guardian')));
      await frames(tester);
      expect(c.read(hikeProvider).active, isFalse);
      await tester.tap(find.byKey(const ValueKey('confirm-local-only-hike')));
      await frames(tester);
      expect(c.read(hikeProvider).active, isTrue);
      expect(c.read(guardianSessionProvider).active, isFalse);
      expect(posted.where((b) => b['action'] == 'start'), hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('«Почати похід» → «Йду в ліс»: час повернення й Наглядач → сесія на сервері, трек іде Наглядачу', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      HikeController.now = () => DateTime(2026, 11, 20, 10);
      await tester.pumpWidget(app(const HikeCard()));
      await frames(tester);
      final c = ProviderScope.containerOf(tester.element(find.byType(HikeCard)));
      c.read(hikeProvider.notifier).addPoint(50.4, 28.6, label: 'Машина');
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('hike-start')));
      await frames(tester);
      expect(find.byKey(const ValueKey('guardian-start-sheet')), findsOneWidget);
      expect(find.text('@Петро'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('return-1'))); // +4 год
      await tester.tap(find.byKey(const ValueKey('start-with-guardian')));
      await frames(tester);

      final start = posted.firstWhere((b) => b['action'] == 'start');
      expect(start['guardian_ids'], [petro]);
      expect(start['checklist_done'], false); // чек-лист сьогодні не пройдено
      expect((start['route'] as List).single, {'lat': 50.4, 'lng': 28.6, 'label': 'Машина'});
      expect(DateTime.parse(start['expected_return'] as String), DateTime(2026, 11, 20, 14).toUtc());
      expect(find.textContaining('Наглядач @Петро'), findsOneWidget);

      // Трек — лише нові точки, з батареєю.
      c.read(hikeProvider.notifier)
        ..debugPosition(walk(0, 0))
        ..debugPosition(walk(300, 5));
      c.read(guardianSessionProvider.notifier).sync();
      await frames(tester);
      final tracks = posted.where((b) => b['action'] == 'track').toList();
      expect((tracks.last['points'] as List).length, 2);
      expect(tracks.last['battery'], 80);
      c.read(guardianSessionProvider.notifier).sync();
      await frames(tester);
      expect((posted.where((b) => b['action'] == 'track').last['points'] as List), isEmpty);

      // Настав час повернення — «Все добре?» з кнопками із сервера.
      askOk = true;
      c.read(guardianSessionProvider.notifier).sync();
      await frames(tester);
      await tester.pump();
      expect(find.byKey(const ValueKey('hike-ask-ok')), findsOneWidget);
      expect(find.text('Все добре?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('hike-guardian-ok')));
      await frames(tester);
      expect(posted.last['action'], 'ok');
      expect(find.byKey(const ValueKey('hike-ask-ok')), findsNothing);

      // «Я вдома» — і Наглядачу (трек на сервері видаляється).
      await tester.ensureVisible(find.byKey(const ValueKey('hike-finish')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('hike-finish')));
      await frames(tester);
      expect(find.byKey(const ValueKey('hike-finish-confirm')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('hike-finish-confirm')));
      await frames(tester);
      // Зупинка запису треку завершується поза fake-часом тесту — даємо їй мить реального часу.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await frames(tester);
      expect(posted.last, {'action': 'finish', 'hike_id': hikeId, 'used_home_nav': false});
      expect(c.read(guardianSessionProvider).active, isFalse);
    });

    testWidgets('Немає зв\'язку або Наглядача — картка каже прямо; після підміни GPS точки надсилаються знову', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      var now = DateTime(2026, 11, 20, 10);
      HikeController.now = () => now;
      await tester.pumpWidget(app(const HikeCard()));
      await frames(tester);
      final c = ProviderScope.containerOf(tester.element(find.byType(HikeCard)));
      final hike = c.read(hikeProvider.notifier)..addPoint(50.45, 30.52);
      final session = c.read(guardianSessionProvider.notifier);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('hike-start')));
      await frames(tester);
      await tester.tap(find.byKey(const ValueKey('start-with-guardian')));
      await frames(tester);

      // Місце спершу підмінене (~50 км убік) і вже надіслане; далі — справжній рух.
      hike.debugPosition((lat: 50.9, lng: 30.52, t: walk(0, 0).t, acc: 8));
      unawaited(session.sync());
      await frames(tester);
      expect(c.read(guardianSessionProvider).sent, 1);
      for (var i = 1; i <= 5; i++) {
        hike.debugPosition(walk(i * 60.0, i));
      }
      expect(c.read(guardianSessionProvider).sent, c.read(hikeProvider).resyncAt);
      unawaited(session.sync());
      await frames(tester);
      expect((posted.last['points'] as List).length, 5);

      offline = true;
      unawaited(session.sync());
      await frames(tester);
      expect(c.read(guardianSessionProvider).offlineSince, isNotNull);
      now = clock.now().add(const Duration(minutes: 5));
      await tester.pump(const Duration(minutes: 1));
      await frames(tester);
      expect(find.byKey(const ValueKey('hike-guardian-offline')), findsOneWidget);

      offline = false;
      noGuardian = true;
      unawaited(session.sync());
      await frames(tester);
      await frames(tester);
      expect(find.byKey(const ValueKey('hike-guardian-offline')), findsNothing);
      expect(find.byKey(const ValueKey('hike-guardian-missing')), findsOneWidget);
      expect(find.textContaining('Наглядач @'), findsNothing);
      unawaited(hike.finish());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Старт без відповіді сервера: похід починається, Наглядача підключаємо пізніше', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(const HikeCard()));
      await frames(tester);
      final c = ProviderScope.containerOf(tester.element(find.byType(HikeCard)));
      c.read(hikeProvider.notifier).addPoint(50.45, 30.52);
      await tester.pump();
      Future<void> press() async {
        await tester.tap(find.byKey(const ValueKey('hike-start')));
        await frames(tester);
        await tester.tap(find.byKey(const ValueKey('start-with-guardian')));
        await frames(tester);
      }

      // Передумали: похід не почато і підключати нічого.
      offline = true;
      await press();
      expect(find.byKey(const ValueKey('guardian-later')), findsOneWidget);
      await tester.tap(find.text('Скасувати'));
      await frames(tester);
      expect(c.read(hikeProvider).active, isFalse);
      expect(c.read(guardianSessionProvider).pendingStart, isNull);

      await press();
      await tester.tap(find.byKey(const ValueKey('confirm-guardian-later')));
      await frames(tester);
      expect(c.read(hikeProvider).active, isTrue);
      expect(find.byKey(const ValueKey('hike-guardian-waiting')), findsOneWidget);
      final asked = c.read(guardianSessionProvider).pendingStart!['client_id'];

      offline = false;
      unawaited(c.read(guardianSessionProvider.notifier).sync());
      await frames(tester);
      expect(posted.firstWhere((b) => b['action'] == 'start')['client_id'], asked);
      expect(c.read(guardianSessionProvider).active, isTrue);
      expect(find.byKey(const ValueKey('hike-guardian-waiting')), findsNothing);
      expect(find.textContaining('Наглядач @Петро'), findsOneWidget);
      unawaited(c.read(hikeProvider.notifier).finish());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('SOS відкритий на сервері, а телефон про нього не знає: «Я вдома» закриває його', (tester) async {
      final view = app(const HikeCard());
      forgotten = true;
      await tester.pumpWidget(view);
      await frames(tester);
      expect(find.text('Ваш SOS ще активний'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('hike-forgotten-finish')));
      await frames(tester);
      expect(posted, isEmpty, reason: 'спершу підтвердження');
      offline = true;
      await tester.tap(find.byKey(const ValueKey('hike-forgotten-confirm')));
      await frames(tester);
      expect(find.byKey(const ValueKey('hike-forgotten')), findsOneWidget, reason: 'без мережі похід лишається відкритим');

      offline = false;
      await tester.tap(find.byKey(const ValueKey('hike-forgotten-finish')));
      await frames(tester);
      await tester.tap(find.byKey(const ValueKey('hike-forgotten-confirm')));
      await frames(tester);
      expect(posted.single, {'action': 'finish', 'hike_id': hikeId});
      expect(find.byKey(const ValueKey('hike-forgotten')), findsNothing);
    });

    testWidgets('«Без Наглядача» — похід лише на телефоні, на сервер нічого', (tester) async {
      await tester.pumpWidget(app(const HikeCard()));
      await frames(tester);
      final c = ProviderScope.containerOf(tester.element(find.byType(HikeCard)));
      c.read(hikeProvider.notifier).addPoint(50.4, 28.6);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('hike-start')));
      await frames(tester);
      await tester.tap(find.byKey(const ValueKey('start-without-guardian')));
      await frames(tester);
      expect(c.read(hikeProvider).active, isTrue);
      expect(posted, isEmpty);
      expect(c.read(guardianSessionProvider).active, isFalse);
    });
  });

  testWidgets('Наглядач: тривожний похід друга згори; картка — координати для 112, дзвінок і SMS', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final detail = HikeDetail.fromJson({
      ...watched(),
      'route': [{'lat': 50.4, 'lng': 28.6, 'label': 'Машина'}],
      'track': [],
      'rescue': {'coords_label': '50.41234, 28.61234', 'at_label': 'Останнє місце о 11:55', 'sms_text': 'Потрібна допомога: грибник…'},
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        meProvider.overrideWith(() => FakeMe(Me.fromJson(registered()))),
        guardianProvider.overrideWith((ref) async => GuardianOverview.fromJson({
              'guardians': [],
              'invites': [
                {...person(petro, 'Петро'), 'label': '@Петро просить вас бути Наглядачем', 'actions': [
                  {'id': 'accept_invite', 'label': 'Так, буду', 'style': 'primary'},
                  {'id': 'decline_invite', 'label': 'Ні', 'style': 'secondary'},
                ]},
              ],
              'watching': [person(olena, 'Олена_лісова')],
              'watched': [watched()],
              'limits': {'max_guardians_per_hike': 1},
              'telegram': {'available': false, 'linked': false},
            })),
        watchedHikesProvider.overrideWith((ref) => Stream.value([detail])),
      ],
      child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: GuardianCard()))),
    ));
    await frames(tester);
    expect(find.text('@Олена_лісова · SOS'), findsOneWidget);
    expect(find.byKey(const ValueKey('guardian-accept_invite')), findsOneWidget);
    expect(find.textContaining('Ви Наглядач для: @Олена_лісова'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('watched-$hikeId')));
    await frames(tester);
    expect(find.byKey(const ValueKey('watched-status')), findsOneWidget);
    expect(find.text('50.41234, 28.61234'), findsOneWidget);
    expect(find.byKey(const ValueKey('watched-call')), findsOneWidget);
    expect(find.byKey(const ValueKey('watched-sms')), findsOneWidget);
    expect(find.byKey(const ValueKey('watched-show-map')), findsOneWidget);
  });

  testWidgets('Наглядач без сповіщень: попередження в картці, перед походом і для самого Наглядача', (tester) async {
    const off = 'Тривога не дійде: у друга вимкнені сповіщення. Попросіть їх увімкнути';
    final data = GuardianOverview.fromJson({
      'guardians': [
        {...person(petro, 'Петро', status: 'accepted'), 'alerts_ready': false, 'alerts_label': off},
        {...person(olena, 'Олена', status: 'accepted'), 'alerts_ready': true, 'alerts_label': null},
      ],
      'limits': {'max_guardians_per_hike': 1},
      'my_alerts': {
        'ready': false,
        'label': 'Тривоги до вас не дійдуть: на цьому акаунті вимкнені сповіщення',
        'actions': [{'id': 'test_alert', 'label': 'Перевірити сповіщення', 'style': 'secondary'}],
      },
    });
    final asked = <Object?>[], tokens = <Object?>[];
    final (api, _) = makeClient((r) {
      asked.add((r.data as Map)['action']);
      tokens.add((r.data as Map)['token']);
      return const FakeResponse(200, {'data': {'push': true, 'telegram': false, 'done_label': 'Пробну тривогу надіслано на телефон'}});
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        meProvider.overrideWith(() => FakeMe(Me.fromJson(registered()))),
        guardianRepositoryProvider.overrideWithValue(GuardianRepository(api)),
        guardianProvider.overrideWith((ref) async => data),
        watchedHikesProvider.overrideWith((ref) => Stream.value(const [])),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(children: [
              const GuardianCard(),
              Builder(builder: (c) => TextButton(onPressed: () => showGuardianStartSheet(c, data), child: const Text('старт'))),
            ]),
          ),
        ),
      ),
    ));
    await frames(tester);
    expect(find.byKey(const ValueKey('guardian-alerts-off-$petro')), findsOneWidget);
    expect(find.byKey(const ValueKey('guardian-alerts-off-$olena')), findsNothing);
    expect(find.byKey(const ValueKey('guardian-my-alerts-off')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('guardian-test_alert')));
    await frames(tester);
    expect(asked, ['test_alert']);
    expect(tokens, [''], reason: 'сповіщень на телефоні немає — перевіряємо не інші пристрої, а саме його');

    await tester.ensureVisible(find.text('старт'));
    await tester.tap(find.text('старт'));
    await frames(tester);
    expect(find.byKey(const ValueKey('start-alerts-off-$petro')), findsOneWidget);
    CheckboxListTile row(String id) => tester.widget<CheckboxListTile>(find.byKey(ValueKey('start-guardian-$id')));
    expect(row(olena).value, isTrue, reason: 'першим пропонуємо того, до кого тривога дійде');
    expect(row(petro).value, isFalse);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('«Перевірити сповіщення» в картці: увійшов інший акаунт — від його імені нічого не надсилаємо', (tester) async {
    final data = GuardianOverview.fromJson({
      'guardians': <Object>[],
      'limits': {'max_guardians_per_hike': 1},
      'my_alerts': {'ready': false, 'label': 'Тривоги до вас не дійдуть', 'actions': [{'id': 'test_alert', 'label': 'Перевірити сповіщення', 'style': 'secondary'}]},
    });
    final asked = <Object?>[];
    final (api, _) = makeClient((r) {
      asked.add(r.data);
      return const FakeResponse(200, {'data': {'done_label': 'Пробну тривогу надіслано'}});
    });
    final device = _SlowTokenDevice();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        meProvider.overrideWith(() => FakeMe(Me.fromJson(registered()))),
        accountOwnerProvider.overrideWith(TestOwner.new),
        localStoreProvider.overrideWithValue(MemoryStore()),
        devicePermissionsProvider.overrideWithValue(device),
        guardianRepositoryProvider.overrideWithValue(GuardianRepository(api)),
        guardianProvider.overrideWith((ref) async => data),
        watchedHikesProvider.overrideWith((ref) => Stream.value(const [])),
      ],
      child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: GuardianCard()))),
    ));
    await frames(tester);
    await tester.tap(find.byKey(const ValueKey('guardian-test_alert')));
    await tester.pump();
    final c = ProviderScope.containerOf(tester.element(find.byType(GuardianCard)));
    (c.read(accountOwnerProvider.notifier) as TestOwner).become('bbbbbbbb-0000-4000-8000-000000000002');
    device.token.complete('tok-1');
    await frames(tester);
    expect(asked, isEmpty);
    expect(find.textContaining('надіслано'), findsNothing);
  });

  testWidgets('Гість: Наглядач — після входу', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [meProvider.overrideWith(() => FakeMe(Me.fromJson({...registered(), 'is_guest': true})))],
      child: const MaterialApp(home: Scaffold(body: GuardianCard())),
    ));
    await frames(tester);
    expect(find.byKey(const ValueKey('guardian-guest')), findsOneWidget);
  });
}
