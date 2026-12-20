import 'lan_endpoint.dart';

/// 连接会话：视频帧通道与触控事件通道分开。
///
/// [LanEndpoint] 负责底层 TCP Socket；本会话只记录两条通道的连接状态与对端信息。
/// 控制通道由独立的 `ControlSession` 承载；这里记录其连接状态，供界面判断
/// “投屏已就绪且触控通道在线”。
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

  /// 标记控制通道在线状态；不影响视频通道。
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
