final RegExp _whitespace = RegExp(r'\s+');

/// 把用户从短信或邮件里复制的验证码整理成纯数字串。
///
/// 只抹掉空白并转换全角数字，验证码本身的内容保持不变。
String normalizeVerificationCode(String input) {
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    final fullWidth = rune >= 0xFF10 && rune <= 0xFF19;
    buffer.writeCharCode(fullWidth ? rune - 0xFEE0 : rune);
  }
  return buffer.toString().replaceAll(_whitespace, '');
}
