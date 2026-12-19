import 'dart:async';

import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/rewards/reward_fx.dart';

/// Стрічка нарахувань (UI-032, PO 2026-12-16): сервер каже, які спори нараховано, але ще не показано, —
/// застосунок програє монетки й ставить позначку «показано». Так приходять усі нагороди однаково:
/// за перші кроки й нові рівні, подарунок кота, сертифікат, завантаження, а також ті, що нараховано
/// пізніше перевірками (похід, трофей) чи поки застосунок був закритий («поки вас не було»).
///
/// Коли питати: при відкритті й поверненні в застосунок і трохи згодом після дії, за яку може бути
/// нагорода (будь-який змінювальний запит, крім службових). Не частіше, ніж раз на [minGap] без потреби.
class RewardFeedNotifier extends Notifier<void> {
  /// Не частіше без явної причини (запити від походу тощо не повинні засипати сервер).
  static const minGap = Duration(seconds: 15);

  /// Затримка після дії: кілька запитів однієї дії — одна перевірка.
  static const settle = Duration(milliseconds: 900);

  /// Понад стільки нарахувань — одна анімація з сумою «поки вас не було».
  static const mergeAbove = 3;

  /// Службові запити: після них нагород не буває.
  static final _ignored = RegExp(r'^/v1-me/rewards/seen$|^/v1-friends/push$|^/v1-picks/upload-url$|'
      r'^/v1-quiz/questions/|^/v1-quiz/attempts$|^/v1-forecast|^/v1-analysis/feedback$');

  Timer? _timer;
  bool _busy = false;
  bool _again = false;
  DateTime? _last;
  Offset? _from;

  @override
  void build() {
    final sub = ref.watch(apiClientProvider).mutations.listen((path) {
      if (_ignored.hasMatch(path)) return;
      _timer?.cancel();
      _timer = Timer(settle, () => check(force: true));
    });
    ref.onDispose(() {
      sub.cancel();
      _timer?.cancel();
    });
  }

  /// Наступні монетки полетять звідси (кнопка, якою щойно забрали нагороду).
  void from(BuildContext context) => _from = rewardOrigin(context);

  /// Наступні монетки полетять із цієї точки екрана (кіт, що приніс подарунок).
  void fromPoint(Offset global) => _from = global;

  Future<void> check({bool force = false}) async {
    if (_busy) {
      _again = true;
      return;
    }
    final now = clock.now();
    if (!force && _last != null && now.difference(_last!) < minGap) return;
    final me = ref.read(meProvider).valueOrNull;
    if (me == null || me.isGuest) return;
    _busy = true;
    _last = now;
    try {
      final repo = ref.read(meRepositoryProvider);
      final page = await repo.rewardFeed();
      if (page.items.isNotEmpty) {
        for (final b in rewardBursts(page, from: _from)) {
          ref.read(rewardFxProvider.notifier).fire(b);
        }
        _from = null;
        await repo.rewardsSeen(page.items.map((i) => i.id).reduce((a, b) => a > b ? a : b));
      }
    } catch (_) {
      // без мережі — спробуємо наступного разу (позначку не поставлено, нічого не загубиться)
    } finally {
      _busy = false;
      if (_again) {
        _again = false;
        unawaited(check(force: true));
      }
    }
  }
}

/// Нарахування → анімації: до [RewardFeedNotifier.mergeAbove] — кожне окремо зі своїм підписом,
/// більше — одна з сумою («поки вас не було»). Баланс після кожного — від підсумкового з сервера.
List<RewardBurst> rewardBursts(RewardFeedPage page, {Offset? from}) {
  final items = page.items.where((i) => i.amount > 0).toList();
  if (items.isEmpty) return const [];
  final total = items.fold<int>(0, (s, i) => s + i.amount);
  if (items.length > RewardFeedNotifier.mergeAbove) {
    return [
      RewardBurst(currency: RewardCurrency.spores, amount: total, from: from, balanceAfter: page.balance, label: 'поки вас не було'),
    ];
  }
  var balance = page.balance - total;
  return [
    for (final i in items)
      RewardBurst(currency: RewardCurrency.spores, amount: i.amount, from: from, balanceAfter: balance += i.amount, label: i.label),
  ];
}

/// Щойно щось нараховано за натиск [context] (кнопка): показати зі стрічки, монетки — від кнопки.
/// Поза ProviderScope (окремі тести віджета) — нічого.
void rewardFeedFrom(BuildContext context) {
  try {
    final feed = ProviderScope.containerOf(context, listen: false).read(rewardFeedProvider.notifier)..from(context);
    feed.check(force: true).ignore();
  } catch (_) {}
}

final rewardFeedProvider = NotifierProvider<RewardFeedNotifier, void>(RewardFeedNotifier.new);

/// Питає стрічку, коли з'являється акаунт (вхід, відкриття) і коли застосунок повертається на екран.
class RewardFeedWatcher extends ConsumerStatefulWidget {
  const RewardFeedWatcher({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<RewardFeedWatcher> createState() => _RewardFeedWatcherState();
}

class _RewardFeedWatcherState extends ConsumerState<RewardFeedWatcher> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(rewardFeedProvider.notifier).check(force: true).ignore();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.read(rewardFeedProvider.notifier).check().ignore();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(rewardFeedProvider);
    ref.listen(meProvider.select((m) => m.valueOrNull?.isGuest == false ? m.valueOrNull?.id : null), (prev, next) {
      if (next != null && next != prev) ref.read(rewardFeedProvider.notifier).check(force: true).ignore();
    });
    return widget.child;
  }
}
