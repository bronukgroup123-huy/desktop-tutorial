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

/// Навігаційна панель напівпрозора (PO 2026-12-13).
/// У «Профілі» (PO 2026-12-14) — прозорий коричневий у кольорі дерева хатинки, прозорість градієнтом: верхній край,
/// що межує з хатинкою, майже прозорий, донизу панель щільнішає, щоб кремові підписи читалися. Без кромки зверху —
/// хатинка плавно перетікає в панель. В інших вкладках — поки просто трохи прозора біла (колір підберемо пізніше).
BoxDecoration navBarDecoration({required bool profile}) => profile
    ? const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x143A1E0C), Color(0x8C3A1E0C), Color(0xD93A1E0C)],
          stops: [0, 0.45, 1],
        ),
      )
    : const BoxDecoration(
        color: Color(0xE0FFFFFF),
        border: Border(top: BorderSide(color: Color(0x80F4F1E1), width: 1)),
      );

/// Підписи кнопок у «Профілі»: кремові, активна вкладка — медово-золота (PO 2026-12-14).
const kProfileNavLabel = Color(0xFFF6E7C8);
const kProfileNavLabelActive = Color(0xFFF2B648);

/// Значки кнопок у «Профілі»: більші й непрозорі; неактивні лише трохи приглушені, активний — у повному кольорі.
const kProfileNavIcon = 42.0;
const kProfileNavIdleSaturation = 0.45;

/// Матриця кольору з насиченістю [s] (1 — без змін, 0 — відтінки сірого); прозорість не змінює.
List<double> saturationMatrix(double s) {
  const r = 0.2126, g = 0.7152, b = 0.0722;
  final i = 1 - s;
  return [
    i * r + s, i * g, i * b, 0, 0,
    i * r, i * g + s, i * b, 0, 0,
    i * r, i * g, i * b + s, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

/// Тло під панеллю у «Профілі» — колір колод хатинки (видно крізь панель на екранах, відкритих у вкладці).
const kProfileNavUnderlay = Color(0xFF5A2E12);
