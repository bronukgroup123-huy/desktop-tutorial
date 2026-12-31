import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/models/avatars.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/models/trophies.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/me_repository.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/repositories/shop_repository.dart';
import 'package:flutter_client/core/ui.dart' show PaperInk;
import 'package:flutter_client/features/navigation/nav_bar_style.dart' show kSeeThroughRoute;
import 'package:flutter_client/features/learn/learn_screen.dart' show LearnScreen;
import 'package:flutter_client/features/profile/avatar_picker_screen.dart';
import 'package:flutter_client/features/profile/profile_header.dart';
import 'package:flutter_client/features/profile/profile_hero.dart';
import 'package:flutter_client/features/profile/profile_screen.dart';
import 'package:flutter_client/features/profile/settings_screen.dart';
import 'package:flutter_client/features/profile/profile_setup_screen.dart';
import 'package:flutter_client/features/profile/user_avatar.dart';
import 'package:flutter_client/features/shop/shop_widgets.dart' show PineFrame, SporeCoin;
import 'package:flutter_client/features/shop/spores_screen.dart' show SporesScreen;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException, AuthState;
import 'package:google_fonts/google_fonts.dart';

import 'data/fake_adapter.dart';
import 'data/models_test.dart' show meJson;
import 'safety_test.dart' show frames;
import 'support/account.dart';
import 'support/memory_store.dart';

/// Вертикальна прокрутка вкладки «Профіль» (усередині є горизонтальний ряд трофеїв).
final profileScroll = find.descendant(of: find.byKey(const ValueKey('profile-list')), matching: find.byType(Scrollable)).first;

/// Прокрутка екрана «Налаштування».
final settingsScroll = find.descendant(of: find.byKey(const ValueKey('settings-list')), matching: find.byType(Scrollable)).first;

/// Відкрити «Налаштування» кнопкою внизу профілю.
Future<void> openSettings(WidgetTester tester) async {
  await tester.scrollUntilVisible(find.byKey(const ValueKey('profile-settings')), 300, scrollable: profileScroll);
  await tester.ensureVisible(find.byKey(const ValueKey('profile-settings')));
  await frames(tester);
  await tester.tap(find.byKey(const ValueKey('profile-settings')));
  await frames(tester);
  expect(find.byType(ProfileSettingsScreen), findsOneWidget);
}

Map<String, dynamic> registered({String? handle = 'Олена_лісова', bool handleAllowed = true}) => {
      ...meJson(region: {'id': 1, 'slug': 'zhytomyrska', 'name': 'Житомирська область'}),
      'is_guest': false,
      'name': 'Олена Лісова',
      'handle': handle,
      'avatar': {'kind': 'preset', 'id': 'tracker_02'},
      'rating': 120,
      'total_verified_picks': 7,
      'level': {'id': 'tracker', 'label': 'Слідопит', 'from': 51, 'to': 200, 'next_label': 'Лісовик', 'progress_label': '120 балів · ще 81 бал до рівня «Лісовик»'},
      'handle_change': {'allowed': handleAllowed, 'reason_label': handleAllowed ? 'Нік можна змінити раз на 30 днів' : 'Нік можна буде змінити з 10.12.2026'},
    };

class FakeMe extends MeNotifier {
  FakeMe(this.me);
  final Me me;
  final calls = <String>[];

  @override
  Future<Me?> build() async => me;

  @override
  Future<void> updateIdentity({required String name, required String handle}) async => calls.add('identity:$name:$handle');

  @override
  Future<void> deleteAccount() async => calls.add('delete');

  @override
  Future<void> setAvatar(String id) async => calls.add('avatar:$id');

  @override
  Future<void> refresh() async => calls.add('refresh');
}

/// Вибір аватара, як віддає сервер (скорочено): «Слідопит» — два рівні відкриті.
Map<String, dynamic> avatarsJson({bool canChange = true}) {
  Map<String, dynamic> g(String level, String label, bool open, List<String> ids) => {
        'level': level, 'label': label, 'open': open,
        'lock_label': open ? null : 'Відкриється на рівні «$label»',
        'avatars': [for (final id in ids) {'id': id, 'title': 'Гриб $id', 'role': 'Роль $id', 'open': open}],
      };
  return {
    'current': {'kind': 'preset', 'id': 'tracker_02'},
    'can_change': canChange,
    'reason_label': canChange ? null : 'Змінити аватар можна після входу через Google',
    'groups': [
      g('traveler', 'Мандрівник', true, ['traveler_01', 'traveler_02']),
      g('tracker', 'Слідопит', true, ['tracker_01', 'tracker_02']),
      g('keeper', 'Хранитель лісу', false, ['keeper_01']),
    ],
  };
}

/// Трофеї, як віддає сервер (скорочено).
/// Куплені фони профілю (у застосунку — з магазину): біля фото в шапці.
const ownedBgs = ['bg_fireflies', 'bg_birch_grove', 'bg_pine_forest', 'bg_autumn', 'bg_winter'];

Map<String, dynamic> trophiesJson() => {
      'trophies': [
        {'id': 'first_find', 'title': 'Перша знахідка', 'tier': 'bronze', 'tier_label': 'Бронза', 'how_label': 'Перша підтверджена знахідка — тук-тук із фото, знятим на місці', 'earned': true, 'earned_at': '2026-09-10T08:00:00Z', 'progress_label': null, 'progress': 1, 'soon': false},
        {'id': 'basket', 'title': 'Грибний кошик', 'tier': 'silver', 'tier_label': 'Срібло', 'how_label': '10 підтверджених знахідок', 'earned': false, 'earned_at': null, 'progress_label': '7 з 10', 'progress': 0.7, 'soon': false},
        {'id': 'mycologist', 'title': 'Грибознавець', 'tier': 'gold', 'tier_label': 'Золото', 'how_label': 'Отримати сертифікат знань — скласти всі тести', 'earned': false, 'earned_at': null, 'progress_label': null, 'progress': 0, 'soon': true},
      ],
      'earned_count': 1,
      'total': 24,
      'new_labels': [],
    };

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('Профіль із сервера: нік, аватар, рівень, крок «profile»', () {
    final me = Me.fromJson(registered());
    expect([me.handle, me.avatar.id, me.level!.label], ['Олена_лісова', 'tracker_02', 'Слідопит']);
    expect(me.level!.progress(120), closeTo((120 - 51) / 150, 1e-9));
    expect(Me.fromJson(meJson(nextStep: 'profile')).onboarding.nextStep, OnboardingStep.profile);
    expect(Me.fromJson(meJson()).avatar.id, 'traveler_01'); // старий сервер без аватара — перший «Мандрівник»
  });

  test('profile header rebuild decisions: identical snapshots vs visible changes', () {
    ProfileHeaderDelegate header(Map<String, dynamic> json, {double padding = 12}) =>
        ProfileHeaderDelegate(me: Me.fromJson(json), topPadding: padding);
    final first = header(registered());
    final identical = [
      for (var i = 0; i < 3; i++) header(registered()),
    ];
    final unchangedRebuilds = identical.where((h) => h.shouldRebuild(first)).length;
    debugPrint('Profile header rebuild decisions for three identical snapshots: $unchangedRebuilds');
    expect(unchangedRebuilds, 0);
    for (final fields in [
      {'id': 'another-account'},
      {'rating': 121},
      {'total_verified_picks': 8},
      {'name': 'Інше ім’я'},
      {'avatar': {'kind': 'preset', 'id': 'tracker_01'}},
      {'equipped': {'profile_bg': 'bg_pine_forest'}},
      {'is_pro': true, 'features': ['badge_premium']},
      {'level': {...registered()['level'] as Map<String, dynamic>, 'progress_label': 'оновлено'}},
    ]) {
      expect(header({...registered(), ...fields}).shouldRebuild(first), isTrue, reason: '$fields');
    }
    expect(header(registered(), padding: 20).shouldRebuild(first), isTrue);
  });

  late FakeMe fake;
  late MemoryStore localStore;
  late List<String> checked;
  var available = true;
  var canChangeAvatar = true;

  int? sporesBalance = 135;

  Widget app(Widget home, Map<String, dynamic> me, {Stream<AuthState>? auth}) {
    fake = FakeMe(Me.fromJson(me));
    checked = [];
    final (api, _) = makeClient((r) {
      checked.add(r.queryParameters['check_handle'] as String);
      return FakeResponse(200, {
        'data': {'handle': r.queryParameters['check_handle'], 'available': available, 'reason': available ? null : 'Нік @грибник уже зайнятий'},
      });
    });
    return ProviderScope(
      overrides: [
        meProvider.overrideWith(() => fake),
        localStoreProvider.overrideWithValue(localStore = MemoryStore()),
        accountOwnerProvider.overrideWith(TestOwner.new),
        meRepositoryProvider.overrideWithValue(MeRepository(api)),
        trophiesProvider.overrideWith((ref) async => TrophiesOverview.fromJson(trophiesJson())),
        avatarChoicesProvider.overrideWith((ref) async => AvatarChoices.fromJson(avatarsJson(canChange: canChangeAvatar))),
        ownedProfileBgsProvider.overrideWith((ref) async => ownedBgs),
        sporesProvider.overrideWith((ref) async =>
            sporesBalance == null ? throw Exception('offline') : SporesOverview(balance: sporesBalance!, balanceLabel: '$sporesBalance спор')),
        if (auth != null) authStateProvider.overrideWith((ref) => auth),
      ],
      child: MaterialApp(home: home),
    );
  }

  testWidgets('Профіль: шапка — рівень, фото, знахідки, бали й смужка; трофеї; аватар відкриває вибір', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(const ProfileScreen(), registered()));
    await frames(tester);
    // PO 2026-12-12: замість «Профіль» і шестерні — рівень, знахідки й бали; між ними — фото
    expect(find.text('Профіль'), findsNothing);
    expect(find.byKey(const ValueKey('profile-settings-icon')), findsNothing);
    expect(find.text('Слідопит'), findsOneWidget);
    expect(find.text('120 балів · ще 81 бал до рівня «Лісовик»'), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-guest')), findsNothing);
    expect(find.descendant(of: find.byKey(const ValueKey('profile-stats')), matching: find.text('7')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('profile-stats')), matching: find.text('знахідок')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('profile-stats')), matching: find.text('балів')), findsOneWidget);
    final avatar = tester.getRect(find.byType(UserAvatar).first);
    expect(avatar.width, greaterThanOrEqualTo(140), reason: 'фото — якнайбільше');
    expect(tester.getRect(find.byKey(const ValueKey('profile-level'))).center.dx, lessThan(avatar.left), reason: 'рівень — ліворуч від фото');
    expect(tester.getRect(find.byKey(const ValueKey('profile-stats'))).left, greaterThan(avatar.center.dx), reason: 'знахідки й бали — праворуч');
    expect(avatar.center.dx, lessThan(tester.view.physicalSize.width / tester.view.devicePixelRatio / 2), reason: 'фото трохи лівіше центру');
    expect(find.byKey(const ValueKey('profile-season')), findsNothing);
    expect(find.byKey(const ValueKey('profile-trophies')), findsOneWidget);
    // Трофеї з сервера: «1 з 24», прогрес під закритим; дотик — за що й скільки.
    expect(find.text('1 з 24'), findsOneWidget);
    expect(find.text('7 з 10'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('trophy-basket')));
    await frames(tester);
    expect(find.byKey(const ValueKey('trophy-sheet')), findsOneWidget);
    expect(find.text('10 підтверджених знахідок'), findsOneWidget);
    expect(find.text('Срібло'), findsOneWidget);
    await tester.tapAt(const Offset(10, 300));
    await frames(tester);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('profile-gifts')), 300, scrollable: profileScroll);
    expect(find.byKey(const ValueKey('profile-gifts')), findsOneWidget);
    // Область, дані без інтернету й акаунт — не на вкладці, а в «Налаштуваннях».
    expect(find.byKey(const ValueKey('profile-region')), findsNothing);
    expect(find.byKey(const ValueKey('profile-offline')), findsNothing);
    await openSettings(tester);
    // PO 2026-12-18: спокійно — світлий папір на всю ширину, звичайний екран над панеллю (не кімната хатинки)
    expect(find.byKey(const ValueKey('settings-paper')), findsOneWidget);
    expect(ModalRoute.of(tester.element(find.byType(ProfileSettingsScreen)))!.settings.name, isNot(kSeeThroughRoute));
    expect(find.byType(PaperInk), findsOneWidget, reason: 'один матеріал — без окремих записок');
    // іконки — однотонне коричневе чорнило; скільки даних на телефоні — тонка медова смужка
    expect(find.byType(InkStamp), findsWidgets);
    expect(find.byKey(const ValueKey('offline-progress')), findsOneWidget);
    expect(find.text('Житомирська область'), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-offline')), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('profile-delete')), 200, scrollable: settingsScroll);
    expect(find.byKey(const ValueKey('profile-sign-out')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-identity')), findsOneWidget);
    await tester.pageBack();
    await frames(tester);

    await tester.drag(find.byKey(const ValueKey('profile-list')), const Offset(0, 5000));
    await frames(tester);
    await tester.tap(find.byKey(const ValueKey('profile-avatar')));
    await frames(tester);
    expect(find.byType(AvatarPickerScreen), findsOneWidget);
  });

  testWidgets('Бібліотека («Навчання») відкривається кімнатою хатинки: картина просвічує крізь панель (PO 2026-12-17)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(const ProfileScreen(), registered()));
    await frames(tester);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('profile-learn')), 300, scrollable: profileScroll);
    await tester.ensureVisible(find.byKey(const ValueKey('profile-learn')));
    await frames(tester);
    await tester.tap(find.byKey(const ValueKey('profile-learn')));
    await frames(tester);
    expect(find.byType(LearnScreen), findsOneWidget);
    expect(ModalRoute.of(tester.element(find.byType(LearnScreen)))!.settings.name, kSeeThroughRoute);
  });

  testWidgets('Шапка: баланс спор під знахідками й балами, дотик відкриває «Спори»; без балансу — нічого', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(const ProfileScreen(), registered()));
    await frames(tester);
    final chip = find.byKey(const ValueKey('profile-spores'));
    expect(chip, findsOneWidget);
    expect(find.descendant(of: chip, matching: find.text('135')), findsOneWidget);
    expect(find.descendant(of: chip, matching: find.text('спор')), findsOneWidget);
    expect(find.descendant(of: chip, matching: find.byType(SporeCoin)), findsOneWidget);
    final stats = tester.getRect(find.byKey(const ValueKey('profile-stats')));
    final r = tester.getRect(chip);
    expect(r.left >= stats.left - 0.5 && r.right <= stats.right + 0.5, isTrue, reason: 'у стовпчику знахідок і балів');
    expect(r.bottom, lessThan(tester.getRect(find.byKey(const ValueKey('profile-level-plate'))).top), reason: 'над шкалою рівня');
    await tester.tap(chip);
    await frames(tester);
    expect(find.byType(SporesScreen), findsOneWidget);

    sporesBalance = null;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(const ProfileScreen(), registered()));
    await frames(tester);
    expect(find.byKey(const ValueKey('profile-spores')), findsNothing, reason: 'баланс невідомий — не вигадуємо');
    sporesBalance = 135;
  });

  testWidgets('Шапка закріплена: під час гортання фото відходить, тло напівпрозоре, рівень/знахідки/бали/смужка видно', (tester) async {
    tester.view.physicalSize = const Size(1080, 1650); // сторінка з компактною шафою й скринею — коротка: екран нижчий, щоб було що гортати
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(const ProfileScreen(), registered()));
    await frames(tester);
    ProfileHeroBackground bg() =>
        tester.widget<ProfileHeroBackground>(find.descendant(of: find.byKey(const ValueKey('profile-header')), matching: find.byType(ProfileHeroBackground)));

    // тло шапки — стандартний ліс рівня зі спорами, спокійніші кольори (PO 2026-12-12)
    expect(bg().opacity, 1.0, reason: 'угорі сторінки — повне тло');
    expect(bg().muted, isTrue);
    expect(bg().animate, isTrue, reason: 'угорі сторінки спори пливуть');
    expect(bg().image, isNull, reason: 'фон не куплено — стандартний фон рівня');
    final barTop = tester.getRect(find.byKey(const ValueKey('profile-level-plate'))).height;
    expect(find.byKey(const ValueKey('profile-avatar')), findsOneWidget);
    await tester.drag(find.byKey(const ValueKey('profile-list')), const Offset(0, -900));
    await frames(tester);
    expect(find.byKey(const ValueKey('profile-header')), findsOneWidget, reason: 'шапка лишається зверху');
    expect(bg().opacity, closeTo(kProfileHeaderScrolledAlpha, 0.01), reason: 'тло — напівпрозоре, не зникає');
    expect(bg().animate, isTrue, reason: 'спори пливуть і під час гортання (PO 2026-12-14)');
    expect(tester.getRect(find.byKey(const ValueKey('profile-level-plate'))).height, closeTo(barTop, 0.01), reason: 'шкала балів не змінюється');
    expect(find.byKey(const ValueKey('profile-avatar')), findsNothing, reason: 'фото відходить');
    expect(find.byKey(const ValueKey('profile-spores')), findsOneWidget, reason: 'баланс спор видно і в згорнутій шапці');
    for (final k in ['profile-level', 'profile-stats', 'profile-level-bar']) {
      final r = tester.getRect(find.byKey(ValueKey(k)));
      expect(r.top, greaterThanOrEqualTo(0), reason: k);
      expect(r.bottom, lessThan(200), reason: '$k — у закріпленій шапці');
    }
    expect(find.text('Слідопит'), findsOneWidget);
    expect(find.text('120 балів · ще 81 бал до рівня «Лісовик»'), findsOneWidget);
    // без розмиття під шапкою (гальмує кожен кадр)
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('Біля фото — куплені фони (до 4, вибраний серед них); дотик — поставити фон', (tester) async {
    expect(quickProfileBgs(ownedBgs, 'bg_fireflies'), ['bg_fireflies', 'bg_birch_grove', 'bg_pine_forest', 'bg_autumn']);
    expect(quickProfileBgs(ownedBgs, 'bg_winter').last, 'bg_winter', reason: 'вибраний — завжди видно');
    expect(quickProfileBgs(['bg_from_future', 'bg_autumn'], null), ['bg_autumn'], reason: 'без картинки в застосунку — не показуємо');

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final equipCalls = <Object?>[];
    final (shopApi, _) = makeClient((r) {
      if (r.method == 'POST') equipCalls.add(r.data); // GET — баланс спор у шапці
      return const FakeResponse(200, {'data': {'ok': true}});
    });
    fake = FakeMe(Me.fromJson({...registered(), 'equipped': {'profile_bg': 'bg_fireflies'}}));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        meProvider.overrideWith(() => fake),
        trophiesProvider.overrideWith((ref) async => TrophiesOverview.fromJson(trophiesJson())),
        ownedProfileBgsProvider.overrideWith((ref) async => ownedBgs),
        shopRepositoryProvider.overrideWithValue(ShopRepository(shopApi)),
        shopProvider.overrideWith((ref) => const Stream.empty()),
      ],
      child: const MaterialApp(home: ProfileScreen()),
    ));
    await frames(tester);
    for (final id in ['bg_fireflies', 'bg_birch_grove', 'bg_pine_forest', 'bg_autumn']) {
      expect(find.byKey(ValueKey('profile-bg-$id')), findsOneWidget, reason: id);
    }
    expect(find.byKey(const ValueKey('profile-bg-bg_winter')), findsNothing, reason: 'п\'ятий — у магазині');
    expect(find.descendant(of: find.byKey(const ValueKey('profile-bg-bg_fireflies')), matching: find.byKey(const ValueKey('profile-bg-selected'))), findsOneWidget);
    // без рамок (PO 2026-12-12): сама картинка
    expect(find.descendant(of: find.byKey(const ValueKey('profile-bg-bg_autumn')), matching: find.byType(PineFrame)), findsNothing);
    expect(find.descendant(of: find.byKey(const ValueKey('profile-bg-bg_autumn')), matching: find.byKey(const ValueKey('profile-bg-picture'))), findsOneWidget);
    // маленькі рамки — справа від фото, не на ньому й не на знахідках/балах
    final avatar = tester.getRect(find.byType(UserAvatar).first);
    final stats = tester.getRect(find.byKey(const ValueKey('profile-stats')));
    for (final id in ['bg_fireflies', 'bg_birch_grove', 'bg_pine_forest', 'bg_autumn']) {
      final r = tester.getRect(find.byKey(ValueKey('profile-bg-$id')));
      expect(r.overlaps(stats), isFalse, reason: id);
      expect((r.center - avatar.center).distance, greaterThan(avatar.width / 2), reason: '$id — поза фото');
    }

    await tester.tap(find.byKey(const ValueKey('profile-bg-bg_pine_forest')));
    await frames(tester);
    expect(equipCalls.single, {'action': 'equip', 'kind': 'profile_bg', 'item_id': 'bg_pine_forest'});
    expect(fake.calls, contains('refresh'), reason: 'профіль оновлено — новий фон видно');
    // дотик по вже вибраному — нічого не робить
    await tester.tap(find.byKey(const ValueKey('profile-bg-bg_fireflies')));
    await frames(tester);
    expect(equipCalls, hasLength(1));
  });

  testWidgets('Шапка профілю: фон і значок рівня — за рівнем (як рамки аватарів)', (tester) async {
    expect(heroPalette('master').top, isNot(heroPalette('traveler').top));
    expect({for (final l in ['traveler', 'tracker', 'expert', 'forester', 'keeper', 'master']) heroPalette(l).top}.length, 6);
    expect(heroPalette(null).top, heroPalette('traveler').top);
    await tester.pumpWidget(const MaterialApp(home: ProfileHeroBackground(levelId: 'keeper', child: SizedBox(width: 300, height: 300))));
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile spores stop background ticks and resume on return', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: ProfileHeroBackground(levelId: 'keeper', child: SizedBox(width: 300, height: 300)),
    ));
    var steps = 0;
    void count() => steps++;
    profileSporesClock.addListener(count);
    addTearDown(() {
      profileSporesClock.removeListener(count);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    expect(profileSporesClock.isRunning, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 1));
    debugPrint('Profile spores ticks during 1 second paused: $steps');
    expect(steps, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    expect(steps, inInclusiveRange(kSporesFps - 1, kSporesFps + 1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Гість: «Увійти через Google», без видалення акаунта; дані без інтернету — є', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(const ProfileScreen(), meJson(region: {'id': 1, 'slug': 'zhytomyrska', 'name': 'Житомирська область'})));
    await frames(tester);
    expect(find.byKey(const ValueKey('profile-guest')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-google')), findsOneWidget);
    expect(find.textContaining('Apple'), findsNothing);
    expect(find.byKey(const ValueKey('profile-header')), findsNothing);
    // Налаштування є й у гостя: офлайн дані згорнуті під кнопкою; натиснули — список. Акаунта немає.
    await openSettings(tester);
    expect(find.byKey(const ValueKey('data-map')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('profile-offline')));
    await frames(tester);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('data-ai')), 200, scrollable: settingsScroll);
    expect(find.byKey(const ValueKey('data-map')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-delete')), findsNothing);
    expect(find.byKey(const ValueKey('profile-sign-out')), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('settings-version')), 200, scrollable: settingsScroll);
    expect(find.text('Версія локальна'), findsOneWidget);
  });

  testWidgets('Офлайн дані: обидві області залишаються в налаштуваннях після завершення Pro', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(const ProfileSettingsScreen(), {
      ...registered(),
      'is_pro': false,
      'extra_region': {'id':2,'slug':'kyivska','name':'Київська область'},
      'extra_region_active': false,
    }));
    await frames(tester);
    expect(find.textContaining('з 6 на телефоні'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('profile-offline')));
    await frames(tester);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('data-extra-map')), 180, scrollable: settingsScroll);
    expect(find.byKey(const ValueKey('data-extra-map')), findsOneWidget);
    expect(find.text('Офлайн карта: Київська область'), findsOneWidget);
    expect(find.text('Доступна з Pro'), findsOneWidget);
    expect(find.byKey(const ValueKey('data-extra-trails')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Гість: Google уже має свій профіль — пропонуємо увійти в нього, а не мовчимо', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final auth = StreamController<AuthState>();
    addTearDown(auth.close);
    await tester.pumpWidget(app(const ProfileScreen(), meJson(region: {'id': 1, 'slug': 'zhytomyrska', 'name': 'Житомирська область'}), auth: auth.stream));
    await frames(tester);
    auth.addError(const AuthException('Identity is already linked to another user', statusCode: 'identity_already_exists', code: 'server_error'));
    await frames(tester);
    expect(find.byKey(const ValueKey('google-taken')), findsOneWidget);
    expect(find.textContaining('не перенесуться'), findsOneWidget);
    await tester.tap(find.text('Скасувати'));
    await frames(tester);
    expect(find.byKey(const ValueKey('google-taken')), findsNothing);
  });

  testWidgets('Видалити акаунт — лише після підтвердження', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(const ProfileScreen(), registered()));
    await frames(tester);
    await openSettings(tester);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('profile-delete')), 300, scrollable: settingsScroll);
    await tester.ensureVisible(find.byKey(const ValueKey('profile-delete')));
    await frames(tester);
    await tester.tap(find.byKey(const ValueKey('profile-delete')));
    await frames(tester);
    expect(find.byKey(const ValueKey('delete-confirm')), findsOneWidget);
    await tester.tap(find.text('Скасувати'));
    await frames(tester);
    expect(fake.calls, isEmpty);
    await tester.tap(find.byKey(const ValueKey('profile-delete')));
    await frames(tester);
    localStore.data[AccountStore.keyFor(AccountStore.rescueCard, testOwner)] = {'name': 'Олена'};
    await tester.tap(find.byKey(const ValueKey('delete-yes')));
    await frames(tester);
    expect(fake.calls, ['delete']);
    expect(localStore.data.containsKey(AccountStore.keyFor(AccountStore.rescueCard, testOwner)), isFalse, reason: 'медична картка зникла й з телефону');
  });

  testWidgets('Ім\'я й нік: латиниця — підказка одразу; зайнятий — не зберегти; вільний — зберегти', (tester) async {
    available = false;
    await tester.pumpWidget(app(const ProfileSetupScreen(), registered(handle: null)));
    await frames(tester);
    await tester.enterText(find.byKey(const ValueKey('identity-name')), 'Олена Лісова');
    await tester.enterText(find.byKey(const ValueKey('identity-handle')), 'olena');
    await tester.pump();
    expect(find.text('Нік — лише українськими літерами, без латиниці'), findsOneWidget);
    expect(checked, isEmpty); // латиницю на сервер не шлемо

    await tester.enterText(find.byKey(const ValueKey('identity-handle')), 'грибник');
    await tester.pump(const Duration(milliseconds: 500));
    await frames(tester);
    expect(checked, ['грибник']);
    expect(find.text('Нік @грибник уже зайнятий'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('identity-save'))).onPressed, isNull);

    available = true;
    await tester.enterText(find.byKey(const ValueKey('identity-handle')), 'грибник_2');
    await tester.pump(const Duration(milliseconds: 500));
    await frames(tester);
    expect(find.text('Нік вільний'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('identity-save')));
    await frames(tester);
    expect(fake.calls, ['identity:Олена Лісова:грибник_2']);
  });

  testWidgets('Нік змінено нещодавно — поле заблоковане з датою', (tester) async {
    await tester.pumpWidget(app(const EditIdentityScreen(), registered(handleAllowed: false)));
    await frames(tester);
    expect(find.text('Нік можна буде змінити з 10.12.2026'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('identity-handle'))).enabled, isFalse);
  });

  test('Аватар: готовий зі списку; старі наліпки, числові id і default — перший «Мандрівник»', () {
    expect(Avatar.fromJson({'kind': 'preset', 'id': 'keeper_03'}).toJson(), {'kind': 'preset', 'id': 'keeper_03'});
    expect(Avatar.fromJson({'kind': 'custom', 'sticker': 'dizzy'}).id, 'traveler_01');
    expect(Avatar.fromJson({'kind': 'standard', 'id': 3}).id, 'traveler_01');
    expect(Avatar.fromJson({'kind': 'preset', 'id': 'default'}).id, 'traveler_01');
    expect(const Avatar().asset, 'assets/avatars/traveler_01.webp');
  });

  testWidgets('Аватар: картинки, якої ще немає в застосунку, — перший «Мандрівник», без збою', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Center(child: UserAvatar(avatar: Avatar(id: 'not_shipped_yet'), size: 60))));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(Image), findsWidgets);
  });

  testWidgets('Вибір аватара: групи за рівнями, закритий — з причиною і не вибирається; «Зберегти»', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    canChangeAvatar = true;
    await tester.pumpWidget(app(const AvatarPickerScreen(), registered()));
    await frames(tester);
    expect(find.text('Гриб tracker_02'), findsOneWidget); // поточний — у великому перегляді
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('avatar-save'))).onPressed, isNull);
    final list = find.descendant(of: find.byKey(const ValueKey('avatar-list')), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('avatar-keeper_01')), 200, scrollable: list);
    expect(find.text('Відкриється на рівні «Хранитель лісу»'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('avatar-keeper_01')));
    await frames(tester);
    expect(find.text('Гриб keeper_01'), findsNothing); // закритий не вибирається
    await tester.pump(const Duration(seconds: 5));
    await tester.scrollUntilVisible(find.byKey(const ValueKey('avatar-traveler_02')), -200, scrollable: list);
    await tester.tap(find.byKey(const ValueKey('avatar-traveler_02')));
    await frames(tester);
    expect(find.text('Гриб traveler_02'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('avatar-save')));
    await frames(tester);
    expect(fake.calls, ['avatar:traveler_02']);
  });

  testWidgets('Вибір аватара: гість — лише перегляд і причина, без «Зберегти»', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    canChangeAvatar = false;
    await tester.pumpWidget(app(const AvatarPickerScreen(), registered()));
    await frames(tester);
    expect(find.byKey(const ValueKey('avatar-reason')), findsOneWidget);
    expect(find.byKey(const ValueKey('avatar-save')), findsNothing);
    canChangeAvatar = true;
  });
}
