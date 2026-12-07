import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../core/adaptive_layout.dart';
import 'echo_layout.dart';
import 'echo_ui.dart';

/// 会员档位：年度会员可远程上传文件，月度会员不可上传文件。
enum MembershipTier { none, monthly, annual }

/// 前端账号展示模型。账号、唯一 ID、资料与好友关系的持久化由后端仓库承载；
/// 这里只保留页面渲染所需的本地状态结构。
class EchoAccountProfile {
  const EchoAccountProfile({
    required this.username,
    required this.displayName,
    required this.userId,
    required this.bio,
    this.tier = MembershipTier.none,
  });

  final String username;
  final String displayName;
  final String userId;
  final String bio;
  final MembershipTier tier;

  EchoAccountProfile copyWith({
    String? username,
    String? displayName,
    String? userId,
    String? bio,
    MembershipTier? tier,
  }) {
    return EchoAccountProfile(
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      userId: userId ?? this.userId,
      bio: bio ?? this.bio,
      tier: tier ?? this.tier,
    );
  }
}

String _generateUserId() {
  final random = Random.secure();
  final buffer = StringBuffer('u_');
  const alphabet = '0123456789abcdef';
  for (var i = 0; i < 16; i++) {
    buffer.write(alphabet[random.nextInt(alphabet.length)]);
  }
  return buffer.toString();
}

/// 登录二级页：登录成功后留在“我的”页，由外层短暂展示加载状态。
class AccountLoginPage extends StatefulWidget {
  const AccountLoginPage({super.key});

  @override
  State<AccountLoginPage> createState() => _AccountLoginPageState();
}

class _AccountLoginPageState extends State<AccountLoginPage> {
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  bool _busy = false;
  String? _error;

  bool get _canSubmit =>
      _username.text.trim().isNotEmpty && _password.text.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _username.addListener(_refreshSubmitState);
    _password.addListener(_refreshSubmitState);
  }

  void _refreshSubmitState() {
    if (mounted) setState(() => _error = null);
  }

  @override
  void dispose() {
    _username.removeListener(_refreshSubmitState);
    _password.removeListener(_refreshSubmitState);
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final username = _username.text.trim();
    final password = _password.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _error = '请输入用户名和密码');
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    setState(() => _busy = false);
    Navigator.of(context).pop(
      EchoAccountProfile(
        username: username,
        displayName: username,
        userId: _generateUserId(),
        bio: '这个人很懒，还没有填写简介。',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MiuixScaffold(
      topBar: MiuixSmallTopAppBar(
        title: '账号登录',
        navigationIcon: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const EchoIcon(
            icon: Icons.arrow_back_outlined,
            size: EchoUiSpec.iconSizeCard,
          ),
        ),
      ),
      content: (padding) => EchoResponsiveBody(
        scaffoldPadding: padding,
        constraints: BoxConstraints.tight(MediaQuery.sizeOf(context)),
        child: SingleChildScrollView(
          padding: AdaptiveLayout.floatingNavScrollPadding(
            context,
            BoxConstraints.tight(MediaQuery.sizeOf(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EchoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const EchoCardHeader(
                      icon: Icons.account_circle_outlined,
                      title: '登录同频账号',
                      subtitle: '账号名与唯一用户 ID 由后端保存，页面只展示登录结果。',
                    ),
                    const SizedBox(height: EchoUiSpec.spaceLg),
                    MiuixTextField(
                      controller: _username,
                      keyboardType: TextInputType.name,
                      label: '用户名',
                      leadingIcon: const Padding(
                        padding: EdgeInsets.only(left: 12, right: 10),
                        child: EchoIcon(icon: Icons.person_outline),
                      ),
                      singleLine: true,
                    ),
                    const SizedBox(height: EchoUiSpec.spaceLg),
                    MiuixTextField(
                      controller: _password,
                      obscureText: true,
                      keyboardType: TextInputType.visiblePassword,
                      label: '密码',
                      leadingIcon: const Padding(
                        padding: EdgeInsets.only(left: 12, right: 10),
                        child: EchoIcon(icon: Icons.lock_outline),
                      ),
                      singleLine: true,
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: EchoUiSpec.spaceMd),
                      EchoText(
                        _error!,
                        color: Theme.of(context).colorScheme.error,
                        fontSize: EchoUiSpec.fontSizeCaption,
                      ),
                    ],
                    const SizedBox(height: EchoUiSpec.spaceLg),
                    SizedBox(
                      width: double.infinity,
                      child: EchoButton(
                        onPressed: _busy || !_canSubmit ? null : _login,
                        colors:
                            MiuixButtonDefaults.buttonColorsPrimary(context),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_busy) ...[
                              const SizedBox(
                                width: EchoUiSpec.iconSizeButton,
                                height: EchoUiSpec.iconSizeButton,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              ),
                              const SizedBox(width: EchoUiSpec.spaceSm),
                            ],
                            const EchoIcon(
                              icon: Icons.login_outlined,
                              size: EchoUiSpec.iconSizeButton,
                            ),
                            const SizedBox(width: EchoUiSpec.spaceSm),
                            EchoText(_busy ? '登录中…' : '登录'),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 个人资料 / 好友二级页，复用首页共享骨架与 Echo 卡片组件。
class ProfileDetailPage extends StatefulWidget {
  const ProfileDetailPage({
    super.key,
    required this.profile,
    this.initialSection = 0,
  });

  final EchoAccountProfile profile;
  final int initialSection;

  @override
  State<ProfileDetailPage> createState() => _ProfileDetailPageState();
}

class _ProfileDetailPageState extends State<ProfileDetailPage> {
  late EchoAccountProfile _profile = widget.profile;
  late final TextEditingController _nickname =
      TextEditingController(text: _profile.displayName);
  late final TextEditingController _bio =
      TextEditingController(text: _profile.bio);
  late int _sectionIndex = widget.initialSection;

  @override
  void dispose() {
    _nickname.dispose();
    _bio.dispose();
    super.dispose();
  }

  void _saveProfile() {
    setState(() {
      _profile = _profile.copyWith(
        displayName: _nickname.text.trim().isEmpty
            ? _profile.username
            : _nickname.text.trim(),
        bio: _bio.text.trim(),
      );
    });
    Navigator.of(context).pop(_profile);
  }

  @override
  Widget build(BuildContext context) {
    return MiuixScaffold(
      topBar: MiuixSmallTopAppBar(
        title: '个人资料',
        navigationIcon: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const EchoIcon(
            icon: Icons.arrow_back_outlined,
            size: EchoUiSpec.iconSizeCard,
          ),
        ),
      ),
      content: (padding) => EchoResponsiveBody(
        scaffoldPadding: padding,
        constraints: BoxConstraints.tight(MediaQuery.sizeOf(context)),
        child: EchoTabSection(
          tabs: const ['个人资料', '会员'],
          selectedIndex: _sectionIndex,
          onSelected: (index) => setState(() => _sectionIndex = index),
          child: IndexedStack(
            index: _sectionIndex,
            children: [
              SingleChildScrollView(
                padding: AdaptiveLayout.floatingNavScrollPadding(
                  context,
                  BoxConstraints.tight(MediaQuery.sizeOf(context)),
                ),
                child: EchoCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const EchoCardHeader(
                        icon: Icons.badge_outlined,
                        title: '基础资料',
                      ),
                      const SizedBox(height: EchoUiSpec.spaceLg),
                      MiuixTextField(
                        controller: _nickname,
                        keyboardType: TextInputType.name,
                        label: '昵称',
                        leadingIcon: const Padding(
                          padding: EdgeInsets.only(left: 12, right: 10),
                          child: EchoIcon(icon: Icons.badge_outlined),
                        ),
                        singleLine: true,
                      ),
                      const SizedBox(height: EchoUiSpec.spaceLg),
                      MiuixTextField(
                        controller: _bio,
                        label: '个人简介',
                        leadingIcon: const Padding(
                          padding: EdgeInsets.only(left: 12, right: 10),
                          child: EchoIcon(icon: Icons.notes_outlined),
                        ),
                      ),
                      const SizedBox(height: EchoUiSpec.spaceLg),
                      SizedBox(
                        width: double.infinity,
                        child: EchoButton(
                          onPressed: _saveProfile,
                          colors:
                              MiuixButtonDefaults.buttonColorsPrimary(context),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              EchoIcon(
                                icon: Icons.check_outlined,
                                size: EchoUiSpec.iconSizeButton,
                              ),
                              SizedBox(width: EchoUiSpec.spaceSm),
                              EchoText('保存资料'),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SingleChildScrollView(
                padding: AdaptiveLayout.floatingNavScrollPadding(
                  context,
                  BoxConstraints.tight(MediaQuery.sizeOf(context)),
                ),
                child: EchoCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EchoMemberPanel(tier: widget.profile.tier),
                      const SizedBox(height: EchoUiSpec.spaceMd),
                      const EchoEmptyState(
                        icon: Icons.workspace_premium_outlined,
                        title: '会员服务',
                        subtitle: '会员档位与支付流程由后端提供，当前版本先展示状态。',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 好友二级页：“我的”页保留独立入口，好友关系与远程连接验证由后端管理。
class FriendsPage extends StatelessWidget {
  const FriendsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return MiuixScaffold(
      topBar: MiuixSmallTopAppBar(
        title: '好友',
        navigationIcon: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const EchoIcon(
            icon: Icons.arrow_back_outlined,
            size: EchoUiSpec.iconSizeCard,
          ),
        ),
      ),
      content: (padding) => EchoResponsiveBody(
        scaffoldPadding: padding,
        constraints: BoxConstraints.tight(MediaQuery.sizeOf(context)),
        child: SingleChildScrollView(
          padding: AdaptiveLayout.floatingNavScrollPadding(
            context,
            BoxConstraints.tight(MediaQuery.sizeOf(context)),
          ),
          child: const EchoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EchoCardHeader(
                  icon: Icons.group_outlined,
                  title: '好友',
                ),
                SizedBox(height: EchoUiSpec.spaceLg),
                EchoEmptyState(
                  icon: Icons.group_outlined,
                  title: '暂无好友',
                  subtitle: '登录后可通过唯一用户 ID 添加好友。',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 账号卡片内的紧凑会员档位行。支付流程、订单和会员状态持久化属于后端；
/// 前端只展示当前档位，不展示说明文案。
class EchoMemberPanel extends StatelessWidget {
  const EchoMemberPanel({super.key, required this.tier});

  final MembershipTier tier;

  String get _tierLabel => switch (tier) {
        MembershipTier.annual => '年度会员',
        MembershipTier.monthly => '月度会员',
        MembershipTier.none => '普通用户',
      };

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    return Padding(
      padding: const EdgeInsets.only(top: EchoUiSpec.spaceMd),
      child: Row(
        children: [
          const EchoIcon(
            icon: Icons.workspace_premium_outlined,
            size: EchoUiSpec.iconSizeCard,
            selected: true,
          ),
          const SizedBox(width: EchoUiSpec.spaceMd),
          Expanded(
            child: Row(
              children: [
                const EchoText(
                  '会员',
                  fontWeight: EchoUiSpec.fontWeightTitle,
                ),
                const SizedBox(width: EchoUiSpec.spaceSm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: EchoUiSpec.spaceSm,
                    vertical: EchoUiSpec.spaceXs,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.12),
                    borderRadius:
                        BorderRadius.circular(EchoUiSpec.chipCornerRadius),
                  ),
                  child: EchoText(
                    _tierLabel,
                    color: colors.primary,
                    fontSize: EchoUiSpec.fontSizeCaption,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
