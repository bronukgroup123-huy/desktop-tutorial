import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Точка, яку карта підсвічує кільцями після «Показати на карті» з картки (PO 2026-12-19):
/// камера наводиться через `mapFocusPointProvider`, а ця точка кілька секунд «дзвенить» кільцями.
final mapHighlightPickProvider = StateProvider<String?>((ref) => null);

/// Скільки дзвенить підсвічена точка.
const kPickHighlightFor = Duration(seconds: 7);
