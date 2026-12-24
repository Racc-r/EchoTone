import 'dart:math';

/// 校验注册完成页允许用户设置的用户名。
String? validateRegistrationUsername(String value) {
  final username = value.trim();
  if (username.length < 3 || username.length > 24) {
    return '用户名需为 3–24 位';
  }
  if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(username)) {
    return '用户名只能包含字母、数字、下划线和短横线';
  }
  return null;
}

/// 注册阶段还没有让用户填写用户名，而后端创建账号时会校验用户名。
/// 这里基于手机号/邮箱本地名生成一个合法、短且带随机后缀的临时用户名；
/// 用户仍可在注册成功后的独立完善资料页设置用户名、昵称和简介。
String buildTemporaryUsername(String identifier, {Random? random}) {
  final localPart = identifier.contains('@')
      ? identifier.split('@').first
      : identifier;
  var cleaned = localPart
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  if (cleaned.isEmpty) cleaned = 'user';
  if (cleaned.length > 12) cleaned = cleaned.substring(0, 12);

  final suffix = (random ?? Random.secure())
      .nextInt(0xFFFFFFFF)
      .toRadixString(16)
      .padLeft(8, '0');
  return 'u_${cleaned}_$suffix';
}
