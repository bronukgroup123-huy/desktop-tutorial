import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/region.dart';
import 'package:flutter_client/data/providers.dart';

/// Вибір області на вкладці «Карта» (ADR-016 §16.4, PO 2026-12-06).
///
/// Показується, поки області немає, а також з «Змінити» на екрані завантаження карти,
/// якщо сервер дозволяє зміну (`region_change.allowed`; до першого завантаження карти — завжди,
/// ADR-016 §16.4.5). На сервер іде лише `slug`;
/// дозволено чи ні — вирішує сервер (`403 region_change_not_allowed` з поясненням).
/// Після вибору карта сама переходить до «Офлайн карта → Завантажити».
class RegionPicker extends ConsumerStatefulWidget {
  const RegionPicker({super.key, this.currentSlug, this.onDone, this.extra = false});

  /// Уже обрана область (при зміні) — її не можна обрати вдруге.
  final String? currentSlug;
  final bool extra;

  /// Після успішного вибору (напр. закрити екран зміни області).
  final VoidCallback? onDone;

  @override
  ConsumerState<RegionPicker> createState() => _RegionPickerState();
}

class _RegionPickerState extends ConsumerState<RegionPicker> {
  String _query = '';
  RegionSummary? _selected;
  bool _saving = false;
  bool _confirming = false;

  Future<void> _confirm() async {
    final region = _selected;
    if (region == null || _saving || _confirming) return;
    // Діалог відкривається до збереження і до наступного кадру.
    _confirming = true;
    bool? ok;
    try {
      ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          key: const ValueKey('region-confirm'),
          title: Text('Обрати «${region.name}»?'),
          content: Text(widget.extra ? 'Це постійний вибір додаткової області. Змінити її можна лише через підтримку. Ліміт ділянок спільний для обох областей.' :
            'Карта, ліси, прогноз і точки працюватимуть у межах цієї області. '
            'Поки офлайн карту не завантажено, область можна змінити. Після завантаження — '
            'один раз протягом доби, далі лише через підтримку.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Назад')),
            FilledButton(
              key: const ValueKey('region-confirm-ok'),
              onPressed: () => Navigator.of(c).pop(true),
              child: const Text('Обрати'),
            ),
          ],
        ),
      );
    } finally {
      _confirming = false;
    }
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      if (widget.extra) {
        await ref.read(meProvider.notifier).chooseExtraRegion(region.slug);
      } else {
        await ref.read(meProvider.notifier).chooseRegion(region.slug);
      }
      widget.onDone?.call();
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.userMessage, isError: true);
    } catch (_) {
      if (mounted) showToast(context, 'Не вдалося зберегти. Спробуйте ще раз.', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final regions = ref.watch(regionsProvider);
    final selected = _selected;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Заголовок, пояснення й пошук гортаються разом зі списком: на малому екрані з великим шрифтом
            // інакше на список не лишалось місця (PO 2026-12-19, перевірка 360×640 ×2); «Обрати» — завжди внизу.
            Expanded(
              child: CustomScrollView(
                key: const ValueKey('region-list'),
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.map_rounded, size: 32, color: AppTheme.darkGreen),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                widget.extra ? 'Оберіть додаткову область' : widget.currentSlug == null ? 'Оберіть свою область' : 'Змінити область',
                                style: AppTheme.screenTitle,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (!widget.extra) const RegionLimitCard(),
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey('region-search'),
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search_rounded),
                            hintText: 'Пошук області',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                        ),
                        const SizedBox(height: 4),
                      ],
                    ),
                  ),
                  ...regions.when(
                    loading: () => const [SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()))],
                    error: (e, _) => [
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                e is ApiException ? e.userMessage : 'Не вдалося завантажити області.',
                                textAlign: TextAlign.center,
                              ),
                              TextButton(onPressed: () => ref.invalidate(regionsProvider), child: const Text('Повторити')),
                            ],
                          ),
                        ),
                      ),
                    ],
                    data: (list) {
                      final shown = list
                          .where((r) => r.slug != widget.currentSlug)
                          .where((r) => _query.isEmpty || r.name.toLowerCase().contains(_query))
                          .toList();
                      if (shown.isEmpty) {
                        return const [SliverFillRemaining(hasScrollBody: false, child: Center(child: Text('Нічого не знайдено')))];
                      }
                      return [
                        SliverList.builder(
                          itemCount: shown.length,
                          itemBuilder: (context, i) {
                            final r = shown[i];
                            final on = r.slug == selected?.slug;
                            return ListTile(
                              key: ValueKey('region-${r.slug}'),
                              dense: true,
                              title: Text(r.name),
                              selected: on,
                              selectedColor: AppTheme.darkGreen,
                              trailing: Icon(
                                on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                                color: on ? AppTheme.darkGreen : AppTheme.hairline,
                              ),
                              onTap: () => setState(() => _selected = r),
                            );
                          },
                        ),
                      ];
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: const ValueKey('region-choose'),
              onPressed: selected != null && !_saving ? _confirm : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.darkGreen,
                minimumSize: const Size.fromHeight(50),
              ),
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Text(selected == null ? 'Оберіть область зі списку' : 'Обрати «${selected.name}»'),
            ),
          ],
        ),
      ),
    );
  }
}

/// «Скільки областей можна мати» — чітко й до вибору (PO 2026-12-06).
class RegionLimitCard extends StatelessWidget {
  const RegionLimitCard({super.key});

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('region-limit'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.tint,
          borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _LimitRow(
              icon: Icons.looks_one_rounded,
              color: AppTheme.darkGreen,
              text: 'Обирається лише одна область — карта, ліси, прогноз і точки працюють у її межах.',
            ),
            const SizedBox(height: 8),
            const _LimitRow(icon: Icons.lock_outline, color: AppTheme.darkGreen,
              text: 'Дві області — у Pro.'),
            const SizedBox(height: 8),
            Text(
              'Помилились? Поки офлайн карту не завантажено, область можна змінити. '
              'Після завантаження — один раз протягом доби.',
              style: TextStyle(fontSize: 13, color: AppTheme.textMuted),
            ),
          ],
        ),
      );
}

class _LimitRow extends StatelessWidget {
  const _LimitRow({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600))),
        ],
      );
}

/// Окремий екран зміни області (з «Змінити» на екрані завантаження карти).
class ChangeRegionScreen extends StatelessWidget {
  const ChangeRegionScreen({super.key, required this.currentSlug});

  final String currentSlug;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0),
        body: RegionPicker(currentSlug: currentSlug, onDone: () => Navigator.of(context).pop()),
      );
}
