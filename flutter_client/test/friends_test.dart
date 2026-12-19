import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/friends.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/friends_repository.dart';
import 'package:flutter_client/features/friends/friend_profile_screen.dart';
import 'package:flutter_client/features/friends/friends_porch.dart' show FriendsPorch, porchClock;
import 'package:flutter_client/features/friends/friends_screen.dart';
import 'package:flutter_client/features/friends/invite_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_client/features/cat/cat_clip.dart';
import 'package:flutter_client/features/cat/cat_life.dart';
import 'package:flutter_client/features/cat/cat_stage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'data/fake_adapter.dart';
import 'profile_test.dart' show FakeMe, registered;
import 'safety_test.dart' show frames, phone;

const petroId = '22222222-2222-4222-8222-222222222222';
const irynaId = '44444444-4444-4444-8444-444444444444';

Map<String, dynamic> card(String id, String handle, String relation, List<Map<String, dynamic>> actions, {String? label}) => {
      'id': id,
      'handle': handle,
      'name': handle,
      'avatar': {'kind': 'preset', 'id': 'tracker_03'},
      'level': {'id': 'tracker', 'label': 'Слідопит'},
      'relation': relation,
      'relation_label': label,
      'actions': actions,
    };

Map<String, dynamic> act(String id, String label, String style, [String? confirm]) =>
    {'id': id, 'label': label, 'style': style, 'confirm_label': confirm};

final report = act('report', 'Поскаржитися', 'menu');
final block = act('block', 'Заблокувати', 'danger', 'Заблокувати @Петро?');

void main() {
  // кіт (PO 2026-12-17) — один на весь застосунок; у тесті — свій, з нерухомим часом
  const catNow = 1797000000000;
  late CatLife catLife;
  setUp(() {
    catLife = CatLife(now: () => catNow, seed: 1);
    CatLife.debugInstance = catLife;
  });
  tearDown(() => CatLife.debugInstance = null);
  test('FriendCard: кнопки й меню розділено за style із сервера', () {
    final c = FriendCard.fromJson(card(irynaId, 'Ірина', 'incoming', [act('accept', 'Прийняти', 'primary'), act('decline', 'Відхилити', 'secondary'), report, block]));
    expect(c.buttons.map((a) => a.id), ['accept', 'decline']);
    expect(c.menu.map((a) => a.id), ['report', 'block']);
    expect(c.avatar.asset, 'assets/avatars/tracker_03.webp');
  });

  late FakeAdapter adapter;
  late List<Map<String, dynamic>> posted;

  Widget app(Widget home, {double bottomInset = 0, bool guestUser = false}) {
    posted = [];
    final (api, a) = makeClient((r) {
      if (r.method == 'PUT') return const FakeResponse(200, {'data': {'registered': true}});
      if (r.method == 'POST') {
        final body = (r.data is String ? jsonDecode(r.data as String) : r.data) as Map<String, dynamic>;
        posted.add(body);
        final relation = body['action'] == 'accept' ? 'friends' : body['action'] == 'request' ? 'outgoing' : 'none';
        return FakeResponse(200, {
          'data': {
            'user': card(body['user_id'] as String, body['user_id'] == petroId ? 'Петро' : 'Ірина', relation,
                relation == 'outgoing' ? [act('cancel', 'Скасувати запит', 'secondary'), report, block] : [act('remove', 'Видалити з друзів', 'menu', 'Видалити?'), report, block],
                label: relation == 'outgoing' ? 'Запит надіслано' : null),
            'done_label': relation == 'friends' ? 'Тепер ви друзі' : 'Запит надіслано',
          },
        });
      }
      final q = r.queryParameters;
      if (q['q'] != null) {
        return FakeResponse(200, {
          'data': {
            'results': [card(petroId, 'Петро', 'none', [act('request', 'Додати в друзі', 'primary'), report, block])],
            'hint_label': null,
          },
        });
      }
      if (q['user'] != null) {
        return FakeResponse(200, {
          'data': {
            'profile': {
              ...card(petroId, 'Петро', 'friends', [act('remove', 'Видалити з друзів', 'menu', 'Видалити @Петро з друзів?'), report, block], label: 'У друзях'),
              'is_me': false,
              'trophies': [
                {'id': 'first_hike', 'title': 'Перший похід', 'group': 'hikes', 'earned_at': '2026-10-01T08:00:00Z'},
                {'id': 'first_find', 'title': 'Перша знахідка', 'group': 'finds', 'earned_at': '2026-09-10T08:00:00Z'},
              ],
            },
          },
        });
      }
      return FakeResponse(200, {
        'data': {
          'friends': [card(petroId, 'Петро', 'friends', [act('remove', 'Видалити з друзів', 'menu', 'Видалити?'), report, block], label: 'У друзях')],
          'incoming': [card(irynaId, 'Ірина', 'incoming', [act('accept', 'Прийняти', 'primary'), act('decline', 'Відхилити', 'secondary'), report, block], label: 'Хоче додати вас у друзі')],
          'outgoing': [],
          'blocked': [],
          'counts': {'friends': 1, 'incoming': 1},
          'limits': {'max_friends': 200, 'label': 'До 200 друзів'},
        },
      });
    });
    adapter = a;
    return ProviderScope(
      overrides: [
        friendsRepositoryProvider.overrideWithValue(FriendsRepository(api)),
        friendsProvider.overrideWith((ref) => ref.watch(friendsRepositoryProvider).overview()),
        // акаунт — у гостя кота немає
        meProvider.overrideWith(() => FakeMe(Me.fromJson({...registered(), if (guestUser) 'is_guest': true}))),
      ],
      child: MaterialApp(
        // навігаційна панель застосунку над вмістом (Scaffold з extendBody дає вмісту такий відступ)
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(padding: MediaQuery.of(context).padding.copyWith(bottom: bottomInset)),
          child: child!,
        ),
        home: home,
      ),
    );
  }

  testWidgets('Друзі — ґанок: лист у скриньці, «Прийняти» з панелі скриньки — дія на сервер і список оновлюється', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(const FriendsScreen()));
    await frames(tester);
    expect(find.byKey(const ValueKey('porch-door')), findsOneWidget);
    // вхідний запит — відкрита скринька з биркою «1» і записка на дошках; друзі — нижче на дошках
    expect(find.descendant(of: find.byKey(const ValueKey('porch-incoming-count')), matching: find.text('1')), findsOneWidget);
    // друзі — лише з кухлів (PO 2026-12-15): біля кухлів бирка з кількістю, списку під ґанком немає
    expect(find.descendant(of: find.byKey(const ValueKey('porch-friends-count')), matching: find.text('1')), findsOneWidget);
    expect(find.text('@Петро'), findsNothing);
    expect(find.text('@Ірина'), findsNothing, reason: 'вхідні — у скриньці');
    expect(find.byKey(const ValueKey('porch-chest')), findsNothing, reason: 'заблокованих немає — скрині немає');

    await tester.tap(find.byKey(const ValueKey('porch-mailbox')));
    await frames(tester);
    expect(find.byKey(const ValueKey('friends-incoming')), findsOneWidget);
    expect(find.text('Запити в друзі · 1'), findsOneWidget);
    expect(find.text('Хоче додати вас у друзі'), findsOneWidget);

    final before = adapter.requests.where((r) => r.method == 'GET').length;
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('friend-$irynaId')), matching: find.byKey(const ValueKey('friend-action-accept'))));
    await frames(tester);
    expect(posted.single, {'action': 'accept', 'user_id': irynaId});
    expect(find.text('Тепер ви друзі'), findsOneWidget);
    expect(adapter.requests.where((r) => r.method == 'GET').length, greaterThan(before)); // перечитали список
  });

  testWidgets('Друзі — ґанок: кухлі відкривають «Мої друзі»; вміст панелі не ховається під навігаційною панеллю', (tester) async {
    phone(tester);
    const nav = 96.0;
    await tester.pumpWidget(app(const FriendsScreen(), bottomInset: nav));
    await frames(tester);
    expect(find.bySemanticsLabel('Кухлі: мої друзі · 1'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('porch-mugs')));
    await frames(tester);
    expect(find.byKey(const ValueKey('friends-mine')), findsOneWidget);
    expect(find.text('Мої друзі · 1'), findsOneWidget);
    expect(find.text('@Петро'), findsOneWidget);
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(tester.getRect(find.text('До 200 друзів')).bottom, lessThanOrEqualTo(screen.height - nav), reason: 'підпис над навігаційною панеллю');
    // ґанок під дошками: підлога тягнеться до низу екрана
    expect(tester.getRect(find.byKey(const ValueKey('porch-floor'), skipOffstage: false)).bottom, closeTo(screen.height, 1));
    // панель у стилі хатинки відкривається до столу: кухлі й книга гостей лишаються видно над нею
    final sheet = tester.getRect(find.byKey(const ValueKey('cabin-sheet')));
    expect(sheet.top, greaterThanOrEqualTo(tester.getRect(find.byKey(const ValueKey('porch-mugs'))).bottom - 12));
    expect(sheet.top, greaterThan(screen.height * 0.4));
  });

  testWidgets('Друзі — ґанок: двері відчиняються й відкривають «Запросити друга»', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(const FriendsScreen()));
    await frames(tester);
    expect(porchClock.isRunning, isTrue, reason: 'пара над кухлями жива, поки ґанок на екрані');
    await tester.tap(find.byKey(const ValueKey('porch-door')));
    await frames(tester);
    expect(find.byType(InviteScreen), findsOneWidget);
    expect(porchClock.isRunning, isFalse, reason: 'поверх відкрито інший екран — ґанок не малює кадрів');
    expect(find.text('Запросити друга'), findsWidgets);
  });

  // Регресія: удень (без світлячків) сцена ґанку під стріхою стискалась до нуля — речі не реагували на дотик.
  for (final (part, hour) in [('день', 12), ('вечір', 19), ('ніч', 2)]) {
    testWidgets('Друзі — ґанок ($part): сцена на всю ширину, двері реагують на дотик', (tester) async {
      phone(tester);
      await tester.pumpWidget(app(FriendsScreen(clock: () => DateTime(2026, 12, 15, hour))));
      await frames(tester);
      final porch = tester.getSize(find.byType(FriendsPorch));
      expect(porch.width, tester.view.physicalSize.width / tester.view.devicePixelRatio);
      await tester.tap(find.byKey(const ValueKey('porch-door')));
      await frames(tester);
      expect(find.byType(InviteScreen), findsOneWidget);
    });
  }

  testWidgets('Друзі — ґанок: книга гостей → пошук за ніком → «Додати в друзі» → «Запит надіслано»', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(const FriendsScreen()));
    await frames(tester);
    await tester.tap(find.byKey(const ValueKey('porch-guestbook')));
    await frames(tester);
    expect(find.byKey(const ValueKey('friends-search-sheet')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('friends-search')), '@пет');
    await tester.pump(const Duration(milliseconds: 400));
    await frames(tester);
    final search = adapter.requests.lastWhere((r) => r.queryParameters['q'] != null);
    expect(search.queryParameters['q'], '@пет');
    expect(find.text('Пошук: @пет'), findsOneWidget);

    await tester.tap(find.descendant(of: find.byKey(const ValueKey('friends-search-sheet')), matching: find.byKey(const ValueKey('friend-action-request'))));
    await frames(tester);
    expect(posted.single['action'], 'request');
    expect(find.text('Запит надіслано'), findsWidgets);
    expect(find.byKey(const ValueKey('friend-action-cancel')), findsOneWidget);
  });

  testWidgets('Друзі — ґанок: мотузка без надісланих — підказка; вказівник — походи скоро; речі мають підписи', (tester) async {
    phone(tester);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(app(const FriendsScreen()));
    await frames(tester);
    expect(find.bySemanticsLabel('Двері: запросити друга'), findsOneWidget);
    expect(find.bySemanticsLabel('Книга гостей: знайти друга за @ніком'), findsOneWidget);
    expect(find.bySemanticsLabel('Мапа: точки від друзів'), findsOneWidget);
    expect(find.bySemanticsLabel('Поштова скринька: нових запитів 1'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('porch-letters')));
    await frames(tester);
    expect(find.byKey(const ValueKey('friends-outgoing-empty')), findsOneWidget);
    await tester.tapAt(const Offset(20, 40)); // закрити панель
    await frames(tester);

    await tester.tap(find.byKey(const ValueKey('porch-signpost')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Групові походи з друзями — скоро'), findsOneWidget);
    expect(posted, isEmpty);
    semantics.dispose();
  });

  testWidgets('Друзі — ґанок: кіт, коли він тут, спить на килимку; три дотики будять (подарунок — як у профілі)', (tester) async {
    phone(tester);
    catLife.debugSleepIn(CatRoom.porch, at: catNow);
    await tester.pumpWidget(app(const FriendsScreen()));
    await frames(tester);
    final stage = tester.widget<CabinCatStage>(find.byType(CabinCatStage));
    expect(stage.onWake, isNotNull, reason: 'подарунок можна знайти й на ґанку');
    final cat = tester.state<CabinCatStageState>(find.byType(CabinCatStage));
    expect(cat.pose!.clip, CatClipId.sleep);
    final box = tester.renderObject<RenderBox>(find.byType(CabinCatStage));
    // спить ліворуч — на килимку перед дверима
    expect(cat.sleepingBody()!.center.dx, lessThan(box.size.width * 0.45));
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(box.localToGlobal(cat.sleepingBody()!.center));
      await tester.pump();
    }
    expect(catLife.stepAt(catNow).clip, CatClipId.wake, reason: 'прокинувся');
    expect(posted, isEmpty, reason: 'дотики до кота — не дії з друзями');
  });

  testWidgets('Друзі — ґанок: у гостя кота немає зовсім', (tester) async {
    phone(tester);
    catLife.debugSleepIn(CatRoom.porch, at: catNow);
    await tester.pumpWidget(app(const FriendsScreen(), guestUser: true));
    await frames(tester);
    expect(find.byType(CabinCatStage), findsNothing);
  });

  testWidgets('Друзі — ґанок: кіт в іншій кімнаті — на ґанку його немає; у профілі друга кота немає', (tester) async {
    phone(tester);
    catLife.debugSleepIn(CatRoom.library, at: catNow);
    await tester.pumpWidget(app(const FriendsScreen()));
    await frames(tester);
    expect(tester.state<CabinCatStageState>(find.byType(CabinCatStage)).pose, isNull);
    await tester.pumpWidget(const SizedBox());
    catLife.debugSleepIn(CatRoom.profile, at: catNow);
    await tester.pumpWidget(app(const FriendProfileScreen(userId: petroId)));
    await frames(tester);
    expect(find.byType(CabinCatStage), findsNothing);
  });

  testWidgets('Профіль друга: лише аватар із рівнем, трофеї й подарунки — без балів і друзів; «Видалити з друзів» — після підтвердження', (tester) async {
    await tester.pumpWidget(app(const FriendProfileScreen(userId: petroId)));
    await frames(tester);
    expect(find.text('@Петро'), findsWidgets);
    expect(find.text('Слідопит'), findsOneWidget);
    expect(find.text('У друзях'), findsOneWidget);
    final scroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('trophy-first_find')), 200, scrollable: scroll);
    expect(find.byKey(const ValueKey('friend-trophies')), findsOneWidget);
    // лише полиці з отриманими трофеями (PO 2026-12-06)
    expect(find.text('ЗНАХІДКИ Й СЕЗОНИ'), findsOneWidget);
    expect(find.text('ПОХОДИ, ДРУЗІ Й ЗНАННЯ'), findsOneWidget);
    // трофеї — у шафі «Хатинки грибника», як у власному профілі (PO 2026-12-13): без кнопки налаштувань шафи,
    // на столі лише подарунок; жодних кнопок власного профілю
    expect(find.byKey(const ValueKey('profile-cabin')), findsOneWidget);
    expect(find.byKey(const ValueKey('cabinet-settings-button')), findsNothing);
    for (final k in ['profile-shop', 'profile-friends', 'profile-shared-picks', 'profile-learn', 'profile-settings']) {
      expect(find.byKey(ValueKey(k)), findsNothing, reason: k);
    }
    await tester.scrollUntilVisible(find.byKey(const ValueKey('friend-gifts')), 200, scrollable: scroll);
    await tester.ensureVisible(find.byKey(const ValueKey('friend-gifts')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('friend-gifts')));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Подарунки від друзів — скоро'), findsOneWidget);
    expect(posted, isEmpty);
    expect(find.textContaining('бал'), findsNothing);
    expect(find.textContaining(RegExp(r'\d+ друз')), findsNothing);
    await tester.scrollUntilVisible(find.text('У друзях'), -200, scrollable: scroll);

    await tester.tap(find.byKey(const ValueKey('profile-menu')));
    await frames(tester);
    await tester.tap(find.text('Видалити з друзів'));
    await frames(tester);
    expect(find.text('Видалити @Петро з друзів?'), findsOneWidget);
    await tester.tap(find.text('Скасувати'));
    await frames(tester);
    expect(posted, isEmpty);
  });

  testWidgets('Скарга: без причини не надіслати; з причиною — report + block', (tester) async {
    await tester.pumpWidget(app(const FriendProfileScreen(userId: petroId)));
    await frames(tester);
    await tester.tap(find.byKey(const ValueKey('profile-menu')));
    await frames(tester);
    await tester.tap(find.text('Поскаржитися'));
    await frames(tester);
    final send = find.byKey(const ValueKey('report-send'));
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('report-spam')));
    await tester.pump();
    await tester.tap(send);
    await frames(tester);
    expect(posted.single['action'], 'report');
    expect(posted.single['reason'], 'spam');
    expect(posted.single['block'], true);
  });
}
