import 'dart:ui' show Color;

import 'package:latlong2/latlong.dart';

import 'forest_zone.dart' show parseHexColor;
import 'json.dart';

/// Видимість тук-тука (ADR-018): лише приватна або публічна.
enum PickVisibility {
  private('private'),
  public('public');

  const PickVisibility(this.wire);
  final String wire;

  static PickVisibility parse(String value) =>
      value == 'public' ? PickVisibility.public : PickVisibility.private;
}

/// Точка на карті (`GET /v1-picks/map`). Підпис і колір — із сервера.
///
/// Для чужих точок [point] — зсунуте місце (300–500 м), для власних — точне
/// ([isExact]). Точні координати чужих точок сервер не віддає ніколи.
class MapPick {
  const MapPick({
    required this.id,
    required this.point,
    required this.isExact,
    required this.isMine,
    required this.visibility,
    required this.speciesId,
    required this.nameLabel,
    required this.statusLabel,
    required this.markerColor,
    this.sharedFromLabel,
    this.markerItem,
  });

  factory MapPick.fromJson(Map<String, dynamic> json) => MapPick(
        id: req<String>(json, 'id'),
        point: LatLng(toDouble(json['lat'], 'lat'), toDouble(json['lng'], 'lng')),
        isExact: req<bool>(json, 'is_exact'),
        isMine: req<bool>(json, 'is_mine'),
        visibility: PickVisibility.parse(req<String>(json, 'visibility')),
        speciesId: opt<String>(json, 'species_id'),
        nameLabel: req<String>(json, 'name_label'),
        statusLabel: req<String>(json, 'status_label'),
        markerColor: parseHexColor(req<String>(json, 'marker_color')),
        sharedFromLabel: opt<String>(json, 'shared_from_label'),
        markerItem: opt<String>(json, 'marker_item'),
      );

  final String id;
  final LatLng point;
  final bool isExact;
  final bool isMine;
  final PickVisibility visibility;
  final String? speciesId;
  final String nameLabel;
  final String statusLabel;
  final Color markerColor;

  /// «Від @Олена» — приватна точка друга, якою він поділився з вами (B9.4); місце тоді точне.
  final String? sharedFromLabel;

  /// Значок автора з крамниці (B9.6) — лише на приватній точці, своїй або поширеній мені; інакше null.
  /// Невідомий застосунку id — стандартний гриб ([pickMarkerAsset] поверне null).
  final String? markerItem;

  bool get isShared => sharedFromLabel != null;
}

/// Відповідь `GET /v1-picks/map`.
class PicksMap {
  const PicksMap({required this.points, required this.truncated});

  factory PicksMap.fromJson(Map<String, dynamic> json) => PicksMap(
        points: (opt<List<dynamic>>(json, 'points') ?? const [])
            .map((p) => MapPick.fromJson(p as Map<String, dynamic>))
            .toList(growable: false),
        truncated: opt<bool>(json, 'truncated') ?? false,
      );

  static const empty = PicksMap(points: [], truncated: false);

  final List<MapPick> points;

  /// Точок більше, ніж вмістила відповідь — показано найновіші.
  final bool truncated;
}

/// Картка точки (`GET /v1-picks/{id}`): фото, назва, опис, дата, статус.
class PickCard {
  const PickCard({
    required this.pick,
    required this.description,
    required this.dateLabel,
    required this.photoUrl,
    required this.disclaimerLabel,
    required this.actions,
    this.confirmedLabel,
    this.confirmedByMe = false,
    this.twinWarningLabel,
    this.sharedWith = const [],
    this.sharedWithLabel,
    this.photoHiddenLabel,
    this.photoReportedLabel,
    this.photoReportReasons = const [],
    this.speciesCheckLabel,
    this.photoCheckNeeded = false,
    this.photoThumbnailOnly = false,
  });

  factory PickCard.fromJson(Map<String, dynamic> json) => PickCard(
        pick: MapPick.fromJson(json),
        description: opt<String>(json, 'description'),
        dateLabel: opt<String>(json, 'date_label'),
        photoUrl: opt<String>(json, 'photo_url'),
        disclaimerLabel: opt<String>(json, 'disclaimer_label'),
        actions: stringList(json, 'actions'),
        confirmedLabel: opt<String>(json, 'confirmed_label'),
        confirmedByMe: json['confirmed_by_me'] == true,
        twinWarningLabel: opt<String>(json, 'twin_warning_label'),
        sharedWith: [
          for (final e in (opt<List<dynamic>>(json, 'shared_with') ?? const []).cast<Map<String, dynamic>>())
            PickShareRecipient.fromJson(e),
        ],
        sharedWithLabel: opt<String>(json, 'shared_with_label'),
        photoHiddenLabel: opt<String>(json, 'photo_hidden_label'),
        photoReportedLabel: opt<String>(json, 'photo_reported_label'),
        photoReportReasons: [
          for (final e in (opt<List<dynamic>>(json, 'photo_report_reasons') ?? const []).cast<Map<String, dynamic>>())
            (id: req<String>(e, 'id'), label: req<String>(e, 'label')),
        ],
        speciesCheckLabel: opt<String>(json, 'species_check_label'),
        photoCheckNeeded: json['photo_check_needed'] == true,
        photoThumbnailOnly: json['photo_thumbnail_only'] == true,
      );

  /// Фото приховано після скарг (автор своє фото бачить).
  final String? photoHiddenLabel;

  /// «Вашу скаргу на фото враховано».
  final String? photoReportedLabel;

  /// Причини скарги на фото — зі списку сервера; порожньо — скаржитися не можна.
  final List<({String id, String label})> photoReportReasons;

  /// «Вид не підтверджено» — ШІ не впевнений, що на фото саме цей гриб.
  final String? speciesCheckLabel;

  /// Перед публікацією фото має перевірити ШІ на телефоні.
  final bool photoCheckNeeded;

  /// Сервер зберігає лише мініатюру; оригінал може бути на телефоні автора.
  final bool photoThumbnailOnly;

  /// З ким ви поділилися своєю приватною точкою (B9.4) — лише у власній картці.
  final List<PickShareRecipient> sharedWith;

  /// «Бачать 2 друзі».
  final String? sharedWithLabel;

  /// «Підтвердили 2 грибники, останнє — 20 листопада» (B3.8); без підтверджень — `null`.
  final String? confirmedLabel;

  /// Ви вже підтвердили цю точку своєю знахідкою.
  final bool confirmedByMe;

  /// Попередження про отруйного двійника — лишається й на підтвердженій точці.
  final String? twinWarningLabel;

  final MapPick pick;
  final String? description;
  final String? dateLabel;

  /// Тимчасове посилання на фото (діє кілька хвилин).
  final String? photoUrl;

  /// «Фото користувача — не порада їсти гриб» — для публічних точок.
  final String? disclaimerLabel;

  /// Дозволені дії — клієнт показує лише їх.
  final List<String> actions;
}

/// Друг, з яким поділилися точкою (B9.4).
class PickShareRecipient {
  const PickShareRecipient({required this.userId, this.handle});

  factory PickShareRecipient.fromJson(Map<String, dynamic> json) =>
      PickShareRecipient(userId: req<String>(json, 'user_id'), handle: opt<String>(json, 'handle'));

  final String userId;
  final String? handle;

  String get label => handle == null || handle!.isEmpty ? 'Друг' : '@$handle';
}

/// Точка, якою з вами поділився друг (`GET /v1-picks/shared`). Місце — точне.
class SharedPick {
  const SharedPick({
    required this.id,
    required this.point,
    required this.nameLabel,
    required this.sharedFromLabel,
    this.speciesId,
    this.dateLabel,
  });

  factory SharedPick.fromJson(Map<String, dynamic> json) => SharedPick(
        id: req<String>(json, 'id'),
        point: LatLng(toDouble(json['lat'], 'lat'), toDouble(json['lng'], 'lng')),
        speciesId: opt<String>(json, 'species_id'),
        nameLabel: req<String>(json, 'name_label'),
        sharedFromLabel: req<String>(json, 'shared_from_label'),
        dateLabel: opt<String>(json, 'date_label'),
      );

  final String id;
  final LatLng point;
  final String? speciesId;
  final String nameLabel;
  final String sharedFromLabel;
  final String? dateLabel;
}

/// Вид із довідника для вибору назви тук-тука.
class PickSpecies {
  const PickSpecies({required this.id, required this.nameLabel, required this.latinLabel});

  factory PickSpecies.fromJson(Map<String, dynamic> json) => PickSpecies(
        id: req<String>(json, 'id'),
        nameLabel: req<String>(json, 'name_label'),
        latinLabel: opt<String>(json, 'latin_label'),
      );

  final String id;
  final String nameLabel;
  final String? latinLabel;

  /// Пошук за українською або латинською назвою (без урахування регістру).
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return nameLabel.toLowerCase().contains(q) || (latinLabel?.toLowerCase().contains(q) ?? false);
  }
}

/// Відповідь `GET /v1-picks/species`.
class SpeciesList {
  const SpeciesList({required this.species, required this.unknownLabel});

  factory SpeciesList.fromJson(Map<String, dynamic> json) => SpeciesList(
        species: (opt<List<dynamic>>(json, 'species') ?? const [])
            .map((s) => PickSpecies.fromJson(s as Map<String, dynamic>))
            .toList(growable: false),
        unknownLabel: req<String>(json, 'unknown_label'),
      );

  final List<PickSpecies> species;

  /// «Не знаю, що це» — така точка може бути лише приватною.
  final String unknownLabel;
}

/// Фото для завантаження: читається потоком з диска, без копії в пам'яті.
class PickPhoto {
  const PickPhoto({required this.openRead, required this.sizeBytes, required this.contentType});

  final Stream<List<int>> Function() openRead;
  final int sizeBytes;

  /// `image/jpeg`, `image/png` або `image/webp`.
  final String contentType;

  /// Тип за розширенням файлу; невідоме розширення вважаємо JPEG (камера знімає в JPEG).
  static String contentTypeForPath(String path) {
    final p = path.toLowerCase();
    if (p.endsWith('.png')) return 'image/png';
    if (p.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }
}

/// Дані нового тук-тука (`POST /v1-picks`).
class NewPick {
  const NewPick({
    required this.clientId,
    required this.point,
    required this.capturedAt,
    required this.visibility,
    required this.speciesId,
    this.description,
    this.aiCheck,
    this.replyTo,
    this.locationMocked,
    this.retainLocalPhoto = false,
    this.forestContour,
  });

  /// Контур лісу навколо публічної точки (ADR-019 §19.6); `null` — лісу тут немає або він невідомий.
  final List<List<List<double>>>? forestContour;

  /// Відповідь знахідкою на чужу публічну точку (B3.8b) — її id.
  final String? replyTo;

  /// Телефон повідомив, що місце підмінене програмою (Android mock location); `null` — невідомо.
  final bool? locationMocked;

  /// Оригінал вже надійно збережений на цьому телефоні.
  final bool retainLocalPhoto;

  /// Перевірка фото на телефоні (ADR-018, ai_check): чи є на фото гриб і до трьох видів рівнями, без
  /// відсотків. Підтверджує вид для видових трофеїв (ADR-021 §21.10). Немає моделі — `null`.
  final Map<String, dynamic>? aiCheck;

  /// UUID від клієнта: повтор із тим самим id повертає ту саму точку.
  final String clientId;
  final LatLng point;
  final DateTime capturedAt;
  final PickVisibility visibility;

  /// `null` — «Не знаю, що це» (лише для приватної точки).
  final String? speciesId;
  final String? description;
}

/// Відповідь `POST /v1-picks`.
class CreatedPick {
  const CreatedPick({
    required this.id,
    required this.visibility,
    required this.statusLabel,
    required this.markerColor,
    this.confirmationLabel,
    this.confirmationCounted = false,
    this.noticeLabel,
    this.savedCapturedAt,
    this.photoMatches,
    this.photoCompared = false,
  });

  factory CreatedPick.fromJson(Map<String, dynamic> json) {
    final c = json['confirmation'];
    return CreatedPick(
      id: req<String>(json, 'id'),
      visibility: PickVisibility.parse(req<String>(json, 'visibility')),
      statusLabel: req<String>(json, 'status_label'),
      markerColor: parseHexColor(req<String>(json, 'marker_color')),
      confirmationLabel: c is Map<String, dynamic> ? c['label'] as String? : null,
      confirmationCounted: c is Map<String, dynamic> && c['counted'] == true,
      noticeLabel: opt<String>(json, 'notice_label'),
      savedCapturedAt: DateTime.tryParse(opt<String>(json, 'captured_at') ?? ''),
      photoMatches: opt<bool>(json, 'photo_matches'),
      photoCompared: json.containsKey('photo_matches'),
    );
  }

  /// Точку створено раніше (відповідь тоді не дійшла): час зйомки фото, яке в неї на сервері.
  final DateTime? savedCapturedAt;

  /// Сервер порівняв самі файли; `null` — не зміг.
  final bool? photoMatches;

  /// Сервер уміє порівнювати файли. Тоді «не зміг» — це «не знаю», а не «те саме фото».
  final bool photoCompared;

  /// На сервері інший знімок, ніж надіслано зараз, або цього не можна виключити: зайва чернетка краща за втрачене фото.
  /// Сервер файлів не порівнює (попередня версія) — за часом зйомки (там — до мілісекунд).
  bool hasOtherPhoto(DateTime sent) {
    if (photoCompared) return photoMatches != true;
    final saved = savedCapturedAt;
    return saved != null && saved.difference(sent).abs() >= const Duration(seconds: 1);
  }

  /// Відповідь знахідкою: що сталося з підтвердженням — словами з сервера (B3.8).
  final String? confirmationLabel;
  final bool confirmationCounted;

  /// Чому публічну точку збережено приватною (фото не перевірено).
  final String? noticeLabel;

  final String id;
  final PickVisibility visibility;
  final String statusLabel;
  final Color markerColor;
}
