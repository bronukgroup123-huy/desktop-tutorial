// Фото знахідки: публічно — лише після перевірки ШІ на телефоні; скарга — тільки на фото (ADR-018 §18.4).
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/models/pick.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/picks_repository.dart';
import 'package:flutter_client/features/picks/new_pick_screen.dart';
import 'package:flutter_client/features/picks/pick_card_sheet.dart';
import 'package:flutter_client/features/picks/pick_forest.dart';
import 'package:flutter_client/features/picks/pick_photo_check.dart';
import 'package:flutter_client/features/picks/species_picker.dart' show SpeciesChoice;
import 'package:flutter_client/features/picks/pick_drafts.dart';
import 'package:flutter_client/features/recognize/ai_model.dart';
import 'package:flutter_client/features/recognize/recognizer.dart' show PhotoSubject;

import 'data/fake_adapter.dart';
import 'pick_edit_test.dart' show card, pickId;
import 'profile_test.dart' show FakeMe, registered;
import 'support/account.dart';

const species = PickSpecies(id: 'boletus_edulis', nameLabel: 'Білий гриб', latinLabel: null);

const contour = [[[30.5, 50.4], [30.6, 50.4], [30.6, 50.5]]];

PickPhotoCheck check(PhotoSubject s) => PickPhotoCheck(subject: s, aiCheck: {'subject': s.name});

class _Repo extends PicksRepository {
  _Repo() : super(makeClient((_) => const FakeResponse(200, {'data': {}})).$1, uploads: Dio());
  final sent = <NewPick>[];

  @override
  Future<CreatedPick> createPick(NewPick pick, PickPhoto photo) async {
    sent.add(pick);
    return CreatedPick.fromJson({'id': '11111111-1111-4111-8111-111111111111', 'visibility': pick.visibility.wire, 'status_label': 'Перевіряється', 'marker_color': '#9e9e9e'});
  }
}

/// «Моделі на телефоні немає» — без мережі й файлів.
class _NoModel extends AiModelController {
  @override
  AiModelState build() => const AiModelState(checked: true);
}

Future<void> settle(WidgetTester tester, [bool Function()? done]) async {
  for (var i = 0; i < (done == null ? 30 : 300) && !(done?.call() ?? false); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
    await tester.pump(const Duration(milliseconds: 25));
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  void screen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
  }

  group('Нова знахідка', () {
    late Directory tmp;
    late _Repo repo;
    late Future<Directory?> Function() oldDirectory;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('photo_check');
      repo = _Repo();
      oldDirectory = PickDraftStore.directory;
      PickDraftStore.directory = () async => Directory('${tmp.path}/pick_drafts');
    });
    tearDown(() {
      PickDraftStore.directory = oldDirectory;
      tmp.deleteSync(recursive: true);
    });

    Future<void> openAndSave(WidgetTester tester, PickPhotoCheck? result, {bool reply = false}) async {
      screen(tester);
      final file = File('${tmp.path}/a.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(2048, 1), 0xFF, 0xD9]);
      final form = reply
          ? NewPickScreen(photo: XFile(file.path), point: const LatLng(50.45, 30.52), capturedAt: DateTime(2026, 11, 26), replyTo: (pickId: 'p1', species: species))
          : NewPickScreen.draft(PickDraft(
              clientId: 'c1',
              photo: XFile(file.path),
              point: const LatLng(50.45, 30.52),
              capturedAt: DateTime(2026, 11, 26),
              visibility: PickVisibility.public,
              species: const SpeciesChoice.known(species),
              description: '',
              locationMocked: false,
            ));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          accountOwnerProvider.overrideWith(TestOwner.new),
          meProvider.overrideWith(() => FakeMe(Me.fromJson({
                ...registered(),
                'picks': {'public_allowed': true, 'public_hint': null, 'private_allowed': true, 'private_hint': null},
              }))),
          aiModelProvider.overrideWith(_NoModel.new),
          pickForestContourProvider.overrideWithValue((_) async => contour),
          pickPhotoCheckerProvider.overrideWithValue((photo, speciesId) async {
            expect([(await photo()).length, speciesId], [2054, 'boletus_edulis']);
            return result;
          }),
          picksRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => Navigator.of(c).push(MaterialPageRoute<bool>(builder: (_) => form)), child: const Text('go')))),
        ),
      ));
      await tester.tap(find.text('go'));
      await settle(tester);
      if (!reply) expect(find.byKey(const ValueKey('pick-ai-hint')), findsOneWidget);
      final save = find.text(reply ? 'Підтвердити знахідкою' : 'Зберегти тук-тук');
      await tester.scrollUntilVisible(save, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(save);
      // New local photo retention uses real filesystem I/O. Wait for the
      // completed form rather than a fixed number of frames when it should close.
      if (!reply && result?.notMushroom != true) {
        await settle(tester, () => find.byType(NewPickScreen).evaluate().isEmpty);
      } else {
        await settle(tester);
      }
    }

    testWidgets('гриб — публічна, результат перевірки надіслано', (tester) async {
      await openAndSave(tester, check(PhotoSubject.mushroom));
      expect([repo.sent.single.visibility, repo.sent.single.aiCheck!['subject']], [PickVisibility.public, 'mushroom']);
      expect(repo.sent.single.forestContour, contour);
    });

    testWidgets('телефон не зберіг оригінал — точка не губиться, повне фото лишається на сервері', (tester) async {
      PickDraftStore.directory = () async => null;
      await openAndSave(tester, null);
      expect([repo.sent.single.visibility, repo.sent.single.retainLocalPhoto], [PickVisibility.private, false]);
      expect(repo.sent.single.forestContour, isNull); // ліс навколо приватної точки сервер не отримує
      expect(find.textContaining('повне фото — на сервері'), findsOneWidget);
    });

    testWidgets('моделі немає — приватна, з поясненням', (tester) async {
      await openAndSave(tester, null);
      expect(repo.sent.single.visibility, PickVisibility.private);
      expect(repo.sent.single.retainLocalPhoto, isTrue);
      expect(find.textContaining('тому точка приватна'), findsOneWidget);
    });

    testWidgets('не гриб — нічого не надіслано, доки людина не вибере «приватною»', (tester) async {
      await openAndSave(tester, check(PhotoSubject.notMushroom));
      expect(find.byKey(const ValueKey('photo-not-mushroom')), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-retake')), findsOneWidget);
      expect(repo.sent, isEmpty);
      await tester.tap(find.byKey(const ValueKey('photo-save-private')));
      await settle(tester, () => find.byType(NewPickScreen).evaluate().isEmpty);
      expect([repo.sent.single.visibility, repo.sent.single.aiCheck!['subject']], [PickVisibility.private, 'notMushroom']);
      expect(find.textContaining('бал і трофеї за неї не нараховуються'), findsOneWidget);
    });

    testWidgets('відповідь знахідкою без перевірки чи без гриба не надсилається', (tester) async {
      await openAndSave(tester, null, reply: true);
      expect(find.textContaining('фото має перевірити ШІ'), findsOneWidget);
      expect(find.byType(NewPickScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await openAndSave(tester, check(PhotoSubject.notMushroom), reply: true);
      expect(find.byKey(const ValueKey('photo-save-private')), findsNothing);
      expect(repo.sent, isEmpty);
    });
  });

  group('Картка', () {
    late List<RequestOptions> sent;

    Future<void> open(WidgetTester tester, Map<String, dynamic> extra, {List<String> actions = const [], PickPhotoCheck? result}) async {
      screen(tester);
      final (api, adapter) = makeClient((r) => r.method == 'GET'
          ? FakeResponse(200, {'data': {...card(actions: actions), ...extra}})
          : r.path.endsWith('photo-report')
              ? const FakeResponse(200, {'data': {'photo_hidden': false, 'label': 'Дякуємо! Скаргу на фото враховано'}})
              : const FakeResponse(200, {'data': {'id': pickId, 'visibility': 'public', 'status_label': 'Перевіряється', 'marker_color': '#9e9e9e', 'description': null}}));
      sent = adapter.requests;
      final repo = _CardRepo(api);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          picksRepositoryProvider.overrideWithValue(repo),
          meProvider.overrideWith(() => FakeMe(Me.fromJson(registered()))),
          pickForestContourProvider.overrideWithValue((_) async => contour),
          pickPhotoCheckerProvider.overrideWithValue((photo, _) async {
            expect(await photo(), [1, 2, 3]);
            return result;
          }),
        ],
        child: MaterialApp(home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => showPickCard(c, pickId, onMap: true), child: const Text('open'))))),
      ));
      await tester.tap(find.text('open'));
      await settle(tester);
      tester.takeException(); // фото за адресою у тестах не завантажується
    }

    List<RequestOptions> writes() => sent.where((r) => r.method != 'GET').toList();

    const reasons = [
      {'id': 'not_mushroom', 'label': 'На фото не гриб'},
      {'id': 'person', 'label': 'На фото людина або особисті дані'},
    ];

    testWidgets('скарга на фото: причина зі списку сервера, без вибору — не надіслати', (tester) async {
      await open(tester, {'photo_url': 'https://x.test/a.jpg', 'photo_report_reasons': reasons, 'actions': ['report_photo'], 'is_mine': false, 'visibility': 'public'});
      await tester.tap(find.byKey(const ValueKey('pick-photo-report')));
      await settle(tester);
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('photo-report-send'))).onPressed, isNull);
      await tester.tap(find.text('На фото людина або особисті дані'));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('photo-report-send')));
      await settle(tester);
      expect(writes().single.path, endsWith('/v1-picks/$pickId/photo-report'));
      expect(writes().single.data, {'reason': 'person'});
      expect(find.text('Дякуємо! Скаргу на фото враховано'), findsOneWidget);
      tester.takeException();
    });

    testWidgets('приховане фото, моя скарга, непідтверджений вид — підписи сервера, скаржитися нічим', (tester) async {
      await open(tester, {
        'photo_hidden_label': 'Фото приховано після скарг',
        'photo_reported_label': 'Вашу скаргу на фото враховано',
        'species_check_label': 'Вид не підтверджено: ШІ не впевнений, що це саме цей гриб',
      });
      expect(find.text('Фото приховано після скарг'), findsOneWidget);
      expect(find.text('Вашу скаргу на фото враховано'), findsOneWidget);
      expect(find.byKey(const ValueKey('pick-species-unconfirmed')), findsOneWidget);
      expect(find.byKey(const ValueKey('pick-photo-report')), findsNothing);
    });

    Future<void> publish(WidgetTester tester, {required bool needed, PickPhotoCheck? result}) async {
      await open(tester, {'photo_url': 'https://x.test/a.jpg', 'photo_check_needed': needed}, actions: ['make_public'], result: result);
      await tester.ensureVisible(find.byKey(const ValueKey('pick-make-public')));
      await tester.tap(find.byKey(const ValueKey('pick-make-public')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('pick-confirm')));
      await settle(tester);
      tester.takeException();
    }

    testWidgets('публікація неперевіреного фото: спершу ШІ, результат — разом із запитом', (tester) async {
      await publish(tester, needed: true, result: check(PhotoSubject.unclear));
      expect(writes().single.data, {'visibility': 'public', 'ai_check': {'subject': 'unclear'}, 'forest_contour': contour});
    });

    testWidgets('моделі немає або не гриб — точка лишається приватною', (tester) async {
      await publish(tester, needed: true);
      expect(writes(), isEmpty);
      expect(find.textContaining('Спершу завантажте ШІ'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await publish(tester, needed: true, result: check(PhotoSubject.notMushroom));
      expect(writes(), isEmpty);
    });

    testWidgets('приватна мініатюра публікується тільки після чесного попередження', (tester) async {
      await open(tester, {'photo_url': 'https://x.test/a.jpg', 'photo_thumbnail_only': true}, actions: ['make_public']);
      await tester.ensureVisible(find.byKey(const ValueKey('pick-make-public')));
      await tester.tap(find.byKey(const ValueKey('pick-make-public')));
      await settle(tester);
      expect(find.textContaining('Інші побачать мініатюру фото'), findsOneWidget);
      expect(writes(), isEmpty);
      await tester.tap(find.byKey(const ValueKey('pick-confirm')));
      await settle(tester);
      expect(writes().single.data, {'visibility': 'public', 'forest_contour': contour});
      tester.takeException();
    });

    testWidgets('уже перевірене фото публікується одразу', (tester) async {
      await publish(tester, needed: false);
      expect(writes().single.data, {'visibility': 'public', 'forest_contour': contour});
    });
  });
}

class _CardRepo extends PicksRepository {
  _CardRepo(super.api) : super(uploads: Dio());

  @override
  Future<Uint8List> fetchPhoto(String url) async => Uint8List.fromList([1, 2, 3]);
}
