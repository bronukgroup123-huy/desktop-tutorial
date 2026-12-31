import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/app_version.dart';
import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/catalog/catalog_offline.dart';
import 'package:flutter_client/features/navigation/push_sync.dart';
import 'package:flutter_client/features/profile/account_exit.dart';
import 'package:flutter_client/features/profile/avatar_picker_screen.dart';
import 'package:flutter_client/features/profile/profile_setup_screen.dart';
import 'package:flutter_client/features/profile/settings_perf_lab.dart';
import 'package:flutter_client/features/profile/settings_permissions.dart';
import 'package:flutter_client/features/pro/pro_screen.dart';
import 'package:flutter_client/features/recognize/ai_model.dart';
import 'package:flutter_client/features/safety/hike/hike_controller.dart' show trailGraphProvider;
import 'package:flutter_client/core/ui.dart';
import 'package:flutter_client/features/profile/profile_header.dart' show kLevelInk;
import 'package:flutter_client/features/shop/cabin_room.dart' show CabinSign;

/// «Налаштування» з профілю (PO 2026-11-21): дані без інтернету, область, сповіщення й дозволи, вигляд
/// («Менше анімації»), акаунт (ім'я й нік, аватар, вийти, видалити). У гостя — без сповіщень і акаунта.
/// Вигляд (PO 2026-12-18): спокійно — світлий папір на всю ширину, прості заголовки, однотонні коричневі іконки.
class ProfileSettingsScreen extends ConsumerWidget {
  const ProfileSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).valueOrNull;
    final guest = me == null || me.isGuest;
    // PO 2026-12-18: спокійні налаштування — без картини кімнати; один матеріал (світлий папір на всю ширину),
    // угорі вузька смужка балки з табличкою-назвою — зв'язок із хатинкою
    return Scaffold(
      key: const ValueKey('settings-paper'),
      backgroundColor: kSettingsPaper,
      appBar: AppBar(
        toolbarHeight: 52,
        // вузька смужка темної горіхової балки
        backgroundColor: const Color(0xFF5A3418),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: const Border(bottom: BorderSide(color: Color(0xFF2E180A), width: 1.5)),
        centerTitle: false,
        titleSpacing: 0,
        foregroundColor: kLevelInk,
        title: const PerfLabUnlock(child: CabinSign('Налаштування')),
      ),
      body: Theme(
        // дотик — теплий медовий відблиск на папері, а не сірий
        data: Theme.of(context).copyWith(splashColor: const Color(0x2ED9842A), highlightColor: const Color(0x1AD9842A)),
        child: PaperInk(
          child: ListView(
            key: const ValueKey('settings-list'),
            padding: EdgeInsets.fromLTRB(8, 4, 8, 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              const _Section('Дані без інтернету'),
              const _OfflineGroup(),
              const _Section('Pro'),
              ListTile(leading:const Icon(Icons.workspace_premium_outlined),title:const Text('Підписка Pro'), onTap:()=>openPro(context)),
              const _Section('Область'),
              AppTile(
                key: const ValueKey('profile-region'),
                leading: const InkStamp('region'),
                title: me?.homeRegion?.name ?? 'Область не вибрано',
                subtitle: me?.regionChange.reasonLabel ?? '',
                // Без області — на карту, там вибір (ADR-016 §16.4).
                onTap: me != null && me.homeRegion == null ? () => context.go('/map') : null,
              ),
              // PO 2026-12-19: сповіщення вимкнути / ввімкнути знову; місцезнаходження — стан і де змінити
              const _Section('Сповіщення й дозволи'),
              PermissionRows(registered: !guest, divider: const _Rule()),
              const _Section('Вигляд'),
              const ReduceMotionTile(),
              // прихована (7 дотиків до таблички): пошук того, що гальмує, на справжньому телефоні
              const PerfLabSection(header: _Section('Лабораторія продуктивності'), divider: _Rule()),
              if (!guest) ...[
                const _Section('Акаунт'),
                AppTile(
                  key: const ValueKey('settings-identity'),
                  leading: const InkStamp('id_card'),
                  title: 'Ім\'я й нік',
                  subtitle: [me.name ?? '', if (me.handle != null) '@${me.handle}'].where((x) => x.isNotEmpty).join(' · '),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EditIdentityScreen())),
                ),
                const _Rule(),
                AppTile(
                  key: const ValueKey('settings-avatar'),
                  leading: const InkStamp('avatar'),
                  title: 'Аватар',
                  subtitle: 'Готові аватари за рівнями',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AvatarPickerScreen())),
                ),
                const _Rule(),
                AppTile(
                  key: const ValueKey('profile-sign-out'),
                  leading: const InkStamp('logout'),
                  title: 'Вийти',
                  onTap: () async {
                    if (!await confirmLeaveDuringHike(context, ref) || !context.mounted) return;
                    final signOut = ref.read(signOutProvider);
                    Navigator.of(context).pop();
                    unawaited(signOut());
                  },
                ),
                const SizedBox(height: 22),
                // небезпечна дія — окремо внизу, проста, червоним чорнилом (PO 2026-12-17)
                AppTile(
                  key: const ValueKey('profile-delete'),
                  leading: const InkStamp('delete', danger: true),
                  title: 'Видалити акаунт',
                  subtitle: 'Назавжди: профіль, точки, ділянки, рейтинг',
                  danger: true,
                  onTap: () async {
                    if (!await confirmLeaveDuringHike(context, ref) || !context.mounted) return;
                    if (await _confirmDelete(context, ref) && context.mounted) Navigator.of(context).pop();
                  },
                ),
              ],
              const SizedBox(height: 18),
              const Text(
                appVersionLabel,
                key: ValueKey('settings-version'),
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Світлий теплий папір налаштувань.
const kSettingsPaper = Color(0xFFF6ECD8);

/// Заголовок розділу — просто темне чорнило, без прикрас.
class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 22, 14, 6),
          child: Text(title, style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 17, fontWeight: FontWeight.w800, color: PaperInk.ink)),
        ),
      );
}

/// Тонка лінія між рядками.
class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.only(left: 66, right: 14),
        child: Divider(height: 1, thickness: 1, color: Color(0x1F7A5534)),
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
        'Відновити це неможливо. Якщо у вас є підписка Pro, скасуйте її окремо в Google Play. Видалення акаунта не скасовує підписку.',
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
    await ref.read(deleteAccountProvider)();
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
    final me = ref.watch(meProvider).valueOrNull;
    final slug = me?.homeRegion?.slug;
    final extra = me?.extraRegion;
    final extraSlug = extra?.slug;
    final map = slug == null ? null : ref.watch(localBasemapProvider(slug)).valueOrNull;
    final trails = slug == null ? null : ref.watch(_trailsMetaProvider(slug)).valueOrNull;
    final extraMap = extraSlug == null ? null : ref.watch(localBasemapProvider(extraSlug)).valueOrNull;
    final extraTrails = extraSlug == null ? null : ref.watch(_trailsMetaProvider(extraSlug)).valueOrNull;
    final photos = ref.watch(catalogOfflineProvider);
    final ai = ref.watch(aiModelProvider);
    final total = extra == null ? 4 : 6;
    final ready = [map != null, trails != null, photos.complete, ai.ready,
      if (extra != null) ...[extraMap != null, extraTrails != null]].where((x) => x).length;
    final bytes = (map?.meta.bytes ?? 0) + (trails ?? 0) + (extraMap?.meta.bytes ?? 0) + (extraTrails ?? 0) + photos.savedBytes + (ai.installed?.totalBytes ?? 0);
    final summary = '$ready з $total на телефоні${bytes > 0 ? ' · ${_OfflineData.mb(bytes)}' : ''}';
    return Column(
      children: [
        AppTile(
          key: const ValueKey('profile-offline'),
          leading: InkStamp(ready == total ? 'offline_ready' : 'offline'),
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
          padding: const EdgeInsets.fromLTRB(66, 0, 16, 8),
          child: _Progress(key: const ValueKey('offline-progress'), value: ready / total),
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
    final me = ref.watch(meProvider).valueOrNull;
    final slug = me?.homeRegion?.slug;
    final extra = me?.extraRegion;
    final extraSlug = extra?.slug;
    final map = slug == null ? null : ref.watch(localBasemapProvider(slug)).valueOrNull;
    final trails = slug == null ? null : ref.watch(_trailsMetaProvider(slug)).valueOrNull;
    final extraMap = extraSlug == null ? null : ref.watch(localBasemapProvider(extraSlug)).valueOrNull;
    final extraTrails = extraSlug == null ? null : ref.watch(_trailsMetaProvider(extraSlug)).valueOrNull;
    final photos = ref.watch(catalogOfflineProvider);
    final ai = ref.watch(aiModelProvider);

    void openRegion(String? selected, {bool secondary = false}) {
      if (secondary && me?.extraRegionActive != true) {
        showProHint(context, 'Друга область — у Pro. Її дані збережено.');
        return;
      }
      if (me != null) ref.read(selectedMapRegionProvider(me.id).notifier).state = selected;
      context.go('/map');
    }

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
          onGet: () => openRegion(slug),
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
          onGet: () => openRegion(slug),
          onDelete: trails == null || slug == null
              ? null
              : () => remove('стежки', () async {
                    await ref.read(trailsRepositoryProvider).delete(slug);
                    ref.invalidate(_trailsMetaProvider(slug));
                    ref.invalidate(trailGraphProvider(slug));
                  }),
        ),
        if (extra != null && extraSlug != null) ...[
          _DataRow(
            key: const ValueKey('data-extra-map'),
            brand: 'map',
            title: 'Офлайн карта: ${extra.name}',
            status: extraMap == null ? (me?.extraRegionActive == true ? 'Не завантажено' : 'Доступна з Pro') : mb(extraMap.meta.bytes),
            ready: extraMap != null,
            onGet: () => openRegion(extraSlug, secondary: true),
            onDelete: extraMap == null ? null : () => remove('додаткову офлайн-карту', () async {
              await ref.read(basemapRepositoryProvider).delete(extraSlug);
              ref.invalidate(localBasemapProvider(extraSlug));
            }),
          ),
          _DataRow(
            key: const ValueKey('data-extra-trails'),
            brand: 'route',
            title: 'Стежки: ${extra.name}',
            status: extraTrails == null ? (me?.extraRegionActive == true ? 'Завантажуються разом з картою' : 'Доступні з Pro') : mb(extraTrails),
            ready: extraTrails != null,
            onGet: () => openRegion(extraSlug, secondary: true),
            onDelete: extraTrails == null ? null : () => remove('додаткові стежки', () async {
              await ref.read(trailsRepositoryProvider).delete(extraSlug);
              ref.invalidate(_trailsMetaProvider(extraSlug));
              ref.invalidate(trailGraphProvider(extraSlug));
            }),
          ),
        ],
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
        // тонка лінія знизу, як між рядками налаштувань
        foregroundPainter: const _HairRule(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 2, 9),
          child: Row(
            children: [
              InkStamp(brand, size: 36),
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
              // «Завантажити» — легке медове посилання, а не важка кнопка в кожному рядку (PO 2026-12-18)
              if (!ready)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF9A5414), // ≈ 4,9:1 на папері
                    textStyle: const TextStyle(fontFamily: AppTheme.sans, fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                  onPressed: onGet,
                  child: const Text('Завантажити'),
                ),
              if (onDelete != null)
                IconButton(
                  tooltip: 'Видалити з телефону',
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline_rounded, color: PaperInk.muted),
                ),
            ],
          ),
        ),
      );
}


/// Тонка лінія під рядком.
class _HairRule extends CustomPainter {
  const _HairRule();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(Offset(62, size.height - 0.5), Offset(size.width - 14, size.height - 0.5), Paint()..color = const Color(0x1F7A5534));
  }

  @override
  bool shouldRepaint(_HairRule oldDelegate) => false;
}

/// Скільки даних уже на телефоні — тонка медова смужка на світлому жолобку.
class _Progress extends StatelessWidget {
  const _Progress({super.key, required this.value});

  final double value;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(
          value: value.clamp(0.0, 1.0),
          minHeight: 5,
          backgroundColor: const Color(0x267A5534),
          color: const Color(0xFFD9842A),
        ),
      );
}

/// Іконка на папері — фірмовий малюнок однотонним коричневим чорнилом (PO 2026-12-18: без кілець і прикрас).
/// Небезпечна дія — червоним чорнилом.
class InkStamp extends StatelessWidget {
  const InkStamp(this.name, {super.key, this.size = 40, this.danger = false});

  final String name;
  final double size;
  final bool danger;

  /// Яскравість малюнка → від темного чорнила до кольору паперу.
  static List<double> _ink(Color dark, Color light) {
    final dr = dark.r * 255, dg = dark.g * 255, db = dark.b * 255;
    final lr = light.r - dark.r, lg = light.g - dark.g, lb = light.b - dark.b;
    const r = 0.2126, g = 0.7152, b = 0.0722;
    return [
      lr * r, lr * g, lr * b, 0, dr,
      lg * r, lg * g, lg * b, 0, dg,
      lb * r, lb * g, lb * b, 0, db,
      0, 0, 0, 1, 0,
    ];
  }

  static final _brown = ColorFilter.matrix(_ink(const Color(0xFF5A3418), const Color(0xFFEFE1C6)));
  static final _red = ColorFilter.matrix(_ink(const Color(0xFF8E1F14), const Color(0xFFF5DECF)));

  @override
  Widget build(BuildContext context) =>
      ColorFiltered(colorFilter: danger ? _red : _brown, child: BrandIcon(name, size: size));
}
