/// 离线测试账号定义。只保存在前端本地，不写入后端数据库。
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
