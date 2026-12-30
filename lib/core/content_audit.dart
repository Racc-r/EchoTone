/// 局域网文件前端审核规则。远程文件审核由后端服务执行；所有用户使用同一套规则。
class LocalFileAudit {
  LocalFileAudit._();

  static const Set<String> videoExtensions = {
    'mp4',
    'mov',
    'mkv',
    'avi',
    'webm',
    'flv',
    'm4v',
  };

  static const List<String> blockedKeywords = [
    '赌博',
    '色情',
    '成人',
    '暴力',
    '违禁',
    '盗版',
    '破解',
    '黑客',
    '违禁品',
  ];

  static String? violationReason(String fileName, int size) {
    final blocked = blockedKeywords.any(fileName.contains);
    return blocked ? '该文件包含违规内容，已被拦截，无法发送。' : null;
  }

  static bool isVideo(String fileName) {
    final lower = fileName.toLowerCase();
    final dot = lower.lastIndexOf('.');
    final extension = dot < 0 ? '' : lower.substring(dot + 1);
    return videoExtensions.contains(extension);
  }
}
