import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:kasa_app/data/sync/sync_models.dart';

/// Structured error returned by the Kasa backend (`{ "error": { "code", "message" } }`).
class ApiException implements Exception {
  const ApiException({
    required this.statusCode,
    required this.code,
    required this.message,
  });

  final int statusCode;
  final String code;
  final String message;

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}

/// Thin HTTP client for Kasa backend endpoints.
///
/// Never logs JWTs, Google ID tokens, or Authorization headers.
class KasaApiClient {
  KasaApiClient({
    required String baseUrl,
    this.tokenProvider,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 25),
    this.authTimeout = const Duration(seconds: 65),
  })  : baseUrl = _normalizeBaseUrl(baseUrl),
        _httpClient = httpClient ?? http.Client(),
        _ownsClient = httpClient == null;

  final String baseUrl;
  final Future<String?> Function()? tokenProvider;
  final http.Client _httpClient;
  final bool _ownsClient;
  final Duration timeout;
  final Duration authTimeout;

  static String _normalizeBaseUrl(String value) {
    final trimmed = value.trim();
    if (trimmed.endsWith('/')) {
      return trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  void close() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }

  /// Sends a best-effort `/health` ping so sleeping free-tier backends
  /// (e.g. Render Free) begin waking up before the user taps Sign In.
  Future<void> warmUp() async {
    try {
      await _httpClient.get(_buildUri('/health'),
          headers: const {'Accept': 'application/json'}).timeout(authTimeout);
    } on Object {
      // Intentionally ignored: best-effort wake-up ping only.
    }
  }

  Future<AuthResponseDto> authWithGoogle(String idToken) async {
    final json = await _postJson(
      '/api/v1/auth/google',
      body: {'id_token': idToken},
      authenticated: false,
      timeoutOverride: authTimeout,
    );
    return AuthResponseDto.fromJson(json);
  }

  Future<AuthResponseDto> authWithDev({
    required String email,
    String? displayName,
  }) async {
    final json = await _postJson(
      '/api/v1/auth/dev',
      body: {
        'email': email,
        if (displayName != null) 'display_name': displayName,
      },
      authenticated: false,
      timeoutOverride: authTimeout,
    );
    return AuthResponseDto.fromJson(json);
  }

  Future<SyncPushResponseDto> pushSync(SyncPushRequestDto req) async {
    final json = await _postJson(
      '/api/v1/sync/push',
      body: req.toJson(),
      authenticated: true,
    );
    return SyncPushResponseDto.fromJson(json);
  }

  Future<SyncPullResponseDto> pullSync({DateTime? since}) async {
    final queryParameters = since == null
        ? null
        : <String, String>{'since': formatUtcIso8601(since)};
    final json = await _getJson(
      '/api/v1/sync/pull',
      queryParameters: queryParameters,
      authenticated: true,
    );
    return SyncPullResponseDto.fromJson(json);
  }

  Future<PluangStatusDto> getPluangStatus() async {
    final json = await _getJson('/api/v1/pluang/status', authenticated: true);
    return PluangStatusDto.fromJson(json);
  }

  Future<PluangStatusDto> togglePluang(bool enabled) async {
    final json = await _postJson(
      '/api/v1/pluang/toggle',
      body: PluangToggleRequestDto(enabled: enabled).toJson(),
      authenticated: true,
    );
    return PluangStatusDto.fromJson(json);
  }

  Future<PluangConnectDto> startPluangConnect() async {
    final json = await _getJson('/api/v1/pluang/connect', authenticated: true);
    return PluangConnectDto.fromJson(json);
  }

  Future<PluangSyncResponseDto> syncPluangNow() async {
    final json = await _postJson('/api/v1/pluang/sync', authenticated: true);
    return PluangSyncResponseDto.fromJson(json);
  }

  Uri _buildUri(String path, [Map<String, String>? queryParameters]) {
    final baseUri = Uri.parse('$baseUrl$path');
    if (queryParameters == null || queryParameters.isEmpty) {
      return baseUri;
    }
    return baseUri.replace(
      queryParameters: {...baseUri.queryParameters, ...queryParameters},
    );
  }

  Future<Map<String, String>> _buildHeaders({
    required bool authenticated,
    bool hasJsonBody = false,
  }) async {
    final headers = <String, String>{'Accept': 'application/json'};
    if (hasJsonBody) {
      headers['Content-Type'] = 'application/json';
    }
    if (authenticated) {
      final token = await tokenProvider?.call();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Map<String, String>? queryParameters,
    required bool authenticated,
  }) async {
    final uri = _buildUri(path, queryParameters);
    final headers = await _buildHeaders(authenticated: authenticated);
    final response =
        await _httpClient.get(uri, headers: headers).timeout(timeout);
    return _decodeResponse(response);
  }

  Future<Map<String, dynamic>> _postJson(
    String path, {
    Map<String, dynamic>? body,
    required bool authenticated,
    Duration? timeoutOverride,
  }) async {
    final uri = _buildUri(path);
    final headers = await _buildHeaders(
      authenticated: authenticated,
      hasJsonBody: body != null,
    );
    final response = await _httpClient
        .post(
          uri,
          headers: headers,
          body: body == null ? null : jsonEncode(body),
        )
        .timeout(timeoutOverride ?? timeout);
    return _decodeResponse(response);
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    final decoded = _tryDecodeJson(response.body);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (decoded is Map<String, dynamic>) {
        final errorEnvelope = decoded['error'];
        if (errorEnvelope is Map<String, dynamic>) {
          final code = errorEnvelope['code'];
          final message = errorEnvelope['message'];
          throw ApiException(
            statusCode: response.statusCode,
            code: code is String && code.isNotEmpty
                ? code
                : 'http_${response.statusCode}',
            message: message is String && message.isNotEmpty
                ? message
                : 'Request failed with status ${response.statusCode}',
          );
        }
      }

      throw ApiException(
        statusCode: response.statusCode,
        code: 'http_${response.statusCode}',
        message: response.reasonPhrase?.isNotEmpty == true
            ? response.reasonPhrase!
            : 'Request failed with status ${response.statusCode}',
      );
    }

    if (decoded is Map<String, dynamic>) {
      return decoded;
    }

    throw ApiException(
      statusCode: response.statusCode,
      code: 'invalid_response',
      message: 'Expected a JSON object response from server',
    );
  }

  Object? _tryDecodeJson(String body) {
    if (body.trim().isEmpty) return null;
    try {
      return jsonDecode(body);
    } on FormatException {
      return null;
    }
  }
}
