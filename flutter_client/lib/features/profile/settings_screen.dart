import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/catalog/catalog_offline.dart';
import 'package:flutter_client/features/profile/avatar_picker_screen.dart';
import 'package:flutter_client/features/profile/profile_setup_screen.dart';
import 'package:flutter_client/features/recognize/ai_model.dart';
import 'package:flutter_client/features/safety/hike/hike_controller.dart' show trailGraphProvider;
import 'package:flutter_client/core/ui.dart';
import 'package:flutter_client/features/profile/cabin_sheet.dart' show CabinSheetDivider, CabinSheetProgress, CabinSheetTitle;
import 'package:flutter_client/features/shop/cabin_room.dart';

/// «Налаштування» з профілю (PO 2026-11-21): дані без інтернету, область, акаунт (ім'я й нік,
/// аватар, вийти, видалити). У гостя — лише дані без інтернету й область.
/// Вигляд (PO 2026-12-17): кімната хатинки — майстерня грибника, розділи — аркуші на цвяшках.
class ProfileSettingsScreen extends ConsumerWidget {
  const ProfileSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).valueOrNull;
    final guest = me == null || me.isGuest;
    // майстерня грибника (PO 2026-12-17): картина на весь екран, розділи — аркуші на цвяшках на її стіні
    return CabinRoom(
      asset: kWorkshopAsset,
      title: 'Налаштування',
      backgroundKey: const ValueKey('settings-workshop'),
      overlay: const CabinGarland(beam: kWorkshopBeam),
      child: ListView(
        key: const ValueKey('settings-list'),
        // угорі — мотузка з пучками під балкою; знизу — запас під прозору навігаційну панель
        padding: EdgeInsets.fromLTRB(26, 64, 26, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          const _Note(title: 'Дані без інтернету', child: _OfflineGroup()),
          _Note(
            title: 'Область',
            child: AppTile(
              key: const ValueKey('profile-region'),
              leading: const InkStamp('region'),
              title: me?.homeRegion?.name ?? 'Область не вибрано',
              subtitle: me?.regionChange.reasonLabel ?? '',
              // Без області — на карту, там вибір (ADR-016 §16.4).
              onTap: me != null && me.homeRegion == null ? () => context.go('/map') : null,
            ),
          ),
          if (!guest)
            _Note(
              title: 'Акаунт',
              child: Column(children: [
                AppTile(
                  key: const ValueKey('settings-identity'),
                  leading: const InkStamp('id_card'),
                  title: 'Ім\'я й нік',
                  subtitle: [me.name ?? '', if (me.handle != null) '@${me.handle}'].where((x) => x.isNotEmpty).join(' · '),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EditIdentityScreen())),
                ),
                const CabinSheetDivider(),
                AppTile(
                  key: const ValueKey('settings-avatar'),
                  leading: const InkStamp('avatar'),
                  title: 'Аватар',
                  subtitle: 'Готові аватари за рівнями',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AvatarPickerScreen())),
                ),
                const CabinSheetDivider(),
                AppTile(
                  key: const ValueKey('profile-sign-out'),
                  leading: const InkStamp('logout'),
                  title: 'Вийти',
                  onTap: () {
                    Navigator.of(context).pop();
                    ref.read(authRepositoryProvider).signOut();
                  },
                ),
                const CabinSheetDivider(),
                // небезпечна дія — проста, червоним чорнилом, без прикрас (PO 2026-12-17)
                AppTile(
                  key: const ValueKey('profile-delete'),
                  leading: const InkStamp('delete', danger: true),
                  title: 'Видалити акаунт',
                  subtitle: 'Назавжди: профіль, точки, ділянки, рейтинг',
                  danger: true,
                  onTap: () async {
                    if (await _confirmDelete(context, ref) && context.mounted) Navigator.of(context).pop();
                  },
                ),
              ]),
            ),
        ],
      ),
    );
  }
}

/// Розділ налаштувань — аркуш пергаменту на цвяху: випалений заголовок, нижче плитки коричневим чорнилом.
class _Note extends StatelessWidget {
  const _Note({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: CabinWallNote(
          padding: const EdgeInsets.fromLTRB(6, 20, 6, 8),
          // дотик — теплий медовий відблиск на папері, а не сірий
          child: Theme(
            data: Theme.of(context).copyWith(splashColor: const Color(0x33D9842A), highlightColor: const Color(0x1FD9842A)),
            child: PaperInk(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Semantics(header: true, child: CabinSheetTitle(title)),
              child,
            ]),
          ),
          ),
        ),
      );
}

Future<bool> _confirmDelete(BuildContext context, WidgetRef ref) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      key: const ValueKey('delete-confirm'),
      title: const Text('Видалити акаунт назавжди?'),
      content: const Text(
        'Буде видалено профіль, нік, приватні й публічні точки, ділянки, рейтинг і рівень. '
        'Відновити це неможливо.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Скасувати')),
        FilledButton(
          key: const ValueKey('delete-yes'),
          style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
          onPressed: () => Navigator.of(c).pop(true),
          child: const Text('Видалити'),
        ),
      ],
    ),
  );
  if (yes != true) return false;
  try {
    await ref.read(meProvider.notifier).deleteAccount();
    return true;
  } catch (_) {
    if (context.mounted) showToast(context, 'Не вдалося видалити акаунт. Перевірте інтернет і спробуйте ще раз.', isError: true);
    return false;
  }
}

/// «Офлайн дані» — кнопка з підсумком (скільки з чотирьох уже на телефоні й скільки місця);
/// натиснули — розгортається список: карта, стежки, фото довідника, ШІ.
class _OfflineGroup extends ConsumerStatefulWidget {
  const _OfflineGroup();

  @override
  ConsumerState<_OfflineGroup> createState() => _OfflineGroupState();
}

class _OfflineGroupState extends ConsumerState<_OfflineGroup> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final slug = ref.watch(meProvider.select((m) => m.valueOrNull?.homeRegion?.slug));
    final map = slug == null ? null : ref.watch(localBasemapProvider(slug)).valueOrNull;
    final trails = slug == null ? null : ref.watch(_trailsMetaProvider(slug)).valueOrNull;
    final photos = ref.watch(catalogOfflineProvider);
    final ai = ref.watch(aiModelProvider);
    final ready = [map != null, trails != null, photos.complete, ai.ready].where((x) => x).length;
    final bytes = (map?.meta.bytes ?? 0) + (trails ?? 0) + photos.savedBytes + (ai.installed?.totalBytes ?? 0);
    final summary = '$ready з 4 на телефоні${bytes > 0 ? ' · ${_OfflineData.mb(bytes)}' : ''}';
    return Column(
      children: [
        AppTile(
          key: const ValueKey('profile-offline'),
          leading: InkStamp(ready == 4 ? 'offline_ready' : 'offline'),
          title: 'Офлайн дані',
          subtitle: summary,
          trailing: AnimatedRotation(
            turns: _open ? 0.5 : 0,
            duration: const Duration(milliseconds: 200),
            child: const Icon(Icons.expand_more_rounded, color: PaperInk.ink),
          ),
          onTap: () => setState(() => _open = !_open),
        ),
        // скільки з чотирьох уже на телефоні — медова смужка, як шкала рівня
        Padding(
          padding: const EdgeInsets.fromLTRB(68, 0, 16, 6),
          child: CabinSheetProgress(key: const ValueKey('offline-progress'), value: ready / 4),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _open ? const Padding(padding: EdgeInsets.only(top: 8), child: _OfflineData()) : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// Що лежить на телефоні для роботи без інтернету — з розміром; оновити / видалити.
class _OfflineData extends ConsumerWidget {
  const _OfflineData();

  static String mb(int bytes) {
    final v = bytes / (1024 * 1024);
    return v >= 10 ? '${v.round()} МБ' : '${v.toStringAsFixed(1).replaceAll('.', ',')} МБ';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slug = ref.watch(meProvider.select((m) => m.valueOrNull?.homeRegion?.slug));
    final map = slug == null ? null : ref.watch(localBasemapProvider(slug)).valueOrNull;
    final trails = slug == null ? null : ref.watch(_trailsMetaProvider(slug)).valueOrNull;
    final photos = ref.watch(catalogOfflineProvider);
    final ai = ref.watch(aiModelProvider);

    Future<void> remove(String what, Future<void> Function() action) async {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Видалити $what з телефону?'),
          content: const Text('Без інтернету цього не буде, доки не завантажите знову.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Скасувати')),
            FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Видалити')),
          ],
        ),
      );
      if (yes == true) await action();
    }

    return Column(
      children: [
        _DataRow(
          key: const ValueKey('data-map'),
          brand: 'map',
          title: 'Офлайн карта області',
          status: map == null ? 'Не завантажено' : mb(map.meta.bytes),
          ready: map != null,
          onGet: () => context.go('/map'),
          onDelete: map == null || slug == null
              ? null
              : () => remove('офлайн-карту', () async {
                    await ref.read(basemapRepositoryProvider).delete(slug);
                    ref.invalidate(localBasemapProvider(slug));
                  }),
        ),
        _DataRow(
          key: const ValueKey('data-trails'),
          brand: 'route',
          title: 'Стежки для «Додому»',
          status: trails == null ? 'Завантажуються разом з картою' : mb(trails),
          ready: trails != null,
          onGet: () => context.go('/map'),
          onDelete: trails == null || slug == null
              ? null
              : () => remove('стежки', () async {
                    await ref.read(trailsRepositoryProvider).delete(slug);
                    ref.invalidate(_trailsMetaProvider(slug));
                    ref.invalidate(trailGraphProvider(slug));
                  }),
        ),
        _DataRow(
          key: const ValueKey('data-photos'),
          brand: 'photos',
          title: 'Фото довідника',
          status: photos.complete ? mb(photos.savedBytes) : (photos.saved > 0 ? '${photos.saved} з ${photos.total} · ${mb(photos.savedBytes)}' : 'Не завантажено'),
          ready: photos.complete,
          onGet: () => context.go('/recognize'),
          onDelete: photos.saved == 0 ? null : () => remove('фото довідника', () => ref.read(catalogOfflineProvider.notifier).deleteAll()),
        ),
        _DataRow(
          key: const ValueKey('data-ai'),
          brand: 'ai',
          title: 'ШІ-розпізнавання',
          status: ai.installed == null ? 'Не завантажено' : mb(ai.installed!.totalBytes),
          ready: ai.ready,
          onGet: () => context.go('/recognize'),
          onDelete: ai.installed == null ? null : () => remove('модель ШІ', () => ref.read(aiModelProvider.notifier).deleteModel()),
        ),
      ],
    );
  }
}

/// Розмір файлу стежок області на телефоні; `null` — немає.
final _trailsMetaProvider = FutureProvider.autoDispose.family<int?, String>(
  (ref, slug) async => (await ref.watch(trailsRepositoryProvider).localMeta(slug))?.bytes,
);

class _DataRow extends StatelessWidget {
  const _DataRow({super.key, required this.brand, required this.title, required this.status, required this.ready, required this.onGet, this.onDelete});

  /// Фірмова іконка (assets/icons/tile/).
  final String brand;
  final String title;
  final String status;
  final bool ready;
  final VoidCallback onGet;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => CustomPaint(
        // рядок записника: пунктирна лінія знизу
        foregroundPainter: const _DashedRule(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 2, 9),
          child: Row(
            children: [
              InkStamp(brand, size: 38),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontFamily: AppTheme.serif, fontWeight: FontWeight.w700, color: PaperInk.ink)),
                    const SizedBox(height: 2),
                    Row(children: [
                      Icon(ready ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                          size: 14, color: ready ? const Color(0xFFD9842A) : PaperInk.muted.withValues(alpha: 0.7)),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(status,
                            style: TextStyle(fontSize: 13, color: ready ? PaperInk.ink : PaperInk.muted.withValues(alpha: 0.85))),
                      ),
                    ]),
                  ],
                ),
              ),
              // «Завантажити» — дерев'яна дощечка, як кнопки бібліотеки й табличка «Магазин»
              if (!ready)
                FilledButton(
                  style: _woodButton,
                  onPressed: onGet,
                  child: const Text('Завантажити'),
                ),
              if (onDelete != null)
                IconButton(
                  tooltip: 'Видалити з телефону',
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFF9A7832)),
                ),
            ],
          ),
        ),
      );
}


/// Дерев'яна дощечка-кнопка на аркуші (як у бібліотеці): темне дерево, кремовий напис.
final _woodButton = FilledButton.styleFrom(
  backgroundColor: const Color(0xFF7A4622),
  foregroundColor: const Color(0xFFFFF1D6),
  minimumSize: const Size(48, 40),
  tapTargetSize: MaterialTapTargetSize.padded,
  padding: const EdgeInsets.symmetric(horizontal: 12),
  textStyle: const TextStyle(fontFamily: AppTheme.serif, fontSize: 13, fontWeight: FontWeight.w700),
  side: const BorderSide(color: Color(0xFF3B2213)),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
);

/// Пунктирна лінія під рядком записника.
class _DashedRule extends CustomPainter {
  const _DashedRule();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0x557A5534)
      ..strokeWidth = 1;
    final y = size.height - 0.5;
    for (var x = 12.0; x < size.width - 8; x += 7) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 3.5, size.width - 8), y), paint);
    }
  }

  @override
  bool shouldRepaint(_DashedRule oldDelegate) => false;
}

/// Іконка на аркуші — «чорнильна печатка» (PO 2026-12-17): той самий фірмовий малюнок у тонах коричневого чорнила,
/// у тонкому латунному кільці. Небезпечна дія — червоним чорнилом, без кільця.
class InkStamp extends StatelessWidget {
  const InkStamp(this.name, {super.key, this.size = 44, this.danger = false});

  final String name;
  final double size;
  final bool danger;

  /// Яскравість малюнка → від темного чорнила до світлого паперу.
  static List<double> _ink(Color dark, Color light) {
    double k(double d, double l) => (l - d);
    final dr = dark.r * 255, dg = dark.g * 255, db = dark.b * 255;
    final lr = k(dark.r, light.r), lg = k(dark.g, light.g), lb = k(dark.b, light.b);
    const r = 0.2126, g = 0.7152, b = 0.0722;
    return [
      lr * r, lr * g, lr * b, 0, dr,
      lg * r, lg * g, lg * b, 0, dg,
      lb * r, lb * g, lb * b, 0, db,
      0, 0, 0, 1, 0,
    ];
  }

  static final _brown = ColorFilter.matrix(_ink(const Color(0xFF4A2A12), const Color(0xFFF6E7C6)));
  static final _red = ColorFilter.matrix(_ink(const Color(0xFF8E1F14), const Color(0xFFF8E2D2)));

  @override
  Widget build(BuildContext context) {
    final icon = ColorFiltered(colorFilter: danger ? _red : _brown, child: BrandIcon(name, size: size - 6));
    if (danger) return SizedBox.square(dimension: size, child: Center(child: icon));
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE8CC85), Color(0xFFB08A3E), Color(0xFF8A6A2A)],
        ),
        boxShadow: [BoxShadow(color: Color(0x332A1405), offset: Offset(0, 1.5))],
      ),
      child: icon,
    );
  }
}
