import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/ui.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/shop/shop_widgets.dart';

/// «Спори» (B9.6c, ADR-021 §21.6.1): гаманець, що нараховується (після перевірок і витримки),
/// за що можна отримати, історія й що не зараховано — з причиною. Усе — із сервера
/// (`GET v1-me?spores=1`); нараховує лише сервер ланцюжками перевірок (docs/REWARD_CHAINS.md).
class SporesScreen extends ConsumerWidget {
  const SporesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spores = ref.watch(sporesProvider);
    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      appBar: AppBar(title: Text('Спори', style: AppTheme.appBarTitle)),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(sporesProvider.future),
        child: spores.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                e is ApiException ? e.userMessage : 'Не вдалося отримати спори. Перевірте інтернет.',
                key: const ValueKey('spores-error'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Center(child: TextButton(onPressed: () => ref.invalidate(sporesProvider), child: const Text('Повторити'))),
            ],
          ),
          data: (s) => _SporesBody(s: s),
        ),
      ),
    );
  }
}

class _SporesBody extends StatelessWidget {
  const _SporesBody({required this.s});

  final SporesOverview s;

  @override
  Widget build(BuildContext context) => ListView(
        key: const ValueKey('spores-list'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          AppCard(
            key: const ValueKey('spores-balance'),
            child: Row(
              children: [
                const SporeCoin(size: 44),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('У гаманці', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                      Text(s.balanceLabel, style: AppTheme.heading(24)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (s.pending.isNotEmpty) ...[
            const SectionTitle('Нараховується'),
            for (final p in s.pending) ...[
              AppTile(
                icon: Icons.hourglass_top_rounded,
                title: p.label,
                subtitle: p.statusLabel,
                trailing: p.amountLabel == null ? null : _Amount(p.amountLabel!, muted: true),
              ),
              const SizedBox(height: 6),
            ],
          ],
          const SectionTitle('Як заробити'),
          for (final w in s.earn) ...[
            AppTile(
              key: ValueKey('spores-earn-${w.id}'),
              icon: _earnIcon(w.id),
              title: w.label,
              subtitle: w.limitLabel,
              trailing: _Amount(w.amountLabel),
            ),
            const SizedBox(height: 6),
          ],
          const SectionTitle('Історія'),
          if (s.history.isEmpty)
            const Padding(
              key: ValueKey('spores-history-empty'),
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text('Поки нічого. Перший безпечний похід — і тут з\'являться спори.', style: TextStyle(color: AppTheme.textMuted)),
            )
          else
            for (final h in s.history)
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                title: Text(h.label),
                subtitle: h.dateLabel == null ? null : Text(h.dateLabel!),
                trailing: _Amount(h.deltaLabel, negative: h.delta < 0),
              ),
          if (s.rejected.isNotEmpty) ...[
            const SectionTitle('Не зараховано'),
            for (final r in s.rejected)
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: const Icon(Icons.info_outline_rounded, color: AppTheme.textMuted),
                title: Text(r.label),
                subtitle: Text([r.statusLabel, if (r.dateLabel != null) r.dateLabel!].join(' · ')),
              ),
          ],
          if (s.note != null) ...[
            const SizedBox(height: 16),
            Text(s.note!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
          ],
        ],
      );

  static IconData _earnIcon(String id) => switch (id) {
        'safe_hike' => Icons.hiking_rounded,
        'checklist' => Icons.checklist_rounded,
        'trophy' => Icons.emoji_events_rounded,
        'referral' => Icons.group_add_rounded,
        _ => Icons.auto_awesome_rounded,
      };
}

class _Amount extends StatelessWidget {
  const _Amount(this.label, {this.muted = false, this.negative = false});

  final String label;
  final bool muted;
  final bool negative;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: negative ? AppTheme.errorRed : (muted ? AppTheme.textMuted : AppTheme.darkGreen),
            ),
          ),
          const SizedBox(width: 4),
          const SporeCoin(size: 14),
        ],
      );
}
