import 'dart:async';

import 'package:dio/dio.dart';

import 'api_exception.dart';
import 'session_identity.dart';

/// Повертає актуальний access token (JWT) поточної сесії або `null`.
/// Береться з `supabase_flutter` при кожному запиті — токен не зберігаємо вручну.
typedef AccessTokenGetter = String? Function();

/// Оновити прострочений токен поточної сесії. Помилки не кидає: не вдалося — токен лишається старим.
typedef SessionRefresher = Future<void> Function();

/// HTTP-клієнт до Edge Functions (`<SUPABASE_URL>/functions/v1`).
///
/// * додає `apikey` і `Authorization: Bearer <JWT>` до кожного запиту;
/// * розгортає успішну відповідь `{ "data": ... }`;
/// * перетворює будь-яку помилку на [ApiException];
/// * на 401 один раз оновлює токен і повторює запит. У фоні (похід із вимкненим екраном)
///   `supabase_flutter` сам токен не оновлює, а строк його дії — година.
class ApiClient {
  ApiClient({
    required Dio dio,
    required String publishableKey,
    required AccessTokenGetter accessToken,
    SessionRefresher? refreshSession,
  }) : _dio = dio, _publishableKey = publishableKey, _accessToken = accessToken, _refreshSession = refreshSession {
    _dio.options.validateStatus = (_) => true; // статуси обробляємо самі
    _dio.options.responseType = ResponseType.json;
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          // Do not substitute a newer session while Dio is waiting in an
          // interceptor queue. A request is bound to its original credentials.
          final authorization = options.headers['Authorization'];
          if (authorization != _authorization) {
            handler.reject(DioException(
              requestOptions: options,
              type: DioExceptionType.cancel,
              error: const ApiException(code: ApiException.sessionChanged),
            ));
            return;
          }
          if (authorization == null) options.headers.remove('Authorization');
          handler.next(options);
        },
      ),
    );
  }

  final Dio _dio;
  final String _publishableKey;
  final AccessTokenGetter _accessToken;
  final SessionRefresher? _refreshSession;
  Future<void>? _refreshing;

  /// Чи варто повторити запит, відхилений із 401: токен сесії вже новий або вдалося оновити.
  Future<bool> _renewed(String authorization) async {
    final refresh = _refreshSession;
    if (refresh == null) return false;
    if (_authorization == authorization) {
      // Кілька запитів із тим самим старим токеном чекають на одне оновлення.
      await (_refreshing ??= refresh().whenComplete(() => _refreshing = null));
    }
    return _authorization != authorization && _sameSession(authorization, _authorization);
  }

  String? get _authorization {
    final token = _accessToken();
    return token == null || token.isEmpty ? null : 'Bearer $token';
  }

  final _mutations = StreamController<String>.broadcast();

  /// Шляхи успішних змінювальних запитів (POST/PATCH/PUT/DELETE) — після них може прийти нагорода
  /// (стрічка нарахувань перевіряє, що нового, UI-032).
  Stream<String> get mutations => _mutations.stream;

  Future<dynamic> _mutate(String path, Future<Response<dynamic>> Function(Options) request) =>
      _request(request, (res) {
        final data = _unwrap(res);
        if (!_mutations.isClosed) _mutations.add(path);
        return data;
      }, mutating: true);

  /// Retain the logical auth session for a caller that performs several requests.
  /// Normal refresh preserves the session; a new login cannot continue the flow.
  void Function() captureSessionGuard() {
    final authorization = _authorization;
    return () {
      if (!_sameSession(authorization, _authorization)) {
        throw const ApiException(code: ApiException.sessionChanged);
      }
    };
  }

  final _proRequired = StreamController<(String, void Function())>.broadcast();
  Stream<(String, void Function())> get proRequired => _proRequired.stream;
  void dispose() {
    _mutations.close();
    _proRequired.close();
  }

  /// GET, повертає вміст поля `data`.
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) =>
      _send((options) => _dio.get<dynamic>(path, queryParameters: query, options: options));

  /// POST з JSON-тілом, повертає вміст поля `data`.
  Future<dynamic> post(String path, {Object? body}) =>
      _mutate(path, (options) => _dio.post<dynamic>(path, data: body, options: options));

  /// PATCH з JSON-тілом, повертає вміст поля `data`.
  Future<dynamic> patch(String path, {Object? body}) =>
      _mutate(path, (options) => _dio.patch<dynamic>(path, data: body, options: options));

  /// PUT, повертає вміст поля `data`.
  Future<dynamic> put(String path, {Object? body}) =>
      _mutate(path, (options) => _dio.put<dynamic>(path, data: body, options: options));

  Future<dynamic> delete(String path, {Object? body}) =>
      _mutate(path, (options) => _dio.delete<dynamic>(path, data: body, options: options));

  /// GET з перевіркою змін (`If-None-Match`). Якщо дані на сервері не змінились —
  /// `notModified: true` без тіла (економія трафіку для офлайн-кешу).
  Future<ConditionalResult> getConditional(
    String path, {
    Map<String, dynamic>? query,
    String? etag,
  }) =>
      _request(
        (options) => _dio.get<dynamic>(path, queryParameters: query, options: options),
        (res) {
          final newEtag = res.headers.value('etag');
          if (res.statusCode == 304) {
            return ConditionalResult(data: null, etag: newEtag, notModified: true);
          }
          return ConditionalResult(data: _unwrap(res), etag: newEtag, notModified: false);
        },
        etag: etag,
      );

  Future<T> _request<T>(
    Future<Response<dynamic>> Function(Options) request,
    T Function(Response<dynamic>) complete, {
    String? etag,
    bool mutating = false,
    bool retried = false,
  }) async {
    final authorization = _authorization;
    final options = Options(headers: {
      'apikey': _publishableKey,
      'Authorization': authorization,
      if (etag != null) 'If-None-Match': etag,
    });

    void requireCurrentSession() {
      if (!_sameSession(authorization, _authorization)) {
        throw ApiException(
          code: mutating ? ApiException.sessionChangedAfterDispatch : ApiException.sessionChanged,
        );
      }
    }

    final Response<dynamic> response;
    try {
      response = await request(options);
    } on DioException catch (e) {
      final error = e.error;
      // Preserve the pre-dispatch cancellation: this request never left Dio.
      if (error is ApiException && error.code == ApiException.sessionChanged) throw error;
      requireCurrentSession();
      throw ApiException(code: ApiException.networkError, statusCode: e.response?.statusCode);
    }

    // 401 — сервер відхилив запит до виконання, тож повтор безпечний і для змін.
    if (response.statusCode == 401 && !retried && authorization != null && await _renewed(authorization)) {
      return _request(request, complete, etag: etag, mutating: mutating, retried: true);
    }

    // Unwrap and emit mutation events only for the session that sent the request.
    requireCurrentSession();
    return complete(response);
  }

  Future<dynamic> _send(Future<Response<dynamic>> Function(Options) request) =>
      _request(request, _unwrap);

  /// Звичайне оновлення токена — та сама сесія; без потрібних полів у токені — вважаємо іншою.
  static bool _sameSession(String? start, String? current) {
    if (start == current) return true;
    if (start == null || current == null) return false;
    final original = sessionIdentity(start.substring('Bearer '.length));
    return original != null && original == sessionIdentity(current.substring('Bearer '.length));
  }

  dynamic _unwrap(Response<dynamic> res) {
    final status = res.statusCode ?? 0;
    final body = res.data;

    if (status >= 200 && status < 300) {
      if (body is Map<String, dynamic> && body.containsKey('data')) {
        return body['data'];
      }
      throw ApiException(code: ApiException.invalidResponse, statusCode: status);
    }

    if (body is Map<String, dynamic> && body['error'] is String) {
      if (status == 403 && body['error'] == 'pro_required' && !_proRequired.isClosed) {
        _proRequired.add((body['message'] is String ? body['message'] as String : 'Ця функція доступна у Pro', captureSessionGuard()));
      }
      throw ApiException(
        code: body['error'] as String,
        statusCode: status,
        serverMessage: body['message'] is String ? body['message'] as String : null,
        retryAfter: int.tryParse(res.headers.value('retry-after') ?? ''),
      );
    }
    throw ApiException(code: 'http_$status', statusCode: status);
  }
}

/// Результат [ApiClient.getConditional].
class ConditionalResult {
  const ConditionalResult({required this.data, required this.etag, required this.notModified});

  final dynamic data;
  final String? etag;
  final bool notModified;
}
