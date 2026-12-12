import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/auth_errors.dart';
import 'package:flutter_client/core/supabase_config.dart';
import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/friends/friends_screen.dart';
import 'package:flutter_client/features/profile/profile_header.dart';
import 'package:flutter_client/features/profile/profile_hero.dart';
import 'package:flutter_client/features/learn/learn_screen.dart';
import 'package:flutter_client/features/picks/shared_picks_screen.dart';
import 'package:flutter_client/features/profile/settings_screen.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart';
import 'package:flutter_client/features/profile/user_avatar.dart';
import 'package:flutter_client/features/shop/shop_screen.dart';
import 'package:flutter_client/features/shop/shop_widgets.dart' show kCrispShadow;
import 'package:flutter_client/core/ui.dart';
import 'package:flutter_client/features/profile/profile_chest.dart';

/// Вкладка «Профіль» (ADR-021 §21.2.1; вигляд — PO 2026-12-12): закріплена шапка ([ProfileHeaderDelegate])
/// (рівень, фото з купленими фонами, знахідки, бали, смужка), вітрина трофеїв, подарунки, друзі й кнопка
/// «Налаштування» (дані без інтернету, область, акаунт). У гостя — «Створіть профіль».
/// Автори й ліцензії фото — на картці виду в Довіднику.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  void _openSettings(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfileSettingsScreen()));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).valueOrNull;
    final guest = me == null || me.isGuest;
    void open(Widget screen) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    final rest = <Widget>[
      const SectionTitle('Ще'),
      const ShopTile(),
      const SizedBox(height: 8),
      AppTile(
        key: const ValueKey('profile-learn'),
        leading: const BrandIcon('learn'),
        title: 'Навчання',
        subtitle: 'Тести знань: бали, рівень «Грибознавець», сертифікат',
        onTap: () => open(const LearnScreen()),
      ),
      const SizedBox(height: 8),
      AppTile(
        key: const ValueKey('profile-settings'),
        leading: const BrandIcon('settings'),
        title: 'Налаштування',
        subtitle: 'Дані без інтернету, область',
        onTap: () => _openSettings(context),
      ),
    ];

    if (guest) {
      return Scaffold(
        appBar: AppBar(title: Text('Профіль', style: AppTheme.appBarTitle), backgroundColor: Colors.transparent, elevation: 0),
        body: ListView(
          key: const ValueKey('profile-list'),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [const _GuestCard(), ...rest],
        ),
      );
    }
    // Закріплена шапка (PO 2026-12-12): рівень, фото з купленими фонами, знахідки, бали й шкала; під час гортання
    // фото відходить, а тло стає напівпрозорим — полиця трофеїв пропливає під шапкою. Під полицею — «Лісова скриня».
    final requests = ref.watch(friendsProvider).valueOrNull?.incoming.length ?? 0;
    return DecoratedBox(
      key: const ValueKey('profile-tab-bg'),
      // «Хатинка грибника» (PO 2026-12-12): стіна зрубу, прив'язана до екрана — шафа й стіл пропливають над нею
      decoration: const BoxDecoration(
        color: kCabinWallColor,
        image: DecorationImage(image: AssetImage(kCabinWall), fit: BoxFit.cover, alignment: Alignment.topCenter),
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: CustomScrollView(
          key: const ValueKey('profile-list'),
          slivers: [
            SliverPersistentHeader(pinned: true, delegate: ProfileHeaderDelegate(me: me, topPadding: MediaQuery.paddingOf(context).top)),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
              sliver: SliverList.list(children: [
                // шафа висить на стіні — чітка тінь на колодах (без розмиття)
                const DecoratedBox(decoration: BoxDecoration(boxShadow: kCrispShadow), child: _TrophiesCard()),
                const SizedBox(height: 16),
                ChestTable(entries: [
                  ChestEntry(
                    key: const ValueKey('profile-shop'),
                    item: ChestItem.shop,
                    label: 'Магазин',
                    semantics: 'Магазин: фони, полички, значки й листівки за спори',
                    onTap: () => open(const ShopScreen()),
                  ),
                  ChestEntry(
                    key: const ValueKey('profile-gifts'),
                    item: ChestItem.gifts,
                    label: 'Подарунки',
                    tag: 'скоро',
                    semantics: 'Подарунки від друзів — скоро',
                    onTap: () => showToast(context, 'Подарунки від друзів з\'являться згодом'),
                  ),
                  ChestEntry(
                    key: const ValueKey('profile-friends'),
                    item: ChestItem.friends,
                    label: 'Друзі',
                    badge: requests,
                    semantics: requests > 0 ? 'Друзі. Нових запитів: $requests' : 'Друзі: пошук за @ніком, запити в друзі',
                    onTap: () => open(const FriendsScreen()),
                  ),
                  ChestEntry(
                    key: const ValueKey('profile-shared-picks'),
                    item: ChestItem.sharedPicks,
                    label: 'Точки від друзів',
                    semantics: 'Точки від друзів: місця, якими з вами поділилися',
                    onTap: () => open(const SharedPicksScreen()),
                  ),
                  ChestEntry(
                    key: const ValueKey('profile-learn'),
                    item: ChestItem.learn,
                    label: 'Навчання',
                    semantics: 'Навчання: тести знань, бали, сертифікат',
                    onTap: () => open(const LearnScreen()),
                  ),
                  ChestEntry(
                    key: const ValueKey('profile-settings'),
                    item: ChestItem.settings,
                    label: 'Налаштування',
                    semantics: 'Налаштування: дані без інтернету, область, акаунт',
                    onTap: () => _openSettings(context),
                  ),
                ]),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// Тло вкладки «Профіль» — стіна зрубу «Хатинки грибника» (PO 2026-12-12); `tool/art/cabin_wall.py`.
const kCabinWall = 'assets/profile/cabin_wall.webp';

/// Колір колод — поки картинка розкодовується.
const kCabinWallColor = Color(0xFFB07A48);

/// Вітрина трофеїв-медальйонів (ADR-021 §21.2.2, §21.10): рахує сервер; дотик — за що й скільки.
class _TrophiesCard extends ConsumerWidget {
  const _TrophiesCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) => ProfileTrophyCabinet(
        key: const ValueKey('profile-trophies'),
        shelfId: ref.watch(meProvider).valueOrNull?.equipped['trophy_shelf'],
        rowHeight: kProfileCabinetRow,
      );
}

/// Гість: що дає акаунт і вхід через Google / Apple (дані гостя переносяться).
class _GuestCard extends ConsumerWidget {
  const _GuestCard();

  Future<void> _google(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(authRepositoryProvider).linkGoogle(redirectTo: kIsWeb ? Uri.base.origin : SupabaseConfig.authRedirectUrl);
    } catch (e) {
      if (context.mounted) showToast(context, authErrorMessage(e, action: 'увійти через Google'), isError: true);
    }
  }

  /// Google уже має свій акаунт: прив'язати до гостя не можна — увійти в той акаунт.
  Future<void> _offerExisting(BuildContext context, WidgetRef ref) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const ValueKey('google-taken'),
        title: const Text('Цей Google уже має профіль'),
        content: const Text(
          'З цим Google-акаунтом ви вже входили раніше. Увійти в той профіль?\n\n'
          'Точки й ділянки, збережені зараз у гостьовому режимі, туди не перенесуться.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Скасувати')),
          FilledButton(key: const ValueKey('google-taken-signin'), onPressed: () => Navigator.of(c).pop(true), child: const Text('Увійти в нього')),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
    try {
      await ref.read(authRepositoryProvider).signInWithGoogle(redirectTo: kIsWeb ? Uri.base.origin : SupabaseConfig.authRedirectUrl);
    } catch (e) {
      if (context.mounted) showToast(context, authErrorMessage(e, action: 'увійти через Google'), isError: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Повернення зі сторінки Google з помилкою приходить у потік стану входу — показати її,
    // а не мовчки лишитися гостем.
    ref.listen(authStateProvider, (_, next) {
      final e = next.error;
      if (e == null || !context.mounted) return;
      if (isIdentityTaken(e)) {
        _offerExisting(context, ref);
      } else {
        showToast(context, authErrorMessage(e, action: 'увійти через Google'), isError: true);
      }
    });
    return ProfileHeroBackground(
      key: const ValueKey('profile-guest'),
      glowCenterY: 0.2,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Перший «Мандрівник» — яким буде аватар після входу.
          const Center(child: UserAvatar(avatar: Avatar(), size: 160)),
          const SizedBox(height: 8),
          Text('Створіть профіль', textAlign: TextAlign.center, style: TextStyle(fontFamily: AppTheme.serif, fontSize: 20, fontWeight: FontWeight.bold, color: heroCream)),
          const SizedBox(height: 10),
          for (final t in const [
            'Ім\'я, нік і свій грибний аватар — 40 героїв за рівнями',
            'Друзі й Наглядач у поході',
            'Рейтинг, рівні, трофеї й публічні точки',
            'Ваші точки й ділянки збережуться',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(children: [
                const Icon(Icons.check_circle_rounded, size: 18, color: heroGold),
                const SizedBox(width: 8),
                Expanded(child: Text(t, style: const TextStyle(color: heroCream))),
              ]),
            ),
          const SizedBox(height: 10),
          FilledButton.icon(
            key: const ValueKey('profile-google'),
            onPressed: () => _google(context, ref),
            icon: const Icon(Icons.g_mobiledata_rounded, size: 28),
            label: const Text('Увійти через Google'),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.accentOrange, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 12)),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('profile-apple'),
            onPressed: () => showToast(context, 'Вхід через Apple — скоро'),
            icon: const Icon(Icons.apple_rounded),
            label: const Text('Увійти через Apple'),
            style: OutlinedButton.styleFrom(foregroundColor: heroCream, side: BorderSide(color: heroCream.withValues(alpha: 0.6))),
          ),
        ],
        ),
      ),
    );
  }
}

