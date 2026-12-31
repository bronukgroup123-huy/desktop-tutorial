import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/app_theme.dart';
import '../../core/supabase_config.dart';
import '../../core/auth_errors.dart';
import '../../data/providers.dart';
import 'billing.dart';
import 'pro_providers.dart';
import 'revenuecat_store.dart' show isStagingBillingBuild;

// A push can leave routeInformationProvider at the shell location. Reserve the
// route until its Future completes (including synchronous repeated taps).
final _openPaywalls = Expando<Object>();

bool _isForeground(BuildContext context) {
  if (!context.mounted || !TickerMode.valuesOf(context).enabled) return false;
  final root = Navigator.maybeOf(context, rootNavigator: true);
  if (root == null) return false;
  // Shell branches have their own Navigator. A branch route can be current
  // even while a root SOS dialog covers it; require every ancestor route too.
  var current = context;
  while (true) {
    final route = ModalRoute.of(current);
    final navigator = route?.navigator;
    if (route == null || !route.isCurrent || navigator == null) return false;
    if (identical(navigator, root)) return true;
    final parent = navigator.context;
    if (identical(parent, current)) return false;
    current = parent;
  }
}

/// Екран, з якого показали підказку, вже закрито. На оплату ведемо, лише якщо на всіх видимих рівнях відкрито
/// звичайні сторінки застосунку: діалог, аркуш, SOS чи «Додому», відкриті зверху, важливіші.
bool _onlyPagesOpen(GoRouter router) {
  final root = router.routerDelegate.navigatorKey.currentState;
  if (root == null || !root.mounted) return false;
  var clear = true;
  void check(NavigatorState navigator) {
    if (!TickerMode.valuesOf(navigator.context).enabled) return; // вкладка, якої не видно
    Route<dynamic>? top;
    navigator.popUntil((route) {
      top = route;
      return true; // лише дивимось, нічого не закриваємо
    });
    if (top?.settings is! Page) clear = false;
  }

  void visit(Element e) {
    if (!clear) return;
    if (e is StatefulElement && e.state is NavigatorState) check(e.state as NavigatorState);
    e.visitChildElements(visit);
  }

  visit(root.context as Element);
  return clear;
}

/// Закрита функція: коротке повідомлення, а не екран зі списком (рішення власника 2026-12-31).
/// Повний список — лише в «Профіль → Підписка Pro» або за власним натисканням «Докладніше».
void showProHint(BuildContext context, String message) {
  if (!_isForeground(context)) return;
  final router = GoRouter.maybeOf(context);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: const ValueKey('pro-hint'),
        content: Text(message),
        backgroundColor: AppTheme.darkGreen,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 4),
        persist: false, // з кнопкою Flutter інакше тримає повідомлення, доки його не закриють
        action: router == null
            ? null
            : SnackBarAction(
                label: 'Докладніше',
                textColor: Colors.white,
                // Поки повідомлення висіло, поверх могли відкрити інше (зокрема SOS) — тоді не заважаємо.
                onPressed: () {
                  if (context.mounted ? _isForeground(context) : _onlyPagesOpen(router)) _pushPro(router);
                },
              ),
      ),
    );
}

/// Екран «Підписка Pro»: лише коли людина сама його відкрила.
void openPro(BuildContext context, [String? reason]) {
  if (!_isForeground(context)) return;
  final router = GoRouter.maybeOf(context);
  if (router != null) _pushPro(router, reason);
}

void _pushPro(GoRouter router, [String? reason]) {
  bool hasPaywall() => router.routerDelegate.currentConfiguration.matches
      .any((match) => match.matchedLocation == '/pro');
  if (_openPaywalls[router] != null || hasPaywall()) return;
  final ticket = Object();
  _openPaywalls[router] = ticket;
  final original = router.routerDelegate.currentConfiguration;
  late void Function() routeChanged;
  void release() {
    if (!identical(_openPaywalls[router], ticket)) return;
    _openPaywalls[router] = null;
    router.routerDelegate.removeListener(routeChanged);
  }

  // A redirect/go can replace an imperative route without a normal pop.
  // Release a reservation abandoned by a routing change; a late completion
  // must never release the reservation for a newer screen.
  routeChanged = () {
    if (!identical(router.routerDelegate.currentConfiguration, original) &&
        !hasPaywall()) { release(); }
  };
  router.routerDelegate.addListener(routeChanged);
  try {
    unawaited(router.push<void>(
      Uri(path: '/pro', queryParameters: reason == null ? null : {'reason': reason}).toString(),
    ).whenComplete(release));
  } catch (_) {
    release();
    rethrow;
  }
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!hasPaywall()) { release(); }
  });
}

final returnToProProvider = StateProvider<bool>((_) => false);

class ProScreen extends ConsumerStatefulWidget {
  const ProScreen({super.key, this.reason});
  final String? reason;
  @override
  ConsumerState<ProScreen> createState() => _ProScreenState();
}

class _ProScreenState extends ConsumerState<ProScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !ref.read(authRepositoryProvider).isGuest) {
        ref.read(returnToProProvider.notifier).state = false;
      }
    });
  }

  List<ProOffer> offers = [];
  String? message;
  bool loading = false;
  String? offeredTo;
  String? attemptedFor;
  Future<void> _offers() async {
    if (loading) return;
    setState(() => loading = true);
    final auth = ref.read(authRepositoryProvider);
    final owner = auth.userId;
    final guard = ref.read(apiClientProvider).captureSessionGuard();
    try {
      final result = await ref.read(billingCoordinatorProvider).loadOffers();
      guard();
      if (mounted && owner == auth.userId) {
        setState(() {
          offers = result;
          offeredTo = owner;
          message = result.isEmpty ? 'Тарифи наразі недоступні.' : null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => message = 'Не вдалося завантажити тарифи Google Play.');
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _act(Future<PurchaseOutcome> Function() action) async {
    final auth = ref.read(authRepositoryProvider), owner = auth.userId;
    final guard = ref.read(apiClientProvider).captureSessionGuard();
    try {
      final result = await action();
      guard();
      if (!mounted || owner != auth.userId) return;
      setState(() {
        if (result == PurchaseOutcome.unavailable ||
            result == PurchaseOutcome.failed ||
            result == PurchaseOutcome.notFound ||
            result == PurchaseOutcome.foreign) {
          offers = [];
          attemptedFor = null;
        }
        message = switch (result) {
          PurchaseOutcome.completed => 'Pro підтверджено сервером.',
          PurchaseOutcome.cancelled => 'Ви скасували покупку.',
          PurchaseOutcome.failed =>
            'Не вдалося здійснити оплату. Перевірте спосіб оплати й спробуйте ще раз.',
          PurchaseOutcome.notFound =>
            'Підтвердженої покупки ще немає. Якщо вже сплатили, зверніться до підтримки.',
          PurchaseOutcome.foreign =>
            'Покупка належить іншому акаунту. Увійдіть у початковий профіль або зверніться до підтримки.',
          PurchaseOutcome.unavailable =>
            'Магазин недоступний або ціна змінилась. Оновіть тарифи.',
          _ => 'Підтверджуємо покупку. Не сплачуйте повторно.',
        };
      });
      ref.invalidate(billingStatusProvider);
      ref.invalidate(billingPendingProvider);
    } catch (_) {
      if (mounted && owner == auth.userId) {
        setState(
          () => message =
              'Не вдалося завершити перевірку. Спробуйте пізніше, не повторюйте оплату.',
        );
      }
      if (mounted) ref.invalidate(billingPendingProvider);
    }
  }

  Future<void> _link() async {
    ref.read(returnToProProvider.notifier).state = true;
    try {
      await ref
          .read(authRepositoryProvider)
          .linkGoogle(redirectTo: SupabaseConfig.authRedirectUrl);
    } catch (e) {
      if (mounted) _authError(e);
    }
  }

  Future<void> _authError(Object e) async {
    if (!mounted) return;
    if (!isIdentityTaken(e)) {
      setState(
        () => message = authErrorMessage(e, action: 'увійти через Google'),
      );
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Цей Google уже має профіль'),
        content: const Text(
          'Оплата буде прив’язана до того профілю. Гостьові точки й ділянки не перенесуться. Увійти в нього?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Увійти'),
          ),
        ],
      ),
    );
    if (yes == true && mounted) {
      try {
        await ref
            .read(authRepositoryProvider)
            .signInWithGoogle(redirectTo: SupabaseConfig.authRedirectUrl);
      } catch (e) {
        if (mounted) {
          setState(
            () => message = authErrorMessage(e, action: 'увійти через Google'),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(billingStatusProvider);
    final pending = ref.watch(billingPendingProvider);
    final coordinator = ref.watch(billingCoordinatorProvider);
    final auth = ref.read(authRepositoryProvider);
    ref.listen(authStateProvider, (_, next) {
      if (next.error != null) unawaited(_authError(next.error!));
      final id = next.valueOrNull?.session?.user.id;
      if ((offeredTo != null && offeredTo != id) ||
          (attemptedFor != null && attemptedFor != id)) {
        setState(() {
          offers = [];
          message = null;
          offeredTo = null;
          attemptedFor = null;
        });
      }
    });
    final s = status.isLoading ? null : status.valueOrNull;
    final isPending = pending.valueOrNull == true;
    final busy = coordinator.busy || loading;
    final owner = auth.userId;
    if (s != null &&
        s.canBuy &&
        coordinator.allowsStore(s) &&
        coordinator.store.available &&
        legalConfigured &&
        pending.hasValue &&
        !isPending &&
        !busy &&
        owner != null &&
        attemptedFor != owner) {
      attemptedFor = owner;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(authRepositoryProvider).userId == owner) {
          unawaited(_offers());
        }
      });
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Грибний Радар Pro')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (widget.reason != null && widget.reason!.isNotEmpty)
              Text(
                widget.reason!,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            const SizedBox(height: 12),
            if (status.isLoading && s == null)
              const Center(child: CircularProgressIndicator()),
            if (status.hasError) ...[
              const Text('Не вдалося отримати стан з сервера.'),
              TextButton(
                onPressed: () => ref.invalidate(billingStatusProvider),
                child: const Text('Повторити'),
              ),
            ],
            if (s != null) ...[
              Text(
                s.isPro ? 'Ваш Pro активний' : 'Можливості Pro',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              for (final benefit in s.benefits)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.check_circle_outline),
                  title: Text(benefit),
                ),
              if (s.isPro) ...[
                Text(
                  s.source == 'rating'
                      ? 'Pro за рівнем «Грибний Майстер»'
                      : s.source == 'support'
                      ? 'Доступ від підтримки'
                      : 'Підписка Google Play',
                ),
                if (s.validUntil != null)
                  Text(
                    'Діє до ${MaterialLocalizations.of(context).formatMediumDate(s.validUntil!.toLocal())}',
                  ),
                if (s.source == 'revenuecat')
                  Text(
                    s.willRenew
                        ? 'Автопродовження увімкнено'
                        : 'Автопродовження вимкнено',
                  ),
              ],
              if (!s.registered) ...[
                const Text(
                  'Купити Pro можна тільки в зареєстрованому акаунті. Ваші гостьові дані залишаться при прив’язці входу.',
                ),
                FilledButton(
                  onPressed: busy ? null : _link,
                  child: const Text('Увійдіть, щоб купити'),
                ),
              ] else ...[
                if (!coordinator.store.available)
                  const Text('Купити можна у версії з Google Play.'),
                if (isStagingBillingBuild)
                  const Text(
                    'Тестова збірка. Тільки тестовий спосіб оплати Google Play. Не оплачуйте реальною карткою.',
                  ),
                if (!coordinator.allowsStore(s))
                  const Text('Магазин недоступний у цьому середовищі.'),
                if (!s.salesEnabled) const Text('Нові покупки зараз вимкнено.'),
                if (!legalConfigured)
                  const Text('Покупки ще не готові до запуску.'),
                if (s.state == 'account_hold' || s.state == 'paused')
                  const Text(
                    'Підписку призупинено. Перевірте її стан у Google Play, не оформлюйте повторну оплату.',
                  ),
                if (isPending || s.checking || s.state == 'pending') ...[
                  const Text('Підтверджуємо покупку. Не оплачуйте повторно.'),
                  FilledButton(
                    onPressed: busy ? null : () => _act(coordinator.resume),
                    child: const Text('Перевірити покупку'),
                  ),
                ] else if (s.canBuy &&
                    coordinator.allowsStore(s) &&
                    coordinator.store.available &&
                    legalConfigured &&
                    pending.hasValue) ...[
                  if (offers.isEmpty)
                    FilledButton(
                      onPressed: busy ? null : _offers,
                      child: const Text('Показати ціни Google Play'),
                    ),
                  if (offeredTo == auth.userId)
                    for (final offer in offers)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                offer.label,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              Text(
                                offer.price,
                                style: Theme.of(
                                  context,
                                ).textTheme.headlineSmall,
                              ),
                              Text(
                                'Строк: ${offer.period}. ${offer.renews ? 'Автоматично продовжується; скасуйте в Google Play до наступного списання.' : 'Без автоматичного продовження.'}',
                              ),
                              FilledButton(
                                onPressed: busy
                                    ? null
                                    : () => _act(() => coordinator.buy(offer)),
                                child: Text('Купити за ${offer.price}'),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
                if (coordinator.store.available && coordinator.allowsStore(s))
                  TextButton(
                    onPressed: busy ? null : () => _act(coordinator.restore),
                    child: const Text('Відновити покупку'),
                  ),
                TextButton(
                  onPressed: () => launchUrl(
                    Uri.parse(
                      'https://play.google.com/store/account/subscriptions',
                    ),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('Керувати підпискою'),
                ),
              ],
              if (legalUrl(proTermsUrl) != null)
                TextButton(
                  onPressed: () => launchUrl(
                    legalUrl(proTermsUrl)!,
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('Умови користування'),
                ),
              if (legalUrl(proPrivacyUrl) != null)
                TextButton(
                  onPressed: () => launchUrl(
                    legalUrl(proPrivacyUrl)!,
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('Політика приватності'),
                ),
            ],
            if (busy) const LinearProgressIndicator(),
            if (message != null)
              Semantics(liveRegion: true, child: Text(message!)),
          ],
        ),
      ),
    );
  }
}
