import 'package:flutter/material.dart';

/// Кнопки вкладки «Профіль» (PO 2026-12-12/13): речі грибника на столі «Хатинки грибника»
/// (див. `profile_cabin.dart`). Тут — лише спільний опис кнопки та сталі анімації.

/// Яка річ лежить на столі.
enum ChestItem {
  shop, gifts, friends, sharedPicks, learn, settings,

  /// Лише на столі друга (PO 2026-12-13): ліхтар — «Наглядач», рюкзак — груповий похід.
  guardian, trip,
}

/// Темний колір підписів і значків.
const kChestInk = Color(0xFF3B2617);

/// Скільки триває оживання від дотику.
const kChestTapAnim = Duration(milliseconds: 650);

/// Через скільки після дотику відкривається екран (річ встигає зрушити).
const kChestNavDelay = Duration(milliseconds: 260);

/// Одна кнопка-річ на столі.
class ChestEntry {
  const ChestEntry({required this.key, required this.item, required this.label, required this.semantics, required this.onTap, this.badge, this.tag});

  final Key key;
  final ChestItem item;
  final String label;
  final String semantics;
  final VoidCallback onTap;

  /// Число на бирці (нові запити в друзі).
  final int? badge;

  /// Маленький напис під підписом («скоро»).
  final String? tag;
}
