import 'dart:math';

/// 注册阶段还没有让用户填写用户名，而后端创建账号时会校验用户名。
/// 这里基于手机号/邮箱本地名生成一个合法、短且带随机后缀的临时用户名；
/// 用户仍可在注册成功后的资料页修改昵称、简介，用户名修改能力由资料接口承载。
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
