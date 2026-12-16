import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/features/rewards/reward_fx.dart';

/// Сертифікат «Знавець грибів» у рамці на стіні хатинки (PO 2026-12-14): з'являється, коли пройдено всі тести
/// «Навчання» (сервер ставить `certified_at`); власник може зняти чи повісити рамку в налаштуваннях стіни.
/// Рамка й папір — малюнки власника; текст накладає застосунок (Merriweather, як бирки на столі).
const kCertFrame = 'assets/profile/cert_frame.webp';
const kCertPaper = 'assets/profile/cert_paper.webp';

/// Пропорції рамки (600×879) і місце паперу в ній: трохи ширше за отвір — край паперу ховається під золотий кант.
const kCertFrameAspect = 600 / 879;
const _paperL = 0.125, _paperT = 0.248, _paperR = 0.875, _paperB = 0.91;

const _ink = Color(0xFF4A2A12);
const _inkSoft = Color(0xFF7A4E26);

const _months = [
  'січня', 'лютого', 'березня', 'квітня', 'травня', 'червня',
  'липня', 'серпня', 'вересня', 'жовтня', 'листопада', 'грудня',
];

/// Ім'я на сертифікаті: довге (понад 14 знаків; у профілі до 30) — на два-три рядки, щоб літери лишалися великими.
/// Розрив — на пробілі, дефісі чи підкресленні (дефіс і підкреслення лишаються в кінці рядка); слово без таких
/// місць — один рядок, який за потреби зменшується.
String certificateNameLines(String name) {
  final n = name.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (n.length <= 14) return n;
  final tokens = [for (final m in RegExp(r'[^ _-]+(?:[_-]| |$)').allMatches(n)) m.group(0)!];
  if (tokens.length < 2) return n;
  final lines = n.length <= 26 ? 2 : 3;
  final target = (n.length / lines).ceil();
  final out = <String>[];
  var cur = '';
  for (final t in tokens) {
    if (cur.isNotEmpty && cur.trimRight().length + t.trimRight().length > target + 3 && out.length < lines - 1) {
      out.add(cur.trimRight());
      cur = '';
    }
    cur += t;
  }
  out.add(cur.trimRight());
  return out.join('\n');
}

/// «14 грудня 2026».
String certificateDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

/// Папір сертифіката з текстом. Малюється на полотні 300×400 і масштабується — однаковий і на стіні, і збільшений.
class CertificatePaper extends StatelessWidget {
  const CertificatePaper({super.key, required this.name, required this.date});

  final String name;
  final DateTime date;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.fill,
        child: SizedBox(
          width: 300,
          height: 400,
          child: Stack(children: [
            Positioned.fill(child: Image.asset(kCertPaper, fit: BoxFit.cover, gaplessPlayback: true)),
            // текст великий (PO 2026-12-14: «не видно, що написано») — мало слів, кожен рядок на всю ширину між
            // гілочками рамки паперу; рамку на стіні не збільшуємо
            Positioned(
              left: 40,
              right: 40,
              top: 48,
              bottom: 74,
              child: DefaultTextStyle(
                style: const TextStyle(fontFamily: AppTheme.serif, color: _ink, height: 1.1),
                textAlign: TextAlign.center,
                child: Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  const _Line(Text('СЕРТИФІКАТ', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: 1.5))),
                  const _Line(Text('знавця грибів', style: TextStyle(fontSize: 26, color: _inkSoft))),
                  const _Flourish(),
                  _Line(Text(certificateNameLines(name),
                      key: const ValueKey('certificate-name'), maxLines: 3, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w700, height: 1.05))),
                  const _Line(Text('пройдено всі тести\n«Навчання»', style: TextStyle(fontSize: 19, color: _inkSoft, height: 1.2))),
                  _Line(Text(certificateDate(date), key: const ValueKey('certificate-date'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
                ]),
              ),
            ),
            // «підпис» біля печатки
            Positioned(
              left: 92,
              bottom: 42,
              child: Column(children: [
                const Text('Грибний Радар',
                    style: TextStyle(fontFamily: AppTheme.serif, fontSize: 14, color: _inkSoft, fontStyle: FontStyle.italic)),
                Container(margin: const EdgeInsets.only(top: 2), height: 1.5, width: 104, color: const Color(0x667A4E26)),
              ]),
            ),
          ]),
        ),
      );
}

/// Рядок на всю доступну ширину: довгий (ім'я) — зменшується, щоб уміститися, короткий — свого розміру.
class _Line extends StatelessWidget {
  const _Line(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(width: double.infinity, child: FittedBox(fit: BoxFit.scaleDown, child: child));
}

/// Розділювач: дві тонкі лінії й маленький листочок-ромб посередині.
class _Flourish extends StatelessWidget {
  const _Flourish();

  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(height: 1.5, width: 70, color: const Color(0x997A4E26)),
        const SizedBox(width: 6),
        Transform.rotate(angle: math.pi / 4, child: Container(width: 10, height: 10, color: const Color(0xFF8A5A2B))),
        const SizedBox(width: 6),
        Container(height: 1.5, width: 70, color: const Color(0x997A4E26)),
      ]);
}

/// Рамка з папером усередині; [glint] 0…1 — сонячний відблиск, що пробігає по склу.
class CertificateFramed extends StatelessWidget {
  const CertificateFramed({super.key, required this.name, required this.date, this.glint = 0});

  final String name;
  final DateTime date;
  final double glint;

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: kCertFrameAspect,
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth, h = c.maxHeight;
          final paper = Rect.fromLTRB(_paperL * w, _paperT * h, _paperR * w, _paperB * h);
          return Stack(children: [
            Positioned.fromRect(rect: paper, child: CertificatePaper(name: name, date: date)),
            if (glint > 0 && glint < 1)
              Positioned.fromRect(
                rect: paper,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment(-1.6 + glint * 3.2, -1),
                        end: Alignment(-0.9 + glint * 3.2, 1),
                        colors: const [Color(0x00FFFFFF), Color(0x66FFF6DC), Color(0x00FFFFFF)],
                      ),
                    ),
                  ),
                ),
              ),
            Positioned.fill(child: Image.asset(kCertFrame, fit: BoxFit.fill, gaplessPlayback: true)),
          ]);
        }),
      );
}

/// Рамка на стіні хатинки: від дотику гойдається на цвяху, по склу пробігає відблиск, і сертифікат
/// відкривається збільшеним, щоб прочитати. Один відблиск — коли рамка з'являється. Без анімації — у «зменшити анімацію».
class CabinCertificate extends StatefulWidget {
  const CabinCertificate({super.key, required this.name, required this.date, this.reward});

  final String name;
  final DateTime date;

  /// Кнопка «Отримати нагороду» у збільшеному сертифікаті; `null` — немає (без мережі чи нагороду вимкнено).
  final CertificateRewardAction? reward;

  @override
  State<CabinCertificate> createState() => _CabinCertificateState();
}

class _CabinCertificateState extends State<CabinCertificate> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  bool _greeted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_greeted) return;
    _greeted = true;
    if (!MediaQuery.disableAnimationsOf(context)) {
      Future<void>.delayed(const Duration(milliseconds: 700), () {
        if (mounted) _a.forward(from: 0.5);
      });
    }
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  void _tap() {
    if (!MediaQuery.disableAnimationsOf(context)) _a.forward(from: 0);
    showCertificate(context, name: widget.name, date: widget.date, reward: widget.reward);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Сертифікат знавця грибів',
        child: GestureDetector(
          key: const ValueKey('cabin-certificate'),
          behavior: HitTestBehavior.opaque,
          onTap: _tap,
          child: AnimatedBuilder(
            animation: _a,
            builder: (context, _) {
              final t = _a.value;
              // гойдання — лише в першій половині (від дотику); відблиск — у другій
              final swing = (t <= 0 || t >= 0.5) ? 0.0 : math.sin(t * 2 * math.pi * 4) * (1 - t * 2) * 0.07;
              final glint = t <= 0.5 || t >= 1 ? 0.0 : (t - 0.5) * 2;
              return Transform.rotate(
                key: const ValueKey('certificate-swing'),
                angle: swing,
                alignment: const Alignment(0, -0.97),
                child: CertificateFramed(name: widget.name, date: widget.date, glint: glint),
              );
            },
          ),
        ),
      );
}

/// Нагорода за сертифікат у збільшеному вигляді: скільки спор, чи вже забрано, і як забрати (повертає підпис
/// сервера; помилка — виняток).
class CertificateRewardAction {
  const CertificateRewardAction({required this.amount, required this.claimed, required this.claim});

  final int amount;
  final bool claimed;
  /// Забрати нагороду: підпис, скільки нараховано (0 — уже забрано) і баланс після.
  final Future<CertificateClaim> Function() claim;
}

typedef CertificateClaim = ({String label, int amount, int? balance});

/// Збільшений сертифікат (від дотику по рамці, PO 2026-12-14): на весь екран, щоб розгледіти й прочитати; можна
/// ще наблизити двома пальцями. Нікуди не переходить; закривається дотиком поза ним або кнопкою «Закрити».
/// Під ним — невеличка кнопка «Отримати нагороду» (+50 спор, один раз).
Future<void> showCertificate(BuildContext context, {required String name, required DateTime date, CertificateRewardAction? reward}) =>
    showDialog<void>(
      context: context,
      barrierColor: const Color(0xD9140A04),
      builder: (context) => Dialog(
        key: const ValueKey('certificate-dialog'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: InteractiveViewer(
              key: const ValueKey('certificate-zoom'),
              maxScale: 3,
              child: CertificateFramed(name: name, date: date),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 8, alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (reward != null) _RewardButton(reward: reward),
            FilledButton(
              key: const ValueKey('certificate-close'),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Закрити'),
            ),
          ]),
        ]),
      ),
    );

class _RewardButton extends StatefulWidget {
  const _RewardButton({required this.reward});

  final CertificateRewardAction reward;

  @override
  State<_RewardButton> createState() => _RewardButtonState();
}

class _RewardButtonState extends State<_RewardButton> {
  late bool _claimed = widget.reward.claimed;
  bool _busy = false;
  String? _label;
  bool _error = false;

  Future<void> _claim() async {
    setState(() {
      _busy = true;
      _error = false;
    });
    try {
      final res = await widget.reward.claim();
      if (!mounted) return;
      // спори злітають монетками з кнопки в банку
      if (res.amount > 0) showReward(context, RewardCurrency.spores, res.amount, balanceAfter: res.balance, label: 'за сертифікат');
      setState(() {
        _claimed = true;
        _label = res.label;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = true;
          _label = 'Не вдалося — спробуйте ще раз';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const honey = Color(0xFFF2B648);
    if (_claimed) {
      return Container(
        key: const ValueKey('certificate-reward-done'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: const Color(0x33F2B648), borderRadius: BorderRadius.circular(20), border: Border.all(color: honey)),
        child: Text(_label ?? 'Нагороду отримано',
            style: const TextStyle(color: Color(0xFFF6E7C8), fontWeight: FontWeight.w600, fontSize: 13)),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [
      FilledButton.tonalIcon(
        key: const ValueKey('certificate-reward'),
        style: FilledButton.styleFrom(
          backgroundColor: honey,
          foregroundColor: const Color(0xFF3A1E0C),
          visualDensity: VisualDensity.compact,
          textStyle: const TextStyle(fontFamily: AppTheme.sans, fontSize: 13, fontWeight: FontWeight.w700),
        ),
        onPressed: _busy ? null : _claim,
        icon: _busy
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.redeem_rounded, size: 18),
        label: Text('Отримати нагороду · +${widget.reward.amount} спор'),
      ),
      if (_error && _label != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(_label!, style: const TextStyle(color: Color(0xFFF6E7C8), fontSize: 12)),
        ),
    ]);
  }
}
