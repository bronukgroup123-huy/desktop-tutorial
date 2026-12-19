import 'dart:async';
import 'dart:math' as math;
import 'dart:io' show Platform;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/features/friends/invite_screen.dart';
import 'package:flutter_client/features/cat/cat_gift.dart';
import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/push.dart';
import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/friends.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/friends/friend_profile_screen.dart';
import 'package:flutter_client/features/friends/friends_porch.dart';
import 'package:flutter_client/features/profile/cabin_sheet.dart';
import 'package:flutter_client/features/picks/shared_picks_screen.dart';
import 'package:flutter_client/features/profile/profile_header.dart' show kLevelInk;
import 'package:flutter_client/features/profile/app_prefs.dart';
import 'package:flutter_client/features/shop/cabin_room.dart' show CabinSign;
import 'package:flutter_client/features/profile/user_avatar.dart';

/// «Друзі» (ADR-021 §21.1) — ґанок хатинки (PO 2026-12-15): угорі картина з речами-кнопками
/// ([FriendsPorch]), нижче, на дошках ґанку, — мої друзі. Вхідні запити — у поштовій скриньці, надіслані —
/// листи на мотузці, пошук за @ніком — книга гостей, заблоковані — скриня. Що можна зробити з людиною
/// і як це назвати — каже сервер (`actions`).
class FriendsScreen extends ConsumerStatefulWidget {
  const FriendsScreen({super.key, this.clock});

  /// Годинник пори доби для ґанку (ліхтар, світлячки) — для тестів і вітрини.
  final DateTime Function()? clock;

  @override
  ConsumerState<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends ConsumerState<FriendsScreen> {
  @override
  void initState() {
    super.initState();
    // Сповіщення «запит у друзі» / «прийнято» — тихо, якщо Firebase у збірці немає.
    WidgetsBinding.instance.addPostFrameCallback((_) => _registerPush());
  }

  Future<void> _registerPush() async {
    if (kIsWeb || !PushService.available) return;
    // сповіщення вимкнули в налаштуваннях (PO 2026-12-19) — не реєструвати токен знову
    if (await pushTurnedOff(ref)) return;
    try {
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || !mounted) return;
      await ref.read(friendsRepositoryProvider).registerPush(token, Platform.isIOS ? 'ios' : 'android');
    } catch (_) {
      // без сповіщень друзі працюють так само
    }
  }

  final _porchKey = GlobalKey();

  /// Панель речі ґанку відкривається до столу (PO 2026-12-15): кухлі й книга гостей лишаються видно над нею.
  void _sheet(Widget child) {
    final screen = MediaQuery.sizeOf(context).height;
    var height = screen * 0.55;
    final box = _porchKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      height = screen - box.localToGlobal(Offset(0, box.size.width / kPorchAspect * kPorchTable)).dy;
    }
    height = height.clamp(screen * 0.4, screen * 0.85);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (c) {
        // з клавіатурою (книга гостей) — вище, щоб над нею лишалися заголовок, поле й рядок результатів
        final max = MediaQuery.sizeOf(c).height - MediaQuery.paddingOf(c).top;
        final h = math.min(max, math.max(height, MediaQuery.viewInsetsOf(c).bottom + 300));
        return SizedBox(height: h, child: CabinSheet(child: child));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final overview = ref.watch(friendsProvider);
    final data = overview.valueOrNull;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final error = overview.hasError && data == null
        ? (overview.error is ApiException ? (overview.error as ApiException).userMessage : 'Не вдалося завантажити друзів')
        : null;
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
        title: const CabinSign('Друзі'),
      ),
      body: LayoutBuilder(builder: (context, c) {
        // ґанок на всю ширину; нижче, до самого низу екрана (і під прозорою панеллю), — ті самі дошки підлоги
        final porch = c.maxWidth / kPorchAspect;
        // стріха під табличкою «Друзі»: крокви лягають на балку ґанку, накриваючи його верхню смужку
        final roof = math.max(c.maxWidth / kPorchRoofAspect, top);
        final under = roof - porch * kPorchRoofSeam;
        // сходинки — до низу екрана; на низькому екрані (альбомна) хоча б верхні сходинки, прогорнувши
        final floor = math.max(c.maxHeight - under - porch, c.maxWidth / kPorchStepsAspect * 0.45);
        return RefreshIndicator(
          edgeOffset: top,
          onRefresh: () => ref.refresh(friendsProvider.future),
          child: ListView(
            key: const ValueKey('friends-list'),
            padding: EdgeInsets.zero,
            children: [
              // passthrough: ґанок отримує ширину списку, як без стріхи
              Stack(fit: StackFit.passthrough, children: [
                Padding(
                  padding: EdgeInsets.only(top: under),
                  child: FriendsPorch(
                    key: _porchKey,
                    incoming: data?.incoming.length ?? 0,
                    outgoing: data?.outgoing.length ?? 0,
                    blocked: data?.blocked.length ?? 0,
                    friends: data?.friends.length,
                    clock: widget.clock,
                    cat: ref.watch(meProvider).valueOrNull?.isGuest == false,
                    onCatWake: (at) => wakeCatGift(ref, at),
                    // екрани з власним тлом — над панеллю, нічого не ховається під нею
                    onDoor: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const InviteScreen())),
                    onMugs: () => _sheet(const _FriendsSheet()),
                    onMailbox: () => _sheet(const _IncomingSheet()),
                    onLetters: () => _sheet(const _OutgoingSheet()),
                    onGuestbook: () => _sheet(const _SearchSheet()),
                    onMap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SharedPicksScreen())),
                    onChest: () => _sheet(const _BlockedSheet()),
                    onSignpost: () => showToast(context, 'Групові походи з друзями — скоро'),
                    floor: floor,
                    floorChild: error != null
                        ? _Note(error, key: const ValueKey('friends-error'), onDark: true)
                        : overview.isLoading && data == null
                            ? const Center(child: CircularProgressIndicator(color: kLevelInk))
                            : null,
                  ),
                ),
                Positioned(left: 0, right: 0, top: 0, child: PorchRoof(height: roof)),
              ]),
            ],
          ),
        );
      }),
    );
  }
}

/// Вміст панелі речі ґанку в пергаменті хатинки: заголовок, шапка (поле пошуку) і список, що гортається.
class _PorchSheet extends StatelessWidget {
  const _PorchSheet({super.key, required this.title, required this.children, this.header});

  final String title;
  final List<Widget> children;
  final Widget? header;

  @override
  Widget build(BuildContext context) => Padding(
        // клавіатура або навігаційна панель під панеллю — що вище; вміст не ховається під ними
        padding: EdgeInsets.only(bottom: math.max(MediaQuery.viewInsetsOf(context).bottom, MediaQuery.paddingOf(context).bottom)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: CabinSheetTitle(title)),
            if (header != null) Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: header),
            const CabinSheetDivider(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 20),
                children: children,
              ),
            ),
          ],
        ),
      );
}

/// Кухлі на лаві: мої друзі.
class _FriendsSheet extends ConsumerWidget {
  const _FriendsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(friendsProvider).valueOrNull;
    final friends = data?.friends ?? const <FriendCard>[];
    return _PorchSheet(
      key: const ValueKey('friends-mine'),
      title: friends.isEmpty ? 'Мої друзі' : 'Мої друзі · ${friends.length}',
      children: [
        if (friends.isEmpty)
          const _Note(
            'Поки нікого. Розгорніть книгу гостей і знайдіть друзів за @ніком — або відчиніть двері й запросіть.',
            key: ValueKey('friends-empty'),
          ),
        for (final c in friends) FriendTile(cabin: true, card: c, onChanged: (_) => ref.invalidate(friendsProvider)),
        if (data?.limitLabel != null) _Note(data!.limitLabel!, small: true),
      ],
    );
  }
}

/// Поштова скринька: вхідні запити в друзі.
class _IncomingSheet extends ConsumerWidget {
  const _IncomingSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final incoming = ref.watch(friendsProvider).valueOrNull?.incoming ?? const <FriendCard>[];
    return _PorchSheet(
      key: const ValueKey('friends-incoming'),
      title: incoming.isEmpty ? 'Поштова скринька' : 'Запити в друзі · ${incoming.length}',
      children: [
        if (incoming.isEmpty) const _Note('Скринька порожня — нових запитів немає.', key: ValueKey('friends-incoming-empty')),
        for (final c in incoming) FriendTile(cabin: true, card: c, onChanged: (_) => ref.invalidate(friendsProvider)),
      ],
    );
  }
}

/// Мотузка з листами: надіслані запити.
class _OutgoingSheet extends ConsumerWidget {
  const _OutgoingSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final outgoing = ref.watch(friendsProvider).valueOrNull?.outgoing ?? const <FriendCard>[];
    return _PorchSheet(
      key: const ValueKey('friends-outgoing'),
      title: outgoing.isEmpty ? 'Надіслані запити' : 'Надіслані запити · ${outgoing.length}',
      children: [
        if (outgoing.isEmpty)
          const _Note('Ви ще нікому не надіслали запит. Знайдіть друга в книзі гостей за @ніком.', key: ValueKey('friends-outgoing-empty')),
        for (final c in outgoing) FriendTile(cabin: true, card: c, onChanged: (_) => ref.invalidate(friendsProvider)),
      ],
    );
  }
}

/// Книга гостей: пошук за @ніком.
class _SearchSheet extends ConsumerStatefulWidget {
  const _SearchSheet();

  @override
  ConsumerState<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends ConsumerState<_SearchSheet> {
  final _query = TextEditingController();
  Timer? _debounce;
  String _searched = '';
  List<FriendCard>? _results;
  String? _hint;
  bool _searching = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onQuery(String v) {
    _debounce?.cancel();
    final q = v.trim();
    if (q.isEmpty) {
      setState(() {
        _results = null;
        _hint = null;
        _searched = '';
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(q));
  }

  Future<void> _search(String q) async {
    setState(() => _searching = true);
    try {
      final r = await ref.read(friendsRepositoryProvider).search(q);
      if (!mounted || _query.text.trim() != q) return;
      setState(() {
        _searched = q;
        _results = r.results;
        _hint = r.hint;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _hint = e.userMessage);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  /// Після дії — оновити список і результати пошуку (стан людини змінився).
  void _changed(FriendCard updated) {
    ref.invalidate(friendsProvider);
    final r = _results;
    if (r != null) setState(() => _results = [for (final c in r) c.id == updated.id ? updated : c]);
  }

  @override
  Widget build(BuildContext context) => _PorchSheet(
        key: const ValueKey('friends-search-sheet'),
        title: 'Книга гостей',
        header: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            key: const ValueKey('friends-search'),
            controller: _query,
            autofocus: true,
            onChanged: _onQuery,
            textInputAction: TextInputAction.search,
            onSubmitted: (v) => v.trim().isEmpty ? null : _search(v.trim()),
            decoration: InputDecoration(
              hintText: 'Знайти за @ніком',
              hintStyle: const TextStyle(color: kSheetInkMuted),
              prefixIcon: const Icon(Icons.search_rounded, color: kSheetInkMuted),
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Очистити пошук',
                      icon: const Icon(Icons.close_rounded, color: kSheetInkMuted),
                      onPressed: () {
                        _query.clear();
                        _onQuery('');
                      },
                    ),
              filled: true,
              fillColor: const Color(0xFFFFF8E8),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFC9A273))),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFF7A4622), width: 1.6)),
            ),
          ),
          if (_searching) const LinearProgressIndicator(minHeight: 2, color: kSheetHoney, backgroundColor: Color(0x33A07A50)),
        ]),
        children: [
          if (_results == null && _hint == null)
            const _Note('Впишіть @нік друга — він є в його профілі.'),
          if (_searched.isNotEmpty) _Header('Пошук: @${_searched.replaceFirst(RegExp('^@+'), '')}'),
          if (_hint != null) _Note(_hint!, key: const ValueKey('friends-search-hint')),
          for (final c in _results ?? const <FriendCard>[]) FriendTile(cabin: true, card: c, onChanged: _changed),
        ],
      );
}

/// Скриня із замком: заблоковані.
class _BlockedSheet extends ConsumerWidget {
  const _BlockedSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final blocked = ref.watch(friendsProvider).valueOrNull?.blocked ?? const <FriendCard>[];
    return _PorchSheet(
      key: const ValueKey('friends-blocked'),
      title: 'Скриня · заблоковані',
      children: [
        const _Note('Заблоковані не бачать вашого профілю й не можуть надіслати запит. Ви їх — теж.'),
        for (final c in blocked) FriendTile(cabin: true, card: c, onChanged: (_) => ref.invalidate(friendsProvider)),
      ],
    );
  }
}

/// Рядок користувача: аватар, @нік, ім'я · рівень, кнопки з сервера й меню «⋮».
class FriendTile extends ConsumerStatefulWidget {
  const FriendTile({super.key, required this.card, required this.onChanged, this.cabin = false});

  final FriendCard card;
  final ValueChanged<FriendCard> onChanged;

  /// У пергаменті хатинки (панелі ґанку): картка-бирка зі світлого паперу, коричневе чорнило й кнопки з дерева.
  final bool cabin;

  @override
  ConsumerState<FriendTile> createState() => _FriendTileState();
}

class _FriendTileState extends ConsumerState<FriendTile> {
  bool _busy = false;

  Future<void> _run(FriendActionButton a) async {
    setState(() => _busy = true);
    final updated = await runFriendAction(context, ref, widget.card, a);
    if (!mounted) return;
    setState(() => _busy = false);
    if (updated != null) widget.onChanged(updated);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.card;
    final subtitle = [if (c.name != null && c.name!.isNotEmpty) c.name!, if (c.levelLabel.isNotEmpty) c.levelLabel].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        key: ValueKey('friend-${c.id}'),
        color: widget.cabin ? const Color(0xFFFFF8E8) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(widget.cabin ? 8 : AppTheme.radiusCard),
          side: widget.cabin ? const BorderSide(color: Color(0xFFC9A273)) : BorderSide.none,
        ),
        elevation: widget.cabin ? 1.5 : 0,
        shadowColor: const Color(0x66000000),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: c.relation == 'blocked'
              ? null
              : () async {
                  final updated = await Navigator.of(context).push<FriendCard>(
                    MaterialPageRoute(builder: (_) => FriendProfileScreen(userId: c.id, initial: c)),
                  );
                  if (updated != null) widget.onChanged(updated);
                },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    UserAvatar(avatar: c.avatar, size: 48),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('@${c.handle}',
                              style: widget.cabin
                                  ? const TextStyle(fontFamily: AppTheme.serif, fontWeight: FontWeight.w800, color: kSheetInk, fontSize: 15)
                                  : const TextStyle(fontWeight: FontWeight.w800, color: AppTheme.darkGreen, fontSize: 15)),
                          if (subtitle.isNotEmpty)
                            Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: widget.cabin ? kSheetInkMuted : AppTheme.textMuted, fontSize: 13)),
                          if (c.relationLabel != null && c.relation != 'friends')
                            Text(c.relationLabel!, style: const TextStyle(color: AppTheme.accentOrange, fontSize: 12, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                    if (c.menu.isNotEmpty)
                      PopupMenuButton<FriendActionButton>(
                        key: ValueKey('friend-menu-${c.id}'),
                        icon: Icon(Icons.more_vert_rounded, color: widget.cabin ? kSheetInk : AppTheme.darkGreen),
                        onSelected: _run,
                        itemBuilder: (_) => [
                          for (final a in c.menu)
                            PopupMenuItem(
                              value: a,
                              child: Text(a.label, style: TextStyle(color: a.style == 'danger' ? AppTheme.errorRed : null)),
                            ),
                        ],
                      ),
                  ],
                ),
                if (c.buttons.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 60, top: 6, right: 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final a in c.buttons) FriendActionChip(button: a, busy: _busy, cabin: widget.cabin, onTap: () => _run(a)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FriendActionChip extends StatelessWidget {
  const FriendActionChip({super.key, required this.button, required this.busy, required this.onTap, this.onDark = false, this.cabin = false});

  final FriendActionButton button;
  final bool busy;
  final VoidCallback onTap;

  /// На темній шапці профілю: головна — бурштинова, інші — кремовий контур.
  final bool onDark;

  /// У пергаменті хатинки: головна — темне дерево з кремовим написом, інші — коричневий контур.
  final bool cabin;

  @override
  Widget build(BuildContext context) {
    final key = ValueKey('friend-action-${button.id}');
    final child = Text(button.label);
    // Без VisualDensity.compact: зона натискання — 48 px (вимога Android, UI-003).
    const pad = EdgeInsets.symmetric(horizontal: 16, vertical: 8);
    return button.style == 'primary'
        ? FilledButton(
            key: key,
            onPressed: busy ? null : onTap,
            style: FilledButton.styleFrom(
                backgroundColor: cabin ? const Color(0xFF7A4622) : onDark ? AppTheme.accentOrange : AppTheme.darkGreen,
                foregroundColor: cabin ? kLevelInk : Colors.white,
                padding: pad),
            child: child,
          )
        : OutlinedButton(
            key: key,
            onPressed: busy ? null : onTap,
            style: OutlinedButton.styleFrom(
              foregroundColor: cabin ? kSheetInk : onDark ? AppTheme.backgroundColor : AppTheme.darkGreen,
              side: cabin
                  ? const BorderSide(color: Color(0xFF9A6233))
                  : onDark
                      ? BorderSide(color: AppTheme.backgroundColor.withValues(alpha: 0.6))
                      : null,
              padding: pad,
            ),
            child: child,
          );
  }
}

/// Виконати дію (з питанням, якщо сервер його дав; скарга — з вибором причини).
/// Повертає новий стан картки або `null` (скасовано / помилка — показано підказку).
Future<FriendCard?> runFriendAction(BuildContext context, WidgetRef ref, FriendCard card, FriendActionButton a) async {
  String? reason;
  String? comment;
  var block = false;
  if (a.id == 'report') {
    final r = await showDialog<({String reason, String comment, bool block})>(
      context: context,
      builder: (_) => _ReportDialog(handle: card.handle),
    );
    if (r == null) return null;
    reason = r.reason;
    comment = r.comment;
    block = r.block;
  } else if (a.confirmLabel != null) {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const ValueKey('friend-confirm'),
        content: Text(a.confirmLabel!),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Скасувати')),
          FilledButton(
            key: const ValueKey('friend-confirm-yes'),
            style: FilledButton.styleFrom(backgroundColor: a.style == 'danger' ? AppTheme.errorRed : AppTheme.darkGreen),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(a.label),
          ),
        ],
      ),
    );
    if (yes != true) return null;
  }
  try {
    final res = await ref.read(friendsRepositoryProvider).act(a.id, card.id, reason: reason, comment: comment, block: block);
    if (context.mounted && res.done != null) showToast(context, res.done!);
    return res.user;
  } on ApiException catch (e) {
    if (context.mounted) showToast(context, e.userMessage, isError: true);
    return null;
  }
}

class _ReportDialog extends StatefulWidget {
  const _ReportDialog({required this.handle});

  final String handle;

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  String? _reason;
  bool _block = true;
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const ValueKey('report-dialog'),
      title: Text('Скарга на @${widget.handle}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RadioGroup<String>(
              groupValue: _reason,
              onChanged: (v) => setState(() => _reason = v),
              child: Column(
                children: [
                  for (final (code, label) in kReportReasons)
                    RadioListTile<String>(
                      key: ValueKey('report-$code'),
                      value: code,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(label),
                    ),
                ],
              ),
            ),
            TextField(
              controller: _comment,
              maxLength: 500,
              maxLines: 2,
              decoration: const InputDecoration(hintText: 'Коментар (необов\'язково)'),
            ),
            CheckboxListTile(
              key: const ValueKey('report-block'),
              value: _block,
              dense: true,
              contentPadding: EdgeInsets.zero,
              onChanged: (v) => setState(() => _block = v ?? false),
              title: const Text('Також заблокувати'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Скасувати')),
        FilledButton(
          key: const ValueKey('report-send'),
          onPressed: _reason == null ? null : () => Navigator.of(context).pop((reason: _reason!, comment: _comment.text, block: _block)),
          child: const Text('Надіслати'),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
        child: Semantics(
          header: true,
          child: Text(text, style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 15, fontWeight: FontWeight.w800, color: kSheetInk)),
        ),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text, {super.key, this.small = false, this.onDark = false});

  final String text;
  final bool small;

  /// На темних дошках ґанку — кремовий текст.
  final bool onDark;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Text(
          text,
          textAlign: onDark ? TextAlign.center : TextAlign.start,
          style: TextStyle(
            color: onDark ? kLevelInk : kSheetInkMuted,
            fontStyle: onDark ? FontStyle.normal : FontStyle.italic,
            fontSize: small ? 12 : 14,
            height: 1.35,
          ),
        ),
      );
}
