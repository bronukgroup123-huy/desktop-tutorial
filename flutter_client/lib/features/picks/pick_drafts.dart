import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/models/pick.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/picks/species_picker.dart' show SpeciesChoice;

/// Знахідка, яку ще не надіслано: фото, місце й час — на телефоні, доки сервер її не прийме
/// (ADR-002, офлайн-черга). [clientId] не змінюється, тож повторне надсилання не створює дубль.
class PickDraft {
  const PickDraft({
    required this.clientId,
    required this.photo,
    required this.point,
    required this.capturedAt,
    required this.visibility,
    this.species,
    this.description = '',
    this.locationMocked,
    this.replyToId,
  });

  final String clientId;
  final XFile photo;
  final LatLng point;
  final DateTime capturedAt;
  final PickVisibility visibility;

  /// `null` — вид ще не вибрано.
  final SpeciesChoice? species;
  final String description;
  final bool? locationMocked;

  /// Відповідь знахідкою на чужу точку.
  final String? replyToId;

  Map<String, dynamic> toJson() => {
        'client_id': clientId,
        'lat': point.latitude,
        'lng': point.longitude,
        'captured_at': capturedAt.toUtc().toIso8601String(),
        'visibility': visibility.wire,
        if (species?.species case final s?) 'species': {'id': s.id, 'name_label': s.nameLabel, 'latin_label': s.latinLabel},
        'unknown_label': ?species?.label,
        'description': description,
        'location_mocked': locationMocked,
        'reply_to': replyToId,
      };

  static PickDraft fromJson(Map<String, dynamic> j, XFile photo) => PickDraft(
        clientId: j['client_id'] as String,
        photo: photo,
        point: LatLng((j['lat'] as num).toDouble(), (j['lng'] as num).toDouble()),
        capturedAt: DateTime.parse(j['captured_at'] as String).toLocal(),
        visibility: PickVisibility.parse(j['visibility'] as String),
        species: j['species'] is Map
            ? SpeciesChoice.known(PickSpecies.fromJson((j['species'] as Map).cast<String, dynamic>()))
            : j['unknown_label'] is String
                ? SpeciesChoice.unknown(j['unknown_label'] as String)
                : null,
        description: j['description'] as String? ?? '',
        locationMocked: j['location_mocked'] as bool?,
        replyToId: j['reply_to'] as String?,
      );
}

/// Чернетки одного акаунта: `<client_id>.json` і фото, назване часом зйомки (перезняли — інший файл,
/// тож JSON завжди вказує на фото зі своїм місцем і часом).
class PickDraftStore {
  PickDraftStore(this.owner);

  final String? owner;

  /// Збільшується після кожної зміни — список на карті перечитує теку.
  final ValueNotifier<int> changes = ValueNotifier(0);

  /// Зміни йдуть по черзі: пізній запис не повертає вже надіслану чи видалену чернетку.
  Future<void> _tail = Future.value();
  final Set<String> _gone = {};
  bool _wiped = false;

  /// Основа назви теки (у тестах підміняється).
  static Future<Directory?> Function() directory = () async {
    try {
      return Directory('${(await getApplicationSupportDirectory()).path}/pick_drafts');
    } catch (_) {
      return null;
    }
  };

  Future<Directory?> _dir() async {
    final base = owner == null ? null : await directory();
    return base == null ? null : Directory('${base.path}.${owner!.toLowerCase()}');
  }

  Future<T> _enqueue<T>(Future<T> Function() job) {
    final done = _tail.then((_) => job());
    _tail = done.then((_) {}, onError: (_) {});
    return done;
  }

  static String _photoName(PickDraft d) => '${d.clientId}-${d.capturedAt.microsecondsSinceEpoch}.photo';

  static Future<void> _deleteFiles(Directory dir, String clientId, {Set<String> except = const {}}) async {
    if (!await dir.exists()) return;
    await for (final f in dir.list()) {
      final name = f.uri.pathSegments.last;
      if (f is File && name.startsWith(clientId) && !except.contains(name)) await f.delete();
    }
  }

  /// Зберегти або оновити. `false` — телефон не дав записати (немає місця): знахідка лише на екрані.
  Future<bool> put(PickDraft draft) => _enqueue(() async {
        if (_wiped || _gone.contains(draft.clientId)) return false;
        try {
          final dir = await _dir();
          if (dir == null) return false;
          await dir.create(recursive: true);
          final base = '${dir.path}/${draft.clientId}';
          final photo = File('${dir.path}/${_photoName(draft)}');
          if (!await photo.exists()) {
            final tmp = File('$base.tmp');
            await tmp.writeAsBytes(await draft.photo.readAsBytes(), flush: true);
            await tmp.rename(photo.path);
          }
          final tmp = File('$base.json.tmp');
          await tmp.writeAsString(jsonEncode({...draft.toJson(), 'photo': _photoName(draft)}), flush: true);
          await tmp.rename('$base.json');
          await _deleteFiles(dir, draft.clientId, except: {'${draft.clientId}.json', _photoName(draft)});
          changes.value++;
          return true;
        } catch (_) {
          return false;
        }
      });

  Future<void> remove(String clientId) => _enqueue(() async {
        _gone.add(clientId);
        try {
          final dir = await _dir();
          if (dir == null) return;
          await _deleteFiles(dir, clientId);
        } catch (_) {
          // лишиться чернетка: повторне надсилання безпечне
        }
        changes.value++;
      });

  static final _pickIdPattern = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

  File? _originalFile(Directory dir, String pickId) => _pickIdPattern.hasMatch(pickId)
      ? File('${dir.path}/original-${pickId.toLowerCase()}.photo')
      : null;

  /// On a successful private save, keep full resolution only in app-private,
  /// account-scoped storage. Do not remove the durable draft unless this succeeds.
  Future<bool> completePrivate(String clientId, String pickId, XFile photo) => _enqueue(() async {
        if (_wiped) return false;
        try {
          final dir = await _dir();
          if (dir == null) return false;
          final target = _originalFile(dir, pickId);
          if (target == null) return false;
          await dir.create(recursive: true);
          if (!await target.exists()) {
            // Prefer the durable draft already recorded before upload. Renaming
            // within the account directory avoids a second full-size copy.
            File? durable;
            try {
              final json = jsonDecode(await File('${dir.path}/$clientId.json').readAsString());
              final name = json is Map ? json['photo'] : null;
              if (name is String && name.startsWith('$clientId-') &&
                  RegExp(r'^\d+\.photo$').hasMatch(name.substring(clientId.length + 1))) {
                durable = File('${dir.path}/$name');
              }
            } catch (_) {}
            if (durable != null && await durable.exists()) {
              await durable.rename(target.path);
            } else {
              final tmp = File('${target.path}.tmp');
              await tmp.writeAsBytes(await photo.readAsBytes(), flush: true);
              await tmp.rename(target.path);
            }
          }
          _gone.add(clientId);
          await _deleteFiles(dir, clientId);
          changes.value++;
          return true;
        } catch (_) {
          return false;
        }
      });

  Future<XFile?> original(String pickId) => _enqueue(() async {
        if (_wiped) return null;
        try {
          final dir = await _dir();
          if (dir == null) return null;
          final file = _originalFile(dir, pickId);
          if (file != null && await file.exists()) return XFile(file.path);
        } catch (_) {}
        return null;
      });

  Future<void> deleteOriginal(String pickId) => _enqueue(() async {
        try {
          final dir = await _dir();
          if (dir == null) return;
          final file = _originalFile(dir, pickId);
          if (file != null && await file.exists()) await file.delete();
          if (file != null) {
            final tmp = File('${file.path}.tmp');
            if (await tmp.exists()) await tmp.delete();
          }
          changes.value++;
        } catch (_) {}
      });

  /// Точки, чиї оригінали лежать на цьому телефоні.
  Future<List<String>> originalIds() => _enqueue(() async {
        final out = <String>[];
        try {
          final dir = await _dir();
          if (_wiped || dir == null || !await dir.exists()) return out;
          await for (final f in dir.list()) {
            final id = RegExp(r'^original-(.+)\.photo$').firstMatch(f.uri.pathSegments.last)?.group(1);
            if (f is File && id != null && _pickIdPattern.hasMatch(id)) out.add(id);
          }
        } catch (_) {}
        return out;
      });

  /// Від найновішої.
  Future<List<PickDraft>> load() => _enqueue(() async {
        final out = <PickDraft>[];
        try {
          final dir = await _dir();
          if (dir == null || !await dir.exists()) return out;
          await for (final f in dir.list()) {
            if (f is! File || !f.path.endsWith('.json')) continue;
            try {
              final json = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
              final photo = File('${dir.path}/${json['photo']}');
              if (await photo.exists()) out.add(PickDraft.fromJson(json, XFile(photo.path)));
            } catch (_) {
              // пошкоджений запис не заважає решті
            }
          }
        } catch (_) {}
        return out..sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
      });

  /// Акаунт видалено.
  Future<void> wipe() => _enqueue(() async {
        _wiped = true;
        try {
          final dir = await _dir();
          if (dir != null && await dir.exists()) await dir.delete(recursive: true);
        } catch (_) {}
      });
}

final pickDraftStoreProvider = Provider<PickDraftStore>((ref) => PickDraftStore(ref.watch(accountOwnerProvider)));

/// Раз за запуск застосунку: прибрати оригінали точок, які видалено з іншого телефона. Лише за відповіддю сервера
/// цьому ж акаунту «точку видалено»; без зв'язку чи з помилкою файли лишаються до наступного запуску.
final originalsCleanupProvider = FutureProvider<void>((ref) async {
  final store = ref.watch(pickDraftStoreProvider);
  final ids = await store.originalIds();
  if (ids.isEmpty) return;
  final repository = ref.read(picksRepositoryProvider);
  final requireSession = repository.captureSessionGuard();
  try {
    for (var i = 0; i < ids.length; i += 100) {
      final asked = ids.sublist(i, math.min(i + 100, ids.length));
      final deleted = await repository.fetchDeleted(asked);
      requireSession();
      for (final id in asked.where(deleted.contains)) {
        await store.deleteOriginal(id);
      }
    }
  } catch (_) {
    // наступного запуску
  }
});

/// Ненадіслані знахідки цього акаунта.
final pickDraftsProvider = FutureProvider<List<PickDraft>>((ref) {
  final store = ref.watch(pickDraftStoreProvider);
  ref.listen(originalsCleanupProvider, (_, _) {});
  store.changes.addListener(ref.invalidateSelf);
  ref.onDispose(() => store.changes.removeListener(ref.invalidateSelf));
  return store.load();
});

/// Список ненадісланих знахідок; повертає ту, яку людина відкрила.
Future<PickDraft?> showPickDrafts(BuildContext context) => showModalBottomSheet<PickDraft>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppTheme.backgroundColor,
      builder: (_) => const _DraftsSheet(),
    );

class _DraftsSheet extends ConsumerWidget {
  const _DraftsSheet();

  static String _when(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.day)}.${two(t.month)}, ${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drafts = ref.watch(pickDraftsProvider).valueOrNull ?? const <PickDraft>[];
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text('Не надіслані знахідки', style: AppTheme.sectionTitle),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                drafts.isEmpty ? 'Усе надіслано.' : 'Вони лише на цьому телефоні. Відкрийте знахідку й збережіть, коли буде інтернет.',
                style: TextStyle(fontSize: 13, color: AppTheme.textMuted),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final d in drafts)
                    ListTile(
                      key: ValueKey('draft-${d.clientId}'),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.file(
                          File(d.photo.path),
                          width: 52,
                          height: 52,
                          cacheWidth: 156,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox(width: 52, height: 52, child: Icon(Icons.broken_image_outlined)),
                        ),
                      ),
                      title: Text(d.species?.title ?? 'Вид ще не вибрано'),
                      subtitle: Text(_when(d.capturedAt)),
                      trailing: IconButton(
                        tooltip: 'Видалити',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () async {
                          if (await confirmDeleteDraft(context)) await ref.read(pickDraftStoreProvider).remove(d.clientId);
                        },
                      ),
                      onTap: () => Navigator.of(context).pop(d),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> confirmDeleteDraft(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Видалити знахідку?'),
        content: const Text('Її ще не надіслано: фото, місце й час зникнуть.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Скасувати')),
          TextButton(
            key: const ValueKey('draft-delete-yes'),
            style: TextButton.styleFrom(foregroundColor: AppTheme.danger),
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Видалити'),
          ),
        ],
      ),
    ) ??
    false;
