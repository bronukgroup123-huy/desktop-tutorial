import 'dart:async';

import 'package:dio/dio.dart';

import 'api_exception.dart';

/// Повертає актуальний access token (JWT) поточної сесії або `null`.
/// Береться з `supabase_flutter` при кожному запиті — токен не зберігаємо вручну.
typedef AccessTokenGetter = String? Function();

/// HTTP-клієнт до Edge Functions (`<SUPABASE_URL>/functions/v1`).
///
/// * додає `apikey` і `Authorization: Bearer <JWT>` до кожного запиту;
/// * розгортає успішну відповідь `{ "data": ... }`;
/// * перетворює будь-яку помилку на [ApiException].
class ApiClient {
  ApiClient({
    required Dio dio,
    required String publishableKey,
    required AccessTokenGetter accessToken,
  }) : _dio = dio, _publishableKey = publishableKey, _accessToken = accessToken {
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

  String? get _authorization {
    final token = _accessToken();
    return token == null || token.isEmpty ? null : 'Bearer $token';
  }

  final _mutations = StreamController<String>.broadcast();

  /// Шляхи успішних змінювальних запитів (POST/PATCH/PUT/DELETE) — після них може прийти нагорода
  /// (стрічка нарахувань перевіряє, що нового, UI-032).
  Stream<String> get mutations => _mutations.stream;

  Future<dynamic> _mutate(String path, Future<Response<dynamic>> Function(Options) request) async {
    final data = await _send(request);
    if (!_mutations.isClosed) _mutations.add(path);
    return data;
  }

  void dispose() => _mutations.close();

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

  Future<dynamic> delete(String path) => _mutate(path, (options) => _dio.delete<dynamic>(path, options: options));

  /// GET з перевіркою змін (`If-None-Match`). Якщо дані на сервері не змінились —
  /// `notModified: true` без тіла (економія трафіку для офлайн-кешу).
  Future<ConditionalResult> getConditional(
    String path, {
    Map<String, dynamic>? query,
    String? etag,
  }) async {
    final res = await _request(
      (options) => _dio.get<dynamic>(path, queryParameters: query, options: options),
      etag: etag,
    );
    final newEtag = res.headers.value('etag');
    if (res.statusCode == 304) return ConditionalResult(data: null, etag: etag, notModified: true);
    return ConditionalResult(data: _unwrap(res), etag: newEtag, notModified: false);
  }

  Future<Response<dynamic>> _request(
    Future<Response<dynamic>> Function(Options) request, {
    String? etag,
  }) async {
    // Capture before invoking Dio. An explicit null also clears a default
    // Authorization header on a caller-supplied Dio for unsigned requests.
    final options = Options(headers: {
      'apikey': _publishableKey,
      'Authorization': _authorization,
      if (etag != null) 'If-None-Match': etag,
    });
    try {
      return await request(options);
    } on DioException catch (e) {
      final error = e.error;
      if (error is ApiException && error.code == ApiException.sessionChanged) throw error;
      throw ApiException(code: ApiException.networkError, statusCode: e.response?.statusCode);
    }
  }

  Future<dynamic> _send(Future<Response<dynamic>> Function(Options) request) async =>
      _unwrap(await _request(request));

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
