import 'dart:convert';
import 'package:http/http.dart' as http;

typedef TokenRefreshHandler = Future<String?> Function();

class ApiError {
  final String code;
  final String message;
  const ApiError({required this.code, required this.message});
}

class ApiResponse {
  final dynamic data;
  final ApiError? error;
  const ApiResponse({this.data, this.error});
}

class ApiClient {
  final String baseUrl;
  final List<String> fallbackBaseUrls;
  final Duration timeout;
  final TokenRefreshHandler? onRefreshToken;
  String? _accessToken;
  String _activeBaseUrl;
  final http.Client _http;

  ApiClient({
    required this.baseUrl,
    this.fallbackBaseUrls = const [],
    this.timeout = const Duration(seconds: 20),
    this.onRefreshToken,
    http.Client? client,
  })  : _activeBaseUrl = baseUrl,
        _http = client ?? http.Client();

  void setToken(String token) => _accessToken = token;
  void clearToken() => _accessToken = null;
  bool get hasToken => _accessToken != null && _accessToken!.isNotEmpty;
  String? get accessToken => _accessToken;
  String get activeBaseUrl => _activeBaseUrl;

  Future<bool> refreshAccessToken() async {
    final handler = onRefreshToken;
    if (handler == null) return false;
    try {
      final newToken = await handler();
      if (newToken != null && newToken.isNotEmpty) {
        _accessToken = newToken;
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<http.StreamedResponse> sendMultipart(
    http.BaseRequest request, {
    Duration timeout = const Duration(seconds: 30),
  }) {
    return _http.send(request).timeout(timeout);
  }

  List<String> get _candidateBaseUrls => <String>{
        _activeBaseUrl,
        baseUrl,
        ...fallbackBaseUrls,
      }.toList();

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
      };

  Future<ApiResponse> _send(
    Future<http.Response> Function(String base) requestFn, {
    bool retryOnUnauthorized = true,
  }) async {
    final candidates = _candidateBaseUrls;
    Object? lastError;

    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      try {
        final effectiveTimeout = (i < candidates.length - 1 && timeout.inSeconds > 5)
            ? const Duration(seconds: 5)
            : timeout;
        final res = await requestFn(candidate).timeout(effectiveTimeout);
        _activeBaseUrl = candidate;
        if (res.statusCode == 401 &&
            retryOnUnauthorized &&
            hasToken &&
            onRefreshToken != null) {
          final refreshed = await refreshAccessToken();
          if (refreshed) {
            final retryRes = await requestFn(candidate).timeout(effectiveTimeout);
            return _parse(retryRes);
          }
        }
        return _parse(res);
      } catch (e) {
        lastError = e;
        if (i == candidates.length - 1) rethrow;
      }
    }

    throw lastError ?? Exception('Semua koneksi backend gagal');
  }

  Future<ApiResponse> get(
    String path, {
    Map<String, String>? query,
    bool retryOnUnauthorized = true,
  }) {
    return _send((base) {
      final uri = Uri.parse('$base$path').replace(queryParameters: query);
      return _http.get(uri, headers: _headers);
    }, retryOnUnauthorized: retryOnUnauthorized);
  }

  Future<ApiResponse> post(
    String path, {
    Object? body,
    Map<String, String>? headers,
    bool retryOnUnauthorized = true,
  }) {
    return _send((base) {
      final uri = Uri.parse('$base$path');
      return _http.post(
        uri,
        headers: {..._headers, ...?headers},
        body: body != null ? jsonEncode(body) : null,
      );
    }, retryOnUnauthorized: retryOnUnauthorized);
  }

  Future<ApiResponse> patch(
    String path, {
    Object? body,
    bool retryOnUnauthorized = true,
  }) {
    return _send((base) {
      final uri = Uri.parse('$base$path');
      return _http.patch(
        uri,
        headers: _headers,
        body: body != null ? jsonEncode(body) : null,
      );
    }, retryOnUnauthorized: retryOnUnauthorized);
  }

  Future<ApiResponse> delete(
    String path, {
    bool retryOnUnauthorized = true,
  }) {
    return _send((base) {
      final uri = Uri.parse('$base$path');
      return _http.delete(uri, headers: _headers);
    }, retryOnUnauthorized: retryOnUnauthorized);
  }

  ApiResponse _parse(http.Response res) {
    Map<String, dynamic>? json;
    if (res.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) json = decoded;
      } on FormatException {
        // Respons non-JSON (mis. HTML dari proxy) ditangani sebagai error HTTP.
      }
    }

    if (res.statusCode >= 200 && res.statusCode < 300) {
      return ApiResponse(data: json?['data']);
    }

    final err = json?['error'] as Map<String, dynamic>?;
    return ApiResponse(
      error: ApiError(
        code: err?['code'] as String? ?? 'http_${res.statusCode}',
        message: err?['message'] as String? ??
            'Permintaan gagal (HTTP ${res.statusCode})',
      ),
    );
  }
}
