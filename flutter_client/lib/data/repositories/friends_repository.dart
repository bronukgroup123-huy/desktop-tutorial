import '../api/api_client.dart';
import '../local/offline_cache.dart';
import '../models/friends.dart';

/// Друзі (`/v1-friends`, ADR-021 §21.1). Ліміти, стани й кнопки — на сервері.
class FriendsRepository {
  FriendsRepository(this._api, {OfflineCache? cache}) : _cache = cache;

  final ApiClient _api;

  /// Без інтернету — останній список друзів, запрошення й профілі друзів (PO 2026-12-20).
  final OfflineCache? _cache;

  Future<T> _get<T>(String name, Future<Object?> Function() get, T Function(Object? raw) parse) =>
      _cache == null ? get().then(parse) : _cache.fetch(name, get, parse);

  Future<FriendsOverview> overview() =>
      _get('friends', () => _api.get('/v1-friends'), (r) => FriendsOverview.fromJson(r as Map<String, dynamic>));

  /// Пошук за початком @ніка; коротко — порожньо з підказкою.
  Future<({List<FriendCard> results, String? hint})> search(String query) async {
    final data = await _api.get('/v1-friends', query: {'q': query}) as Map<String, dynamic>;
    return (
      results: [for (final e in (data['results'] as List? ?? const []).cast<Map<String, dynamic>>()) FriendCard.fromJson(e)],
      hint: data['hint_label'] as String?,
    );
  }

  Future<FriendProfile> profile(String idOrHandle) => _get(
        'friend_$idOrHandle',
        () => _api.get('/v1-friends', query: {'user': idOrHandle}),
        (r) => FriendProfile.fromJson((r as Map<String, dynamic>)['profile'] as Map<String, dynamic>),
      );

  /// Дія над користувачем; відповідь — новий стан картки і текст для підказки.
  Future<({FriendCard user, String? done})> act(String action, String userId, {String? reason, String? comment, bool block = false}) async {
    final data = await _api.post('/v1-friends', body: {
      'action': action,
      'user_id': userId,
      if (reason != null) 'reason': reason,
      if (comment != null && comment.trim().isNotEmpty) 'comment': comment.trim(),
      if (action == 'report' && block) 'block': true,
    }) as Map<String, dynamic>;
    return (user: FriendCard.fromJson(data['user'] as Map<String, dynamic>), done: data['done_label'] as String?);
  }

  /// Мій код запрошення й посилання в Google Play (ADR-021 §21.4).
  Future<MyInvite> invite() =>
      _get('invite', () => _api.get('/v1-friends/invite'), (r) => MyInvite.fromJson(r as Map<String, dynamic>));

  /// Пристрій для push «запит у друзі», «прийнято» (і тривог Наглядача).
  Future<void> registerPush(String token, String platform) =>
      _api.put('/v1-friends/push', body: {'token': token, 'platform': platform});

  /// Цей телефон більше не отримує сповіщень акаунта (вихід або «Сповіщення» вимкнено).
  Future<void> unregisterPush(String token) => _api.delete('/v1-friends/push', body: {'token': token});
}
