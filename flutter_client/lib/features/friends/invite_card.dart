import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/models/friends.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/shop/share_card_frame.dart';

/// Листівка на вибір у «Запросити друга» (PO 2026-12-15): рамка з магазину і чи вона куплена.
class ShareCardChoice {
  const ShareCardChoice({required this.id, required this.title, required this.owned});

  final String id;
  final String title;
  final bool owned;
}

/// Листівки з магазину (`share_card`) для запрошення: куплені — відкриті, решта — під замком. Без мережі й без
/// збереженого магазину відкрита лише вибрана в профілі.
final shareCardChoicesProvider = FutureProvider.autoDispose<List<ShareCardChoice>>((ref) async {
  final equipped = ref.watch(meProvider.select((m) => m.valueOrNull?.equipped['share_card']));
  var items = const <ShopItem>[];
  try {
    final shop = await ref.watch(shopProvider.future);
    items = [for (final s in shop.shelves) if (s.kind == ShopKind.shareCard) ...s.items];
  } catch (_) {}
  final byId = {for (final i in items) i.id: i};
  return [
    for (final id in kShareCardFrames.keys)
      ShareCardChoice(
        id: id,
        title: byId[id]?.title ?? kShareCardFallbackTitles[id] ?? id,
        owned: (byId[id]?.owned ?? false) || id == equipped,
      ),
  ];
});

/// Листівка-запрошення: назва застосунку, заклик, QR із посиланням у Google Play і код. У рамці з магазину або
/// на звичайній білій картці ([frameId] == null).
class InviteCard extends StatelessWidget {
  const InviteCard({super.key, required this.invite, this.frameId});

  final MyInvite invite;
  final String? frameId;

  @override
  Widget build(BuildContext context) {
    final frame = shareCardFrame(frameId);
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.eco_rounded, color: AppTheme.darkGreen, size: 18),
          SizedBox(width: 6),
          Text('Грибний Радар', style: TextStyle(fontWeight: FontWeight.w800, color: AppTheme.darkGreen)),
        ]),
        const SizedBox(height: 8),
        Text('Ходімо по гриби разом!',
            textAlign: TextAlign.center,
            style: AppTheme.heading(20).copyWith(color: AppTheme.darkGreen)),
        const SizedBox(height: 10),
        Semantics(
          label: 'QR-код запрошення в Google Play',
          image: true,
          child: QrImageView(
            key: const ValueKey('invite-qr'),
            data: invite.shareUrl,
            size: 170,
            backgroundColor: Colors.white,
            eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: AppTheme.darkGreen),
            dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: AppTheme.darkGreen),
          ),
        ),
        const SizedBox(height: 8),
        Text('Код друга', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
        SelectableText(
          invite.code,
          key: const ValueKey('invite-code'),
          style: AppTheme.heading(26).copyWith(letterSpacing: 4, color: AppTheme.darkGreen),
        ),
        const SizedBox(height: 6),
        Text('Встанови за QR — і ми одразу друзі',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppTheme.textMuted)),
      ],
    );
    if (frame != null) {
      return KeyedSubtree(
        key: const ValueKey('invite-card'),
        child: FramedShareCard(frame: frame, width: 340, child: content),
      );
    }
    return Container(
      key: const ValueKey('invite-card'),
      width: 300,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(color: Color(0x33000000), offset: Offset(0, 2))],
      ),
      child: content,
    );
  }
}

/// Вибір листівки: «Звичайна» і листівки з магазину; не куплені — притьмарені, із замочком.
class InviteCardPicker extends StatelessWidget {
  const InviteCardPicker({super.key, required this.choices, required this.selected, required this.onSelect, required this.onLocked});

  final List<ShareCardChoice> choices;
  final String? selected;
  final ValueChanged<String?> onSelect;
  final ValueChanged<ShareCardChoice> onLocked;

  @override
  Widget build(BuildContext context) => Row(
        key: const ValueKey('invite-cards'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _Choice(
              keyId: 'plain',
              title: 'Звичайна',
              selected: selected == null,
              locked: false,
              onTap: () => onSelect(null),
              picture: Container(
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6)),
                alignment: Alignment.center,
                child: const Icon(Icons.qr_code_2_rounded, color: AppTheme.darkGreen, size: 30),
              ),
            ),
          ),
          for (final c in choices)
            Expanded(
              child: _Choice(
                keyId: c.id,
                title: c.title,
                selected: selected == c.id,
                locked: !c.owned,
                onTap: () => c.owned ? onSelect(c.id) : onLocked(c),
                picture: Image.asset(shareCardFrame(c.id)!.thumb, fit: BoxFit.cover, excludeFromSemantics: true),
              ),
            ),
        ],
      );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.keyId,
    required this.title,
    required this.selected,
    required this.locked,
    required this.onTap,
    required this.picture,
  });

  final String keyId;
  final String title;
  final bool selected;
  final bool locked;
  final VoidCallback onTap;
  final Widget picture;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: locked ? 'Листівка «$title», купується в магазині' : 'Листівка «$title»',
        excludeSemantics: true,
        child: GestureDetector(
          key: ValueKey('invite-card-$keyId'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(children: [
              AspectRatio(
                aspectRatio: ShareCardFrame.aspect,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: selected ? AppTheme.accentOrange : const Color(0x33000000), width: selected ? 3 : 1),
                  ),
                  child: Stack(fit: StackFit.expand, children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Opacity(opacity: locked ? 0.45 : 1, child: picture),
                    ),
                    if (locked)
                      Center(
                        child: Container(
                          key: ValueKey('invite-card-lock-$keyId'),
                          padding: const EdgeInsets.all(6),
                          decoration: const BoxDecoration(color: Color(0xCC2E1A06), shape: BoxShape.circle),
                          child: const Icon(Icons.lock_rounded, size: 18, color: Color(0xFFFFE9C9)),
                        ),
                      ),
                    if (selected)
                      const Positioned(
                        right: 2,
                        top: 2,
                        child: Icon(Icons.check_circle_rounded, size: 20, color: AppTheme.accentOrange),
                      ),
                  ]),
                ),
              ),
              const SizedBox(height: 4),
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: locked ? AppTheme.textMuted : AppTheme.darkGreen)),
            ]),
          ),
        ),
      );
}
