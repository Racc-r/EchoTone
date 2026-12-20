/// 离线测试账号定义。
///
/// 这些账号只保存在前端本地，登录时做本地匹配；不写入后端数据库，也不连接服务器账号管理流程。
class DemoAccount {
  const DemoAccount({
    required this.id,
    required this.username,
    required this.password,
    required this.nickname,
    required this.phone,
    required this.email,
  });

  final String id;
  final String username;
  final String password;
  final String nickname;
  final String phone;
  final String email;

  static const List<DemoAccount> accounts = [
    DemoAccount(
      id: 'demo-xiaorceshi',
      username: 'xiaorceshi',
      password: 'ceshi123',
      nickname: '小测试用户',
      phone: '12312312312',
      email: 'echotone@ceshi.com',
    ),
    DemoAccount(
      id: 'demo-wangxiceshi',
      username: 'wangxiceshi',
      password: 'ceshi123',
      nickname: '王测试用户',
      phone: '12312312312',
      email: 'echotone@ceshi.com',
    ),
    DemoAccount(
      id: 'demo-dajibenceshi',
      username: 'dajibenceshi',
      password: 'ceshi123',
      nickname: '大吉测试用户',
      phone: '12312312312',
      email: 'echotone@ceshi.com',
    ),
  ];
}
