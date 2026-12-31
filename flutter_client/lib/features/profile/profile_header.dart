import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/features/navigation/nav_bar_style.dart' show seeThroughRoute;
import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/profile/avatar_picker_screen.dart';
import 'package:flutter_client/features/profile/profile_cabin.dart' show CabinSeamFade, kCabinSeam;
import 'package:flutter_client/features/profile/profile_hero.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart';
import 'package:flutter_client/features/profile/user_avatar.dart';
import 'package:flutter_client/features/rewards/reward_fx.dart';
import 'package:flutter_client/features/shop/shop_screen.dart' show ShopScreen;
import 'package:flutter_client/features/shop/spores_screen.dart' show SporesScreen;
import 'package:flutter_client/features/shop/shop_widgets.dart';

/// Скільки куплених фонів видно біля фото; решта — у магазині.
const kProfileBgQuick = 4;

/// Тло шапки, коли під нею пропливає полиця: напівпрозоре (без розмиття — воно гальмує кожен кадр).
const kProfileHeaderScrolledAlpha = 0.72;

/// Закріплена шапка профілю (PO 2026-12-12) замість заголовка «Профіль» і зеленої картки.
///
/// Угорі сторінки: рівень ліворуч, велике фото трохи лівіше центру з маленькими купленими фонами (дотик —
/// поставити), знахідки й бали праворуч, нижче — смужка балів. Під час гортання фото відходить угору, знахідки й
/// бали стають в один рядок біля рівня, а тло стає напівпрозорим: полиця трофеїв пропливає під шапкою, а рівень,
/// знахідки, бали й смужка — на щільних підкладках, тож лишаються чіткими.
class ProfileHeaderDelegate extends SliverPersistentHeaderDelegate {
  ProfileHeaderDelegate({required this.me, required this.topPadding});

  final Me me;
  final double topPadding;

  static const _row = 196.0, _collapsedRow = 40.0, _bar = 44.0;

  @override
  double get maxExtent => topPadding + _row + _bar + 14;

  @override
  double get minExtent => topPadding + _collapsedRow + _bar + 14;

  // The server returns a fresh Me object after every refresh. Compare only
  // values rendered by the header, including the identity and effective badge
  // (which deliberately excludes cached Pro).
  static Object _content(Me me) => (
        me.id,
        me.name,
        me.avatar.kind,
        me.avatar.id,
        me.rating,
        me.totalVerifiedPicks,
        me.equipped['profile_bg'],
        me.showProBadge,
        (
          me.level?.id,
          me.level?.label,
          me.level?.from,
          me.level?.to,
          me.level?.nextLabel,
          me.level?.progressLabel,
        ),
      );

  @override
  bool shouldRebuild(ProfileHeaderDelegate old) =>
      _content(old.me) != _content(me) || old.topPadding != topPadding;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final t = (shrinkOffset / (maxExtent - minExtent)).clamp(0.0, 1.0);
    // великий шрифт не ламає шапку фіксованої висоти: значки трохи стискаються (FittedBox), підпис — до 1.3×
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: ProfileHeader(key: const ValueKey('profile-header'), me: me, t: t, shrinkOffset: shrinkOffset, topPadding: topPadding),
    );
  }
}

/// Вміст шапки для кроку згортання [t] (0 — угорі сторінки, 1 — згорнута).
class ProfileHeader extends StatelessWidget {
  const ProfileHeader({super.key, required this.me, required this.t, required this.shrinkOffset, required this.topPadding});

  final Me me;
  final double t;
  final double shrinkOffset;
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    final level = me.level;
    final p = heroPalette(level?.id);
    double lerp(double a, double b) => a + (b - a) * t;
    final stacked = (1 - t * 2).clamp(0.0, 1.0), inline = (t * 2 - 1).clamp(0.0, 1.0);
    final photo = (1 - t * 1.6).clamp(0.0, 1.0);
    final finds = ProfileStat(
        icon: Icons.verified_rounded, value: '${me.totalVerifiedPicks}', label: profilePlural(me.totalVerifiedPicks, 'знахідка', 'знахідки', 'знахідок'), accent: p.accent);
    final points = ProfileStat(icon: Icons.star_rounded, value: '${me.rating}', label: profilePlural(me.rating, 'бал', 'бали', 'балів'), accent: p.accent);

    final spores = ProfileSporesStat(accent: p.accent);

    // Тло — стандартний ліс рівня (зі спорами) або куплений фон; спокійніші кольори (PO 2026-12-12). Під час
    // гортання — напівпрозоре (у кольорах, без шару Opacity чи розмиття); спори пливуть завжди (PO 2026-12-14).
    return ProfileHeroBackground(
      levelId: level?.id,
      image: profileBgAsset(me.equipped['profile_bg']),
      muted: true,
      animate: true,
      opacity: lerp(1, kProfileHeaderScrolledAlpha),
      glowCenterY: 0.42,
      // низ шапки без заокруглень і м'яко темніє до колод хатинки — плавний перехід (PO 2026-12-13)
      radius: BorderRadius.zero,
      child: Stack(children: [
        if (t < 1)
          Positioned(left: 0, right: 0, bottom: 0, height: kCabinSeam + 18, child: CabinSeamFade(strength: 1 - t)),
        Padding(
        // шкала рівня — ближче до шафи трофеїв, але не впритул (PO 2026-12-13)
        padding: EdgeInsets.fromLTRB(16, topPadding + 6, 16, 2),
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth;
          final avatar = (w * 0.40).clamp(120.0, 160.0);
          // фото — трохи лівіше центру; дуга фонів — справа внизу від нього
          final block = avatar + 72;
          final left = (w * 0.47 - avatar / 2 - 4).clamp(0.0, w - block);
          return Stack(clipBehavior: Clip.none, children: [
            if (photo > 0)
              Positioned(
                left: left,
                // фото посередині висоти шапки, між рівнем і знахідками з балами (PO 2026-12-12: «трохи опустити»)
                top: (ProfileHeaderDelegate._row - avatar) / 2 - 6 - shrinkOffset * 0.6,
                width: block,
                height: ProfileHeaderDelegate._row,
                child: Opacity(
                  opacity: photo,
                  child: Transform.scale(
                    scale: lerp(1, 0.6),
                    alignment: Alignment.topCenter,
                    child: _PhotoWithBackgrounds(me: me, avatar: avatar, accent: p.accent),
                  ),
                ),
              ),
            // у профілі банки немає (PO 2026-12-17): спори від кота летять на баланс спор; не видно — лише політ
            const Positioned(left: 0, top: 0, width: 0, height: 0, child: RewardTarget.noJar(key: ValueKey('profile-no-jar'))),
            Positioned(
              left: 0,
              top: lerp(10, 4),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: w * 0.34),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: LevelBadge(key: const ValueKey('profile-level'), levelId: level?.id, label: level?.label ?? ''),
                ),
              ),
            ),
            Positioned(
              right: 0,
              top: lerp(8, 4),
              child: KeyedSubtree(
                key: const ValueKey('profile-stats'),
                child: stacked > 0
                    ? Opacity(
                        opacity: stacked,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: w * 0.40),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.topRight,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [finds, const SizedBox(height: 6), points, const SizedBox(height: 6), spores]),
                          ),
                        ),
                      )
                    : Opacity(
                        opacity: inline,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: w * 0.62),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.topRight,
                            child: Row(children: [finds, const SizedBox(width: 6), points, const SizedBox(width: 6), spores]),
                          ),
                        ),
                      ),
              ),
            ),
            if (level != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                // шкала балів — завжди та сама, на щільній підкладці: не змінюється й не стрибає під час гортання
                // дерев'яна дощечка з медовою шкалою — у стилі хатинки (PO 2026-12-13)
                child: Container(
                  key: const ValueKey('profile-level-plate'),
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
                  decoration: kLevelPlank,
                  // сюди ж падають медові краплі нарахованих балів (UI-032)
                  child: RewardTarget(
                    currency: RewardCurrency.points,
                    builder: (context, live) => ProfileLevelBar(
                      value: live?.fill ?? level.progress(me.rating),
                      label: live?.note ?? level.progressLabel,
                      accent: p.accent,
                    ),
                  ),
                ),
              ),
          ]);
        }),
      ),
      ]),
    );
  }
}

/// Щільна кремова підкладка значків шапки.
const kStatPlate = Color(0xFFFFFBF0);

/// Знахідки чи бали на щільній кремовій підкладці — читаються і над світлим, і над темним деревом.
class ProfileStat extends StatelessWidget {
  const ProfileStat({super.key, this.icon, this.leading, required this.value, required this.label, required this.accent})
      : assert(icon != null || leading != null);

  final IconData? icon;

  /// Власний значок замість [icon] (монетка спор).
  final Widget? leading;
  final String value;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: kStatPlate,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: accent.withValues(alpha: 0.6)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          leading ?? Icon(icon, size: 15, color: accent),
          const SizedBox(width: 5),
          Text(value, style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.darkGreen)),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 12, color: AppTheme.darkGreen)),
        ]),
      );
}

/// Баланс спор на тій самій кремовій підкладці, що знахідки й бали; дотик відкриває «Спори» (PO 2026-12-14).
/// Поки баланс невідомий (немає мережі, гість) — нічого не показує.
class ProfileSporesStat extends ConsumerWidget {
  const ProfileSporesStat({super.key, required this.accent});

  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final balance = ref.watch(sporesProvider).valueOrNull?.balance;
    if (balance == null) return const SizedBox.shrink();
    return GestureDetector(
      key: const ValueKey('profile-spores'),
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(seeThroughRoute(const SporesScreen())),
      // сюди летять монетки нарахованих спор (кіт, сертифікат) — і з-під діалогу сертифіката (PO 2026-12-17)
      child: RewardTarget(
        currency: RewardCurrency.spores,
        underDialogs: true,
        radius: 12,
        builder: (context, live) {
          final n = live?.value ?? balance;
          return ProfileStat(
            leading: const SporeCoin(size: 16),
            value: '$n',
            label: profilePlural(n, 'спора', 'спори', 'спор'),
            accent: accent,
          );
        },
      ),
    );
  }
}

/// Дощечка під шкалою рівня: медове дерево з темною кромкою й світлим відблиском зверху, чітка тінь.
const kLevelPlank = BoxDecoration(
  borderRadius: BorderRadius.all(Radius.circular(10)),
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF9A6233), Color(0xFF7A4622), Color(0xFF64381A)],
    stops: [0, 0.55, 1],
  ),
  border: Border.fromBorderSide(BorderSide(color: Color(0xFF3B2213))),
  boxShadow: [BoxShadow(color: Color(0x66000000), offset: Offset(0, 2))],
);

/// Підпис на дощечці — світлий, як випалений на дереві.
const kLevelInk = Color(0xFFFFF1D6);

/// Смужка балів до наступного рівня з підписом: темний жолобок у дощечці, налитий медом.
class ProfileLevelBar extends StatelessWidget {
  const ProfileLevelBar({super.key, required this.value, required this.label, required this.accent});

  final double value;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) => Column(
        key: const ValueKey('profile-level-bar'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            value: '${(value.clamp(0.0, 1.0) * 100).round()}%',
            child: Container(
              height: 8,
              padding: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                color: const Color(0xFF2B170B),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: const Color(0x55FFD9A0), width: 0.6),
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: value.clamp(0.0, 1.0),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.all(Radius.circular(4)),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFFFDB8A), Color(0xFFF2A93B), Color(0xFFD9842A)],
                      ),
                    ),
                    child: SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, maxLines: 1, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: kLevelInk)),
          ),
        ],
      );
}

/// Велике фото профілю (дотик — вибір аватара) і дуга маленьких куплених фонів справа внизу від нього.
class _PhotoWithBackgrounds extends ConsumerWidget {
  const _PhotoWithBackgrounds({required this.me, required this.avatar, required this.accent});

  final Me me;
  final double avatar;
  final Color accent;

  /// Кути дуги (градуси від горизонталі, за годинниковою): нижче знахідок і балів, повз фото.
  static const _angles = [22.0, 48.0, 74.0, 100.0];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owned = ref.watch(ownedProfileBgsProvider).valueOrNull ?? const [];
    final equipped = me.equipped['profile_bg'];
    final quick = quickProfileBgs(owned, equipped);
    final cx = avatar / 2 + 4, cy = avatar / 2 + 4;
    const fw = 40.0, fh = 31.0;
    final r = avatar / 2 + 26;
    return Stack(clipBehavior: Clip.none, children: [
      Positioned(
        left: cx - avatar / 2,
        top: cy - avatar / 2,
        child: Semantics(
          button: true,
          label: '${me.name ?? 'Фото профілю'}. Змінити аватар',
          child: GestureDetector(
            key: const ValueKey('profile-avatar'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AvatarPickerScreen())),
            child: UserAvatar(avatar: me.avatar, size: avatar),
          ),
        ),
      ),
      // The golden badge reflects a fresh server profile, not rank, a store SDK
      // response or a saved entitlement. Leave the avatar tap target intact.
      if (me.showProBadge)
        Positioned(
          left: cx - avatar * 0.37,
          top: cy + avatar * 0.26,
          child: const IgnorePointer(child: ProfileProBadge()),
        ),
      // куплених фонів ще немає — одна маленька картка «＋», що веде до фонів у магазині (замість порожнечі)
      if (quick.isEmpty)
        Positioned(
          left: cx + r * math.cos(_angles[1] * math.pi / 180) - fw / 2 - _QuickBg.pad.left,
          top: cy + r * math.sin(_angles[1] * math.pi / 180) - fh / 2 - _QuickBg.pad.top,
          child: Semantics(
            button: true,
            label: 'Фони профілю в магазині',
            child: GestureDetector(
              key: const ValueKey('profile-bg-more'),
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).push(seeThroughRoute(const ShopScreen())),
              child: Padding(
                padding: _QuickBg.pad,
                child: Container(
                  width: fw,
                  height: fh,
                  decoration: BoxDecoration(
                    color: kStatPlate.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: accent, width: 1.2),
                    boxShadow: kCrispShadow,
                  ),
                  child: const Icon(Icons.add_rounded, size: 20, color: AppTheme.darkGreen),
                ),
              ),
            ),
          ),
        ),
      for (var i = 0; i < quick.length; i++)
        Positioned(
          left: cx + r * math.cos(_angles[i] * math.pi / 180) - fw / 2 - _QuickBg.pad.left,
          top: cy + r * math.sin(_angles[i] * math.pi / 180) - fh / 2 - _QuickBg.pad.top,
          child: _QuickBg(id: quick[i], selected: quick[i] == equipped, accent: accent, w: fw, h: fh),
        ),
    ]);
  }
}

/// A decorative status marker; no local authorization decision.
class ProfileProBadge extends StatelessWidget {
  const ProfileProBadge({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    key: const ValueKey('profile-pro-badge'),
    label: 'Активний Pro',
    excludeSemantics: true,
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFFFFE3A0), Color(0xFFD4A245)]),
        border: Border.all(color: const Color(0xFF80571D)),
        borderRadius: BorderRadius.circular(14),
        boxShadow: kCrispShadow,
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text('PRO', style: TextStyle(
          fontFamily: AppTheme.serif, fontSize: 12, fontWeight: FontWeight.w800,
          color: Color(0xFF35210D), letterSpacing: 0.7,
        )),
      ),
    ),
  );
}

/// Які куплені фони показати біля фото: до [kProfileBgQuick], вибраний — завжди серед них.
List<String> quickProfileBgs(List<String> owned, String? equipped) {
  final known = [for (final id in owned) if (profileBgThumbAsset(id) != null) id];
  if (known.length <= kProfileBgQuick) return known;
  final first = known.take(kProfileBgQuick).toList();
  if (equipped != null && known.contains(equipped) && !first.contains(equipped)) first[kProfileBgQuick - 1] = equipped;
  return first;
}

/// Маленький куплений фон без рамки; дотик — одразу поставити (як «Вибрати» в магазині).
class _QuickBg extends ConsumerStatefulWidget {
  const _QuickBg({required this.id, required this.selected, required this.accent, required this.w, required this.h});

  final String id;
  final bool selected;
  final Color accent;
  final double w, h;

  /// Поле дотику навколо маленької картинки — щонайменше 48×48.
  static const pad = EdgeInsets.symmetric(horizontal: 4, vertical: 8.5);

  @override
  ConsumerState<_QuickBg> createState() => _QuickBgState();
}

class _QuickBgState extends ConsumerState<_QuickBg> {
  bool _busy = false;

  Future<void> _pick() async {
    if (_busy || widget.selected) return;
    setState(() => _busy = true);
    try {
      await ref.read(shopRepositoryProvider).equip(ShopKind.profileBg.wire, widget.id);
      ref.invalidate(shopProvider);
      await ref.read(meProvider.notifier).refresh();
    } catch (_) {
      if (mounted) showToast(context, 'Не вдалося змінити фон. Перевірте інтернет.', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: widget.selected,
        label: widget.selected ? 'Фон профілю вибрано' : 'Поставити цей фон профілю',
        child: GestureDetector(
          key: ValueKey('profile-bg-${widget.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: _pick,
          // поле дотику більше за картинку — вона маленька
          child: Padding(
            padding: _QuickBg.pad,
            child: SizedBox(
              width: widget.w,
              height: widget.h,
              child: Stack(clipBehavior: Clip.none, children: [
                Positioned.fill(
                  // без рамки (PO 2026-12-12): сама картинка з округленими кутами й чіткою тінню (без розмиття)
                  child: DecoratedBox(
                    key: const ValueKey('profile-bg-picture'),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), boxShadow: kCrispShadow),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image(
                        image: ResizeImage(AssetImage(profileBgThumbAsset(widget.id)!), width: 128),
                        fit: BoxFit.cover,
                        opacity: _busy ? const AlwaysStoppedAnimation(0.5) : null,
                      ),
                    ),
                  ),
                ),
                if (widget.selected)
                  Positioned(
                    right: -5,
                    bottom: -5,
                    child: Container(
                      key: const ValueKey('profile-bg-selected'),
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(color: AppTheme.darkGreen, shape: BoxShape.circle, border: Border.all(color: widget.accent, width: 1.5)),
                      child: const Icon(Icons.check_rounded, size: 11, color: heroCream),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      );
}

String profilePlural(int n, String one, String few, String many) {
  final m10 = n % 10, m100 = n % 100;
  if (m10 == 1 && m100 != 11) return one;
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return few;
  return many;
}
