import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/pick.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/friends/friends_porch.dart' show kFriendsMapHero, kPorchBeam, kPorchMap;
import 'package:flutter_client/features/picks/mushroom_marker.dart';
import 'package:flutter_client/features/picks/pick_card_sheet.dart';
import 'package:flutter_client/features/profile/cabin_sheet.dart' show kSheetInk, kSheetInkMuted;
import 'package:flutter_client/features/profile/profile_header.dart' show kLevelInk;
import 'package:flutter_client/features/shop/cabin_room.dart' show CabinSign;

/// Колоди стіни ґанку — смуга з двох колод, що повторюється донизу.
const kPorchLogsAsset = 'assets/friends/logs.webp';

/// «Точки від друзів» (B9.4, ADR-021 §21.5; вигляд — PO 2026-12-19): мапа зі стіни ґанку перелітає нагору екрана,
/// під нею на тих самих колодах приколоті латунними кнопками картки точок. Тап по картці — картка точки з
/// «Показати на карті» (наша карта) і «Відкрити в Google Картах»; значок місця на картці — одразу на нашу карту.
/// Точка зникає зі списку, коли друг відкликав доступ, видалив її, зробив публічною або ви більше не друзі.
class SharedPicksScreen extends ConsumerWidget {
  const SharedPicksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final picks = ref.watch(sharedPicksProvider);
    final mq = MediaQuery.of(context);
    final top = mq.padding.top + kToolbarHeight;
    final mapW = math.min(mq.size.width * 0.74, 340.0);
    return Scaffold(
      backgroundColor: kPorchBeam,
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
        title: const CabinSign('Точки від друзів'),
      ),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          image: DecorationImage(image: AssetImage(kPorchLogsAsset), fit: BoxFit.fitWidth, repeat: ImageRepeat.repeatY, alignment: Alignment.topCenter),
        ),
        child: RefreshIndicator(
          edgeOffset: top,
          color: kSheetInk,
          onRefresh: () => ref.refresh(sharedPicksProvider.future),
          child: ListView(
            key: const ValueKey('shared-picks-list'),
            padding: EdgeInsets.fromLTRB(16, top + 4, 16, 24 + mq.padding.bottom),
            children: [
              Center(
                child: Transform.rotate(
                  angle: -0.02,
                  child: SizedBox(
                    width: mapW,
                    child: Hero(tag: kFriendsMapHero, child: Image.asset(kPorchMap.asset, fit: BoxFit.contain)),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              ...picks.when(
                loading: () => const [Center(child: CircularProgressIndicator(color: kLevelInk))],
                error: (e, _) => [
                  _PinnedNote(
                    key: const ValueKey('shared-picks-error'),
                    tilt: 0.01,
                    child: Text(
                      e is ApiException ? e.userMessage : 'Не вдалося завантажити. Перевірте інтернет.',
                      textAlign: TextAlign.center,
                      style: _noteText,
                    ),
                  ),
                ],
                data: (list) => list.isEmpty
                    ? const [
                        _PinnedNote(
                          key: ValueKey('shared-picks-empty'),
                          tilt: -0.012,
                          child: Text(
                            'Поки ніхто не поділився з вами точкою. Коли друг поділиться своїм місцем, '
                            'воно з’явиться тут і на карті.',
                            textAlign: TextAlign.center,
                            style: _noteText,
                          ),
                        ),
                      ]
                    : [
                        for (final (i, p) in list.indexed)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: _PickNote(pick: p, tilt: i.isEven ? -0.012 : 0.01),
                          ),
                      ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const _noteText = TextStyle(fontFamily: AppTheme.sans, fontSize: 15, height: 1.35, color: kSheetInk);

/// Картка однієї точки: гриб, назва, від кого й коли; значок місця — на нашу карту.
class _PickNote extends ConsumerWidget {
  const _PickNote({required this.pick, required this.tilt});

  final SharedPick pick;
  final double tilt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subtitle = [pick.sharedFromLabel, if (pick.dateLabel != null) pick.dateLabel!].join(' · ');
    return _PinnedNote(
      key: ValueKey('shared-pick-${pick.id}'),
      tilt: tilt,
      padding: const EdgeInsets.fromLTRB(14, 14, 4, 10),
      onTap: () async {
        await showPickCard(context, pick.id);
        // друг міг відкликати доступ, поки картка була відкрита
        ref.invalidate(sharedPicksProvider);
      },
      child: Row(children: [
        const ExcludeSemantics(child: MushroomMarker(color: Color(0xFF8E24AA), isPrivate: false, size: 40)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              pick.nameLabel,
              style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 18, fontWeight: FontWeight.w700, color: kSheetInk, height: 1.2),
            ),
            const SizedBox(height: 3),
            Text(subtitle, style: const TextStyle(fontFamily: AppTheme.sans, fontSize: 13.5, height: 1.3, color: kSheetInkMuted)),
          ]),
        ),
        IconButton(
          key: ValueKey('shared-pick-map-${pick.id}'),
          tooltip: 'Показати на карті',
          onPressed: () => showPickOnMap(ref, GoRouter.of(context), id: pick.id, point: pick.point),
          icon: const Icon(Icons.place_outlined, color: Color(0xFF9A5414), size: 28),
        ),
      ]),
    );
  }
}

/// Аркуш крафт-паперу, приколотий до колоди латунною кнопкою; трохи перекошений, як прикололи рукою.
class _PinnedNote extends StatelessWidget {
  const _PinnedNote({super.key, required this.child, required this.tilt, this.onTap, this.padding = const EdgeInsets.fromLTRB(18, 20, 18, 16)});

  final Widget child;
  final double tilt;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: tilt,
        child: Stack(clipBehavior: Clip.none, children: [
          Material(
            color: Colors.transparent,
            child: Ink(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFF7EBD2), Color(0xFFEAD5AE)],
                ),
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: const Color(0xFFB8925E)),
                boxShadow: const [BoxShadow(color: Color(0x80000000), offset: Offset(0, 3), blurRadius: 6)],
              ),
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(3),
                splashColor: const Color(0x33D9842A),
                child: Padding(padding: padding, child: child),
              ),
            ),
          ),
          const Positioned(top: -6, left: 0, right: 0, child: Center(child: _BrassPin())),
        ]),
      );
}

/// Латунна кнопка-цвях з відблиском.
class _BrassPin extends StatelessWidget {
  const _BrassPin();

  @override
  Widget build(BuildContext context) => Container(
        width: 16,
        height: 16,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(center: Alignment(-0.35, -0.4), colors: [Color(0xFFFFE7A3), Color(0xFFD9A441), Color(0xFF7A5214)], stops: [0, 0.45, 1]),
          boxShadow: [BoxShadow(color: Color(0x99000000), offset: Offset(1, 2), blurRadius: 2)],
        ),
      );
}
