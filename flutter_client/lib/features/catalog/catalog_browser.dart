import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/models/catalog.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/recognize/recognize_buttons.dart';
import 'package:flutter_client/features/shop/shop_widgets.dart' show PineFrame;
import 'package:flutter_client/features/catalog/catalog_photo.dart';
import 'package:flutter_client/features/catalog/moss_art.dart';

export 'package:flutter_client/features/catalog/moss_art.dart';

/// Категорії довідника (чіпи над списком).
enum CatalogCategory {
  all('Усі'),
  top20('Топ-20'),
  popular('Популярні'),
  poisonous('Отруйні'),
  red('Червона книга');

  const CatalogCategory(this.label);
  final String label;
}

/// Відбір видів: пошук за назвою / латиною, категорія, дерева, сезони.
List<CatalogSpecies> filterCatalog(
  List<CatalogSpecies> all, {
  String query = '',
  CatalogCategory category = CatalogCategory.all,
  Set<String> trees = const {},
  Set<String> seasons = const {},
  int? inSeasonMonth,
}) {
  final q = query.trim().toLowerCase();
  return [
    for (final s in all)
      if ((q.isEmpty || s.name.toLowerCase().contains(q) || s.latin.toLowerCase().contains(q)) &&
          switch (category) {
            CatalogCategory.all => true,
            CatalogCategory.top20 => s.top20,
            CatalogCategory.popular => s.popular,
            CatalogCategory.poisonous => s.poisonous,
            CatalogCategory.red => s.redListed,
          } &&
          (trees.isEmpty || s.tree.any(trees.contains)) &&
          (seasons.isEmpty || s.seasons.any(seasons.contains)) &&
          (inSeasonMonth == null || s.inSeason(inSeasonMonth)))
        s,
  ];
}

/// Вибрані фільтри довідника.
class CatalogFilters {
  const CatalogFilters({this.category = CatalogCategory.all, this.trees = const {}, this.seasons = const {}, this.nowOnly = false});

  final CatalogCategory category;
  final Set<String> trees;
  final Set<String> seasons;
  final bool nowOnly;

  /// Скільки фільтрів увімкнено — стільки грибів у кошику.
  int get count => (category == CatalogCategory.all ? 0 : 1) + trees.length + seasons.length + (nowOnly ? 1 : 0);

  CatalogFilters copyWith({CatalogCategory? category, Set<String>? trees, Set<String>? seasons, bool? nowOnly}) => CatalogFilters(
      category: category ?? this.category, trees: trees ?? this.trees, seasons: seasons ?? this.seasons, nowOnly: nowOnly ?? this.nowOnly);

  List<CatalogSpecies> apply(List<CatalogSpecies> all, String query) => filterCatalog(all,
      query: query, category: category, trees: trees, seasons: seasons, inSeasonMonth: nowOnly ? clock.now().month : null);
}

/// «Довідник грибів» на вкладці «Розпізнати» (PO 2026-12-12): закріплена шапка — пошук, «лісове око» (ШІ),
/// кошик (категорії й фільтри), рюкзак (усі фото на телефон); під час гортання шапка напівпрозора.
/// Нижче — сітка карток; картка відкриває сторінку виду `/catalog/<id>`.
class CatalogBrowser extends ConsumerStatefulWidget {
  const CatalogBrowser({super.key});

  @override
  ConsumerState<CatalogBrowser> createState() => _CatalogBrowserState();
}

class _CatalogBrowserState extends ConsumerState<CatalogBrowser> {
  final _search = TextEditingController();
  final _focus = FocusNode();
  String _query = '';
  CatalogFilters _filters = const CatalogFilters();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _openFilters(List<CatalogSpecies> all) async {
    final picked = await showModalBottomSheet<CatalogFilters>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppTheme.backgroundColor,
      builder: (_) => CatalogFilterSheet(all: all, initial: _filters, query: _query),
    );
    if (picked != null) setState(() => _filters = picked);
  }

  void _sheet(Widget child) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: AppTheme.backgroundColor,
        builder: (_) => child,
      );

  /// Вибрані фільтри — чіпами під пошуком; ✕ — зняти.
  List<(String, String, VoidCallback)> _chips() {
    final f = _filters;
    return [
      if (f.category != CatalogCategory.all)
        ('cat', f.category.label, () => setState(() => _filters = f.copyWith(category: CatalogCategory.all))),
      for (final t in f.trees) ('tree-$t', kTreeLabels[t] ?? t, () => setState(() => _filters = f.copyWith(trees: {...f.trees}..remove(t)))),
      for (final k in f.seasons) ('season-$k', kSeasonLabels[k] ?? k, () => setState(() => _filters = f.copyWith(seasons: {...f.seasons}..remove(k)))),
      if (f.nowOnly) ('now', 'Зараз сезон', () => setState(() => _filters = f.copyWith(nowOnly: false))),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(catalogProvider);
    return catalog.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => const Center(child: _MossNote('Не вдалося відкрити довідник')),
      data: (c) {
        final list = _filters.apply(c.species, _query);
        final chips = _chips();
        final showRow = chips.isNotEmpty || _query.trim().isNotEmpty;
        return CustomScrollView(
          key: const ValueKey('catalog-browser'),
          slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: _CatalogHeaderDelegate(
                topPadding: MediaQuery.paddingOf(context).top,
                hasRow: showRow,
                builder: (t) => _CatalogHeader(
                  t: t,
                  search: _search,
                  focus: _focus,
                  query: _query,
                  onQuery: (v) => setState(() => _query = v),
                  onClear: () => setState(() {
                    _search.clear();
                    _query = '';
                  }),
                  filterCount: _filters.count,
                  onEye: () => _sheet(const RecognizeAiSheet()),
                  onFilters: () => _openFilters(c.species),
                  onOffline: () => _sheet(const CatalogOfflineSheet()),
                  chips: showRow ? chips : const [],
                  countLabel: '${list.length} ${_species(list.length)}',
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 6)),
            if (list.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: _MossNote('Нічого не знайдено')),
              )
            else
              SliverPadding(
                // вкладка йде під прозору панель — низ сітки над нею (padding = висота панелі)
                padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.paddingOf(context).bottom),
                sliver: SliverGrid.builder(
                  itemCount: list.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.68,
                  ),
                  itemBuilder: (context, i) => CatalogCard(species: list[i]),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Тло шапки, коли під нею пропливають картки: напівпрозоре (без розмиття — воно гальмує кожен кадр).
const kCatalogHeaderScrolledAlpha = 0.82;

/// Тінь моху під шапкою.
const kCatalogHeaderShade = Color(0xFF1F3510);

class _CatalogHeaderDelegate extends SliverPersistentHeaderDelegate {
  _CatalogHeaderDelegate({required this.topPadding, required this.hasRow, required this.builder});

  final double topPadding;
  final bool hasRow;
  final Widget Function(double t) builder;

  static const _row = 36.0;

  @override
  double get maxExtent => topPadding + 8 + 58 + 10 + (hasRow ? _row : 0);

  @override
  double get minExtent => topPadding + 6 + 50 + 6 + (hasRow ? _row : 0);

  @override
  bool shouldRebuild(_CatalogHeaderDelegate old) => true;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) =>
      MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: builder((shrinkOffset / (maxExtent - minExtent)).clamp(0.0, 1.0)));
}

class _CatalogHeader extends StatelessWidget {
  const _CatalogHeader({
    required this.t,
    required this.search,
    required this.focus,
    required this.query,
    required this.onQuery,
    required this.onClear,
    required this.filterCount,
    required this.onEye,
    required this.onFilters,
    required this.onOffline,
    required this.chips,
    required this.countLabel,
  });

  final double t;
  final TextEditingController search;
  final FocusNode focus;
  final String query;
  final ValueChanged<String> onQuery;
  final VoidCallback onClear;
  final int filterCount;
  final VoidCallback onEye, onFilters, onOffline;
  final List<(String, String, VoidCallback)> chips;
  final String countLabel;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final size = 48 - 8 * t;
    final typing = focus.hasFocus;
    return DecoratedBox(
      key: const ValueKey('catalog-header'),
      // на моху (PO 2026-12-20): угорі шапки немає — видно мох; коли під нею пропливають картки —
      // напівпрозора тінь моху
      decoration: BoxDecoration(
        color: kCatalogHeaderShade.withValues(alpha: kCatalogHeaderScrolledAlpha * t),
        border: Border(bottom: BorderSide(color: Colors.black.withValues(alpha: 0.18 * t))),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, top + 8 - 2 * t, 16, 10 - 4 * t),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            // поле — з рамкою навколо: усередині ≥ 48 px, як і кнопки
            height: size + 10,
            child: Row(children: [
              Expanded(child: _SearchField(controller: search, focus: focus, query: query, onChanged: onQuery, onClear: onClear)),
              // під час набору — поле на всю ширину й «Скасувати» замість кнопок
              if (typing)
                TextButton(
                  key: const ValueKey('catalog-search-cancel'),
                  style: TextButton.styleFrom(foregroundColor: const Color(0xFFFFF6DC)),
                  onPressed: () {
                    onClear();
                    focus.unfocus();
                  },
                  child: const Text('Скасувати'),
                )
              else ...[
                const SizedBox(width: 10),
                ForestEyeButton(size: size, onTap: onEye),
                const SizedBox(width: 8),
                BasketButton(size: size, count: filterCount, onTap: onFilters),
                const SizedBox(width: 8),
                BackpackButton(size: size, onTap: onOffline),
              ],
            ]),
          ),
          if (chips.isNotEmpty || query.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 28,
              child: Row(children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (final (key, label, remove) in chips)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Semantics(
                            button: true,
                            label: 'Зняти фільтр: $label',
                            child: InkWell(
                              key: ValueKey('catalog-chip-$key'),
                              onTap: remove,
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
                                decoration: BoxDecoration(color: AppTheme.darkGreen, borderRadius: BorderRadius.circular(16)),
                                child: Row(mainAxisSize: MainAxisSize.min, children: [
                                  Text(label, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                                  const SizedBox(width: 3),
                                  const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                                ]),
                              ),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ),
                const SizedBox(width: 6),
                DecoratedBox(
                  decoration: BoxDecoration(color: const Color(0xFFFFFBF0), borderRadius: BorderRadius.circular(10)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text(countLabel, key: const ValueKey('catalog-count'), style: const TextStyle(color: AppTheme.darkGreen, fontSize: 12)),
                  ),
                ),
              ]),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Пошук — смужка паперу в тоненькій сосновій рамці.
class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.focus, required this.query, required this.onChanged, required this.onClear});

  final TextEditingController controller;
  final FocusNode focus;
  final String query;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => PineFrame(
        wood: 3,
        mat: 0,
        radius: 14,
        shadowDy: 3,
        child: ColoredBox(
          color: const Color(0xFFFFFBF0),
          child: TextField(
            key: const ValueKey('catalog-search'),
            controller: controller,
            focusNode: focus,
            onChanged: onChanged,
            textInputAction: TextInputAction.search,
            // поле — на всю висоту рамки (зона дотику ≥ 48 px)
            expands: true,
            maxLines: null,
            textAlignVertical: TextAlignVertical.center,
            style: const TextStyle(fontSize: 15, color: AppTheme.darkGreen),
            decoration: InputDecoration(
              hintText: 'Пошук гриба...',
              hintStyle: const TextStyle(color: Color(0xFF5E6E62)),
              prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.darkGreen),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(tooltip: 'Очистити пошук', icon: const Icon(Icons.close_rounded), onPressed: onClear),
              // без теми полів застосунку (біле тло з обведенням) — сам папір у рамці
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              isDense: true,
              prefixIconConstraints: const BoxConstraints(minWidth: 40),
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
            ),
          ),
        ),
      );
}

/// Панель з кошика: категорія, дерево, сезон, «зараз сезон»; «Показати N видів» — застосувати.
class CatalogFilterSheet extends StatefulWidget {
  const CatalogFilterSheet({super.key, required this.all, required this.initial, this.query = ''});

  final List<CatalogSpecies> all;
  final CatalogFilters initial;
  final String query;

  @override
  State<CatalogFilterSheet> createState() => _CatalogFilterSheetState();
}

class _CatalogFilterSheetState extends State<CatalogFilterSheet> {
  late CatalogFilters _f = widget.initial;

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, color: AppTheme.darkGreen)),
      );

  Widget _chip(String key, String label, bool selected, VoidCallback onTap) => FilterChip(
        key: ValueKey(key),
        label: Text(label),
        selected: selected,
        onSelected: (_) => setState(onTap),
        selectedColor: AppTheme.darkGreen,
        labelStyle: TextStyle(color: selected ? Colors.white : AppTheme.darkGreen),
        showCheckmark: false,
      );

  @override
  Widget build(BuildContext context) {
    final trees = [for (final t in kTreeLabels.keys) if (widget.all.any((s) => s.tree.contains(t))) t];
    final seasons = [for (final k in kSeasonLabels.keys) if (widget.all.any((s) => s.seasons.contains(k))) k];
    final n = _f.apply(widget.all, widget.query).length;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Flexible(
          child: SingleChildScrollView(
            key: const ValueKey('catalog-filter-sheet'),
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('Кошик грибника', style: AppTheme.sectionTitle)),
                if (_f.count > 0)
                  TextButton(
                    key: const ValueKey('catalog-filter-reset'),
                    onPressed: () => setState(() => _f = const CatalogFilters()),
                    child: const Text('Скинути'),
                  ),
              ]),
              _section('Категорія'),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final cat in CatalogCategory.values)
                  _chip('catalog-cat-${cat.name}', cat.label, _f.category == cat, () => _f = _f.copyWith(category: cat)),
              ]),
              _section('Дерево поруч'),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final t in trees)
                  _chip('catalog-opt-$t', kTreeLabels[t] ?? t, _f.trees.contains(t),
                      () => _f = _f.copyWith(trees: _f.trees.contains(t) ? ({..._f.trees}..remove(t)) : {..._f.trees, t})),
              ]),
              _section('Сезон'),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final k in seasons)
                  _chip('catalog-season-$k', kSeasonLabels[k]!, _f.seasons.contains(k),
                      () => _f = _f.copyWith(seasons: _f.seasons.contains(k) ? ({..._f.seasons}..remove(k)) : {..._f.seasons, k})),
              ]),
              const SizedBox(height: 6),
              SwitchListTile(
                key: const ValueKey('catalog-now'),
                contentPadding: EdgeInsets.zero,
                title: const Text('🍂 Зараз сезон', style: TextStyle(color: AppTheme.darkGreen, fontWeight: FontWeight.w600)),
                value: _f.nowOnly,
                onChanged: (v) => setState(() => _f = _f.copyWith(nowOnly: v)),
              ),
            ]),
          ),
          ),
          // «Показати N видів» — завжди видно під списком фільтрів
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: FilledButton(
              key: const ValueKey('catalog-filter-apply'),
              style: FilledButton.styleFrom(backgroundColor: AppTheme.darkGreen, minimumSize: const Size.fromHeight(48)),
              onPressed: () => Navigator.of(context).pop(_f),
              child: Text('Показати $n ${_species(n)}'),
            ),
          ),
        ]),
      ),
    );
  }
}

String _species(int n) {
  final m10 = n % 10, m100 = n % 100;
  if (m10 == 1 && m100 != 11) return 'вид';
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return 'види';
  return 'видів';
}

/// Підпис прямо на моху — на кремовій плашці, щоб читався.
class _MossNote extends StatelessWidget {
  const _MossNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: const Color(0xFFFFFBF0), borderRadius: BorderRadius.circular(14)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(text, style: const TextStyle(color: AppTheme.darkGreen, fontWeight: FontWeight.w600)),
        ),
      );
}

/// Картка виду в сітці: фото, назва, латина, значок їстівності.
/// Кромка моху під мінікарткою (вирізана з генерації власника, пурпурний фон) — [kMossFringeAsset].
const double kMossFringeHeight = 52;
const double kMossFringeOverhang = 8; // < проміжку сітки (10), щоб не лізти на сусіда
const double kMossFringeBelow = 10;
/// Нижній відступ тексту, щоб мох не закривав позначку їстівності.
const double kMossFringeClearance = 28;
/// Частка низу картки, де колір їстівності тримається повним (далі згасає до назви).
const double kToneHold = 0.35;
/// Бічна смуга моху (середина тієї ж кромки + дзеркало, тайлиться без шва) — [kMossSideAsset].
const double kMossSideWidth = 16;
const double kMossSideOutside = 5;
/// Боки починаються й закінчуються під кутовими купинками верху/низу.
const double kMossSideInset = 14;
/// Бічний відступ тексту, щоб бічний мох не закривав назву.
const double kMossSideClearance = 14;
/// Верхня кромка: мох звисає з верхнього краю (дзеркально по вертикалі).
const bool kMossCapDrape = true;
const double kMossCapHeight = 34;
const double kMossCapAbove = 6;

/// Стабільно для виду (не залежить від позиції в списку чи запуску).
bool mossFlipped(String id) => id.codeUnits.fold(0, (a, c) => a + c).isOdd;

class CatalogCard extends StatelessWidget {
  const CatalogCard({super.key, required this.species});

  final CatalogSpecies species;

  @override
  Widget build(BuildContext context) {
    final tone = cardTone(species);
    final badge = tone == null ? edibilityBadge(species) : (label: tone.label, color: tone.color);
    final color = Color(badge.color);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final fringe = mossFringe(dpr, MediaQuery.sizeOf(context).width);
    // Картка «виростає» з моху: кромка моху лежить поверх низу картки,
    // трохи виходить за краї й нижче (PO 2026-12-20).
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: _cardBody(context, tone, badge, color)),
        // боки: мох повзе по лівому й правому краю, основа — назовні
        for (final left in [true, false])
          Positioned(
            left: left ? -kMossSideOutside : null,
            right: left ? null : -kMossSideOutside,
            top: kMossSideInset,
            bottom: kMossSideInset,
            width: kMossSideWidth,
            child: IgnorePointer(
              child: RotatedBox(
                // верх смуги (кущики) — всередину картки
                quarterTurns: left ? 1 : 3,
                child: DecoratedBox(
                  key: ValueKey('catalog-card-moss-${left ? 'left' : 'right'}-${species.id}'),
                  decoration: BoxDecoration(
                    image: DecorationImage(
                      image: mossSide(dpr, kMossSideWidth),
                      fit: BoxFit.fitHeight,
                      repeat: ImageRepeat.repeatX,
                      // зсув, щоб сусідні картки не були однакові
                      alignment: Alignment(mossFlipped(species.id) == left ? -1 : 0.3, 0),
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
                ),
              ),
            ),
          ),
        // верх: мох звисає з верхнього краю картки (PO 2026-12-20)
        Positioned(
          left: -kMossFringeOverhang,
          right: -kMossFringeOverhang,
          top: -kMossCapAbove,
          height: kMossCapHeight,
          child: IgnorePointer(
            child: Transform.flip(
              flipX: !mossFlipped(species.id),
              flipY: kMossCapDrape,
              child: Image(
                image: fringe,
                key: ValueKey('catalog-card-moss-top-${species.id}'),
                fit: BoxFit.fill,
                filterQuality: FilterQuality.medium,
              ),
            ),
          ),
        ),
        Positioned(
          left: -kMossFringeOverhang,
          right: -kMossFringeOverhang,
          bottom: -kMossFringeBelow,
          height: kMossFringeHeight,
          child: IgnorePointer(
            // половина карток — дзеркально, щоб мох не повторювався однаково
            child: Transform.flip(
              flipX: mossFlipped(species.id),
              child: Image(
                image: fringe,
                key: ValueKey('catalog-card-moss-${species.id}'),
                fit: BoxFit.fill,
                filterQuality: FilterQuality.medium,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _cardBody(
    BuildContext context,
    ({String label, int color, double strength, double reach})? tone,
    ({String label, int color}) badge,
    Color color,
  ) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('catalog-card-${species.id}'),
        onTap: () => context.push('/catalog/${species.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CatalogPhoto(name: species.thumb, speciesId: species.id),
                  if (species.inSeason(clock.now().month))
                    Positioned(
                      left: 8,
                      top: kMossCapHeight - kMossCapAbove - 6, // під мохом верхнього краю
                      child: Container(
                        key: ValueKey('season-now-${species.id}'),
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(color: AppTheme.success.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(20)),
                        child: const Text('Сезон', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              width: double.infinity, // градієнт на всю ширину картки
              child: DecoratedBox(
              key: ValueKey('catalog-card-tone-${species.id}'),
              // колір знизу, згасає вгору до назви (PO 2026-12-20)
              decoration: tone == null
                  ? const BoxDecoration()
                  : BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        // низ ховається під мохом — повний колір тримається до третини, далі згасає (PO 2026-12-21)
                        colors: [
                          color.withValues(alpha: tone.strength),
                          color.withValues(alpha: tone.strength),
                          color.withValues(alpha: 0),
                        ],
                        stops: [0, kToneHold, tone.reach],
                      ),
                    ),
              child: Padding(
              padding: const EdgeInsets.fromLTRB(kMossSideClearance, 8, kMossSideClearance, kMossFringeClearance),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(species.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, color: AppTheme.darkGreen)),
                  Text(species.latin,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: AppTheme.textMuted)),
                  const SizedBox(height: 6),
                  EdibilityBadge(label: badge.label, color: color, onTint: tone != null),
                ],
              ),
            ),
            ),
            ),
          ],
        ),
      ),
    );
  }
}

class EdibilityBadge extends StatelessWidget {
  const EdibilityBadge({super.key, required this.label, required this.color, this.onTint = false});

  final String label;
  final Color color;

  /// На кольоровому низі міні-картки — біла плашка з кольоровою рамкою, щоб підпис читався.
  final bool onTint;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: onTint
            ? BoxDecoration(
                color: Colors.white.withValues(alpha: 0.94),
                border: Border.all(color: color.withValues(alpha: 0.55)),
                borderRadius: BorderRadius.circular(20),
              )
            : BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
        child: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 11)),
      );
}
