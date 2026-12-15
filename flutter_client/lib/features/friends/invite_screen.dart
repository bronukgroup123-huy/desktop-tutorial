import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/ui.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/friends.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/friends/invite_card.dart';
import 'package:flutter_client/features/navigation/nav_bar_style.dart' show seeThroughRoute;
import 'package:flutter_client/features/shop/shop_screen.dart';

/// «Запросити друга» (B9.5, ADR-021 §21.4): листівка з кодом і QR (звичайна або куплена в магазині, PO 2026-12-15)
/// і посилання в Google Play.
/// Друг встановлює за посиланням — і ви одразу друзі; +10 балів обом після його першого походу.
class InviteScreen extends ConsumerWidget {
  const InviteScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invite = ref.watch(myInviteProvider);
    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      appBar: AppBar(title: Text('Запросити друга', style: AppTheme.appBarTitle)),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(myInviteProvider.future),
        child: invite.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                e is ApiException ? e.userMessage : 'Не вдалося отримати код. Перевірте інтернет.',
                key: const ValueKey('invite-error'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Center(
                child: TextButton(onPressed: () => ref.invalidate(myInviteProvider), child: const Text('Повторити')),
              ),
            ],
          ),
          data: (i) => _InviteBody(invite: i),
        ),
      ),
    );
  }
}

class _InviteBody extends ConsumerStatefulWidget {
  const _InviteBody({required this.invite});

  final MyInvite invite;

  @override
  ConsumerState<_InviteBody> createState() => _InviteBodyState();
}

class _InviteBodyState extends ConsumerState<_InviteBody> {
  final _cardKey = GlobalKey();
  bool _busy = false;

  /// Вибрана листівка: null — звичайна. Доки людина не вибрала сама — та, що вибрана в профілі (якщо куплена).
  String? _picked;
  bool _pickedByHand = false;

  MyInvite get invite => widget.invite;

  String? _selected(List<ShareCardChoice> choices) {
    if (_pickedByHand) return _picked;
    final equipped = ref.watch(meProvider.select((m) => m.valueOrNull?.equipped['share_card']));
    return choices.any((c) => c.id == equipped && c.owned) ? equipped : null;
  }

  void _locked(ShareCardChoice c) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        key: const ValueKey('invite-card-locked'),
        content: Text('Листівка «${c.title}» — у магазині'),
        action: SnackBarAction(
          label: 'До магазину',
          onPressed: () => Navigator.of(context).push(seeThroughRoute(const ShopScreen())),
        ),
      ));
  }

  /// Листівку — картинкою разом із посиланням; без картинки (збій рендеру) — лише текст.
  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final boundary = _cardKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/mushroom_invite.png');
      await file.writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'image/png')], text: invite.shareText));
    } catch (_) {
      try {
        await SharePlus.instance.share(ShareParams(text: invite.shareText));
      } catch (_) {}
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final choices = ref.watch(shareCardChoicesProvider).valueOrNull ?? const <ShareCardChoice>[];
    final selected = _selected(choices);
    return ListView(
      key: const ValueKey('invite-list'),
      padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        Text(
          'Надішліть другові листівку або покажіть QR. Посилання відкриває Google Play — встановіть за ним, '
          'і ви одразу станете друзями.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        Center(
          child: RepaintBoundary(key: _cardKey, child: InviteCard(invite: invite, frameId: selected)),
        ),
        const SizedBox(height: 14),
        const SectionTitle('Листівка', padding: EdgeInsets.fromLTRB(4, 0, 4, 8)),
        InviteCardPicker(
          choices: choices,
          selected: selected,
          onSelect: (id) => setState(() {
            _picked = id;
            _pickedByHand = true;
          }),
          onLocked: _locked,
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const ValueKey('invite-share'),
          icon: const Icon(Icons.share_rounded),
          label: const Text('Надіслати листівку'),
          onPressed: _busy ? null : _share,
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const ValueKey('invite-copy'),
          icon: const Icon(Icons.copy_rounded),
          label: const Text('Скопіювати посилання'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: invite.shareUrl));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Посилання скопійовано')));
            }
          },
        ),
        if (invite.label != null) ...[
          const SizedBox(height: 16),
          AppTile(
            key: const ValueKey('invite-bonus'),
            icon: Icons.emoji_events_outlined,
            title: invite.label!,
            subtitle: 'Запрошено: ${invite.invited} · бонусів отримано: ${invite.rewarded}',
          ),
        ],
      ],
    );
  }
}
