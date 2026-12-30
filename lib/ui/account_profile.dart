import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../account/account_controller.dart';
import '../account/api_client.dart';
import '../core/account_username.dart';
import '../core/adaptive_layout.dart';
import '../core/native_fallback.dart';
import '../core/verification_code.dart';
import 'agreement_page.dart';
import 'echo_layout.dart';
import 'echo_symbol_icons.dart';
import 'echo_ui.dart';
import 'registration_profile_page.dart';

/// 手机号或邮箱格式校验；后端账号标识以该格式预留。
bool isValidAccountIdentifier(String value) {
  final email = RegExp(r'^[\w.+-]+@[\w-]+(?:\.[\w.-]+)+$');
  final phone = RegExp(r'^1[3-9]\d{9}$');
  return email.hasMatch(value) || phone.hasMatch(value);
}

/// 注册账号 / 验证码修改密码共用同一页面结构。
enum AuthPageMode { register, changePassword }

/// 前端账号展示模型。账号、唯一 ID、资料与好友关系的持久化由后端仓库承载；
/// 这里只保留页面渲染所需的本地状态结构。
class EchoAccountProfile {
  const EchoAccountProfile({
    required this.username,
    required this.displayName,
    required this.userId,
    required this.bio,
    required this.phone,
    required this.email,
  });

  final String username;
  final String displayName;
  final String userId;
  final String bio;
  final String phone;
  final String email;

  factory EchoAccountProfile.fromUser(AccountUser user) => EchoAccountProfile(
        username: user.username,
        displayName: user.nickname.trim().isNotEmpty
            ? user.nickname
            : (user.username.trim().isNotEmpty ? user.username : 'EchoTone 用户'),
        userId: user.id,
        bio: user.bio.trim().isNotEmpty ? user.bio : '这个人很懒，还没有填写简介。',
        phone: user.phone,
        email: user.email,
      );

  EchoAccountProfile copyWith({
    String? username,
    String? displayName,
    String? userId,
    String? bio,
    String? phone,
    String? email,
  }) {
    return EchoAccountProfile(
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      userId: userId ?? this.userId,
      bio: bio ?? this.bio,
      phone: phone ?? this.phone,
      email: email ?? this.email,
    );
  }
}

/// 协议同意勾选行：勾选框 + 可点击的协议正文入口。
///
/// [requireConsent] 为 true 时（注册流程），首次勾选需进入协议页，在底部点击
/// “我已完整阅读并同意”后自动勾选；[readOnce] 表示本次会话内已完整读过协议，
/// 取消勾选后可直接再次勾选，无需重新进入协议页。
class _AgreementConsentRow extends StatefulWidget {
  const _AgreementConsentRow({
    required this.consent,
    required this.onChanged,
    this.onAgreed,
    this.requireConsent = false,
    this.readOnce = false,
  });

  final bool consent;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onAgreed;
  final bool requireConsent;
  final bool readOnce;

  @override
  State<_AgreementConsentRow> createState() => _AgreementConsentRowState();
}

class _AgreementConsentRowState extends State<_AgreementConsentRow> {
  Future<void> _openAgreement() async {
    final agreed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        settings: const RouteSettings(name: 'AgreementPage'),
        builder: (context) =>
            AgreementPage(requireConsent: widget.requireConsent),
      ),
    );
    if (agreed == true && mounted) {
      widget.onAgreed?.call();
      widget.onChanged(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MiuixCheckbox(
          value: widget.consent,
          onChanged: (value) {
            if (!widget.requireConsent || widget.readOnce) {
              widget.onChanged(value == true);
            } else {
              _openAgreement();
            }
          },
        ),
        const SizedBox(width: EchoUiSpec.spaceSm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const EchoText('我已阅读并同意'),
                  GestureDetector(
                    onTap: _openAgreement,
                    child: EchoText(
                      '《EchoTone用户注册协议》',
                      color: colors.primary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 登录二级页：登录成功后留在“我的”页，由外层短暂展示加载状态。
class AccountLoginPage extends StatefulWidget {
  const AccountLoginPage({super.key});

  @override
  State<AccountLoginPage> createState() => _AccountLoginPageState();
}

class _AccountLoginPageState extends State<AccountLoginPage>
    with SingleTickerProviderStateMixin {
  final TextEditingController _identifier = TextEditingController();
  final TextEditingController _code = TextEditingController();
  final TextEditingController _password = TextEditingController();
  late final AnimationController _switchIconController;
  late final CurvedAnimation _switchRotation;
  Timer? _codeTimer;
  Timer? _switchTimer;
  int _countdown = 0;
  bool _busy = false;
  bool _consent = false;
  bool _usePassword = false;
  bool _switchToCode = false;
  bool _switching = false;
  bool _obscurePassword = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _switchIconController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
    _switchRotation = CurvedAnimation(
      parent: _switchIconController,
      curve: Curves.easeInOutCubic,
    );
    _identifier.addListener(_refreshSubmitState);
    _code.addListener(_refreshSubmitState);
    _password.addListener(_refreshSubmitState);
    _loadConsent();
  }

  void _toggleMode() {
    if (_switching) return;
    final switchToCode = !_usePassword;
    setState(() {
      _usePassword = !_usePassword;
      _switchToCode = switchToCode;
      _error = null;
      _switching = true;
    });
    _switchIconController.forward(from: 0);
    _switchTimer?.cancel();
    _switchTimer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _switching = false);
    });
  }

  Future<void> _loadConsent() async {
    final agreed = await AgreementConsentStore.loadConsent();
    if (mounted) setState(() => _consent = agreed);
  }

  void _refreshSubmitState() {
    if (mounted) setState(() => _error = null);
  }

  @override
  void dispose() {
    _codeTimer?.cancel();
    _switchTimer?.cancel();
    _switchRotation.dispose();
    _switchIconController.dispose();
    _identifier.removeListener(_refreshSubmitState);
    _code.removeListener(_refreshSubmitState);
    _password.removeListener(_refreshSubmitState);
    _identifier.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _canSubmit {
    final identifier = _identifier.text.trim();
    if (_usePassword) {
      return identifier.isNotEmpty &&
          _password.text.isNotEmpty &&
          _consent &&
          !_busy;
    }
    return isValidAccountIdentifier(identifier) &&
        normalizeVerificationCode(_code.text).isNotEmpty &&
        _consent &&
        !_busy;
  }

  void _startCountdown() {
    _countdown = 60;
    _codeTimer?.cancel();
    _codeTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _countdown--);
      if (_countdown <= 0) timer.cancel();
    });
  }

  Future<void> _sendCode() async {
    final identifier = _identifier.text.trim();
    if (!isValidAccountIdentifier(identifier)) {
      setState(() => _error = '请输入正确的手机号或邮箱');
      return;
    }
    setState(() => _error = null);
    try {
      await AccountController.instance.sendVerificationCode(
        identifier: identifier,
        purpose: 'login',
      );
      _startCountdown();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _login() async {
    final identifier = _identifier.text.trim();
    final code = normalizeVerificationCode(_code.text);
    String? password;
    if (_usePassword) {
      password = _password.text;
      if (identifier.isEmpty) {
        setState(() => _error = '请输入用户名');
        return;
      }
      if (password.isEmpty) {
        setState(() => _error = '请输入密码');
        return;
      }
    } else {
      if (!isValidAccountIdentifier(identifier)) {
        setState(() => _error = '请输入正确的手机号或邮箱');
        return;
      }
      if (code.isEmpty) {
        setState(() => _error = '请输入收到的验证码');
        return;
      }
    }
    if (!_consent) {
      setState(() => _error = '请先阅读并同意用户注册协议');
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      await AccountController.instance.login(
        identifier: identifier,
        verificationCode: _usePassword ? '' : code,
        password: password,
      );
      final user = AccountController.instance.user;
      if (!mounted || user == null) return;
      await AgreementConsentStore.saveConsent(true);
      if (!mounted) return;
      Navigator.of(context).pop<EchoAccountProfile>(
        EchoAccountProfile.fromUser(user),
      );
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openRegister() {
    Navigator.of(context)
        .push<EchoAccountProfile>(
      MaterialPageRoute<EchoAccountProfile>(
        settings: const RouteSettings(name: 'AccountRegisterPage'),
        builder: (context) => const AccountRegisterPage(),
      ),
    )
        .then((result) {
      if (result != null && mounted) Navigator.of(context).pop(result);
    });
  }

  @override
  Widget build(BuildContext context) {
    return MiuixScaffold(
      snackbarHost: NativeFallback.buildSnackbarHost(),
      topBar: MiuixSmallTopAppBar(
        title: '账号登录',
        navigationIcon: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const EchoIcon(
            icon: Icons.chevron_left,
            size: EchoUiSpec.iconSizeCard,
          ),
        ),
      ),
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EchoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                          Container(
                            width: EchoUiSpec.leadingBoxSize,
                            height: EchoUiSpec.leadingBoxSize,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: MiuixTheme.of(context)
                                  .colors
                                  .surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(
                                  EchoUiSpec.chipCornerRadius),
                            ),
                            child: EchoIcon(
                              icon: Icons.account_circle_outlined,
                              vectorOverride: EchoSymbolIcons.contactsCircle,
                              size: EchoUiSpec.iconSizeCard,
                              selected: true,
                            ),
                          ),
                          const SizedBox(width: EchoUiSpec.spaceMd),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const EchoText(
                                  '登录 EchoTone 账号',
                                  fontSize: EchoUiSpec.fontSizeBody,
                                  fontWeight: EchoUiSpec.fontWeightTitle,
                                ),
                                const SizedBox(height: EchoUiSpec.spaceXs),
                                EchoButton(
                                  onPressed: _switching ? null : _toggleMode,
                                  compact: true,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      AnimatedBuilder(
                                        animation: _switchIconController,
                                        builder: (context, child) {
                                          final direction =
                                              _switchToCode ? -1.0 : 1.0;
                                          return Transform.rotate(
                                            angle: direction *
                                                _switchRotation.value *
                                                math.pi,
                                            child: child,
                                          );
                                        },
                                        child: const EchoIcon(
                                          icon: Icons.swap_horiz_outlined,
                                          size: EchoUiSpec.iconSizeButton,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      EchoText(
                                        _usePassword ? '切换验证码登录' : '切换密码登录',
                                        color: MiuixTheme.of(context)
                                            .colors
                                            .onSurfaceVariantSummary,
                                        fontSize: EchoUiSpec.fontSizeCaption,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: EchoUiSpec.spaceLg),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 500),
                      transitionBuilder: (child, animation) {
                        final entering = child.key ==
                            ValueKey(
                                _usePassword ? 'login-password' : 'login-code');
                        if (entering) {
                          final enter = CurvedAnimation(
                            parent: animation,
                            curve: const Interval(0.45, 1.0,
                                curve: Curves.easeOut),
                          );
                          return FadeTransition(
                            opacity: enter,
                            child: ScaleTransition(
                              scale: Tween<double>(begin: 1.15, end: 1.0)
                                  .animate(enter),
                              child: child,
                            ),
                          );
                        }
                        final exit = CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeIn,
                        );
                        return AnimatedBuilder(
                          animation: exit,
                          builder: (context, _) => Transform.translate(
                            offset: Offset(0, -84 * (1 - exit.value)),
                            child: FadeTransition(opacity: exit, child: child),
                          ),
                        );
                      },
                      child: _usePassword
                          ? Column(
                              key: const ValueKey('login-password'),
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                MiuixTextField(
                                  controller: _identifier,
                                  keyboardType: TextInputType.text,
                                  label: '用户名',
                                  leadingIcon: const Padding(
                                    padding:
                                        EdgeInsets.only(left: 12, right: 10),
                                    child: EchoIcon(icon: Icons.person_outline),
                                  ),
                                  singleLine: true,
                                ),
                                const SizedBox(height: EchoUiSpec.spaceLg),
                                MiuixTextField(
                                  controller: _password,
                                  obscureText: _obscurePassword,
                                  keyboardType: TextInputType.visiblePassword,
                                  label: '密码',
                                  leadingIcon: const Padding(
                                    padding:
                                        EdgeInsets.only(left: 12, right: 10),
                                    child: EchoIcon(icon: Icons.lock_outline),
                                  ),
                                  trailingIcon: Padding(
                                    padding: const EdgeInsets.only(right: 12),
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => setState(() =>
                                          _obscurePassword = !_obscurePassword),
                                      child: EchoIcon(
                                        icon: _obscurePassword
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined,
                                        size: EchoUiSpec.iconSizeCard,
                                      ),
                                    ),
                                  ),
                                  singleLine: true,
                                ),
                              ],
                            )
                          : Column(
                              key: const ValueKey('login-code'),
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                MiuixTextField(
                                  controller: _identifier,
                                  keyboardType: TextInputType.emailAddress,
                                  label: '手机号 / 邮箱',
                                  leadingIcon: const Padding(
                                    padding:
                                        EdgeInsets.only(left: 12, right: 10),
                                    child: EchoIcon(
                                        icon: Icons.alternate_email_outlined),
                                  ),
                                  singleLine: true,
                                ),
                                const SizedBox(height: EchoUiSpec.spaceLg),
                                Row(
                                  children: [
                                    Expanded(
                                      child: MiuixTextField(
                                        controller: _code,
                                        keyboardType: TextInputType.number,
                                        label: '验证码',
                                        leadingIcon: const Padding(
                                          padding: EdgeInsets.only(
                                              left: 12, right: 10),
                                          child: EchoIcon(
                                              icon: Icons.sms_outlined),
                                        ),
                                        singleLine: true,
                                      ),
                                    ),
                                    const SizedBox(width: EchoUiSpec.spaceSm),
                                    EchoButton(
                                      onPressed:
                                          _countdown > 0 ? null : _sendCode,
                                      child: EchoText(
                                        _countdown > 0
                                            ? '${_countdown}s 后重发'
                                            : '获取验证码',
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(height: EchoUiSpec.spaceLg),
                    _AgreementConsentRow(
                      consent: _consent,
                      onChanged: (value) => setState(() {
                        _consent = value;
                        _error = null;
                      }),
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
                        onPressed: _canSubmit ? _login : null,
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
                            EchoText(_busy ? '登录中…' : '登录账号'),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: EchoUiSpec.spaceMd),
                    SizedBox(
                      width: double.infinity,
                      child: EchoButton(
                        onPressed: _busy ? null : _openRegister,
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            EchoIcon(
                              icon: Icons.person_add_outlined,
                              size: EchoUiSpec.iconSizeButton,
                            ),
                            SizedBox(width: EchoUiSpec.spaceSm),
                            EchoText('注册账号'),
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

/// 注册二级页；修改密码复用同一表单结构，仅替换标题、密码文案与提交接口。
class AccountRegisterPage extends StatefulWidget {
  const AccountRegisterPage({
    super.key,
    this.mode = AuthPageMode.register,
  });

  final AuthPageMode mode;

  @override
  State<AccountRegisterPage> createState() => _AccountRegisterPageState();
}

class _AccountRegisterPageState extends State<AccountRegisterPage>
    with WidgetsBindingObserver {
  final TextEditingController _identifier = TextEditingController();
  final TextEditingController _code = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirmPassword = TextEditingController();
  final FocusNode _confirmFocusNode = FocusNode();
  Timer? _codeTimer;
  Timer? _confirmTimer;
  int _countdown = 0;
  bool _busy = false;
  bool _consent = false;
  bool _agreementRead = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  String? _error;

  bool get _isChangePassword => widget.mode == AuthPageMode.changePassword;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _identifier.addListener(_onCredentialChanged);
    _code.addListener(_onCredentialChanged);
    _password.addListener(_onCredentialChanged);
    _confirmPassword.addListener(_onCredentialChanged);
    _loadConsent();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted && state != AppLifecycleState.resumed) {
      setState(() => _agreementRead = false);
    }
  }

  Future<void> _loadConsent() async {
    final agreed = await AgreementConsentStore.loadConsent();
    if (mounted) setState(() => _consent = agreed);
  }

  void _refreshSubmitState() {
    if (mounted) setState(() => _error = null);
  }

  void _onCredentialChanged() {
    _refreshSubmitState();
    _scheduleConfirmCheck();
  }

  void _scheduleConfirmCheck() {
    _confirmTimer?.cancel();
    _confirmTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted) return;
      final confirm = _confirmPassword.text;
      if (confirm.isEmpty) {
        if (_error != null && _confirmFieldError) setState(() => _error = null);
        return;
      }
      if (confirm != _password.text) {
        setState(() => _error = '确认密码需与密码处填写内容一致');
        final primaryFocus = FocusManager.instance.primaryFocus;
        if (primaryFocus == null || primaryFocus == _confirmFocusNode) {
          _confirmFocusNode.requestFocus();
        }
      } else if (_error != null && _confirmFieldError) {
        setState(() => _error = null);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _codeTimer?.cancel();
    _confirmTimer?.cancel();
    _confirmFocusNode.dispose();
    _identifier.removeListener(_onCredentialChanged);
    _code.removeListener(_onCredentialChanged);
    _password.removeListener(_onCredentialChanged);
    _confirmPassword.removeListener(_onCredentialChanged);
    _identifier.dispose();
    _code.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      isValidAccountIdentifier(_identifier.text.trim()) &&
      normalizeVerificationCode(_code.text).isNotEmpty &&
      _password.text.isNotEmpty &&
      _confirmPassword.text == _password.text &&
      (!_isChangePassword && _consent) &&
      !_busy;

  bool get _identifierFieldError => _error != null && _error!.contains('手机号');

  bool get _codeFieldError => _error != null && _error!.contains('验证码');

  bool get _passwordFieldError => _error != null && _error!.contains('8–72');

  bool get _confirmFieldError =>
      _error != null && (_error!.contains('不一致') || _error!.contains('确认密码需'));

  /// 未映射到具体输入框的服务端/网络错误，例如设备绑定、账号状态、资料读取等。
  String? get _genericFormError {
    final error = _error;
    if (error == null || error.isEmpty) return null;
    if (_identifierFieldError ||
        _codeFieldError ||
        _passwordFieldError ||
        _confirmFieldError ||
        error.contains('协议')) {
      return null;
    }
    return error;
  }

  void _startCountdown() {
    _countdown = 60;
    _codeTimer?.cancel();
    _codeTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _countdown--);
      if (_countdown <= 0) timer.cancel();
    });
  }

  Future<void> _sendCode() async {
    final identifier = _identifier.text.trim();
    if (!isValidAccountIdentifier(identifier)) {
      setState(() => _error = '请输入正确的手机号或邮箱');
      return;
    }
    setState(() => _error = null);
    try {
      await AccountController.instance.sendVerificationCode(
        identifier: identifier,
        purpose: _isChangePassword ? 'reset-password' : 'register',
      );
      _startCountdown();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  /// 注册前的单按钮确认框：仅一个确认按钮，返回 `true` 表示继续提交；
  /// 未点按钮关闭则返回 `null`，调用方不得继续注册。
  Future<bool?> _confirmBindingImmutable() {
    return showEchoAlertDialog<bool>(
      context,
      title: '确认绑定无误',
      message: echoBindImmutableNotice,
      actionText: '确认手机号/邮箱绑定无误',
      icon: Icons.link_outlined,
      barrierDismissible: false,
      result: true,
    );
  }

  Future<void> _submit() async {
    final identifier = _identifier.text.trim();
    final code = normalizeVerificationCode(_code.text);
    final password = _password.text;
    final confirmPassword = _confirmPassword.text;
    if (!isValidAccountIdentifier(identifier)) {
      setState(() => _error = '请输入正确的手机号或邮箱');
      return;
    }
    if (code.isEmpty) {
      setState(() => _error = '请输入收到的验证码');
      return;
    }
    if (password.length < 8 || password.length > 72) {
      setState(() => _error = '新密码需为 8–72 位');
      return;
    }
    if (confirmPassword != password) {
      setState(() => _error = '确认密码需与密码处填写内容一致');
      _confirmFocusNode.requestFocus();
      return;
    }
    if (!_isChangePassword && !_consent) {
      setState(() => _error = '请先阅读并同意用户注册协议');
      return;
    }
    if (!_isChangePassword) {
      // 注册提交前的单按钮确认：仅确认绑定信息无误后才继续原注册流程；
      // 弹窗关闭（未点按钮）即取消，不提交。
      final confirmed = await _confirmBindingImmutable();
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      if (_isChangePassword) {
        await AccountController.instance.resetPassword(
          identifier: identifier,
          verificationCode: code,
          newPassword: password,
        );
        if (!mounted) return;
        Navigator.of(context).pop();
        return;
      }
      await AccountController.instance.register(
        identifier: identifier,
        verificationCode: code,
        password: password,
        username: buildTemporaryUsername(identifier),
        nickname: '',
        bio: '',
      );
      var user = AccountController.instance.user;
      if (user == null && AccountController.instance.token != null) {
        await AccountController.instance.fetchCurrentUser();
        user = AccountController.instance.user;
      }
      if (!mounted) return;
      if (user == null) {
        setState(() {
          _error = '注册请求已完成，但本地账号资料读取失败。请改用手机号/邮箱和密码登录，或稍后重试。';
        });
        return;
      }
      final registeredUser = user;
      await AgreementConsentStore.saveConsent(true);
      if (!mounted) return;
      await Navigator.of(context).push<AccountUser>(
        MaterialPageRoute<AccountUser>(
          settings: const RouteSettings(name: 'RegistrationProfilePage'),
          builder: (context) => RegistrationProfilePage(
            initialUsername: registeredUser.username,
          ),
        ),
      );
      if (!mounted) return;
      final completedUser = AccountController.instance.user ?? registeredUser;
      Navigator.of(context).pop(EchoAccountProfile.fromUser(completedUser));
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
        title: _isChangePassword ? '修改密码' : '注册账号',
        navigationIcon: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const EchoIcon(
            icon: Icons.chevron_left,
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
                EchoCardHeader(
                  icon: _isChangePassword
                      ? Icons.lock_outline
                      : Icons.person_add_outlined,
                  title: _isChangePassword ? '设置新密码' : '注册EchoTone账号',
                  subtitle: _isChangePassword
                      ? null
                      : '请注册账号并登录以正常使用EchoTone',
                ),
                const SizedBox(height: EchoUiSpec.spaceLg),
                MiuixTextField(
                  controller: _identifier,
                  keyboardType: TextInputType.emailAddress,
                  label: '手机号 / 邮箱',
                  leadingIcon: const Padding(
                    padding: EdgeInsets.only(left: 12, right: 10),
                    child: EchoIcon(icon: Icons.alternate_email_outlined),
                  ),
                  singleLine: true,
                ),
                if (_identifierFieldError) ...[
                  const SizedBox(height: EchoUiSpec.spaceSm),
                  EchoText(
                    _error!,
                    color: Theme.of(context).colorScheme.error,
                    fontSize: EchoUiSpec.fontSizeCaption,
                  ),
                ],
                const SizedBox(height: EchoUiSpec.spaceLg),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          MiuixTextField(
                            controller: _code,
                            keyboardType: TextInputType.number,
                            label: '验证码',
                            leadingIcon: const Padding(
                              padding: EdgeInsets.only(left: 12, right: 10),
                              child: EchoIcon(icon: Icons.sms_outlined),
                            ),
                            singleLine: true,
                          ),
                          if (_codeFieldError) ...[
                            const SizedBox(height: EchoUiSpec.spaceSm),
                            EchoText(
                              _error!,
                              color: Theme.of(context).colorScheme.error,
                              fontSize: EchoUiSpec.fontSizeCaption,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: EchoUiSpec.spaceSm),
                    EchoButton(
                      onPressed: _countdown > 0 ? null : _sendCode,
                      child: EchoText(
                        _countdown > 0 ? '${_countdown}s 后重发' : '获取验证码',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: EchoUiSpec.spaceLg),
                MiuixTextField(
                  controller: _password,
                  obscureText: _obscurePassword,
                  keyboardType: TextInputType.visiblePassword,
                  label: _isChangePassword ? '填写新密码' : '密码',
                  leadingIcon: const Padding(
                    padding: EdgeInsets.only(left: 12, right: 10),
                    child: EchoIcon(icon: Icons.lock_outline),
                  ),
                  trailingIcon: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                      child: EchoIcon(
                        icon: _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: EchoUiSpec.iconSizeCard,
                      ),
                    ),
                  ),
                  singleLine: true,
                ),
                if (_passwordFieldError) ...[
                  const SizedBox(height: EchoUiSpec.spaceSm),
                  EchoText(
                    _error!,
                    color: Theme.of(context).colorScheme.error,
                    fontSize: EchoUiSpec.fontSizeCaption,
                  ),
                ],
                const SizedBox(height: EchoUiSpec.spaceLg),
                MiuixTextField(
                  controller: _confirmPassword,
                  focusNode: _confirmFocusNode,
                  obscureText: _obscureConfirm,
                  keyboardType: TextInputType.visiblePassword,
                  label: _isChangePassword ? '确认新密码' : '确认密码',
                  leadingIcon: const Padding(
                    padding: EdgeInsets.only(left: 12, right: 10),
                    child: EchoIcon(icon: Icons.lock_outline),
                  ),
                  trailingIcon: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () =>
                          setState(() => _obscureConfirm = !_obscureConfirm),
                      child: EchoIcon(
                        icon: _obscureConfirm
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: EchoUiSpec.iconSizeCard,
                      ),
                    ),
                  ),
                  singleLine: true,
                ),
                if (_confirmFieldError) ...[
                  const SizedBox(height: EchoUiSpec.spaceSm),
                  EchoText(
                    _error!,
                    color: Theme.of(context).colorScheme.error,
                    fontSize: EchoUiSpec.fontSizeCaption,
                  ),
                ],
                if (!_isChangePassword) ...[
                  const SizedBox(height: EchoUiSpec.spaceLg),
                  _AgreementConsentRow(
                    consent: _consent,
                    requireConsent: true,
                    readOnce: _agreementRead,
                    onAgreed: () => setState(() => _agreementRead = true),
                    onChanged: (value) => setState(() {
                      _consent = value;
                      _error = null;
                    }),
                  ),
                  if (_error != null && _error!.contains('协议')) ...[
                    const SizedBox(height: EchoUiSpec.spaceMd),
                    EchoText(
                      _error!,
                      color: Theme.of(context).colorScheme.error,
                      fontSize: EchoUiSpec.fontSizeCaption,
                    ),
                  ],
                ],
                if (_genericFormError != null) ...[
                  const SizedBox(height: EchoUiSpec.spaceMd),
                  EchoText(
                    _genericFormError!,
                    color: Theme.of(context).colorScheme.error,
                    fontSize: EchoUiSpec.fontSizeCaption,
                  ),
                ],
                const SizedBox(height: EchoUiSpec.spaceLg),
                SizedBox(
                  width: double.infinity,
                  child: EchoButton(
                    onPressed: _canSubmit ? _submit : null,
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
                        EchoText(_busy
                            ? (_isChangePassword ? '修改中…' : '注册中…')
                            : (_isChangePassword ? '确认修改' : '注册账号')),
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

String _maskMobilePhone(String phone) {
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  if (digits.length != 11) return phone;
  return '${digits.substring(0, 3)}****${digits.substring(7)}';
}

/// 个人信息二级页：“个人资料”与“账号信息”两个标签。
class ProfileDetailPage extends StatefulWidget {
  const ProfileDetailPage({
    super.key,
    required this.profile,
  });

  final EchoAccountProfile profile;

  @override
  State<ProfileDetailPage> createState() => _ProfileDetailPageState();
}

class _ProfileDetailPageState extends State<ProfileDetailPage> {
  late EchoAccountProfile _profile = widget.profile;
  late final TextEditingController _nickname =
      TextEditingController(text: _profile.displayName);
  late final TextEditingController _username =
      TextEditingController(text: _profile.username);
  late final TextEditingController _phone =
      TextEditingController(text: _maskMobilePhone(_profile.phone));
  late final TextEditingController _email =
      TextEditingController(text: _profile.email);
  late final TextEditingController _bio = TextEditingController(
    text: _profile.bio == '这个人很懒，还没有填写简介。' ? '' : _profile.bio,
  );
  bool _agreed = false;
  bool _busy = false;
  int _tabIndex = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadConsent();
    _bio.addListener(() {
      if (_bio.text.length > 20) {
        final truncated = _bio.text.substring(0, 20);
        _bio.value = TextEditingValue(
          text: truncated,
          selection: TextSelection.collapsed(offset: truncated.length),
        );
      }
    });
  }

  Future<void> _loadConsent() async {
    final agreed = await AgreementConsentStore.loadConsent();
    if (mounted) setState(() => _agreed = agreed);
  }

  @override
  void dispose() {
    _nickname.dispose();
    _username.dispose();
    _phone.dispose();
    _email.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    final username = _username.text.trim();
    final nickname = _nickname.text.trim();
    final bio = _bio.text.trim();
    if (username.isEmpty) {
      setState(() => _error = '请输入用户名');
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
      final refreshed = await AccountController.instance.updateProfile(
        username: username,
        nickname: nickname,
        bio: bio,
      );
      if (!mounted) return;
      final updated = refreshed != null
          ? EchoAccountProfile.fromUser(refreshed)
          : _profile.copyWith(
              username: username,
              displayName: nickname.isEmpty ? username : nickname,
              bio: bio,
            );
      _profile = updated;
      Navigator.of(context).pop(updated);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revokeConsent() async {
    final confirmed = await showEchoConfirmDialog(
      context,
      title: '撤销同意注册协议',
      message: '请确认是否撤销同意注册协议，撤销后功能将无法使用。撤销后将自动注销账号。',
      confirmText: '是',
      cancelText: '否',
    );
    if (confirmed != true || !mounted) return;

    // 必须先完成服务端注销；只有成功后才能清除协议同意状态和本机会话。
    // 否则网络失败时会出现“本地已退出、服务端账号仍存在”的假注销。
    try {
      await AccountController.instance.deleteAccount();
      if (!mounted) return;
      await AgreementConsentStore.saveConsent(false);
      if (!mounted) return;
      unawaited(NativeFallback.showMessage('您已成功注销，当前暂不支持账号恢复'));
      if (!mounted) return;
      Navigator.of(context).pop();
    } on ApiException catch (error) {
      if (mounted) {
        unawaited(NativeFallback.showMessage('注销失败：${error.message}'));
      }
    } catch (error) {
      if (mounted) {
        unawaited(NativeFallback.showMessage('注销失败：$error'));
      }
    }
  }

  void _openChangePassword() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'ChangePasswordPage'),
        builder: (context) =>
            const AccountRegisterPage(mode: AuthPageMode.changePassword),
      ),
    );
  }

  Future<void> _logout() async {
    final confirmed = await showEchoConfirmDialog(
      context,
      title: '退出登录',
      message: '请确认是否退出登录，退出后功能将无法使用',
      confirmText: '是',
      cancelText: '否',
    );
    if (confirmed != true || !mounted) return;
    await AccountController.instance.logout();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _openBindGuide(String label) async {
    // 真正执行绑定动作前先做不可换绑确认；保留取消路径，取消后不进入绑定流程。
    final confirmed = await showEchoConfirmDialog(
      context,
      title: '注意',
      message: echoBindImmutableNotice,
      confirmText: '确定',
      cancelText: '取消',
    );
    if (confirmed != true || !mounted) return;
    unawaited(NativeFallback.showMessage('$label绑定功能将在后续版本开放'));
  }

  Widget _buildContactField({
    required String label,
    required IconData icon,
    required TextEditingController controller,
    required bool bound,
    required VoidCallback onBind,
  }) {
    return MiuixTextField(
      controller: bound ? controller : null,
      enabled: false,
      label: label,
      useLabelAsPlaceholder: !bound,
      leadingIcon: Padding(
        padding: const EdgeInsets.only(left: 12, right: 10),
        child: EchoIcon(icon: icon),
      ),
      trailingIcon: bound
          ? null
          : Padding(
              padding: const EdgeInsets.only(right: EchoUiSpec.spaceSm),
              child: EchoButton(
                compact: true,
                onPressed: onBind,
                colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                child: const EchoText('去绑定'),
              ),
            ),
      singleLine: true,
    );
  }

  Widget _buildProfileTab(BuildContext context) {
    return EchoCard(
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
            controller: _username,
            enabled: false,
            keyboardType: TextInputType.text,
            label: '用户名',
            leadingIcon: const Padding(
              padding: EdgeInsets.only(left: 12, right: 10),
              child: EchoIcon(icon: Icons.alternate_email_outlined),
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
            minLines: 1,
            maxLines: 2,
          ),
          if (_error != null) ...[
            const SizedBox(height: EchoUiSpec.spaceSm),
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
              onPressed: _busy ? null : _saveProfile,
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
                  EchoText(_busy ? '保存中…' : '保存账号'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountTab(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EchoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const EchoCardHeader(
                icon: Icons.manage_accounts_outlined,
                title: '账号信息',
              ),
              const SizedBox(height: EchoUiSpec.spaceLg),
              _buildContactField(
                label: '手机号',
                icon: Icons.phone_outlined,
                controller: _phone,
                bound: _profile.phone.isNotEmpty,
                onBind: () => _openBindGuide('手机号'),
              ),
              const SizedBox(height: EchoUiSpec.spaceLg),
              _buildContactField(
                label: '邮箱',
                icon: Icons.alternate_email_outlined,
                controller: _email,
                bound: _profile.email.isNotEmpty,
                onBind: () => _openBindGuide('邮箱'),
              ),
              const SizedBox(height: EchoUiSpec.spaceLg),
              Container(
                height: 1,
                color: colors.outline.withValues(alpha: 0.14),
              ),
              const SizedBox(height: EchoUiSpec.spaceLg),
              SizedBox(
                width: double.infinity,
                child: EchoButton(
                  onPressed: _openChangePassword,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      EchoIcon(
                        icon: Icons.lock_outline,
                        size: EchoUiSpec.iconSizeButton,
                      ),
                      SizedBox(width: EchoUiSpec.spaceSm),
                      EchoText('修改密码'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: EchoUiSpec.spaceSm),
              SizedBox(
                width: double.infinity,
                child: EchoButton(
                  onPressed: _logout,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      EchoIcon(
                        icon: Icons.logout_outlined,
                        size: EchoUiSpec.iconSizeButton,
                      ),
                      SizedBox(width: EchoUiSpec.spaceSm),
                      EchoText('退出登录'),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: EchoUiSpec.cardGap),
        EchoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const EchoCardHeader(
                icon: Icons.gavel_outlined,
                title: '注销账号',
                subtitle: '注销后将一并退出登录。账号注销后将无法恢复，请再三确认是否进行注销账号操作。',
              ),
              const SizedBox(height: EchoUiSpec.spaceLg),
              SizedBox(
                width: double.infinity,
                child: EchoButton(
                  onPressed: _agreed ? _revokeConsent : null,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      EchoIcon(
                        icon: Icons.block_outlined,
                        size: EchoUiSpec.iconSizeButton,
                      ),
                      SizedBox(width: EchoUiSpec.spaceSm),
                      EchoText('注销账号'),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return MiuixScaffold(
      topBar: MiuixSmallTopAppBar(
        title: '个人信息',
        navigationIcon: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const EchoIcon(
            icon: Icons.chevron_left,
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
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MiuixTabRow(
                tabs: const ['个人资料', '账号信息'],
                selectedTabIndex: _tabIndex,
                onTabSelected: (index) => setState(() => _tabIndex = index),
              ),
              const SizedBox(height: EchoUiSpec.cardGap),
              IndexedStack(
                index: _tabIndex,
                children: [
                  _buildProfileTab(context),
                  _buildAccountTab(context),
                ],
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
            icon: Icons.chevron_left,
            size: EchoUiSpec.iconSizeCard,
          ),
        ),
      ),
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
