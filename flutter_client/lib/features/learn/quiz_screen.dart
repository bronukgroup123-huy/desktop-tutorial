import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/quiz.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/learn/library_scene.dart' show kLibrarySeal;
import 'package:flutter_client/features/learn/notebook_page.dart';
import 'package:flutter_client/features/profile/cabin_sheet.dart' show CabinSheetProgress;
import 'package:flutter_client/features/profile/profile_header.dart' show kLevelInk;
import 'package:flutter_client/features/shop/cabin_room.dart' show CabinSign;
import 'package:flutter_client/features/rewards/reward_fx.dart';

/// Спроба тесту: по одному питанню на екрані, наприкінці — «Здати» і розбір із поясненнями (ADR-023 §23.2).
/// Правильних відповідей клієнт не знає — їх і підсумок віддає сервер після здачі.
/// Вигляд — сторінка зошита грибника на темному дереві (PO 2026-12-16).
class QuizScreen extends ConsumerStatefulWidget {
  const QuizScreen({super.key, required this.module, required this.attempt});

  final QuizModule module;
  final QuizAttempt attempt;

  @override
  ConsumerState<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends ConsumerState<QuizScreen> {
  int _index = 0;
  bool _busy = false;
  QuizResult? _result;

  /// Відповіді: питання → вибрані варіанти (для «порядку» — поточний порядок).
  late final Map<String, List<String>> _answers = {
    for (final q in widget.attempt.questions)
      q.id: q.kind == QuizKind.order ? [for (final o in q.options) o.id] : <String>[],
  };

  List<QuizQuestion> get _qs => widget.attempt.questions;

  bool _answered(QuizQuestion q) => q.kind == QuizKind.order || _answers[q.id]!.isNotEmpty;

  Future<void> _submit() async {
    setState(() => _busy = true);
    try {
      final r = await ref.read(quizRepositoryProvider).submit(widget.attempt.id, _answers);
      if (!mounted) return;
      setState(() => _result = r);
      // бали — медовими краплями в шкалу рівня (гостям і в тренуванні балів немає)
      if (r.pointsAwarded > 0) showReward(context, RewardCurrency.points, r.pointsAwarded, label: 'за тест');
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.userMessage, isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Scaffold(
      backgroundColor: kNotebookDesk.first,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 0,
        foregroundColor: kLevelInk,
        iconTheme: const IconThemeData(color: kLevelInk),
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: CabinSign(widget.attempt.practice ? 'Тренування' : widget.module.title),
        ),
      ),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: kNotebookDesk),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
            child: result != null ? QuizResultView(result: result) : _question(context),
          ),
        ),
      ),
    );
  }

  Widget _question(BuildContext context) {
    if (_qs.isEmpty) return const Center(child: Text('Питань поки немає'));
    final q = _qs[_index];
    final last = _index == _qs.length - 1;
    final hint = switch (q.kind) {
      QuizKind.single => 'Оберіть одну відповідь',
      QuizKind.multi => 'Оберіть усі правильні',
      QuizKind.order => 'Перетягніть у правильному порядку',
    };
    return Column(children: [
      Expanded(
        child: NotebookPage(
          child: LayoutBuilder(builder: (context, c) {
            final pad = NotebookPage.pagePadding(c.biggest, extraTop: -44, extraBottom: -40);
            return PageFade(padding: pad, child: ListView(
              key: ValueKey('quiz-question-${q.id}'),
              padding: pad,
              children: [
                // номер питання й смужка — угорі між малюнками
                Center(
                  child: Column(children: [
                    Text('Питання ${_index + 1} з ${_qs.length}',
                        style: const TextStyle(color: kPagePencil, fontWeight: FontWeight.w700, fontSize: 13)),
                    const SizedBox(height: 4),
                    SizedBox(width: 140, child: CabinSheetProgress(value: (_index + 1) / _qs.length)),
                  ]),
                ),
                const SizedBox(height: 22),
                Text(q.prompt, style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 17, height: 1.35, fontWeight: FontWeight.w800, color: kPageInk)),
                const SizedBox(height: 6),
                Text(hint, style: const TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: kPagePencil)),
                const SizedBox(height: 10),
                if (q.kind == QuizKind.order) _orderList(q) else ..._choiceList(q),
              ],
            ));
          }),
        ),
      ),
      const SizedBox(height: 10),
      Row(children: [
        if (_index > 0)
          OutlinedButton(style: kPagePaperButton, onPressed: _busy ? null : () => setState(() => _index--), child: const Text('Назад')),
        const Spacer(),
        FilledButton(
          key: const ValueKey('quiz-next'),
          style: kPageWoodButton,
          onPressed: _busy || !_answered(q) ? null : (last ? _submit : () => setState(() => _index++)),
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: kLevelInk))
              : Text(last ? 'Здати' : 'Далі'),
        ),
      ]),
    ]);
  }

  List<Widget> _choiceList(QuizQuestion q) {
    final chosen = _answers[q.id]!;
    return [
      for (final o in q.options)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Material(
            color: chosen.contains(o.id) ? kPageMarker : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              key: ValueKey('quiz-option-${q.id}-${o.id}'),
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() {
                if (q.kind == QuizKind.single) {
                  chosen
                    ..clear()
                    ..add(o.id);
                } else {
                  chosen.contains(o.id) ? chosen.remove(o.id) : chosen.add(o.id);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 2, 8, 2),
                child: Row(children: [
                  Icon(
                    q.kind == QuizKind.single
                        ? (chosen.contains(o.id) ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded)
                        : (chosen.contains(o.id) ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded),
                    color: chosen.contains(o.id) ? kPageInk : kPagePencil,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(o.text, style: TextStyle(fontSize: 15, height: 1.3, color: kPageInk,
                          fontWeight: chosen.contains(o.id) ? FontWeight.w700 : FontWeight.w400)),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
    ];
  }

  Widget _orderList(QuizQuestion q) {
    final order = _answers[q.id]!;
    String text(String id) => q.options.firstWhere((o) => o.id == id).text;
    return ReorderableListView(
      key: ValueKey('quiz-order-${q.id}'),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: true,
      // newIndex уже враховує вилучений елемент
      onReorderItem: (from, to) => setState(() => order.insert(to, order.removeAt(from))),
      children: [
        for (final (i, id) in order.indexed)
          Padding(
            key: ValueKey('quiz-order-item-$id'),
            padding: const EdgeInsets.only(bottom: 8),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0x22FFF8E8),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0x667A5534)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 6, 10),
                child: Row(children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: kPageInk, width: 1.4)),
                    child: Text('${i + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: kPageInk)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(text(id), style: const TextStyle(fontSize: 15, color: kPageInk))),
                  const Icon(Icons.drag_handle_rounded, color: kPagePencil),
                ]),
              ),
            ),
          ),
      ],
    );
  }
}

/// Підсумок спроби й розбір: що ви обрали, що правильно, пояснення, джерело, «Помилка в питанні».
class QuizResultView extends ConsumerWidget {
  const QuizResultView({super.key, required this.result});

  final QuizResult result;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = result;
    final color = r.passed ? kPageGreen : kPageRed;
    return NotebookPage(
      child: LayoutBuilder(builder: (context, c) {
        final pad = NotebookPage.pagePadding(c.biggest, extraTop: -20, extraBottom: -40);
        return PageFade(padding: pad, child: ListView(
            key: const ValueKey('quiz-result'),
            padding: pad,
            children: [
              Row(children: [
                // зараховано — зелена сургучна печатка, як на книзі в бібліотеці
                if (r.passed)
                  Transform.rotate(angle: -0.18, child: Image.asset(kLibrarySeal, width: 58))
                else
                  const Icon(Icons.replay_rounded, color: kPageRed, size: 34),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('${r.correct} з ${r.total} · ${r.percent} %',
                      style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 21, fontWeight: FontWeight.w800, color: kPageInk)),
                ),
              ]),
              const SizedBox(height: 8),
              Text(r.resultLabel, key: const ValueKey('quiz-result-label'), style: TextStyle(color: color, fontWeight: FontWeight.w700, height: 1.3)),
              const PageRule(),
              const Text('Розбір', style: TextStyle(fontFamily: AppTheme.serif, fontSize: 17, fontWeight: FontWeight.w800, color: kPageInk)),
              const SizedBox(height: 4),
              for (final (i, item) in r.review.indexed) _ReviewCard(n: i + 1, item: item),
              const SizedBox(height: 8),
              Center(
                child: FilledButton(style: kPageWoodButton, onPressed: () => Navigator.of(context).pop(), child: const Text('Готово')),
              ),
            ],
          ));
      }),
    );
  }
}

class _ReviewCard extends ConsumerWidget {
  const _ReviewCard({required this.n, required this.item});

  final int n;
  final QuizReviewItem item;

  Future<void> _report(BuildContext context, WidgetRef ref) async {
    // null — скасовано; '' — без коментаря
    final comment = await showDialog<String>(context: context, builder: (_) => const _ReportDialog());
    if (comment == null || !context.mounted) return;
    try {
      await ref.read(quizRepositoryProvider).report(item.id, comment: comment.isEmpty ? null : comment);
      if (context.mounted) showToast(context, 'Дякуємо! Перевіримо це питання');
    } on ApiException catch (e) {
      if (context.mounted) showToast(context, e.userMessage, isError: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ok = item.isCorrect;
    final yours = item.chosen.isEmpty ? '—' : item.chosen.map(item.textOf).join(item.kind == QuizKind.order ? ' → ' : '; ');
    final right = item.correct.map(item.textOf).join(item.kind == QuizKind.order ? ' → ' : '; ');
    return Padding(
      key: ValueKey('quiz-review-${item.id}'),
      padding: const EdgeInsets.only(top: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(ok ? Icons.check_circle_rounded : Icons.cancel_rounded, color: ok ? kPageGreen : kPageRed, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text('$n. ${item.prompt}', style: const TextStyle(fontWeight: FontWeight.w700, color: kPageInk, height: 1.3))),
        ]),
        if (item.critical && !ok)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Критичне питання — у лісі така помилка може бути останньою',
                style: TextStyle(color: kPageRed, fontWeight: FontWeight.w700, fontSize: 13)),
          ),
        if (!ok) ...[
          const SizedBox(height: 6),
          Text('Ваша відповідь: $yours', style: const TextStyle(fontSize: 13, color: kPagePencil)),
        ],
        const SizedBox(height: 4),
        Text('Правильно: $right', style: const TextStyle(fontSize: 13, color: kPageGreen, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(item.explanation, style: const TextStyle(color: kPageInk, height: 1.35)),
        const SizedBox(height: 4),
        Text('Джерело: ${item.source}', style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: kPagePencil)),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: ValueKey('quiz-report-${item.id}'),
            style: TextButton.styleFrom(foregroundColor: kPagePencil),
            onPressed: () => _report(context, ref),
            icon: const Icon(Icons.flag_outlined, size: 18),
            label: const Text('Помилка в питанні'),
          ),
        ),
        const PageRule(),
      ]),
    );
  }
}

/// «Помилка в питанні?» — необов'язковий коментар; поле живе разом із діалогом.
class _ReportDialog extends StatefulWidget {
  const _ReportDialog();

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Помилка в питанні?'),
        content: TextField(
          key: const ValueKey('quiz-report-comment'),
          controller: _ctrl,
          maxLength: 500,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'Що не так (необов\'язково)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Скасувати')),
          FilledButton(
            key: const ValueKey('quiz-report-send'),
            onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
            child: const Text('Надіслати'),
          ),
        ],
      );
}
