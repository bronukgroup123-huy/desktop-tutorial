import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/features/recognize/recognizer.dart';

/// Перевірка фото знахідки ШІ на телефоні (ADR-018 §18.4). Фото нікуди не йде; на сервер — лише [aiCheck]:
/// що на фото і до трьох видів рівнями, без відсотків.
class PickPhotoCheck {
  const PickPhotoCheck({required this.subject, required this.aiCheck});

  final PhotoSubject subject;
  final Map<String, dynamic> aiCheck;

  bool get notMushroom => subject == PhotoSubject.notMushroom;
}

/// `null` — перевірити не вдалося: моделі немає на телефоні або вона не відкрилася.
typedef PickPhotoChecker = Future<PickPhotoCheck?> Function(Future<Uint8List> Function() photo, String speciesId);

final pickPhotoCheckerProvider = Provider<PickPhotoChecker>((ref) => (photo, speciesId) async {
      try {
        final recognizer = await ref.read(recognizerProvider.future);
        if (recognizer == null) return null;
        final (subject, r) = await recognizer.checkFind(await photo());
        final v = recognizer.manifest.version;
        return PickPhotoCheck(subject: subject, aiCheck: {
          'model_version': v.length > 64 ? v.substring(0, 64) : v,
          'subject': switch (subject) {
            PhotoSubject.mushroom => 'mushroom',
            PhotoSubject.unclear => 'unclear',
            PhotoSubject.notMushroom => 'not_mushroom',
          },
          'top': [
            for (final c in r.candidates)
              {
                'species_id': c.label.id,
                'level': switch (c.likelihood) {
                  Likelihood.likely => 'high',
                  Likelihood.possible => 'medium',
                  Likelihood.unlikely => 'low',
                },
              },
          ],
          'match': r.candidates.isNotEmpty && r.candidates.first.label.id == speciesId,
          'twin_alert': r.dangerous != null && r.dangerous!.id != speciesId,
        });
      } catch (_) {
        return null;
      }
    });
