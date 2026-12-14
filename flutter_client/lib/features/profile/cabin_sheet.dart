import 'package:flutter/material.dart';
import 'package:flutter_client/core/app_theme.dart';

/// Нижні панелі профілю у стилі хатинки (PO 2026-12-14: «у відповідному стилі, а не просто білий фон»):
/// пергамент у дерев'яній рамі, темно-коричневе чорнило, медові перемикачі. Без розмиття — лише кольори.

/// Темне чорнило на пергаменті.
const kSheetInk = Color(0xFF3E2512);

/// Приглушене чорнило — пояснення під заголовками.
const kSheetInkMuted = Color(0xFF7A5534);

/// Мед — увімкнений перемикач, смужка прогресу.
const kSheetHoney = Color(0xFFD9842A);

const kSheetPaper = [Color(0xFFF8ECD2), Color(0xFFF0DDB6), Color(0xFFE6CC9C)];
const _wood = [Color(0xFF9A6233), Color(0xFF7A4622), Color(0xFF64381A)];

/// Відкрити нижню панель у стилі хатинки.
Future<T?> showCabinSheet<T>(BuildContext context, {required WidgetBuilder builder, bool isScrollControlled = false}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (c) => CabinSheet(child: builder(c)),
    );

/// Пергамент у дерев'яній рамі: рама зверху й по боках, кілочок-ручка, тема з коричневим чорнилом.
class CabinSheet extends StatelessWidget {
  const CabinSheet({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final theme = base.copyWith(
      textTheme: base.textTheme.apply(bodyColor: kSheetInk, displayColor: kSheetInk),
      // нова тема (не copyWith): textColor застосунку фарбує заголовки в зелений
      listTileTheme: const ListTileThemeData(
        titleTextStyle: TextStyle(fontFamily: AppTheme.serif, fontSize: 16, fontWeight: FontWeight.w700, color: kSheetInk),
        subtitleTextStyle: TextStyle(fontFamily: AppTheme.sans, fontSize: 13, height: 1.3, color: kSheetInkMuted),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled)
            ? const Color(0xFFE9DCC4)
            : s.contains(WidgetState.selected)
                ? const Color(0xFFFFF6E2)
                : const Color(0xFF9A7650)),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled)
            ? const Color(0x33A07A50)
            : s.contains(WidgetState.selected)
                ? kSheetHoney
                : const Color(0xFFEAD6B0)),
        trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected)
            ? const Color(0xFF9A5A1E)
            : s.contains(WidgetState.disabled)
                ? const Color(0x55A07A50)
                : const Color(0xFF9A7650)),
      ),
    );
    return Container(
      key: const ValueKey('cabin-sheet'),
      padding: const EdgeInsets.fromLTRB(6, 7, 6, 0),
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: _wood, stops: [0, 0.4, 1]),
        border: Border(top: BorderSide(color: Color(0xFF3B2213)), left: BorderSide(color: Color(0xFF3B2213)), right: BorderSide(color: Color(0xFF3B2213))),
      ),
      child: Container(
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: kSheetPaper, stops: [0, 0.55, 1]),
          border: Border(top: BorderSide(color: Color(0xFFB98A55)), left: BorderSide(color: Color(0xFFB98A55)), right: BorderSide(color: Color(0xFFB98A55))),
        ),
        child: Theme(
          data: theme,
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: kSheetInk),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // кілочок-ручка: темне дерево зі світлою кромкою
              Center(
                child: Container(
                  key: const ValueKey('cabin-sheet-handle'),
                  margin: const EdgeInsets.only(top: 10, bottom: 12),
                  width: 44,
                  height: 6,
                  decoration: BoxDecoration(
                    color: const Color(0xFF7A4622),
                    borderRadius: BorderRadius.circular(3),
                    border: Border(bottom: BorderSide(color: const Color(0xFFFFF1D6).withValues(alpha: 0.7))),
                  ),
                ),
              ),
              Flexible(child: child),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Заголовок панелі — як випалений на дереві: Merriweather, темне чорнило, з листочком.
class CabinSheetTitle extends StatelessWidget {
  const CabinSheetTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
        child: Row(children: [
          const Icon(Icons.eco_rounded, size: 20, color: Color(0xFF6B7F2E)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(text, style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 19, fontWeight: FontWeight.w800, color: kSheetInk)),
          ),
        ]),
      );
}

/// Тонкий розділювач з ромбиком — як на сертифікаті.
class CabinSheetDivider extends StatelessWidget {
  const CabinSheetDivider({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
        child: Row(children: [
          Expanded(child: Container(height: 1, color: const Color(0x667A5534))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Transform.rotate(angle: 0.785, child: Container(width: 6, height: 6, color: const Color(0xFF9A6233))),
          ),
          Expanded(child: Container(height: 1, color: const Color(0x667A5534))),
        ]),
      );
}

/// Смужка прогресу: темний жолобок, налитий медом (як шкала рівня).
class CabinSheetProgress extends StatelessWidget {
  const CabinSheetProgress({super.key, required this.value});

  final double value;

  @override
  Widget build(BuildContext context) => Container(
        height: 10,
        decoration: BoxDecoration(
          color: const Color(0xFF4A2C17),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: const Color(0xFF2B170B), width: 0.6),
        ),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: value.clamp(0.0, 1.0),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(5),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFFFDB8A), Color(0xFFF2A93B), Color(0xFFD9842A)],
                ),
              ),
            ),
          ),
        ),
      );
}
