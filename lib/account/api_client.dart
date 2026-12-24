import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// EchoTone v3 线上服务配置。
///
/// 生产环境使用公网域名与系统信任的 CA 证书，不固定 IP、不使用旧的
/// `echotone.local` SNI，也不内置私有 CA 或跳过证书校验。
class EchoServerConfig {
  EchoServerConfig._();

  static const String apiBase =
      'https://echotone.xingchenwang.cn/api/v1';
  static const String relayUrl =
      'wss://echotone.xingchenwang.cn/relay';

  static const Duration connectTimeout = Duration(seconds: 12);
  static const Duration requestTimeout = Duration(seconds: 20);
}

class ApiException implements Exception {
  ApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  bool get isNetwork => statusCode == 0;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient._();

  static final ApiClient instance = ApiClient._();

  final HttpClient _client = HttpClient()
    ..connectionTimeout = EchoServerConfig.connectTimeout
    ..idleTimeout = const Duration(seconds: 15)
    ..maxConnectionsPerHost = 6;

  /// 供 WebSocket 中继层复用同一套系统证书校验与连接参数。
  HttpClient get httpClient => _client;

  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? token,
  }) async {
    final uri = Uri.parse('${EchoServerConfig.apiBase}$path');
    try {
      final request = await _client
          .openUrl(method, uri)
          .timeout(EchoServerConfig.connectTimeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (token != null && token.isNotEmpty) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(body)));
      }

      final response =
          await request.close().timeout(EchoServerConfig.requestTimeout);
      final text = await utf8.decoder
          .bind(response)
          .join()
          .timeout(EchoServerConfig.requestTimeout);

      Map<String, dynamic> decoded;
      try {
        decoded = text.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(text) as Map<String, dynamic>;
      } catch (_) {
        final preview = text.trim().replaceAll(RegExp(r'\s+'), ' ');
        if (response.statusCode == HttpStatus.notFound) {
          throw ApiException(
            response.statusCode,
            '接口不存在或当前服务器版本尚未支持该操作（HTTP 404）',
          );
        }
        final detail = preview.isEmpty
            ? ''
            : '：${preview.length > 100 ? preview.substring(0, 100) : preview}';
        throw ApiException(
          response.statusCode,
          '服务器返回了无法解析的内容（HTTP ${response.statusCode}$detail）',
        );
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return decoded;
      }
      throw ApiException(
        response.statusCode,
        decoded['error'] as String? ??
            '请求失败（${response.statusCode}）',
      );
    } on ApiException {
      rethrow;
    } on HandshakeException {
      throw ApiException(0, '服务器证书校验失败，请检查系统时间与网络');
    } on SocketException {
      throw ApiException(0, '无法连接服务器，请检查网络');
    } on TimeoutException {
      throw ApiException(0, '连接服务器超时，请稍后重试');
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

  Future<Map<String, dynamic>> delete(String path, {String? token}) =>
      request('DELETE', path, token: token);
}
