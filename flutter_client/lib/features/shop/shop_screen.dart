import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/features/navigation/nav_bar_style.dart' show seeThroughRoute;
import 'package:flutter_client/core/ui.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/shop_repository.dart';
import 'package:flutter_client/features/profile/cabin_sheet.dart';
import 'package:flutter_client/features/profile/profile_header.dart';
import 'package:flutter_client/features/profile/profile_hero.dart';
import 'package:flutter_client/features/rewards/reward_fx.dart';
import 'package:flutter_client/features/shop/shop_item_photo.dart';
import 'package:flutter_client/features/shop/shop_wall.dart';
import 'package:flutter_client/features/shop/cabin_room.dart';
import 'package:flutter_client/features/shop/shop_widgets.dart';
import 'package:flutter_client/features/shop/spores_screen.dart';

/// «Магазин» (B9.6c, ADR-021 §21.6.1; вигляд — PO 2026-12-02: товари лежать на полицях).
/// Кожна група товарів — окрема панель «живої» стіни з соснових дощок (PO 2026-12-11,
/// `shop_wall.dart`): сонячні відблиски, у першої — мотузка із сушеними травами й грибами, що
/// розгойдуються від дотику. На панелі — дубові полиці з товарами й паперовими цінниками в «спорах». Дотик — картка товару: купити, вибрати або чому ще не можна.
/// Ціни, статуси й покупка — лише на сервері; гість лише дивиться.
class ShopScreen extends ConsumerWidget {
  const ShopScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider);
    // майстерня грибника (PO 2026-12-14): картина на весь екран, панелі товарів висять на її стіні
    return CabinRoom(
      asset: kWorkshopAsset,
      title: 'Магазин',
      backgroundKey: const ValueKey('shop-workshop'),
      // гаманець — дерев'яна табличка в заголовку, а не окрема картка (PO 2026-12-11)
      actions: [if (shop.valueOrNull case final s?) _BalancePlaque(shop: s)],
      // мотузка з пучками прив'язана до балки над інструментами; товари гортаються позаду неї
      overlay: const _BeamGarland(),
      child: RefreshIndicator(
        // «Потягнути вниз» чекає саме свіжий магазин (без збереженого), а поточний лишається на екрані.
        onRefresh: () async {
          await ref.read(shopRepositoryProvider).forgetCached();
          return ref.refresh(shopProvider.future);
        },
        child: shop.when(
          loading: () => const Center(child: CircularProgressIndicator(color: Color(0xFFFFF1D6))),
          error: (e, _) => ListView(
            padding: const EdgeInsets.fromLTRB(24, 80, 24, 24),
            children: [
              _WallNote(
                child: Column(children: [
                  Text(
                    e is ApiException ? e.userMessage : 'Не вдалося відкрити магазин. Перевірте інтернет.',
                    key: const ValueKey('shop-error'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: kSheetInk),
                  ),
                  const SizedBox(height: 8),
                  TextButton(onPressed: () => ref.invalidate(shopProvider), child: const Text('Повторити')),
                ]),
              ),
            ],
          ),
          data: (s) => _ShopBody(shop: s),
        ),
      ),
    );
  }
}

class _ShopBody extends StatelessWidget {
  const _ShopBody({required this.shop});

  final ShopOverview shop;

  @override
  Widget build(BuildContext context) => ListView(
        key: const ValueKey('shop-list'),
        // угорі видно балку майстерні з ліхтарем та інструментами
        // PO 2026-12-15: товари вище — ближче до балки; знизу запас під прозору навігаційну панель
        padding: EdgeInsets.fromLTRB(14, 52, 14, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          if (shop.guestLabel != null) ...[
            AppCard(
              key: const ValueKey('shop-guest'),
              color: AppTheme.tint,
              child: Text(shop.guestLabel!, style: const TextStyle(color: AppTheme.darkGreen)),
            ),
            const SizedBox(height: 14),
          ],
          if (shop.shelves.isEmpty)
            const _EmptyShop()
          else
            for (final shelf in shop.shelves) ...[
              // кожна група — окремий шар: прокрутка не перемальовує полицю й картинки
              RepaintBoundary(child: _ShelfCabinet(shop: shop, shelf: shelf)),
              const SizedBox(height: 10),
            ],
          if (shop.note != null) BrassPlate(shop.note!, key: const ValueKey('shop-note')),
        ],
      );
}

/// Майстерня грибника (PO 2026-12-14) — тло магазину.
const kWorkshopAsset = 'assets/spores/workshop.webp';

/// Живі елементи груп (ліхтар, компас, листівки на прищіпках) поки зняті зі стіни (PO 2026-12-15): без них групи
/// компактніші. Віджети й картинки лишаються — повісимо в іншому місці.
Widget? parkedShopDecor(ShopKind kind) => switch (kind) {
      ShopKind.trophyShelf => const SizedBox(width: 90, child: ShopLantern(key: ValueKey('shop-lantern-scene'), height: 100)),
      ShopKind.pickMarker => const SizedBox(width: 100, child: ShopCompass(key: ValueKey('shop-compass-scene'), height: 104)),
      ShopKind.shareCard => const SizedBox(
          width: 150,
          child: ShopGarland(
            key: ValueKey('shop-postcards'),
            height: 92,
            items: kShopPostcards,
            style: kCardSwing,
            grip: 8,
            keyPrefix: 'shop-postcard',
          ),
        ),
      _ => null,
    };

/// Гаманець у заголовку: дерев'яна табличка зі «спорою» і балансом; дотик — як заробити.
class _BalancePlaque extends StatelessWidget {
  const _BalancePlaque({required this.shop});

  final ShopOverview shop;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Semantics(
          button: true,
          label: 'У гаманці ${shop.canBuy ? shop.balanceLabel : '—'}. Як заробити спори',
          excludeSemantics: true,
          child: GestureDetector(
            key: const ValueKey('shop-balance'),
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).push(seeThroughRoute(const SporesScreen())),
            child: RewardTarget(
              currency: RewardCurrency.spores,
              builder: (context, live) => Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
              // дощечка, як вивіска «Магазин» і шкала рівня в профілі
              decoration: kLevelPlank,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const SporeCoin(size: 20),
                const SizedBox(width: 6),
                // монетки нарахувань і купівель летять саме сюди: число росте чи зменшується (UI-032)
                Text(shop.canBuy ? '${live?.value ?? shop.balance}' : '—',
                    key: const ValueKey('shop-balance-value'),
                    style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 17, fontWeight: FontWeight.w900, color: kLevelInk)),
                const SizedBox(width: 4),
                const Icon(Icons.add_circle_rounded, size: 18, color: Color(0xFF9CCB6E)),
              ]),
            ),
            ),
          ),
        ),
      );
}

/// Ще нічого не продається (товари вмикаються, коли готові картинки): мотузка з пучками й записка на стіні.
class _EmptyShop extends StatelessWidget {
  const _EmptyShop();

  @override
  Widget build(BuildContext context) => Column(
        key: const ValueKey('shop-empty'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ShopGarland(key: ValueKey('shop-garland'), height: 140),
          const _WallNote(
            child: Column(children: [
              Icon(Icons.storefront_rounded, size: 40, color: kSheetInk),
              SizedBox(height: 8),
              Text(
                'Полиці поки порожні — товари з\'являться незабаром. А спори вже можна заробляти.',
                textAlign: TextAlign.center,
                style: TextStyle(color: kSheetInk),
              ),
            ]),
          ),
          const SizedBox(height: 18),
          const PineWallShelf(),
        ],
      );
}

/// Записка на стіні майстерні: пергамент на цвяху (помилка, порожній магазин) — замість панелі.
class _WallNote extends StatelessWidget {
  const _WallNote({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
        Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
          decoration: const BoxDecoration(
            borderRadius: BorderRadius.all(Radius.circular(6)),
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: kSheetPaper, stops: [0, 0.55, 1]),
            boxShadow: [BoxShadow(color: Color(0x662A1405), offset: Offset(0, 3))],
          ),
          child: child,
        ),
        const Positioned(top: 8, child: CabinNail()),
      ]);
}

/// Група одного виду прямо на стіні майстерні (PO 2026-12-14 — без фону панелі): випалена назва, нижче ряди
/// товарів на полицях. Опис групи — у картці товару.
class _ShelfCabinet extends StatelessWidget {
  const _ShelfCabinet({required this.shop, required this.shelf});

  final ShopOverview shop;
  final ShopShelf shelf;

  @override
  Widget build(BuildContext context) {
    // PO 2026-12-15: живі елементи зняті (див. [parkedShopDecor]) — над полицею лише випалена назва.
    return Column(
      key: ValueKey('shop-shelf-${shelf.kindWire}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          // великий шрифт: назва переноситься, і рядок стає вищим, а не обрізається
          padding: const EdgeInsets.fromLTRB(6, 0, 4, 2),
          child: Align(alignment: Alignment.bottomLeft, child: BurnedTitle(shelf.title)),
        ),
        // PO 2026-12-14: усе видно одразу — по три в ряд (значки дрібніші — по чотири), кожен ряд на своїй
        // полиці, без гортання вбік і без обрізаного товару на краю екрана.
        Column(
          key: ValueKey('shop-row-${shelf.kindWire}'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < shelf.items.length; i += _perRow(shelf.kind))
              Stack(children: [
                Positioned(left: 0, right: 0, top: ShelfGoods.rowHeight(shelf.kind), child: const PineWallShelf()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (var j = i; j < i + _perRow(shelf.kind); j++)
                      Expanded(child: j < shelf.items.length ? _ShelfItem(shop: shop, shelf: shelf, item: shelf.items[j]) : const SizedBox()),
                  ]),
                ),
              ]),
          ],
        ),
      ],
    );
  }
}

/// Ширина латунної таблички з ціною на краю полиці.
const kShelfPlateWidth = 66.0;

/// Мотузка з пучками трав і грибів під балкою майстерні (PO 2026-12-14), між інструментами й ліхтарем:
/// кінці прив'язані до балки на картині, тож координати — з масштабу картини (cover, по центру вгорі).
class _BeamGarland extends StatelessWidget {
  const _BeamGarland();

  // на картині майстерні 852×1846: низ балки, де вільна стіна між вішаком з інструментами й ліхтарем
  static const _imgW = 852.0, _imgH = 1846.0;
  static const _beamBottom = 128.0, _left = 235.0, _right = 690.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth, h = c.maxHeight;
        final scale = math.max(w / _imgW, h / _imgH);
        final dx = (w - _imgW * scale) / 2;
        return Stack(children: [
          Positioned(
            left: dx + _left * scale,
            width: (_right - _left) * scale,
            top: _beamBottom * scale - 12,
            child: ShopGarland(key: const ValueKey('shop-garland'), height: 118, items: kShopBundles.sublist(0, 5)),
          ),
        ]);
      });
}

/// Скільки товарів у ряду на полиці: рамки — по три, значки (дрібніші) — по чотири.
int _perRow(ShopKind kind) => kind == ShopKind.pickMarker ? 4 : 3;

/// Товар на полиці: рамка (значок — без рамки) стоїть на дошці, під дошкою — латунна табличка з ціною й назва.
/// Вибраний — з галочкою на куті; не в сезон — притемнений із замком.
class _ShelfItem extends StatelessWidget {
  const _ShelfItem({required this.shop, required this.shelf, required this.item});

  final ShopOverview shop;
  final ShopShelf shelf;
  final ShopItem item;

  @override
  Widget build(BuildContext context) {
    final dim = !item.owned && !item.available;
    return Semantics(
      container: true,
      button: true,
      label: '${item.title}. ${item.statusLabel}${item.owned ? '' : '. Ціна: ${item.priceLabel}'}',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('shop-item-${item.id}'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: AppTheme.backgroundColor,
          clipBehavior: Clip.antiAlias,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
          builder: (_) => ShopItemSheet(shop: shop, shelf: shelf, item: item),
        ),
        child: SizedBox(
          width: double.infinity,
          child: Column(children: [
            SizedBox(
              height: ShelfGoods.rowHeight(shelf.kind),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Stack(clipBehavior: Clip.none, children: [
                  Opacity(opacity: dim ? 0.55 : 1, child: ShelfGoods(kind: shelf.kind, itemId: item.id)),
                  if (dim)
                    const Positioned(
                      right: -5,
                      top: -5,
                      child: CircleAvatar(
                          radius: 11,
                          backgroundColor: Color(0xFF3A2414),
                          child: Icon(Icons.lock_clock_rounded, size: 14, color: heroCream)),
                    ),
                  if (item.equipped)
                    const Positioned(
                      right: -5,
                      top: -5,
                      child: CircleAvatar(
                          radius: 10, backgroundColor: AppTheme.darkGreen, child: Icon(Icons.check_rounded, size: 14, color: Colors.white)),
                    ),
                ]),
              ),
            ),
            // маленька латунна табличка прибита до переднього краю полиці під товаром, назва — під полицею
            // (PO 2026-12-14)
            Transform.translate(
              offset: const Offset(0, PineShelfPainter.top + PineShelfPainter.front / 2 - kShelfPlateWidth / PriceTag.aspect / 2),
              child: PriceTag(item: item, title: true, width: kShelfPlateWidth),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Картка товару: що це, статус і одна дія — купити / вибрати / повернути стандартний.
/// Покупка незворотна, тому кнопка називає ціну («Купити за 60 спор»).
class ShopItemSheet extends ConsumerStatefulWidget {
  const ShopItemSheet({super.key, required this.shop, required this.shelf, required this.item});

  final ShopOverview shop;
  final ShopShelf shelf;
  final ShopItem item;

  @override
  ConsumerState<ShopItemSheet> createState() => _ShopItemSheetState();
}

class _ShopItemSheetState extends ConsumerState<ShopItemSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<String> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final message = await action();
      ref.invalidate(shopProvider);
      ref.invalidate(sporesProvider);
      // вибране одразу видно в профілі (фон, шафа трофеїв) і на карті (значок точок)
      unawaited(ref.read(meProvider.notifier).refresh());
      ref.invalidate(picksMapProvider);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      if (messenger != null) messenger.showSnackBar(SnackBar(content: Text(message)));
    } on ApiException catch (e) {
      ref.invalidate(shopProvider);
      if (mounted) setState(() => _error = e.userMessage);
    } catch (_) {
      if (mounted) setState(() => _error = 'Не вдалося. Перевірте інтернет і спробуйте ще раз.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final shop = widget.shop;
    // репозиторій — лише в момент дії: картка будується й без мережі (галерея, офлайн)
    ShopRepository repo() => ref.read(shopRepositoryProvider);
    final canAfford = shop.balance >= item.price;

    final short = item.available && !item.owned && !canAfford;
    final missing = math.max(0, item.price - shop.balance);

    Widget action;
    String? helper;
    if (!shop.canBuy) {
      action =
          Text(shop.guestLabel ?? 'Купувати — після входу', textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textMuted));
    } else if (item.equipped) {
      action = OutlinedButton.icon(
        key: const ValueKey('shop-unequip'),
        style: _ItemSheetButton.outlined,
        icon: const Icon(Icons.undo_rounded),
        label: const Text('Повернути стандартний вигляд'),
        onPressed: _busy
            ? null
            : () => _run(() async {
                  await repo().equip(widget.shelf.kindWire, null);
                  return 'Повернуто стандартний вигляд';
                }),
      );
    } else if (item.owned) {
      action = FilledButton.icon(
        key: const ValueKey('shop-equip'),
        style: _ItemSheetButton.filled,
        icon: const Icon(Icons.check_rounded),
        label: const Text('Вибрати'),
        onPressed: _busy
            ? null
            : () => _run(() async {
                  await repo().equip(widget.shelf.kindWire, item.id);
                  return 'Вибрано: ${item.title}';
                }),
      );
      helper = 'Куплене — назавжди. Змінити можна будь-коли.';
    } else if (item.available && canAfford) {
      action = Builder(
        builder: (button) => FilledButton.icon(
          key: const ValueKey('shop-buy'),
          style: _ItemSheetButton.filled,
          icon: const SporeCoin(size: 20),
          label: Text('Купити за ${item.priceLabel}'),
          onPressed: _busy
              ? null
              : () => _run(() async {
                    final res = await repo().buy(item.id);
                    // спори вилітають монетками з банки до кнопки
                    if (button.mounted) showReward(button, RewardCurrency.spores, -item.price, balanceAfter: shop.balance - item.price);
                    return res.label;
                  }),
        ),
      );
      helper = 'Куплене — назавжди. Вибрати можна будь-коли.';
    } else if (short) {
      // спор бракує: головна дія — дізнатися, як їх заробити (а не сіра недоступна кнопка)
      action = FilledButton.icon(
        key: const ValueKey('shop-earn'),
        style: _ItemSheetButton.filled,
        icon: const Icon(Icons.forest_rounded),
        label: const Text('Як заробити спори'),
        onPressed: () {
          Navigator.of(context).pop();
          Navigator.of(context).push(seeThroughRoute(const SporesScreen()));
        },
      );
      helper = 'Купити можна, коли назбираєте ще ${_spores(missing)}.';
    } else {
      action = FilledButton(
          key: const ValueKey('shop-buy-disabled'), style: _ItemSheetButton.filled, onPressed: null, child: Text(item.statusLabel));
    }

    final (statusIcon, statusColor) = item.available && canAfford
        ? (Icons.check_circle_rounded, AppTheme.darkGreen)
        : (short ? Icons.hourglass_bottom_rounded : Icons.lock_clock_rounded, _ItemSheetColors.rust);

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _WoodStrip(),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(builder: (context, c) {
                    final photoW = (c.maxWidth * 0.52).clamp(140.0, 220.0);
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShopItemPhoto(kind: widget.shelf.kind, itemId: item.id, width: photoW),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(widget.shelf.title.toUpperCase(),
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      letterSpacing: 1.4,
                                      fontWeight: FontWeight.w700,
                                      color: _ItemSheetColors.kindGreen)),
                              const SizedBox(height: 4),
                              Text(item.title, style: AppTheme.heading(20).copyWith(height: 1.2, fontWeight: FontWeight.w800)),
                              const SizedBox(height: 12),
                              PriceTag(item: item, width: 120),
                              // куплене вже підписане на цінику («Ваше» / «Вибрано») — без повтору
                              if (!item.owned) ...[
                                const SizedBox(height: 14),
                                Row(children: [
                                Icon(statusIcon, size: 16, color: statusColor),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(item.statusLabel,
                                      key: const ValueKey('shop-item-status'),
                                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: statusColor)),
                                  ),
                                ]),
                              ],
                            ],
                          ),
                        ),
                      ],
                    );
                  }),
                  if (widget.shelf.hint.isNotEmpty || item.seasonLabel != null) ...[
                    const SizedBox(height: 22),
                    _NoteBox(text: widget.shelf.hint, season: item.seasonLabel),
                  ],
                  if (shop.canBuy && item.available && !item.owned) ...[
                    const SizedBox(height: 18),
                    _WalletProgress(balance: shop.balance, price: item.price),
                  ],
                  const SizedBox(height: 20),
                  action,
                  if (helper != null) ...[
                    const SizedBox(height: 8),
                    Text(helper,
                        key: const ValueKey('shop-item-helper'),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, color: _ItemSheetColors.ink.withValues(alpha: 0.65))),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!,
                        key: const ValueKey('shop-item-error'), textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.errorRed)),
                  ],
                  if (_busy) const Padding(padding: EdgeInsets.only(top: 10), child: Center(child: CircularProgressIndicator())),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _sporeWord(int n) {
  final m10 = n % 10, m100 = n % 100;
  if (m10 == 1 && m100 != 11) return 'спора';
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return 'спори';
  return 'спор';
}

String _spores(int n) => '$n ${_sporeWord(n)}';

abstract final class _ItemSheetColors {
  static const ink = Color(0xFF3E2410);
  static const wood = Color(0xFF8A5A2B);
  static const rust = Color(0xFFA0522D);

  /// Підпис групи — суцільний приглушений зелений (прозорий текст заборонено: контраст).
  static const kindGreen = Color(0xFF3F6B4E);
}

abstract final class _ItemSheetButton {
  static final filled = FilledButton.styleFrom(
    backgroundColor: AppTheme.darkGreen,
    minimumSize: const Size.fromHeight(54),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    textStyle: const TextStyle(fontFamily: AppTheme.sans, fontSize: 16, fontWeight: FontWeight.w700),
  );
  static final outlined = OutlinedButton.styleFrom(
    minimumSize: const Size.fromHeight(54),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    textStyle: const TextStyle(fontFamily: AppTheme.sans, fontSize: 15, fontWeight: FontWeight.w700),
  );
}

/// Смужка дубової дошки з ручкою вгорі картки — картка продовжує стіну майстерні.
class _WoodStrip extends StatelessWidget {
  const _WoodStrip();

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 26,
            // дошка майстерні — градієнтом, без картинки
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF9A5C2C), Color(0xFF7A4219), Color(0xFF66360F)],
              ),
            ),
            alignment: Alignment.center,
            child: Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(color: const Color(0xCCFFF6E2), borderRadius: BorderRadius.circular(3)),
            ),
          ),
          Container(height: 2, color: _ItemSheetColors.wood.withValues(alpha: 0.35)),
        ],
      );
}

/// Опис групи — записка на крафт-папері з листочком.
class _NoteBox extends StatelessWidget {
  const _NoteBox({required this.text, this.season});

  final String text;
  final String? season;

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('shop-item-note'),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: const Color(0xFFEFE6CC),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _ItemSheetColors.wood.withValues(alpha: 0.18)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(Icons.eco_rounded, size: 20, color: AppTheme.darkGreen.withValues(alpha: 0.75)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (text.isNotEmpty)
                    Text(text,
                        style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 13.5, height: 1.5, color: _ItemSheetColors.ink)),
                  if (season != null) ...[
                    if (text.isNotEmpty) const SizedBox(height: 6),
                    Text('Сезонний товар: $season',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _ItemSheetColors.ink.withValues(alpha: 0.7))),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
}

/// Гаманець: скільки спор є і скільки бракує до ціни.
class _WalletProgress extends StatelessWidget {
  const _WalletProgress({required this.balance, required this.price});

  final int balance;
  final int price;

  @override
  Widget build(BuildContext context) {
    final enough = balance >= price;
    return Column(
      key: const ValueKey('shop-item-wallet'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const SporeCoin(size: 18),
          const SizedBox(width: 6),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'У гаманці '),
                TextSpan(text: '$balance', style: const TextStyle(fontWeight: FontWeight.w800)),
                TextSpan(text: enough ? ' ${_sporeWord(balance)} — вистачає' : ' з ${_spores(price)}'),
              ]),
              style: const TextStyle(fontSize: 13.5, color: _ItemSheetColors.ink),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 10,
            child: Stack(fit: StackFit.expand, children: [
              const ColoredBox(color: Color(0x1F3E2410)),
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: price <= 0 ? 1 : (balance / price).clamp(0.0, 1.0),
                child: const DecoratedBox(
                  decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFE9B85C), Color(0xFFC98B2E)])),
                ),
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

/// Плитка «Магазин» для профілю.
class ShopTile extends StatelessWidget {
  const ShopTile({super.key});

  @override
  Widget build(BuildContext context) => AppTile(
        key: const ValueKey('profile-shop'),
        leading: const BrandIcon('shop'),
        title: 'Магазин',
        subtitle: 'Фони, полички, значки й листівки за спори',
        onTap: () => Navigator.of(context).push(seeThroughRoute(const ShopScreen())),
      );
}
