import 'dart:io';

/// 局域网 TCP Socket 的统一稳定性配置。
void configureLanSocket(Socket socket) {
  try {
    socket.setOption(SocketOption.tcpNoDelay, true);
  } catch (_) {
    // 实时触控和小消息更看重低延迟；不支持时使用系统默认 Nagle 策略。
  }
}

/// 建立局域网 TCP 连接并设置统一超时与 Socket 选项。
Future<Socket> connectLanSocket(
  String host,
  int port, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final socket = await Socket.connect(host, port).timeout(timeout);
  configureLanSocket(socket);
  return socket;
}
