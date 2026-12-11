import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/ui.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/profile/profile_hero.dart';
import 'package:flutter_client/features/shop/shop_wall.dart';
import 'package:flutter_client/features/shop/shop_widgets.dart';
import 'package:flutter_client/features/shop/spores_screen.dart';

/// «Магазин» (B9.6c, ADR-021 §21.6.1; вигляд — PO 2026-12-02: товари лежать на полицях).
/// Тло — «жива» стіна з соснових дощок (PO 2026-12-11, `shop_wall.dart`): сонячні відблиски, угорі
/// мотузка із сушеними травами й грибами, що розгойдуються від дотику. Кожен вид — дубові полиці
/// на стіні, на полицях — товари з паперовими цінниками в «спорах». Дотик — картка товару: купити, вибрати або чому ще не можна.
/// Ціни, статуси й покупка — лише на сервері; гість лише дивиться.
class ShopScreen extends ConsumerWidget {
  const ShopScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider);
    return Scaffold(
      backgroundColor: kShopWallColor,
      appBar: AppBar(title: Text('Магазин', style: AppTheme.appBarTitle)),
      body: Stack(children: [
        // стіна нерухома — прокручуються лише полиці
        const Positioned.fill(child: ShopWall()),
        RefreshIndicator(
        // «Потягнути вниз» чекає саме свіжий магазин (без збереженого), а поточний лишається на екрані.
        onRefresh: () async {
          await ref.read(shopRepositoryProvider).forgetCached();
          return ref.refresh(shopProvider.future);
        },
        child: shop.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                e is ApiException ? e.userMessage : 'Не вдалося відкрити магазин. Перевірте інтернет.',
                key: const ValueKey('shop-error'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Center(child: TextButton(onPressed: () => ref.invalidate(shopProvider), child: const Text('Повторити'))),
            ],
          ),
          data: (s) => _ShopBody(shop: s),
        ),
      ),
      ]),
    );
  }
}

class _ShopBody extends StatelessWidget {
  const _ShopBody({required this.shop});

  final ShopOverview shop;

  @override
  Widget build(BuildContext context) => ListView(
        key: const ValueKey('shop-list'),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          // мотузка з пучками — на всю ширину стіни, прокручується разом із полицями
          const _GarlandRow(),
          _Purse(shop: shop),
          if (shop.guestLabel != null) ...[
            const SizedBox(height: 10),
            AppCard(
              key: const ValueKey('shop-guest'),
              color: AppTheme.tint,
              child: Text(shop.guestLabel!, style: const TextStyle(color: AppTheme.darkGreen)),
            ),
          ],
          const SizedBox(height: 14),
          if (shop.shelves.isEmpty)
            const _EmptyShop()
          else
            for (final shelf in shop.shelves) ...[
              // кожна шафа — окремий шар: прокрутка не перемальовує дерево, картинки й тіні щокадру
              RepaintBoundary(child: _ShelfCabinet(shop: shop, shelf: shelf)),
              const SizedBox(height: 16),
            ],
          if (shop.note != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(shop.note!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
            ),
        ],
      );
}

/// Текст на світлих дошках: темно-коричневий зі світлим ореолом (читається й на сонячних плямах).
const _ink = Color(0xFF3E2410);
const _halo = [Shadow(color: Color(0xCCFFF3DC), blurRadius: 6)];

/// Мотузка з пучками на всю ширину екрана (у ListView бічні поля 16).
class _GarlandRow extends StatelessWidget {
  const _GarlandRow();

  static const height = 150.0;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return SizedBox(
      height: height,
      child: OverflowBox(
        minWidth: w,
        maxWidth: w,
        child: const ShopGarland(key: ValueKey('shop-garland'), height: height),
      ),
    );
  }
}

/// Полиці одного виду просто на стіні (замість темної шафи): назва, товари на дубових дошках.
class _WallShelf extends StatelessWidget {
  const _WallShelf({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: child);
}

/// Гаманець: скільки «спор» і як заробити.
class _Purse extends StatelessWidget {
  const _Purse({required this.shop});

  final ShopOverview shop;

  @override
  Widget build(BuildContext context) => AppCard(
        key: const ValueKey('shop-balance'),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SporesScreen())),
        child: Row(
          children: [
            const SporeCoin(size: 34),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('У гаманці', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                  Text(shop.canBuy ? shop.balanceLabel : '—', style: AppTheme.heading(20)),
                ],
              ),
            ),
            // Великий шрифт: підпис переноситься, а не виштовхує баланс за край (UI-001e).
            const Flexible(
              child: Text('Як заробити',
                  textAlign: TextAlign.end, style: TextStyle(fontWeight: FontWeight.w700, color: AppTheme.accentOrange)),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppTheme.accentOrange),
          ],
        ),
      );
}

/// Ще нічого не продається (товари вмикаються, коли готові картинки) — порожня шафа.
class _EmptyShop extends StatelessWidget {
  const _EmptyShop();

  @override
  Widget build(BuildContext context) => _WallShelf(
        key: const ValueKey('shop-empty'),
        child: Column(
          children: [
            const SizedBox(height: 18),
            const Icon(Icons.storefront_rounded, size: 44, color: _ink),
            const SizedBox(height: 10),
            Text(
              'Полиці поки порожні — товари з\'являться незабаром. А спори вже можна заробляти.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: _ink, shadows: _halo),
            ),
            const SizedBox(height: 18),
            const OakShelfPlank(),
            const SizedBox(height: 40),
            const OakShelfPlank(),
            const SizedBox(height: 6),
          ],
        ),
      );
}

/// Шафа одного виду: назва, підказка, товари рядами на полицях.
class _ShelfCabinet extends StatelessWidget {
  const _ShelfCabinet({required this.shop, required this.shelf});

  final ShopOverview shop;
  final ShopShelf shelf;

  @override
  Widget build(BuildContext context) => _WallShelf(
        key: ValueKey('shop-shelf-${shelf.kindWire}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(shelf.title,
                style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 16, fontWeight: FontWeight.w800, color: _ink, shadows: _halo)),
            if (shelf.hint.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(shelf.hint, style: TextStyle(fontSize: 12, color: _ink.withValues(alpha: 0.82), shadows: _halo)),
            ],
            const SizedBox(height: 12),
            LayoutBuilder(builder: (context, c) {
              final perRow = math.max(2, (c.maxWidth / 96).floor());
              final rows = <List<ShopItem>>[
                for (var i = 0; i < shelf.items.length; i += perRow) shelf.items.sublist(i, math.min(i + perRow, shelf.items.length)),
              ];
              return Column(
                children: [
                  for (final row in rows) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final item in row)
                          SizedBox(
                            width: c.maxWidth / perRow,
                            child: _ShelfItem(shop: shop, shelf: shelf, item: item),
                          ),
                      ],
                    ),
                    const OakShelfPlank(),
                    const SizedBox(height: 14),
                  ],
                ],
              );
            }),
          ],
        ),
      );
}

/// Товар на полиці: «пакунок», цінник, назва. Не в сезон — притемнений із замком.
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
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
          builder: (_) => ShopItemSheet(shop: shop, shelf: shelf, item: item),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
          child: Column(
            children: [
              Text(
                item.title,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, height: 1.15, fontWeight: FontWeight.w600, color: _ink, shadows: _halo),
              ),
              const SizedBox(height: 6),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Opacity(opacity: dim ? 0.55 : 1, child: ShopGoods(kind: shelf.kind, itemId: item.id, size: 64)),
                  if (dim)
                    const Positioned(
                      right: -4,
                      top: -4,
                      child: CircleAvatar(
                          radius: 11,
                          backgroundColor: Color(0xFF3A2414),
                          child: Icon(Icons.lock_clock_rounded, size: 14, color: heroCream)),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              PriceTag(item: item),
            ],
          ),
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
    final repo = ref.read(shopRepositoryProvider);
    final canAfford = shop.balance >= item.price;

    Widget action;
    if (!shop.canBuy) {
      action =
          Text(shop.guestLabel ?? 'Купувати — після входу', textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textMuted));
    } else if (item.equipped) {
      action = OutlinedButton.icon(
        key: const ValueKey('shop-unequip'),
        icon: const Icon(Icons.undo_rounded),
        label: const Text('Повернути стандартний вигляд'),
        onPressed: _busy
            ? null
            : () => _run(() async {
                  await repo.equip(widget.shelf.kindWire, null);
                  return 'Повернуто стандартний вигляд';
                }),
      );
    } else if (item.owned) {
      action = FilledButton.icon(
        key: const ValueKey('shop-equip'),
        icon: const Icon(Icons.check_rounded),
        label: const Text('Вибрати'),
        onPressed: _busy
            ? null
            : () => _run(() async {
                  await repo.equip(widget.shelf.kindWire, item.id);
                  return 'Вибрано: ${item.title}';
                }),
      );
    } else if (item.available && canAfford) {
      action = FilledButton.icon(
        key: const ValueKey('shop-buy'),
        icon: const SporeCoin(size: 18),
        label: Text('Купити за ${item.priceLabel}'),
        onPressed: _busy ? null : () => _run(() async => (await repo.buy(item.id)).label),
      );
    } else {
      action = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton(key: const ValueKey('shop-buy-disabled'), onPressed: null, child: Text(item.statusLabel)),
          if (item.available && !canAfford)
            TextButton(
              key: const ValueKey('shop-earn'),
              onPressed: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SporesScreen()));
              },
              child: const Text('Як заробити спори'),
            ),
        ],
      );
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: AppTheme.textMuted.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(2))),
            ),
            const SizedBox(height: 16),
            Center(child: ShopGoods(kind: widget.shelf.kind, itemId: item.id, size: 96)),
            const SizedBox(height: 12),
            Text(item.title, textAlign: TextAlign.center, style: AppTheme.heading(20)),
            const SizedBox(height: 2),
            Text(widget.shelf.title, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textMuted)),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!item.owned) ...[
                  const SporeCoin(size: 16),
                  const SizedBox(width: 4),
                  Text(item.priceLabel, style: const TextStyle(fontWeight: FontWeight.w800)),
                  const Text('  ·  ')
                ],
                Flexible(
                    child:
                        Text(item.statusLabel, key: const ValueKey('shop-item-status'), style: const TextStyle(color: AppTheme.darkGreen))),
              ],
            ),
            if (item.seasonLabel != null) ...[
              const SizedBox(height: 4),
              Text('Сезонний товар: ${item.seasonLabel}',
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
            ],
            if (widget.shelf.hint.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(widget.shelf.hint, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: AppTheme.textMuted)),
            ],
            const SizedBox(height: 16),
            action,
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!,
                  key: const ValueKey('shop-item-error'), textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.errorRed)),
            ],
            if (_busy) const Padding(padding: EdgeInsets.only(top: 10), child: Center(child: CircularProgressIndicator())),
          ],
        ),
      ),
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
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ShopScreen())),
      );
}
