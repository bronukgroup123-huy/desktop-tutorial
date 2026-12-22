import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Скільки сторінок відкрито у вкладці «Профіль» (корінь — 1). Потрібно, щоб лише на самій вкладці хатинка
/// просвічувала крізь навігаційну панель, а на відкритих зверху екранах (магазин, друзі, налаштування) нижній край
/// сторінки не ховався під нею.
class PageDepthObserver extends NavigatorObserver {
  final depth = ValueNotifier<int>(0);

  /// Верхня сторінка — кімната хатинки ([kSeeThroughRoute]: магазин, «Спори»): її картина теж просвічує крізь
  /// панель (PO 2026-12-15), а сторінка сама залишає знизу місце під панель.
  final seeThrough = ValueNotifier<bool>(false);
  final _pages = <Route<dynamic>>[];
  bool _scheduled = false;

  bool _counts(Route<dynamic>? r) => r is PageRoute;

  // Navigator повідомляє про сторінки під час побудови — значення оновлюємо після кадру.
  void _changed() {
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      depth.value = _pages.length;
      seeThrough.value = _pages.isNotEmpty && _pages.last.settings.name == kSeeThroughRoute;
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (!_counts(route)) return;
    _pages.add(route);
    _changed();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_pages.remove(route)) _changed();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_pages.remove(route)) _changed();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : _pages.indexOf(oldRoute);
    if (i >= 0) _pages.removeAt(i);
    if (_counts(newRoute)) _pages.insert(i >= 0 ? i : _pages.length, newRoute!);
    _changed();
  }
}

/// Ім'я сторінки, чия картина просвічує крізь навігаційну панель (магазин, «Спори»).
const kSeeThroughRoute = 'cabin-room';

/// Відкрити кімнату хатинки так, щоб навігаційна панель над нею була прозорою.
Route<void> seeThroughRoute(Widget screen) =>
    MaterialPageRoute<void>(settings: const RouteSettings(name: kSeeThroughRoute), builder: (_) => screen);

/// Вкладка «Профіль» і все, що відкривається в ній. Свій спостерігач на кожен роутер (спостерігач можна приєднати
/// лише до одного Navigator).
final profileStackObserverProvider = Provider<PageDepthObserver>((ref) {
  final o = PageDepthObserver();
  ref.onDispose(o.depth.dispose);
  ref.onDispose(o.seeThrough.dispose);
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
          colors: [Color(0x003A1E0C), Color(0x523A1E0C), Color(0xA63A1E0C)],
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

/// Вкладка «Розпізнати»: мох просвічує крізь панель лише на самій вкладці; екрани, відкриті в ній
/// (історія, камера), закінчуються над панеллю (PO 2026-12-20).
final recognizeStackObserverProvider = Provider<PageDepthObserver>((ref) {
  final o = PageDepthObserver();
  ref.onDispose(o.depth.dispose);
  ref.onDispose(o.seeThrough.dispose);
  return o;
});

/// Панель у «Розпізнати» — прозора мутно-зелена: розмите скло з відтінком моху (PO 2026-12-20).
/// Верх легший — мох плавно переходить у панель; донизу щільніше, щоб підписи читалися.
const kRecognizeNavBlur = 12.0;
const kRecognizeNavDecoration = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x4D2F4A1C), Color(0x8C2A4419), Color(0xB3223A14)],
    stops: [0, 0.45, 1],
  ),
  border: Border(top: BorderSide(color: Color(0x33DDEBC4), width: 1)),
);

/// Підписи кнопок у «Розпізнати»: світлі кремові, активна — медово-золота, як у «Профілі».
const kRecognizeNavLabel = Color(0xFFEFF3DF);

/// Вкладка «Безпека»: туристична мапа просвічує крізь панель лише на самій вкладці; екрани, відкриті в ній
/// (SOS, компас, довідки), закінчуються над панеллю (PO 2026-12-21).
final safetyStackObserverProvider = Provider<PageDepthObserver>((ref) {
  final o = PageDepthObserver();
  ref.onDispose(o.depth.dispose);
  ref.onDispose(o.seeThrough.dispose);
  return o;
});

/// Панель у «Безпеці» — так само розмите скло, як у «Розпізнати», але в темно-зеленому кольорі вкладки
/// (PO 2026-12-21): верх легший — горизонталі мапи плавно переходять у панель; донизу щільніше.
const kSafetyNavDecoration = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x5214532D), Color(0x9614532D), Color(0xC40F3F22)],
    stops: [0, 0.45, 1],
  ),
  border: Border(top: BorderSide(color: Color(0x40DDEBC4), width: 1)),
);

/// Вкладка «Прогноз»: лісова підстилка просвічує крізь панель лише на самій вкладці; аркуші, відкриті
/// в ній, закінчуються над панеллю (UI-048, PO 2026-12-22).
final forecastStackObserverProvider = Provider<PageDepthObserver>((ref) {
  final o = PageDepthObserver();
  ref.onDispose(o.depth.dispose);
  ref.onDispose(o.seeThrough.dispose);
  return o;
});

/// Панель у «Прогнозі» — розмите скло в коричнево-зеленому кольорі лісової підстилки: верх легший,
/// донизу щільніше, щоб підписи читалися.
const kForecastNavDecoration = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x59342E14), Color(0x99312B12), Color(0xC7271F0C)],
    stops: [0, 0.45, 1],
  ),
  border: Border(top: BorderSide(color: Color(0x40EADDB8), width: 1)),
);
