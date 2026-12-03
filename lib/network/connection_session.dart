import 'lan_endpoint.dart';

class ConnectionSession {
  bool videoConnected = false;
  bool controlConnected = false;
  LanEndpoint? remote;

  bool get isConnected => videoConnected && controlConnected;

  void attach({required bool video, required bool control, LanEndpoint? remote}) {
    videoConnected = video;
    controlConnected = control;
    this.remote = remote;
  }

  void reset() {
    videoConnected = false;
    controlConnected = false;
    remote = null;
  }
}
