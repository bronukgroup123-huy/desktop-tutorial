import 'json.dart';

/// «Магазин» за «спори» (`/v1-shop`, ADR-021 §21.6.1) і екран «Спори» (`/v1-me?spores=1`).
/// Ціни, статуси й підписи — із сервера; покупка — ланцюжок перевірок на сервері (docs/REWARD_CHAINS.md).

/// Вид товару — полиця в магазині.
enum ShopKind {
  profileBg('profile_bg'),
  trophyShelf('trophy_shelf'),
  pickMarker('pick_marker'),
  shareCard('share_card'),
  unknown('');

  const ShopKind(this.wire);
  final String wire;

  static ShopKind parse(String? s) => values.firstWhere((v) => v.wire == s && v != unknown, orElse: () => unknown);
}

class ShopItem {
  const ShopItem({
    required this.id,
    required this.title,
    required this.price,
    required this.priceLabel,
    required this.statusLabel,
    this.owned = false,
    this.equipped = false,
    this.available = false,
    this.seasonLabel,
  });

  factory ShopItem.fromJson(Map<String, dynamic> j) => ShopItem(
        id: req<String>(j, 'id'),
        title: req<String>(j, 'title'),
        price: (j['price'] as num?)?.toInt() ?? 0,
        priceLabel: opt<String>(j, 'price_label') ?? '',
        statusLabel: opt<String>(j, 'status_label') ?? '',
        owned: j['owned'] == true,
        equipped: j['equipped'] == true,
        available: j['available'] == true,
        seasonLabel: opt<String>(j, 'season_label'),
      );

  final String id;
  final String title;
  final int price;
  final String priceLabel;
  final String statusLabel;
  final bool owned;
  final bool equipped;

  /// Продається зараз (увімкнено, сезон, ще не куплено). Чи вистачає «спор» — окремо.
  final bool available;
  final String? seasonLabel;
}

class ShopShelf {
  const ShopShelf(
      {required this.kind, required this.kindWire, required this.title, required this.hint, required this.items, this.equippedId});

  factory ShopShelf.fromJson(Map<String, dynamic> j) => ShopShelf(
        kind: ShopKind.parse(opt<String>(j, 'kind')),
        kindWire: opt<String>(j, 'kind') ?? '',
        title: req<String>(j, 'title'),
        hint: opt<String>(j, 'hint') ?? '',
        equippedId: opt<String>(j, 'equipped_id'),
        items: [for (final i in opt<List<dynamic>>(j, 'items') ?? const []) ShopItem.fromJson(i as Map<String, dynamic>)],
      );

  final ShopKind kind;

  /// Як прийшло із сервера — для `equip` (новий вид, якого застосунок ще не знає, теж працює).
  final String kindWire;
  final String title;
  final String hint;
  final String? equippedId;
  final List<ShopItem> items;
}

class ShopOverview {
  const ShopOverview({
    required this.balance,
    required this.balanceLabel,
    required this.canBuy,
    required this.shelves,
    this.guestLabel,
    this.note,
  });

  factory ShopOverview.fromJson(Map<String, dynamic> j) => ShopOverview(
        balance: (j['balance'] as num?)?.toInt() ?? 0,
        balanceLabel: opt<String>(j, 'balance_label') ?? '',
        canBuy: j['can_buy'] == true,
        guestLabel: opt<String>(j, 'guest_label'),
        note: opt<String>(j, 'note'),
        shelves: [for (final g in opt<List<dynamic>>(j, 'groups') ?? const []) ShopShelf.fromJson(g as Map<String, dynamic>)],
      );

  final int balance;
  final String balanceLabel;
  final bool canBuy;
  final String? guestLabel;
  final String? note;
  final List<ShopShelf> shelves;
}

class ShopBuyResult {
  const ShopBuyResult({required this.balanceLabel, required this.label});

  factory ShopBuyResult.fromJson(Map<String, dynamic> j) =>
      ShopBuyResult(balanceLabel: opt<String>(j, 'balance_label') ?? '', label: opt<String>(j, 'label') ?? 'Куплено');

  final String balanceLabel;
  final String label;
}

// ─── Екран «Спори» ───────────────────────────────────────────────────────────

class SporesEntry {
  const SporesEntry({required this.delta, required this.deltaLabel, required this.label, this.dateLabel});

  factory SporesEntry.fromJson(Map<String, dynamic> j) => SporesEntry(
        delta: (j['delta'] as num?)?.toInt() ?? 0,
        deltaLabel: opt<String>(j, 'delta_label') ?? '',
        label: opt<String>(j, 'label') ?? '',
        dateLabel: opt<String>(j, 'date_label'),
      );

  final int delta;
  final String deltaLabel;
  final String label;
  final String? dateLabel;
}

/// Подія «в дорозі» (перевіряється / нараховується після витримки) або «не зараховано» з причиною.
class SporesClaim {
  const SporesClaim({required this.label, required this.statusLabel, this.amountLabel, this.dateLabel});

  factory SporesClaim.pending(Map<String, dynamic> j) => SporesClaim(
        label: opt<String>(j, 'label') ?? '',
        amountLabel: opt<String>(j, 'amount_label'),
        statusLabel: opt<String>(j, 'status_label') ?? '',
      );

  factory SporesClaim.rejected(Map<String, dynamic> j) => SporesClaim(
        label: opt<String>(j, 'label') ?? '',
        statusLabel: opt<String>(j, 'reason_label') ?? '',
        dateLabel: opt<String>(j, 'date_label'),
      );

  final String label;
  final String? amountLabel;
  final String statusLabel;
  final String? dateLabel;
}

class SporesEarnWay {
  const SporesEarnWay({required this.id, required this.label, required this.amountLabel, this.limitLabel});

  factory SporesEarnWay.fromJson(Map<String, dynamic> j) => SporesEarnWay(
        id: opt<String>(j, 'id') ?? '',
        label: opt<String>(j, 'label') ?? '',
        amountLabel: opt<String>(j, 'amount_label') ?? '',
        limitLabel: opt<String>(j, 'limit_label'),
      );

  final String id;
  final String label;
  final String amountLabel;
  final String? limitLabel;
}

class SporesOverview {
  const SporesOverview({
    required this.balance,
    required this.balanceLabel,
    this.history = const [],
    this.pending = const [],
    this.rejected = const [],
    this.earn = const [],
    this.note,
  });

  factory SporesOverview.fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> list(String k) => [for (final e in opt<List<dynamic>>(j, k) ?? const []) e as Map<String, dynamic>];
    return SporesOverview(
      balance: (j['balance'] as num?)?.toInt() ?? 0,
      balanceLabel: opt<String>(j, 'balance_label') ?? '',
      history: [for (final e in list('history')) SporesEntry.fromJson(e)],
      pending: [for (final e in list('pending')) SporesClaim.pending(e)],
      rejected: [for (final e in list('rejected')) SporesClaim.rejected(e)],
      earn: [for (final e in list('earn')) SporesEarnWay.fromJson(e)],
      note: opt<String>(j, 'note'),
    );
  }

  final int balance;
  final String balanceLabel;
  final List<SporesEntry> history;
  final List<SporesClaim> pending;
  final List<SporesClaim> rejected;
  final List<SporesEarnWay> earn;
  final String? note;
}

// ─── Стрічка нарахувань (UI-032) ─────────────────────────────────────────────

/// Одне нарахування, якого застосунок ще не показав: [id] — номер у журналі (для позначки «показано»).
class RewardFeedItem {
  const RewardFeedItem({required this.id, required this.amount, required this.kind, this.label});

  factory RewardFeedItem.fromJson(Map<String, dynamic> j) => RewardFeedItem(
        id: (j['id'] as num).toInt(),
        amount: (j['amount'] as num?)?.toInt() ?? 0,
        kind: j['kind'] as String? ?? '',
        label: j['label'] as String?,
      );

  final int id;
  final int amount;
  final String kind;

  /// «за першу покупку»
  final String? label;
}

class RewardFeedPage {
  const RewardFeedPage({required this.items, required this.balance});

  factory RewardFeedPage.fromJson(Map<String, dynamic> j) => RewardFeedPage(
        items: [
          for (final e in (j['items'] as List<dynamic>? ?? const []))
            if (e is Map<String, dynamic> && e['id'] is num) RewardFeedItem.fromJson(e),
        ],
        balance: (j['balance'] as num?)?.toInt() ?? 0,
      );

  final List<RewardFeedItem> items;
  final int balance;
}
