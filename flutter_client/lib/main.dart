import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:flutter_client/core/android_auth_storage.dart';
import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/supabase_config.dart';
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/local/local_store.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/auth/auth_screen.dart';
import 'package:flutter_client/features/auth/region_selection_screen.dart';
import 'package:flutter_client/features/auth/terms_screen.dart';
import 'package:flutter_client/features/catalog/catalog_detail_screen.dart';
import 'package:flutter_client/features/forecast/forecast_screen.dart';
import 'package:flutter_client/features/map/map_screen.dart';
import 'package:flutter_client/features/map/map_preload.dart';
import 'package:flutter_client/features/navigation/main_navigation_screen.dart';
import 'package:flutter_client/features/navigation/nav_bar_style.dart';
import 'package:flutter_client/features/profile/profile_screen.dart';
import 'package:flutter_client/features/profile/profile_setup_screen.dart';
import 'package:flutter_client/features/rewards/reward_feed.dart';
import 'package:flutter_client/features/rewards/reward_fx.dart';
import 'package:flutter_client/features/recognize/recognize_screen.dart';
import 'package:flutter_client/features/safety/safety_screen.dart';
import 'package:flutter_client/features/splash/splash_screen.dart';
import 'package:flutter_client/core/push.dart';
import 'package:flutter_client/features/profile/app_prefs.dart';
import 'package:flutter_client/core/perf_lab.dart';
import 'package:flutter_client/features/pro/pro_screen.dart';
import 'package:flutter_client/features/pro/pro_providers.dart';

// ─── Маршрути ───────────────────────────────────────────────────────────────

abstract final class Routes {
  static const auth = '/';
  static const splash = '/splash';
  static const onboarding = '/onboarding';
  static const map = '/map';
}

const _shellPrefixes = ['/forecast', '/map', '/recognize', '/safety', '/profile', '/catalog', '/pro'];

/// Куди вести користувача. Чиста функція — тестується без UI.
///
/// Рішення про онбординг приймає сервер (`onboarding.next_step`), клієнт лише
/// виконує його (Thin Client). Область обирається на вкладці «Карта» (ADR-016 §16.4,
/// PO 2026-12-06): без неї карта показує вибір області, решта вкладок — підказку.
String? resolveRedirect({
  required bool authLoading,
  required bool signedIn,
  required AsyncValue<Me?> me,
  required String location,
}) {
  if (authLoading) return location == Routes.splash ? null : Routes.splash;
  if (!signedIn) return location == Routes.auth ? null : Routes.auth;

  // Профіль ще вантажиться або впав із помилкою — splash показує стан і «Повторити».
  final profile = me.valueOrNull;
  if (profile == null) return location == Routes.splash ? null : Routes.splash;

  if (!profile.onboarding.isComplete) {
    return location == Routes.onboarding ? null : Routes.onboarding;
  }

  final inShell = _shellPrefixes.any(location.startsWith);
  return inShell ? null : Routes.map;
}

/// Перебудовує редірект GoRouter при зміні сесії або профілю.
class _RouterRefresh extends ChangeNotifier {
  _RouterRefresh(Ref ref) {
    ref.listen(authStateProvider, (_, __) => notifyListeners());
    ref.listen(meProvider, (_, __) => notifyListeners());
  }
}

final goRouterProvider = Provider<GoRouter>((ref) {
  final profileStack = ref.watch(profileStackObserverProvider);
  final recognizeStack = ref.watch(recognizeStackObserverProvider);
  final safetyStack = ref.watch(safetyStackObserverProvider);
  final forecastStack = ref.watch(forecastStackObserverProvider);
  final refresh = _RouterRefresh(ref);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: Routes.splash,
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authStateProvider);
      final profile = ref.read(meProvider).valueOrNull;
      if (ref.read(authRepositoryProvider).isSignedIn && state.matchedLocation == Routes.onboarding && profile?.onboarding.isComplete == true &&
          ref.read(returnToProProvider)) {
        return '/pro';
      }
      return resolveRedirect(
        authLoading: auth.isLoading && !auth.hasValue,
        signedIn: ref.read(authRepositoryProvider).isSignedIn,
        me: ref.read(meProvider),
        location: state.matchedLocation,
      );
    },
    routes: [
      GoRoute(path: Routes.auth, builder: (c, s) => const AuthScreen()),
      GoRoute(path: Routes.splash, builder: (c, s) => const SplashScreen()),
      // Крок онбордингу вирішує сервер: область і згода → (після входу) ім'я й нік.
      GoRoute(path: Routes.onboarding, builder: (c, s) => const _OnboardingStepScreen()),
      GoRoute(path: '/pro', builder: (c, s) => ProScreen(reason: s.uri.queryParameters['reason'])),
      // Картка виду в довіднику — поверх вкладок (з «Розпізнати» і з «Як відрізнити» у прогнозі).
      GoRoute(
        path: '/catalog/:id',
        builder: (c, s) => CatalogDetailScreen(speciesId: s.pathParameters['id']!, focus: s.uri.queryParameters['focus']),
      ),
      StatefulShellRoute(
        builder: (context, state, shell) => MainNavigationScreen(navigationShell: shell),
        navigatorContainerBuilder: tabBranches,
        branches: [
          // Спостерігач глибини — лісова підстилка просвічує крізь панель лише на самій вкладці (UI-048).
          StatefulShellBranch(
            observers: [forecastStack],
            routes: [GoRoute(path: '/forecast', builder: (c, s) => const ForecastScreen())],
          ),
          // Карта запускається заздалегідь, у фоні (PO 2026-12-20) — відкривається одразу.
          StatefulShellBranch(
            preload: true,
            routes: [GoRoute(path: Routes.map, builder: (c, s) => const MapPreloadGate(child: MapScreen()))],
          ),
          // Спостерігач глибини — мох просвічує крізь панель лише на самій вкладці (PO 2026-12-20).
          StatefulShellBranch(
            observers: [recognizeStack],
            routes: [GoRoute(path: '/recognize', builder: (c, s) => const RecognizeScreen())],
          ),
          StatefulShellBranch(observers: [safetyStack], routes: [GoRoute(path: '/safety', builder: (c, s) => const SafetyScreen())]),
          // Спостерігач глибини — щоб хатинка просвічувала крізь навігаційну панель лише на самій вкладці.
          StatefulShellBranch(
            observers: [profileStack],
            routes: [GoRoute(path: '/profile', builder: (c, s) => const ProfileScreen())],
          ),
        ],
      ),
    ],
  );
});

// ─── Запуск ─────────────────────────────────────────────────────────────────

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Картини хатинки, ґанку, крамниці — великі; із запасом у кеші вони не декодуються наново при кожному
  // поверненні на вкладку (типово 100 МБ — замало для всіх кімнат, PERF PO 2026-12-15).
  PaintingBinding.instance.imageCache.maximumSizeBytes = 200 << 20;
  // Шрифт підписів карти (SIL OFL 1.1) — у «Ліцензії бібліотек» поряд із пакетами.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
        ['Noto Sans (підписи карти)'], await rootBundle.loadString('assets/map/glyphs/noto_sans_regular/LICENSE.txt'));
    // Шрифти інтерфейсу, вбудовані в застосунок (UI-004).
    yield LicenseEntryWithLineBreaks(['Inter'], await rootBundle.loadString('assets/fonts/OFL-Inter.txt'));
    yield LicenseEntryWithLineBreaks(['Merriweather'], await rootBundle.loadString('assets/fonts/OFL-Merriweather.txt'));
    yield LicenseEntryWithLineBreaks(['Old Standard TT'], await rootBundle.loadString('assets/fonts/OFL-OldStandard.txt'));
    yield LicenseEntryWithLineBreaks(['Lobster'], await rootBundle.loadString('assets/fonts/OFL-Lobster.txt'));
    yield LicenseEntryWithLineBreaks(['Caveat'], await rootBundle.loadString('assets/fonts/OFL-Caveat.txt'));
  });

  if (!SupabaseConfig.isConfigured) {
    runApp(const _MisconfiguredApp());
    return;
  }

  try {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.publishableKey,
      authOptions: await authOptionsForPlatform(SupabaseConfig.url),
    );
  } on AndroidAuthStorageException {
    runApp(const _MisconfiguredApp(
      message: 'Не вдалося відкрити захищене сховище входу. '
          'Закрийте застосунок і відкрийте його знову. Не очищайте його дані.',
    ));
    return;
  }

  // Сповіщення «Почалась хвиля»: Firebase — лише якщо налаштований у збірці (не блокує запуск).
  unawaited(PushService.init());

  final support = (await getApplicationSupportDirectory()).path;
  final store = LocalStore(Directory('$support/offline_cache'));
  await adoptLegacyPrivateData(store, Directory('$support/recognitions'),
      sessionUserId: Supabase.instance.client.auth.currentSession?.user.id);

  runApp(ProviderScope(
    overrides: [localStoreProvider.overrideWithValue(store)],
    child: const MyApp(),
  ));
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // лабораторія продуктивності (прихований розділ налаштувань): графік кадрів поверх екрана
    ref.listen(proRequiredProvider, (_, next) {
      final event = next.valueOrNull;
      if (event == null) return;
      final (reason, guard) = event;
      try { guard(); } catch (_) { return; }
      final router = ref.read(goRouterProvider);
      if (router.routeInformationProvider.value.uri.path != '/pro') {
        router.push(Uri(path: '/pro', queryParameters: {'reason': reason}).toString());
      }
    });
    return PerfLabBuilder(builder: (context, lab) => MaterialApp.router(
      title: 'Грибний Радар',
      debugShowCheckedModeBanner: false,
      showPerformanceOverlay: lab.overlay,
      theme: AppTheme.lightTheme,
      routerConfig: ref.watch(goRouterProvider),
      // нарахування спор і балів — монетки й краплі над усім застосунком
      // «Менше анімації» з налаштувань (PO 2026-12-19) — так само, як вимкнена анімація в телефоні
      builder: (context, child) =>
          ReduceMotionScope(child: ProBillingWatcher(child: RewardFeedWatcher(child: RewardFxLayer(child: child ?? const SizedBox.shrink())))),
    ));
  }
}

/// Помилка конфігурації або недоступного сховища до запуску застосунку.
class _MisconfiguredApp extends StatelessWidget {
  const _MisconfiguredApp({
    this.message = 'Не задано SUPABASE_URL / SUPABASE_PUBLISHABLE_KEY.\n'
        'Запустіть: flutter run --dart-define-from-file=.env',
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(message, textAlign: TextAlign.center),
          ),
        ),
      ),
    );
  }
}

/// Екран кроку онбордингу за `onboarding.next_step` з сервера.
class _OnboardingStepScreen extends ConsumerWidget {
  const _OnboardingStepScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final step = ref.watch(meProvider.select((m) => m.valueOrNull?.onboarding.nextStep));
    return switch (step) {
      OnboardingStep.profile => const ProfileSetupScreen(),
      // Старий сервер ще може прислати select_region — лишаємо колишній екран.
      OnboardingStep.selectRegion => const RegionSelectionScreen(),
      _ => const TermsScreen(),
    };
  }
}
