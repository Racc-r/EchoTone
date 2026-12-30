import 'lan_endpoint.dart';

/// 连接会话：视频帧通道与触控事件通道分开记录。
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

  void markControl(bool connected) {
    controlConnected = connected;
  }

  void reset() {
    videoConnected = false;
    controlConnected = false;
    screenConnected = false;
    remote = null;
  }
}
