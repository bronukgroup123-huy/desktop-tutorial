import '../api/api_client.dart';
import '../local/offline_cache.dart';
import '../models/quiz.dart';

/// Тести знань (`/v1-quiz`, ADR-023). Перевірка, бали й сертифікат — лише на сервері.
class QuizRepository {
  QuizRepository(this._api, {OfflineCache? cache}) : _cache = cache;

  final ApiClient _api;

  /// Без інтернету — останній огляд модулів і прогрес (PO 2026-12-20); самі тести — лише з сервером.
  final OfflineCache? _cache;

  Future<QuizOverview> overview() {
    Future<Object?> get() => _api.get('/v1-quiz');
    QuizOverview parse(Object? r) => QuizOverview.fromJson(r as Map<String, dynamic>);
    return _cache == null ? get().then(parse) : _cache.fetch('quiz', get, parse);
  }

  /// «Отримати нагороду» на сертифікаті: +спори один раз (сервер перевіряє сертифікат і повтор).
  Future<({bool awarded, String label, int amount, int? balance})> claimCertificateReward() async {
    final r = await _api.post('/v1-quiz/certificate/reward', body: const <String, Object?>{}) as Map<String, dynamic>;
    return (
      awarded: r['awarded'] == true,
      label: r['label'] as String? ?? '',
      amount: (r['amount'] as num?)?.toInt() ?? 0,
      balance: (r['balance'] as num?)?.toInt(),
    );
  }

  /// Почати спробу: [practice] — тренування без балів (гостю — лише так).
  Future<QuizAttempt> start(String moduleId, {bool practice = false}) async => QuizAttempt.fromJson(
        await _api.post('/v1-quiz/attempts', body: {'module_id': moduleId, 'practice': practice}) as Map<String, dynamic>,
      );

  /// Здати: { питання: [варіанти] } (для «порядку» — у вибраному порядку).
  Future<QuizResult> submit(String attemptId, Map<String, List<String>> answers) async => QuizResult.fromJson(
        await _api.post('/v1-quiz/attempts/$attemptId/submit', body: {'answers': answers}) as Map<String, dynamic>,
      );

  /// «Помилка в питанні».
  Future<void> report(String questionId, {String? comment}) async {
    await _api.post('/v1-quiz/questions/$questionId/report', body: {'comment': comment});
  }
}
