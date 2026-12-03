class ShareMessage {
  final String id;
  final bool mine;
  final DateTime time;
  final String type;
  final String? text;
  final String? fileName;
  final int? fileSize;
  final String? localPath;
  final double progress;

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
  });

  bool get isFile => type == 'file';

  ShareMessage copyWith({
    String? localPath,
    double? progress,
  }) {
    return ShareMessage(
      id: id,
      mine: mine,
      time: time,
      type: type,
      text: text,
      fileName: fileName,
      fileSize: fileSize,
      localPath: localPath ?? this.localPath,
      progress: progress ?? this.progress,
    );
  }
}
