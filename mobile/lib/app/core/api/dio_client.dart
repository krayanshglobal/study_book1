import 'package:dio/dio.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/app_config.dart';
import '../services/storage_service.dart';

late DioClient dioClient;

final dioClientProvider = Provider<DioClient>((ref) => dioClient);

/// Callback signature when a 401 Unauthorized is returned by the server
typedef UnauthorizedCallback = void Function();

class _CachedResponse {
  final Response<dynamic> response;
  final DateTime storedAt;

  const _CachedResponse(this.response, this.storedAt);
}

/// Formats FastAPI error responses exactly like the React website's formatApiError()
String formatApiError(dynamic err) {
  if (err is DioException) {
    final detail = err.response?.data?['detail'];
    if (detail == null) return err.message ?? 'Something went wrong.';
    if (detail is String) return detail;
    if (detail is List) {
      return detail
          .map((e) => e is Map && e['msg'] is String ? e['msg'] : e.toString())
          .join(' ');
    }
    if (detail is Map && detail['msg'] is String) return detail['msg'];
    return detail.toString();
  }
  return err?.toString() ?? 'Something went wrong.';
}

class DioClient {
  static const Duration _getCacheLifetime = Duration(seconds: 30);

  late final Dio dio;
  late final CookieJar _cookieJar;
  final Map<String, _CachedResponse> _responseCache = {};
  final Map<String, Future<Response<dynamic>>> _inFlightGets = {};
  UnauthorizedCallback? onUnauthorized;

  DioClient._internal(this.dio, this._cookieJar);

  /// Must be called once at app startup.
  ///
  /// Session tokens are persisted by [StorageService], so cookies can remain
  /// in memory. Keeping this client filesystem-free also makes initialization
  /// safe on Flutter web, where path_provider has no documents-directory API.
  static Future<DioClient> create() async {
    final cookieJar = CookieJar(ignoreExpires: true);

    final dio = Dio(
      BaseOptions(
        baseUrl: AppConfig.baseUrl,
        connectTimeout:
            const Duration(milliseconds: AppConfig.connectTimeoutMs),
        receiveTimeout:
            const Duration(milliseconds: AppConfig.receiveTimeoutMs),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ),
    );

    // Cookie manager — persists cookies across launches
    // dio_cookie_manager is native-only. Browsers manage their own cookies,
    // while API authentication is also carried by the bearer-token interceptor.
    if (!kIsWeb) {
      dio.interceptors.add(CookieManager(cookieJar));
    }

    final client = DioClient._internal(dio, cookieJar);

    // Request & 401 Refresh Interceptor
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await StorageService.getAccessToken();
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          return handler.next(options);
        },
        onError: (error, handler) async {
          if (error.response?.statusCode == 401) {
            final path = error.requestOptions.path;
            final isAuthCheck = path.contains('/login') ||
                path.contains('/register') ||
                path.contains('/refresh');

            if (!isAuthCheck) {
              // Attempt to refresh access token using saved refresh token
              final refreshToken = await StorageService.getRefreshToken();
              if (refreshToken != null && refreshToken.isNotEmpty) {
                try {
                  final refreshDio = Dio(
                    BaseOptions(
                      baseUrl: AppConfig.baseUrl,
                      connectTimeout: const Duration(seconds: 10),
                      receiveTimeout: const Duration(seconds: 10),
                    ),
                  );

                  final refreshResp = await refreshDio.post(
                    '/api/auth/refresh',
                    data: {'refresh_token': refreshToken},
                    options: Options(
                      headers: {'Authorization': 'Bearer $refreshToken'},
                    ),
                  );

                  if (refreshResp.statusCode == 200) {
                    final newAccess =
                        refreshResp.data['access_token']?.toString();
                    final newRefresh =
                        refreshResp.data['refresh_token']?.toString();

                    if (newAccess != null && newAccess.isNotEmpty) {
                      await StorageService.saveTokens(
                        accessToken: newAccess,
                        refreshToken: newRefresh ?? refreshToken,
                      );

                      // Retry the original request with new access token
                      error.requestOptions.headers['Authorization'] =
                          'Bearer $newAccess';
                      final clonedRequest =
                          await dio.fetch(error.requestOptions);
                      return handler.resolve(clonedRequest);
                    }
                  }
                } catch (e) {
                  debugPrint('Token refresh failed: $e');
                }
              }

              // Genuinely unauthenticated / expired -> clear session & trigger logout callback
              await StorageService.clearSession();
              await client.clearCookies();
              client.clearResponseCache();
              client.onUnauthorized?.call();
            }
          }
          return handler.next(error);
        },
      ),
    );

    return client;
  }

  Future<void> clearCookies() async {
    await _cookieJar.deleteAll();
  }

  void clearResponseCache() {
    _responseCache.clear();
  }

  String _getCacheKey(
    String path,
    Map<String, dynamic>? queryParameters,
  ) {
    if (queryParameters == null || queryParameters.isEmpty) return path;
    final entries = queryParameters.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final query = entries
        .map((entry) =>
            '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value.toString())}')
        .join('&');
    return '$path?$query';
  }

  bool _canCacheGet(String path, Options? options) {
    final responseType = options?.responseType;
    if (responseType == ResponseType.bytes ||
        responseType == ResponseType.stream) {
      return false;
    }
    // Authentication/session checks and payment polling must always be fresh.
    return path != '/api/auth/me' &&
        path != '/api/health' &&
        !path.startsWith('/api/payments/status/');
  }

  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    bool useCache = true,
  }) async {
    final cacheable = useCache && _canCacheGet(path, options);
    if (!cacheable) {
      return dio.get(path, queryParameters: queryParameters, options: options);
    }

    final key = _getCacheKey(path, queryParameters);
    final cached = _responseCache[key];
    if (cached != null &&
        DateTime.now().difference(cached.storedAt) < _getCacheLifetime) {
      return cached.response;
    }
    if (cached != null) _responseCache.remove(key);

    final existingRequest = _inFlightGets[key];
    if (existingRequest != null) return existingRequest;

    final request = dio.get(
      path,
      queryParameters: queryParameters,
      options: options,
    );
    _inFlightGets[key] = request;
    try {
      final response = await request;
      _responseCache[key] = _CachedResponse(response, DateTime.now());
      return response;
    } finally {
      _inFlightGets.remove(key);
    }
  }

  Future<Response> post(String path,
      {dynamic data,
      Map<String, dynamic>? queryParameters,
      Options? options}) async {
    final response = await dio.post(path,
        data: data, queryParameters: queryParameters, options: options);
    clearResponseCache();
    return response;
  }

  Future<Response> put(String path,
      {dynamic data, Map<String, dynamic>? queryParameters}) async {
    final response =
        await dio.put(path, data: data, queryParameters: queryParameters);
    clearResponseCache();
    return response;
  }

  Future<Response> patch(String path,
      {dynamic data, Map<String, dynamic>? queryParameters}) async {
    final response =
        await dio.patch(path, data: data, queryParameters: queryParameters);
    clearResponseCache();
    return response;
  }

  Future<Response> delete(String path,
      {Map<String, dynamic>? queryParameters}) async {
    final response = await dio.delete(path, queryParameters: queryParameters);
    clearResponseCache();
    return response;
  }
}
