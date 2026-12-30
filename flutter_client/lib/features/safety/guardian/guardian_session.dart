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

  bool get active => hikeId != null;

  GuardianSessionState _with({int? sent, DateTime? offlineSince}) => GuardianSessionState(
        hikeId: hikeId,
        sent: sent ?? this.sent,
        view: view,
        pendingFinish: pendingFinish,
        pendingHomeNav: pendingHomeNav,
        restoredSosRevision: restoredSosRevision,
        offlineSince: offlineSince ?? this.offlineSince,
      );

  Map<String, dynamic> toJson() => {
        'hike_id': hikeId,
        'sent': sent,
        'pending_finish': pendingFinish,
        'pending_home_nav': pendingHomeNav,
        'sos_revision': sosRevision,
      };

  factory GuardianSessionState.fromJson(Map<String, dynamic> j) => GuardianSessionState(
        hikeId: j['hike_id'] as String?,
        restoredSosRevision: (j['sos_revision'] as num?)?.toInt() ?? 0,
        sent: (j['sent'] as num?)?.toInt() ?? 0,
        pendingFinish: j['pending_finish'] as String?,
        pendingHomeNav: j['pending_home_nav'] == true,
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
  bool _syncing = false;
  bool _finishing = false;
  late Future<void> restored;
  late AccountStore _store;

  // Відповідь попереднього запиту не повинна відновити скасований SOS.
  int _epoch = 0;

  /// Трек перезаписано з цього індексу, поки запит був у дорозі.
  int? _rewind;

  @override
  GuardianSessionState build() {
    // Інший акаунт — відповіді на запити попереднього більше не стосуються цього стану.
    _store = ref.watch(accountStoreProvider);
    _epoch++;
    _rewind = null;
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
      if (!identical(store, _store) || e?.data is! Map || state.active) return;
      state = GuardianSessionState.fromJson((e!.data as Map).cast<String, dynamic>());
      if (state.active || state.pendingFinish != null) _schedule();
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      await _store.write(storeKey, state.toJson());
    } catch (_) {}
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer.periodic(syncEvery, (_) => sync());
  }

  /// Почати похід з Наглядачем після дозволу на GPS, перед локальним стартом.
  /// [checklistDone] — перед стартом пройдено чек-лист (трофей «Готовий до лісу»).
  Future<OwnerHike> start({required DateTime expectedReturn, required List<String> guardianIds, bool checklistDone = false}) async {
    final store = _store;
    final hike = ref.read(hikeProvider);
    final clientId = '${hike.startedAt?.millisecondsSinceEpoch ?? clock.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 30)}';
    final view = await ref.read(guardianRepositoryProvider).start(
          route: [for (final p in hike.route) (lat: p.lat, lng: p.lng, label: p.label)],
          expectedReturn: expectedReturn,
          guardianIds: guardianIds,
          clientId: clientId,
          checklistDone: checklistDone,
        );
    if (!identical(store, _store)) throw const ApiException(code: ApiException.sessionChangedAfterDispatch);
    _epoch++;
    state = GuardianSessionState(hikeId: view.id, view: view);
    await _save();
    _schedule();
    unawaited(sync());
    return view;
  }

  /// Відправити нові точки треку (до 500 за раз) і батарею; оновити стан.
  Future<void> sync() async {
    if (_syncing || _finishing) return;
    final epoch = _epoch;
    _syncing = true;
    try {
      final pending = state.pendingFinish;
      if (pending != null) {
        await ref.read(guardianRepositoryProvider).hikeAction('finish', pending, usedHomeNav: state.pendingHomeNav);
        if (epoch != _epoch) return;
        state = const GuardianSessionState();
        ref.invalidate(guardianProvider);
        await _save();
        _timer?.cancel();
        return;
      }
      final id = state.hikeId;
      if (id == null) return;
      final track = ref.read(hikeProvider).track;
      final from = state.sent.clamp(0, track.length);
      final batch = track.sublist(from, min(track.length, from + 500));
      _rewind = null;
      int? battery;
      try {
        battery = await ref.read(hikeDeviceProvider).battery();
      } catch (_) {}
      final view = await ref.read(guardianRepositoryProvider).track(id, batch, battery: battery);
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
    } finally {
      _syncing = false;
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
    final id = state.hikeId;
    if (id == null || _finishing) return;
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
