import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/friends.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/friends/friend_table.dart';
import 'package:flutter_client/features/friends/friends_screen.dart';
import 'package:flutter_client/features/profile/profile_cabin.dart';
import 'package:flutter_client/features/profile/profile_header.dart' show kLevelPlank, kLevelInk;
import 'package:flutter_client/features/profile/profile_hero.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart';
import 'package:flutter_client/features/profile/user_avatar.dart';

/// Публічний профіль грибника (ADR-021 §21.2; PO 2026-11-21): лише блок аватара (аватар,
/// ім'я, @нік, рівень, дії), трофеї й подарунки. Трофеї — у шафі на стіні «Хатинки грибника», як у власному
/// профілі (PO 2026-12-13, варіант А): та сама сцена, шафа завжди із задньою стінкою, без кнопки налаштувань,
/// на столі — дії з другом (`friend_table.dart`). Чужа людина бачить лише шапку й шафу трофеїв, без хатинки. Ніколи — балів, прогресу,
/// кількості друзів, координат, області, телефону, email, точок. Кнопки дій — із сервера.
/// Повертає (через `Navigator.pop`) оновлену картку, якщо стан змінився.
class FriendProfileScreen extends ConsumerStatefulWidget {
  const FriendProfileScreen({super.key, required this.userId, this.initial});

  final String userId;
  final FriendCard? initial;

  @override
  ConsumerState<FriendProfileScreen> createState() => _FriendProfileScreenState();
}

class _FriendProfileScreenState extends ConsumerState<FriendProfileScreen> {
  FriendProfile? _profile;
  FriendCard? _changed;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await ref.read(friendsRepositoryProvider).profile(widget.userId);
      if (mounted) setState(() => _profile = p);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    }
  }

  Future<void> _run(FriendActionButton a) async {
    final card = _profile?.card ?? widget.initial;
    if (card == null) return;
    setState(() => _busy = true);
    final updated = await runFriendAction(context, ref, card, a);
    if (!mounted) return;
    setState(() => _busy = false);
    if (updated == null) return;
    _changed = updated;
    ref.invalidate(friendsProvider);
    if (updated.relation == 'blocked') {
      Navigator.of(context).pop(updated);
      return;
    }
    final p = _profile;
    setState(() => _profile = p == null
        ? null
        : FriendProfile(card: updated, isMe: p.isMe, trophies: p.trophies, equipped: p.equipped));
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile;
    final card = p?.card ?? widget.initial;
    // завантажений профіль — фон друга на всю ширину від самого верху (під заголовком), далі одразу хатинка;
    // жодних світлих полів навколо (PO 2026-12-13)
    final scene = _error == null && card != null;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
    // хатинка зі столом — лише в профілі друга; чужа людина (і власний профіль тут) — без хатинки
    final cabin = scene && card.relation == 'friends' && !(p?.isMe ?? false);
    final trophies = TrophyCabinet(
      key: const ValueKey('friend-trophies'),
      style: cabinetFor(p?.equipped['trophy_shelf']),
      header: CabinetHeader(
        title: p == null || p.trophies.isEmpty ? 'Трофеї' : 'Трофеї · ${p.trophies.length}',
        message: p == null || p.trophies.isEmpty ? 'Трофеїв поки немає' : null,
      ),
      // У чужому профілі — тематичні полиці, лише ті, де є отримані трофеї (PO 2026-12-06)
      shelves: p == null ? const [] : publicShelvesFor(p.trophies),
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        backgroundColor: cabin ? kCabinColor : AppTheme.backgroundColor,
        extendBodyBehindAppBar: scene,
        appBar: AppBar(
          title: Text(
            card == null ? 'Профіль' : '@${card.handle}',
            style: scene ? AppTheme.appBarTitle.copyWith(color: heroCream, shadows: const [Shadow(color: Colors.black54, blurRadius: 6)]) : AppTheme.appBarTitle,
          ),
          backgroundColor: Colors.transparent,
          foregroundColor: scene ? heroCream : AppTheme.darkGreen,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          actions: [
            if (p != null && p.card.menu.isNotEmpty)
              PopupMenuButton<FriendActionButton>(
                key: const ValueKey('profile-menu'),
                icon: Icon(Icons.more_vert_rounded, color: scene ? heroCream : AppTheme.darkGreen),
                onSelected: _run,
                itemBuilder: (_) => [
                  for (final a in p.card.menu)
                    PopupMenuItem(value: a, child: Text(a.label, style: TextStyle(color: a.style == 'danger' ? AppTheme.errorRed : null))),
                ],
              ),
          ],
        ),
        body: ListView(
          padding: EdgeInsets.zero,
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, key: const ValueKey('friend-profile-error'), textAlign: TextAlign.center),
              )
            else if (card == null)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
            else ...[
              Stack(children: [
                ProfileHeroBackground(
                  key: const ValueKey('friend-profile'),
                  levelId: card.levelId,
                  image: profileBgAsset(p?.equipped['profile_bg']),
                  glowCenterY: 0.42,
                  radius: BorderRadius.zero,
                  child: Padding(
                    // компактна шапка (PO 2026-12-13): фото 118, підписи щільно під ним, усе точно по центру
                    padding: EdgeInsets.fromLTRB(14, top - 6, 14, cabin ? 24 : 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const SizedBox(width: double.infinity),
                        UserAvatar(avatar: card.avatar, size: 118),
                        const SizedBox(height: 6),
                        // ім'я — випалене на дерев'яній табличці з латунними цвяшками, @нік — крафтова бирка під нею
                        // (у стилі хатинки, PO 2026-12-13)
                        FriendNamePlate(name: card.name != null && card.name!.isNotEmpty ? card.name! : '@${card.handle}'),
                        if (card.name != null && card.name!.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          CabinTag(key: const ValueKey('friend-nick-tag'), label: '@${card.handle}', tilt: -0.025, fontSize: 12),
                        ],
                        if (card.levelLabel.isNotEmpty || card.relationLabel != null) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 10,
                            runSpacing: 4,
                            children: [
                              if (card.levelLabel.isNotEmpty) LevelBadge(levelId: card.levelId, label: card.levelLabel),
                              if (card.relationLabel != null)
                                Text(card.relationLabel!, key: const ValueKey('friend-relation'), style: const TextStyle(color: heroGold, fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ],
                        if (p != null && !p.isMe && p.card.buttons.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [for (final a in p.card.buttons) FriendActionChip(button: a, busy: _busy, onDark: true, onTap: () => _run(a))],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                // шапка м'яко переходить у темні колоди хатинки — без різкого шва
                if (cabin)
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 22,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x005A2E12), Color(0xE65A2E12)],
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
              // хатинка — лише для друзів; чужа людина бачить профіль і шафу трофеїв (PO 2026-12-13)
              if (cabin)
                CabinScene(cabinet: trophies, entries: friendTableEntries(context, ref, card, isFriend: true))
              else
                Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), child: trophies),
            ],
          ],
        ),
      ),
    );
  }
}

/// Ім'я друга на дерев'яній табличці: медове дерево, темна кромка, латунні цвяшки з боків, світлі «випалені» літери
/// із засічками. Довге ім'я трохи зменшується, а не переноситься. Без розмиття — лише чіткі тіні.
class FriendNamePlate extends StatelessWidget {
  const FriendNamePlate({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: DecoratedBox(
          key: const ValueKey('friend-name-plate'),
          decoration: kLevelPlank.copyWith(borderRadius: const BorderRadius.all(Radius.circular(6))),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 5, 8, 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const _Nail(),
              const SizedBox(width: 10),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    name,
                    maxLines: 1,
                    style: const TextStyle(
                      fontFamily: AppTheme.serif,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.3,
                      color: kLevelInk,
                      // літери ніби вибиті в дереві: темний край зверху, світла кромка знизу
                      shadows: [Shadow(color: Color(0xCC2A160A), offset: Offset(0, -1)), Shadow(color: Color(0x40FFE9C2), offset: Offset(0, 1))],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              const _Nail(),
            ]),
          ),
        ),
      );
}

/// Латунний цвяшок на табличці.
class _Nail extends StatelessWidget {
  const _Nail();

  @override
  Widget build(BuildContext context) => Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(center: Alignment(-0.35, -0.35), colors: [Color(0xFFF3D98C), Color(0xFF8A6526)]),
          border: Border.all(color: const Color(0xFF3B2213), width: 0.7),
        ),
      );
}
