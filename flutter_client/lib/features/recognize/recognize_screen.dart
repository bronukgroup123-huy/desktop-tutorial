import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/features/catalog/catalog_browser.dart';
import 'package:flutter_client/features/recognize/recognition_flow.dart';
import 'package:flutter_client/features/recognize/recognition_history.dart';

/// Вкладка «Розпізнати» (PO 2026-12-12): закріплена шапка довідника — пошук, «лісове око» (ШІ, локальна
/// модель — ADR-006; там же історія розпізнавань), кошик (категорії й фільтри), рюкзак (усі фото на телефон).
class RecognizeScreen extends StatelessWidget {
  const RecognizeScreen({super.key});

  @override
  Widget build(BuildContext context) => const AnnotatedRegion<SystemUiOverlayStyle>(
        // на темному моху — світлі значки рядка стану
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: kMossShade,
          body: DecoratedBox(
            key: ValueKey('recognize-moss'),
            decoration: BoxDecoration(
              image: DecorationImage(
                image: AssetImage(kMossAsset),
                repeat: ImageRepeat.repeat,
                // плитка ≈ 360 dp — мох дрібний, як справжній під ногами
                scale: kMossScale,
                alignment: Alignment.topLeft,
              ),
            ),
            child: CatalogBrowser(),
          ),
        ),
      );
}

/// Фон вкладки «Розпізнати» — мох (PO 2026-12-20; безшовна плитка, картина власника).
const kMossAsset = 'assets/textures/moss.webp';

/// 1254 px плитки → ≈ 360 dp на екрані (≈ 3.5 px на dp — чітко й на щільних екранах).
const kMossScale = 1254 / 360;

/// Тінь моху: під плиткою, поки вона вантажиться, і тло закріпленої шапки над картками.
const kMossShade = Color(0xFF1F3510);

/// Історія: мініатюра, час, найімовірніший гриб і його рівень; торкнутися — повний результат.
class RecognitionHistorySheet extends ConsumerWidget {
  const RecognitionHistorySheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(recognitionHistoryProvider).valueOrNull ?? const <HistoryEntry>[];
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Історія розпізнавань',
                        style: AppTheme.sectionTitle),
                  ),
                  if (history.isNotEmpty)
                    TextButton(
                      key: const ValueKey('history-clear'),
                      onPressed: () async {
                        await RecognitionHistory.clear();
                        ref.invalidate(recognitionHistoryProvider);
                      },
                      child: const Text('Очистити'),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Зберігається лише на цьому телефоні.', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
            ),
            if (history.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 32),
                child: Text('Тут з\'являться ваші розпізнавання.', style: TextStyle(color: AppTheme.darkGreen)),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: history.length,
                  itemBuilder: (context, i) => _HistoryTile(entry: history[i]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.entry});

  final HistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final r = entry.recognition;
    final top = r.candidates.firstOrNull;
    return FutureBuilder<File?>(
      future: RecognitionHistory.thumbFile(entry),
      builder: (context, snap) {
        final file = snap.data;
        final ImageProvider thumb = file != null ? FileImage(file) : const AssetImage('assets/icons/ic_recognize.svg') as ImageProvider;
        return ListTile(
          key: ValueKey('history-${entry.id}'),
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 52,
              height: 52,
              child: file == null ? Container(color: const Color(0xfff1ece0)) : Image(image: thumb, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: const Color(0xfff1ece0))),
            ),
          ),
          title: Text(r.notMushroom ? 'Не схоже на гриб' : (top?.label.name ?? '—'), style: const TextStyle(fontWeight: FontWeight.w700, color: AppTheme.darkGreen)),
          subtitle: Text(
            [historyDate(entry.at), if (top != null && !r.notMushroom) top.likelihood.label, if (r.dangerous != null) '⚠ серед схожих отруйний'].join(' · '),
            style: TextStyle(fontSize: 12, color: r.dangerous != null ? AppTheme.danger : AppTheme.textMuted),
          ),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => HistoryResultScreen(entry: entry, thumb: thumb))),
        );
      },
    );
  }
}
