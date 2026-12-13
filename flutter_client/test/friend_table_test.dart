import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_client/data/models/guardian.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/friends_repository.dart';
import 'package:flutter_client/data/repositories/guardian_repository.dart';
import 'package:flutter_client/data/repositories/picks_repository.dart';
import 'package:flutter_client/features/friends/friend_profile_screen.dart';
import 'package:flutter_client/features/friends/friend_table.dart';
import 'package:flutter_client/features/profile/profile_cabin.dart' show CabinTag;
import 'package:flutter_client/features/profile/profile_hero.dart' show LevelBadge;
import 'package:flutter_client/features/profile/user_avatar.dart';

import 'data/fake_adapter.dart';
import 'friends_test.dart' show act, card, petroId;

/// Стіл у хатинці друга (PO 2026-12-13): поділитися точкою, Наглядач, груповий похід («скоро»), подарунки.
void main() {
  late List<({String path, Map<String, dynamic> body})> posted;

  GuardianPerson person(String status) =>
      GuardianPerson.fromJson({'id': petroId, 'handle': 'Петро', 'avatar': {'kind': 'preset', 'id': 'tracker_03'}, 'status': status});

  Widget app({required String relation, GuardianOverview? guardian, List<Map<String, dynamic>> picks = const []}) {
    posted = [];
    final (api, _) = makeClient((r) {
      if (r.method == 'POST') {
        final body = (r.data is String ? jsonDecode(r.data as String) : r.data) as Map<String, dynamic>;
        posted.add((path: r.path, body: body));
        if (r.path.contains('/shares')) return const FakeResponse(200, {'data': {'label': 'Бачить 1 друг'}});
        return const FakeResponse(200, {'data': {'done_label': 'Прохання надіслано'}});
      }
      if (r.path.endsWith('/v1-picks/map')) return FakeResponse(200, {'data': {'points': picks, 'truncated': false}});
      return FakeResponse(200, {
        'data': {
          'profile': {
            ...card(petroId, 'Петро', relation, [act('remove', 'Видалити з друзів', 'menu', 'Видалити?')],
                label: relation == 'friends' ? 'У друзях' : null),
            'is_me': false,
            'trophies': const [],
          },
        },
      });
    });
    return ProviderScope(
      overrides: [
        friendsRepositoryProvider.overrideWithValue(FriendsRepository(api)),
        guardianRepositoryProvider.overrideWithValue(GuardianRepository(api)),
        picksRepositoryProvider.overrideWithValue(PicksRepository(api, uploads: Dio())),
        guardianProvider.overrideWith((ref) async => guardian ?? const GuardianOverview()),
      ],
      child: const MaterialApp(home: FriendProfileScreen(userId: petroId)),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tapObject(WidgetTester tester, String key) async {
    await tester.scrollUntilVisible(find.byKey(ValueKey(key)), 300, scrollable: find.byType(Scrollable).first);
    await tester.pump();
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pump(const Duration(milliseconds: 800));
    await settle(tester);
  }

  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(412, 900) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  testWidgets('друг: на столі точка, Наглядач, похід «скоро» й подарунки; фото по центру', (tester) async {
    tall(tester);
    await tester.pumpWidget(app(relation: 'friends'));
    await settle(tester);
    for (final k in ['friend-share-pick', 'friend-guardian', 'friend-trip', 'friend-gifts']) {
      await tester.scrollUntilVisible(find.byKey(ValueKey(k)), 300, scrollable: find.byType(Scrollable).first);
      expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
    }
    // шахові місця по центру стільниці: симетрично відносно середини
    final xs = [for (final k in ['friend-share-pick', 'friend-guardian', 'friend-trip', 'friend-gifts']) tester.getCenter(find.byKey(ValueKey(k))).dx];
    expect((xs.first + xs.last) / 2, closeTo(206, 2));
    // підписи лежать рівно, паралельно краю стільниці; бирки одного ряду — на одній висоті
    final tags = find.descendant(of: find.byKey(const ValueKey('profile-cabin')), matching: find.byType(CabinTag));
    expect(tags, findsNWidgets(4));
    for (final t in tester.widgetList<CabinTag>(tags)) {
      expect(t.tilt, 0);
    }
    // нижній край бирок одного ряду — на одній лінії (±1 px: довгий підпис трохи зменшується)
    final bottoms = [for (final e in tags.evaluate()) tester.getRect(find.byWidget(e.widget)).bottom]..sort();
    expect(bottoms[1] - bottoms[0], lessThan(1.5));
    expect(bottoms[3] - bottoms[2], lessThan(1.5));
    expect(bottoms[2] - bottoms[1], greaterThan(10));
    await tester.scrollUntilVisible(find.byKey(const ValueKey('friend-profile')), -300, scrollable: find.byType(Scrollable).first);
    expect(tester.getCenter(find.ancestor(of: find.byType(LevelBadge), matching: find.byType(Wrap)).first).dx, closeTo(206, 1));
    expect(tester.getCenter(find.byType(UserAvatar).first).dx, closeTo(206, 1));
  });

  testWidgets('не друг: лише шапка й шафа трофеїв, без хатинки', (tester) async {
    tall(tester);
    await tester.pumpWidget(app(relation: 'none'));
    await settle(tester);
    expect(find.byKey(const ValueKey('friend-profile')), findsOneWidget);
    expect(find.byKey(const ValueKey('friend-trophies')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-cabin')), findsNothing);
    for (final k in ['friend-share-pick', 'friend-guardian', 'friend-trip', 'friend-gifts']) {
      expect(find.byKey(ValueKey(k)), findsNothing, reason: k);
    }
  });

  testWidgets('поділитися точкою: лише власні приватні, вибір → share з цим другом', (tester) async {
    tall(tester);
    Map<String, dynamic> pick(String id, {bool mine = true, String visibility = 'private', String? sharedFrom}) => {
          'id': id, 'lat': 50.1, 'lng': 30.2, 'is_exact': true, 'is_mine': mine, 'visibility': visibility,
          'name_label': 'Білий $id', 'status_label': 'Вчора', 'marker_color': '#8B4513', 'shared_from_label': sharedFrom,
        };
    await tester.pumpWidget(app(relation: 'friends', picks: [
      pick('p1'),
      pick('p2', visibility: 'public'),
      pick('p3', mine: false, visibility: 'public'),
      pick('p4', mine: false, sharedFrom: 'Від @Ірина'),
    ]));
    await settle(tester);
    await tapObject(tester, 'friend-share-pick');
    expect(find.byKey(const ValueKey('friend-share-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('friend-share-p1')), findsOneWidget);
    for (final id in ['p2', 'p3', 'p4']) {
      expect(find.byKey(ValueKey('friend-share-$id')), findsNothing, reason: id);
    }
    await tester.tap(find.byKey(const ValueKey('friend-share-p1')));
    await settle(tester);
    expect(posted.single.path, endsWith('/v1-picks/p1/shares'));
    expect(posted.single.body, {'friend_ids': [petroId]});
    expect(find.text('Бачить 1 друг'), findsOneWidget);
  });

  testWidgets('поділитися точкою: немає приватних — підказка, без запиту', (tester) async {
    tall(tester);
    await tester.pumpWidget(app(relation: 'friends'));
    await settle(tester);
    await tapObject(tester, 'friend-share-pick');
    expect(find.byKey(const ValueKey('friend-share-empty')), findsOneWidget);
    expect(posted, isEmpty);
  });

  testWidgets('Наглядач: підтвердження → invite; уже Наглядач чи запит надіслано — без запиту', (tester) async {
    tall(tester);
    await tester.pumpWidget(app(relation: 'friends'));
    await settle(tester);
    await tapObject(tester, 'friend-guardian');
    expect(find.text('Попросити @Петро бути вашим Наглядачем?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('friend-guardian-confirm')));
    await settle(tester);
    expect(posted.single.body, {'action': 'invite', 'user_id': petroId});

    for (final (status, text) in [('accepted', '@Петро — ваш Наглядач'), ('pending', 'Прохання вже надіслано — @Петро підтвердить у застосунку')]) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app(relation: 'friends', guardian: GuardianOverview(guardians: [person(status)])));
      await settle(tester);
      await tapObject(tester, 'friend-guardian');
      expect(find.byKey(const ValueKey('friend-guardian-dialog')), findsNothing);
      expect(find.text(text), findsOneWidget);
      expect(posted, isEmpty);
    }
  });

  test('стан Наглядача', () {
    expect(guardianStateFor(null, petroId), GuardianState.none);
    expect(guardianStateFor(GuardianOverview(guardians: [person('pending')]), petroId), GuardianState.pending);
    expect(guardianStateFor(GuardianOverview(guardians: [person('accepted')]), petroId), GuardianState.accepted);
    expect(guardianStateFor(GuardianOverview(invites: [person('pending')]), petroId), GuardianState.asksMe);
  });
}
