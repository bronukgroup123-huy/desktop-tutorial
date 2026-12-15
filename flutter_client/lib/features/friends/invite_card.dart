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
    final ShareCardFrame? frame = shareCardFrame(frameId);
    final framed = frame != null;
    // у рамці поле вужче — QR трохи менший, а напис верстається рівно на ширину поля й не дрібнішає
    final qr = framed ? 128.0 : 150.0;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // шапка: назва застосунку від руки між двома гілочками; великий шрифт у системі — зменшується
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const _Sprig(flip: true),
          const SizedBox(width: 6),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('Грибний Радар', style: _hand(20, bold: true, color: kInviteBrown)),
            ),
          ),
          const SizedBox(width: 6),
          const _Sprig(),
        ]),
        const SizedBox(height: 4),
        // привітання, як на старій листівці: трохи навскіс, з розчерком пензля під ним
        Transform.rotate(
          angle: -0.045,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Ходімо по гриби\nразом!',
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: AppTheme.greeting, fontSize: 34, height: 1.05, color: kInviteGreen)),
            CustomPaint(size: const Size(170, 12), painter: const _BrushStroke()),
          ]),
        ),
        const SizedBox(height: 14),
        // QR — на «поштовій марці» з зубчиками, поверх кута — поштовий штемпель
        Semantics(
          label: 'QR-код запрошення в Google Play',
          image: true,
          child: Stack(clipBehavior: Clip.none, children: [
            CustomPaint(
              painter: const _StampPainter(),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: QrImageView(
                  key: const ValueKey('invite-qr'),
                  data: invite.shareUrl,
                  size: qr,
                  padding: EdgeInsets.zero,
                  backgroundColor: Colors.white,
                  eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: kInviteGreen),
                  dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: kInviteGreen),
                ),
              ),
            ),
            const Positioned(right: -44, top: -24, child: IgnorePointer(child: CustomPaint(size: Size(64, 64), painter: _PostmarkPainter()))),
          ]),
        ),
        const SizedBox(height: 12),
        Text('код друга', style: _hand(19, color: kInviteBrown)),
        SelectableText(
          invite.code,
          key: const ValueKey('invite-code'),
          style: _hand(36, bold: true, color: kInviteGreen).copyWith(letterSpacing: 3, height: 1.0),
        ),
        const SizedBox(height: 6),
        Text('Наведи камеру на марку —\nі ми одразу друзі', textAlign: TextAlign.center, style: _hand(19, color: kInviteBrown).copyWith(height: 1.1)),
      ],
    );
    if (frame != null) {
      return KeyedSubtree(
        key: const ValueKey('invite-card'),
        child: FramedShareCard(
          frame: frame,
          width: kInviteFramedWidth,
          layoutWidth: kInviteFramedWidth * (1 - frame.inset.left - frame.inset.right),
          child: content,
        ),
      );
    }
    // звичайна листівка — кремовий папір із тонкою подвійною рамкою
    return Container(
      key: const ValueKey('invite-card'),
      width: 300,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: kInvitePaper,
        borderRadius: BorderRadius.circular(6),
        boxShadow: const [BoxShadow(color: Color(0x40000000), offset: Offset(0, 2))],
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0x995A3A1E), width: 1),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Container(
          padding: const EdgeInsets.all(2),
          child: content,
        ),
      ),
    );
  }
}

/// Чорнила листівки: темно-лісовий зелений і горіховий коричневий; папір звичайної листівки — кремовий.
const kInviteGreen = Color(0xFF2E4A22);
const kInviteBrown = Color(0xFF6A4524);
const kInvitePaper = Color(0xFFFBF3E2);

/// Ширина листівки в рамці на екрані запрошення.
const kInviteFramedWidth = 360.0;

/// Гілочка папороті біля назви застосунку.
class _Sprig extends StatelessWidget {
  const _Sprig({this.flip = false});

  final bool flip;

  @override
  Widget build(BuildContext context) => Transform.flip(
        flipX: flip,
        child: const Icon(Icons.eco_rounded, size: 15, color: Color(0xFF6E8B3D)),
      );
}

TextStyle _hand(double size, {bool bold = false, required Color color}) =>
    TextStyle(fontFamily: AppTheme.hand, fontSize: size, fontWeight: bold ? FontWeight.w700 : FontWeight.w400, color: color);

/// Розчерк пензлем під привітанням: потовщений посередині, з тоншими кінчиками.
class _BrushStroke extends CustomPainter {
  const _BrushStroke();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final path = Path()
      ..moveTo(0, h * 0.62)
      ..quadraticBezierTo(w * 0.35, h * 0.15, w * 0.7, h * 0.35)
      ..quadraticBezierTo(w * 0.88, h * 0.45, w, h * 0.2)
      ..quadraticBezierTo(w * 0.86, h * 0.75, w * 0.68, h * 0.62)
      ..quadraticBezierTo(w * 0.36, h * 0.5, 0, h * 0.62)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xCCB8862F));
  }

  @override
  bool shouldRepaint(_BrushStroke old) => false;
}

/// Поштовий штемпель: два кола і хвилясті лінії, коричневе чорнило, напівпрозоре — щоб QR під ним читався.
class _PostmarkPainter extends CustomPainter {
  const _PostmarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = const Color(0x8C6A4524);
    final c = Offset(size.width * 0.38, size.height / 2);
    final r = size.height * 0.4;
    canvas.drawCircle(c, r, ink);
    canvas.drawCircle(c, r * 0.72, ink..strokeWidth = 1);
    ink.strokeWidth = 1.4;
    for (var k = -1; k <= 1; k++) {
      final y = c.dy + k * r * 0.45;
      final p = Path()..moveTo(c.dx + r * 0.9, y);
      for (var x = c.dx + r * 0.9; x < size.width + 10; x += 8) {
        p.relativeQuadraticBezierTo(2, -3, 4, 0);
        p.relativeQuadraticBezierTo(2, 3, 4, 0);
      }
      canvas.drawPath(p, ink);
    }
  }

  @override
  bool shouldRepaint(_PostmarkPainter old) => false;
}

/// Поштова марка: білий папір із зубчиками по краях і тонкою рамкою всередині.
class _StampPainter extends CustomPainter {
  const _StampPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const r = 3.2, step = 10.0;
    final rect = Offset.zero & size;
    var paper = Path()..addRect(rect);
    final holes = Path();
    for (var x = step / 2; x < size.width; x += step) {
      holes
        ..addOval(Rect.fromCircle(center: Offset(x, 0), radius: r))
        ..addOval(Rect.fromCircle(center: Offset(x, size.height), radius: r));
    }
    for (var y = step / 2; y < size.height; y += step) {
      holes
        ..addOval(Rect.fromCircle(center: Offset(0, y), radius: r))
        ..addOval(Rect.fromCircle(center: Offset(size.width, y), radius: r));
    }
    paper = Path.combine(PathOperation.difference, paper, holes);
    canvas.drawPath(paper.shift(const Offset(0, 1.5)), Paint()..color = const Color(0x33000000));
    canvas.drawPath(paper, Paint()..color = Colors.white);
    canvas.drawRect(rect.deflate(7), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0x666A4524));
  }

  @override
  bool shouldRepaint(_StampPainter old) => false;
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
                      color: locked ? const Color(0xFF7A5534) : const Color(0xFF3E2512))),
            ]),
          ),
        ),
      );
}
