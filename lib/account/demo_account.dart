/// 离线测试账号定义。
///
/// 账号凭据由后端账号分支中的服务端种子数据与客户端 SDK 镜像维护；
/// 前端仅在这些固定测试账号登录时做本地匹配，不向后端发起登录请求。
class DemoAccount {
  const DemoAccount({
    required this.id,
    required this.username,
    required this.password,
    required this.nickname,
  });

  final String id;
  final String username;
  final String password;
  final String nickname;

  static const List<DemoAccount> accounts = [
    DemoAccount(
      id: 'demo-xiaorceshi',
      username: 'xiaorceshi',
      password: 'ceshi123',
      nickname: '小测试用户',
    ),
    DemoAccount(
      id: 'demo-wangxiceshi',
      username: 'wangxiceshi',
      password: 'ceshi123',
      nickname: '王测试用户',
    ),
    DemoAccount(
      id: 'demo-dajibenceshi',
      username: 'dajibenceshi',
      password: 'ceshi123',
      nickname: '大吉测试用户',
    ),
  ];
}
