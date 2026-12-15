import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/features/friends/invite_screen.dart';
import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/push.dart';
import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/friends.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/friends/friend_profile_screen.dart';
import 'package:flutter_client/features/friends/friends_porch.dart';
import 'package:flutter_client/features/navigation/nav_bar_style.dart' show seeThroughRoute;
import 'package:flutter_client/features/picks/shared_picks_screen.dart';
import 'package:flutter_client/features/profile/profile_header.dart' show kLevelInk;
import 'package:flutter_client/features/shop/cabin_room.dart' show CabinSign;
import 'package:flutter_client/features/profile/user_avatar.dart';
import 'package:flutter_client/core/ui.dart';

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
    try {
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || !mounted) return;
      await ref.read(friendsRepositoryProvider).registerPush(token, Platform.isIOS ? 'ios' : 'android');
    } catch (_) {
      // без сповіщень друзі працюють так само
    }
  }

  void _changed(FriendCard _) => ref.invalidate(friendsProvider);

  void _sheet(Widget child) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: kPorchPaper,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (_) => child,
      );

  @override
  Widget build(BuildContext context) {
    final overview = ref.watch(friendsProvider);
    final data = overview.valueOrNull;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Scaffold(
      backgroundColor: kPorchFloor,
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
      body: DecoratedBox(
        // балки над картиною → дошки ґанку під нею
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [kPorchBeam, kPorchBeam, kPorchFloor, Color(0xFF3E200D)],
            stops: [0, 0.3, 0.55, 1],
          ),
        ),
        child: RefreshIndicator(
          edgeOffset: top,
          onRefresh: () => ref.refresh(friendsProvider.future),
          child: ListView(
            key: const ValueKey('friends-list'),
            padding: EdgeInsets.only(top: top, bottom: 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              FriendsPorch(
                incoming: data?.incoming.length ?? 0,
                outgoing: data?.outgoing.length ?? 0,
                blocked: data?.blocked.length ?? 0,
                clock: widget.clock,
                onDoor: () => Navigator.of(context).push(seeThroughRoute(const InviteScreen())),
                onMailbox: () => _sheet(const _IncomingSheet()),
                onLetters: () => _sheet(const _OutgoingSheet()),
                onGuestbook: () => _sheet(const _SearchSheet()),
                onMap: () => Navigator.of(context).push(seeThroughRoute(const SharedPicksScreen())),
                onChest: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _BlockedScreen())),
                onSignpost: () => showToast(context, 'Групові походи з друзями — скоро'),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (overview.isLoading && data == null)
                      const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator(color: kLevelInk))),
                    if (overview.hasError && data == null)
                      _Note(
                        overview.error is ApiException ? (overview.error as ApiException).userMessage : 'Не вдалося завантажити друзів',
                        key: const ValueKey('friends-error'),
                        onDark: true,
                      ),
                    if (data != null) ...[
                      if (data.incoming.isNotEmpty)
                        _PorchNote(
                          key: const ValueKey('friends-incoming-note'),
                          icon: Icons.mark_email_unread_rounded,
                          text: 'У скриньці ${data.incoming.length == 1 ? 'лист' : 'листи'}: запити в друзі · ${data.incoming.length}',
                          onTap: () => _sheet(const _IncomingSheet()),
                        ),
                      Center(child: CabinSign(data.friends.isEmpty ? 'Мої друзі' : 'Мої друзі · ${data.friends.length}')),
                      const SizedBox(height: 10),
                      if (data.friends.isEmpty)
                        const _Note(
                          'Поки нікого. Розгорніть книгу гостей і знайдіть друзів за @ніком — або відчиніть двері й запросіть.',
                          key: ValueKey('friends-empty'),
                          onDark: true,
                        ),
                      for (final c in data.friends) FriendTile(card: c, onChanged: _changed, color: kPorchPaper),
                      if (data.limitLabel != null) _Note(data.limitLabel!, small: true, onDark: true),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Папір панелей ґанку (запити, пошук) і карток друзів.
const kPorchPaper = Color(0xFFF6EBD3);

/// Панель знизу з речі ґанку: заголовок і вміст, що гортається.
class _PorchSheet extends StatelessWidget {
  const _PorchSheet({super.key, required this.title, required this.children, this.header});

  final String title;
  final List<Widget> children;
  final Widget? header;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                child: Semantics(
                  header: true,
                  child: Text(title, style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF3E2512))),
                ),
              ),
              if (header != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: header),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  children: children,
                ),
              ),
            ],
          ),
        ),
      );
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
        for (final c in incoming) FriendTile(card: c, onChanged: (_) => ref.invalidate(friendsProvider)),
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
        for (final c in outgoing) FriendTile(card: c, onChanged: (_) => ref.invalidate(friendsProvider)),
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
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Очистити пошук',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _query.clear();
                        _onQuery('');
                      },
                    ),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
          if (_searching) const LinearProgressIndicator(minHeight: 2),
        ]),
        children: [
          if (_results == null && _hint == null)
            const _Note('Впишіть @нік друга — він є в його профілі.'),
          if (_searched.isNotEmpty) _Header('Пошук: @${_searched.replaceFirst(RegExp('^@+'), '')}'),
          if (_hint != null) _Note(_hint!, key: const ValueKey('friends-search-hint')),
          for (final c in _results ?? const <FriendCard>[]) FriendTile(card: c, onChanged: _changed),
        ],
      );
}

/// Кремова записка на дошках: «У скриньці листи…» — дотик відкриває скриньку.
class _PorchNote extends StatelessWidget {
  const _PorchNote({super.key, required this.icon, required this.text, required this.onTap});

  final IconData icon;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Material(
          color: kPorchPaper,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(children: [
                  Icon(icon, color: AppTheme.accentOrange),
                  const SizedBox(width: 10),
                  Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF3E2512)))),
                  const Icon(Icons.chevron_right_rounded, color: Color(0xFF6A4524)),
                ]),
              ),
            ),
          ),
        ),
      );
}

class _BlockedScreen extends ConsumerWidget {
  const _BlockedScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final blocked = ref.watch(friendsProvider).valueOrNull?.blocked ?? const [];
    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      appBar: AppBar(
        title: Text('Заблоковані', style: AppTheme.appBarTitle),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          const _Note('Заблоковані не бачать вашого профілю й не можуть надіслати запит. Ви їх — теж.'),
          for (final c in blocked) FriendTile(card: c, onChanged: (_) => ref.invalidate(friendsProvider)),
        ],
      ),
    );
  }
}

/// Рядок користувача: аватар, @нік, ім'я · рівень, кнопки з сервера й меню «⋮».
class FriendTile extends ConsumerStatefulWidget {
  const FriendTile({super.key, required this.card, required this.onChanged, this.color = Colors.white});

  final FriendCard card;
  final ValueChanged<FriendCard> onChanged;

  /// Тло картки (на дошках ґанку — кремовий папір).
  final Color color;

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
        color: widget.color,
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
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
                          Text('@${c.handle}', style: const TextStyle(fontWeight: FontWeight.w800, color: AppTheme.darkGreen, fontSize: 15)),
                          if (subtitle.isNotEmpty)
                            Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
                          if (c.relationLabel != null && c.relation != 'friends')
                            Text(c.relationLabel!, style: const TextStyle(color: AppTheme.accentOrange, fontSize: 12, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                    if (c.menu.isNotEmpty)
                      PopupMenuButton<FriendActionButton>(
                        key: ValueKey('friend-menu-${c.id}'),
                        icon: const Icon(Icons.more_vert_rounded, color: AppTheme.darkGreen),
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
                        for (final a in c.buttons) FriendActionChip(button: a, busy: _busy, onTap: () => _run(a)),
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
  const FriendActionChip({super.key, required this.button, required this.busy, required this.onTap, this.onDark = false});

  final FriendActionButton button;
  final bool busy;
  final VoidCallback onTap;

  /// На темній шапці профілю: головна — бурштинова, інші — кремовий контур.
  final bool onDark;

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
                backgroundColor: onDark ? AppTheme.accentOrange : AppTheme.darkGreen, foregroundColor: Colors.white, padding: pad),
            child: child,
          )
        : OutlinedButton(
            key: key,
            onPressed: busy ? null : onTap,
            style: OutlinedButton.styleFrom(
              foregroundColor: onDark ? AppTheme.backgroundColor : AppTheme.darkGreen,
              side: onDark ? BorderSide(color: AppTheme.backgroundColor.withValues(alpha: 0.6)) : null,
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
  Widget build(BuildContext context) => SectionTitle(text, padding: const EdgeInsets.fromLTRB(4, 18, 4, 8));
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
          style: TextStyle(color: onDark ? kLevelInk : AppTheme.textMuted, fontSize: small ? 12 : 14, height: 1.35),
        ),
      );
}
