import 'dart:io' show Platform;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import 'package:flutter_client/core/push.dart';

/// Стан дозволу в телефоні.
enum Access {
  /// Дозволено.
  granted,

  /// Ще не питали (або можна спитати знову).
  ask,

  /// Заборонено в налаштуваннях телефону — змінити можна лише там.
  blocked,

  /// Не дізнались (немає Firebase у збірці, тест, збій).
  unknown,
}

/// Дозволи телефону — сповіщення й місцезнаходження (PO 2026-12-19: спитати одразу після першого входу,
/// у «Налаштуваннях» — вимкнути або ввімкнути знову). Окремий клас — щоб у тестах підмінити телефон.
class DevicePermissions {
  const DevicePermissions();

  /// Сповіщення: що дозволено в телефоні.
  Future<Access> pushAccess() async {
    if (kIsWeb || !PushService.available) return Access.unknown;
    try {
      final s = await FirebaseMessaging.instance.getNotificationSettings();
      return switch (s.authorizationStatus) {
        AuthorizationStatus.authorized || AuthorizationStatus.provisional => Access.granted,
        AuthorizationStatus.denied || AuthorizationStatus.deniedPermanently => Access.blocked,
        AuthorizationStatus.notDetermined => Access.ask,
      };
    } catch (_) {
      return Access.unknown;
    }
  }

  /// Спитати дозвіл на сповіщення (системне вікно); повертає, що вийшло.
  Future<Access> requestPush() async {
    if (kIsWeb || !PushService.available) return Access.unknown;
    try {
      final s = await FirebaseMessaging.instance.requestPermission();
      return switch (s.authorizationStatus) {
        AuthorizationStatus.authorized || AuthorizationStatus.provisional => Access.granted,
        AuthorizationStatus.notDetermined => Access.ask,
        _ => Access.blocked,
      };
    } catch (_) {
      return Access.unknown;
    }
  }

  /// Токен пристрою для сповіщень (реєстраційний токен FCM).
  Future<String?> pushToken() async {
    if (kIsWeb || !PushService.available) return null;
    try {
      // ignore: deprecated_member_use
      return await FirebaseMessaging.instance.getToken();
    } catch (_) {
      return null;
    }
  }

  /// Firebase запущено — можна питати про дозвіл і токен.
  Future<void> pushReady() => PushService.ready;

  Stream<String> pushTokenChanges() => PushService.tokenChanges;

  Stream<PushNote> foregroundPushes() => PushService.foreground;

  Future<void> showPush(PushNote note) => PushService.show(note);

  /// Стерти токен пристрою: сервер більше не зможе надіслати сюди сповіщення, а перша ж невдала відправка
  /// прибирає цей пристрій із бази (`drop_push_device`). Новий токен — лише коли ввімкнуть знову.
  Future<void> deletePushToken() async {
    if (kIsWeb || !PushService.available) return;
    try {
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }

  /// Місцезнаходження: що дозволено в телефоні.
  Future<Access> locationAccess() async {
    try {
      return switch (await Geolocator.checkPermission()) {
        LocationPermission.always || LocationPermission.whileInUse => Access.granted,
        LocationPermission.denied => Access.ask,
        LocationPermission.deniedForever => Access.blocked,
        LocationPermission.unableToDetermine => Access.unknown,
      };
    } catch (_) {
      return Access.unknown;
    }
  }

  /// Спитати дозвіл на місцезнаходження (системне вікно).
  Future<Access> requestLocation() async {
    try {
      return switch (await Geolocator.requestPermission()) {
        LocationPermission.always || LocationPermission.whileInUse => Access.granted,
        LocationPermission.denied => Access.ask,
        LocationPermission.deniedForever => Access.blocked,
        LocationPermission.unableToDetermine => Access.unknown,
      };
    } catch (_) {
      return Access.unknown;
    }
  }

  /// Відкрити сторінку застосунку в налаштуваннях телефону (там дозволи вмикаються й вимикаються).
  Future<void> openAppSettings() async {
    try {
      await Geolocator.openAppSettings();
    } catch (_) {}
  }

  String get platform => Platform.isIOS ? 'ios' : 'android';
}

final devicePermissionsProvider = Provider<DevicePermissions>((ref) => const DevicePermissions());
