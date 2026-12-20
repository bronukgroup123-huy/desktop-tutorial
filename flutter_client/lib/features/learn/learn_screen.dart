import 'dart:math' as math;

import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/quiz.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/cat/cat_gift.dart';
import 'package:flutter_client/features/learn/library_scene.dart';
import 'package:flutter_client/features/learn/quiz_screen.dart';
import 'package:flutter_client/features/profile/cabin_sheet.dart';
import 'package:flutter_client/features/profile/profile_header.dart' show kLevelInk;
import 'package:flutter_client/features/shop/cabin_room.dart' show CabinSign;

/// «Навчання» (ADR-023): сім модулів від «Як працює Грибний Радар» до «Отруйних двійників», по черзі.
/// Що відкрито, скільки балів і чи є сертифікат — вирішує сервер.
/// Вигляд — «Бібліотека грибника» (PO 2026-12-16): шафа з книгами-модулями ([LibraryScene]).
class LearnScreen extends ConsumerWidget {
  const LearnScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(quizOverviewProvider);
    final data = overview.valueOrNull;
    final error = overview.hasError && data == null
        ? (overview.error is ApiException ? (overview.error as ApiException).userMessage : 'Не вдалося завантажити тести')
        : null;
    return Scaffold(
      backgroundColor: kLibraryFloor,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 0,
        foregroundColor: kLevelInk,
        iconTheme: const IconThemeData(color: kLevelInk, shadows: [Shadow(color: Color(0xCC000000), offset: Offset(0, 1.5))]),
        title: const CabinSign('Навчання'),
      ),
      body: LayoutBuilder(builder: (context, c) {
        // картина на всю висоту екрана (вузький екран — краї трохи обрізано); широкий — на всю ширину й гортається;
        // дуже видовжений — на всю ширину, нижче — та сама підлога
        final ratio = c.maxWidth / c.maxHeight;
        final narrow = ratio < kLibraryAspect && ratio > kLibraryAspect * 0.85;
        final w = narrow ? c.maxHeight * kLibraryAspect : c.maxWidth;
        final h = w / kLibraryAspect;
        final guest = data?.guestLabel != null;
        return Stack(children: [
          RefreshIndicator(
            edgeOffset: MediaQuery.paddingOf(context).top + kToolbarHeight,
            onRefresh: () => ref.refresh(quizOverviewProvider.future),
            child: ListView(
              key: const ValueKey('learn-list'),
              padding: EdgeInsets.zero,
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                SizedBox(
                  height: narrow ? c.maxHeight : math.max(h, c.maxHeight),
                  child: ClipRect(
                    child: OverflowBox(
                      minWidth: w,
                      maxWidth: w,
                      // висота — лише картини: інакше на дуже видовженому екрані її розтягує на всю висоту
                      minHeight: h,
                      maxHeight: h,
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        width: w,
                        height: h,
                        child: LibraryScene(
                          overview: data,
                          onBook: (m) => _openBook(context, ref, m, guest: guest),
                          cat: ref.watch(meProvider).valueOrNull?.isGuest == false,
                          onCatWake: (at) => wakeCatGift(ref, at),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (data == null && error == null) const Center(child: CircularProgressIndicator(color: kLevelInk)),
          if (error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: CabinSheet(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(error, textAlign: TextAlign.center, style: const TextStyle(color: kSheetInk)),
                      const SizedBox(height: 10),
                      FilledButton(style: kLibraryWoodButton, onPressed: () => ref.invalidate(quizOverviewProvider), child: const Text('Повторити')),
                    ]),
                  ),
                ),
              ),
            ),
        ]);
      }),
    );
  }

  /// Дотик до книги: відкритий чи пройдений модуль — вибір «на бали / тренування»; закритий — чому закрито.
  static Future<void> _openBook(BuildContext context, WidgetRef ref, QuizModule m, {required bool guest}) {
    final available = m.status == QuizModuleStatus.open || m.status == QuizModuleStatus.passed;
    if (available) return _ModuleChooser(module: m, guest: guest)._choose(context, ref);
    return showCabinSheet<void>(
      context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            CabinSheetTitle(m.title),
            const CabinSheetDivider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                Image.asset(kLibraryPadlock, width: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(libraryStatusLabel(m), key: const ValueKey('learn-closed'),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: kSheetInk)),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Головна кнопка — темне дерево з кремовим написом, як табличка «Навчання».
final kLibraryWoodButton = FilledButton.styleFrom(
  backgroundColor: const Color(0xFF7A4622),
  foregroundColor: kLevelInk,
  disabledBackgroundColor: const Color(0x887A4622),
  disabledForegroundColor: const Color(0xAAFFF1D6),
  minimumSize: const Size.fromHeight(48),
  side: const BorderSide(color: Color(0xFF3B2213)),
);

/// Друга кнопка — пергамент із коричневою кромкою.
final kLibraryPaperButton = OutlinedButton.styleFrom(
  backgroundColor: const Color(0xFFF8ECD2),
  foregroundColor: kSheetInk,
  side: const BorderSide(color: Color(0xFF7A4622), width: 1.2),
  minimumSize: const Size.fromHeight(48),
);

class _ModuleChooser {
  const _ModuleChooser({required this.module, required this.guest});

  final QuizModule module;
  final bool guest;

  /// Пройти на бали чи тренуватися: на бали — якщо модуль ще не зараховано, не гість і минула пауза.
  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    final wait = module.nextScoredAt;
    final scoredAllowed = module.status == QuizModuleStatus.open && !guest && (wait == null || wait.isBefore(clock.now()));
    final practice = await showCabinSheet<bool>(
      context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            CabinSheetTitle(module.title),
            const CabinSheetDivider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(libraryStatusLabel(module), style: const TextStyle(fontWeight: FontWeight.w700, color: kSheetInk)),
                const SizedBox(height: 6),
                Text(
                  '${module.questionsPerAttempt} питань-ситуацій. Зараховано — від ${module.passPercent} %. '
                  'Після спроби — пояснення до кожної відповіді.',
                  style: const TextStyle(color: kSheetInkMuted),
                ),
                const SizedBox(height: 16),
                if (scoredAllowed)
                  FilledButton(
                    key: const ValueKey('learn-start-scored'),
                    style: kLibraryWoodButton,
                    onPressed: () => Navigator.of(c).pop(false),
                    child: Text('Пройти на бали (+${module.points})'),
                  )
                else if (module.status == QuizModuleStatus.open && wait != null && !guest)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      'Наступна спроба на бали — ${_when(wait)}. Поки можна тренуватися.',
                      key: const ValueKey('learn-wait'),
                      style: const TextStyle(color: Color(0xFF9A4A12), fontWeight: FontWeight.w600),
                    ),
                  ),
                const SizedBox(height: 8),
                OutlinedButton(
                  key: const ValueKey('learn-start-practice'),
                  style: kLibraryPaperButton,
                  onPressed: () => Navigator.of(c).pop(true),
                  child: const Text('Тренування без балів'),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
    if (practice == null || !context.mounted) return;
    try {
      final attempt = await ref.read(quizRepositoryProvider).start(module.id, practice: practice);
      if (!context.mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => QuizScreen(module: module, attempt: attempt)));
      ref.invalidate(quizOverviewProvider);
      ref.invalidate(meProvider); // бали й рівень могли змінитись
    } on ApiException catch (e) {
      if (context.mounted) showToast(context, e.userMessage, isError: true);
    }
  }

  static String _when(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.day)}.${two(t.month)} о ${two(t.hour)}:${two(t.minute)}';
  }
}
