import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/profile/profile_header.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'profile_test.dart' show registered;
import 'data/models_test.dart' show meJson;

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  final json = {
    ...registered(),
    'is_pro': true,
    'features': ['analysis_pro', 'badge_premium'],
  };
  test(
    'badge depends on fresh server status, not guest, rank, or saved profile',
    () {
      expect(Me.fromJson(json).showProBadge, isTrue);
      expect(
        Me.fromJson({...json, 'features': <String>[]}).showProBadge,
        isFalse,
      );
      expect(Me.fromJson(json, fromCache: true).showProBadge, isFalse);
      expect(
        Me.fromJson({...json, 'is_pro': false, 'rating': 9000}).showProBadge,
        isFalse,
      );
      expect(Me.fromJson({...json, 'is_guest': true}).showProBadge, isFalse);
      expect(Me.fromJson(meJson()).showProBadge, isFalse);
    },
  );

  testWidgets(
    'profile shows and removes the golden badge when server state changes',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var me = Me.fromJson(json);
      late StateSetter setProfile;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ownedProfileBgsProvider.overrideWith((ref) async => []),
            sporesProvider.overrideWith(
              (ref) async => SporesOverview(balance: 0, balanceLabel: '0 спор'),
            ),
          ],
          child: MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                setProfile = setState;
                return Scaffold(
                  body: SizedBox(
                    height: 254,
                    child: MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: const TextScaler.linear(2)),
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.3,
                        child: ProfileHeader(
                          me: me,
                          t: 0,
                          shrinkOffset: 0,
                          topPadding: 0,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('profile-pro-badge')), findsOneWidget);
      expect(tester.takeException(), isNull);
      setProfile(() => me = Me.fromJson({...json, 'is_pro': false}));
      await tester.pump();
      expect(find.byKey(const ValueKey('profile-pro-badge')), findsNothing);
      setProfile(() => me = Me.fromJson(json, fromCache: true));
      await tester.pump();
      expect(find.byKey(const ValueKey('profile-pro-badge')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
