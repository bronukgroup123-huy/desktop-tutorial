import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Скільки сторінок відкрито у вкладці «Профіль» (корінь — 1). Потрібно, щоб лише на самій вкладці хатинка
/// просвічувала крізь навігаційну панель, а на відкритих зверху екранах (магазин, друзі, налаштування) нижній край
/// сторінки не ховався під нею.
class PageDepthObserver extends NavigatorObserver {
  final depth = ValueNotifier<int>(0);
  int _count = 0;
  bool _scheduled = false;

  bool _counts(Route<dynamic>? r) => r is PageRoute;

  // Navigator повідомляє про сторінки під час побудови — значення оновлюємо після кадру.
  void _set(int v) {
    _count = v < 0 ? 0 : v;
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      depth.value = _count;
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_counts(route)) _set(_count + 1);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_counts(route)) _set(_count - 1);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_counts(route)) _set(_count - 1);
  }
}

/// Вкладка «Профіль» і все, що відкривається в ній. Свій спостерігач на кожен роутер (спостерігач можна приєднати
/// лише до одного Navigator).
final profileStackObserverProvider = Provider<PageDepthObserver>((ref) {
  final o = PageDepthObserver();
  ref.onDispose(o.depth.dispose);
  return o;
});

/// Навігаційна панель напівпрозора (PO 2026-12-13); кнопки не змінюються.
/// У «Профілі» — теплий матовий пергамент зі смужкою темного дерева зверху, у стилі хатинки: досить світлий, щоб
/// підписи кнопок (зелені й помаранчеві) читалися і над темними колодами. В інших вкладках — поки просто трохи
/// прозора біла (колір підберемо пізніше).
BoxDecoration navBarDecoration({required bool profile}) => profile
    ? const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xE6F3E3C4), Color(0xE0EBD6B0)],
        ),
        border: Border(top: BorderSide(color: Color(0xCC6B4423))),
      )
    : const BoxDecoration(
        color: Color(0xE0FFFFFF),
        border: Border(top: BorderSide(color: Color(0x80F4F1E1), width: 1)),
      );

/// Тло під панеллю у «Профілі» — колір колод хатинки (видно крізь панель на екранах, відкритих у вкладці).
const kProfileNavUnderlay = Color(0xFF5A2E12);
