import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'core/adaptive_layout.dart';
import 'core/announcement_store.dart';
import 'core/bug_report.dart';
import 'core/notification_controller.dart';
import 'core/permission_guard.dart';
import 'pair/pair_controller.dart';
import 'network/connection_session.dart';
import 'network/lan_discovery.dart';
import 'network/lan_endpoint.dart';
import 'network/ble_pairing.dart';
import 'network/share_message.dart';
import 'network/share_session.dart';
import 'remote/screen_media_controller.dart';

void main() {
  final report = BugReportController.instance;

  runZonedGuarded(
    () {
      WidgetsFlutterBinding.ensureInitialized();
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

      // 顶层异常兜底：权限插件或初始化异常不能直接把主流程拖成闪退。
      FlutterError.onError = (details) {
        report.recordError(
          details.exception,
          details.stack,
          context: 'FlutterError',
        );
        debugPrint('FlutterError: ${details.exception}');
      };

      runApp(const RemoteControlApp());
    },
    (error, stack) => report.recordError(error, stack, context: 'Zone'),
  );
}

class _HyperOsPageTransitionsBuilder extends PageTransitionsBuilder {
  const _HyperOsPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final openCurve = CurvedAnimation(
      parent: animation,
      curve: MiuixMotion.standardDecelerate,
      reverseCurve: MiuixMotion.standardAccelerate,
    );
    final coverCurve = CurvedAnimation(
      parent: secondaryAnimation,
      curve: MiuixMotion.standardDecelerate,
      reverseCurve: MiuixMotion.standardAccelerate,
    );

    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(1, 0),
        end: Offset.zero,
      ).animate(openCurve),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset.zero,
          end: const Offset(-0.12, 0),
        ).animate(coverCurve),
        child: child,
      ),
    );
  }
}

class RemoteControlApp extends StatelessWidget {
  const RemoteControlApp({super.key});

  ThemeData _materialTheme(MiuixThemeData miuixTheme) {
    return ThemeData(
      useMaterial3: true,
      fontFamily: 'MiSans',
      brightness: miuixTheme.brightness,
      colorScheme: ColorScheme.fromSeed(
        seedColor: miuixTheme.colors.primary,
        brightness: miuixTheme.brightness,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _HyperOsPageTransitionsBuilder(),
          TargetPlatform.iOS: _HyperOsPageTransitionsBuilder(),
          TargetPlatform.macOS: _HyperOsPageTransitionsBuilder(),
          TargetPlatform.fuchsia: _HyperOsPageTransitionsBuilder(),
          TargetPlatform.linux: _HyperOsPageTransitionsBuilder(),
          TargetPlatform.windows: _HyperOsPageTransitionsBuilder(),
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MiuixSystemTheme(
      child: Builder(
        builder: (context) {
          return MediaQuery(
            data: AdaptiveLayout.mediaQuery(context),
            child: MaterialApp(
              title: '同频 EchoTone',
              debugShowCheckedModeBanner: false,
              theme: _materialTheme(MiuixThemeData.light()),
              darkTheme: _materialTheme(MiuixThemeData.dark()),
              themeMode: ThemeMode.system,
              home: const HomePage(),
            ),
          );
        },
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final PairController _pair = PairController();
  final ConnectionSession _session = ConnectionSession();
  final PermissionGuard _permissions = PermissionGuard();
  final LanDiscovery _lan = LanDiscovery();
  final BlePairing _ble = BlePairing();
  final ScreenMediaController _screenMedia = ScreenMediaController();
  final TextEditingController _codeController = TextEditingController();
  final MiuixSnackbarHostState _snackbarHostState = MiuixSnackbarHostState();
  Timer? _uiRefreshTimer;
  bool _pairCodeExpired = false;
  bool _discoveryReady = false;
  bool _notificationReady = false;
  String _status = '';
  bool _hostConnected = false;
  LanEndpoint? _discovered;
  int _bottomIndex = 0;
  int _roleIndex = 0;

  @override
  void initState() {
    super.initState();
    _ble.advertised.listen((ad) => _pair.acceptPeerCode(ad.code));
    _lan.found.listen((endpoint) {
      if (endpoint.pairingCode != null) {
        _pair.acceptPeerCode(endpoint.pairingCode!);
      }
      _discovered = endpoint;
    });
    _lan.confirmIncoming = _confirmControlIncoming;
    _lan.onPeerClosed = (endpoint) {
      _pair.markConnectionClosed();
      if (mounted) {
        setState(() => _hostConnected = true);
      }
    };
    _lan.startDiscovery();
    unawaited(_pair.init().then((_) {
      if (!mounted) return;
      setState(() {});
    }));
    unawaited(
        NotificationController.instance.getInitialOpenShare().then((openShare) {
      if (!mounted || !openShare) return;
      setState(() => _bottomIndex = 1);
    }));
    unawaited(_checkInitialPermissions());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final shouldShow = await AnnouncementStore.shouldShow();
      if (!mounted || !shouldShow) return;
      await showUpdateAnnouncement(context);
    });
    _uiRefreshTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final expired = _pair.codeExpired;
      if (mounted && expired != _pairCodeExpired) {
        _pairCodeExpired = expired;
        setState(() {});
      }
    });
  }

  Future<void> _checkInitialPermissions() async {
    final discoveryReady = await _permissions.checkDiscovery();
    final notificationReady = await _permissions.checkNotifications();
    if (!mounted) return;
    setState(() {
      _discoveryReady = discoveryReady;
      _notificationReady = notificationReady;
    });
  }

  Future<void> _ensureDiscovery() async {
    bool ready = false;
    try {
      ready = await _permissions.ensureDiscovery();
    } catch (_) {
      ready = false;
    }
    if (!mounted) return;
    setState(() {
      _discoveryReady = ready;
      _status = ready ? '' : '需要授权定位与蓝牙权限后，才能发现并配对同一局域网设备';
    });
  }

  Future<void> _ensureNotifications() async {
    bool ready = false;
    try {
      ready = await _permissions.ensureNotifications();
    } catch (_) {
      ready = false;
    }
    if (!mounted) return;
    setState(() {
      _notificationReady = ready;
      _status = ready ? '' : '通知权限未开启，后台分享状态可能无法在状态栏提示';
    });
  }

  Future<void> _startHost() async {
    await _ensureDiscovery();
    if (!_discoveryReady) return;
    await _ensureNotifications();
    if (!_notificationReady) return;

    final result = _pair.startHost();
    if (!result.ok) {
      if (mounted) {
        unawaited(
          _snackbarHostState.showSnackbar(
            '验证码 ${_pair.refreshLockDescription}不可再次生成，请稍后刷新',
          ),
        );
      }
      return;
    }
    final code = result.code!;
    // 先刷新验证码卡片，局域网监听放到后台启动，避免网络等待卡住界面操作。
    setState(() {
      _hostConnected = false;
      _status = '';
    });
    unawaited(_startLanHost(code));
  }

  Future<void> _startLanHost(String code) async {
    LanEndpoint? endpoint;
    try {
      endpoint = await _lan.startHost(pairingCode: code);
    } catch (error) {
      if (mounted) {
        setState(() => _status = '局域网监听启动失败：$error');
      }
      return;
    }
    _session.attach(video: false, control: false, remote: endpoint);
    _ble.emitHostAdvertisement(code: code, endpoint: endpoint);
  }

  Future<bool> _confirmControlIncoming(
      Socket socket, LanEndpoint endpoint) async {
    final matched = _discovered?.host == endpoint.host ? _discovered : null;
    final model = matched?.model ?? endpoint.model ?? '未知机型';
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('连接请求'),
        content: Text('$model（${endpoint.host}）正在与你发生连接，是否允许？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('拒绝'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('允许'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<bool> _confirmOutgoing(LanEndpoint endpoint) async {
    final model = endpoint.model ?? '未知机型';
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('确认连接'),
        content: Text('将连接 $model（${endpoint.host}），是否继续？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('连接'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _connectRemote() async {
    await _ensureDiscovery();
    if (!_discoveryReady) return;

    final verdict = _pair.verifyCode(_codeController.text);
    if (verdict != PairVerdict.ok) {
      setState(() {
        switch (verdict) {
          case PairVerdict.ok:
            _status = '验证码校验通过，等待建立局域网连接';
          case PairVerdict.missingPeer:
            _status = '尚未收到被控端广播的验证码，请等待广播后再连接';
          case PairVerdict.mismatch:
            _status = '验证码不匹配，请核对 6 位数字';
          case PairVerdict.expired:
            _status = '验证码已超过 10 分钟有效期，请在被控端重新生成';
        }
      });
      return;
    }
    setState(() => _status = '验证码校验通过，正在连接局域网…');
    try {
      final endpoint = _discovered;
      if (endpoint == null) {
        setState(() => _status = '尚未发现局域网内的被控端设备');
        return;
      }
      if (endpoint.host == '0.0.0.0' || !endpoint.isValid) {
        setState(() => _status = '发现的被控端地址无效，请确认两台设备处于同一Wi-Fi');
        return;
      }
      final confirmed = await _confirmOutgoing(endpoint);
      if (!mounted || !confirmed) return;
      await endpoint.connect();
      _session.attach(video: false, control: false, remote: endpoint);
      setState(() => _status = '验证码校验通过，局域网连接已建立');
    } catch (error) {
      setState(() => _status = '局域网连接失败：$error');
    }
  }

  Future<void> _startScreenCapture() async {
    await _screenMedia.requestProjection();
    await _screenMedia.startCapture(
      width: 1280,
      height: 720,
      fps: 30,
      bitrate: 4000000,
    );
  }

  Future<void> _prepareScreenDecoder() =>
      _screenMedia.prepareDecoder(width: 1280, height: 720);

  @override
  void dispose() {
    _uiRefreshTimer?.cancel();
    _ble.dispose();
    _lan.stop();
    _screenMedia.dispose();
    _codeController.dispose();
    _snackbarHostState.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final miuixTheme = MiuixTheme.of(context);
    final colors = miuixTheme.colors;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail = AdaptiveLayout.useSideNavigation(context, constraints);
        final horizontalPadding = AdaptiveLayout.horizontalPadding(constraints);
        final bottomBarPadding = AdaptiveLayout.bottomBarPadding(constraints);

        return MiuixScaffold(
          topBar: const MiuixSmallTopAppBar(title: '同频 EchoTone'),
          snackbarHost: MiuixSnackbarHost(state: _snackbarHostState),
          bottomBar: useRail
              ? null
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                          horizontalPadding, 0, horizontalPadding, 6),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: MiuixText(
                          '开发中版本，可能有异常问题，请及时反馈',
                          color: colors.onSurfaceVariantSummary,
                          fontSize: 12,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                    Padding(
                      padding: bottomBarPadding,
                      child: MiuixGlassNavigationBar(
                        items: const [
                          MiuixGlassNavigationItem(
                            icon: MiuixIcon(icon: Icons.touch_app_outlined),
                            label: '控制',
                            contentDescription: '控制',
                          ),
                          MiuixGlassNavigationItem(
                            icon: MiuixIcon(icon: Icons.screen_share_outlined),
                            label: '分享',
                            contentDescription: '分享',
                          ),
                          MiuixGlassNavigationItem(
                            icon: MiuixIcon(icon: Icons.person_outline),
                            label: '我的',
                            contentDescription: '我的',
                          ),
                        ],
                        selectedIndex: _bottomIndex,
                        onSelect: (index) =>
                            setState(() => _bottomIndex = index),
                      ),
                    ),
                  ],
                ),
          content: (padding) {
            Widget buildBody(BoxConstraints bodyConstraints) {
              final bodyPadding =
                  AdaptiveLayout.horizontalPadding(bodyConstraints);
              final bodyMaxWidth =
                  AdaptiveLayout.contentMaxWidth(bodyConstraints);
              final effectivePadding = keyboardInset > 0
                  ? EdgeInsets.fromLTRB(
                      padding.left, padding.top, padding.right, 0)
                  : padding;
              return SafeArea(
                top: false,
                left: true,
                right: true,
                bottom: true,
                child: Material(
                  type: MaterialType.transparency,
                  child: Padding(
                    padding: effectivePadding +
                        EdgeInsets.fromLTRB(bodyPadding, 0, bodyPadding,
                            keyboardInset > 0 ? 0 : 32),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        width: bodyMaxWidth,
                        child: IndexedStack(
                          index: _bottomIndex,
                          children: [
                            _ControlPanel(
                              roleIndex: _roleIndex,
                              onRoleChanged: (index) =>
                                  setState(() => _roleIndex = index),
                              master: MasterTab(
                                permissionsReady: _discoveryReady,
                                status: _status,
                                codeController: _codeController,
                                onConnect: _connectRemote,
                                onOpenSettings:
                                    _permissions.openSettingsIfNeeded,
                                textureId: _screenMedia.textureId,
                                onPrepareDecoder: _prepareScreenDecoder,
                              ),
                              host: HostTab(
                                permissionsReady: _discoveryReady,
                                pairingCode: _pair.activeCode,
                                codeExpired: _pair.codeExpired,
                                connected: _hostConnected,
                                onStart: _startHost,
                                onStartCapture: _startScreenCapture,
                              ),
                            ),
                            const ShareTab(),
                            const ProfileTab(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }

            if (!useRail) {
              return buildBody(constraints);
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MiuixNavigationRail(
                  children: [
                    MiuixNavigationRailItem(
                      selected: _bottomIndex == 0,
                      onPressed: () => setState(() => _bottomIndex = 0),
                      icon: const MiuixIcon(icon: Icons.touch_app_outlined),
                      label: '控制',
                    ),
                    MiuixNavigationRailItem(
                      selected: _bottomIndex == 1,
                      onPressed: () => setState(() => _bottomIndex = 1),
                      icon: const MiuixIcon(icon: Icons.screen_share_outlined),
                      label: '分享',
                    ),
                    MiuixNavigationRailItem(
                      selected: _bottomIndex == 2,
                      onPressed: () => setState(() => _bottomIndex = 2),
                      icon: const MiuixIcon(icon: Icons.person_outline),
                      label: '我的',
                    ),
                  ],
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, innerConstraints) =>
                        buildBody(innerConstraints),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _PageTitle extends StatelessWidget {
  final String title;

  const _PageTitle({required this.title});

  @override
  Widget build(BuildContext context) {
    final miuixTheme = MiuixTheme.of(context);
    final colors = miuixTheme.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          MiuixIcon(icon: Icons.screen_share_outlined, tint: colors.primary),
          const SizedBox(width: 10),
          MiuixText(
            title,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ],
      ),
    );
  }
}

class _ControlPanel extends StatelessWidget {
  final int roleIndex;
  final ValueChanged<int> onRoleChanged;
  final Widget master;
  final Widget host;

  const _ControlPanel({
    required this.roleIndex,
    required this.onRoleChanged,
    required this.master,
    required this.host,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _PageTitle(title: '控制设备（暂不支持）'),
        MiuixTabRow(
          tabs: const ['主控端', '被控端'],
          selectedTabIndex: roleIndex,
          onTabSelected: onRoleChanged,
        ),
        const SizedBox(height: 8),
        Expanded(
          child: SingleChildScrollView(
            child: IndexedStack(
              index: roleIndex,
              children: [master, host],
            ),
          ),
        ),
      ],
    );
  }
}

class ShareTab extends StatefulWidget {
  const ShareTab({super.key});

  @override
  State<ShareTab> createState() => _ShareTabState();
}

class _ShareTabState extends State<ShareTab> {
  final ShareSession _session = ShareSession();
  final PairController _pair = PairController();
  final PermissionGuard _permissions = PermissionGuard();

  @override
  void initState() {
    super.initState();
    _session.confirmIncoming = _confirmIncoming;
    unawaited(_pair.init().then((_) {
      if (mounted) setState(() {});
    }));
    unawaited(_permissions.ensureNotifications());
  }

  Future<bool> _confirmIncoming(String remoteAddress, String? model) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('连接请求'),
        content: Text('${model ?? '未知机型'}（$remoteAddress）正在与你分享连接，是否允许？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('拒绝'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('允许'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _openWorkspace() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => _ShareWorkspacePage(session: _session),
      ),
    );
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  Future<void> _startShare() async {
    final discoveryReady = await _permissions.ensureDiscovery();
    if (!discoveryReady || !mounted) return;
    final notificationReady = await _permissions.ensureNotifications();
    if (!notificationReady || !mounted) return;
    final result = _pair.startHost();
    await _session.startHost(pairingCode: result.code);
  }

  @override
  Widget build(BuildContext context) {
    final miuixTheme = MiuixTheme.of(context);
    final colors = miuixTheme.colors;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: ListenableBuilder(
        listenable: _session,
        builder: (context, _) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _PageTitle(title: '分享'),
              MiuixCard(
                insideMargin: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        MiuixIcon(icon: Icons.wifi, tint: colors.primary),
                        const SizedBox(width: 10),
                        const Expanded(child: MiuixText('局域网聊天与文件传输')),
                      ],
                    ),
                    const SizedBox(height: 10),
                    MiuixText(
                      _session.status,
                      color: colors.onSurfaceVariantSummary,
                      fontSize: 12,
                    ),
                    const SizedBox(height: 16),
                    if (_session.isActive)
                      SizedBox(
                        width: double.infinity,
                        child: MiuixButton(
                          onPressed: _session.stopHost,
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              MiuixIcon(
                                  icon: Icons.stop_circle_outlined, size: 20),
                              SizedBox(width: 8),
                              MiuixText('关闭本机分享'),
                            ],
                          ),
                        ),
                      )
                    else
                      SizedBox(
                        width: double.infinity,
                        child: MiuixButton(
                          onPressed: _startShare,
                          colors:
                              MiuixButtonDefaults.buttonColorsPrimary(context),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              MiuixIcon(
                                  icon: Icons.radio_button_checked, size: 20),
                              SizedBox(width: 8),
                              MiuixText('开启本机分享'),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (_session.isActive)
                SizedBox(
                  width: double.infinity,
                  child: MiuixButton(
                    onPressed: _openWorkspace,
                    colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        MiuixIcon(icon: Icons.swap_horiz, size: 20),
                        SizedBox(width: 8),
                        MiuixText('进入设备与消息'),
                      ],
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(left: 4, top: 4, right: 4),
                  child: MiuixText(
                    '开启本机分享后，可连接同一Wi-Fi下的设备并收发消息。',
                    color: colors.onSurfaceVariantSummary,
                    fontSize: 11,
                    textAlign: TextAlign.start,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _PeerPanel extends StatefulWidget {
  final ShareSession session;

  const _PeerPanel({required this.session});

  @override
  State<_PeerPanel> createState() => _PeerPanelState();
}

class _PeerPanelState extends State<_PeerPanel> {
  @override
  void initState() {
    super.initState();
    widget.session.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.session.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<bool> _confirmOutgoing(LanEndpoint peer) async {
    final model = peer.model ?? '未知机型';
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('确认连接'),
        content: Text('将连接 $model（${peer.host}），是否继续？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('连接'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _connect(LanEndpoint peer) async {
    if (widget.session.hasSamePairingCode(peer)) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('不能连接自己'),
          content: const Text('主控端不能连接本机设备；本机只能作为被控端，被其他手机连接。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
      return;
    }

    final confirmed = await _confirmOutgoing(peer);
    if (!mounted || !confirmed) return;
    try {
      await widget.session.connect(peer);
      if (mounted) setState(() {});
    } catch (error) {
      if (!mounted) return;
      setState(() {});
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('无法连接'),
          content: Text(error.toString()),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final peers = widget.session.peers
        .where((peer) => !widget.session.isSelfEndpoint(peer))
        .toList();
    final localEndpoint = widget.session.localEndpoint;

    final hasLocal = localEndpoint != null;
    final itemCount = (hasLocal ? 1 : 0) + (peers.isEmpty ? 1 : peers.length);

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: itemCount,
      itemBuilder: (context, index) {
        var localIndex = 0;
        if (hasLocal) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(
                    child: MiuixText(
                      '${localEndpoint.host}:${localEndpoint.port}（本机）',
                      color: colors.onSurfaceVariantSummary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            );
          }
          localIndex = 1;
        }
        if (peers.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: MiuixText(
                '等待发现局域网设备…',
                color: colors.onSurfaceVariantSummary,
              ),
            ),
          );
        }
        final peer = peers[index - localIndex];
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              Expanded(
                child: MiuixText(
                  peer.model == null
                      ? '${peer.host}:${peer.port}'
                      : '${peer.host}:${peer.port}（${peer.model}）',
                ),
              ),
              MiuixTextButton(
                '连接',
                onPressed: () => _connect(peer),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MessagePanel extends StatefulWidget {
  final ShareSession session;

  const _MessagePanel({required this.session});

  @override
  State<_MessagePanel> createState() => _MessagePanelState();
}

class _MessagePanelState extends State<_MessagePanel> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_scrollToLatest);
  }

  @override
  void dispose() {
    widget.session.removeListener(_scrollToLatest);
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToLatest() {
    final controller = _scrollController;
    if (!controller.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !controller.hasClients) return;
      controller.animateTo(
        controller.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  String _formatSize(int? bytes) {
    if (bytes == null) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  Future<void> _sendMessage() async {
    final text = _inputController.text.trim();
    if (text.isEmpty || !widget.session.isConnected) return;
    await widget.session.sendText(text);
    if (mounted) _inputController.clear();
  }

  Future<void> _pickAndSendFile() async {
    final file = await FilePicker.pickFile();
    final path = file?.path;
    if (path == null) return;
    await widget.session.sendFile(File(path));
  }

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return LayoutBuilder(
      builder: (context, constraints) {
        final bubbleMaxWidth = AdaptiveLayout.bubbleMaxWidth(constraints);
        final emptyHintFontSize = constraints.maxWidth < 360 ? 10.0 : 10.5;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: widget.session.messages.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Center(
                        child: MiuixText(
                          '连接同一Wi-Fi下的设备后，可在此收发消息与文件。',
                          color: colors.onSurfaceVariantSummary,
                          fontSize: emptyHintFontSize,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : ListView.separated(
                      controller: _scrollController,
                      padding: const EdgeInsets.all(16),
                      itemCount: widget.session.messages.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final message = widget.session.messages[index];
                        return _ShareBubble(
                          message: message,
                          sizeLabel: _formatSize(message.fileSize),
                          maxBubbleWidth: bubbleMaxWidth,
                        );
                      },
                    ),
            ),
            AnimatedSlide(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              offset: Offset(0, keyboardInset > 0 ? -0.05 : 0),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: MiuixCard(
                      insideMargin: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _inputController,
                              style: TextStyle(
                                color: colors.onBackground,
                                fontSize: 17,
                                height: 1.2,
                              ),
                              decoration: InputDecoration(
                                hintText: '输入消息…',
                                hintStyle: TextStyle(
                                  color: colors.onSurfaceVariantSummary,
                                  fontSize: 17,
                                  height: 1.2,
                                ),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                disabledBorder: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                              ),
                              minLines: 1,
                              maxLines: 1,
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => _sendMessage(),
                            ),
                          ),
                          Semantics(
                            label: '选择要发送的文件',
                            button: true,
                            child: MiuixIconButton(
                              minWidth: AdaptiveLayout.minTouchTarget,
                              minHeight: AdaptiveLayout.minTouchTarget,
                              onPressed: _pickAndSendFile,
                              child: const MiuixIcon(icon: Icons.attach_file),
                            ),
                          ),
                          Semantics(
                            label: '发送消息',
                            button: true,
                            child: MiuixIconButton(
                              minWidth: AdaptiveLayout.minTouchTarget,
                              minHeight: AdaptiveLayout.minTouchTarget,
                              onPressed: widget.session.isConnected
                                  ? _sendMessage
                                  : null,
                              child: const MiuixIcon(icon: Icons.send),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ShareWorkspacePage extends StatefulWidget {
  final ShareSession session;

  const _ShareWorkspacePage({required this.session});

  @override
  State<_ShareWorkspacePage> createState() => _ShareWorkspacePageState();
}

class _ShareWorkspacePageState extends State<_ShareWorkspacePage> {
  int _sectionIndex = 0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail = AdaptiveLayout.useSideNavigation(context, constraints);
        final bottomBarPadding = AdaptiveLayout.bottomBarPadding(constraints);

        Widget buildBody(BoxConstraints bodyConstraints) {
          final bodyMaxWidth = AdaptiveLayout.contentMaxWidth(bodyConstraints);
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: bodyMaxWidth),
              child: IndexedStack(
                index: _sectionIndex,
                children: [
                  _PeerPanel(session: widget.session),
                  _MessagePanel(session: widget.session),
                ],
              ),
            ),
          );
        }

        return Scaffold(
          appBar: AppBar(title: const Text('设备与消息')),
          body: SafeArea(
            child: useRail
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      MiuixNavigationRail(
                        children: [
                          MiuixNavigationRailItem(
                            selected: _sectionIndex == 0,
                            onPressed: () => setState(() => _sectionIndex = 0),
                            icon: const MiuixIcon(icon: Icons.devices_outlined),
                            label: '设备',
                          ),
                          MiuixNavigationRailItem(
                            selected: _sectionIndex == 1,
                            onPressed: () => setState(() => _sectionIndex = 1),
                            icon: const MiuixIcon(
                                icon: Icons.chat_bubble_outline),
                            label: '消息',
                          ),
                        ],
                      ),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, innerConstraints) =>
                              buildBody(innerConstraints),
                        ),
                      ),
                    ],
                  )
                : buildBody(constraints),
          ),
          bottomNavigationBar: useRail
              ? null
              : Padding(
                  padding: bottomBarPadding,
                  child: MiuixGlassNavigationBar(
                    height: 54,
                    items: const [
                      MiuixGlassNavigationItem(
                        icon: MiuixIcon(icon: Icons.devices_outlined),
                        label: '设备',
                        contentDescription: '设备',
                      ),
                      MiuixGlassNavigationItem(
                        icon: MiuixIcon(icon: Icons.chat_bubble_outline),
                        label: '消息',
                        contentDescription: '消息',
                      ),
                    ],
                    selectedIndex: _sectionIndex,
                    onSelect: (index) => setState(() => _sectionIndex = index),
                  ),
                ),
        );
      },
    );
  }
}

class _ShareBubble extends StatelessWidget {
  final ShareMessage message;
  final String sizeLabel;
  final double maxBubbleWidth;

  const _ShareBubble({
    required this.message,
    required this.sizeLabel,
    required this.maxBubbleWidth,
  });

  @override
  Widget build(BuildContext context) {
    final miuixTheme = MiuixTheme.of(context);
    final colors = miuixTheme.colors;
    final background = message.mine
        ? colors.primary
        : Color.alphaBlend(
            colors.onSurfaceVariantSummary.withOpacity(0.08),
            colors.surface,
          );
    final foreground = message.mine ? colors.onPrimary : colors.onSurface;
    return Align(
      alignment: message.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: maxBubbleWidth,
        ),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: message.mine
                ? Colors.transparent
                : colors.onSurfaceVariantSummary.withOpacity(0.14),
          ),
        ),
        child: message.isFile
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MiuixIcon(icon: Icons.insert_drive_file, tint: foreground),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MiuixText(
                          message.fileName ?? '文件',
                          color: foreground,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (sizeLabel.isNotEmpty)
                          MiuixText(
                            sizeLabel,
                            color: foreground,
                            fontSize: 12,
                          ),
                        if (message.progress < 1)
                          MiuixText(
                            '传输中 ${(message.progress * 100).toStringAsFixed(0)}%',
                            color: foreground,
                            fontSize: 12,
                          ),
                      ],
                    ),
                  ),
                ],
              )
            : MiuixText(message.text ?? '', color: foreground),
      ),
    );
  }
}

class MasterTab extends StatelessWidget {
  final bool permissionsReady;
  final String status;
  final TextEditingController codeController;
  final VoidCallback onConnect;
  final VoidCallback onOpenSettings;
  final int? textureId;
  final VoidCallback? onPrepareDecoder;

  const MasterTab({
    super.key,
    required this.permissionsReady,
    required this.status,
    required this.codeController,
    required this.onConnect,
    required this.onOpenSettings,
    this.textureId,
    this.onPrepareDecoder,
  });

  @override
  Widget build(BuildContext context) {
    final miuixTheme = MiuixTheme.of(context);
    final colors = miuixTheme.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MiuixCard(
          insideMargin: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  MiuixIcon(icon: Icons.security, tint: colors.primary),
                  const SizedBox(width: 10),
                  const MiuixText('验证码配对'),
                ],
              ),
              const SizedBox(height: 12),
              MiuixText(
                '定位与蓝牙用于发现同一Wi-Fi或近距离配对设备；通知用于后台分享状态提示。',
                color: colors.onSurfaceVariantSummary,
                fontSize: 12,
              ),
              const SizedBox(height: 16),
              MiuixTextField(
                controller: codeController,
                keyboardType: TextInputType.number,
                label: '输入对端 6 位验证码',
                leadingIcon: const Padding(
                  padding: EdgeInsets.only(left: 12, right: 10),
                  child: MiuixIcon(icon: Icons.dialpad_outlined),
                ),
                singleLine: true,
                onSubmitted: (_) => onConnect(),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: MiuixButton(
                  onPressed: onConnect,
                  colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MiuixIcon(icon: Icons.link, size: 20),
                      SizedBox(width: 8),
                      MiuixText('作为主控端，连接对端'),
                    ],
                  ),
                ),
              ),
              if (status.isNotEmpty) ...[
                const SizedBox(height: 12),
                MiuixText(
                  status,
                  color: colors.onSurfaceVariantSummary,
                  fontSize: 12,
                ),
              ],
            ],
          ),
        ),
        if (textureId != null || onPrepareDecoder != null) ...[
          const SizedBox(height: 16),
          MiuixCard(
            insideMargin: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    MiuixIcon(icon: Icons.screen_share, tint: colors.primary),
                    const SizedBox(width: 10),
                    const MiuixText('投屏预览'),
                  ],
                ),
                if (textureId != null) ...[
                  const SizedBox(height: 12),
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Texture(textureId: textureId!),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: MiuixButton(
                    onPressed: onPrepareDecoder,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        MiuixIcon(icon: Icons.videocam, size: 20),
                        SizedBox(width: 8),
                        MiuixText('准备接收投屏'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (!permissionsReady) ...[
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: MiuixButton(
              onPressed: onOpenSettings,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MiuixIcon(icon: Icons.settings_applications, size: 20),
                  SizedBox(width: 8),
                  MiuixText('前往系统设置开启权限'),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class HostTab extends StatelessWidget {
  final bool permissionsReady;
  final String? pairingCode;
  final bool codeExpired;
  final bool connected;
  final VoidCallback onStart;
  final VoidCallback? onStartCapture;

  const HostTab({
    super.key,
    required this.permissionsReady,
    required this.pairingCode,
    required this.codeExpired,
    required this.connected,
    required this.onStart,
    this.onStartCapture,
  });

  @override
  Widget build(BuildContext context) {
    final miuixTheme = MiuixTheme.of(context);
    final colors = miuixTheme.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MiuixCard(
          insideMargin: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  MiuixIcon(icon: Icons.smartphone, tint: colors.primary),
                  const SizedBox(width: 10),
                  const MiuixText('本机作为被控端'),
                ],
              ),
              const SizedBox(height: 12),
              MiuixText(
                '开启本机屏幕共享，主控端输入验证码后即可查看并操控这台手机。',
                color: colors.onSurfaceVariantSummary,
                fontSize: 12,
              ),
              const SizedBox(height: 16),
              _CodeBadge(
                code: pairingCode != null && !codeExpired
                    ? pairingCode!
                    : '******',
              ),
              if (connected) ...[
                const SizedBox(height: 10),
                MiuixText(
                  '连接已结束，验证码已自动失效；2 分钟后可重新生成',
                  color: colors.primary,
                  fontSize: 12,
                ),
              ],
              if (pairingCode != null) ...[
                const SizedBox(height: 10),
                MiuixText(
                  '验证码 10 分钟内有效',
                  color: colors.onSurfaceVariantSummary,
                  fontSize: 12,
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: MiuixButton(
                  onPressed: onStart,
                  colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MiuixIcon(icon: Icons.qr_code_2, size: 20),
                      SizedBox(width: 8),
                      MiuixText('生成验证码'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: MiuixButton(
                  onPressed: onStartCapture,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MiuixIcon(icon: Icons.cast, size: 20),
                      SizedBox(width: 8),
                      MiuixText('授权并开始屏幕采集'),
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
}

class UpdateAnnouncementDialog extends StatefulWidget {
  static const String announcementBody = '''
【更新公告】ALPHA-0.0.2.3-261203.0.1版本现已发布，感谢大家的耐心等待，同时欢迎大家安装体验新版本内容。

更新日志：
• 新增 白色剪影通知小图标
• 优化 应用通知优先级策略
• 优化 旋转连续性，提升使用体验
• 优化 外设适配，支持更多设备使用
• 优化 分屏功能适配，支持拖拽切换分屏
• 优化 平板端适配，改善字体显示及触控密度
• 优化 挖孔屏适配，支持横屏场景避让挖孔区域

当前版本处于开发/Alpha测试阶段，仍存在一定的不稳定性。如遇任何问题，欢迎大家在置顶/群待办文件中反馈，感谢大家的支持。卡顿/卡死/闪退问题，请在应用内反馈按钮输出日志或在小米智能应用助手内复制问题Trace后，以Word或TXT文档的形式发布到群里，并及时@我，描述详细问题，感谢大家配合。也欢迎大家提出更多的建议，共创EchoTone软件体验。''';

  const UpdateAnnouncementDialog({super.key, this.enforceReading = true});

  final bool enforceReading;

  @override
  State<UpdateAnnouncementDialog> createState() =>
      _UpdateAnnouncementDialogState();
}

class _UpdateAnnouncementDialogState extends State<UpdateAnnouncementDialog> {
  static const Duration _readDuration = Duration(seconds: 5);
  final ScrollController _scrollController = ScrollController();
  Timer? _readTimer;
  bool _reachedBottom = false;
  int _remainingSeconds = _readDuration.inSeconds;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    if (widget.enforceReading) {
      _readTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        final remaining =
            (_remainingSeconds - 1).clamp(0, _readDuration.inSeconds);
        setState(() => _remainingSeconds = remaining);
        if (remaining == 0) _readTimer?.cancel();
      });
    }
  }

  @override
  void dispose() {
    _readTimer?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 24) {
      if (!_reachedBottom) setState(() => _reachedBottom = true);
    }
  }

  bool get _canConfirm =>
      widget.enforceReading ? _reachedBottom && _remainingSeconds == 0 : true;

  Future<void> _confirm() async {
    if (!_canConfirm) return;
    if (widget.enforceReading) await AnnouncementStore.markShown();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final size = MediaQuery.sizeOf(context);
    return PopScope(
      canPop: !widget.enforceReading,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 420,
            maxHeight: size.height * 0.72,
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    MiuixIcon(
                        icon: Icons.campaign_outlined, tint: colors.primary),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: MiuixText(
                        '更新公告',
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: Scrollbar(
                    controller: _scrollController,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      child: MiuixText(
                        UpdateAnnouncementDialog.announcementBody,
                        color: colors.onSurfaceVariantSummary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Builder(
                  builder: (context) {
                    final buttonLabel = !widget.enforceReading
                        ? '我知道了'
                        : _remainingSeconds > 0
                            ? '请阅读 $_remainingSeconds 秒'
                            : _reachedBottom
                                ? '我知道了'
                                : '请继续阅读至底部';
                    return MiuixButton(
                      onPressed: _canConfirm ? _confirm : null,
                      colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          MiuixText(buttonLabel),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showUpdateAnnouncement(
  BuildContext context, {
  bool enforceReading = true,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => UpdateAnnouncementDialog(enforceReading: enforceReading),
  );
}

class ProfileTab extends StatefulWidget {
  const ProfileTab({super.key});

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final miuixTheme = MiuixTheme.of(context);
    final colors = miuixTheme.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _PageTitle(title: '我的'),
        Expanded(
          child: ListView(
            controller: _scrollController,
            padding: EdgeInsets.zero,
            children: [
              const SizedBox(height: 16),
              MiuixCard(
                insideMargin: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        MiuixIcon(icon: Icons.person, tint: colors.primary),
                        const SizedBox(width: 10),
                        const Expanded(child: MiuixText('账号登录')),
                        const SizedBox(width: 8),
                        MiuixText('暂不支持',
                            color: colors.onSurfaceVariantSummary,
                            fontSize: 12),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const MiuixTextField(
                      enabled: false,
                      keyboardType: TextInputType.name,
                      label: '用户名（暂不支持）',
                      leadingIcon: Padding(
                        padding: EdgeInsets.only(left: 12, right: 10),
                        child: MiuixIcon(icon: Icons.account_circle_outlined),
                      ),
                      singleLine: true,
                    ),
                    const SizedBox(height: 16),
                    const MiuixTextField(
                      enabled: false,
                      obscureText: true,
                      keyboardType: TextInputType.visiblePassword,
                      label: '密码（暂不支持）',
                      leadingIcon: Padding(
                        padding: EdgeInsets.only(left: 12, right: 10),
                        child: MiuixIcon(icon: Icons.lock_outline),
                      ),
                      singleLine: true,
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: MiuixButton(
                        onPressed: null,
                        colors:
                            MiuixButtonDefaults.buttonColorsPrimary(context),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            MiuixIcon(icon: Icons.login, size: 20),
                            SizedBox(width: 8),
                            MiuixText('登录（暂不支持）'),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              MiuixCard(
                insideMargin: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        MiuixIcon(icon: Icons.bug_report, tint: colors.primary),
                        const SizedBox(width: 10),
                        const Expanded(child: MiuixText('问题反馈')),
                      ],
                    ),
                    const SizedBox(height: 12),
                    MiuixText(
                      '遇到卡顿、闪退或异常时，可在这里打开原生反馈弹窗；运行日志会随反馈内容一并带出。',
                      color: colors.onSurfaceVariantSummary,
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: MiuixButton(
                        onPressed: () =>
                            BugReportController.instance.showFeedback(
                          message: '手动反馈：请描述遇到的现象、操作步骤和设备信息。',
                        ),
                        colors:
                            MiuixButtonDefaults.buttonColorsPrimary(context),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            MiuixIcon(icon: Icons.bug_report, size: 20),
                            SizedBox(width: 8),
                            MiuixText('反馈问题'),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              MiuixCard(
                insideMargin: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        MiuixIcon(
                            icon: Icons.campaign_outlined,
                            tint: colors.primary),
                        const SizedBox(width: 10),
                        const Expanded(child: MiuixText('更新公告')),
                      ],
                    ),
                    const SizedBox(height: 12),
                    MiuixText(
                      '查看本次版本的更新说明。',
                      color: colors.onSurfaceVariantSummary,
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: MiuixButton(
                        onPressed: () => showUpdateAnnouncement(context,
                            enforceReading: false),
                        colors:
                            MiuixButtonDefaults.buttonColorsPrimary(context),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            MiuixIcon(icon: Icons.campaign_outlined, size: 20),
                            SizedBox(width: 8),
                            MiuixText('查看公告'),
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
      ],
    );
  }
}

class _CodeBadge extends StatelessWidget {
  final String code;

  const _CodeBadge({required this.code});

  @override
  Widget build(BuildContext context) {
    final miuixTheme = MiuixTheme.of(context);
    final colors = miuixTheme.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const MiuixText('本机验证码'),
          MiuixText(
            code,
            fontWeight: FontWeight.w600,
            letterSpacing: 4,
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
