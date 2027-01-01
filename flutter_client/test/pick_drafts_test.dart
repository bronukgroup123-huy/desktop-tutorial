// Знахідка без інтернету (ADR-002): фото, місце й час лишаються на телефоні й надсилаються пізніше без дубля.
import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/models/pick.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/picks_repository.dart';
import 'package:flutter_client/features/picks/new_pick_screen.dart';
import 'package:flutter_client/features/picks/pick_drafts.dart';
import 'package:flutter_client/features/picks/species_picker.dart' show SpeciesChoice;
import 'package:flutter_client/features/picks/pick_photo_check.dart';
import 'package:flutter_client/features/recognize/recognizer.dart' show PhotoSubject, recognizerProvider;

import 'data/fake_adapter.dart';
import 'profile_test.dart' show FakeMe, registered;
import 'support/account.dart';

const other = 'bbbbbbbb-0000-4000-8000-000000000002';
const species = PickSpecies(id: 'boletus_edulis', nameLabel: 'Білий гриб', latinLabel: null);

class _Repo extends PicksRepository {
  _Repo() : super(makeClient((_) => const FakeResponse(200, {'data': {}})).$1, uploads: Dio());
  bool online = false;
  final sent = <NewPick>[];

  /// Сервер відповів відмовою.
  ApiException? refusal;

  /// Точка вже є: відповідь на першу спробу не дійшла.
  DateTime? savedAt;

  /// Сервер порівняв файли.
  bool? photoMatches;

  @override
  Future<CreatedPick> createPick(NewPick pick, PickPhoto photo) async {
    sent.add(pick);
    if (refusal != null) throw refusal!;
    if (!online) throw const ApiException(code: ApiException.networkError);
    return CreatedPick.fromJson({'id': '11111111-1111-4111-8111-111111111111', 'visibility': 'private', 'status_label': 'Лише ви', 'marker_color': '#9e9e9e', 'captured_at': ?savedAt?.toUtc().toIso8601String(), 'photo_matches': ?photoMatches});
  }
}

/// Кожен крок файлового вводу-виводу потребує окремого «справжнього» проміжку — чекаємо на результат, а не на час.
Future<void> settle(WidgetTester tester, [bool Function()? done]) async {
  final clock = Stopwatch()..start();
  bool more(int i) => done == null ? i < 40 : !done() && clock.elapsed < const Duration(seconds: 20);
  for (var i = 0; more(i); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
    await tester.pump(const Duration(milliseconds: 25));
  }
}

bool present(Finder f) => f.evaluate().isNotEmpty;

void main() {
  test('повтор: чи те саме фото — за порівнянням файлів, а без нього — за часом зйомки', () {
    final at = DateTime.utc(2026, 11, 26, 10);
    bool other({DateTime? saved, bool? matches}) => CreatedPick.fromJson({
          'id': 'x', 'visibility': 'private', 'status_label': '', 'marker_color': '#9e9e9e',
          'captured_at': ?saved?.toIso8601String(), 'photo_matches': ?matches,
        }).hasOtherPhoto(at);
    expect([other(saved: at, matches: false), other(saved: at.add(const Duration(minutes: 1)), matches: true)], [true, false]);
    // сервер порівнює, але цього разу не зміг — не вдаємо, що фото те саме
    expect(CreatedPick.fromJson({'id': 'x', 'visibility': 'private', 'status_label': '', 'marker_color': '#9e9e9e',
        'captured_at': at.toIso8601String(), 'photo_matches': null}).hasOtherPhoto(at), isTrue);
    expect([other(saved: at), other(saved: at.add(const Duration(minutes: 1))), other()], [false, true, false]);
  });

  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  late Directory tmp;
  late Future<Directory?> Function() before;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('drafts');
    before = PickDraftStore.directory;
    PickDraftStore.directory = () async => Directory('${tmp.path}/pick_drafts');
  });
  tearDown(() {
    PickDraftStore.directory = before;
    tmp.deleteSync(recursive: true);
  });

  XFile photo(String name, [int fill = 0]) {
    final f = File('${tmp.path}/$name')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(2048, fill), 0xFF, 0xD9]);
    return XFile(f.path);
  }

  PickDraft draft(String id, {XFile? file, DateTime? at, String description = ''}) => PickDraft(
        clientId: id,
        photo: file ?? photo('$id.jpg'),
        point: const LatLng(50.4501, 30.5234),
        capturedAt: at ?? DateTime(2026, 11, 26, 10),
        visibility: PickVisibility.public,
        species: const SpeciesChoice.known(species),
        description: description,
        locationMocked: false,
      );

  group('Сховище', () {
    test('переживає перезапуск і зникнення файлу камери; чужий акаунт не бачить', () async {
      final camera = photo('camera.jpg', 7);
      expect(await PickDraftStore(testOwner).put(draft('d1', file: camera, description: 'під березою')), isTrue);
      File(camera.path).deleteSync();

      final d = (await PickDraftStore(testOwner).load()).single;
      expect([d.clientId, d.point.latitude, d.capturedAt, d.visibility, d.species!.species!.id, d.description, d.locationMocked],
          ['d1', 50.4501, DateTime(2026, 11, 26, 10), PickVisibility.public, 'boletus_edulis', 'під березою', false]);
      expect((await d.photo.readAsBytes())[10], 7);
      expect(await PickDraftStore(other).load(), isEmpty);
      expect(await PickDraftStore(null).put(draft('d2')), isFalse);
    });

    test('перезняли — фото, місце й час лише нові; пошкоджений запис не заважає іншим', () async {
      final s = PickDraftStore(testOwner);
      await s.put(draft('d1'));
      await s.put(draft('d1', file: photo('second.jpg', 9), at: DateTime(2026, 11, 26, 11)));
      final dir = Directory('${tmp.path}/pick_drafts.$testOwner');
      expect(dir.listSync(), hasLength(2)); // одне фото + запис
      File('${dir.path}/bad.json').writeAsStringSync('{');
      final d = (await s.load()).single;
      expect([d.capturedAt.hour, (await d.photo.readAsBytes())[10]], [11, 9]);
    });

    test('оригінал приватної точки переживає перезапуск, не видимий іншому акаунту і видаляється', () async {
      const pickId = '11111111-1111-4111-8111-111111111111';
      final store = PickDraftStore(testOwner);
      final camera = photo('private-original.jpg', 9);
      expect(await store.put(draft('d1', file: camera)), isTrue);
      File(camera.path).deleteSync();
      expect(await store.completePrivate('d1', pickId, camera), isTrue);
      expect(await store.load(), isEmpty);
      final reopened = PickDraftStore(testOwner);
      final original = await reopened.original(pickId);
      expect(original, isNotNull);
      expect((await original!.readAsBytes())[10], 9);
      expect(await PickDraftStore(other).original(pickId), isNull);
      expect(await PickDraftStore(null).original(pickId), isNull);
      expect(await reopened.original('../not-a-pick'), isNull);
      await reopened.deleteOriginal(pickId);
      expect(await reopened.original(pickId), isNull);
      await reopened.wipe();
      expect(await reopened.completePrivate('d2', pickId, photo('late.jpg')), isFalse);
    });

    test('оригінал точки, видаленої з іншого телефона, прибирається; решта, чернетки й чужий акаунт — ні', () async {
      const gone = '11111111-1111-4111-8111-111111111111', kept = '22222222-2222-4222-8222-222222222222';
      final store = PickDraftStore(testOwner);
      for (final id in [gone, kept]) {
        expect(await store.completePrivate('c-$id', id, photo('$id.jpg')), isTrue);
      }
      await store.put(draft('d1'));
      final foreign = PickDraftStore(other);
      expect(await foreign.completePrivate('c-x', gone, photo('x.jpg')), isTrue);

      Future<List<Object?>> clean(FutureOr<FakeResponse> Function(RequestOptions) respond) async {
        final (api, adapter) = makeClient(respond);
        final c = ProviderContainer(overrides: [
          pickDraftStoreProvider.overrideWithValue(store),
          picksRepositoryProvider.overrideWithValue(PicksRepository(api, uploads: Dio())),
        ]);
        await c.read(originalsCleanupProvider.future);
        c.dispose();
        return [for (final r in adapter.requests) r.data];
      }

      // помилка сервера чи незрозуміла відповідь — нічого не чіпаємо
      await clean((_) => const FakeResponse(500, {'error': 'db_error'}));
      await clean((_) => const FakeResponse(200, {'data': {}}));
      expect(await store.originalIds(), unorderedEquals([gone, kept]));

      final asked = await clean((_) => const FakeResponse(200, {'data': {'deleted': [gone, 'не питали']}}));
      expect((asked.single as Map)['ids'], unorderedEquals([gone, kept]));
      expect(await store.originalIds(), [kept]);
      expect(await store.load(), hasLength(1));
      expect(await foreign.original(gone), isNotNull);

      await store.deleteOriginal(kept);
      expect(await clean((_) => const FakeResponse(500, {})), isEmpty); // нічого питати — без запиту
    });

    test('невдала копія оригіналу не видаляє чернетку', () async {
      final s = PickDraftStore(testOwner);
      final camera = photo('lost.jpg');
      await s.put(draft('d1', file: camera));
      expect(await s.completePrivate('d1', '../invalid-pick-id', camera), isFalse);
      expect(await s.load(), hasLength(1));
    });

    test('надіслане чи видалене не повертає пізній запис; видалення акаунта стирає все', () async {
      final s = PickDraftStore(testOwner);
      await s.put(draft('d1'));
      await Future.wait([s.remove('d1'), s.put(draft('d1'))]);
      expect(await s.load(), isEmpty);
      await s.put(draft('d2'));
      await Future.wait([s.wipe(), s.put(draft('d3'))]);
      expect(Directory('${tmp.path}/pick_drafts.$testOwner').existsSync(), isFalse);
    });
  });

  group('Форма', () {
    late _Repo repo;
    late PickFix? nextFix;

    Future<void> open(WidgetTester tester, Widget Function() form) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const SizedBox()); // «перезапуск» застосунку
      await tester.pumpWidget(ProviderScope(
        overrides: [
          accountOwnerProvider.overrideWith(TestOwner.new),
          meProvider.overrideWith(() => FakeMe(Me.fromJson(registered()))),
          recognizerProvider.overrideWith((ref) async => null),
          pickPhotoCheckerProvider.overrideWithValue((_, _) async => const PickPhotoCheck(subject: PhotoSubject.mushroom, aiCheck: {'subject': 'mushroom'})),
          picksRepositoryProvider.overrideWithValue(repo),
          pickPhotoTakerProvider.overrideWithValue(() async => photo('retake.jpg', 5)),
          pickFixProvider.overrideWithValue(() async => nextFix ?? (throw const PickLocationException('Не вдалося визначити місцезнаходження'))),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(builder: (c) => TextButton(onPressed: () => Navigator.of(c).push(MaterialPageRoute<bool>(builder: (_) => form())), child: const Text('go'))),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await settle(tester);
    }

    NewPickScreen fresh() => NewPickScreen(
          photo: photo('camera.jpg'),
          point: const LatLng(50.4501, 30.5234),
          capturedAt: DateTime(2026, 11, 26, 10),
          locationMocked: false,
          replyTo: (pickId: 'p1', species: species), // вид уже вибрано
        );

    /// Чернетки на диску, щойно [ready]. Форма пише сама, у своїй черзі: скільки це триває, залежить від машини.
    Future<List<PickDraft>> saved(WidgetTester tester, bool Function(List<PickDraft>) ready) async {
      late List<PickDraft> drafts;
      final clock = Stopwatch()..start();
      do {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 10));
        drafts = (await tester.runAsync(() => PickDraftStore(testOwner).load()))!;
      } while (!ready(drafts) && clock.elapsed < const Duration(seconds: 20));
      return drafts;
    }

    bool one(List<PickDraft> drafts) => drafts.length == 1;
    bool none(List<PickDraft> drafts) => drafts.isEmpty;

    Future<void> send(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Підтвердити знахідкою'));
      await tester.tap(find.text('Підтвердити знахідкою'));
      await settle(tester, () => !present(find.byType(NewPickScreen)));
    }

    setUp(() {
      repo = _Repo();
      nextFix = (point: const LatLng(50.46, 30.53), mocked: false);
    });

    testWidgets('без інтернету → перезапуск → надіслано з тим самим id, чернетки немає', (tester) async {
      await open(tester, fresh);
      expect(await saved(tester, one), hasLength(1), reason: 'записано ще до «Зберегти» — на випадок, якщо система закриє застосунок');
      await send(tester);
      expect(find.textContaining('Знахідка на телефоні'), findsOneWidget);
      expect(find.byType(NewPickScreen), findsNothing);
      final d = (await saved(tester, one)).single;

      repo.online = true;
      await open(tester, () => NewPickScreen.draft(d));
      await send(tester);
      expect(repo.sent, hasLength(2));
      expect(repo.sent[1].clientId, repo.sent[0].clientId);
      expect([repo.sent[1].point, repo.sent[1].capturedAt, repo.sent[1].replyTo, repo.sent[1].speciesId],
          [repo.sent[0].point, repo.sent[0].capturedAt, 'p1', 'boletus_edulis']);
      expect(await saved(tester, none), isEmpty);
      expect(await tester.runAsync(() => PickDraftStore(testOwner).original('11111111-1111-4111-8111-111111111111')), isNotNull);
    });

    testWidgets('сервер просить повторити (503) — форма відкрита, чернетка й id ті самі, повтор надсилає', (tester) async {
      await open(tester, fresh);
      await saved(tester, one);
      repo.refusal = const ApiException(code: 'try_again', statusCode: 503, serverMessage: 'Не вдалося опублікувати точку. Спробуйте ще раз.');
      await tester.ensureVisible(find.text('Підтвердити знахідкою'));
      await tester.tap(find.text('Підтвердити знахідкою'));
      await settle(tester, () => present(find.textContaining('Спробуйте ще раз')));
      expect(find.text('Не вдалося опублікувати точку. Спробуйте ще раз.'), findsOneWidget);
      expect(find.byType(NewPickScreen), findsOneWidget);
      expect(await saved(tester, one), hasLength(1));

      await settle(tester, () => !present(find.textContaining('Спробуйте ще раз'))); // повідомлення закривало кнопку
      repo
        ..refusal = null
        ..online = true;
      await send(tester);
      expect(repo.sent.map((p) => p.clientId).toSet(), hasLength(1));
      expect(repo.sent, hasLength(2));
      expect(await saved(tester, none), isEmpty);
    });

    testWidgets('відповідь загубилась, далі перезняли — нове фото не стає оригіналом старої точки', (tester) async {
      await open(tester, fresh);
      final first = DateTime(2026, 11, 26, 10);
      repo
        ..online = true
        ..savedAt = first;
      await tester.tap(find.byKey(const ValueKey('pick-retake')));
      await settle(tester);
      await send(tester);
      final d = (await saved(tester, (all) => one(all) && all.single.clientId != repo.sent.single.clientId)).single;
      expect(d.capturedAt, isNot(first));
      expect((await tester.runAsync(d.photo.readAsBytes))![10], 5, reason: 'саме нове фото');
      expect(d.replyToId, isNull, reason: 'підтвердження вже за першою точкою');
      expect(await tester.runAsync(() => PickDraftStore(testOwner).original('11111111-1111-4111-8111-111111111111')), isNull);
      expect(find.textContaining('з попереднім фото'), findsOneWidget);
    });

    testWidgets('повтор із тим самим фото — оригінал лишається за точкою', (tester) async {
      await open(tester, fresh);
      repo
        ..online = true
        ..savedAt = DateTime(2026, 11, 26, 10);
      await send(tester);
      expect(await saved(tester, none), isEmpty);
      expect(await tester.runAsync(() => PickDraftStore(testOwner).original('11111111-1111-4111-8111-111111111111')), isNotNull);
    });

    testWidgets('«Назад»: зберегти або видалити', (tester) async {
      await open(tester, fresh);
      await tester.pageBack();
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('draft-keep')));
      await settle(tester, () => !present(find.byType(NewPickScreen)));
      expect(find.byType(NewPickScreen), findsNothing);
      final d = (await saved(tester, one)).single;

      await open(tester, () => NewPickScreen.draft(d));
      await tester.pageBack();
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('draft-discard')));
      await settle(tester, () => !present(find.byType(NewPickScreen)));
      expect(await saved(tester, none), isEmpty);
    });

    testWidgets('«Перезняти» — нове місце разом із фото; місця немає — лишається попереднє фото', (tester) async {
      await open(tester, fresh);
      await tester.tap(find.byKey(const ValueKey('pick-retake')));
      await settle(tester);
      const taken = LatLng(50.46, 30.53);
      var d = (await saved(tester, (all) => one(all) && all.single.point == taken)).single;
      expect(d.point, taken);
      expect(d.capturedAt, isNot(DateTime(2026, 11, 26, 10)));

      nextFix = null;
      final at = d.capturedAt;
      await tester.tap(find.byKey(const ValueKey('pick-retake')));
      await settle(tester);
      expect(find.textContaining('Лишили попереднє фото'), findsOneWidget);
      d = (await saved(tester, one)).single;
      expect([d.point, d.capturedAt], [taken, at]);
    });
  });

  testWidgets('Список «Не надіслано»: відкрити або видалити після підтвердження', (tester) async {
    await tester.runAsync(() => PickDraftStore(testOwner).put(draft('d1')));
    PickDraft? chosen;
    await tester.pumpWidget(ProviderScope(
      overrides: [accountOwnerProvider.overrideWith(TestOwner.new)],
      child: MaterialApp(home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () async => chosen = await showPickDrafts(c), child: const Text('go'))))),
    ));
    await tester.tap(find.text('go'));
    await settle(tester, () => present(find.text('Білий гриб')));
    expect(find.text('Білий гриб'), findsOneWidget);
    await tester.tap(find.text('Білий гриб'));
    await settle(tester);
    expect(chosen!.clientId, 'd1');

    await tester.tap(find.text('go'));
    await settle(tester);
    await tester.tap(find.byTooltip('Видалити'));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('draft-delete-yes')));
    await settle(tester, () => present(find.text('Усе надіслано.')));
    expect(find.text('Усе надіслано.'), findsOneWidget);
  });
}
