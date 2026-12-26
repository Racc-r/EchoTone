import 'package:flutter/services.dart';

/// 已接收文件保存到系统下载目录后的结果。
class SavedReceivedFile {
  final String fileName;
  final String relativePath;
  final String? absolutePath;
  final String? uri;

  const SavedReceivedFile({
    required this.fileName,
    required this.relativePath,
    this.absolutePath,
    this.uri,
  });

  factory SavedReceivedFile.fromMap(Map<dynamic, dynamic> map) {
    return SavedReceivedFile(
      fileName: map['fileName'] as String? ?? '',
      relativePath: map['relativePath'] as String? ?? 'Download/EchoTone',
      absolutePath: map['absolutePath'] as String?,
      uri: map['uri'] as String?,
    );
  }
}

/// 把应用私有目录中已接收的文件导出到系统“下载”目录。
///
/// Android 10+ 使用 MediaStore.Downloads，不需要存储权限；Android 9 及以下
/// 写入公共 Download 目录，由上层在 [PlatformException.code] 为
/// `PERMISSION_DENIED` 时申请 WRITE_EXTERNAL_STORAGE。
class ReceivedFileService {
  static const MethodChannel _channel =
      MethodChannel('com.qikexing.echotone/files');

  const ReceivedFileService._();

  static ReceivedFileService get instance => const ReceivedFileService._();

  Future<SavedReceivedFile> saveToDownloads({
    required String sourcePath,
    required String fileName,
    String? mimeType,
  }) async {
    final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'saveToDownloads',
      {
        'sourcePath': sourcePath,
        'fileName': fileName,
        'mimeType': mimeType,
      },
    );
    if (result == null) {
      throw PlatformException(
        code: 'EMPTY_RESULT',
        message: '保存文件失败：系统未返回文件位置',
      );
    }
    return SavedReceivedFile.fromMap(result);
  }

  Future<bool> openDownloads() async {
    try {
      return await _channel.invokeMethod<bool>('openDownloads') ?? false;
    } on PlatformException {
      return false;
    }
  }
}
