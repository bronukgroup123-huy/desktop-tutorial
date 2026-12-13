import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/friends.dart';
import 'package:flutter_client/data/models/guardian.dart';
import 'package:flutter_client/data/models/pick.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/profile/profile_chest.dart' show ChestEntry, ChestItem;

/// Речі на столі в хатинці друга (PO 2026-12-13): дії, які стосуються саме цього друга.
/// Поділитися точкою й попросити бути Наглядачем — наявні запити сервера (`v1-picks` share, `v1-guardian` invite);
/// груповий похід (B8) і подарунки — «скоро». Лише для друзів; у чужої людини на столі тільки подарунок.
List<ChestEntry> friendTableEntries(BuildContext context, WidgetRef ref, FriendCard card, {required bool isFriend}) {
  final h = '@${card.handle}';
  final gifts = ChestEntry(
    key: const ValueKey('friend-gifts'),
    item: ChestItem.gifts,
    label: 'Подарунки',
    tag: 'скоро',
    semantics: 'Подарунки від друзів — скоро',
    onTap: () => showToast(context, 'Подарунки від друзів — скоро'),
  );
  if (!isFriend) return [gifts];
  final g = ref.watch(guardianProvider).valueOrNull;
  final state = guardianStateFor(g, card.id);
  return [
    ChestEntry(
      key: const ValueKey('friend-share-pick'),
      item: ChestItem.sharedPicks,
      label: 'Поділитися точкою',
      semantics: 'Поділитися своєю точкою з $h',
      onTap: () => shareMyPickWith(context, ref, card),
    ),
    ChestEntry(
      key: const ValueKey('friend-guardian'),
      item: ChestItem.guardian,
      label: 'Наглядач',
      tag: state.tag,
      semantics: state.semantics(h),
      onTap: () => askGuardian(context, ref, card, g),
    ),
    ChestEntry(
      key: const ValueKey('friend-trip'),
      item: ChestItem.trip,
      label: 'Груповий похід',
      tag: 'скоро',
      semantics: 'Запросити $h у груповий похід — скоро',
      onTap: () => showToast(context, 'Групові походи — скоро'),
    ),
    gifts,
  ];
}

/// Стан Наглядача щодо цього друга.
enum GuardianState {
  none(null),
  pending('запит надіслано'),
  accepted('ваш Наглядач'),
  asksMe('просить вас');

  const GuardianState(this.tag);
  final String? tag;

  String semantics(String h) => switch (this) {
        GuardianState.none => 'Попросити $h бути вашим Наглядачем',
        GuardianState.pending => 'Наглядач: $h ще не підтвердив',
        GuardianState.accepted => '$h — ваш Наглядач',
        GuardianState.asksMe => '$h просить вас бути Наглядачем',
      };
}

GuardianState guardianStateFor(GuardianOverview? g, String friendId) {
  if (g == null) return GuardianState.none;
  for (final p in g.guardians) {
    if (p.id == friendId) return p.accepted ? GuardianState.accepted : GuardianState.pending;
  }
  if (g.invites.any((p) => p.id == friendId)) return GuardianState.asksMe;
  return GuardianState.none;
}

Future<void> askGuardian(BuildContext context, WidgetRef ref, FriendCard card, GuardianOverview? g) async {
  final h = '@${card.handle}';
  final state = guardianStateFor(g, card.id);
  switch (state) {
    case GuardianState.accepted:
      showToast(context, '$h — ваш Наглядач');
      return;
    case GuardianState.pending:
      showToast(context, 'Прохання вже надіслано — $h підтвердить у застосунку');
      return;
    case GuardianState.none:
    case GuardianState.asksMe:
      break;
  }
  final asks = state == GuardianState.asksMe;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      key: const ValueKey('friend-guardian-dialog'),
      title: Text(asks ? 'Стати Наглядачем для $h?' : 'Попросити $h бути вашим Наглядачем?'),
      content: Text(asks
          ? 'Ви бачитимете його походи й отримаєте сповіщення, якщо він не відповість на «Все добре?».'
          : 'Друг підтвердить у своєму застосунку. Наглядач бачить ваш похід і отримає сповіщення, якщо ви не відповісте на «Все добре?».'),
      actions: [
        TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Скасувати')),
        FilledButton(
          key: const ValueKey('friend-guardian-confirm'),
          onPressed: () => Navigator.of(c).pop(true),
          child: Text(asks ? 'Погодитися' : 'Попросити'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    final done = await ref.read(guardianRepositoryProvider).person(asks ? 'accept_invite' : 'invite', card.id);
    if (context.mounted) showToast(context, done ?? (asks ? 'Ви — Наглядач для $h' : 'Прохання надіслано'));
  } on ApiException catch (e) {
    if (context.mounted) showToast(context, e.userMessage, isError: true);
  }
  ref.invalidate(guardianProvider);
}

/// Власні приватні точки, якими можна поділитися (не ті, якими поділилися зі мною).
final myPrivatePicksProvider = FutureProvider.autoDispose<List<MapPick>>((ref) async {
  final map = await ref.watch(picksRepositoryProvider).fetchMap(mine: true);
  return [for (final p in map.points) if (p.isMine && !p.isShared && p.visibility == PickVisibility.private) p];
});

Future<void> shareMyPickWith(BuildContext context, WidgetRef ref, FriendCard card) async {
  final h = '@${card.handle}';
  final picked = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _MyPicksSheet(handle: h),
  );
  if (picked == null || !context.mounted) return;
  try {
    final label = await ref.read(picksRepositoryProvider).sharePick(picked, [card.id]);
    if (context.mounted) showToast(context, label ?? 'Поділилися з $h');
  } on ApiException catch (e) {
    if (context.mounted) showToast(context, e.userMessage, isError: true);
  }
}

class _MyPicksSheet extends ConsumerWidget {
  const _MyPicksSheet({required this.handle});

  final String handle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final picks = ref.watch(myPrivatePicksProvider);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: Column(
          key: const ValueKey('friend-share-sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text('Поділитися точкою з $handle', style: AppTheme.appBarTitle.copyWith(fontSize: 18)),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Друг побачить точне місце. Переслати точку далі він не зможе.', style: TextStyle(color: AppTheme.textMuted)),
            ),
            Flexible(
              child: picks.when(
                loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
                error: (e, _) => Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(e is ApiException ? e.userMessage : 'Не вдалося завантажити точки', textAlign: TextAlign.center),
                ),
                data: (list) => list.isEmpty
                    ? const Padding(
                        key: ValueKey('friend-share-empty'),
                        padding: EdgeInsets.all(24),
                        child: Text('Приватних точок поки немає. Позначте знахідку на карті — і зможете поділитися нею.',
                            textAlign: TextAlign.center),
                      )
                    : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final p in list)
                            ListTile(
                              key: ValueKey('friend-share-${p.id}'),
                              leading: Icon(Icons.place_rounded, color: p.markerColor),
                              title: Text(p.nameLabel),
                              subtitle: p.statusLabel.isEmpty ? null : Text(p.statusLabel),
                              onTap: () => Navigator.of(context).pop(p.id),
                            ),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
