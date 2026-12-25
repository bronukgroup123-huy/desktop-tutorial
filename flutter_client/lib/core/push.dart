import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:flutter_client/data/api/api_client.dart';

/// Канал тривог Наглядача: звук і спливання поверх екрана. Ту саму назву шле сервер
/// (`ALARM_CHANNEL` у `_shared/v1/guardian-io.ts`), тому канал має існувати ще до першої тривоги.
const kAlarmChannel = AndroidNotificationChannel(
  'guardian_alarms',
  'Тривоги Наглядача',
  description: 'SOS друга або немає відповіді на «Все добре?»',
  importance: Importance.max,
);

/// Решта сповіщень, що прийшли, поки застосунок відкритий.
const kNewsChannel = AndroidNotificationChannel('news', 'Друзі й хвилі', importance: Importance.defaultImportance);

/// Сповіщення, що прийшло, поки застосунок відкритий (Android сам його тоді не показує).
typedef PushNote = ({String title, String body, String type, bool alarm});

/// Push-сповіщення «Почалась хвиля» (ADR-015 §15.8 п.19). Firebase вмикається, лише коли в
/// збірці є його налаштування (google-services.json із секрету CI); інакше [available] = false
/// і застосунок працює без сповіщень — картка «Сповіщати про хвилі» не показується.
class PushService {
  PushService._();

  static bool _available = false;
  static final _ready = Completer<void>();
  static StreamSubscription<String>? _waveTokens;

  /// Firebase уже запущено (або відомо, що його немає в збірці).
  static Future<void> get ready => _ready.future;

  /// Firebase налаштовано в цій збірці.
  static bool get available => _available;

  @visibleForTesting
  static set availableForTest(bool v) => _available = v;

  /// Ініціалізувати Firebase (без налаштувань — тихо вимкнено).
  static Future<void> init() async {
    try {
      if (kIsWeb) return;
      await Firebase.initializeApp();
      _available = true;
      final android = FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(kAlarmChannel);
      await android?.createNotificationChannel(kNewsChannel);
    } catch (_) {
      // Без Firebase — без сповіщень; без каналу Android візьме типовий.
    } finally {
      if (!_ready.isCompleted) _ready.complete();
    }
  }

  /// Новий токен пристрою (Firebase інколи міняє його сам).
  static Stream<String> get tokenChanges =>
      // ignore: deprecated_member_use
      _available ? FirebaseMessaging.instance.onTokenRefresh : const Stream.empty();

  /// Сповіщення, поки застосунок відкритий.
  static Stream<PushNote> get foreground => !_available
      ? const Stream.empty()
      : FirebaseMessaging.onMessage.where((m) => m.notification != null).map((m) => (
            title: m.notification!.title ?? 'Грибний Радар',
            body: m.notification!.body ?? '',
            type: '${m.data['type'] ?? ''}',
            alarm: m.notification!.android?.channelId == kAlarmChannel.id,
          ));

  static int _noteId = 1000;

  /// Показати його так само, як показав би телефон із закритим застосунком.
  static Future<void> show(PushNote note) async {
    try {
      final n = FlutterLocalNotificationsPlugin();
      await n.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
      final c = note.alarm ? kAlarmChannel : kNewsChannel;
      await n.show(
        id: _noteId++, // окреме для кожного: друга тривога не затирає першу
        title: note.title,
        body: note.body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            c.id,
            c.name,
            channelDescription: c.description,
            importance: c.importance,
            priority: note.alarm ? Priority.max : Priority.defaultPriority,
            category: note.alarm ? AndroidNotificationCategory.alarm : null,
          ),
        ),
      );
    } catch (_) {}
  }

  /// Вийшли з акаунта: не реєструвати новий токен для хвиль від імені попереднього.
  static Future<void> forget() async {
    await _waveTokens?.cancel();
    _waveTokens = null;
  }

  /// Дозвіл на сповіщення + токен пристрою на сервер. Відповідь сервера: чи доступні
  /// сповіщення (Pro або «Слідопит») і пояснення, якщо ні. `null` — дозволу немає / збій.
  static Future<({bool allowed, String? lockedLabel})?> enable(ApiClient api, {bool waveAlerts = true}) async {
    if (!_available) return null;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return null;
      // Реєстраційний токен FCM (не FID): серверна відправка (firebase-admin send({token}))
      // працює саме з ним.
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null) return null;
      final res = await _register(api, token, waveAlerts);
      // Токен може змінитися — перереєструвати.
      await _waveTokens?.cancel();
      _waveTokens = tokenChanges.listen((t) => unawaited(_register(api, t, waveAlerts).then((_) {}, onError: (_) {})));
      return res;
    } catch (_) {
      return null;
    }
  }

  static Future<({bool allowed, String? lockedLabel})> _register(ApiClient api, String token, bool waveAlerts) async {
    final data = await api.put('/v1-analysis/push', body: {
      'token': token,
      'platform': Platform.isIOS ? 'ios' : 'android',
      'wave_alerts': waveAlerts,
    }) as Map<String, dynamic>;
    return (allowed: data['allowed'] == true, lockedLabel: data['locked_label'] as String?);
  }
}
