// ignore_for_file: invalid_use_of_visible_for_testing_member
// Знімки всіх основних екранів зі справжніми шрифтами — для перевірки цілісності вигляду (UI-004).
// Не частина CI: запускається вручну, PNG лягають у tool/screens/out/<SHOT_TAG>/ (у .gitignore).
//
//   SHOT_TAG=after SHOT_FONTS=assets/fonts flutter test --update-goldens tool/screens/gallery_test.dart
//
// SHOT_FONTS — тека з Inter-*.ttf і Merriweather-*.ttf (вбудовані шрифти застосунку).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/device_permissions.dart';
import 'package:flutter_client/core/push.dart';
import 'package:flutter_client/features/navigation/permissions_intro.dart';
import 'package:flutter_client/features/profile/cabin_sheet.dart';
import 'package:flutter_client/data/models/analysis.dart';
import 'package:flutter_client/data/models/avatars.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/models/quiz.dart';
import 'package:flutter_client/data/models/region.dart';
import 'package:flutter_client/data/repositories/basemap_repository.dart';
import 'package:flutter_client/features/auth/terms_screen.dart';
import 'package:flutter_client/features/map/map_screen.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/models/trophies.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/picks/mushroom_marker.dart';
import 'package:flutter_client/data/repositories/me_repository.dart';
import 'package:flutter_client/features/analysis/analysis_result_view.dart';
import 'package:flutter_client/features/auth/auth_screen.dart';
import 'package:flutter_client/features/catalog/catalog_detail_screen.dart';
import 'package:flutter_client/features/catalog/catalog_photo.dart';
import 'package:flutter_client/features/forecast/forecast_screen.dart';
import 'package:flutter_client/features/friends/friend_profile_screen.dart';
import 'package:flutter_client/features/friends/friends_screen.dart';
import 'package:flutter_client/features/friends/invite_screen.dart';
import 'package:flutter_client/data/models/friends.dart';
import 'package:flutter_client/features/learn/learn_screen.dart';
import 'package:flutter_client/features/learn/quiz_screen.dart';
import 'package:flutter_client/features/picks/new_pick_screen.dart';
import 'package:flutter_client/features/profile/avatar_picker_screen.dart';
import 'package:flutter_client/features/profile/licenses_screen.dart';
import 'package:flutter_client/features/profile/profile_screen.dart';
import 'package:flutter_client/features/profile/trophies_view.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart';
import 'package:flutter_client/features/profile/profile_setup_screen.dart';
import 'package:flutter_client/features/profile/settings_screen.dart';
import 'package:flutter_client/features/recognize/ai_model.dart';
import 'package:flutter_client/features/recognize/recognizer.dart' show recognizerProvider;
import 'package:flutter_client/features/recognize/recognize_screen.dart';
import 'package:flutter_client/features/safety/safety_content.dart';
import 'package:flutter_client/features/safety/safety_device.dart';
import 'package:flutter_client/features/safety/safety_guides.dart';
import 'package:flutter_client/features/safety/safety_screen.dart';
import 'package:flutter_client/features/safety/sos_screen.dart';
import 'package:flutter_client/features/shop/shop_screen.dart';
import 'package:flutter_client/features/shop/spores_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_client/data/models/pick.dart' show SharedPick;
import 'package:flutter_client/features/picks/shared_picks_screen.dart';

import '../../test/a11y/more_stress_test.dart' show friendsRepo;
import '../../test/analysis_days_test.dart' show daysJson;
import '../../test/catalog_test.dart' show catalog;
import '../../test/data/fake_adapter.dart';
import '../../test/forecast_test.dart' show areaJson, overview;
import '../../test/friends_test.dart' show petroId;
import '../../test/invite_test.dart' show inviteJson;
import '../../test/profile_test.dart' show FakeMe, avatarsJson, ownedBgs, registered, trophiesJson;
import '../../test/safety_content_test.dart' show FixedContent, bundled;
import '../../test/safety_test.dart' show FakeDevice;
import '../../test/shop_test.dart' show item, shopJson;
import '../../test/support/memory_store.dart';

const _weights = {100: 'Thin', 200: 'ExtraLight', 300: 'Light', 400: 'Regular', 500: 'Medium', 600: 'SemiBold', 700: 'Bold', 800: 'ExtraBold', 900: 'Black'};

/// Найближчий наявний файл ваги для сімейства.
File _fontFile(String dir, String family, int weight) {
  final have = {for (final e in _weights.entries) e.key: File('$dir/$family-${e.value}.ttf')}..removeWhere((_, f) => !f.existsSync());
  final best = have.keys.reduce((a, b) => (a - weight).abs() <= (b - weight).abs() ? a : b);
  return have[best]!;
}

/// Шрифти: вбудовані сімейства (Inter, Merriweather) і ті самі файли — для google_fonts під його іменами.
Future<void> _loadFonts(String dir) async {
  for (final family in ['Inter', 'Merriweather']) {
    final loader = FontLoader(family);
    for (final w in _weights.keys) {
      final f = File('$dir/$family-${_weights[w]}.ttf');
      if (f.existsSync()) loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await loader.load();
  }
  // гравірувальний шрифт цін на латунних табличках магазину
  final engraved = File('$dir/OldStandard-Bold.ttf');
  if (engraved.existsSync()) {
    await (FontLoader('OldStandard')..addFont(Future.value(ByteData.sublistView(engraved.readAsBytesSync())))).load();
  }
  // листівка-запрошення: Lobster і Caveat
  for (final (family, files) in [('Lobster', ['Lobster-Regular']), ('Caveat', ['Caveat-Regular', 'Caveat-Bold'])]) {
    final loader = FontLoader(family);
    for (final n in files) {
      final f = File('$dir/$n.ttf');
      if (f.existsSync()) loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await loader.load();
  }
  // Іконки Material — з Flutter SDK (у тестах інакше квадратики).
  final icons = File('${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  }
  const codec = StandardMessageCodec();
  const assets = 'build/unit_test_assets';
  final manifest = Map<Object?, Object?>.of(
      codec.decodeMessage(ByteData.sublistView(File('$assets/AssetManifest.bin').readAsBytesSync())) as Map<Object?, Object?>);
  final served = <String, File>{};
  for (final family in ['Inter', 'Merriweather']) {
    for (final w in _weights.keys) {
      for (final italic in [false, true]) {
        final name = italic ? '$family-${w == 400 ? '' : _weights[w]}Italic.ttf' : '$family-${_weights[w]}.ttf';
        served['shot_fonts/$name'] = _fontFile(dir, family, w);
        manifest['shot_fonts/$name'] = [
          {'asset': 'shot_fonts/$name'},
        ];
      }
    }
  }
  final manifestBytes = codec.encodeMessage(manifest)!;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler('flutter/assets', (message) async {
    final key = Uri.decodeFull(utf8.decode(message!.buffer.asUint8List(message.offsetInBytes, message.lengthInBytes)));
    if (key == 'AssetManifest.bin') return manifestBytes;
    final font = served[key];
    if (font != null) return ByteData.sublistView(font.readAsBytesSync());
    final file = File('$assets/$key');
    return file.existsSync() ? ByteData.sublistView(file.readAsBytesSync()) : null;
  });
}

const _regions = [
  RegionSummary(id: 2, name: 'Вінницька область', slug: 'vinnytska'),
  RegionSummary(id: 3, name: 'Волинська область', slug: 'volynska'),
  RegionSummary(id: 4, name: 'Дніпропетровська область', slug: 'dnipropetrovska'),
  RegionSummary(id: 1, name: 'Житомирська область', slug: 'zhytomyrska'),
  RegionSummary(id: 5, name: 'Закарпатська область', slug: 'zakarpatska'),
  RegionSummary(id: 6, name: 'Київська область', slug: 'kyivska'),
  RegionSummary(id: 7, name: 'Львівська область', slug: 'lvivska'),
  RegionSummary(id: 8, name: 'Рівненська область', slug: 'rivnenska'),
];

class _NotDownloadedAi extends AiModelController {
  @override
  AiModelState build() => const AiModelState(
        checked: true,
        remote: AiModelManifest(
          version: 'v1',
          files: [AiModelFile(name: 'model.onnx', size: 180 * 1024 * 1024, sha256: 'x')],
          imageSize: 224,
          mean: [0.5, 0.5, 0.5],
          std: [0.5, 0.5, 0.5],
          species: 120,
        ),
      );
}

/// Екран вітрини: назва, екран і підміни провайдерів (дані без мережі).
typedef GalleryScreen = (String, Widget Function(), List<Override> Function());

/// Без мережі й диска для фото довідника — перед кожним екраном вітрини.
void gallerySetUp() {
  PushService.availableForTest = false; // окремі екрани вмикають самі; інакше вигляд залежить від порядку тестів
  CatalogPhotoCache.clear();
  CatalogPhotoCache.fetcher = (_) async => null;
  CatalogPhotoCache.directory = () async => null;
}

/// Усі екрани вітрини з даними. Ті самі екрани перевіряє `test/a11y/gallery_stress_test.dart`
/// на малому телефоні, з великим шрифтом і в альбомній орієнтації.
List<GalleryScreen> galleryScreens() {
  final species = catalog.species.firstWhere((s) => s.id == 'boletus_edulis');
  final photoDir = Directory.systemTemp.createTempSync('shot');
  final photo = File('${photoDir.path}/p.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
  List<Override> profile() => [
        meProvider.overrideWith(() => FakeMe(Me.fromJson(registered()))),
        trophiesProvider.overrideWith((ref) async => TrophiesOverview.fromJson(trophiesJson())),
        avatarChoicesProvider.overrideWith((ref) async => AvatarChoices.fromJson(avatarsJson())),
        ownedProfileBgsProvider.overrideWith((ref) async => ownedBgs),
      ];
  List<Override> safety() => [
        localStoreProvider.overrideWithValue(MemoryStore()),
        safetyContentProvider.overrideWith(() => FixedContent(bundled)),
        safetyDeviceProvider.overrideWithValue(FakeDevice()),
      ];
  List<Override> friends() {
    final r = friendsRepo();
    return [friendsRepositoryProvider.overrideWithValue(r), friendsProvider.overrideWith((ref) => r.overview())];
  }

  List<Override> setup() {
    final (api, _) = makeClient((r) => const FakeResponse(200, {
          'data': {'handle': 'грибник', 'available': true, 'reason': null},
        }));
    return [
      meProvider.overrideWith(() => FakeMe(Me.fromJson(registered(handle: null)))),
      meRepositoryProvider.overrideWithValue(MeRepository(api)),
    ];
  }

  return <GalleryScreen>[
    ('01_auth', () => const AuthScreen(), () => []),
    ('02_forecast', () => const ForecastScreen(),
        () => [analysisOverviewProvider.overrideWith((ref) => overview(areas: [areaJson(withResult: true)]))]),
    ('02b_forecast_full', () => const ForecastScreen(),
        () => [localStoreProvider.overrideWithValue(MemoryStore()), analysisOverviewProvider.overrideWith((ref) => overview(areas: [{...areaJson(withResult: true), 'last_result': _richDays()}]))]),
    ('02c_forecast_wave_alerts', () {
      PushService.availableForTest = true;
      return const ForecastScreen();
    }, () => [localStoreProvider.overrideWithValue(MemoryStore()), analysisOverviewProvider.overrideWith((ref) => overview(areas: [areaJson(withResult: true)]))]),
    ('03_catalog', () => const RecognizeScreen(),
        () => [catalogProvider.overrideWith((ref) => catalog), aiModelProvider.overrideWith(_NotDownloadedAi.new)]),
    ('04_species', () => CatalogDetailScreen(speciesId: species.id), () => [catalogProvider.overrideWith((ref) => catalog)]),
    ('05_safety', () => const SafetyScreen(), safety),
    ('06_sos', () => const SosScreen(sirenOnStart: false), safety),
    ('07_guide', () => SafetyGuideScreen(guide: bundled.guides.first), safety),
    ('08_checklist', () => const ChecklistScreen(), safety),
    ('09_rescue_card', () => const RescueCardScreen(), safety),
    ('10_profile', () => const ProfileScreen(), profile),
    ('11_settings', () => const ProfileSettingsScreen(), profile),
    ('11_settings_permissions', () {
      PushService.availableForTest = true;
      return const ProfileSettingsScreen();
    }, () => [...profile(), devicePermissionsProvider.overrideWithValue(const _GalleryDevice())]),
    ('11_permissions_intro', () => const Scaffold(
          backgroundColor: Color(0xFF3A2414),
          body: Align(alignment: Alignment.bottomCenter, child: CabinSheet(child: PermissionsIntro(push: true, location: true))),
        ), () => []),
    ('12_avatar', () => const AvatarPickerScreen(), profile),
    ('13_friends', () => const FriendsScreen(), friends),
    ('13_friends_day', () => FriendsScreen(clock: () => DateTime(2026, 12, 15, 12)), friends),
    ('13_friends_night', () => FriendsScreen(clock: () => DateTime(2026, 12, 15, 19)), friends),
    ('14_shared_picks', () => const SharedPicksScreen(), () => [
          sharedPicksProvider.overrideWith((ref) async => const [
                SharedPick(id: 'p1', point: LatLng(50.45, 30.52), nameLabel: 'Білий гриб', sharedFromLabel: 'Від @Олена', dateLabel: '20 листопада 2026 р.'),
                SharedPick(id: 'p2', point: LatLng(50.46, 30.50), nameLabel: 'Лисички', sharedFromLabel: 'Від @Петро', dateLabel: '18 листопада 2026 р.'),
                SharedPick(id: 'p3', point: LatLng(50.44, 30.55), nameLabel: 'Підберезник', sharedFromLabel: 'Від @Олена', dateLabel: '2 листопада 2026 р.'),
              ]),
        ]),
    ('14_shared_picks_empty', () => const SharedPicksScreen(), () => [sharedPicksProvider.overrideWith((ref) async => const <SharedPick>[])]),
    ('14_friend_profile', () => const FriendProfileScreen(userId: petroId), friends),
    ('15_profile_setup', () => const ProfileSetupScreen(), setup),
    ('16_licenses', () => const LicensesScreen(), () => [catalogProvider.overrideWith((ref) => catalog)]),
    (
      '17_new_pick',
      () => NewPickScreen(photo: XFile(photo.path), point: const LatLng(50.4, 30.5), capturedAt: DateTime(2026, 11, 25)),
      () => [
            meProvider.overrideWith(() => FakeMe(Me.fromJson({
                  ...registered(),
                  'picks': {'public_allowed': false, 'public_hint_label': 'Публічні точки — з рівня «Лісовик».', 'private_allowed': true},
                }))),
            recognizerProvider.overrideWith((ref) async => null),
          ],
    ),
    ('18_analysis', () => Scaffold(body: AnalysisResultView(result: AnalysisResult.fromJson(daysJson()), miniMapBuilder: (_) => const SizedBox(height: 40))), () => []),
    ('19_learn', () => const LearnScreen(), () => [quizOverviewProvider.overrideWith((ref) async => QuizOverview.fromJson(_quizOverview))]),
    ('20_quiz', () => QuizScreen(module: QuizModule.fromJson(_quizOverview['modules'][0]), attempt: QuizAttempt.fromJson(_quizAttempt())), () => []),
    ('21_quiz_result', () => Scaffold(body: QuizResultView(result: QuizResult.fromJson(_quizResult()))), () => []),
    ('22_shop', () => const ShopScreen(), () => [shopProvider.overrideWith((ref) => Stream.value(ShopOverview.fromJson(_shopFull())))]),
    ('23_spores', () => const SporesScreen(), () => [sporesProvider.overrideWith((ref) async => SporesOverview.fromJson(_spores))]),
    // Запрошення: листівка звичайна і в рамці з магазину; не куплені листівки — під замком (PO 2026-12-15)
    ('24_invite', () => const InviteScreen(), () => _invite(null)),
    ('24_invite_card', () => const InviteScreen(), () => _invite('card_forest')),
    // Шафа з готової картинки: три полиці за темами, одна полиця (компактно), нічна підсвітка
    ('27_cabinet_three', () => _cabinetPage(_cabinetShelves()), () => []),
    ('28_cabinet_one', () => _cabinetPage([(label: 'Найближчі', items: _cabinetShelves().expand((x) => x.items).where((t) => t.earned || t.progressLabel != null).toList())]), () => []),
    ('29_cabinet_night', () => _cabinetPage(_cabinetShelves(), lit: true), () => []),
    // Профіль: стандартний (береза, фон рівня) і з магазину (фон «Нічні світлячки», темний дуб)
    // стандартний: куплених фонів ще немає (картка «＋»), є запити в друзі (бирка на спилі «Друзі»)
    ('32_profile_default', () => const ProfileScreen(), () => [
          sporesProvider.overrideWith((ref) async => SporesOverview.fromJson(_spores)),
          ...profile(),
          ...friends(),
          ownedProfileBgsProvider.overrideWith((ref) async => const <String>[]),
          trophiesProvider.overrideWith((ref) async => TrophiesOverview.fromJson(_trophiesFull())),
        ]),
    ('33_profile_shop', () => const ProfileScreen(), () => [
          sporesProvider.overrideWith((ref) async => SporesOverview.fromJson(_spores)),
          meProvider.overrideWith(() => FakeMe(Me.fromJson({...registered(), 'equipped': {'profile_bg': 'bg_fireflies', 'trophy_shelf': 'shelf_oak'}}))),
          trophiesProvider.overrideWith((ref) async => TrophiesOverview.fromJson(_trophiesFull())),
          avatarChoicesProvider.overrideWith((ref) async => AvatarChoices.fromJson(avatarsJson())),
          ownedProfileBgsProvider.overrideWith((ref) async => ownedBgs),
        ]),
    // шафа без задньої стінки (PO 2026-12-14): крізь неї видно віконце й ліхтар на стіні
    ('33_profile_glass', () => const ProfileScreen(), () => [
          sporesProvider.overrideWith((ref) async => SporesOverview.fromJson(_spores)),
          meProvider.overrideWith(() => FakeMe(Me.fromJson({...registered(), 'equipped': {'profile_bg': 'bg_fireflies', 'trophy_shelf': 'shelf_oak'}}))),
          trophiesProvider.overrideWith((ref) async => TrophiesOverview.fromJson(_trophiesFull())),
          avatarChoicesProvider.overrideWith((ref) async => AvatarChoices.fromJson(avatarsJson())),
          ownedProfileBgsProvider.overrideWith((ref) async => ownedBgs),
          cabinetBackWallProvider.overrideWith(() => LocalFlag('gallery_cabinet_back_wall', initial: false)),
        ]),
    // «Прибрати трофеї» (PO 2026-12-13): шафи немає — видно віконце й полицю з консервацією
    ('33_profile_hidden', () => const ProfileScreen(), () => [
          sporesProvider.overrideWith((ref) async => SporesOverview.fromJson(_spores)),
          meProvider.overrideWith(() => FakeMe(Me.fromJson({...registered(), 'equipped': {'profile_bg': 'bg_fireflies', 'trophy_shelf': 'shelf_oak'}}))),
          trophiesProvider.overrideWith((ref) async => TrophiesOverview.fromJson(_trophiesFull())),
          avatarChoicesProvider.overrideWith((ref) async => AvatarChoices.fromJson(avatarsJson())),
          ownedProfileBgsProvider.overrideWith((ref) async => ownedBgs),
          cabinetHiddenProvider.overrideWith(() => LocalFlag('gallery_cabinet_hidden', initial: true)),
        ]),
    ('34_shop_art', () => const ShopScreen(), () => [shopProvider.overrideWith((ref) => Stream.value(ShopOverview.fromJson(_shopArt())))]),
    // Вітрина (PO 2026-12-18): гість — записка на стіні; панель групи — товари на дощаній стіні.
    ('34_shop_guest', () => const ShopScreen(),
        () => [shopProvider.overrideWith((ref) => Stream.value(ShopOverview.fromJson({..._shopArt(), ...shopJson(guest: true, groups: _shopArt()['groups'] as List<Map<String, dynamic>>)})))]),
    ('34_shop_purchases', () => const Scaffold(backgroundColor: Color(0xFF3A2414), body: Align(alignment: Alignment.bottomCenter, child: ShopPurchasesPanel())),
        () => [shopProvider.overrideWith((ref) => Stream.value(ShopOverview.fromJson(_shopArt())))]),
    for (final kind in ['profile_bg', 'pick_marker'])
      ('34_shop_panel_$kind', () => Scaffold(backgroundColor: const Color(0xFF3A2414), body: Align(alignment: Alignment.bottomCenter, child: ShopShelfPanel(kindWire: kind))),
          () => [shopProvider.overrideWith((ref) => Stream.value(ShopOverview.fromJson(_shopArt())))]),
    // Картка товару (PO 2026-12-11): фото в сосновій рамці зліва, опис-записка, гаманець, дія за станом.
    for (final (id, label) in [
      ('bg_fireflies', 'short'),
      ('bg_pine_forest', 'buy'),
      ('bg_birch_grove', 'equipped'),
      ('marker_red', 'marker'),
      ('card_forest', 'card'),
      ('shelf_pine', 'shelf'),
    ])
      ('39_item_sheet_$label', () => _itemSheetPage(id), () => []),
    // Область — на вкладці «Карта» (ADR-016 §16.4): вибір, крок згоди, завантаження з «Змінити».
    ('36_map_region', () => const MapScreen(), () => [
          meProvider.overrideWith(() => FakeMe(Me.fromJson({...registered(), 'home_region': null}))),
          regionsProvider.overrideWith((ref) async => _regions),
        ]),
    ('37_terms', () => const TermsScreen(), () => [
          meProvider.overrideWith(() => FakeMe(Me.fromJson({
                ...registered(),
                'onboarding': {
                  'region_done': false, 'terms_done': false, 'terms_version': '2026-11', 'next_step': 'accept_terms',
                  'next_step_label': 'Прийміть умови користування та політику конфіденційності',
                },
              }))),
        ]),
    ('38_map_download', () => const MapScreen(), () => [
          meProvider.overrideWith(() => FakeMe(Me.fromJson({
                ...registered(),
                'region_change': {'allowed': true, 'reason_label': 'Область можна виправити безкоштовно до 07.12 14:30 (один раз)'},
              }))),
          regionGeometryProvider.overrideWith((ref, slug) async => RegionGeometry.fromJson({
                'id': 1, 'slug': 'zhytomyrska', 'name': 'Житомирська область',
                'bbox': [27.0, 49.6, 29.6, 51.6], 'center': [28.6, 50.3], 'zoom': 7,
              })),
          localBasemapProvider.overrideWith((ref, slug) async => null),
          remoteBasemapProvider.overrideWith(
              (ref, slug) async => const BasemapMeta(slug: 'zhytomyrska', version: 'v1', bytes: 84 * 1024 * 1024, sha256: 'x')),
        ]),
    for (final id in ['shelf_pine', 'shelf_oak', 'shelf_stone']) ...[
      ('30_$id', () => _cabinetPage(_cabinetShelves(), id: id), () => []),
      ('31_${id}_night', () => _cabinetPage(_cabinetShelves(), id: id, lit: true), () => []),
    ],
  ];
}

void main() {
  final tag = Platform.environment['SHOT_TAG'] ?? 'current';
  final fonts = Platform.environment['SHOT_FONTS'] ?? 'assets/fonts';
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await _loadFonts(fonts);
  });
  setUp(gallerySetUp);

  final screens = galleryScreens();
  // Довгі екрани — висока «сторінка», щоб побачити все.
  const tall = {'04_species', '18_analysis', '21_quiz_result', '32_profile_default', '33_profile_shop', '33_profile_hidden', '33_profile_glass', '14_friend_profile'};

  tearDown(() => PushService.availableForTest = false);
  for (final (name, screen, overrides) in screens) {
    testWidgets(name, (tester) async {
      tester.view.physicalSize = Size(412, tall.contains(name) ? 4200 : 1500) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: overrides(),
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: AppTheme.lightTheme, home: screen()),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 150));
      }
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$tag/$name.png'));
    });
  }

  // Значки точок на карті (B9.6): ті самі PNG, що отримує MapLibre — стандартний гриб і значки з крамниці,
  // приватна (замок) і поширена другом (подарунок). Сама карта в тестах не малюється — тло умовне.
  testWidgets('35_map_markers', (tester) async {
    tester.view.physicalSize = const Size(412, 560) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    const color = Color(0xFF8E24AA);
    final rows = <(String, List<Uint8List>)>[];
    await tester.runAsync(() async {
      for (final (label, private, shared) in [('Публічна (як у всіх)', false, false), ('Моя приватна', true, false), ('Від друга', true, true)]) {
        final pngs = <Uint8List>[await mushroomMarkerPng(color: private ? color : const Color(0xFF43A047), isPrivate: private, isShared: shared)];
        if (private) {
          for (final id in kPickMarkerIds) {
            final bytes = File('assets/shop/pick_marker/$id.webp').readAsBytesSync();
            pngs.add(await shopMarkerPng(bytes: bytes, color: color, isPrivate: private, isShared: shared));
          }
        }
        rows.add((label, pngs));
      }
    });
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: Scaffold(
        backgroundColor: const Color(0xFFDDE8CF),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final (label, pngs) in rows) ...[
                Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(spacing: 10, children: [for (final p in pngs) Image.memory(p, width: 44, height: 44, scale: 3)]),
                const SizedBox(height: 18),
              ],
            ]),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 150));
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$tag/35_map_markers.png'));
  });
}

// ─── Навчання (B3.10c): справжні питання модуля 1 з data/quiz/app.json ───────
final Map<String, dynamic> _quizOverview = {
  'modules': [
    for (final (i, m) in [
      ('app', 'Як працює Грибний Радар', 'Звідки прогноз і чому чесні відповіді роблять його точнішим саме для вас', 10, 'open'),
      ('forest', 'Ліс і гриб', 'Грибниця, союз грибів із деревами', 10, 'locked'),
      ('weather', 'Погода, сезони, хвилі', 'Дощ і тепло із запізненням', 15, 'soon'),
      ('ethics', 'Етика й закон', 'Червона книга, заповідники', 15, 'soon'),
      ('safety', 'Безпека в лісі', 'Заблукав, сідає телефон, темніє', 20, 'soon'),
      ('myths', 'Міфи, які вбивають', 'Народні «перевірки»', 25, 'soon'),
      ('twins', 'Отруйні двійники', 'Коли однієї ознаки замало', 25, 'soon'),
    ].indexed)
      {'id': m.$1, 'position': i + 1, 'title': m.$2, 'summary': m.$3, 'points': m.$4, 'status': m.$5, 'questions_per_attempt': 10, 'pass_percent': 80},
  ],
  'passed_count': 0,
  'total': 7,
  'disclaimer_label': 'Тест навчає, але не дає дозволу їсти знайдені гриби',
};

List<Map<String, dynamic>> _appQuestions() =>
    ((jsonDecode(File('../data/quiz/app.json').readAsStringSync()) as Map)['questions'] as List).cast<Map<String, dynamic>>();

Map<String, dynamic> _quizAttempt() => {
      'attempt_id': '11111111-2222-4333-8444-555555555555',
      'practice': false,
      'questions': [for (final q in _appQuestions().take(10)) {'id': q['id'], 'kind': q['kind'], 'prompt': q['prompt'], 'options': q['options']}],
    };

Map<String, dynamic> _quizResult() {
  final qs = _appQuestions().take(4).toList();
  return {
    'correct': 3, 'total': 4, 'percent': 75, 'pass_percent': 80, 'passed': false, 'critical_failed': false,
    'points_awarded': 0, 'certified_now': false, 'practice': false,
    'result_label': 'Не зараховано: 3 з 4 (75 %), потрібно 80 %. Наступна спроба на бали — через добу',
    'review': [
      for (final (i, q) in qs.indexed)
        {
          ...q,
          'chosen': i == 0 ? ['a'] : q['correct'],
          'is_correct': i != 0,
          'critical': false,
        },
    ],
  };
}

// ─── Магазин і «Спори» (B9.6c) ───────────────────────────────────────────────
Map<String, dynamic> _shopFull() {
  final base = shopJson(balance: 75);
  final groups = base['groups'] as List<Map<String, dynamic>>;
  groups.first['items'] = [
    ...groups.first['items'] as List<Map<String, dynamic>>,
    item('bg_misty_morning', 'Туманний ранок', 90, status: 'Бракує 15 спор'),
    item('bg_autumn', 'Золота осінь', 100, available: false, status: 'У продажу: вересень–листопад', season: 'вересень–листопад'),
  ];
  groups.insert(1, {
    'kind': 'trophy_shelf',
    'title': 'Поличка трофеїв',
    'hint': 'На чому стоять ваші медальйони',
    'items': [item('shelf_birch', 'Березова поличка', 60), item('shelf_pine', 'Соснова поличка', 60), item('shelf_stone', "Кам'яна поличка", 60)],
  });
  groups[2]['items'] = [
    ...groups[2]['items'] as List,
    item('marker_blue', 'Синій гриб', 30),
    item('marker_porcini', 'Білий гриб', 50),
    item('marker_chanterelle', 'Лисичка', 50),
    item('marker_gold', 'Золотий гриб', 80, status: 'Бракує 5 спор'),
  ];
  groups.add({
    'kind': 'share_card',
    'title': 'Листівка «Поділитися»',
    'hint': 'Оформлення прогнозу й знахідки, якими ви ділитесь',
    'items': [item('card_forest', 'Лісова листівка', 40), item('card_autumn', 'Осіння листівка', 40)],
  });
  return base;
}

const Map<String, dynamic> _spores = {
  'balance': 75,
  'balance_label': '75 спор',
  'history': [
    {'delta': 15, 'delta_label': '+15', 'label': 'Безпечний похід', 'date_label': '1 груд.'},
    {'delta': 3, 'delta_label': '+3', 'label': 'Чек-лист перед походом', 'date_label': '1 груд.'},
    {'delta': -60, 'delta_label': '−60', 'label': 'Покупка в магазині', 'date_label': '30 лист.'},
  ],
  'pending': [
    {'label': 'Новий трофей', 'amount_label': '+5', 'status_label': 'Нарахується 5 груд. після 14:30'},
  ],
  'rejected': [
    {'label': 'Безпечний похід', 'reason_label': 'Пройдено менше 1 км або замало точок GPS', 'date_label': '29 лист.'},
  ],
  'earn': [
    {'id': 'safe_hike', 'label': 'Безпечний похід: «Я вдома» без тривоги, від 30 хв і від 1 км пішки', 'amount_label': '+15', 'limit_label': 'раз на добу · зараховується через 2 год'},
    {'id': 'checklist', 'label': 'Чек-лист перед безпечним походом', 'amount_label': '+3', 'limit_label': 'раз на добу'},
    {'id': 'trophy', 'label': 'Новий трофей', 'amount_label': '+5', 'limit_label': 'до 2 на добу · зараховується через 3 доби'},
    {'id': 'referral', 'label': 'Друг за запрошенням пройшов перший безпечний похід — обом', 'amount_label': '+50', 'limit_label': 'до 5 запрошень · зараховується через 1 добу'},
    {'id': 'download', 'label': 'Завантажити офлайн-карту області', 'amount_label': '+10', 'limit_label': 'один раз'},
    {'id': 'certificate', 'label': 'Сертифікат знавця грибів — пройти всі тести «Навчання»', 'amount_label': '+50', 'limit_label': 'один раз'},
  ],
  'note': 'Спори — для прикрас і подарунків. Рівня не змінюють, не купуються й не передаються.',
};

// ─── Шафа трофеїв (PO 2026-12-03): березова шафа з готової картинки ─────────
const _trophyDemo = [
  ('first_find', 'Перша знахідка', 'finds', true, null),
  ('basket', 'Грибний кошик', 'finds', false, '7 з 10'),
  ('full_basket', 'Повний кошик', 'finds', false, '7 з 50'),
  ('collection_5', 'Колекція: 5 видів', 'species', true, null),
  ('collection_10', 'Колекція: 10 видів', 'species', false, '6 з 10'),
  ('season_forager', 'Грибник сезону', 'species', false, null),
  ('king_of_forest', 'Король лісу', 'species', false, '2 з 10'),
  ('chanterelle_trail', 'Лисичкова стежка', 'species', false, null),
  ('rare_guardian', 'Охоронець рідкісних', 'species', false, null),
  ('first_hike', 'Перший похід', 'hikes', true, null),
  ('wanderer', 'Мандрівник', 'hikes', false, '4 з 10'),
  ('forest_veteran', 'Лісовий ветеран', 'hikes', false, null),
  ('ready_for_forest', 'Готовий до лісу', 'hikes', false, '3 з 10'),
  ('home_on_time', 'Вчасно вдома', 'hikes', false, null),
  ('own_footsteps', 'Своїм слідом', 'hikes', false, null),
  ('under_watch', 'Під наглядом', 'friends', true, null),
  ('loyal_guardian', 'Вірний Наглядач', 'friends', false, null),
  ('mushroom_company', 'Грибна компанія', 'friends', false, '3 з 5'),
  ('invited_friend', 'Запросив друга', 'friends', false, null),
  ('twin_expert', 'Знавець двійників', 'knowledge', false, null),
  ('mycologist', 'Грибознавець', 'knowledge', false, null),
  ('recognizer', 'Розпізнавач', 'knowledge', true, null),
  ('spring_morels', 'Весняні зморшки', 'seasons', false, null),
  ('winter_honey', 'Зимові опеньки', 'seasons', false, null),
];

List<CabinetShelf> _cabinetShelves() {
  List<TrophyShelfItem> of(Set<String> groups) => [
        for (final t in _trophyDemo)
          if (groups.contains(t.$3)) (id: t.$1, title: t.$2, earned: t.$4, progressLabel: t.$5, onTap: null),
      ];
  return [
    (label: 'ЗНАХІДКИ Й СЕЗОНИ', items: of({'finds', 'species', 'seasons'})),
    (label: 'ПОХОДИ, ДРУЗІ Й ЗНАННЯ', items: of({'hikes', 'friends', 'knowledge'})),
  ];
}

Widget _cabinetPage(List<CabinetShelf> shelves, {bool lit = false, String id = 'shelf_birch'}) => Scaffold(
      backgroundColor: lit ? const Color(0xFF0E120F) : AppTheme.backgroundColor,
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TrophyCabinet(
            style: CabinetStyle.shop(id),
            lit: lit,
            shelves: shelves,
            header: const Row(
              children: [
                Icon(Icons.emoji_events_rounded, size: 20, color: Color(0xFFF9C66B)),
                SizedBox(width: 6),
                Expanded(
                  child: Text('Трофеї',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: AppTheme.backgroundColor)),
                ),
                Text('5 з 24', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFF9C66B))),
              ],
            ),
          ),
        ],
      ),
    );

Map<String, dynamic> _trophiesFull() => {
      'trophies': [
        for (final t in _trophyDemo)
          {
            'id': t.$1, 'title': t.$2, 'group': t.$3, 'tier': 'bronze', 'tier_label': 'Бронза', 'how_label': '',
            'earned': t.$4, 'earned_at': t.$4 ? '2026-09-10T08:00:00Z' : null, 'progress_label': t.$5,
            'progress': 0.3, 'soon': false,
          },
      ],
      'earned_count': 5,
      'total': 24,
      'new_labels': [],
    };

/// Картка товару поверх магазину, як її відкриває дотик по товару.
Widget _itemSheetPage(String id) {
  final shop = ShopOverview.fromJson(_shopArt());
  final shelf = shop.shelves.firstWhere((s) => s.items.any((i) => i.id == id));
  return Scaffold(
    backgroundColor: const Color(0xFF8C8A80),
    body: Align(
      alignment: Alignment.bottomCenter,
      child: Material(
        color: AppTheme.backgroundColor,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        child: ShopItemSheet(shop: shop, shelf: shelf, item: shelf.items.firstWhere((i) => i.id == id)),
      ),
    ),
  );
}

Map<String, dynamic> _shopArt() => shopJson(balance: 140, groups: [
      {
        'kind': 'profile_bg',
        'title': 'Фон профілю',
        'hint': 'Шапка вашого профілю. Рамка рівня лишається за рівень',
        'items': [
          item('bg_birch_grove', 'Березовий гай', 60, owned: true, equipped: true, available: false, status: 'Вибрано'),
          item('bg_pine_forest', 'Сосновий бір', 60),
          item('bg_misty_morning', 'Туманний ранок', 90),
          item('bg_mushroom_meadow', 'Грибна галявина', 120),
          item('bg_fireflies', 'Нічні світлячки', 150, status: 'Бракує 10 спор'),
          item('bg_autumn', 'Золота осінь', 100, available: false, status: 'У продажу: вересень–листопад', season: 'вересень–листопад'),
          item('bg_winter', 'Зимовий ліс', 100),
          item('bg_spring', 'Весняні зморшки', 100, available: false, status: 'У продажу: березень–травень', season: 'березень–травень'),
        ],
      },
      {
        'kind': 'trophy_shelf',
        'title': 'Поличка трофеїв',
        'hint': 'На чому стоять ваші медальйони',
        'items': [item('shelf_oak', 'Темний дуб', 60), item('shelf_pine', 'Соснова поличка', 60), item('shelf_stone', "Кам'яна поличка", 60)],
      },
      {
        'kind': 'pick_marker',
        'title': 'Значок моїх точок',
        'hint': 'Бачите ви й друзі, з якими ви поділилися точкою. Публічні точки — стандартні',
        'items': [
          item('marker_porcini', 'Білий гриб', 50, owned: true, equipped: true, available: false, status: 'Вибрано'),
          item('marker_red', 'Червоний гриб', 30),
          item('marker_blue', 'Синій гриб', 30),
          item('marker_chanterelle', 'Лисичка', 50),
          item('marker_gold', 'Золотий гриб', 80),
        ],
      },
      {
        'kind': 'share_card',
        'title': 'Листівки «Поділитися»',
        'hint': 'Рамка листівки прогнозу, якою ви ділитеся',
        'items': [item('card_forest', 'Лісова', 40), item('card_autumn', 'Осіння', 40), item('card_winter', 'Зимова', 40)],
      },
    ]);

List<Override> _invite(String? equipped) => [
      myInviteProvider.overrideWith((ref) async => MyInvite.fromJson(inviteJson())),
      meProvider.overrideWith(() => FakeMe(Me.fromJson({...registered(), if (equipped != null) 'equipped': {'share_card': equipped}}))),
      shopProvider.overrideWith((ref) => Stream.value(ShopOverview.fromJson(shopJson(groups: [
            {
              'kind': 'share_card',
              'title': 'Листівки',
              'items': [item('card_forest', 'Лісова', 40, owned: true), item('card_winter', 'Зимова', 40), item('card_autumn', 'Осіння', 40)],
            },
          ])))),
    ];

/// Вітрина: телефон уже дозволив сповіщення й місцезнаходження.
class _GalleryDevice extends DevicePermissions {
  const _GalleryDevice();

  @override
  Future<Access> pushAccess() async => Access.granted;

  @override
  Future<Access> locationAccess() async => Access.granted;
}

/// Прогноз по днях зі сценами погоди — для знімка вкладки «Прогноз».
Map<String, dynamic> _richDays() {
  final j = daysJson();
  const scenes = ['rain', 'partly_cloudy', 'sunny'];
  final days = [
    for (final (i, d) in (j['days'] as List).cast<Map<String, dynamic>>().indexed)
      <String, dynamic>{
        ...d,
        'weather': <String, dynamic>{
          ...(d['weather'] as Map),
          'scene': scenes[i % 3],
          'scene_label': ['Дощ', 'Мінлива хмарність', 'Сонячно'][i % 3],
          'sprouts': 'few',
          'temp_label': '+9…+16°',
          'verdict_label': 'Ґрунт вологий після дощів — добре для грибів',
          'verdict_tone': 'good',
        },
      },
  ];
  return {...j, 'days': days};
}
