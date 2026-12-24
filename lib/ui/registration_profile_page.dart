import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../account/account_controller.dart';
import '../account/api_client.dart';
import '../core/account_username.dart';
import '../core/adaptive_layout.dart';
import '../core/native_fallback.dart';
import 'echo_layout.dart';
import 'echo_ui.dart';

/// 注册流程专属的资料完善页。
///
/// 它不同于登录后使用的 [ProfileDetailPage]：注册完成后只收集首次设置的
/// 用户名、昵称和简介，不展示手机号/邮箱绑定、账号安全、退出登录等
/// 登录后资料管理功能。
class RegistrationProfilePage extends StatefulWidget {
  const RegistrationProfilePage({
    super.key,
    required this.initialUsername,
  });

  final String initialUsername;

  @override
  State<RegistrationProfilePage> createState() =>
      _RegistrationProfilePageState();
}

class _RegistrationProfilePageState extends State<RegistrationProfilePage> {
  late final TextEditingController _username =
      TextEditingController(text: widget.initialUsername);
  final TextEditingController _nickname = TextEditingController();
  final TextEditingController _bio = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _nickname.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final username = _username.text.trim();
    final nickname = _nickname.text.trim();
    final bio = _bio.text.trim();

    final usernameError = validateRegistrationUsername(username);
    if (usernameError != null) {
      setState(() => _error = usernameError);
      return;
    }
    if (nickname.length > 24) {
      setState(() => _error = '昵称不能超过 24 个字符');
      return;
    }
    if (bio.length > 20) {
      setState(() => _error = '个人简介不能超过 20 个字');
      return;
    }

    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final user = await AccountController.instance.completeRegistrationProfile(
        username: username,
        nickname: nickname,
        bio: bio,
      );
      if (!mounted) return;
      Navigator.of(context).pop(user);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MiuixScaffold(
      topBar: MiuixSmallTopAppBar(
        title: '完善账号资料',
        navigationIcon: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const EchoIcon(
            icon: Icons.arrow_back_outlined,
            size: EchoUiSpec.iconSizeCard,
          ),
        ),
      ),
      snackbarHost: NativeFallback.buildSnackbarHost(),
      content: (padding) => EchoResponsiveBody(
        scaffoldPadding: padding,
        constraints: BoxConstraints.tight(MediaQuery.sizeOf(context)),
        avoidKeyboard: true,
        child: SingleChildScrollView(
          physics: const EchoFitContentScrollPhysics(),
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
                  title: '设置你的账号资料',
                ),
                const SizedBox(height: EchoUiSpec.spaceSm),
                EchoText(
                  '这些信息会展示在你的个人资料中，之后仍可在登录后的个人资料页修改。',
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: EchoUiSpec.fontSizeCaption,
                ),
                const SizedBox(height: EchoUiSpec.spaceXl),
                MiuixTextField(
                  controller: _username,
                  keyboardType: TextInputType.text,
                  label: '用户名',
                  leadingIcon: const Padding(
                    padding: EdgeInsets.only(left: 12, right: 10),
                    child: EchoIcon(icon: Icons.alternate_email_outlined),
                  ),
                  singleLine: true,
                ),
                const SizedBox(height: EchoUiSpec.spaceXs),
                EchoText(
                  '3–24 位，可使用字母、数字、下划线和短横线。',
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: EchoUiSpec.fontSizeFootnote,
                ),
                const SizedBox(height: EchoUiSpec.spaceLg),
                MiuixTextField(
                  controller: _nickname,
                  keyboardType: TextInputType.name,
                  label: '昵称（可选）',
                  leadingIcon: const Padding(
                    padding: EdgeInsets.only(left: 12, right: 10),
                    child: EchoIcon(icon: Icons.badge_outlined),
                  ),
                  singleLine: true,
                ),
                const SizedBox(height: EchoUiSpec.spaceLg),
                MiuixTextField(
                  controller: _bio,
                  label: '个人简介（可选）',
                  leadingIcon: const Padding(
                    padding: EdgeInsets.only(left: 12, right: 10),
                    child: EchoIcon(icon: Icons.notes_outlined),
                  ),
                  minLines: 1,
                  maxLines: 2,
                ),
                if (_error != null) ...[
                  const SizedBox(height: EchoUiSpec.spaceMd),
                  EchoText(
                    _error!,
                    color: Theme.of(context).colorScheme.error,
                    fontSize: EchoUiSpec.fontSizeCaption,
                  ),
                ],
                const SizedBox(height: EchoUiSpec.spaceXl),
                SizedBox(
                  width: double.infinity,
                  child: EchoButton(
                    onPressed: _busy ? null : _save,
                    colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_busy) ...[
                          const SizedBox(
                            width: EchoUiSpec.iconSizeButton,
                            height: EchoUiSpec.iconSizeButton,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: EchoUiSpec.spaceSm),
                        ],
                        const EchoIcon(
                          icon: Icons.check_outlined,
                          size: EchoUiSpec.iconSizeButton,
                        ),
                        const SizedBox(width: EchoUiSpec.spaceSm),
                        EchoText(_busy ? '保存中…' : '完成设置'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
