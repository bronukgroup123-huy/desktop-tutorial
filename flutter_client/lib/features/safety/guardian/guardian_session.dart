import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/models/guardian.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/safety/hike/hike_controller.dart';
import 'package:flutter_client/features/safety/hike/hike_device.dart';

/// Похід із Наглядачем на телефоні (ADR-022 §22.2): id походу на сервері, скільки точок треку
/// вже відправлено, останній стан із сервера («Все добре?»), незавершене «Я вдома» без зв'язку.
class GuardianSessionState {
  const GuardianSessionState({
    this.hikeId,
    this.sent = 0,
    this.view,
    this.pendingFinish,
    this.pendingHomeNav = false,
    this.restoredSosRevision = 0,
    this.offlineSince,
    this.pendingStart,
    this.abandoned = const [],
    this.startError,
  });

  final String? hikeId;

  /// Скільки точок локального треку вже на сервері.
  final int sent;
  final OwnerHike? view;
  final int restoredSosRevision;
  int get sosRevision => view?.sosRevision ?? restoredSosRevision;

  /// «Я вдома» натиснуто без зв'язку — повторимо, щойно буде інтернет (Наглядач має знати).
  final String? pendingFinish;

  /// Для відкладеного «Я вдома»: чи поверталися за допомогою «Додому» (трофей «Своїм слідом»).
  final bool pendingHomeNav;

  /// Відколи сервер не отримує нашого місця (немає мережі, помилка). `null` — зв'язок є.
  final DateTime? offlineSince;

  /// Старт, на який сервер ще не відповів: могла загубитися лише відповідь, тож повторюємо той самий
  /// запит (`client_id`), доки Наглядача не підключено.
  final Map<String, dynamic>? pendingStart;

  /// `client_id` стартів, від яких відмовились без відповіді: якщо похід на сервері таки є, його треба закрити,
  /// інакше Наглядач отримає хибну тривогу.
  final List<String> abandoned;

  /// Сервер відмовив уже під час походу — Наглядача не буде, і людина має це бачити.
  final String? startError;

  bool get active => hikeId != null;

  /// Чи це похід, який цей телефон сам іще підключає або закриває.
  bool knows(OwnerHike h) =>
      h.clientId != null && (h.clientId == pendingStart?['client_id'] || abandoned.contains(h.clientId));

  bool get _unfinished => active || pendingFinish != null || pendingStart != null || abandoned.isNotEmpty;

  GuardianSessionState _with({
    int? sent,
    DateTime? offlineSince,
    bool finishSent = false,
    Map<String, dynamic>? pendingStart,
    bool noStart = false,
    List<String>? abandoned,
    String? startError,
  }) =>
      GuardianSessionState(
        hikeId: hikeId,
        sent: sent ?? this.sent,
        view: view,
        pendingFinish: finishSent ? null : pendingFinish,
        pendingHomeNav: !finishSent && pendingHomeNav,
        restoredSosRevision: restoredSosRevision,
        offlineSince: offlineSince ?? this.offlineSince,
        pendingStart: noStart ? null : pendingStart ?? this.pendingStart,
        abandoned: abandoned ?? this.abandoned,
        startError: startError ?? this.startError,
      );

  Map<String, dynamic> toJson() => {
        'hike_id': hikeId,
        'sent': sent,
        'pending_finish': pendingFinish,
        'pending_home_nav': pendingHomeNav,
        'sos_revision': sosRevision,
        'pending_start': pendingStart,
        'abandoned': abandoned,
        'start_error': startError,
      };

  factory GuardianSessionState.fromJson(Map<String, dynamic> j) => GuardianSessionState(
        hikeId: j['hike_id'] as String?,
        restoredSosRevision: (j['sos_revision'] as num?)?.toInt() ?? 0,
        sent: (j['sent'] as num?)?.toInt() ?? 0,
        pendingFinish: j['pending_finish'] as String?,
        pendingHomeNav: j['pending_home_nav'] == true,
        pendingStart: (j['pending_start'] as Map?)?.cast<String, dynamic>(),
        abandoned: [...?(j['abandoned'] as List?)?.cast<String>()],
        startError: j['start_error'] as String?,
      );
}

enum SosResult { accepted, unconfirmed, rejected, changed }

/// Синхронізація походу з Наглядачем: трек — раз на хвилину (і одразу після старту), разом із
/// батареєю; відповідь сервера каже, чи настав час «Все добре?». Без мережі точки чекають на
/// телефоні й ідуть пізніше (§22.5 п.5).
class GuardianSessionController extends Notifier<GuardianSessionState> {
  static const storeKey = AccountStore.guardian;
  static Duration syncEvery = const Duration(minutes: 1);
  Timer? _timer;
  Future<void>? _running;
  bool _finishing = false;
  late Future<void> restored;

  /// Старт ще чекає на рішення людини (аркуш відкрито) — фонова синхронізація його не чіпає.
  bool _deciding = false;
  late AccountStore _store;

  // Відповідь попереднього запиту не повинна відновити скасований SOS.
  int _epoch = 0;

  /// Трек перезаписано з цього індексу, поки запит був у дорозі.
  int? _rewind;

  /// Номер останнього надісланого пакета місця.
  int _seq = 0;

  @override
  GuardianSessionState build() {
    // Інший акаунт — відповіді на запити попереднього більше не стосуються цього стану.
    _store = ref.watch(accountStoreProvider);
    _epoch++;
    _rewind = null;
    _deciding = false;
    ref.onDispose(() => _timer?.cancel());
    // Після підміни GPS трек перезаписано з певного місця — ці точки сервер ще не бачив.
    ref.listen(hikeProvider, (before, now) {
      if (before == null || now.resyncs <= before.resyncs) return;
      _rewind = min(_rewind ?? now.resyncAt, now.resyncAt);
      if (state.active && state.sent > now.resyncAt) state = state._with(sent: now.resyncAt);
    });
    restored = Future.microtask(_restore);
    return const GuardianSessionState();
  }

  Future<void> _restore() async {
    final store = _store;
    try {
      final e = await store.read(storeKey);
      if (!identical(store, _store) || e?.data is! Map || state._unfinished) return;
      state = GuardianSessionState.fromJson((e!.data as Map).cast<String, dynamic>());
      if (state._unfinished) _schedule();
    } catch (_) {}
  }

  /// `false` — телефон не зберіг стан (немає місця, помилка диска).
  Future<bool> _save() async {
    try {
      await _store.write(storeKey, state.toJson());
      return true;
    } catch (_) {
      return false;
    }
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer.periodic(syncEvery, (_) => sync());
  }

  /// Сервер точно відмовив; решта (немає мережі, тайм-аут, 5xx) — невідомо, чи похід створено.
  static bool _refused(ApiException e) => const {400, 403, 404, 409, 422}.contains(e.statusCode);

  /// Почати похід з Наглядачем після дозволу на GPS, перед локальним стартом.
  /// [checklistDone] — перед стартом пройдено чек-лист (трофей «Готовий до лісу»).
  ///
  /// Виняток без точної відмови сервера лишає [GuardianSessionState.pendingStart]: далі — або [keepStarting]
  /// (похід почато, підключимо пізніше), або [abandonStart].
  Future<OwnerHike> start({required DateTime expectedReturn, required List<String> guardianIds, bool checklistDone = false}) async {
    final store = _store;
    final hike = ref.read(hikeProvider);
    final request = <String, dynamic>{
      'client_id': '${clock.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 30)}',
      'route': [for (final p in hike.route) {'lat': p.lat, 'lng': p.lng, 'label': p.label}],
      'expected_return': expectedReturn.toUtc().toIso8601String(),
      'guardian_ids': guardianIds,
      'checklist_done': checklistDone,
    };
    final epoch = ++_epoch;
    _deciding = true;
    // Спершу — на диск: застосунок можуть закрити, поки запит у дорозі.
    state = GuardianSessionState(
      pendingFinish: state.pendingFinish,
      pendingHomeNav: state.pendingHomeNav,
      abandoned: [...state.abandoned, ?state.pendingStart?['client_id'] as String?],
      pendingStart: request,
    );
    final saved = await _save();
    // Поки писали на диск, увійшов інший акаунт: від його імені цього походу починати не можна.
    if (!identical(store, _store) || epoch != _epoch) throw const ApiException(code: ApiException.sessionChanged);
    if (!saved) {
      // Без запису після перезапуску ніхто не закрив би похід на сервері — хибна тривога Наглядачу.
      _deciding = false;
      state = state._with(noStart: true);
      throw const ApiException(
          code: 'storage_failed', serverMessage: 'Телефон не зберіг дані походу. Звільніть місце й спробуйте ще раз.');
    }
    try {
      final view = await _connect(request);
      if (!identical(store, _store) || epoch != _epoch) throw const ApiException(code: ApiException.sessionChangedAfterDispatch);
      await _connected(view);
      unawaited(sync());
      return view;
    } on ApiException catch (e) {
      if (identical(store, _store) && epoch == _epoch && _refused(e)) {
        _deciding = false;
        state = state._with(noStart: true);
        await _save();
        if (state._unfinished) _schedule();
      }
      rethrow;
    } catch (_) {
      throw const ApiException(code: ApiException.invalidResponse);
    }
  }

  /// Закрити те, що лишилося від попередніх походів, і створити цей (або отримати вже створений).
  Future<OwnerHike> _connect(Map<String, dynamic> request) async {
    final epoch = _epoch;
    await _settle(epoch);
    if (epoch != _epoch) throw const ApiException(code: ApiException.sessionChangedAfterDispatch);
    return ref.read(guardianRepositoryProvider).start(
          route: [
            for (final p in (request['route'] as List).cast<Map>())
              (lat: (p['lat'] as num).toDouble(), lng: (p['lng'] as num).toDouble(), label: p['label'] as String),
          ],
          expectedReturn: DateTime.parse(request['expected_return'] as String),
          guardianIds: (request['guardian_ids'] as List).cast<String>(),
          clientId: request['client_id'] as String,
          checklistDone: request['checklist_done'] == true,
        );
  }

  Future<void> _connected(OwnerHike view) async {
    _epoch++;
    _deciding = false;
    state = GuardianSessionState(hikeId: view.id, view: view);
    await _save();
    _schedule();
  }

  /// Відкладене «Я вдома» й походи, від яких відмовились без відповіді сервера.
  Future<void> _settle(int epoch) async {
    final repo = ref.read(guardianRepositoryProvider);
    final pending = state.pendingFinish;
    if (pending != null) {
      try {
        await repo.hikeAction('finish', pending, usedHomeNav: state.pendingHomeNav);
      } on ApiException catch (e) {
        if (e.code != 'hike_closed' && e.code != 'hike_not_found') rethrow;
      }
      if (epoch != _epoch) return;
      state = state._with(finishSent: true);
      await _save();
      ref.invalidate(guardianProvider);
    }
    // Самого старту може ще не бути на сервері (запит у дорозі), тому скасовуємо за його `client_id`.
    for (final id in state.abandoned) {
      await repo.cancelStart(id);
      if (epoch != _epoch) return;
      state = state._with(abandoned: [for (final x in state.abandoned) if (x != id) x]);
      await _save();
      if (epoch != _epoch) return;
      ref.invalidate(guardianProvider);
    }
  }

  /// Похід почато на телефоні, відповіді сервера немає: пробуємо щохвилини.
  void keepStarting() {
    _deciding = false;
    if (state.pendingStart != null) _schedule();
  }

  /// Людина передумала, а похід на сервері міг з'явитися: закриємо, щойно буде зв'язок.
  Future<void> abandonStart() async {
    final id = state.pendingStart?['client_id'] as String?;
    if (id == null) return;
    _epoch++;
    _deciding = false;
    state = state._with(noStart: true, abandoned: [...state.abandoned, id]);
    await _save();
    _schedule();
    unawaited(sync());
  }

  /// Відправити нові точки треку (до 500 за раз) і батарею; оновити стан.
  Future<void> sync() {
    if (_finishing) return Future.value();
    return _running ??= _sync().whenComplete(() => _running = null);
  }

  Future<void> _sync() async {
    var epoch = _epoch;
    try {
      // Похід на телефоні вже не триває (або застосунок закрили, не дочекавшись старту) — підключати нічого.
      final waiting = state.pendingStart;
      if (waiting != null) {
        if (_deciding) return;
        await ref.read(hikeProvider.notifier).restored;
        if (epoch != _epoch) return;
        if (!ref.read(hikeProvider).active) {
          state = state._with(noStart: true, abandoned: [...state.abandoned, waiting['client_id'] as String]);
          await _save();
        } else {
          final OwnerHike view;
          try {
            view = await _connect(waiting);
          } on ApiException catch (e) {
            if (epoch == _epoch && _refused(e)) {
              state = state._with(noStart: true, startError: e.userMessage);
              await _save();
            }
            return;
          }
          if (epoch != _epoch) return;
          await _connected(view);
          epoch = _epoch;
        }
      }
      if (!state.active) {
        await _settle(epoch);
        if (epoch != _epoch) return;
        if (!state._unfinished) _timer?.cancel();
        return;
      }
      final id = state.hikeId;
      if (id == null) return;
      int? battery;
      try {
        battery = await ref.read(hikeDeviceProvider).battery();
      } catch (_) {}
      // Поки питали батарею, увійшов інший акаунт або похід закрито — точки вже не його.
      if (epoch != _epoch || state.hikeId != id) return;
      // Точки, їхній вік і місце — один знімок, без очікувань усередині: інакше вік нової точки дістався б старій.
      final track = ref.read(hikeProvider).track;
      final from = state.sent.clamp(0, track.length);
      final batch = track.sublist(from, min(track.length, from + 500));
      _rewind = null;
      // Час — щоб після перезапуску номер був більший за попередні; якщо годинник перевели назад, номер підкаже сервер.
      _seq = max(max(_seq, state.view?.trackSeq ?? 0) + 1, clock.now().millisecondsSinceEpoch);
      final hike = ref.read(hikeProvider.notifier);
      final age = batch.isEmpty || from + batch.length < track.length ? null : hike.newestAge;
      final view = await ref.read(guardianRepositoryProvider).track(id, batch, seq: _seq, battery: battery, newestAge: age, here: hike.currentFix);
      if (epoch != _epoch || state.hikeId != id || view.id != id || view.sosRevision < state.sosRevision) return;
      final sent = from + batch.length;
      state = GuardianSessionState(hikeId: id, sent: min(sent, _rewind ?? sent), view: view);
      await _save();
    } on ApiException catch (e) {
      if (epoch != _epoch) return;
      // Похід уже закрито на сервері (автозакриття / інший телефон) — перестаємо слати.
      if (e.code == 'hike_closed' || e.code == 'hike_not_found') {
        state = const GuardianSessionState();
        await _save();
        _timer?.cancel();
      } else {
        _markOffline();
      }
    } catch (_) {
      if (epoch == _epoch) _markOffline();
    }
  }

  /// Не вдалося — точки чекають на телефоні до наступного разу, а людина бачить, що Наглядач
  /// уже не отримує її місця.
  void _markOffline() {
    if (state.active && state.offlineSince == null) state = state._with(offlineSince: clock.now());
  }

  /// «Так, все добре» / «Продовжити на годину» / «Скасувати SOS».
  Future<String?> act(String action) async {
    final id = state.hikeId;
    if (id == null || _finishing) return null;
    final epoch = ++_epoch;
    final cancel = action == 'sos_cancel';
    final r = await ref.read(guardianRepositoryProvider).hikeAction(action, id, sosRevision: cancel ? state.sosRevision : null);
    if (state.hikeId != id || epoch != _epoch) return null;
    final view = r.hike;
    if (view == null || view.id != id || view.sosRevision < state.sosRevision || (cancel && view.sos)) {
      throw const ApiException(code: ApiException.invalidResponse);
    }
    _epoch++;
    state = GuardianSessionState(hikeId: id, sent: state.sent, view: view);
    await _save();
    return r.done;
  }

  /// Лише явне натискання. Не додаємо SOS до черги фонової синхронізації.
  Future<SosResult> sos() async {
    final id = state.hikeId;
    if (id == null || _finishing) return SosResult.changed;
    final revision = state.sosRevision;
    final epoch = ++_epoch;
    try {
      final r = await ref.read(guardianRepositoryProvider).hikeAction('sos', id, sosRevision: revision);
      if (epoch != _epoch || state.hikeId != id || state.sosRevision != revision) return SosResult.changed;
      final view = r.hike;
      if (view == null || view.id != id || !view.sos || view.sosRevision != revision) return SosResult.unconfirmed;
      _epoch++;
      state = GuardianSessionState(hikeId: id, sent: state.sent, view: view);
      await _save();
      return SosResult.accepted;
    } on ApiException catch (e) {
      if (e.code == 'sos_changed' || e.code == 'hike_closed' || e.code == 'hike_not_found') {
        unawaited(sync());
        return SosResult.changed;
      }
      if (e.code == ApiException.sessionChanged || e.code == ApiException.sessionChangedAfterDispatch) return SosResult.changed;
      final status = e.statusCode;
      if (status != null && status >= 400 && status < 500 && status != 408) return SosResult.rejected;
      return SosResult.unconfirmed;
    } catch (_) {
      // Втрата відповіді (зокрема тайм-аут) не означає, що сервер відхилив SOS.
      return SosResult.unconfirmed;
    }
  }

  /// «Я вдома»: Наглядач більше не бачить ні місця, ні треку (трек видаляється на сервері).
  /// Без мережі — повторимо пізніше.
  /// [usedHomeNav] — повернулися за допомогою «Додому» (трофей «Своїм слідом»).
  Future<void> finish({bool usedHomeNav = false}) async {
    // Старт ще без відповіді: якщо похід на сервері таки з'явився, закриємо і його.
    if (state.pendingStart != null) return abandonStart();
    final id = state.hikeId;
    if (id == null || _finishing) {
      if (state.startError != null) {
        state = GuardianSessionState(pendingFinish: state.pendingFinish, pendingHomeNav: state.pendingHomeNav, abandoned: state.abandoned);
        await _save();
      }
      return;
    }
    _finishing = true;
    _epoch++;
    try {
      await ref.read(guardianRepositoryProvider).hikeAction('finish', id, usedHomeNav: usedHomeNav);
      if (state.hikeId != id) return;
      state = const GuardianSessionState();
      _timer?.cancel();
    } on ApiException catch (e) {
      if (state.hikeId != id) return;
      if (e.code == 'hike_closed' || e.code == 'hike_not_found') {
        state = const GuardianSessionState();
        _timer?.cancel();
      } else {
        state = GuardianSessionState(pendingFinish: id, pendingHomeNav: usedHomeNav);
        _schedule();
      }
    } catch (_) {
      if (state.hikeId != id) return;
      state = GuardianSessionState(pendingFinish: id, pendingHomeNav: usedHomeNav);
      _schedule();
    } finally {
      _finishing = false;
      ref.invalidate(guardianProvider);
    }
    await _save();
  }

  /// «Я вдома» для походу, про який цей телефон не знає (застосунок перевстановлено, інший телефон):
  /// SOS сам не закривається, а поки похід відкритий, новий із Наглядачем не почати.
  Future<void> finishForgotten(String id) async {
    try {
      await ref.read(guardianRepositoryProvider).hikeAction('finish', id);
    } on ApiException catch (e) {
      if (e.code != 'hike_closed' && e.code != 'hike_not_found') rethrow;
    } finally {
      ref.invalidate(guardianProvider);
    }
  }
}

final guardianSessionProvider = NotifierProvider<GuardianSessionController, GuardianSessionState>(GuardianSessionController.new);
