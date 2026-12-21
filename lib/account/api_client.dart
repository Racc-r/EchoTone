import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;

/// EchoTone 账号服务地址。
///
/// 服务端与「星辰网」共用 443，但完全是两套独立服务：靠 SNI 主机名
/// `echotone.local` 分流到独立进程与独立数据文件，互不影响。
/// 证书由项目自有 CA 签发，客户端只信任内置的这一张 CA。
class EchoServerConfig {
  EchoServerConfig._();

  /// 证书里的主机名，同时作为 TLS SNI 与 HTTP Host 使用。
  static const String sniHost = 'echotone.local';

  /// 实际连接的公网地址；连接后立刻以 [sniHost] 做 TLS 握手。
  /// 部署时替换为你的服务器地址。
  static const String connectHost = '<SERVER_IP>';

  static const int port = 443;

  /// 反向代理统一前缀，避免与原站点任何路径冲突。
  static const String basePath = '/echotone';

  static const String apiBase = 'https://$sniHost$basePath';
  static const String relayUrl = 'wss://$sniHost$basePath/relay';
  static const String caAsset = 'assets/certs/echotone_ca.pem';

  static const Duration connectTimeout = Duration(seconds: 12);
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

  SecurityContext? _context;
  Future<SecurityContext>? _loading;

  Future<SecurityContext> context() {
    final ready = _context;
    if (ready != null) return Future.value(ready);
    return _loading ??= _loadContext();
  }

  Future<SecurityContext> _loadContext() async {
    final data = await rootBundle.load(EchoServerConfig.caAsset);
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    // 只信任 EchoTone 自有 CA，不做系统根证书回退。
    final ctx = SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificatesBytes(bytes);
    _context = ctx;
    return ctx;
  }

  /// 连到固定 IP，但以 [EchoServerConfig.sniHost] 完成 SNI 与证书校验。
  /// 这样既不用依赖 DNS，也不会与原站点的证书混用。
  Future<Socket> connectPinned() async {
    final ctx = await context();
    return _openPinned(ctx);
  }

  Future<Socket> _openPinned(SecurityContext ctx) async {
    final raw = await Socket.connect(
      EchoServerConfig.connectHost,
      EchoServerConfig.port,
      timeout: EchoServerConfig.connectTimeout,
    );
    raw.setOption(SocketOption.tcpNoDelay, true);
    try {
      return await SecureSocket.secure(
        raw,
        host: EchoServerConfig.sniHost,
        context: ctx,
      ).timeout(EchoServerConfig.connectTimeout);
    } catch (_) {
      raw.destroy();
      rethrow;
    }
  }

  /// 交给 [HttpClient] 与 [WebSocket] 复用同一套「固定 IP + 固定 SNI」连接。
  Future<HttpClient> createHttpClient() async {
    final ctx = await context();
    final client = HttpClient(context: ctx)
      ..connectionTimeout = EchoServerConfig.connectTimeout
      ..idleTimeout = const Duration(seconds: 5)
      ..maxConnectionsPerHost = 4;
    client.connectionFactory = (Uri uri, String? proxyHost, int? proxyPort) {
      // 固定 IP 直连，TLS 由本类的 SecureSocket 完成（SNI 固定 echotone.local）。
      return Future<ConnectionTask<Socket>>.value(
        ConnectionTask.fromSocket(_openPinned(ctx), () {}),
      );
    };
    return client;
  }

  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? token,
  }) async {
    final client = await createHttpClient();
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
      throw ApiException(0, '网络异常，请稍后再试');
    } on TimeoutException {
      throw ApiException(0, '网络异常，请稍后再试');
    } finally {
      client.close(force: true);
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
