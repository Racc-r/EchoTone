import 'lan_endpoint.dart';

/// 连接会话：视频帧通道与触控事件通道分开。
///
/// [LanEndpoint] 负责底层 TCP Socket；本会话只记录两条通道的连接状态与对端信息。
class ConnectionSession {
  bool videoConnected = false;
  bool controlConnected = false;
  bool screenConnected = false;
  LanEndpoint? remote;

  bool get isConnected => videoConnected && controlConnected;

  void attach({
    required bool video,
    required bool control,
    bool screen = false,
    LanEndpoint? remote,
  }) {
    videoConnected = video;
    controlConnected = control;
    screenConnected = screen;
    this.remote = remote;
  }

  void reset() {
    videoConnected = false;
    controlConnected = false;
    screenConnected = false;
    remote = null;
  }
}
