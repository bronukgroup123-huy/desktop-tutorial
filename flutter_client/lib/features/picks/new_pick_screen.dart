import 'dart:async';
import 'dart:io';

import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/image_decode.dart';
import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/core/uuid.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/me.dart' show PickPermissions;
import 'package:flutter_client/data/models/pick.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/picks/photo_validation.dart';
import 'package:flutter_client/features/picks/pick_drafts.dart';
import 'package:flutter_client/features/picks/pick_forest.dart';
import 'package:flutter_client/features/picks/species_picker.dart';
import 'package:flutter_client/features/picks/pick_photo_check.dart';
import 'package:flutter_client/features/recognize/ai_model.dart' show aiModelProvider;

/// Знімок із камери застосунку. Галереї немає, кадр — один (ADR-018 §18.3).
/// Фото стискається на телефоні, щоб уміститися в 5 МБ.
Future<XFile?> takePickPhoto() => ImagePicker().pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.rear,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );

/// Місце для тук-тука: координати й чи телефон повідомив про підміну місця програмою (Android mock location).
typedef PickFix = ({LatLng point, bool mocked});

/// Не вдалося визначити місце — [message] показати людині.
class PickLocationException implements Exception {
  const PickLocationException(this.message);
  final String message;
}

/// Місце телефона для нового тук-тука (з дозволом на геолокацію і обмеженням часу).
Future<PickFix> currentPickFix() async {
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
  if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
    throw const PickLocationException('Дозвольте доступ до геолокації в налаштуваннях');
  }
  try {
    // Обмеження часу: у приміщенні GPS може шукати супутники дуже довго.
    final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(timeLimit: Duration(seconds: 20)));
    return (point: LatLng(pos.latitude, pos.longitude), mocked: pos.isMocked);
  } catch (_) {
    throw const PickLocationException('Не вдалося визначити місцезнаходження');
  }
}

/// Камера й GPS для «Перезняти» (тести підміняють).
final pickPhotoTakerProvider = Provider<Future<XFile?> Function()>((ref) => takePickPhoto);
final pickFixProvider = Provider<Future<PickFix> Function()>((ref) => currentPickFix);

/// Чужа публічна точка, на яку відповідаємо своєю знахідкою (B3.8b, ADR-019 §19.5).
typedef ReplyTarget = ({String pickId, PickSpecies species});

/// «Я теж знайшов тут»: місце → камера → форма відповіді. `true` — знахідку збережено.
/// Провайдер — щоб тести не відкривали камеру й GPS.
final replyFindStarterProvider = Provider<Future<bool> Function(BuildContext context, ReplyTarget target)>(
  (ref) => (context, target) async {
    final PickFix fix;
    try {
      fix = await currentPickFix();
    } on PickLocationException catch (e) {
      if (context.mounted) showToast(context, e.message, isError: true);
      return false;
    }
    final photo = await takePickPhoto();
    if (photo == null || !context.mounted) return false;
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => NewPickScreen(photo: photo, point: fix.point, locationMocked: fix.mocked, capturedAt: clock.now(), replyTo: target),
    ));
    return saved == true;
  },
);

/// Новий тук-тук: фото → вид зі списку → опис → видимість → збереження.
///
/// Місце й час зафіксовано в момент зйомки ([point], [capturedAt]). Знахідку одразу записано на телефон
/// ([PickDraftStore]) і прибрано звідти, коли сервер її прийняв. Усі правила
/// (область, ліміти, хто може публікувати) перевіряє сервер — тут лише показуємо
/// його відповідь. Повертає `true`, якщо точку створено.
class NewPickScreen extends ConsumerStatefulWidget {
  const NewPickScreen({
    super.key,
    required this.photo,
    required this.point,
    required this.capturedAt,
    this.initialVisibility = PickVisibility.private,
    this.locationMocked,
    this.replyTo,
  }) : draft = null;

  /// Продовжити ненадіслану знахідку.
  NewPickScreen.draft(PickDraft this.draft, {super.key})
      : photo = draft.photo,
        point = draft.point,
        capturedAt = draft.capturedAt,
        initialVisibility = draft.visibility,
        locationMocked = draft.locationMocked,
        replyTo = draft.replyToId != null && draft.species?.species != null
            ? (pickId: draft.replyToId!, species: draft.species!.species!)
            : null;

  final PickDraft? draft;
  final XFile photo;
  final LatLng point;
  final DateTime capturedAt;
  final PickVisibility initialVisibility;

  /// Телефон сказав, що місце підмінене програмою; `null` — невідомо (сервер таку відповідь не зарахує).
  final bool? locationMocked;

  /// Відповідь знахідкою на чужу точку: вид — як у неї, точка — лише публічна.
  final ReplyTarget? replyTo;

  @override
  ConsumerState<NewPickScreen> createState() => _NewPickScreenState();
}

class _NewPickScreenState extends ConsumerState<NewPickScreen> {
  /// Один id на весь тук-тук: повторне «Зберегти» після збою не створить дубль.
  late final String _clientId = widget.draft?.clientId ?? uuidV4();
  late final TextEditingController _description = TextEditingController(text: widget.draft?.description);

  /// Чернетки того акаунта, який зробив знімок.
  late final PickDraftStore _drafts = ref.read(pickDraftStoreProvider);

  late XFile _photo = widget.photo;
  late DateTime _capturedAt = widget.capturedAt;
  late LatLng _point = widget.point;
  late bool? _locationMocked = widget.locationMocked;
  late PickVisibility _visibility = widget.replyTo != null ? PickVisibility.public : widget.initialVisibility;
  late SpeciesChoice? _species = widget.replyTo == null ? widget.draft?.species : SpeciesChoice.known(widget.replyTo!.species);
  bool _saving = false;
  bool _locating = false;
  bool _checking = false;

  /// Помилка фото (розмір, формат, пошкоджений файл) — зберегти не можна, доки не перезняти.
  String? _photoError;

  @override
  void initState() {
    super.initState();
    _checkPhoto(widget.photo);
    // Фото перевірить модель на телефоні; її файл звіряємо зараз, а не коли людина вже натиснула «Зберегти».
    Future(() => mounted ? ref.read(aiModelProvider.notifier).warmUp() : null);
    if (widget.draft == null) _keepDraft();
  }

  Future<bool> _keepDraft() => _drafts.put(_draft(_clientId, replyToId: widget.replyTo?.pickId));

  PickDraft _draft(String clientId, {String? replyToId}) => PickDraft(
        clientId: clientId,
        photo: _photo,
        point: _point,
        capturedAt: _capturedAt,
        visibility: _visibility,
        species: _species,
        description: _description.text,
        locationMocked: _locationMocked,
        replyToId: replyToId,
      );

  /// «Назад» із форми: лишити знахідку на телефоні чи видалити.
  Future<void> _onBack() async {
    final keep = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const ValueKey('draft-leave'),
        title: const Text('Зберегти знахідку на телефоні?'),
        content: const Text('Фото, місце й час не загубляться: надішлете пізніше з карти — «Не надіслано».'),
        actions: [
          TextButton(
            key: const ValueKey('draft-discard'),
            style: TextButton.styleFrom(foregroundColor: AppTheme.danger),
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('Видалити'),
          ),
          FilledButton(key: const ValueKey('draft-keep'), onPressed: () => Navigator.of(c).pop(true), child: const Text('Зберегти')),
        ],
      ),
    );
    if (keep == null || !mounted) return;
    if (keep) {
      if (!await _keepDraft()) {
        if (mounted) showToast(context, 'Не вдалося зберегти на телефоні — перевірте вільне місце', isError: true);
        return;
      }
    } else {
      await _drafts.remove(_clientId);
    }
    if (mounted) Navigator.of(context).pop(false);
  }

  /// Публічні сервер зараз не дозволяє — точка лише приватна, хоч би що було вибрано раніше.
  PickVisibility _effectiveVisibility(PickPermissions? picks) => widget.replyTo != null
      ? PickVisibility.public // відповідь знахідкою — лише публічна; дозволи перевірить сервер
      : picks != null && !picks.publicAllowed && _visibility == PickVisibility.public
          ? PickVisibility.private
          : _visibility;

  Future<void> _checkPhoto(XFile photo) async {
    final check = await validatePickPhoto(photo);
    if (mounted && identical(photo, _photo)) setState(() => _photoError = check.error);
  }

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<void> _retake() async {
    final photo = await ref.read(pickPhotoTakerProvider)();
    if (photo == null || !mounted) return;
    // Нове фото — нове місце: людина могла відійти. Без місця лишаємо попередній знімок.
    setState(() => _locating = true);
    final capturedAt = clock.now();
    final PickFix fix;
    try {
      fix = await ref.read(pickFixProvider)();
    } on PickLocationException catch (e) {
      if (mounted) showToast(context, '${e.message}. Лишили попереднє фото.', isError: true);
      return;
    } finally {
      if (mounted) setState(() => _locating = false);
    }
    if (!mounted) return;
    setState(() {
      _photo = photo;
      _capturedAt = capturedAt;
      _point = fix.point;
      _locationMocked = fix.mocked;
      _photoError = null;
    });
    await Future.wait([_checkPhoto(photo), _keepDraft()]);
  }

  Future<void> _pickSpecies() async {
    final choice = await showSpeciesPicker(context);
    if (choice == null || !mounted) return;
    setState(() => _species = choice);
    await _keepDraft();
  }

  Future<void> _save() async {
    final species = _species;
    if (species == null) {
      showToast(context, 'Оберіть вид зі списку або «Не знаю, що це»', isError: true);
      return;
    }
    setState(() => _saving = true);
    final kept = _keepDraft();
    try {
      final repository = ref.read(picksRepositoryProvider);
      final requireSession = repository.captureSessionGuard();
      // Фото обов'язкове: перевіряємо ще раз безпосередньо перед відправкою
      // (файл міг зникнути з кешу камери), тип — за вмістом, а не розширенням.
      final check = await validatePickPhoto(_photo);
      if (!mounted) return;
      requireSession();
      if (!check.isOk) {
        if (mounted) setState(() => _photoError = check.error);
        if (mounted) showToast(context, check.error!, isError: true);
        return;
      }
      // ШІ на телефоні: чи є на фото гриб. Без перевірки або «не гриб» точка публічною не стане (ADR-018 §18.4).
      var visibility = _effectiveVisibility(ref.read(meProvider).valueOrNull?.picks);
      final speciesId = species.species?.id;
      setState(() => _checking = true);
      final photoCheck = speciesId == null ? null : await ref.read(pickPhotoCheckerProvider)(_photo.readAsBytes, speciesId);
      if (!mounted) return;
      setState(() => _checking = false);
      requireSession();
      String? notice;
      if (visibility == PickVisibility.public && speciesId != null) {
        if (photoCheck == null) {
          if (widget.replyTo != null) {
            showToast(context, 'Щоб підтвердити точку, фото має перевірити ШІ. Завантажте його у «Розпізнати» — знахідка чекатиме в «Не надіслано».', isError: true);
            return;
          }
          visibility = PickVisibility.private;
          notice = 'Фото не перевірено ШІ, тому точка приватна. Завантажте ШІ у «Розпізнати» й опублікуйте її з картки точки.';
        } else if (photoCheck.notMushroom) {
          final choice = await _askNotMushroom();
          if (choice == null || !mounted) return;
          requireSession();
          visibility = choice;
        }
      }
      if (photoCheck != null && photoCheck.notMushroom) {
        notice = 'Точку збережено приватною. На фото не видно гриба, тому бал і трофеї за неї не нараховуються.';
      }
      // Телефон не зберіг оригінал (напр. немає місця) — точка не губиться: сервер лишає повне фото, а не мініатюру.
      final retained = await kept;
      if (!mounted) return;
      requireSession();
      final contour = visibility == PickVisibility.public ? await ref.read(pickForestContourProvider)(_point) : null;
      if (!mounted) return;
      requireSession();
      final created = await repository.createPick(
            NewPick(
              clientId: _clientId,
              point: _point,
              capturedAt: _capturedAt,
              visibility: visibility,
              speciesId: speciesId,
              description: _description.text,
              aiCheck: photoCheck?.aiCheck,
              replyTo: widget.replyTo?.pickId,
              locationMocked: _locationMocked,
              retainLocalPhoto: retained,
              forestContour: contour,
            ),
            PickPhoto(
              openRead: _photo.openRead,
              sizeBytes: check.sizeBytes,
              contentType: check.contentType!,
            ),
          );
      requireSession();
      if (created.hasOtherPhoto(_capturedAt)) {
        // Перша спроба вдалась, а відповідь не дійшла; потім людина перезняла. Нове фото до тієї точки не
        // належить: лишаємо його окремою чернеткою, а не підміняємо ним оригінал.
        final fresh = await _drafts.put(_draft(uuidV4()));
        if (fresh) await _drafts.remove(_clientId);
        ref.invalidate(picksMapProvider);
        ref.invalidate(meProvider);
        if (!mounted) return;
        showToast(context, fresh
            ? 'Точку вже збережено з попереднім фото. Нове — у «Не надіслано»: надішліть його окремою точкою або видаліть.'
            : 'Точку вже збережено з попереднім фото.');
        Navigator.of(context).pop(true);
        return;
      }
      final private = created.visibility == PickVisibility.private;
      final keptOriginal = !private || !retained || await _drafts.completePrivate(_clientId, created.id, _photo);
      if (!private || !retained) await _drafts.remove(_clientId);
      if (private && !retained) {
        notice = '${notice ?? 'Точку збережено.'} Телефон не зміг зберегти оригінал, тому повне фото — на сервері.';
      }
      // If local storage fails, do not silently discard the existing draft.
      if (!keptOriginal && mounted) {
        showToast(context, 'Точку збережено, але оригінал не вдалося перенести. Він лишиться в чернетці, якщо був збережений.', isError: true);
      }
      if (!mounted) return;
      // Щойно створену приватну точку одразу видно на карті.
      if (created.visibility == PickVisibility.private) {
        ref.read(showPrivatePicksProvider.notifier).state = true;
      }
      ref.invalidate(picksMapProvider);
      ref.invalidate(meProvider); // бали й дозволи на точки змінилися (PROD-001)
      if (keptOriginal) {
        showToast(
          context,
          widget.replyTo != null && created.confirmationLabel != null
              ? created.confirmationLabel!
              : created.noticeLabel ?? notice ?? 'Тук-тук збережено: ${created.statusLabel}',
        );
      }
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      final onPhone = e.isNetworkError && await kept;
      if (!mounted) return;
      if (onPhone) {
        showToast(context, 'Немає інтернету. Знахідка на телефоні — надішліть її з карти: «Не надіслано».');
        Navigator.of(context).pop(false);
      } else {
        showToast(context, e.userMessage, isError: true);
      }
    } catch (_) {
      if (mounted) showToast(context, 'Не вдалося зберегти тук-тук. Спробуйте ще раз.', isError: true);
    } finally {
      if (mounted) setState(() => _saving = _checking = false);
    }
  }

  /// На фото не видно гриба: перезняти, зберегти приватною (не для відповіді знахідкою) або повернутися у форму.
  Future<PickVisibility?> _askNotMushroom() async {
    final reply = widget.replyTo != null;
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        key: const ValueKey('photo-not-mushroom'),
        title: const Text('На фото не видно гриба'),
        content: Text(
          'Публічно можна показати лише фото гриба. Підійдіть ближче, щоб гриб був у центрі кадру.'
          '${reply ? '' : ' Або збережіть точку приватною — її бачитимете лише ви, без бала й трофеїв.'}',
        ),
        actions: [
          if (!reply)
            TextButton(key: const ValueKey('photo-save-private'), onPressed: () => Navigator.of(c).pop('private'), child: const Text('Зберегти приватною')),
          FilledButton(key: const ValueKey('photo-retake'), onPressed: () => Navigator.of(c).pop('retake'), child: const Text('Перезняти')),
        ],
      ),
    );
    if (choice == 'private') return PickVisibility.private;
    if (choice == 'retake' && mounted) unawaited(_retake());
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final muted = AppTheme.textMuted;
    final picks = ref.watch(meProvider.select((m) => m.valueOrNull?.picks));
    final visibility = _effectiveVisibility(picks);
    final aiMissing = ref.watch(aiModelProvider.select((s) => s.checked && !s.ready));
    return PopScope(
      canPop: _saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
      appBar: AppBar(
        title: Text(widget.replyTo != null ? 'Я теж знайшов тут' : 'Новий тук-тук'),
        backgroundColor: AppTheme.backgroundColor,
        foregroundColor: AppTheme.darkGreen,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: LayoutBuilder(
                builder: (context, box) => Image(
                // Прев'ю 220 px заввишки — без декодування фото в повному розмірі (PERF-001).
                image: coverDecoded(FileImage(File(_photo.path)), Size(box.maxWidth, 220), context),
                height: 220,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => Container(
                  height: 220,
                  color: Colors.white,
                  alignment: Alignment.center,
                  child: const Icon(Icons.broken_image_outlined, size: 48),
                ),
              ),
              ),
            ),
            if (_photoError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline_rounded, color: Colors.red, size: 20),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_photoError!, style: const TextStyle(color: Colors.red))),
                  ],
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const ValueKey('pick-retake'),
                onPressed: _saving || _locating ? null : _retake,
                icon: const Icon(Icons.photo_camera_outlined),
                label: Text(_locating ? 'Визначаємо місце…' : 'Перезняти'),
              ),
            ),
            const SizedBox(height: 4),
            Text('Що це за гриб?', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppTheme.radiusCard),
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: const Icon(Icons.eco_outlined, color: AppTheme.darkGreen),
                title: Text(_species?.title ?? 'Оберіть вид зі списку'),
                subtitle: _species?.species?.latinLabel == null
                    ? null
                    : Text(_species!.species!.latinLabel!, style: const TextStyle(fontStyle: FontStyle.italic)),
                trailing: widget.replyTo != null ? const Icon(Icons.lock_outline_rounded) : const Icon(Icons.chevron_right_rounded),
                // відповідь знахідкою — той самий вид, що в точці
                onTap: _saving || widget.replyTo != null ? null : _pickSpecies,
              ),
            ),
            const SizedBox(height: 20),
            Text('Опис (необов\'язково)', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            TextField(
              controller: _description,
              enabled: !_saving,
              maxLength: 500,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: 'Під якими деревами, яка погода…',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 12),
            if (widget.replyTo != null)
              const _PermissionHint(
                key: ValueKey('pick-reply-rules'),
                icon: Icons.verified_outlined,
                text: 'Знахідку збережемо як вашу публічну точку. Точку підтвердимо, якщо ви поруч зі справжнім '
                    'місцем (до 200 м), вид той самий, а місце телефона не підмінене програмою.',
              )
            else ...[
            Text('Хто бачить точку', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<PickVisibility>(
              segments: [
                const ButtonSegment(
                  value: PickVisibility.private,
                  icon: Icon(Icons.lock_outline_rounded),
                  label: Text('Лише я'),
                ),
                // «Усі» — лише коли сервер дозволяє публічні (рівень, тижневий ліміт; PROD-001)
                ButtonSegment(
                  value: PickVisibility.public,
                  icon: const Icon(Icons.public_rounded),
                  label: const Text('Усі'),
                  enabled: picks?.publicAllowed ?? true,
                ),
              ],
              selected: {visibility},
              onSelectionChanged: _saving
                  ? null
                  : (s) {
                      setState(() => _visibility = s.first);
                      _keepDraft();
                    },
            ),
            const SizedBox(height: 8),
            Text(
              visibility == PickVisibility.public
                  ? 'Публічну точку бачать усі в області — приблизно, з похибкою 300–500 м (у малому лісі — менше). '
                      'Спершу її перевірить спільнота.'
                  : 'Приватну точку з точним місцем бачите лише ви. Оригінал фото лишається на цьому телефоні, у хмарі лише мініатюра.',
              style: TextStyle(fontSize: 12, color: muted),
            ),
            if (visibility == PickVisibility.public && aiMissing)
              const _PermissionHint(
                key: ValueKey('pick-ai-hint'),
                icon: Icons.document_scanner_outlined,
                text: 'Публічне фото спершу перевіряє ШІ на телефоні, а його ще не завантажено. Збережемо точку приватною — '
                    'опублікуєте з її картки, коли завантажите ШІ у «Розпізнати».',
                warning: true,
              ),
            if (picks != null && !picks.publicAllowed && picks.publicHint != null)
              _PermissionHint(key: const ValueKey('pick-public-hint'), icon: Icons.public_off_rounded, text: picks.publicHint!),
            if (visibility == PickVisibility.private && picks != null && !picks.privateAllowed && picks.privateHint != null)
              _PermissionHint(key: const ValueKey('pick-private-hint'), icon: Icons.info_outline_rounded, text: picks.privateHint!, warning: true),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _saving || _locating || _photoError != null ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.darkGreen,
                minimumSize: const Size.fromHeight(52),
              ),
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.check_rounded),
              label: Text(_checking ? 'Перевіряємо фото…' : _saving ? 'Зберігаємо…' : widget.replyTo != null ? 'Підтвердити знахідкою' : 'Зберегти тук-тук'),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

/// Підказка сервера, чому видимість недоступна (рівень, ліміт, «видаліть одну»).
class _PermissionHint extends StatelessWidget {
  const _PermissionHint({super.key, required this.icon, required this.text, this.warning = false});

  final IconData icon;
  final String text;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final color = warning ? AppTheme.warning : AppTheme.textMuted;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: color, fontWeight: warning ? FontWeight.w600 : FontWeight.w400))),
        ],
      ),
    );
  }
}
