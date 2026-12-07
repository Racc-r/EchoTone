/// 局域网分享会话中的聊天/文件消息模型。
class ShareMessage {
  final String id;
  final bool mine;
  final DateTime time;
  final String type; // text / file
  final String? text;
  final String? fileName;
  final int? fileSize;
  final String? localPath;
  final double progress;
  final bool blocked;
  final String? violationReason;

  ShareMessage({
    required this.id,
    required this.mine,
    required this.time,
    required this.type,
    this.text,
    this.fileName,
    this.fileSize,
    this.localPath,
    this.progress = 1,
    this.blocked = false,
    this.violationReason,
  });

  bool get isFile => type == 'file';

  ShareMessage copyWith({
    String? localPath,
    double? progress,
    bool? blocked,
    String? violationReason,
  }) {
    return ShareMessage(
      id: id,
      mine: mine,
      time: time,
      type: type,
      text: text,
      fileName: fileName,
      fileSize: fileSize,
      localPath: localPath,
      progress: progress ?? this.progress,
      blocked: blocked ?? this.blocked,
      violationReason: violationReason ?? this.violationReason,
    );
  }
}
