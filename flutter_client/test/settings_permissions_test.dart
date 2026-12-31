// PO 2026-12-19: «Сповіщення й дозволи» і «Вигляд» у налаштуваннях; перший запит дозволів після входу.
import 'package:flutter/material.dart';
import 'package:flutter_client/core/device_permissions.dart';
import 'package:flutter_client/core/push.dart';
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/friends_repository.dart';
import 'package:flutter_client/data/repositories/guardian_repository.dart';
import 'package:flutter_client/features/navigation/permissions_intro.dart';
import 'package:flutter_client/features/profile/app_prefs.dart';
import 'package:flutter_client/features/profile/settings_permissions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'data/fake_adapter.dart';
import 'profile_test.dart' show FakeMe, registered;
import 'support/account.dart';
import 'support/memory_store.dart';

/// Телефон для тестів: що дозволено й що викликали.
class FakeDevice extends DevicePermissions {
  FakeDevice({this.push = Access.granted, this.location = Access.granted, this.grantPush = true, this.grantLocation = true, this.token = 'tok-1'});
  final String? token;
  Access push;
  Access location;
  final bool grantPush;
  final bool grantLocation;
  final calls = <String>[];

  @override
  Future<Access> pushAccess() async => push;
  @override
  Future<Access> requestPush() async {
    calls.add('requestPush');
    return push = grantPush ? Access.granted : Access.blocked;
  }

  @override
  Future<String?> pushToken() async => token;
  @override
  Future<void> deletePushToken() async => calls.add('deleteToken');
  @override
  Future<Access> locationAccess() async => location;
  @override
  Future<Access> requestLocation() async {
    calls.add('requestLocation');
    return location = grantLocation ? Access.granted : Access.ask;
  }

  @override
  Future<void> openAppSettings() async => calls.add('openSettings');
  @override
  String get platform => 'android';
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => PushService.availableForTest = true);
  tearDown(() => PushService.availableForTest = false);

  late List<String> puts;
  late List<String> sent; // усе, що змінює сервер, по порядку
  late MemoryStore store;

  Widget app(Widget home, FakeDevice device, {bool guest = false, FakeResponse? guardian, FakeResponse? register}) {
    puts = [];
    sent = [];
    store = MemoryStore();
    final (api, _) = makeClient((r) {
      if (r.method != 'GET') sent.add('${r.method} ${r.path} ${r.data}');
      if (r.method == 'PUT') puts.add('${r.path} ${r.data}');
      if (r.path.contains('/v1-guardian')) return guardian ?? const FakeResponse(200, {'data': {'done_label': 'Пробну тривогу надіслано на телефон'}});
      if (r.path.contains('/v1-friends/push') && register != null) return register;
      return const FakeResponse(200, {'data': {'ok': true}});
    });
    return ProviderScope(
      overrides: [
        devicePermissionsProvider.overrideWithValue(device),
        localStoreProvider.overrideWithValue(store),
        accountOwnerProvider.overrideWith(TestOwner.new),
        friendsRepositoryProvider.overrideWithValue(FriendsRepository(api)),
        guardianRepositoryProvider.overrideWithValue(GuardianRepository(api)),
        meProvider.overrideWith(() => FakeMe(Me.fromJson({...registered(), 'is_guest': guest}))),
      ],
      child: MaterialApp(home: Scaffold(body: home)),
    );
  }

  testWidgets('Сповіщення: вимкнути (з попередженням про SOS) — токен стерто; увімкнути — дозвіл і токен на сервер', (tester) async {
    final device = FakeDevice();
    await tester.pumpWidget(app(const PermissionRows(registered: true, divider: Divider()), device));
    await tester.pumpAndSettle();
    PaperSwitch sw() => tester.widget<PaperSwitch>(find.byKey(const ValueKey('settings-push-switch')));
    expect(sw().value, isTrue);
    expect(find.text('Запити в друзі, тривоги Наглядача, хвилі на ділянках'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings-push-switch')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('push-off-confirm')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('push-off-confirm')), matching: find.textContaining('SOS')), findsOneWidget, reason: 'чесно попереджаємо про тривоги Наглядача');
    await tester.tap(find.byKey(const ValueKey('push-off-yes')));
    await tester.pumpAndSettle();
    expect(device.calls, ['deleteToken']);
    expect(sw().value, isFalse);
    expect(find.text('Вимкнено на цьому телефоні'), findsOneWidget);
    expect(store.data[kPushOnKey], false, reason: 'запам\'ятали — «Друзі» не реєструватимуть токен знову');

    await tester.tap(find.byKey(const ValueKey('settings-push-switch')));
    await tester.pumpAndSettle();
    expect(device.calls, ['deleteToken', 'requestPush']);
    expect(sw().value, isTrue);
    expect(store.data[kPushOnKey], true);
    expect(puts.single, contains('/v1-friends/push'));
    expect(puts.single, contains('tok-1'));
  });

  testWidgets('Сповіщення вимкнули без зв\'язку — телефон пам\'ятає, що сервер ще треба попередити', (tester) async {
    await tester.pumpWidget(app(const PermissionRows(registered: true, divider: Divider()), FakeDevice(), register: const FakeResponse.offline()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-push-switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('push-off-yes')));
    await tester.pumpAndSettle();
    expect(store.data[kPushReleaseKey], {'token': 'tok-1', 'owner': testOwner});
  });

  testWidgets('Сповіщення заборонені в телефоні — підказка й дотик відкриває налаштування телефону', (tester) async {
    final device = FakeDevice(push: Access.blocked);
    await tester.pumpWidget(app(const PermissionRows(registered: true, divider: Divider()), device));
    await tester.pumpAndSettle();
    expect(tester.widget<PaperSwitch>(find.byKey(const ValueKey('settings-push-switch'))).value, isFalse);
    expect(find.textContaining('Заборонено в налаштуваннях телефону'), findsNWidgets(1));
    await tester.tap(find.byKey(const ValueKey('settings-push')));
    await tester.pumpAndSettle();
    expect(device.calls, ['openSettings']);
  });

  testWidgets('Гість: без сповіщень; місцезнаходження — дозволити тут, змінити дозволене — в телефоні', (tester) async {
    final device = FakeDevice(location: Access.ask);
    await tester.pumpWidget(app(const PermissionRows(registered: false, divider: Divider()), device, guest: true));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-push')), findsNothing);
    expect(find.text('Дозволити'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-location')));
    await tester.pumpAndSettle();
    expect(device.calls, ['requestLocation']);
    expect(find.text('Дозволено'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-location')));
    await tester.pumpAndSettle();
    expect(device.calls, ['requestLocation', 'openSettings'], reason: 'вимкнути можна лише в налаштуваннях телефону');
  });

  testWidgets('Без Firebase у збірці — рядка сповіщень немає', (tester) async {
    PushService.availableForTest = false;
    await tester.pumpWidget(app(const PermissionRows(registered: true, divider: Divider()), FakeDevice()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-push')), findsNothing);
    expect(find.byKey(const ValueKey('settings-location')), findsOneWidget);
  });

  group('«Перевірити сповіщення»', () {
    const key = ValueKey('settings-push-test');
    Future<void> open(WidgetTester tester, FakeDevice device, {bool registered = true, FakeResponse? guardian, FakeResponse? register}) async {
      await tester.pumpWidget(app(PermissionRows(registered: registered, divider: const Divider()), device,
          guest: !registered, guardian: guardian, register: register));
      await tester.pumpAndSettle();
    }

    Future<void> tapTest(WidgetTester tester) async {
      await tester.tap(find.byKey(key));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('спершу реєструє цей телефон, далі шле пробну тривогу; показує відповідь сервера', (tester) async {
      await open(tester, FakeDevice());
      await tapTest(tester);
      expect(sent, hasLength(2));
      expect(sent.first, allOf(contains('PUT'), contains('/v1-friends/push'), contains('tok-1')));
      expect(sent.last, allOf(contains('POST'), contains('/v1-guardian'), contains('test_alert'), contains('tok-1')), reason: 'перевіряємо саме цей телефон');
      expect(find.text('Пробну тривогу надіслано на телефон'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('телефон не зареєструвався — тривогу не шлемо й успіху не показуємо', (tester) async {
      await open(tester, FakeDevice(), register: const FakeResponse(500, {'error': 'db_error', 'message': 'Помилка бази даних'}));
      await tapTest(tester);
      expect(sent.where((s) => s.contains('test_alert')), isEmpty);
      expect(find.textContaining('надіслано'), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('під час перевірки увійшов інший акаунт — тривогу не шлемо, чужого результату немає', (tester) async {
      await open(tester, FakeDevice());
      final c = ProviderScope.containerOf(tester.element(find.byKey(key)));
      await tester.tap(find.byKey(key));
      (c.read(accountOwnerProvider.notifier) as TestOwner).become('bbbbbbbb-0000-4000-8000-000000000002');
      await tester.pumpAndSettle();
      expect(sent.where((s) => s.contains('test_alert')), isEmpty);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('немає токена — пояснення, на сервер нічого', (tester) async {
      await open(tester, FakeDevice(token: null));
      await tapTest(tester);
      expect(sent, isEmpty);
      expect(find.textContaining('сервіси Google Play'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('сервер не зміг надіслати — його пояснення', (tester) async {
      await open(tester, FakeDevice(), guardian: const FakeResponse(409, {'error': 'alerts_unreachable', 'message': 'Пробну тривогу не вдалося надіслати'}));
      await tapTest(tester);
      expect(find.text('Пробну тривогу не вдалося надіслати'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));
      expect(tester.widget<PaperSwitch>(find.byKey(const ValueKey('settings-push-switch'))).onChanged, isNotNull);
    });

    testWidgets('гість або сповіщення не дозволені — рядка немає', (tester) async {
      await open(tester, FakeDevice(), registered: false);
      expect(find.byKey(key), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await open(tester, FakeDevice(push: Access.blocked));
      expect(find.byKey(key), findsNothing);
    });
  });

  testWidgets('«Менше анімації»: увімкнули — увесь застосунок без анімації, стан екранів не скидається', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [localStoreProvider.overrideWithValue(MemoryStore())],
      child: MaterialApp(
        builder: (context, child) => ReduceMotionScope(child: child!),
        home: const Scaffold(body: Column(children: [ReduceMotionTile(), _MotionProbe()])),
      ),
    ));
    await tester.pumpAndSettle();
    final probe = tester.state<_MotionProbeState>(find.byType(_MotionProbe));
    expect(find.text('рух'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-reduce-motion-switch')));
    await tester.pumpAndSettle();
    expect(find.text('спокій'), findsOneWidget);
    expect(tester.state<_MotionProbeState>(find.byType(_MotionProbe)), same(probe), reason: 'дерево те саме — нічого не скинулось');
  });

  testWidgets('Анімацію вимкнено в телефоні — перемикач увімкнений і не змінюється', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(ProviderScope(
      overrides: [localStoreProvider.overrideWithValue(MemoryStore())],
      child: const MaterialApp(home: Scaffold(body: ReduceMotionTile())),
    ));
    await tester.pumpAndSettle();
    final sw = tester.widget<PaperSwitch>(find.byKey(const ValueKey('settings-reduce-motion-switch')));
    expect([sw.value, sw.onChanged], [true, null]);
  });

  group('Перший запит дозволів після входу', () {
    Future<void> run(WidgetTester tester, FakeDevice device, {bool guest = false}) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(Consumer(builder: (context, ref, _) => TextButton(onPressed: () => maybeAskPermissions(context, ref), child: const Text('go'))), device, guest: guest));
      await tester.pumpAndSettle();
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
    }

    testWidgets('пояснення → «Дозволити» → системні вікна; удруге не питаємо', (tester) async {
      final device = FakeDevice(push: Access.ask, location: Access.ask);
      await run(tester, device);
      expect(find.byKey(const ValueKey('permissions-intro')), findsOneWidget);
      expect(find.text('Сповіщення'), findsOneWidget);
      expect(find.text('Місцезнаходження'), findsOneWidget);
      expect(find.textContaining('Профіль → Налаштування'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('permissions-allow')));
      await tester.pumpAndSettle();
      expect(device.calls, ['requestPush', 'requestLocation']);
      expect(store.data[kPermissionsAskedKey], true);
      expect(puts.single, contains('/v1-friends/push'));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('permissions-intro')), findsNothing);
    });

    testWidgets('«Пізніше» — системних вікон немає, але більше не набридаємо', (tester) async {
      final device = FakeDevice(push: Access.ask, location: Access.ask);
      await run(tester, device);
      await tester.tap(find.byKey(const ValueKey('permissions-later')));
      await tester.pumpAndSettle();
      expect(device.calls, isEmpty);
      expect(store.data[kPermissionsAskedKey], true);
    });

    testWidgets('гість — лише місцезнаходження; усе вже вирішено — панелі немає', (tester) async {
      final device = FakeDevice(push: Access.ask, location: Access.ask);
      await run(tester, device, guest: true);
      expect(find.text('Сповіщення'), findsNothing);
      expect(find.text('Місцезнаходження'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('permissions-later')));
      await tester.pumpAndSettle();

      await run(tester, FakeDevice(push: Access.granted, location: Access.blocked));
      expect(find.byKey(const ValueKey('permissions-intro')), findsNothing);
      expect(store.data.containsKey(kPermissionsAskedKey), isFalse, reason: 'спитати немає чого — і нічого не запам\'ятовуємо');
    });
  });
}

/// Показує, чи вимкнена анімація для віджетів нижче.
class _MotionProbe extends StatefulWidget {
  const _MotionProbe();

  @override
  State<_MotionProbe> createState() => _MotionProbeState();
}

class _MotionProbeState extends State<_MotionProbe> {
  @override
  Widget build(BuildContext context) => Text(MediaQuery.disableAnimationsOf(context) ? 'спокій' : 'рух');
}
