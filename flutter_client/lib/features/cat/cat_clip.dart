/// Кліпи кота хатинки (PROD-004, PO 2026-12-16): анімовані WebP з роликів власника,
/// згенеровані `tool/art/cat_sprites.py` разом із `cat_clips.g.dart`.
///
/// Одиниці — «ref»: пікселі ролика кроку. Точка кота — місце на підлозі, від якого відкладено полотно
/// кліпу ([left], [top] — від лінії підлоги вгору від'ємне); кіт дивиться праворуч, [move] — на скільки
/// він іде вперед за кадр (лапа на підлозі не ковзає).
library;

enum CatClipId {
  /// Крок по колу.
  walk,

  /// Іде, гальмує й сідає.
  sit,

  /// Сидить, вмивається (по колу: кінець = початок).
  wash,

  /// Сидить → лягає клубочком.
  lie,

  /// Спить, дихає (по колу).
  sleep,

  /// Спить → розплющує очі → знову спить (від дотику).
  stir,

  /// Прокидається, потягується, встає й іде (кінець — поза кроку).
  wake,

  /// Іде → зупиняється, дивиться на вас і нявкає → іде далі.
  meow,
}

class CatClip {
  const CatClip({
    required this.asset,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.ms,
    required this.move,
  });

  final String asset;
  final double left;
  final double top;
  final double width;
  final double height;

  /// Тривалість кожного кадру, мс.
  final List<int> ms;

  /// Рух уперед за кожен кадр, ref.
  final List<double> move;

  int get frames => ms.length;

  int get totalMs => ms.fold(0, (a, b) => a + b);

  /// Скільки кіт проходить за весь кліп, ref.
  double get distance => move.fold(0.0, (a, b) => a + b);
}
