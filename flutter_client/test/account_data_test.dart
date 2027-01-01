import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart' show AuthChangeEvent, AuthState, Session, User;

import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/local/legacy_owner.dart' show legacyOwnerField;
import 'package:flutter_client/data/local/local_store.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/auth_repository.dart';
import 'package:flutter_client/data/repositories/friends_repository.dart';
import 'package:flutter_client/data/repositories/guardian_repository.dart';
import 'package:flutter_client/data/repositories/me_repository.dart';
import 'package:flutter_client/features/navigation/push_sync.dart';
import 'package:flutter_client/features/profile/account_exit.dart';
import 'package:flutter_client/features/recognize/recognition_history.dart';
import 'package:flutter_client/features/recognize/recognizer.dart';
import 'package:flutter_client/features/safety/guardian/guardian_session.dart';
import 'package:flutter_client/features/safety/hike/hike_controller.dart';
import 'package:flutter_client/features/safety/hike/hike_device.dart';
import 'package:flutter_client/features/safety/hike/hike_geo.dart';
import 'package:flutter_client/features/safety/safety_guides.dart';

import 'data/fake_adapter.dart';
import 'data/models_test.dart' show meJson;
import 'safety_hike_test.dart' show FakeHikeDevice;
import 'support/memory_store.dart';

const a = 'aaaaaaaa-0000-4000-8000-000000000001';
const b = 'bbbbbbbb-0000-4000-8000-000000000002';

class _Auth implements AuthRepository {
  _Auth(this.userId);
  @override
  String? userId;
  final events = StreamController<AuthState>.broadcast();

  void become(String? id) {
    // новий рядок щоразу — як після розбору свіжого токена
    userId = id == null ? null : String.fromCharCodes(id.codeUnits);
    events.add(id == null
        ? const AuthState(AuthChangeEvent.signedOut, null)
        : AuthState(
            AuthChangeEvent.tokenRefreshed,
            Session(
              accessToken: 't',
              tokenType: 'bearer',
              user: User(id: userId!, appMetadata: const {}, userMetadata: const {}, aud: 'x', createdAt: '2026-01-01'),
            )));
  }

  @override
  Stream<AuthState> get authStateChanges => events.stream;
  @override
  Future<void> signOut() async => become(null);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<void> idle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Auth auth;
  late MemoryStore store;
  late FakeHikeDevice device;

  ProviderContainer open({GuardianRepository? guardian}) {
    final c = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(auth),
      localStoreProvider.overrideWithValue(store),
      hikeDeviceProvider.overrideWithValue(device),
      friendsRepositoryProvider.overrideWithValue(FriendsRepository(makeClient((_) => const FakeResponse(200, {'data': {}})).$1)),
      if (guardian != null) guardianRepositoryProvider.overrideWithValue(guardian),
    ]);
    addTearDown(c.dispose);
    c.listen(hikeProvider, (_, _) {});
    c.listen(guardianSessionProvider, (_, _) {});
    c.listen(rescueCardProvider, (_, _) {});
    return c;
  }

  setUp(() {
    auth = _Auth(a);
    store = MemoryStore();
    device = FakeHikeDevice();
  });

  TrackPoint at(int i) => (lat: 50.45 + i * 0.0002, lng: 30.52, t: DateTime(2026, 9, 1, 10, i), acc: 5.0);

  test('A → B → A: похід, трек і медична картка не змішуються і не губляться', () async {
    final c = open();
    await idle();
    c.read(hikeProvider.notifier).addPoint(50.45, 30.52);
    expect(await c.read(hikeProvider.notifier).start(), isTrue);
    device.positionsCtl.add(at(1));
    await idle();
    await c.read(rescueCardProvider.notifier).save(const RescueCard(name: 'Олена', allergies: 'пеніцилін'));
    expect(c.read(hikeProvider).track, hasLength(1));

    auth.become(b);
    await idle();
    expect(c.read(hikeProvider).active, isFalse);
    expect(c.read(hikeProvider).route, isEmpty);
    expect((await c.read(rescueCardProvider.future)).isEmpty, isTrue);
    expect(device.positionsCtl.hasListener, isFalse, reason: 'запис попереднього акаунта зупинено');
    await c.read(rescueCardProvider.notifier).save(const RescueCard(name: 'Петро'));

    auth.become(a);
    await idle();
    expect(c.read(hikeProvider).active, isTrue);
    expect(c.read(hikeProvider).track, hasLength(1), reason: 'точку, ще не записану за розкладом, збережено під час зміни акаунта');
    expect((await c.read(rescueCardProvider.future)).name, 'Олена');
    expect(store.data.keys.where((k) => AccountStore.keys.contains(k)), isEmpty);
  });

  test('Оновлення токена й втрата сесії посеред походу запису не зупиняють; «Вийти» — зупиняє', () async {
    final c = open();
    await idle();
    c.read(hikeProvider.notifier).addPoint(50.45, 30.52);
    await c.read(hikeProvider.notifier).start();
    auth.become(a);
    await idle();
    auth.become(null);
    await idle();
    device.positionsCtl.add(at(1));
    await idle();
    expect(c.read(hikeProvider).track, hasLength(1));
    expect(device.economyCalls, hasLength(1), reason: 'GPS не перезапускали');

    await c.read(signOutProvider)();
    await idle();
    expect(c.read(hikeProvider).active, isFalse);
    expect(device.positionsCtl.hasListener, isFalse);
  });

  test('Пізня відповідь сервера попередньому акаунту не чіпає Наглядача нового', () async {
    store.data[AccountStore.keyFor(AccountStore.guardian, a)] = {'hike_id': 'hike-a'};
    store.data[AccountStore.keyFor(AccountStore.guardian, b)] = {'hike_id': 'hike-b'};
    final reply = Completer<FakeResponse>();
    final (api, _) = makeClient((_) => reply.future);
    final c = open(guardian: GuardianRepository(api));
    await c.read(guardianSessionProvider.notifier).restored;
    expect(c.read(guardianSessionProvider).hikeId, 'hike-a');
    final sync = c.read(guardianSessionProvider.notifier).sync();
    await idle();
    auth.become(b);
    await idle();
    await c.read(guardianSessionProvider.notifier).restored;
    reply.complete(const FakeResponse(404, {'error': 'hike_not_found', 'message': 'x'}));
    await sync;
    expect(c.read(guardianSessionProvider).hikeId, 'hike-b');
    expect((store.data[AccountStore.keyFor(AccountStore.guardian, a)] as Map)['hike_id'], 'hike-a',
        reason: 'похід A дочекається свого власника');
  });

  testWidgets('Вийти під час походу — лише після попередження', (tester) async {
    store.data[AccountStore.keyFor(AccountStore.guardian, a)] = {'hike_id': 'hike-a'};
    bool? leave;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        localStoreProvider.overrideWithValue(store),
        hikeDeviceProvider.overrideWithValue(device),
      ],
      child: MaterialApp(
        home: Consumer(builder: (context, ref, _) => TextButton(onPressed: () async => leave = await confirmLeaveDuringHike(context, ref), child: const Text('вихід'))),
      ),
    ));
    await tester.tap(find.text('вихід'));
    await tester.pumpAndSettle();
    expect(find.text('Похід ще триває'), findsOneWidget);
    await tester.tap(find.text('Залишитися'));
    await tester.pumpAndSettle();
    expect(leave, isFalse);
    await tester.tap(find.text('вихід'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('leave-hike-yes')));
    await tester.pumpAndSettle();
    expect(leave, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  group('Дані з попередньої версії (без власника)', () {
    late Directory tmp;
    late LocalStore files;
    late Directory photos;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('account_data');
      addTearDown(() => tmp.delete(recursive: true));
      files = LocalStore(Directory('${tmp.path}/cache'));
      photos = Directory('${tmp.path}/recognitions');
      await photos.create();
      await File('${photos.path}/index.json').writeAsString(jsonEncode([]));
      await files.write(AccountStore.rescueCard, {'name': 'Олена'});
    });

    Future<Object?> cardOf(String id) async => (await AccountStore(files, id).read(AccountStore.rescueCard))?.data;

    test('дістаються тому, чий профіль збережено на телефоні', () async {
      await files.write('me_profile', {'user_id': a, 'me': <String, dynamic>{}});
      await adoptLegacyPrivateData(files, photos);
      expect(await cardOf(a), {'name': 'Олена'});
      expect(await cardOf(b), isNull);
      expect(await files.read(AccountStore.rescueCard), isNull);
      expect([await photos.exists(), await Directory(recognitionsDir(photos.path, a)).exists()], [false, true]);
    });

    test('профілю немає — невідомо чиї: видаляються, а не дістаються тому, хто ввійшов зараз', () async {
      await files.write('me_profile', {'user_id': b, 'me': <String, dynamic>{}});
      await adoptLegacyPrivateData(files, photos);
      expect(await cardOf(b), {'name': 'Олена'});

      await files.delete('me_profile');
      await files.write(AccountStore.rescueCard, {'name': 'Хтось'});
      await photos.create();
      await adoptLegacyPrivateData(files, photos);
      expect([await files.read(AccountStore.rescueCard), await photos.exists()], [null, false]);
    });

    test('увійшов інший акаунт, ніж був на телефоні, — чужого не бачить', () async {
      await files.write('me_profile', {'user_id': a, 'me': <String, dynamic>{}});
      await adoptLegacyPrivateData(files, photos);
      expect(await cardOf(b), isNull);
      expect(await cardOf(a), {'name': 'Олена'}, reason: 'і не втрачено: повернеться власнику');
      expect(await Directory(recognitionsDir(photos.path, b)).exists(), isFalse);
    });

    /// Запуски: під час першого щось не вдається, потім на телефоні вже профіль B.
    Future<void> brokenThenOther(_Flaky broken) async {
      await files.write('me_profile', {'user_id': a, 'me': <String, dynamic>{}});
      await files.write(AccountStore.checklist, {'x': 1});
      await adoptLegacyPrivateData(broken, photos);
      await files.write('me_profile', {'user_id': b, 'me': <String, dynamic>{}});
      await adoptLegacyPrivateData(files, photos);
      expect(await cardOf(b), isNull, reason: 'чужа картка');
      expect(await AccountStore(files, b).read(AccountStore.checklist), isNull);
      expect([for (final k in AccountStore.keys) if (await files.has(k)) k], isEmpty);
      expect(await files.readBytes(legacyOwnerKey), isNull, reason: 'рішення прибрано, коли все перенесено');
    }

    test('перенесення зірвалось, а далі ввійшов інший — дістається першому', () async {
      await brokenThenOther(_Flaky(files.dir, failMove: {AccountStore.rescueCard}));
      expect(await cardOf(a), {'name': 'Олена'});
    });

    test('переносити не вдалося зовсім: ні запису, ні файлів — решта дістається першому', () async {
      await brokenThenOther(_Flaky(files.dir, failMove: {...AccountStore.keys}));
      expect(await cardOf(a), {'name': 'Олена'});
      expect((await AccountStore(files, a).read(AccountStore.checklist))?.data, {'x': 1});
    });

    /// Профіль, який записує сам застосунок, коли входить [id].
    Future<void> signIn(String id, [LocalStore? store]) => MeRepository(
          makeClient((_) => FakeResponse(200, {'data': meJson(region: {'id': 10, 'slug': 'kyivska', 'name': 'kyivska'})})).$1,
          store: store ?? files,
          userId: () => id,
        ).fetchMe();

    test('не вдалося нічого: ні рішення, ні перенесення, ні видалення — новий вхід власника не змінює', () async {
      final broken = _Flaky(files.dir, full: true, failMove: {...AccountStore.keys}, failDelete: true);
      await files.write('me_profile', {'user_id': a, 'me': <String, dynamic>{}});
      await adoptLegacyPrivateData(broken, photos);
      expect([await files.has(AccountStore.rescueCard), await files.readBytes(legacyOwnerKey)], [true, null]);
      // A заходить ще раз, потім B, потім знову збій, потім B — уже профілем нової версії
      await signIn(a);
      await signIn(b);
      await adoptLegacyPrivateData(broken, photos);
      await signIn(b);
      await adoptLegacyPrivateData(files, photos);
      expect([await cardOf(a), await cardOf(b)], [{'name': 'Олена'}, null]);
      expect(await files.has(AccountStore.rescueCard), isFalse);
    });

    test('сховище не читалось під час запуску — нічого не втрачено й не віддано, хоч увійшов інший', () async {
      await files.write('me_profile', {'user_id': a, 'me': <String, dynamic>{}});
      for (final broken in [_Flaky(files.dir, failHas: true), _Flaky(files.dir, failRead: true)]) {
        await adoptLegacyPrivateData(broken, photos);
        expect(await files.has(AccountStore.rescueCard), isTrue);
      }
      await signIn(b);
      await adoptLegacyPrivateData(files, photos);
      expect([await cardOf(a), await cardOf(b)], [{'name': 'Олена'}, null]);
    });

    test('власника не прочитати — профіль не переписуємо: відповідь ще знадобиться', () async {
      await files.write('me_profile', {'user_id': a, 'me': <String, dynamic>{}});
      await signIn(b, _Flaky(files.dir, failRead: true));
      expect(((await files.read('me_profile'))!.data as Map)['user_id'], a);
    });

    test('нічого не вдалося, власник натиснув «Вийти» — його дані чекають на нього, а не зникають', () async {
      final broken = _Flaky(files.dir, full: true, failMove: {...AccountStore.keys}, failDelete: true);
      await files.write('me_profile', {'user_id': a, 'me': <String, dynamic>{}});
      await adoptLegacyPrivateData(broken, photos);
      final c = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(_Auth(a)),
        localStoreProvider.overrideWithValue(files),
        hikeDeviceProvider.overrideWithValue(FakeHikeDevice()),
        apiClientProvider.overrideWithValue(makeClient((_) => const FakeResponse(200, {'data': {}})).$1),
      ]);
      addTearDown(c.dispose);
      await c.read(signOutProvider)();
      await signIn(b);
      await adoptLegacyPrivateData(files, photos);
      expect([await cardOf(a), await cardOf(b)], [{'name': 'Олена'}, null]);
    });

    MeRepository account(String id) => MeRepository(makeClient((_) => const FakeResponse(200, {'data': {}})).$1, store: files, userId: () => id);

    test('інший акаунт видалено — дані першого не зникають, а профіль видаленого стерто', () async {
      await files.write('me_profile', {'user_id': a, 'me': <String, dynamic>{}});
      await adoptLegacyPrivateData(_Flaky(files.dir, full: true, failMove: {...AccountStore.keys}, failDelete: true), photos);
      await signIn(b);
      await account(b).deleteAccount();
      expect((await files.read('me_profile'))?.data, {legacyOwnerField: a});
      expect(await account(a).cached(), isNull);
      await adoptLegacyPrivateData(files, photos);
      expect([await cardOf(a), await cardOf(b)], [{'name': 'Олена'}, null]);
    });

    test('видалено акаунт самого власника — його дані попередньої версії теж зникають', () async {
      for (final decided in [false, true]) {
        await files.write(AccountStore.rescueCard, {'name': 'Олена'});
        await files.write('me_profile', {'user_id': a, 'me': <String, dynamic>{}});
        if (decided) await files.writeBytes(legacyOwnerKey, utf8.encode(a));
        await account(a).deleteAccount();
        expect(await files.read('me_profile'), isNull);
        await adoptLegacyPrivateData(files, photos);
        expect([await cardOf(a), await files.has(AccountStore.rescueCard), await files.readBytes(legacyOwnerKey)], [null, false, null]);
      }
    });

    test('профіль стерто, увійшов інший — дані невідомо чиї, йому не дістаються', () async {
      await files.delete('me_profile');
      await signIn(b);
      await adoptLegacyPrivateData(files, photos);
      expect([await cardOf(b), await files.has(AccountStore.rescueCard)], [null, false]);
    });

    test('диск переповнено, рішення не записалось — дані однаково переходять до власника', () async {
      await brokenThenOther(_Flaky(files.dir, full: true));
      expect(await cardOf(a), {'name': 'Олена'});
    });

    test('чиї — невідомо, а видалити не вдалося: наступному, хто ввійшов, не дістаються', () async {
      await adoptLegacyPrivateData(_Flaky(files.dir, failDelete: true), photos);
      await files.write('me_profile', {'user_id': b, 'me': <String, dynamic>{}});
      await adoptLegacyPrivateData(files, photos);
      expect([await cardOf(b), await files.has(AccountStore.rescueCard)], [null, false]);
    });

    test('пошкоджене рішення — власник невідомий, а не той, хто ввійшов зараз', () async {
      await files.writeBytes(legacyOwnerKey, [0xff, 0x00, 0x41]);
      await files.write('me_profile', {'user_id': b, 'me': <String, dynamic>{}});
      await adoptLegacyPrivateData(files, photos);
      expect([await cardOf(b), await files.has(AccountStore.rescueCard)], [null, false]);
    });

    test('розпізнавання завершилось після видалення акаунта — історія не повертається', () async {
      final before = RecognitionHistory.directory;
      RecognitionHistory.directory = () async => photos;
      addTearDown(() => RecognitionHistory.directory = before);
      const gone = 'cccccccc-0000-4000-8000-000000000009';
      const history = RecognitionHistory(gone);
      const r = Recognition(notMushroom: true, candidates: []);
      final shot = Uint8List.fromList(img.encodeJpg(img.Image(width: 8, height: 8)));
      final late = history.add(r, shot);
      await history.wipe();
      expect(await late, isNull);
      expect(await history.add(r, shot), isNull);
      expect(await Directory(recognitionsDir(photos.path, gone)).exists(), isFalse);
      expect(await const RecognitionHistory(a).add(r, shot), isNotNull);
    });

    test('видалення акаунта стирає лише його дані', () async {
      for (final id in [a, b]) {
        for (final key in AccountStore.keys) {
          await AccountStore(files, id).write(key, {'x': 1});
        }
      }
      await AccountStore(files, a).wipe();
      for (final key in AccountStore.keys) {
        expect(await AccountStore(files, a).read(key), isNull);
        expect(await AccountStore(files, b).read(key), isNotNull);
      }
    });

    test('запис, що вже в дорозі, не повертає стерте', () async {
      final mine = AccountStore(files, a);
      final late = mine.write(AccountStore.hike, {'x': 1});
      final wiped = mine.wipe();
      await Future.wait([late, wiped, mine.write(AccountStore.hike, {'x': 2})]);
      expect(await mine.read(AccountStore.hike), isNull);
    });

    test('історія розпізнавань: без акаунта — порожньо й нічого не пишеться', () async {
      final before = RecognitionHistory.directory;
      RecognitionHistory.directory = () async => photos;
      addTearDown(() => RecognitionHistory.directory = before);
      expect(await const RecognitionHistory(null).load(), isEmpty);
      await const RecognitionHistory(null).clear();
      expect(await photos.exists(), isTrue);
    });
  });
}

/// Телефон, на якому частина дій із файлами не вдається.
class _Flaky extends LocalStore {
  _Flaky(super.dir, {this.failMove = const {}, this.failDelete = false, this.full = false, this.failHas = false, this.failRead = false});

  final Set<String> failMove;
  final bool failDelete;
  final bool full;
  final bool failHas;
  final bool failRead;

  @override
  Future<bool> has(String key) => failHas ? throw const FileSystemException('io') : super.has(key);

  @override
  Future<StoredEntry?> read(String key) => failRead ? throw const FileSystemException('io') : super.read(key);

  @override
  Future<void> move(String from, String to) =>
      failMove.contains(from) ? throw const FileSystemException('io') : super.move(from, to);

  @override
  Future<void> delete(String key) => failDelete ? throw const FileSystemException('io') : super.delete(key);

  @override
  Future<void> writeBytes(String key, List<int> bytes) =>
      full ? throw const FileSystemException('disk full') : super.writeBytes(key, bytes);
}
