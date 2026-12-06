import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// EchoTone 账号与中继服务地址。
///
/// 服务端独占域名 echotone.xingchenwang.cn：443 由 nginx 终结 TLS，
/// 证书是公网 CA 签发的正式证书，客户端直接用系统根证书校验，
/// 不再需要内置自签 CA、固定 IP 或 SNI 分流。
class EchoServerConfig {
  EchoServerConfig._();

  /// 服务域名：同时作为 DNS 名、TLS SNI 与 HTTP Host。
  static const String host = 'echotone.xingchenwang.cn';

  static const int port = 443;

  /// 独立域名下直接用根路径，不再需要反代前缀。
  static const String basePath = '';

  static const String apiBase = 'https://$host$basePath';

  static const String relayUrl = 'wss://$host$basePath/relay';

  static const Duration connectTimeout = Duration(seconds: 12);
}

class ApiException implements Exception {
  ApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  bool get isNetwork => statusCode == 0;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient._();

  static final ApiClient instance = ApiClient._();

  HttpClient? _shared;

  /// 复用同一个 HttpClient：连接池与 TLS 会话都能复用，登录与心跳更省电。
  HttpClient _client() {
    return _shared ??= HttpClient()
      ..connectionTimeout = EchoServerConfig.connectTimeout
      ..idleTimeout = const Duration(seconds: 15)
      ..maxConnectionsPerHost = 6
      ..userAgent = 'EchoTone/1.0 (Dart)';
  }

  /// WebSocket 升级需要独立的 HttpClient：升级后的连接不再归还连接池。
  Future<HttpClient> createHttpClient() async {
    return HttpClient()
      ..connectionTimeout = EchoServerConfig.connectTimeout
      ..idleTimeout = const Duration(seconds: 15)
      ..userAgent = 'EchoTone/1.0 (Dart)';
  }

  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? token,
  }) async {
    final client = _client();
    try {
      final uri = Uri.parse('${EchoServerConfig.apiBase}$path');
      final request = await client.openUrl(method, uri).timeout(
            const Duration(seconds: 15),
          );
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (token != null && token.isNotEmpty) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(body)));
      }
      final response = await request.close().timeout(
            const Duration(seconds: 20),
          );
      final text = await utf8.decoder.bind(response).join();
      Map<String, dynamic> decoded;
      try {
        decoded = text.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(text) as Map<String, dynamic>;
      } catch (_) {
        throw ApiException(response.statusCode, '服务器返回了无法解析的内容');
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return decoded;
      }
      throw ApiException(
        response.statusCode,
        decoded['error'] as String? ?? '请求失败（${response.statusCode}）',
      );
    } on ApiException {
      rethrow;
    } on HandshakeException {
      throw ApiException(0, '服务器证书校验失败，请确认服务端证书未被替换');
    } on SocketException {
      throw ApiException(0, '无法连接账号服务器，请检查网络');
    } on TimeoutException {
      throw ApiException(0, '连接账号服务器超时');
    }
  }

  Future<Map<String, dynamic>> get(String path, {String? token}) =>
      request('GET', path, token: token);

  Future<Map<String, dynamic>> post(
    String path, {
    Map<String, dynamic>? body,
    String? token,
  }) =>
      request('POST', path, body: body, token: token);
}
