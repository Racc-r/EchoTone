/// 清洗用户从邮件或短信中复制的验证码。
///
/// 后端验证码当前为 6 位数字；这里只处理复制过程中常见的空白和全角数字，
/// 不改变验证码本身的字符内容。
String normalizeVerificationCode(String input) {
  final fullWidthDigits = RegExp(r'[０-９]');
  final normalized = input.replaceAllMapped(fullWidthDigits, (match) {
    final code = match[0]!.codeUnitAt(0);
    return String.fromCharCode(code - 0xFEE0);
  });
  return normalized.replaceAll(RegExp(r'\s+'), '');
}
