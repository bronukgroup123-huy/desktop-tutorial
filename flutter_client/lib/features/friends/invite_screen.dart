import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/friends.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/friends/invite_card.dart';
import 'package:flutter_client/features/navigation/nav_bar_style.dart' show seeThroughRoute;
import 'package:flutter_client/features/profile/cabin_sheet.dart';
import 'package:flutter_client/features/profile/profile_header.dart' show kLevelInk, kLevelPlank;
import 'package:flutter_client/features/shop/cabin_room.dart' show BrassPlate, CabinNail, CabinSign;
import 'package:flutter_client/features/shop/shop_screen.dart';

/// «Запросити друга» (B9.5, ADR-021 §21.4): листівка з кодом і QR (звичайна або куплена в магазині, PO 2026-12-15)
/// і посилання в Google Play.
/// Друг встановлює за посиланням — і ви одразу друзі; +10 балів обом після його першого походу.
class InviteScreen extends ConsumerWidget {
  const InviteScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invite = ref.watch(myInviteProvider);
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
    // тло — сучасний коричневий «грибний» градієнт (PO 2026-12-15); вміст гортається під панеллю
    return Scaffold(
      backgroundColor: const Color(0xFF3B2314),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 0,
        foregroundColor: kLevelInk,
        iconTheme: const IconThemeData(color: kLevelInk, shadows: [Shadow(color: Color(0xCC000000), offset: Offset(0, 1.5))]),
        title: const CabinSign('Запросити друга'),
      ),
      body: Stack(children: [
        const Positioned.fill(child: DecoratedBox(key: ValueKey('invite-wall'), decoration: kInviteBackdrop)),
        // м'які світлі плями — як світло крізь крону над грибами
        const Positioned.fill(child: DecoratedBox(decoration: kInviteGlow)),
        Padding(
          padding: EdgeInsets.only(top: top),
          child: ClipRect(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: RefreshIndicator(
                onRefresh: () => ref.refresh(myInviteProvider.future),
                child: invite.when(
                  loading: () => const Center(child: CircularProgressIndicator(color: kLevelInk)),
                  error: (e, _) => ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      _Paper(
                        child: Text(
                          e is ApiException ? e.userMessage : 'Не вдалося отримати код. Перевірте інтернет.',
                          key: const ValueKey('invite-error'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: kSheetInk, fontSize: 14, height: 1.35),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Center(
                        child: FilledButton(
                          style: _woodButton,
                          onPressed: () => ref.invalidate(myInviteProvider),
                          child: const Text('Повторити'),
                        ),
                      ),
                    ],
                  ),
                  data: (i) => _InviteBody(invite: i),
                ),
              ),
            ),
          ),
        ),
      ]),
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

  /// Поділитись посиланням — разом із листівкою-картинкою (PO 2026-12-15). Текст завжди містить посилання;
  /// його ж копіюємо в буфер — якщо застосунок, куди надсилають, загубить підпис до картинки, лишається вставити.
  /// Без картинки (збій рендеру) — лише текст із посиланням.
  Future<void> _share() async {
    setState(() => _busy = true);
    final text = invite.shareText.contains(invite.shareUrl) ? invite.shareText : '${invite.shareText}\n${invite.shareUrl}';
    try {
      await Clipboard.setData(ClipboardData(text: invite.shareUrl));
    } catch (_) {}
    try {
      final boundary = _cardKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/mushroom_invite.png');
      await file.writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
      _sent(await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'image/png')], text: text, subject: 'Грибний Радар')));
    } catch (_) {
      try {
        _sent(await SharePlus.instance.share(ShareParams(text: text, subject: 'Грибний Радар')));
      } catch (_) {}
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Листівку надіслано (не скасовано) — «перша листівка» (+5 спор, раз; нагорода — зі стрічки нарахувань).
  void _sent(ShareResult r) {
    if (r.status == ShareResultStatus.dismissed) return;
    ref.read(meRepositoryProvider).recordMilestone('postcard').ignore();
  }

  @override
  Widget build(BuildContext context) {
    final choices = ref.watch(shareCardChoicesProvider).valueOrNull ?? const <ShareCardChoice>[];
    final selected = _selected(choices);
    return ListView(
      key: const ValueKey('invite-list'),
      padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        const _Paper(
          child: Text(
            'Надішліть другові листівку або покажіть QR. Посилання відкриває Google Play — встановіть за ним, '
            'і ви одразу станете друзями.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kSheetInk, fontSize: 13.5, height: 1.35),
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: RepaintBoundary(key: _cardKey, child: InviteCard(invite: invite, frameId: selected)),
        ),
        const SizedBox(height: 14),
        const _PlankTitle('Листівка'),
        _Paper(
          padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
          child: InviteCardPicker(
          choices: choices,
          selected: selected,
          onSelect: (id) => setState(() {
            _picked = id;
            _pickedByHand = true;
          }),
          onLocked: _locked,
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: _woodButton,
          key: const ValueKey('invite-share'),
          icon: const Icon(Icons.share_rounded),
          label: const Text('Поділитись посиланням'),
          onPressed: _busy ? null : _share,
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const ValueKey('invite-copy'),
          style: OutlinedButton.styleFrom(
            backgroundColor: const Color(0xFFF8ECD2),
            foregroundColor: kSheetInk,
            side: const BorderSide(color: Color(0xFF7A4622), width: 1.2),
            minimumSize: const Size.fromHeight(48),
          ),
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
          BrassPlate(
            '${invite.label!}\nЗапрошено: ${invite.invited} · бонусів отримано: ${invite.rewarded}',
            key: const ValueKey('invite-bonus'),
          ),
        ],
      ],
    );
  }
}

/// Головна кнопка — темне дерево з кремовим написом, як табличка «Друзі».
final _woodButton = FilledButton.styleFrom(
  backgroundColor: const Color(0xFF7A4622),
  foregroundColor: kLevelInk,
  minimumSize: const Size.fromHeight(48),
  side: const BorderSide(color: Color(0xFF3B2213)),
);

/// Аркуш пергаменту на колодах: тонка темна кромка й чітка тінь, без розмиття.
class _Paper extends StatelessWidget {
  const _Paper({required this.child, this.padding = const EdgeInsets.fromLTRB(14, 12, 14, 12)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: kSheetPaper),
          border: Border.all(color: const Color(0xFFB98A55)),
          boxShadow: const [BoxShadow(color: Color(0x66000000), offset: Offset(0, 3))],
        ),
        child: child,
      );
}

/// Назва розділу — дерев'яна дощечка з цвяшками на стіні.
class _PlankTitle extends StatelessWidget {
  const _PlankTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            header: true,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              decoration: kLevelPlank,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const CabinNail(),
                const SizedBox(width: 8),
                Text(text, style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 15, fontWeight: FontWeight.w800, color: kLevelInk)),
                const SizedBox(width: 8),
                const CabinNail(),
              ]),
            ),
          ),
        ),
      );
}

/// Тло «Запросити друга»: глибокий коричневий шапки боровика вгорі → карамель → вершкова ніжка гриба внизу,
/// з теплим відблиском угорі праворуч (PO 2026-12-15: «гарний, сучасний коричневий грибний градієнт»).
const kInviteBackdrop = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF3B2314), Color(0xFF6B4027), Color(0xFFA0683D), Color(0xFFD7B07A)],
    stops: [0, 0.35, 0.7, 1],
  ),
);

const kInviteGlow = BoxDecoration(
  gradient: RadialGradient(
    center: Alignment(0.85, -0.75),
    radius: 0.9,
    colors: [Color(0x55FFD38A), Color(0x00FFD38A)],
  ),
);
