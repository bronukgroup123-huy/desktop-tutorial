import 'package:flutter/widgets.dart';

/// «Лабораторія продуктивності» (PO 2026-12-25): прихований розділ налаштувань, щоб на справжньому
/// телефоні знайти, що саме гальмує. Графік кадрів поверх екрана і перемикачі, що вимикають по одному
/// важкому шару. Діє лише до перезапуску застосунку: нічого не зберігається, звичайний користувач
/// розділу не бачить (відкривається 7 дотиками до таблички «Налаштування»).
@immutable
class PerfLabFlags {
  const PerfLabFlags({
    this.unlocked = false,
    this.overlay = false,
    this.navBlur = true,
    this.edgeDecor = true,
    this.weatherAnim = true,
    this.miniMap = true,
    this.backdrop = true,
  });

  /// Розділ показано в налаштуваннях.
  final bool unlocked;

  /// Графік кадрів Flutter: верхній — малювання на GPU, нижній — побудова на процесорі.
  final bool overlay;

  /// Розмиття під навігаційною панеллю («Прогноз», «Розпізнати», «Безпека»).
  final bool navBlur;

  /// Мох, трава, кути й затискач по краях аркуша «Прогнозу».
  final bool edgeDecor;

  /// Анімація сцени погоди в записці.
  final bool weatherAnim;

  /// Мінікарта ділянки (MapLibre або її знімок).
  final bool miniMap;

  /// Картина-фон «Прогнозу» під аркушем.
  final bool backdrop;

  PerfLabFlags copyWith({
    bool? unlocked,
    bool? overlay,
    bool? navBlur,
    bool? edgeDecor,
    bool? weatherAnim,
    bool? miniMap,
    bool? backdrop,
  }) =>
      PerfLabFlags(
        unlocked: unlocked ?? this.unlocked,
        overlay: overlay ?? this.overlay,
        navBlur: navBlur ?? this.navBlur,
        edgeDecor: edgeDecor ?? this.edgeDecor,
        weatherAnim: weatherAnim ?? this.weatherAnim,
        miniMap: miniMap ?? this.miniMap,
        backdrop: backdrop ?? this.backdrop,
      );

  @override
  bool operator ==(Object other) =>
      other is PerfLabFlags &&
      other.unlocked == unlocked &&
      other.overlay == overlay &&
      other.navBlur == navBlur &&
      other.edgeDecor == edgeDecor &&
      other.weatherAnim == weatherAnim &&
      other.miniMap == miniMap &&
      other.backdrop == backdrop;

  @override
  int get hashCode => Object.hash(unlocked, overlay, navBlur, edgeDecor, weatherAnim, miniMap, backdrop);
}

/// Поточні перемикачі лабораторії. Звичайний ValueNotifier (не Riverpod): його читають і віджети
/// поза ProviderScope (аркуш, сцена погоди в тестах і вітрині).
final perfLab = ValueNotifier<PerfLabFlags>(const PerfLabFlags());

/// Перебудовує лише [builder], коли змінюються перемикачі лабораторії.
class PerfLabBuilder extends StatelessWidget {
  const PerfLabBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, PerfLabFlags lab) builder;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<PerfLabFlags>(valueListenable: perfLab, builder: (context, lab, _) => builder(context, lab));
}
