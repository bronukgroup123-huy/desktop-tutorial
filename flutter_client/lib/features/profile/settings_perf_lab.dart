import 'package:flutter/material.dart';

import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter_client/core/perf_lab.dart';
import 'package:flutter_client/core/perf_frames.dart';
import 'package:flutter_client/core/ui.dart';
import 'package:flutter_client/features/profile/settings_permissions.dart' show InkGlyph, PaperSwitch;

/// Табличка «Налаштування» в балці: 7 дотиків поспіль відкривають «Лабораторію продуктивності»
/// (PO 2026-12-25) — для пошуку того, що гальмує на справжньому телефоні.
class PerfLabUnlock extends StatefulWidget {
  const PerfLabUnlock({super.key, required this.child});

  final Widget child;

  @override
  State<PerfLabUnlock> createState() => _PerfLabUnlockState();
}

class _PerfLabUnlockState extends State<PerfLabUnlock> {
  int _taps = 0;
  DateTime _last = DateTime(0);

  void _tap() {
    final now = clock.now();
    _taps = now.difference(_last) < const Duration(seconds: 1) ? _taps + 1 : 1;
    _last = now;
    if (_taps >= 7 && !perfLab.value.unlocked) {
      perfLab.value = perfLab.value.copyWith(unlocked: true);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Лабораторія продуктивності — унизу налаштувань')),
      );
    }
  }

  @override
  Widget build(BuildContext context) =>
      GestureDetector(key: const ValueKey('perf-lab-unlock'), behavior: HitTestBehavior.opaque, onTap: _tap, child: widget.child);
}

/// Перемикачі лабораторії: графік кадрів і по одному важкому шару. Діють до перезапуску застосунку.
class PerfLabSection extends StatelessWidget {
  const PerfLabSection({super.key, required this.header, required this.divider});

  final Widget header;
  final Widget divider;

  @override
  Widget build(BuildContext context) => PerfLabBuilder(builder: (context, lab) {
        if (!lab.unlocked) return const SizedBox.shrink();
        void set(PerfLabFlags next) => perfLab.value = next;
        final rows = <Widget>[
          _row('overlay', Icons.speed_rounded, 'Графік кадрів',
              'Верхній — малювання (GPU), нижній — побудова. Червоні смуги — кадр не встиг', lab.overlay,
              (v) => set(lab.copyWith(overlay: v))),
          _row('nav-blur', Icons.blur_on_rounded, 'Розмиття під панеллю', '«Прогноз», «Розпізнати», «Безпека»',
              lab.navBlur, (v) => set(lab.copyWith(navBlur: v))),
          _row('edge-decor', Icons.grass_rounded, 'Мох і трава по краях аркуша', '«Прогноз»', lab.edgeDecor,
              (v) => set(lab.copyWith(edgeDecor: v))),
          _row('weather-anim', Icons.cloud_queue_rounded, 'Анімація погоди', 'Сцена в записці «Прогнозу»',
              lab.weatherAnim, (v) => set(lab.copyWith(weatherAnim: v))),
          _row('mini-map', Icons.map_outlined, 'Мінікарта ділянки', '«Прогноз»: карта або її знімок', lab.miniMap,
              (v) => set(lab.copyWith(miniMap: v))),
          _row('backdrop', Icons.wallpaper_rounded, 'Фон під аркушем', '«Прогноз»: мох і листя за аркушем',
              lab.backdrop, (v) => set(lab.copyWith(backdrop: v))),
        ];
        return Column(
          key: const ValueKey('perf-lab'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            for (var i = 0; i < rows.length; i++) ...[if (i > 0) divider, rows[i]],
            divider,
            const _FrameSamplerPanel(),
            AppTile(
              key: const ValueKey('perf-lab-hide'),
              leading: const InkGlyph(Icons.visibility_off_outlined),
              title: 'Сховати лабораторію',
              subtitle: 'Усе повернеться як було',
              onTap: () {
                perfFrames.reset();
                set(const PerfLabFlags());
              },
            ),
          ],
        );
      });

  Widget _row(String id, IconData icon, String title, String subtitle, bool value, ValueChanged<bool> onChanged) => AppTile(
        key: ValueKey('perf-lab-$id'),
        leading: InkGlyph(icon),
        title: title,
        subtitle: subtitle,
        onTap: () => onChanged(!value),
        trailing: PaperSwitch(key: ValueKey('perf-lab-$id-switch'), label: title, value: value, onChanged: onChanged),
      );
}

/// A measurement is deliberately manual: navigate, scroll, return here,
/// stop, and read one snapshot. Never rebuild this panel for incoming frames.
class _FrameSamplerPanel extends StatelessWidget {
  const _FrameSamplerPanel();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: perfFrames,
    builder: (context, _) {
      final collecting = perfFrames.collecting;
      final report = perfFrames.summary;
      String ms(int us) => (us / 1000).toStringAsFixed(2);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppTile(
            key: const ValueKey('perf-lab-frame-sampler'),
            leading: const InkGlyph(Icons.timer_outlined),
            title: collecting ? 'Завершити замір' : 'Почати замір кадрів',
            subtitle: collecting
                ? 'Перевірте вкладки, поверніться сюди й зупиніть замір'
                : 'Тільки для діагностики у profile-збірці',
            onTap: collecting ? perfFrames.stop : perfFrames.start,
          ),
          if (!collecting && report.count > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                'Кадрів: ${report.count}\n'
                'p90: ${ms(report.frameP90)} мс; p99: ${ms(report.frameP99)} мс\n'
                'UI p90/p99: ${ms(report.uiP90)}/${ms(report.uiP99)} мс\n'
                'GPU p90/p99: ${ms(report.rasterP90)}/${ms(report.rasterP99)} мс\n'
                'Поза бюджетом 60 Гц: ${report.overBudget(16667)}; '
                '120 Гц: ${report.overBudget(8333)}\n'
                'Це час етапів кадру, не лічильник пропусків GPU.',
                key: const ValueKey('perf-lab-frame-summary'),
              ),
            ),
        ],
      );
    },
  );
}
