import 'package:flutter/material.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/models/catalog.dart';
import 'package:flutter_client/data/models/forest_zone.dart';

/// Зведення лісу на карті (B2.5; рішення PO 2026-12-02, BLK-016): тип, вік, площа і
/// «Зараз у сезоні тут» — їстівні гриби з довідника, що ростуть у такому лісі цього місяця.
/// Без даних спільноти (скільки точок поруч не показуємо — як і теплову карту, ADR-010 §10.7).
/// Це не прогноз: прогноз — лише для ділянки аналізу (ADR-015), кнопка веде туди.

/// Породи, що належать до загального типу лісу.
const _coniferous = {'pine', 'spruce', 'coniferous'};
const _deciduous = {'oak', 'birch', 'aspen', 'alder', 'beech', 'hornbeam', 'deciduous'};

/// Наскільки гриб пасує до лісу: 2 — та сама порода, 1 — той самий загальний тип, 0 — ні.
/// Сосняк: гриби «соснові» (2), «хвойних» і «мішаних» лісів (1); гриб ялинників — ні.
/// Загальний «хвойний»: будь-який хвойний гриб (1). Мішаний ліс: будь-який лісовий гриб (1).
int _treeMatch(CatalogSpecies s, String? forestType) {
  if (forestType == null || s.tree.isEmpty) return 0;
  if (s.tree.contains(forestType)) return 2;
  if (forestType == 'mixed') return 1;
  final group = _coniferous.contains(forestType)
      ? _coniferous
      : _deciduous.contains(forestType)
          ? _deciduous
          : null;
  if (group == null) return s.tree.contains('mixed') ? 1 : 0;
  final generic = group == _coniferous ? 'coniferous' : 'deciduous';
  if (forestType == generic) return s.tree.any(group.contains) ? 1 : 0;
  return s.tree.contains(generic) || s.tree.contains('mixed') ? 1 : 0;
}

/// До [limit] їстівних (і умовно їстівних) грибів сезону [month], що ростуть у лісі [forestType].
/// Отруйні й неїстівні — ніколи (як у прогнозі, B2.4). Спершу та сама порода, потім пік сезону,
/// потім Топ-20 і популярні.
List<CatalogSpecies> forestSeasonSpecies(Iterable<CatalogSpecies> species, String? forestType, int month, {int limit = 3}) {
  final scored = <(CatalogSpecies, double)>[];
  for (final s in species) {
    if (s.edibility != 'edible' && s.edibility != 'conditionally_edible') continue;
    if (!s.months.contains(month)) continue;
    final match = _treeMatch(s, forestType);
    if (match == 0) continue;
    var score = match * 10.0;
    if (s.peakMonths.contains(month)) score += 3;
    if (s.top20) score += 2;
    if (s.popular) score += 1;
    if (s.edibility == 'conditionally_edible') score -= 1;
    scored.add((s, score));
  }
  scored.sort((a, b) {
    final c = b.$2.compareTo(a.$2);
    return c != 0 ? c : a.$1.name.compareTo(b.$1.name);
  });
  return [for (final e in scored.take(limit)) e.$1];
}

/// Картка лісу під пальцем: тип і вік, площа, гриби сезону (дотик — сторінка довідника),
/// «Прогноз для цього місця» — режим аналізу ділянки з центром тут.
class ForestSummaryCard extends StatelessWidget {
  const ForestSummaryCard({
    super.key,
    required this.zone,
    required this.species,
    required this.onClose,
    required this.onSpecies,
    required this.onAnalyze,
  });

  final ForestZone zone;
  final List<CatalogSpecies> species;
  final VoidCallback onClose;
  final ValueChanged<String> onSpecies;
  final VoidCallback onAnalyze;

  @override
  Widget build(BuildContext context) {
    final title = zone.standAgeYears == null ? zone.typeLabel : '${zone.typeLabel}, ~${zone.standAgeYears} р.';
    // Джерело типу (OSM / супутник) користувачу не показуємо — рішення PO 2026-11-14.
    return Material(
      key: const ValueKey('forest-label'),
      color: Colors.white,
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: zone.typeColor, width: 2)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.forest_rounded, size: 16, color: zone.typeColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, color: AppTheme.darkGreen),
                  ),
                ),
                IconButton(
                  key: const ValueKey('forest-close'),
                  tooltip: 'Закрити',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close_rounded, size: 18, color: AppTheme.textMuted),
                  onPressed: onClose,
                ),
              ],
            ),
            if (zone.areaLabel != null)
              Text(zone.areaLabel!, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
            if (species.isNotEmpty) ...[
              const SizedBox(height: 6),
              const Text(
                'Зараз у сезоні в такому лісі',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.darkGreen),
              ),
              const SizedBox(height: 2),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final s in species)
                    ActionChip(
                      key: ValueKey('forest-species-${s.id}'),
                      visualDensity: VisualDensity.compact,
                      label: Text(s.name, style: const TextStyle(fontSize: 12)),
                      onPressed: () => onSpecies(s.id),
                    ),
                ],
              ),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('forest-analyze'),
                icon: const Icon(Icons.insights_rounded, size: 18),
                label: const Text('Прогноз для цього місця'),
                onPressed: onAnalyze,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
