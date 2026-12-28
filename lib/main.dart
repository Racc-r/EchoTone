import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'core/adaptive_layout.dart';
import 'core/announcement_store.dart';
import 'core/app_version.dart';
import 'core/bug_report.dart';
import 'core/content_audit.dart';
import 'core/connection_history_store.dart';
import 'core/control_injection_controller.dart';
import 'core/native_fallback.dart';
import 'core/notification_controller.dart';
import 'core/permission_guard.dart';
import 'core/received_file_service.dart';
import 'core/remote_service_controller.dart';
import 'core/system_gesture_controller.dart';
import 'core/update_checker.dart';
import 'core/platform_compatibility.dart';
import 'pair/pair_controller.dart';
import 'network/connection_offer.dart';
import 'network/connection_session.dart';
import 'network/control_session.dart';
import 'network/lan_discovery.dart';
import 'network/lan_endpoint.dart';
import 'network/ble_pairing.dart';
import 'network/share_message.dart';
import 'network/share_session.dart';
import 'remote/control_event.dart';
import 'remote/screen_media_controller.dart';
import 'account/account_controller.dart';
import 'ui/account_profile.dart';
import 'ui/echo_layout.dart';
import 'ui/echo_ui.dart';
import 'ui/feedback_pages.dart';
import 'ui/remote_share_panel.dart';
import 'ui/share_history_page.dart';

void main() {
  final report = BugReportController.instance;

  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      await report.initialize();
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      report.startPerformanceMonitoring();
      WidgetsBinding.instance.pointerRouter.addGlobalRoute((event) {
        report.recordPointerActivity(event);
      });

      // 顶层异常兜底：权限插件或初始化异常不能直接把主流程拖成闪退。
      FlutterError.onError = (details) {
        report.recordError(
          details.exception,
          details.stack,
          context: 'FlutterError',
        );
        debugPrint('FlutterError: ${details.exception}');
      };

      await PlatformCompatibility.instance.ensureInitialized();
      await MiuixGlassRendering.load();
      runApp(const RemoteControlApp());
    },
    (error, stack) => report.recordError(error, stack, context: 'Zone'),
  );
}

/// 发现新版本时使用统一的双按钮弹窗；确认后交给系统浏览器下载 APK。
Future<void> showUpdateAvailableDialog(
  BuildContext context,
  AppReleaseInfo release,
) async {
  final notes = release.notes.trim();
  final message = notes.isEmpty
      ? '新版本 ${release.versionName} 已发布。'
      : '新版本 ${release.versionName}\n$notes';

  final goUpdate = await showEchoConfirmDialog(
    context,
    title: '发现新版本',
    message: message,
    confirmText: '立即更新',
    cancelText: '稍后再说',
    icon: Icons.system_update_outlined,
  );
  if (goUpdate != true) return;

  final opened = await UpdateChecker.openDownload(release);
  if (!opened && context.mounted) {
    await showEchoAlertDialog(
      context,
      title: '无法打开下载',
      message: '请用手机浏览器访问：\n${release.releaseUrl}',
      actionText: '知道了',
      icon: Icons.cloud_off_outlined,
    );
  }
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

    return RepaintBoundary(
      child: SlideTransition(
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
      ),
    );
  }
}

TextStyle _noDecorationTextStyle(TextStyle style) =>
    style.copyWith(decoration: TextDecoration.none);

MiuixTextStyles _appTextStyles() {
  final base = defaultTextStyles();
  return MiuixTextStyles(
    main: _noDecorationTextStyle(base.main),
    paragraph: _noDecorationTextStyle(base.paragraph),
    body1: _noDecorationTextStyle(base.body1),
    body2: _noDecorationTextStyle(base.body2),
    button: _noDecorationTextStyle(base.button),
    footnote1: _noDecorationTextStyle(base.footnote1),
    footnote2: _noDecorationTextStyle(base.footnote2),
    headline1: _noDecorationTextStyle(base.headline1),
    headline2: _noDecorationTextStyle(base.headline2),
    subtitle: _noDecorationTextStyle(base.subtitle),
    title1: _noDecorationTextStyle(base.title1),
    title2: _noDecorationTextStyle(base.title2),
    title3: _noDecorationTextStyle(base.title3),
    title4: _noDecorationTextStyle(base.title4),
  );
}

TextTheme _noDecorationTextTheme(TextTheme base) {
  TextStyle? noDecoration(TextStyle? style) =>
      style == null ? null : _noDecorationTextStyle(style);
  return TextTheme(
    displayLarge: noDecoration(base.displayLarge),
    displayMedium: noDecoration(base.displayMedium),
    displaySmall: noDecoration(base.displaySmall),
    headlineLarge: noDecoration(base.headlineLarge),
    headlineMedium: noDecoration(base.headlineMedium),
    headlineSmall: noDecoration(base.headlineSmall),
    titleLarge: noDecoration(base.titleLarge),
    titleMedium: noDecoration(base.titleMedium),
    titleSmall: noDecoration(base.titleSmall),
    bodyLarge: noDecoration(base.bodyLarge),
    bodyMedium: noDecoration(base.bodyMedium),
    bodySmall: noDecoration(base.bodySmall),
    labelLarge: noDecoration(base.labelLarge),
    labelMedium: noDecoration(base.labelMedium),
    labelSmall: noDecoration(base.labelSmall),
  );
}

void _showMessage(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
}) {
  if (!context.mounted) return;
  unawaited(
    NativeFallback.showMessage(
      message,
      actionLabel: actionLabel,
      onAction: onAction,
    ),
  );
}

/// 二级页/弹窗转场期间暂停首页底栏玻璃采样；转场结束前继续使用最近一帧快照，
/// 避免逐帧像素快照与页面动画争抢 GPU，同时避免底栏退化为实色兜底。
final RouteObserver<ModalRoute<void>> appRouteObserver =
    RouteObserver<ModalRoute<void>>();

/// 未登录点击受限功能时直接进入登录页；登录成功后返回 true，让原操作继续。
Future<bool> _ensureAccount(BuildContext context) async {
  if (AccountController.instance.isLoggedIn) return true;
  if (!context.mounted) return false;
  await Navigator.of(context).push<EchoAccountProfile>(
    MaterialPageRoute<EchoAccountProfile>(
      settings: const RouteSettings(name: 'AccountLoginPage'),
      builder: (_) => const AccountLoginPage(),
    ),
  );
  if (!context.mounted) return false;
  return AccountController.instance.isLoggedIn;
}

class RemoteControlApp extends StatelessWidget {
  const RemoteControlApp({super.key});

  ThemeData _materialTheme(MiuixThemeData miuixTheme) {
    return ThemeData(
      useMaterial3: true,
      fontFamily: 'MiSans',
      brightness: miuixTheme.brightness,
      textTheme: _noDecorationTextTheme(
          ThemeData(brightness: miuixTheme.brightness).textTheme),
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
      textStyles: _appTextStyles(),
      child: Builder(
        builder: (context) {
          return MediaQuery(
            data: AdaptiveLayout.mediaQuery(context),
            child: MaterialApp(
              navigatorKey: NativeFallback.navigatorKey,
              navigatorObservers: [
                appRouteObserver,
                BugReportNavigatorObserver(),
              ],
              title: 'EchoTone',
              debugShowCheckedModeBanner: false,
              scrollBehavior: const EchoAdaptiveScrollBehavior(),
              theme: _materialTheme(MiuixThemeData.light()),
              darkTheme: _materialTheme(MiuixThemeData.dark()),
              themeMode: ThemeMode.system,
              home: DefaultTextStyle.merge(
                style: const TextStyle(decoration: TextDecoration.none),
                child: const HomePage(),
              ),
            ),
          );
        },
      ),
    );
  }
}

String localAccountNickname() {
  final user = AccountController.instance.user;
  final nickname = user?.nickname.trim() ?? '';
  if (nickname.isNotEmpty) return nickname;
  final username = user?.username.trim() ?? '';
  return username.isEmpty ? '本机用户' : username;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with TickerProviderStateMixin, RouteAware, WidgetsBindingObserver {
  final PairController _pair = PairController();
  final ConnectionSession _session = ConnectionSession();
  final ShareSession _shareSession = ShareSession();
  final ControlSession _controlSession = ControlSession();
  final PermissionGuard _permissions = PermissionGuard();
  final LanDiscovery _lan = LanDiscovery();
  final BlePairing _ble = BlePairing();
  final ScreenMediaController _screenMedia = ScreenMediaController();
  final TextEditingController _codeController = TextEditingController();
  final MiuixLayerBackdrop _navBackdrop = MiuixLayerBackdrop();
  Timer? _uiRefreshTimer;
  bool _pairCodeExpired = false;
  bool _discoveryReady = false;
  bool _notificationReady = false;
  String _status = '';
  bool _hostConnected = false;
  bool _hostConnectionEnded = false;
  bool _remoteConnected = false;
  bool _connectingRemote = false;
  bool _isControlHost = false;
  bool _hostLanStarting = false;
  String? _trustedControlHost;
  LanEndpoint? _discovered;
  String? _lastDiscoveredKey;
  int _bottomIndex = 0;
  int _roleIndex = 0;
  // 玻璃导航默认开启；是否真正采样由切页动画和旧系统降级决定。
  bool _glassBackdropActive = true;
  bool _tabTransitioning = false;
  bool _secondaryRouteActive = false;
  final GlobalKey _bodyKey = GlobalKey();
  int _pageSlide = 1;
  late final AnimationController _pageTransition;
  Timer? _permissionRefreshTimer;
  bool _permissionCheckInFlight = false;
  bool _projectionOpen = false;
  Size? _remoteScreenSize;
  Timer? _screenReconnectTimer;
  int _screenReconnectAttempts = 0;
  Timer? _hostControlDisconnectTimer;

  /// 切页变换期间暂停底部玻璃的整树像素快照；导航继续使用上一帧模糊结果，
  /// 避免每帧 toImageSync 与页面透明度/位移同时抢占 GPU。
  bool get _backdropCaptureEnabled =>
      _glassBackdropActive &&
      !_tabTransitioning &&
      !_secondaryRouteActive &&
      !PlatformCompatibility.instance.legacyUi;

  @override
  void initState() {
    super.initState();
    _pageTransition = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      value: 1,
    )..addStatusListener((status) {
        if (status != AnimationStatus.completed &&
            status != AnimationStatus.dismissed) {
          return;
        }
        if (_tabTransitioning && mounted) {
          setState(() => _tabTransitioning = false);
          BugReportController.instance.setTabTransitioning(false);
        }
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _evaluateGlassBackdrop(),
        );
      });
    _controlSession.onControlEvent = (event) {
      ControlInjectionController.instance.inject(event);
    };
    _controlSession.addListener(_onRemoteControlConnectionChanged);
    _shareSession.onScreenCaptureStateChanged =
        _handleScreenCaptureStateChanged;
    _shareSession.onScreenKeyframeRequested = () {
      // 被控端收到主控端的关键帧请求时，先补发当前采集分辨率，再立即刷新 I 帧。
      final captureSize = _screenMedia.captureSize;
      if (_screenMedia.captureActive && captureSize != null) {
        _shareSession.sendScreenCaptureState(
          active: true,
          width: captureSize.width.round(),
          height: captureSize.height.round(),
        );
        unawaited(_screenMedia.sendCachedCodecConfig());
      }
      unawaited(_screenMedia.requestSyncFrame());
    };
    _shareSession.onScreenChannelDisconnected =
        _handleScreenChannelDisconnected;
    _screenMedia.onLocalCaptureStopped = () {
      _shareSession.sendScreenCaptureState(
        active: false,
        reason: '被控端已停止屏幕采集',
      );
    };
    _shareSession.onPeerConnected = (peer, {required incoming}) {
      unawaited(
        ConnectionHistoryStore.instance.record(
          peerName: peer.displayName,
          host: peer.host,
          port: peer.port,
          direction: incoming
              ? ConnectionHistoryDirection.incoming
              : ConnectionHistoryDirection.outgoing,
        ),
      );
    };
    _ble.advertised.listen((ad) => _pair.acceptPeerCode(ad.code));
    _lan.found.listen((endpoint) {
      if (endpoint.pairingCode != null) {
        _pair.acceptPeerCode(endpoint.pairingCode!);
      }
      final discoveryKey =
          '${endpoint.host}:${endpoint.port}:${endpoint.deviceId ?? ''}';
      final shouldRefreshStatus = mounted &&
          discoveryKey != _lastDiscoveredKey &&
          !_connectingRemote &&
          !_remoteConnected;
      _discovered = endpoint;
      _lastDiscoveredKey = discoveryKey;
      if (shouldRefreshStatus) {
        setState(() {
          _status = '已发现被控端：${endpoint.displayName}（${endpoint.host}）';
        });
      }
    });
    _lan.onPeerClosed = (endpoint) {
      _pair.markConnectionClosed();
      if (mounted && _isControlHost) {
        setState(() {
          _hostConnected = false;
          _hostConnectionEnded = true;
        });
      }
    };
    unawaited(_pair.init().then((_) {
      if (!mounted) return;
      setState(() {});
    }));
    unawaited(AccountController.instance.init());
    unawaited(
        NotificationController.instance.getInitialOpenShare().then((openShare) {
      if (!mounted || !openShare) return;
      setState(() => _bottomIndex = 1);
      BugReportController.instance.setActiveTab('分享');
    }));
    unawaited(_checkInitialPermissions());
    WidgetsBinding.instance.addObserver(this);
    _permissionRefreshTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _refreshPermissions(),
    );
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _evaluateGlassBackdrop());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final shouldShow = await AnnouncementStore.shouldShow(
        UpdateAnnouncementDialog.announcementContentKey,
      );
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

  Future<void> _checkInitialPermissions() => _refreshPermissions();

  Future<void> _refreshPermissions() async {
    if (_permissionCheckInFlight) return;
    _permissionCheckInFlight = true;
    try {
      final discoveryReady = await _permissions.checkDiscovery();
      final notificationReady = await _permissions.checkNotifications();
      if (!mounted) return;

      final becameReady = discoveryReady && !_discoveryReady;
      if (!discoveryReady && mounted && !_remoteConnected && !_hostConnected) {
        final localNetworkGranted = await _permissions.isLocalNetworkGranted();
        setState(() {
          _discoveryReady = false;
          _notificationReady = notificationReady;
          _status = localNetworkGranted
              ? '需要授权附近设备、位置和蓝牙权限后，才能发现同一局域网设备'
              : '需要允许“本地网络”权限，才能发现并连接局域网设备';
        });
      } else if (mounted) {
        setState(() {
          _discoveryReady = true;
          _notificationReady = notificationReady;
        });
      }
      if (becameReady) {
        await _lan.startDiscovery();
      }
    } catch (_) {
      // 权限状态查询失败时保留当前 UI 状态，下一轮继续检测。
    } finally {
      _permissionCheckInFlight = false;
    }
  }

  Future<void> _ensureDiscovery() async {
    bool ready = false;
    try {
      ready = await _permissions.ensureDiscovery();
    } catch (_) {
      ready = false;
    }
    if (ready) {
      await _lan.startDiscovery();
    }
    if (!mounted) return;
    if (ready) {
      final discoveryError = _lan.discoveryError;
      setState(() {
        _discoveryReady = true;
        if (discoveryError != null) {
          _status = '局域网发现监听启动失败：$discoveryError';
        } else if (_status.contains('权限')) {
          _status = '';
        }
      });
      return;
    }
    final localNetworkGranted = await _permissions.isLocalNetworkGranted();
    setState(() {
      _discoveryReady = false;
      _status = localNetworkGranted
          ? '需要授权附近设备、位置和蓝牙权限后，才能发现同一局域网设备'
          : '需要允许“本地网络”权限，才能发现并连接局域网设备';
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
    if (!await _ensureAccount(context) || !mounted) return;
    await _ensureDiscovery();
    if (!_discoveryReady) return;
    await _ensureNotifications();
    if (!_notificationReady) return;

    final result = _pair.startHost();
    if (!result.ok) {
      if (mounted) {
        unawaited(
          NativeFallback.showMessage(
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
      _hostConnectionEnded = false;
      _remoteConnected = false;
      _isControlHost = true;
      _status = '';
    });
    unawaited(_startLanHost(code));
  }

  Future<void> _startLanHost(String code) {
    if (_hostLanStarting) return Future<void>.value();
    _hostLanStarting = true;
    return _startLanHostRun(code).whenComplete(() {
      _hostLanStarting = false;
    });
  }

  Future<void> _startLanHostRun(String code) async {
    // 必须在 TCP 监听启动前注册，避免首个入站连接早于回调赋值而被默认放行。
    _lan.confirmIncoming = (socket, remote) async {
      final allowed = await _confirmControlIncoming(socket, remote);
      if (allowed) {
        _trustedControlHost = remote.host;
        _shareSession.autoAcceptIncoming = true;
        _shareSession.trustedIncomingHost = remote.host;
        _controlSession.attachSocket(socket, remote);
        unawaited(_controlSession.sendConnectionAccepted());
      }
      return allowed;
    };

    LanEndpoint? endpoint;
    try {
      endpoint = await _lan.startHost(
        pairingCode: code,
        nickname: localAccountNickname(),
      );
    } catch (error) {
      unawaited(_controlSession.stop());
      if (mounted) {
        setState(() {
          _isControlHost = false;
          _hostConnected = false;
          _hostConnectionEnded = false;
          _status = '局域网监听启动失败：$error';
        });
      }
      return;
    }
    _session.attach(video: false, control: true, remote: endpoint);
    await _controlSession.startHost();
    unawaited(RemoteServiceController.instance.start());

    // 控制配对成功后，投屏/文件通道仍保持监听；主控端只在用户主动接收画面
    // 或使用分享功能时连接。控制确认回调会把来源 IP 加入信任，在此之前不得
    // 对所有分享连接自动放行。
    _shareSession.autoAcceptIncoming = false;
    _shareSession.trustedIncomingHost = null;
    _shareSession.confirmIncoming = _confirmShareIncoming;
    _shareSession.attachMediaController(_screenMedia);
    try {
      await _shareSession.startHost(nickname: localAccountNickname());
    } catch (error) {
      BugReportController.instance.log('投屏通道启动失败：$error');
    }

    _ble.emitHostAdvertisement(code: code, endpoint: endpoint);
  }

  Future<bool> _confirmControlIncoming(
      Socket socket, LanEndpoint endpoint) async {
    // 同一已确认主控端断线后的自动重连不再重复弹窗；不同设备或用户曾拒绝时仍需确认。
    if (_trustedControlHost == endpoint.host && !_controlSession.isConnected) {
      BugReportController.instance.log(
        '已信任主控端 ${endpoint.host} 自动重连，跳过重复确认',
      );
      return true;
    }

    final peer = _discovered?.host == endpoint.host ? _discovered! : endpoint;
    if (!mounted) return false;
    final result = await showEchoConfirmDialog(
      context,
      title: '连接请求',
      message: '${peer.displayName}（${endpoint.host}）正在与你发生连接，是否允许？',
      confirmText: '允许',
      cancelText: '拒绝',
    );
    final allowed = result ?? false;
    if (!allowed && _trustedControlHost == endpoint.host) {
      _trustedControlHost = null;
    }
    return allowed;
  }

  Future<bool> _confirmShareIncoming(LanEndpoint peer) async {
    final result = await showEchoConfirmDialog(
      context,
      title: '连接请求',
      message: '${peer.displayName}（${peer.host}）正在与你分享连接，是否允许？',
      confirmText: '允许',
      cancelText: '拒绝',
    );
    return result ?? false;
  }

  Future<bool> _confirmOutgoing(LanEndpoint endpoint) async {
    final result = await showEchoConfirmDialog(
      context,
      title: '确认连接',
      message: '将连接 ${endpoint.displayName}（${endpoint.host}），是否继续？',
      confirmText: '连接',
      cancelText: '取消',
    );
    return result ?? false;
  }

  void _onRemoteControlConnectionChanged() {
    if (!mounted) return;
    final connected = _controlSession.isConnected;

    // 本机是被控端时，ControlSession 的入站连接不能改写主控端的
    // _remoteConnected，否则被控端页面会错误显示“作为主控端已连接”。
    if (_isControlHost) {
      if (!connected && _hostConnected) {
        _hostControlDisconnectTimer?.cancel();
        if (_controlSession.peerEndedManually) {
          // 主控端主动结束不是弱网抖动：清除同 IP 自动信任，之后重新连接
          // 必须再次经过被控端确认。
          _trustedControlHost = null;
          _shareSession.autoAcceptIncoming = false;
          _shareSession.trustedIncomingHost = null;
          _shareSession.autoReconnect = false;
          unawaited(_shareSession.disconnect());
          setState(() {
            _hostConnected = false;
            _hostConnectionEnded = true;
            _status = '主控端已结束连接';
          });
          return;
        }
        setState(() {
          _hostConnected = false;
          _hostConnectionEnded = true;
          _status = '主控端连接短暂中断，正在等待自动恢复…';
        });
        _hostControlDisconnectTimer =
            Timer(const Duration(seconds: 3), () async {
          if (!mounted || _hostConnected) return;
          _shareSession.autoAcceptIncoming = false;
          _shareSession.trustedIncomingHost = null;
          _shareSession.autoReconnect = false;
          await _shareSession.disconnect();
          if (mounted) {
            setState(() => _status = '主控端连接已断开');
          }
        });
      } else if (connected && !_hostConnected) {
        _hostControlDisconnectTimer?.cancel();
        setState(() {
          _hostConnected = true;
          _hostConnectionEnded = false;
          _status = '主控端已连接，可开始屏幕采集';
        });
      }
      return;
    }

    if (!connected) {
      final rejection = _controlSession.rejectionReason;
      if (rejection != null) {
        _hostControlDisconnectTimer?.cancel();
        setState(() {
          _remoteConnected = false;
          _status = _connectionRejectionText(rejection);
        });
        unawaited(_screenMedia.releaseDecoder());
        return;
      }
      if (_remoteConnected) {
        if (_controlSession.isReconnecting) {
          // 控制通道正在自动重连时保留投屏解码器和画面通道，避免一次短暂
          // Wi-Fi 抖动把正在进行的投屏整体拆掉。
          setState(() => _status = '控制通道短暂中断，正在自动恢复…');
        } else {
          setState(() {
            _remoteConnected = false;
            _status = '被控端连接已断开';
          });
          unawaited(_screenMedia.releaseDecoder());
        }
      }
    } else if (connected && _controlSession.isAccepted) {
      final wasReconnecting = _status.contains('短暂中断');
      if (!_remoteConnected) {
        setState(() {
          _remoteConnected = true;
          _status = '局域网连接已建立';
        });
      } else if (wasReconnecting) {
        setState(() => _status = '控制通道已恢复，正在恢复投屏画面…');
      }
      if (_projectionOpen &&
          (!_shareSession.isConnected || !_shareSession.isAuthenticated)) {
        unawaited(_reconnectScreenChannelIfNeeded());
      }
    }
  }

  String _connectionRejectionText(String reason) {
    switch (reason) {
      case ConnectionOfferReasons.userDenied:
        return '对方已拒绝本次连接，不会自动重复请求';
      case ConnectionOfferReasons.duplicate:
        return '连接请求正在处理中，请等待对方确认';
      case ConnectionOfferReasons.busy:
      case ConnectionOfferReasons.alreadyConnected:
        return '对方已有设备连接，重复请求已自动屏蔽';
      case ConnectionOfferReasons.tieLost:
        return '两台设备同时发起连接，本次由另一侧受理';
      default:
        return '连接已被对方拒绝，不会自动重复请求';
    }
  }

  Future<void> _connectRemote() async {
    if (_connectingRemote) return;
    _connectingRemote = true;
    try {
      await _connectRemoteInternal();
    } finally {
      if (mounted) {
        setState(() => _connectingRemote = false);
      }
    }
  }

  Future<void> _connectRemoteInternal() async {
    if (!await _ensureAccount(context) || !mounted) return;
    await _ensureDiscovery();
    if (!_discoveryReady) return;

    final endpoint = _discovered;
    if (endpoint == null) {
      final discoveryError = _lan.discoveryError;
      setState(() {
        if (discoveryError != null) {
          _status = '局域网发现监听异常：$discoveryError';
        } else if (!_lan.isDiscovering) {
          _status = '局域网发现监听未启动，请重新进入主控页或检查本地网络权限';
        } else {
          _status = '尚未发现局域网内的被控端设备；请确认被控端已启动且与本机在同一可互通 Wi-Fi';
        }
      });
      return;
    }
    if (endpoint.pairingCode != null) {
      _pair.acceptPeerCode(endpoint.pairingCode!);
    }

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
    var tcpChannelReady = false;
    try {
      if (endpoint.host == '0.0.0.0' || !endpoint.isValid) {
        setState(() => _status = '发现的被控端地址无效，请确认两台设备处于同一Wi-Fi');
        return;
      }
      final confirmed = await _confirmOutgoing(endpoint);
      if (!mounted) return;
      if (!confirmed) {
        setState(() => _status = '已取消连接');
        return;
      }
      _lan.markOutgoingAttempt(endpoint);
      BugReportController.instance.log(
        '主控端开始连接控制通道：${endpoint.host}:${endpoint.port}，'
        '候选地址 ${endpoint.connectionHosts.join(', ')}，'
        '本机地址 ${_lan.localAddresses.join(', ')}',
      );
      await endpoint.connect();
      tcpChannelReady = true;
      _isControlHost = false;
      await _controlSession.connect(endpoint);
      BugReportController.instance.log('主控端控制通道已确认建立');
      _lan.clearOutgoingAttempt();
      _session.attach(video: false, control: true, remote: endpoint);
      setState(() {
        _remoteConnected = true;
        _status = '控制通道已建立，可接收被控端画面';
      });
    } catch (error) {
      final rejection = _controlSession.rejectionReason;
      final errorText = error.toString();
      final acceptanceTimeout = tcpChannelReady &&
          (error is TimeoutException ||
              errorText.contains(ControlSession.acceptanceTimeoutMessage));
      final tcpTimeout = !tcpChannelReady &&
          (error is TimeoutException ||
              errorText.contains('超时') ||
              errorText.toLowerCase().contains('timed out'));
      final connectionRefused = errorText.contains('Connection refused') ||
          errorText.contains('连接被拒绝');
      final networkUnreachable = errorText.contains('Network is unreachable') ||
          errorText.contains('No route to host') ||
          errorText.contains('网络不可达');
      BugReportController.instance.log(
        '主控端连接失败：$error；TCP 已建立=$tcpChannelReady，'
        '目标=${endpoint.host}:${endpoint.port}，'
        '候选=${endpoint.connectionHosts.join(', ')}，'
        '本机=${_lan.localAddresses.join(', ')}',
      );
      _lan.clearOutgoingAttempt();
      unawaited(_controlSession.stop());
      if (!mounted) return;
      setState(() {
        _remoteConnected = false;
        _status = rejection != null
            ? _connectionRejectionText(rejection)
            : acceptanceTimeout
                ? '等待被控端确认连接超时，请确认被控端已允许连接后重试'
                : tcpTimeout
                    ? '无法连接被控端：请确认两台手机在同一可互通 Wi-Fi，关闭 VPN/私人 DNS，路由器未开启 AP 隔离或访客网络，并保持被控端在控制页'
                    : connectionRefused
                        ? '被控端已被发现，但控制端口未就绪；请在被控端重新开启控制页后重试'
                        : networkUnreachable
                            ? '本机当前没有可用的局域网路由，请检查 Wi-Fi、移动数据、VPN 或私人 DNS 后重试'
                            : errorText.contains('不能连接自己')
                                ? '无法与自己进行连接'
                                : '局域网连接失败：$error';
      });
    }
  }

  Future<void> _ensureScreenChannel() async {
    final controlEndpoint = _controlSession.peer;
    if (controlEndpoint == null || !controlEndpoint.isValid) {
      throw StateError('控制通道缺少有效对端地址');
    }

    final sameControlPeer = _shareSession.isConnected &&
        _shareSession.isAuthenticated &&
        _shareSession.connectedHost == controlEndpoint.host;
    if (sameControlPeer) {
      _session.attach(
        video: true,
        control: true,
        remote: controlEndpoint,
      );
      return;
    }

    if (_shareSession.isConnected) {
      await _shareSession.disconnect();
    }

    final videoEndpoint = LanEndpoint(
      host: controlEndpoint.host,
      port: ShareSession.servicePort,
      model: controlEndpoint.model,
      nickname: controlEndpoint.nickname,
      deviceId: controlEndpoint.deviceId,
      androidId: controlEndpoint.androidId,
      imei: controlEndpoint.imei,
    );
    _shareSession.attachMediaController(_screenMedia);
    // 投屏通道只在用户主动接收画面时建立；不使用分享会话的后台自动重连，
    // 但全屏页仍在前台时由本页做有限退避恢复。
    _shareSession.screenChannelWanted = true;
    await _shareSession.connect(videoEndpoint, autoReconnect: false);
    _screenReconnectAttempts = 0;
    _session.attach(
      video: true,
      control: true,
      remote: controlEndpoint,
    );
  }

  void _handleScreenChannelDisconnected() {
    if (!_projectionOpen ||
        !_remoteConnected ||
        !_controlSession.isConnected ||
        !_controlSession.isAccepted) {
      return;
    }
    _scheduleScreenChannelReconnect();
  }

  void _scheduleScreenChannelReconnect() {
    if (_screenReconnectTimer != null || !_projectionOpen) return;
    final attempt = _screenReconnectAttempts++;
    const delays = <int>[1, 2, 4, 5];
    final seconds = delays[attempt.clamp(0, delays.length - 1)];
    BugReportController.instance.log('投屏通道异常断开，${seconds}s 后尝试恢复');
    _screenReconnectTimer = Timer(Duration(seconds: seconds), () async {
      _screenReconnectTimer = null;
      await _reconnectScreenChannelIfNeeded();
    });
  }

  Future<void> _reconnectScreenChannelIfNeeded() async {
    if (!_projectionOpen ||
        !mounted ||
        !_remoteConnected ||
        !_controlSession.isConnected ||
        !_controlSession.isAccepted) {
      return;
    }
    if (_shareSession.isConnected && _shareSession.isAuthenticated) return;
    try {
      await _ensureScreenChannel();
      if (!mounted) return;
      if (!_screenMedia.decoderActive && _remoteScreenSize != null) {
        await _screenMedia.prepareDecoder(
          width: _remoteScreenSize!.width.round(),
          height: _remoteScreenSize!.height.round(),
        );
      }
      _screenMedia.requestRemoteKeyFrame();
      if (mounted) {
        setState(() => _status = '投屏通道已恢复，等待画面…');
      }
    } catch (error) {
      BugReportController.instance.log('投屏通道恢复失败：$error');
      if (_projectionOpen) _scheduleScreenChannelReconnect();
    }
  }

  Future<void> _disconnectRemote() async {
    _screenReconnectTimer?.cancel();
    _screenReconnectTimer = null;
    _screenReconnectAttempts = 0;
    _hostControlDisconnectTimer?.cancel();
    _hostControlDisconnectTimer = null;
    _projectionOpen = false;
    _remoteScreenSize = null;
    await _discovered?.close();
    _lan.clearOutgoingAttempt();
    await _controlSession.sendConnectionEnded();
    await _controlSession.stop();
    _shareSession.autoReconnect = false;
    await _shareSession.disconnect();
    _shareSession.autoAcceptIncoming = false;
    _shareSession.trustedIncomingHost = null;
    await _screenMedia.releaseDecoder();
    _session.reset();
    _discovered = null;
    _lastDiscoveredKey = null;
    if (mounted) {
      setState(() {
        _remoteConnected = false;
        _hostConnected = false;
        _isControlHost = false;
        _status = '主控连接已结束';
      });
    }
  }

  Future<void> _startScreenCapture() async {
    bool granted = false;
    try {
      granted = await _screenMedia.requestProjection();
    } catch (error) {
      BugReportController.instance.log('无法发起屏幕采集授权：$error');
      return;
    }
    if (!granted) {
      if (mounted) setState(() {});
      return;
    }
    try {
      final captureSize = await _screenMedia.startCapture(
        // 传 0 时由原生侧读取被控机真实显示分辨率，并按编码器能力兜底。
        width: 0,
        height: 0,
        fps: 60,
        bitrate: 16000000,
      );
      _shareSession.sendScreenCaptureState(
        active: true,
        width: captureSize?.width.round(),
        height: captureSize?.height.round(),
      );
      if (mounted) setState(() {});
    } catch (error) {
      BugReportController.instance.log('屏幕采集启动失败：$error');
    }
  }

  Future<void> _toggleScreenDecoder() async {
    if (!_remoteConnected || !_controlSession.isConnected) return;

    if (_screenMedia.decoderActive) {
      await _screenMedia.releaseDecoder();
      if (mounted) setState(() {});
      return;
    }

    try {
      await _ensureScreenChannel();
      if (!mounted) return;
      // 先准备纹理；若已收到被控端真实采集分辨率，直接按真实分辨率配置解码器，
      // 否则等首帧到达后自动配置，避免 720p 配置与高分辨率画面不匹配。
      final screenSize = _remoteScreenSize;
      if (screenSize != null) {
        await _screenMedia.prepareDecoder(
          width: screenSize.width.round(),
          height: screenSize.height.round(),
        );
      } else {
        await _screenMedia.createDecoderTexture();
      }
      _screenMedia.requestRemoteKeyFrame();
      if (mounted) {
        setState(() => _status = '投屏通道已建立，等待被控端画面…');
      }
    } catch (error) {
      BugReportController.instance.log('投屏通道连接失败：$error');
      if (mounted) {
        _showMessage(context, '投屏通道连接失败，请重试');
        setState(() => _status = '投屏通道建立失败：$error');
      }
    }
  }

  Future<void> _stopScreenCapture() async {
    await _screenMedia.stopCapture();
    _shareSession.sendScreenCaptureState(
      active: false,
      reason: '被控端已停止屏幕采集',
    );
    if (mounted) setState(() {});
  }

  Future<void> _handleScreenCaptureStateChanged(
    bool active,
    String reason, {
    int? width,
    int? height,
  }) async {
    if (!mounted) return;
    if (active) {
      if (width != null && height != null && width > 0 && height > 0) {
        _remoteScreenSize = Size(width.toDouble(), height.toDouble());
      }
      _screenMedia.markRemoteCaptureStarted();
      if (_remoteConnected && _controlSession.isAccepted) {
        try {
          final screenSize = _remoteScreenSize;
          if (screenSize != null) {
            await _screenMedia.prepareDecoder(
              width: screenSize.width.round(),
              height: screenSize.height.round(),
            );
          } else if (!_screenMedia.decoderActive &&
              _screenMedia.textureId == null) {
            await _screenMedia.createDecoderTexture();
          }
          _screenMedia.requestRemoteKeyFrame();
        } catch (error) {
          BugReportController.instance.log('按真实分辨率准备投屏解码器失败：$error');
        }
      }
      if (mounted) setState(() {});
      return;
    }

    _remoteScreenSize = null;
    await _screenMedia.markRemoteCaptureStopped(reason);
    if (_controlSession.isConnected) {
      await _controlSession.stop();
    }
    if (!mounted) return;
    setState(() {
      _remoteConnected = false;
      _status = reason.trim().isEmpty ? '被控端已停止屏幕采集，已断开操控连接' : reason;
    });
  }

  void _openProjectionPage() {
    _projectionOpen = true;
    Navigator.of(context)
        .push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'ProjectionPage'),
        builder: (_) => ProjectionPage(
          screenMedia: _screenMedia,
          controlSession: _controlSession,
          onClose: () => Navigator.of(context).maybePop(),
        ),
      ),
    )
        .whenComplete(() {
      _projectionOpen = false;
      _screenReconnectTimer?.cancel();
      _screenReconnectTimer = null;
      _shareSession.screenChannelWanted = false;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is ModalRoute<void>) {
      appRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshPermissions());
      _controlSession.reconnectNow();
      _shareSession.reconnectNow();
      if (_projectionOpen) {
        unawaited(_reconnectScreenChannelIfNeeded());
      }
    }
  }

  @override
  void didPushNext() {
    if (mounted) setState(() => _secondaryRouteActive = true);
  }

  @override
  void didPopNext() {
    if (mounted) setState(() => _secondaryRouteActive = false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    appRouteObserver.unsubscribe(this);
    _pageTransition.dispose();
    _uiRefreshTimer?.cancel();
    _permissionRefreshTimer?.cancel();
    _screenReconnectTimer?.cancel();
    _hostControlDisconnectTimer?.cancel();
    _ble.dispose();
    _lan.stop();
    _controlSession.removeListener(_onRemoteControlConnectionChanged);
    _controlSession.dispose();
    _shareSession.dispose();
    _screenMedia.dispose();
    _codeController.dispose();
    _navBackdrop.dispose();
    super.dispose();
  }

  void _updateGlassBackdrop(ScrollNotification notification) {
    // 玻璃效果默认常驻；滚动位置只影响内容采样，不再把导航切回实色。
    if (!_glassBackdropActive) {
      setState(() => _glassBackdropActive = true);
    }
  }

  void _evaluateGlassBackdrop() {
    if (!mounted || _glassBackdropActive) return;
    setState(() => _glassBackdropActive = true);
  }

  void _selectTab(int index) {
    if (index == _bottomIndex) return;
    final forward = index > _bottomIndex;
    const tabLabels = ['控制', '分享', '我的'];
    BugReportController.instance.setActiveTab(tabLabels[index]);
    setState(() {
      _bottomIndex = index;
      _pageSlide = forward ? 1 : -1;
      _tabTransitioning = true;
    });
    BugReportController.instance.setTabTransitioning(true);
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _pageTransition.value = 1;
    } else {
      _pageTransition.forward(from: 0);
    }
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _evaluateGlassBackdrop());
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail = AdaptiveLayout.useSideNavigation(context, constraints);
        final legacyUi = PlatformCompatibility.instance.legacyUi;
        final navTheme = MiuixTheme.of(context);
        final navDark = navTheme.colors.background.computeLuminance() < .5;
        final navFill =
            navDark ? const Color(0xFF2C2C2C) : const Color(0xFFFFFFFF);
        // 只做半透明兜底；真正的模糊与内容反射由 MiuixGlass 采样完成。
        // 不使用不透明底色，避免主页面内容滚到栏后时仍像一块普通实色栏。
        final navScrim = navFill.withValues(alpha: navDark ? 0.34 : 0.46);
        // 底栏使用整面薄玻璃反射材质：白色混色层压住背景灰调，
        // softLight/hardLight 提供整体镜面反光，不使用边缘描边或轮廓光。
        final navMaterial = (navDark
                ? MiuixGlassMaterials.puredThinGlassDark
                : MiuixGlassMaterials.puredThinGlassLight)
            .copyWith(blurRadius: 26);

        final Widget legacyNavigation = NavigationBar(
          selectedIndex: _bottomIndex,
          onDestinationSelected: _selectTab,
          destinations: [
            NavigationDestination(
              icon: EchoIcon(
                icon: Icons.touch_app_outlined,
                size: EchoUiSpec.iconSizeNav,
                selected: _bottomIndex == 0,
              ),
              label: '控制',
            ),
            NavigationDestination(
              icon: EchoIcon(
                icon: Icons.screen_share_outlined,
                size: EchoUiSpec.iconSizeNav,
                selected: _bottomIndex == 1,
              ),
              label: '分享',
            ),
            NavigationDestination(
              icon: EchoIcon(
                icon: Icons.person_outline,
                size: EchoUiSpec.iconSizeNav,
                selected: _bottomIndex == 2,
              ),
              label: '我的',
            ),
          ],
        );

        final Widget highNavigation = Padding(
          padding: AdaptiveLayout.bottomBarPadding(constraints),
          child: ClipPath(
            clipper: const ShapeBorderClipper(shape: StadiumBorder()),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: navScrim,
                shape: const StadiumBorder(),
              ),
              child: MiuixGlassNavigationBar(
                // 转场期间停止新增采样以避免 GPU 争抢，但必须保留最近一帧快照；
                // 传 null 会让底栏在弹窗/二级页动画中途退化为实色兜底。
                backdrop: _glassBackdropActive ? _navBackdrop : null,
                material: navMaterial,
                items: [
                  MiuixGlassNavigationItem(
                    icon: EchoIcon(
                      icon: Icons.touch_app_outlined,
                      size: EchoUiSpec.iconSizeNav,
                      selected: _bottomIndex == 0,
                      label: '控制',
                    ),
                    label: '控制',
                    contentDescription: '控制',
                  ),
                  MiuixGlassNavigationItem(
                    icon: EchoIcon(
                      icon: Icons.screen_share_outlined,
                      size: EchoUiSpec.iconSizeNav,
                      selected: _bottomIndex == 1,
                      label: '分享',
                    ),
                    label: '分享',
                    contentDescription: '分享',
                  ),
                  MiuixGlassNavigationItem(
                    icon: EchoIcon(
                      icon: Icons.person_outline,
                      size: EchoUiSpec.iconSizeNav,
                      selected: _bottomIndex == 2,
                      label: '我的',
                    ),
                    label: '我的',
                    contentDescription: '我的',
                  ),
                ],
                selectedIndex: _bottomIndex,
                onSelect: _selectTab,
              ),
            ),
          ),
        );

        return MiuixScaffold(
          containerColor: navTheme.colors.surface,
          topBar: const MiuixSmallTopAppBar(title: 'EchoTone'),
          snackbarHost: NativeFallback.buildSnackbarHost(),
          bottomBar: useRail ? null : (legacyUi ? legacyNavigation : null),
          content: (padding) {
            Widget buildBody(BoxConstraints bodyConstraints) {
              return EchoResponsiveBody(
                scaffoldPadding: padding,
                constraints: bodyConstraints,
                extendBehindBottomBar: !useRail && !legacyUi,
                child: _OptionalLayerBackdropCapture(
                  enabled: _backdropCaptureEnabled,
                  backdrop: _navBackdrop,
                  pixelRatio: 1.0,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      _updateGlassBackdrop(notification);
                      return false;
                    },
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: _pageTransition,
                        child: IndexedStack(
                          key: _bodyKey,
                          index: _bottomIndex,
                          children: [
                            _ControlPanel(
                              roleIndex: _roleIndex,
                              onRoleChanged: (index) {
                                BugReportController.instance.recordUserAction(
                                  '控制页角色切换：${index == 0 ? '主控端' : '被控端'}',
                                );
                                setState(() => _roleIndex = index);
                              },
                              master: MasterTab(
                                permissionsReady: _discoveryReady,
                                status: _status,
                                codeController: _codeController,
                                connected: _remoteConnected &&
                                    _controlSession.isConnected,
                                connecting: _connectingRemote,
                                decoderActive: _screenMedia.decoderActive,
                                screenMedia: _screenMedia,
                                onConnect: _connectRemote,
                                onDisconnect: _disconnectRemote,
                                onOpenSettings:
                                    _permissions.openSettingsIfNeeded,
                                onOpenFullscreen: _openProjectionPage,
                                onToggleDecoder: _toggleScreenDecoder,
                                onControlEvent: (event) =>
                                    _controlSession.sendControlEvent(event),
                              ),
                              host: HostTab(
                                permissionsReady: _discoveryReady,
                                pairingCode: _pair.activeCode,
                                codeExpired: _pair.codeExpired,
                                connected: _hostConnected,
                                connectionEnded: _hostConnectionEnded,
                                starting: _hostLanStarting,
                                errorStatus: _status,
                                captureActive: _screenMedia.captureActive,
                                onStart: _startHost,
                                onToggleCapture: _screenMedia.captureActive
                                    ? _stopScreenCapture
                                    : _startScreenCapture,
                                onOpenAccessibility: ControlInjectionController
                                    .instance.openAccessibilitySettings,
                              ),
                            ),
                            ShareTab(
                              mediaController: _screenMedia,
                              session: _shareSession,
                            ),
                            ProfileTab(active: _bottomIndex == 2),
                          ],
                        ),
                        builder: (context, child) {
                          final progress = Curves.easeOutCubic
                              .transform(_pageTransition.value);
                          return Opacity(
                            opacity: 0.35 + 0.65 * progress,
                            child: Transform.translate(
                              offset:
                                  Offset(_pageSlide * 10 * (1 - progress), 0),
                              child: child,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              );
            }

            final Widget railNavigation = legacyUi
                ? NavigationRail(
                    selectedIndex: _bottomIndex,
                    onDestinationSelected: _selectTab,
                    destinations: const [
                      NavigationRailDestination(
                        icon: Icon(Icons.touch_app_outlined),
                        label: Text('控制'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.screen_share_outlined),
                        label: Text('分享'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.person_outline),
                        label: Text('我的'),
                      ),
                    ],
                  )
                : MiuixNavigationRail(
                    children: [
                      MiuixNavigationRailItem(
                        selected: _bottomIndex == 0,
                        onPressed: () => _selectTab(0),
                        icon: const SizedBox.shrink(),
                        label: '控制',
                      ),
                      MiuixNavigationRailItem(
                        selected: _bottomIndex == 1,
                        onPressed: () => _selectTab(1),
                        icon: const SizedBox.shrink(),
                        label: '分享',
                      ),
                      MiuixNavigationRailItem(
                        selected: _bottomIndex == 2,
                        onPressed: () => _selectTab(2),
                        icon: const SizedBox.shrink(),
                        label: '我的',
                      ),
                    ],
                  );

            if (!useRail && legacyUi) {
              return buildBody(constraints);
            }

            if (!useRail) {
              return Stack(
                children: [
                  buildBody(constraints),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: SafeArea(
                      top: false,
                      child: highNavigation,
                    ),
                  ),
                ],
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                railNavigation,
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

class _OptionalLayerBackdropCapture extends StatelessWidget {
  const _OptionalLayerBackdropCapture({
    required this.enabled,
    required this.backdrop,
    required this.child,
    this.pixelRatio,
  });

  final bool enabled;
  final MiuixLayerBackdrop backdrop;
  final Widget child;
  final double? pixelRatio;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return MiuixLayerBackdropCapture(
      backdrop: backdrop,
      pixelRatio: pixelRatio,
      child: child,
    );
  }
}

class _PageTitle extends StatelessWidget {
  final String title;
  final IconData icon;

  const _PageTitle({required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: EchoUiSpec.sectionTitleGap),
      child: Row(
        children: [
          EchoIcon(
            icon: icon,
            size: EchoUiSpec.iconSizeCard,
            selected: true,
          ),
          const SizedBox(width: EchoUiSpec.spaceMd),
          Expanded(
            child: EchoText(
              title,
              fontSize: EchoUiSpec.fontSizeTitle,
              fontWeight: EchoUiSpec.fontWeightTitle,
            ),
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
    final landscape = AdaptiveLayout.isLandscape(context);
    final viewConstraints = BoxConstraints.tight(MediaQuery.sizeOf(context));
    final scrollPadding = AdaptiveLayout.floatingNavScrollPadding(
      context,
      viewConstraints,
    );
    const title = _PageTitle(
      title: '控制设备',
      icon: Icons.touch_app_outlined,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!landscape) title,
        Expanded(
          child: EchoTabSection(
            tabs: const ['主控端', '被控端'],
            selectedIndex: roleIndex,
            onSelected: onRoleChanged,
            child: SingleChildScrollView(
              padding: scrollPadding,
              physics: const EchoFitContentScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (landscape) ...[
                    title,
                    const SizedBox(height: EchoUiSpec.cardGap),
                  ],
                  EchoLazyIndexedStack(
                    index: roleIndex,
                    children: [master, host],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class ShareTab extends StatefulWidget {
  final ScreenMediaController? mediaController;
  final ShareSession session;

  const ShareTab({
    super.key,
    this.mediaController,
    required this.session,
  });

  @override
  State<ShareTab> createState() => _ShareTabState();
}

class _ShareTabState extends State<ShareTab> with TickerProviderStateMixin {
  late final ShareSession _session = widget.session;
  final PermissionGuard _permissions = PermissionGuard();

  /// 开启分享后的序列动画：备注快速淡出，随后顶部中央圆点横向、纵向展开成按钮。
  late final AnimationController _sharePanelController;

  /// 提示文字与按钮共用同一条 820ms 时间线：开启时先收起，关闭时在按钮缩到 0 后立即渐显。
  late final Animation<double> _hintFade;
  late final Animation<double> _hintSize;
  late final Animation<double> _buttonFade;
  late final Animation<double> _buttonExpand;

  /// 入口按钮是否保留在组件树中；关闭反向动画结束前不能提前移除。
  late bool _entryButtonVisible = _session.isActive;
  bool _opening = true;
  bool _entryAnimating = false;
  bool _shareActionBusy = false;
  Timer? _entryMotionFallback;

  @override
  void initState() {
    super.initState();
    _session.confirmIncoming = _confirmIncoming;
    _session.attachMediaController(widget.mediaController);
    _opening = _session.isActive;
    _sharePanelController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 820),
      value: _session.isActive ? 1 : 0,
    );
    // 开启时备注在前段快速淡出；关闭反向播放到同一区间时立即渐显，按钮收缩与文字出现之间不留停顿。
    _hintFade = Tween<double>(begin: 1, end: 0).animate(
      CurvedAnimation(
        parent: _sharePanelController,
        curve: const Interval(0.0, 0.30, curve: Curves.easeOutCubic),
      ),
    );
    _hintSize = Tween<double>(begin: 1, end: 0).animate(
      CurvedAnimation(
        parent: _sharePanelController,
        curve: const Interval(0.0, 0.30, curve: Curves.easeOutCubic),
      ),
    );
    _buttonFade = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(
        parent: _sharePanelController,
        curve: const Interval(0.22, 0.40, curve: Curves.easeOutCubic),
      ),
    );
    _buttonExpand = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(
        parent: _sharePanelController,
        curve: const Interval(0.30, 0.90, curve: Curves.easeOutCubic),
      ),
    );
    _sharePanelController.addStatusListener((status) {
      if (!mounted) return;
      if (status == AnimationStatus.completed && _opening) {
        _entryMotionFallback?.cancel();
        _entryMotionFallback = null;
        setState(() {
          _entryButtonVisible = true;
          _entryAnimating = false;
        });
      } else if (status == AnimationStatus.dismissed && !_opening) {
        _entryMotionFallback?.cancel();
        _entryMotionFallback = null;
        setState(() {
          _entryButtonVisible = false;
          _entryAnimating = false;
        });
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final ready = await _permissions.ensureDiscovery();
      if (ready && mounted) {
        await _session.startDiscovery();
      }
    });
    _session.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    _entryMotionFallback?.cancel();
    // ShareSession 由 HomePage 持有，离开分享页不能关闭后台投屏/文件通道。
    _session.removeListener(_onSessionChanged);
    _sharePanelController.dispose();
    super.dispose();
  }

  void _onSessionChanged() {
    if (!mounted) return;
    _syncEntryMotion();
  }

  /// 以会话真实状态为准纠正动画状态机。通知可能在异步启停、权限弹窗或
  /// 生命周期切换时被合并/错过；这里同时覆盖“已开启但入口仍被隐藏”和
  /// “关闭动画结束后入口未移除”两类状态错位。
  void _syncEntryMotion() {
    if (!mounted) return;
    final active = _session.isActive;
    final controller = _sharePanelController;

    if (active) {
      if (controller.isCompleted) {
        _entryMotionFallback?.cancel();
        if (!_entryButtonVisible || _entryAnimating) {
          setState(() {
            _entryButtonVisible = true;
            _entryAnimating = false;
          });
        }
        return;
      }
      if (!_entryAnimating || controller.status != AnimationStatus.forward) {
        _startEntryMotion(true);
      }
      return;
    }

    if (controller.isDismissed) {
      _entryMotionFallback?.cancel();
      if (_entryButtonVisible || _entryAnimating) {
        setState(() {
          _entryButtonVisible = false;
          _entryAnimating = false;
        });
      }
      return;
    }
    if (_entryButtonVisible &&
        (!_entryAnimating || controller.status != AnimationStatus.reverse)) {
      _startEntryMotion(false);
    }
  }

  void _startEntryMotion(bool active) {
    if (!mounted) return;
    final controller = _sharePanelController;
    final atTarget = active ? controller.isCompleted : controller.isDismissed;
    final visualReady = active ? _entryButtonVisible : !_entryButtonVisible;
    if (atTarget && _opening == active && !_entryAnimating && visualReady) {
      return;
    }

    _entryMotionFallback?.cancel();
    setState(() {
      _opening = active;
      _entryAnimating = true;
      if (active) _entryButtonVisible = true;
    });

    // 正常时间线为 820ms；若机型卡顿导致 Ticker 长时间不推进，超时后直接
    // 落到终态，避免入口按钮一直停在 0 尺寸或被错误隐藏。
    _entryMotionFallback = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted) return;
      _entryMotionFallback = null;
      if (active) {
        controller.stop();
        controller.value = 1;
        setState(() {
          _entryButtonVisible = true;
          _entryAnimating = false;
        });
      } else {
        controller.stop();
        controller.value = 0;
        setState(() {
          _entryButtonVisible = false;
          _entryAnimating = false;
        });
      }
    });

    // 提示与按钮共用时间线，反向播放时按钮先缩小到 0，随后文字无间隔渐显。
    if (active) {
      controller.forward(from: controller.value);
    } else {
      controller.reverse(from: controller.value);
    }
  }

  Future<void> _stopShare() async {
    if (_shareActionBusy || _entryAnimating) return;
    if (_session.autoAcceptIncoming && _session.trustedIncomingHost != null) {
      _showMessage(context, '主控连接期间投屏与文件通道需保持开启，请先断开主控连接');
      return;
    }
    setState(() => _shareActionBusy = true);
    try {
      await _session.stopHost();
      if (mounted) _syncEntryMotion();
    } catch (error, stackTrace) {
      BugReportController.instance.log('关闭分享失败：$error\n$stackTrace');
      if (mounted) _showMessage(context, '关闭分享失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _shareActionBusy = false);
    }
  }

  Future<bool> _confirmIncoming(LanEndpoint peer) async {
    final result = await showEchoConfirmDialog(
      context,
      title: '连接请求',
      message: '${peer.displayName}（${peer.host}）正在与你分享连接，是否允许？',
      confirmText: '允许',
      cancelText: '拒绝',
    );
    return result ?? false;
  }

  Future<void> _openWorkspace() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'ShareWorkspacePage'),
        builder: (context) => _ShareWorkspacePage(session: _session),
      ),
    );
  }

  Future<void> _startShare() async {
    if (_shareActionBusy || _entryAnimating) return;
    if (!await _ensureAccount(context) || !mounted) return;
    final discoveryReady = await _permissions.ensureDiscovery();
    if (!discoveryReady || !mounted) {
      if (mounted) {
        _showMessage(context, '请允许附近设备、位置和本地网络权限后再开启分享');
      }
      return;
    }
    final notificationReady = await _permissions.ensureNotifications();
    if (!notificationReady || !mounted) {
      if (mounted) _showMessage(context, '请允许通知权限，以便后台分享时显示状态');
      return;
    }
    if (!mounted) return;
    setState(() => _shareActionBusy = true);
    try {
      await _session.startHost(nickname: localAccountNickname());
      if (mounted) _syncEntryMotion();
    } catch (error, stackTrace) {
      BugReportController.instance.log('开启分享失败：$error\n$stackTrace');
      if (mounted) {
        _showMessage(context, '开启分享失败，请检查网络、端口占用或权限后重试');
      }
    } finally {
      if (mounted) setState(() => _shareActionBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final miuixTheme = MiuixTheme.of(context);
    final colors = miuixTheme.colors;
    final viewConstraints = BoxConstraints.tight(MediaQuery.sizeOf(context));
    final active = _session.isActive;
    final controllerRunning = active
        ? _sharePanelController.status == AnimationStatus.forward
        : _sharePanelController.status == AnimationStatus.reverse;
    final controllerAtTarget = active
        ? _sharePanelController.isCompleted
        : _sharePanelController.isDismissed;
    final needsMotionSync = active
        ? ((controllerAtTarget && !_entryButtonVisible) ||
            (!controllerAtTarget && (!_entryAnimating || !controllerRunning)))
        : ((controllerAtTarget && _entryButtonVisible) ||
            (!controllerAtTarget && (!_entryAnimating || !controllerRunning)));
    if (needsMotionSync) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncEntryMotion());
    }
    // 开启期间以会话状态为准，避免动画回调丢失时入口被卸载；关闭反向播放
    // 期间仍保留 _entryButtonVisible，直到收缩结束才移除。
    final entryVisible = _entryButtonVisible || active;
    final scrollPadding = AdaptiveLayout.floatingNavScrollPadding(
      context,
      viewConstraints,
    );
    return AnimatedBuilder(
      animation: _sharePanelController,
      builder: (context, _) {
        return ListenableBuilder(
          listenable: _session,
          builder: (context, _) {
            final shareActionBlocked = _entryAnimating || _shareActionBusy;
            return SingleChildScrollView(
              padding: scrollPadding,
              physics: const EchoFitContentScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _PageTitle(
                    title: '分享',
                    icon: Icons.screen_share_outlined,
                  ),
                  const SizedBox(height: EchoUiSpec.cardGap),
                  EchoCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        EchoCardHeader(
                          icon: Icons.wifi_outlined,
                          title: '局域网聊天与文件传输',
                          subtitle: _session.status,
                        ),
                        const SizedBox(height: EchoUiSpec.spaceLg),
                        if (_session.isActive)
                          IgnorePointer(
                            ignoring: shareActionBlocked,
                            child: SizedBox(
                              width: double.infinity,
                              child: EchoButton(
                                onPressed: _stopShare,
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    EchoIcon(
                                      icon: Icons.stop_circle_outlined,
                                      size: EchoUiSpec.iconSizeButton,
                                    ),
                                    SizedBox(width: EchoUiSpec.spaceSm),
                                    EchoText('关闭本机分享'),
                                  ],
                                ),
                              ),
                            ),
                          )
                        else
                          IgnorePointer(
                            ignoring: shareActionBlocked,
                            child: SizedBox(
                              width: double.infinity,
                              child: EchoButton(
                                onPressed: _startShare,
                                colors: MiuixButtonDefaults.buttonColorsPrimary(
                                    context),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    EchoIcon(
                                      icon: Icons.wifi_tethering_outlined,
                                      size: EchoUiSpec.iconSizeButton,
                                    ),
                                    SizedBox(width: EchoUiSpec.spaceSm),
                                    EchoText('开启本机分享'),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: EchoUiSpec.spaceMd),
                  if (entryVisible)
                    FadeTransition(
                      opacity: _buttonFade,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          const finalRadius = MiuixButtonDefaults.cornerRadius;
                          // 圆角值全程固定为最终值；小尺寸下由系统自动收敛为正圆，
                          // 不再对圆角做插值，避免展开末段重新切角。
                          const dotSize = 14.0;
                          const finalHeight = EchoUiSpec.touchTargetMin;
                          final maxWidth = constraints.maxWidth;
                          final buttonColors =
                              MiuixButtonDefaults.buttonColorsPrimary(context);
                          return AnimatedBuilder(
                            animation: _buttonExpand,
                            builder: (context, _) {
                              final t = Curves.easeOutCubic.transform(
                                _buttonExpand.value,
                              );
                              final isClosing = _sharePanelController.status ==
                                  AnimationStatus.reverse;
                              // 关闭时收缩到 0 而不是保留起始圆点，避免结束前多出一个圆点。
                              final minSize = isClosing ? 0.0 : dotSize;
                              final width = minSize + (maxWidth - minSize) * t;
                              final height =
                                  minSize + (finalHeight - minSize) * t;
                              // 开启时文字在展开前段同步淡入；关闭时随收缩快速淡出。
                              final contentOpacity = isClosing
                                  ? (t / 0.35).clamp(0.0, 1.0).toDouble()
                                  : (t / 0.50).clamp(0.0, 1.0).toDouble();
                              final leadingOpacity =
                                  isClosing ? 0.0 : 1 - contentOpacity;
                              return Align(
                                alignment: Alignment.topCenter,
                                child: Material(
                                  color: buttonColors.color,
                                  borderRadius:
                                      BorderRadius.circular(finalRadius),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: EchoHaptic.tapGuard(_openWorkspace),
                                    borderRadius:
                                        BorderRadius.circular(finalRadius),
                                    child: SizedBox(
                                      width: width,
                                      height: height,
                                      child: OverflowBox(
                                        alignment: Alignment.center,
                                        minWidth: 0,
                                        maxWidth: double.infinity,
                                        minHeight: 0,
                                        maxHeight: double.infinity,
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            Opacity(
                                              opacity: contentOpacity,
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons.swap_horiz_outlined,
                                                    size: EchoUiSpec
                                                        .iconSizeButton,
                                                    color: buttonColors
                                                        .contentColor,
                                                  ),
                                                  const SizedBox(
                                                      width:
                                                          EchoUiSpec.spaceSm),
                                                  EchoText(
                                                    '进入设备与消息',
                                                    color: buttonColors
                                                        .contentColor,
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Opacity(
                                              opacity: leadingOpacity,
                                              child: Transform.scale(
                                                scale: 0.55 + 0.45 * t,
                                                child: Icon(
                                                  Icons.swap_horiz_outlined,
                                                  size:
                                                      EchoUiSpec.iconSizeButton,
                                                  color:
                                                      buttonColors.contentColor,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  SizeTransition(
                    sizeFactor: _hintSize,
                    alignment: Alignment.topCenter,
                    child: FadeTransition(
                      opacity: _hintFade,
                      child: IgnorePointer(
                        ignoring: _hintSize.value < 0.01,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: EchoUiSpec.spaceXs,
                              vertical: EchoUiSpec.spaceXs),
                          child: EchoText(
                            '开启本机分享后，可连接同一Wi-Fi下的设备并收发消息、分享文件，或远程连接好友设备收发消息。',
                            color: colors.onSurfaceVariantSummary,
                            fontSize: EchoUiSpec.fontSizeFootnote,
                            textAlign: TextAlign.start,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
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
    final result = await showEchoConfirmDialog(
      context,
      title: '确认连接',
      message: '将连接 ${peer.displayName}（${peer.host}），是否继续？',
      confirmText: '连接',
      cancelText: '取消',
    );
    return result ?? false;
  }

  Future<void> _connect(LanEndpoint peer) async {
    if (widget.session.isSelfPeer(peer)) {
      await showEchoAlertDialog(
        context,
        title: '不能连接自己',
        message: '本机端点不能作为分享对端；请连接同一局域网内的其他手机。',
        actionText: '关闭',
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
      await showEchoAlertDialog(
        context,
        title: '无法连接',
        message: error.toString(),
        actionText: '关闭',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final peers = widget.session.peers
        .where((peer) => !widget.session.isSelfEndpoint(peer))
        .toList();
    final localEndpoint = widget.session.localEndpoint;

    final hasLocal = localEndpoint != null;
    final itemCount = (hasLocal ? 1 : 0) + (peers.isEmpty ? 1 : peers.length);
    final connected = widget.session.isConnected;

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: EchoUiSpec.spaceLg),
      itemCount: itemCount,
      itemBuilder: (context, index) {
        var localIndex = 0;
        if (hasLocal) {
          if (index == 0) {
            return _LocalPeerCard(
              key: const ValueKey('local-endpoint'),
              endpoint: localEndpoint,
            );
          }
          localIndex = 1;
        }
        if (peers.isEmpty) {
          return const EchoEmptyState(
            key: ValueKey('peers-empty'),
            icon: Icons.devices_outlined,
            title: '等待发现局域网设备…',
            subtitle: '同一 Wi-Fi 下开启分享的设备会出现在这里',
          );
        }
        final peer = peers[index - localIndex];
        final isConnectedPeer =
            connected && widget.session.status.contains(peer.host);
        return Padding(
          key: ValueKey('${peer.host}:${peer.port}'),
          padding: const EdgeInsets.only(bottom: EchoUiSpec.cardGap),
          child: _PeerCard(
            peer: peer,
            connected: isConnectedPeer,
            onConnect: () => _connect(peer),
          ),
        );
      },
    );
  }
}

/// 本机端点卡片：固定置顶，禁用态视觉区分，不响应点击。
class _LocalPeerCard extends StatelessWidget {
  const _LocalPeerCard({super.key, required this.endpoint});

  final LanEndpoint endpoint;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    return EchoCard(
      margin: EchoUiSpec.cardMargin.copyWith(bottom: EchoUiSpec.cardGap),
      padding: const EdgeInsets.symmetric(
        horizontal: EchoUiSpec.spaceMd,
        vertical: EchoUiSpec.spaceSm,
      ),
      child: Row(
        children: [
          Container(
            width: EchoUiSpec.leadingBoxSize,
            height: EchoUiSpec.leadingBoxSize,
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(EchoUiSpec.chipCornerRadius),
            ),
            child: const EchoIcon(
              icon: Icons.smartphone_outlined,
              size: EchoUiSpec.iconSizeCard,
              disabled: true,
            ),
          ),
          const SizedBox(width: EchoUiSpec.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EchoText(
                  '${endpoint.displayName}（${endpoint.host}）',
                  fontSize: EchoUiSpec.fontSizeBody,
                  fontWeight: EchoUiSpec.fontWeightTitle,
                  color: colors.onSurfaceVariantSummary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const _PeerTag(text: '本机', neutral: true),
        ],
      ),
    );
  }
}

/// 远端设备卡片：设备标识、连接方式标签、状态与连接操作分层展示。
class _PeerCard extends StatelessWidget {
  const _PeerCard({
    required this.peer,
    required this.connected,
    required this.onConnect,
  });

  final LanEndpoint peer;
  final bool connected;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final title = '${peer.displayName}（${peer.host}）';
    const subtitle = '';

    return EchoCard(
      margin: EchoUiSpec.cardMargin,
      padding: const EdgeInsets.symmetric(
        horizontal: EchoUiSpec.spaceMd,
        vertical: EchoUiSpec.spaceSm,
      ),
      onPressed: connected ? null : onConnect,
      child: Row(
        children: [
          Container(
            width: EchoUiSpec.leadingBoxSize,
            height: EchoUiSpec.leadingBoxSize,
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(EchoUiSpec.chipCornerRadius),
            ),
            child: const EchoIcon(
              icon: Icons.devices_outlined,
              size: EchoUiSpec.iconSizeCard,
              selected: true,
            ),
          ),
          const SizedBox(width: EchoUiSpec.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EchoText(
                  title,
                  fontSize: EchoUiSpec.fontSizeBody,
                  fontWeight: EchoUiSpec.fontWeightTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: EchoUiSpec.spaceXs),
                  EchoText(
                    subtitle,
                    color: colors.onSurfaceVariantSummary,
                    fontSize: EchoUiSpec.fontSizeFootnote,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: EchoUiSpec.spaceMd),
          if (connected)
            const _PeerTag(text: '已连接', neutral: false)
          else
            MiuixTextButton(
              '连接',
              minHeight: 32,
              insideMargin: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 5,
              ),
              onPressed: onConnect,
            ),
        ],
      ),
    );
  }
}

class _PeerTag extends StatelessWidget {
  const _PeerTag({required this.text, this.neutral = false});

  final String text;
  final bool neutral;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final background = neutral
        ? colors.surfaceContainerHigh
        : colors.primary.withValues(alpha: 0.12);
    final foreground =
        neutral ? colors.onSurfaceVariantSummary : colors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: EchoUiSpec.spaceSm,
        vertical: EchoUiSpec.spaceXs,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(EchoUiSpec.badgeCornerRadius),
        border: neutral
            ? Border.all(
                color: colors.outline.withValues(alpha: 0.14),
              )
            : null,
      ),
      child: EchoText(
        text,
        color: foreground,
        fontSize: EchoUiSpec.fontSizeFootnote,
      ),
    );
  }
}

class _MessagePanel extends StatefulWidget {
  final ShareSession session;
  final MiuixSnackbarHostState snackbarHostState;

  const _MessagePanel({
    required this.session,
    required this.snackbarHostState,
  });

  @override
  State<_MessagePanel> createState() => _MessagePanelState();
}

class _MessagePanelState extends State<_MessagePanel> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final PermissionGuard _permissions = PermissionGuard();

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionChanged);
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onSessionChanged() {
    if (!mounted) return;
    // 消息列表、连接状态和输入框可用状态都依赖会话；只滚动不重建会导致
    // 「设备与消息」二级页停在本页时不跟随会话变化。
    setState(() {});
    _scrollToLatest();
  }

  void _scrollToLatest() {
    final controller = _scrollController;
    if (!controller.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !controller.hasClients) return;
      controller.animateTo(
        controller.position.maxScrollExtent,
        // 滚动位置变化属空间类动画，使用空间曲线与时长。
        duration: EchoMotion.spatialDuration,
        curve: EchoMotion.spatialCurve,
      );
    });
  }

  /// 文件保存等反馈只挂在“设备与消息”二级页自己的 Snackbar Host 上，
  /// 避免使用首页全局 Host 后在二级页不可见或层级错位。
  Future<void> _showShareMessage(
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) async {
    if (!mounted) return;
    final result = await widget.snackbarHostState.showSnackbar(
      message,
      actionLabel: actionLabel,
    );
    if (result == MiuixSnackbarResult.actionPerformed) {
      onAction?.call();
    }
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
    if (!await _ensureAccount(context)) return;
    final file = await FilePicker.pickFile();
    final path = file?.path;
    if (path == null) return;
    final localFile = File(path);
    final length = await localFile.length();
    final name = localFile.uri.pathSegments.last;
    final reason = LocalFileAudit.violationReason(name, length);
    if (reason != null) {
      widget.session.rejectFile(name, length, reason);
      if (mounted) {
        unawaited(_showShareMessage(reason));
      }
      return;
    }
    await widget.session.sendFile(localFile);
  }

  Future<void> _saveReceivedFile(
    ShareMessage message, {
    bool permissionRetry = false,
  }) async {
    final path = message.localPath;
    if (path == null || path.isEmpty || !await File(path).exists()) {
      if (mounted) unawaited(_showShareMessage('文件已被清理，无法保存'));
      return;
    }
    final fileName = message.fileName?.trim().isNotEmpty == true
        ? message.fileName!.trim()
        : 'echotone_file';
    try {
      final saved = await ReceivedFileService.instance.saveToDownloads(
        sourcePath: path,
        fileName: fileName,
      );
      if (!mounted) return;
      final savePath = saved.absolutePath?.trim().isNotEmpty == true
          ? saved.absolutePath!.trim()
          : saved.relativePath;
      unawaited(
        _showShareMessage(
          '已保存至$savePath',
          actionLabel: '查看',
          onAction: () =>
              unawaited(ReceivedFileService.instance.openDownloads()),
        ),
      );
    } on PlatformException catch (error) {
      if (error.code == 'PERMISSION_DENIED' && !permissionRetry) {
        final granted = await _permissions.ensureStorage();
        if (granted) {
          await _saveReceivedFile(message, permissionRetry: true);
          return;
        }
      }
      if (!mounted) return;
      unawaited(
        _showShareMessage(
          error.message?.isNotEmpty == true ? error.message! : '保存到下载目录失败',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bubbleMaxWidth = AdaptiveLayout.bubbleMaxWidth(constraints);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: widget.session.messages.isEmpty
                  ? const EchoEmptyState(
                      icon: Icons.chat_bubble_outline,
                      title: '暂无消息',
                      subtitle:
                          '开启本机分享后，可连接同一Wi-Fi下的设备并收发消息、分享文件，或远程连接好友设备收发消息。',
                    )
                  : ListView.separated(
                      controller: _scrollController,
                      padding: const EdgeInsets.symmetric(
                        vertical: EchoUiSpec.spaceLg,
                      ),
                      itemCount: widget.session.messages.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: EchoUiSpec.listRowGap),
                      itemBuilder: (context, index) {
                        final message = widget.session.messages[index];
                        return EchoBubble(
                          key: ValueKey(message.id),
                          message: message,
                          sizeLabel: _formatSize(message.fileSize),
                          maxBubbleWidth: bubbleMaxWidth,
                          onFileTap: message.isFile
                              ? () => _saveReceivedFile(message)
                              : null,
                        );
                      },
                    ),
            ),
            RepaintBoundary(
              child: EchoKeyboardInsetPadding(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    0,
                    EchoUiSpec.spaceMd,
                    0,
                    EchoUiSpec.spaceLg,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: MiuixCard(
                        cornerRadius: EchoUiSpec.controlCornerRadius,
                        insideMargin: const EdgeInsets.symmetric(
                          horizontal: EchoUiSpec.spaceSm,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Material(
                                type: MaterialType.transparency,
                                child: TextField(
                                  controller: _inputController,
                                  style: const TextStyle(
                                    fontSize: EchoUiSpec.fontSizeBody,
                                    height: EchoUiSpec.lineHeightBody,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: '输入消息…',
                                    hintStyle: TextStyle(
                                      color: MiuixTheme.of(context)
                                          .colors
                                          .onSurfaceVariantSummary,
                                      fontSize: EchoUiSpec.fontSizeBody,
                                      height: EchoUiSpec.lineHeightBody,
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
                            ),
                            Semantics(
                              label: '选择要发送的文件',
                              button: true,
                              child: MiuixIconButton(
                                minWidth: AdaptiveLayout.minTouchTarget,
                                minHeight: AdaptiveLayout.minTouchTarget,
                                onPressed: _pickAndSendFile,
                                child: const EchoIcon(
                                  icon: Icons.attach_file_outlined,
                                  size: EchoUiSpec.iconSizeButton,
                                  label: '选择要发送的文件',
                                ),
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
                                child: EchoIcon(
                                  icon: Icons.send_outlined,
                                  size: EchoUiSpec.iconSizeButton,
                                  disabled: !widget.session.isConnected,
                                  label: '发送消息',
                                ),
                              ),
                            ),
                          ],
                        ),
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
  final MiuixSnackbarHostState _snackbarHostState = MiuixSnackbarHostState();

  @override
  void dispose() {
    _snackbarHostState.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return MiuixScaffold(
          snackbarHost: MiuixSnackbarHost(
            state: _snackbarHostState,
            builder: NativeFallback.snackbarBuilder,
          ),
          topBar: MiuixSmallTopAppBar(
            title: '设备与消息',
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
            constraints: constraints,
            child: EchoTabSection(
              tabs: const ['局域网', '远程', '消息'],
              selectedIndex: _sectionIndex,
              onSelected: (index) => setState(() => _sectionIndex = index),
              child: EchoLazyIndexedStack(
                index: _sectionIndex,
                children: [
                  _PeerPanel(session: widget.session),
                  const RemoteSharePanel(),
                  _MessagePanel(
                    session: widget.session,
                    snackbarHostState: _snackbarHostState,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class MasterTab extends StatelessWidget {
  final bool permissionsReady;
  final bool connected;
  final bool connecting;
  final bool decoderActive;
  final ScreenMediaController screenMedia;
  final String status;
  final TextEditingController codeController;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenFullscreen;
  final VoidCallback onToggleDecoder;
  final void Function(ControlEvent event) onControlEvent;

  const MasterTab({
    super.key,
    required this.permissionsReady,
    required this.connected,
    this.connecting = false,
    required this.decoderActive,
    required this.screenMedia,
    required this.status,
    required this.codeController,
    required this.onConnect,
    required this.onDisconnect,
    required this.onOpenSettings,
    required this.onOpenFullscreen,
    required this.onToggleDecoder,
    required this.onControlEvent,
  });

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    // 屏幕采集状态只用于内部日志和按钮态，不在主控页展示提示。
    final visibleStatus = status.contains('屏幕采集') ? '' : status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        EchoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const EchoCardHeader(
                icon: Icons.security_outlined,
                title: '验证码配对',
                subtitle: '需获取网络及定位权限才可使用：网络与定位均用于发现同一 Wi-Fi 或近距离配对设备。',
              ),
              const SizedBox(height: EchoUiSpec.spaceLg),
              MiuixTextField(
                controller: codeController,
                keyboardType: TextInputType.number,
                label: '输入对端 6 位验证码',
                leadingIcon: const Padding(
                  padding: EdgeInsets.only(left: 12, right: 10),
                  child: EchoIcon(icon: Icons.dialpad_outlined),
                ),
                singleLine: true,
                onSubmitted: (_) => onConnect(),
              ),
              const SizedBox(height: EchoUiSpec.spaceLg),
              SizedBox(
                width: double.infinity,
                child: EchoButton(
                  onPressed: connected
                      ? onDisconnect
                      : (connecting ? null : onConnect),
                  colors: connected
                      ? null
                      : MiuixButtonDefaults.buttonColorsPrimary(context),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (connecting && !connected)
                        const SizedBox(
                          width: EchoUiSpec.iconSizeButton,
                          height: EchoUiSpec.iconSizeButton,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        EchoIcon(
                          icon: connected
                              ? Icons.link_off_outlined
                              : Icons.link_outlined,
                          size: EchoUiSpec.iconSizeButton,
                        ),
                      const SizedBox(width: EchoUiSpec.spaceSm),
                      EchoText(connected
                          ? '结束连接'
                          : connecting
                              ? '正在连接…'
                              : '作为主控端，连接对端'),
                    ],
                  ),
                ),
              ),
              if (visibleStatus.isNotEmpty) ...[
                const SizedBox(height: EchoUiSpec.spaceMd),
                EchoText(
                  visibleStatus,
                  color: colors.onSurfaceVariantSummary,
                  fontSize: EchoUiSpec.fontSizeCaption,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: EchoUiSpec.cardGap),
        EchoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const EchoCardHeader(
                icon: Icons.screen_share_outlined,
                title: '被控端画面操控',
                subtitle: '需要连接到被控端后才可开启接收投屏。',
              ),
              if (decoderActive ||
                  (connected && screenMedia.captureStatus.value != null)) ...[
                const SizedBox(height: EchoUiSpec.spaceMd),
                _ControlPreview(
                  media: screenMedia,
                  onExpand: onOpenFullscreen,
                  onControlEvent: onControlEvent,
                ),
              ],
              const SizedBox(height: EchoUiSpec.spaceLg),
              SizedBox(
                width: double.infinity,
                child: EchoButton(
                  onPressed: connected ? onToggleDecoder : null,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      EchoIcon(
                        icon: decoderActive
                            ? Icons.videocam_off_outlined
                            : Icons.videocam_outlined,
                        size: EchoUiSpec.iconSizeButton,
                      ),
                      const SizedBox(width: EchoUiSpec.spaceSm),
                      EchoText(decoderActive ? '停止接收画面' : '接收被控端画面'),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (!permissionsReady) ...[
          const SizedBox(height: EchoUiSpec.cardGap),
          SizedBox(
            width: double.infinity,
            child: EchoButton(
              onPressed: onOpenSettings,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EchoIcon(
                    icon: Icons.settings_outlined,
                    size: EchoUiSpec.iconSizeButton,
                  ),
                  SizedBox(width: EchoUiSpec.spaceSm),
                  EchoText('前往系统设置开启权限'),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _ControlPreview extends StatelessWidget {
  final ScreenMediaController media;
  final VoidCallback onExpand;
  final void Function(ControlEvent event) onControlEvent;

  const _ControlPreview({
    required this.media,
    required this.onExpand,
    required this.onControlEvent,
  });

  @override
  Widget build(BuildContext context) {
    return _ScreenTextureView(
      media: media,
      touchEnabled: false,
      onExpand: onExpand,
      onControlEvent: onControlEvent,
    );
  }
}

class _ScreenTextureView extends StatefulWidget {
  final ScreenMediaController media;
  final bool touchEnabled;
  final bool controlReady;
  final VoidCallback? onExpand;
  final void Function(ControlEvent event)? onControlEvent;

  const _ScreenTextureView({
    required this.media,
    required this.touchEnabled,
    this.controlReady = false,
    this.onExpand,
    this.onControlEvent,
  });

  @override
  State<_ScreenTextureView> createState() => _ScreenTextureViewState();
}

class _ScreenTextureViewState extends State<_ScreenTextureView> {
  Offset? _lastLocal;
  int? _activePointer;

  void _emit(
    Offset local,
    Size imageSize,
    ControlAction action, {
    Offset? previous,
  }) {
    if (!widget.touchEnabled ||
        !widget.controlReady ||
        widget.onControlEvent == null) {
      return;
    }
    final width = imageSize.width <= 0 ? 1.0 : imageSize.width;
    final height = imageSize.height <= 0 ? 1.0 : imageSize.height;
    widget.onControlEvent!(
      ControlEvent(
        action: action,
        x: (local.dx / width).clamp(0.0, 1.0),
        y: (local.dy / height).clamp(0.0, 1.0),
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        previous: previous == null
            ? null
            : ControlPoint(
                x: (previous.dx / width).clamp(0.0, 1.0),
                y: (previous.dy / height).clamp(0.0, 1.0),
              ),
      ),
    );
  }

  // 直接使用指针事件，不等待 Flutter 手势竞技场判定。横滑在达到触摸 slop
  // 前也会持续发送 move，避免被识别成点击或被系统边缘手势抢走。
  void _handlePointerDown(PointerDownEvent event, Size imageSize) {
    if (_activePointer != null) return;
    _activePointer = event.pointer;
    _lastLocal = event.localPosition;
    _emit(event.localPosition, imageSize, ControlAction.down);
  }

  void _handlePointerMove(PointerMoveEvent event, Size imageSize) {
    if (_activePointer != event.pointer) return;
    final previous = _lastLocal;
    _lastLocal = event.localPosition;
    _emit(
      event.localPosition,
      imageSize,
      ControlAction.move,
      previous: previous,
    );
  }

  void _handlePointerUp(PointerUpEvent event, Size imageSize) {
    if (_activePointer != event.pointer) return;
    _emit(event.localPosition, imageSize, ControlAction.up);
    _activePointer = null;
    _lastLocal = null;
  }

  void _handlePointerCancel(PointerCancelEvent event, Size imageSize) {
    if (_activePointer != event.pointer) return;
    _emit(event.localPosition, imageSize, ControlAction.cancel);
    _activePointer = null;
    _lastLocal = null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    return ValueListenableBuilder<int?>(
      valueListenable: widget.media.textureIdNotifier,
      builder: (context, textureId, _) {
        return ValueListenableBuilder<Size?>(
          valueListenable: widget.media.videoSize,
          builder: (context, videoSize, _) {
            return ValueListenableBuilder<int>(
              valueListenable: widget.media.decodedFrameCount,
              builder: (context, decodedFrames, _) {
                return ValueListenableBuilder<String?>(
                  valueListenable: widget.media.captureStatus,
                  builder: (context, captureStatus, _) {
                    return ValueListenableBuilder<bool>(
                      valueListenable: widget.media.remoteCaptureActive,
                      builder: (context, captureActive, _) {
                        final statusText = captureStatus?.trim() ?? '';
                        final stopped = statusText.isNotEmpty;
                        final ready =
                            textureId != null && decodedFrames > 0 && !stopped;
                        final videoWidth = videoSize?.width ?? 0;
                        final videoHeight = videoSize?.height ?? 0;
                        final aspectRatio = videoWidth > 0 && videoHeight > 0
                            ? videoWidth / videoHeight
                            : 16 / 9;

                        Widget content;
                        if (ready) {
                          content = Texture(
                            textureId: textureId,
                            filterQuality: FilterQuality.medium,
                          );
                        } else {
                          content = Container(
                            color: colors.surfaceContainerHigh,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (!stopped)
                                  SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: colors.primary,
                                    ),
                                  )
                                else
                                  Icon(
                                    Icons.screen_share_outlined,
                                    size: 30,
                                    color: colors.onSurfaceVariantSummary,
                                  ),
                                const SizedBox(height: EchoUiSpec.spaceSm),
                                EchoText(
                                  stopped ? statusText : '正在等待被控端画面…',
                                  textAlign: TextAlign.center,
                                  color: colors.onSurfaceVariantSummary,
                                  fontSize: EchoUiSpec.fontSizeCaption,
                                ),
                              ],
                            ),
                          );
                        }

                        final image = AspectRatio(
                          aspectRatio: aspectRatio,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final imageSize = constraints.biggest;
                              Widget screenContent = content;
                              if (ready &&
                                  widget.touchEnabled &&
                                  widget.controlReady &&
                                  captureActive) {
                                screenContent = Listener(
                                  behavior: HitTestBehavior.opaque,
                                  onPointerDown: (event) =>
                                      _handlePointerDown(event, imageSize),
                                  onPointerMove: (event) =>
                                      _handlePointerMove(event, imageSize),
                                  onPointerUp: (event) =>
                                      _handlePointerUp(event, imageSize),
                                  onPointerCancel: (event) =>
                                      _handlePointerCancel(event, imageSize),
                                  child: content,
                                );
                              }
                              final stack = Stack(
                                fit: StackFit.expand,
                                children: [
                                  screenContent,
                                  if (widget.onExpand != null)
                                    Positioned(
                                      top: 8,
                                      right: 8,
                                      child: Material(
                                        color: Colors.black54,
                                        shape: const CircleBorder(),
                                        child: IconButton(
                                          visualDensity: VisualDensity.compact,
                                          iconSize: 20,
                                          color: Colors.white,
                                          tooltip: '全屏',
                                          onPressed: widget.onExpand,
                                          icon: const Icon(
                                              Icons.fullscreen_outlined),
                                        ),
                                      ),
                                    ),
                                ],
                              );

                              final controlGesturesActive = ready &&
                                  widget.touchEnabled &&
                                  widget.controlReady &&
                                  captureActive;
                              if (widget.onExpand != null &&
                                  !controlGesturesActive) {
                                return GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: widget.onExpand,
                                  child: stack,
                                );
                              }
                              return stack;
                            },
                          ),
                        );

                        return ClipRRect(
                          borderRadius: BorderRadius.circular(
                            EchoUiSpec.controlCornerRadius,
                          ),
                          child: Container(
                            color: Colors.black,
                            child: Center(child: image),
                          ),
                        );
                      },
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

class ProjectionPage extends StatefulWidget {
  final ScreenMediaController screenMedia;
  final ControlSession controlSession;
  final VoidCallback onClose;

  const ProjectionPage({
    super.key,
    required this.screenMedia,
    required this.controlSession,
    required this.onClose,
  });

  @override
  State<ProjectionPage> createState() => _ProjectionPageState();
}

class _ProjectionPageState extends State<ProjectionPage> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    unawaited(
      SystemGestureController.instance.setFullscreenControl(true),
    );
  }

  @override
  void dispose() {
    unawaited(
      SystemGestureController.instance.setFullscreenControl(false),
    );
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controlSession,
      builder: (context, _) {
        final controlReady = widget.controlSession.isConnected &&
            widget.controlSession.isAccepted;
        return Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Stack(
              children: [
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: _ScreenTextureView(
                      media: widget.screenMedia,
                      touchEnabled: true,
                      controlReady: controlReady,
                      onControlEvent: (event) =>
                          widget.controlSession.sendControlEvent(event),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Material(
                    color: Colors.black54,
                    shape: const CircleBorder(),
                    child: IconButton(
                      color: Colors.white,
                      tooltip: '缩小',
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.minimize),
                    ),
                  ),
                ),
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 14,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          controlReady
                              ? '全屏模式下可直接点击或滑动画面进行操控'
                              : '连接已断开或等待被控端确认，暂不可操控',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

String _hostErrorStatus(String status) {
  if (status.contains('局域网监听启动失败') || status.contains('局域网连接失败')) {
    return status;
  }
  return '';
}

class HostTab extends StatefulWidget {
  final bool permissionsReady;
  final String? pairingCode;
  final bool codeExpired;
  final bool connected;
  final bool connectionEnded;
  final bool starting;
  final String errorStatus;
  final bool captureActive;
  final VoidCallback onStart;
  final VoidCallback onToggleCapture;
  final VoidCallback onOpenAccessibility;

  const HostTab({
    super.key,
    required this.permissionsReady,
    required this.pairingCode,
    required this.codeExpired,
    required this.connected,
    this.connectionEnded = false,
    this.starting = false,
    this.errorStatus = '',
    required this.captureActive,
    required this.onStart,
    required this.onToggleCapture,
    required this.onOpenAccessibility,
  });

  @override
  State<HostTab> createState() => _HostTabState();
}

class _HostTabState extends State<HostTab> with WidgetsBindingObserver {
  bool _accessibilityEnabled = false;
  bool _announcedEnabled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshAccessibility());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshAccessibility());
    }
  }

  Future<void> _refreshAccessibility() async {
    final enabled =
        await ControlInjectionController.instance.isAccessibilityEnabled();
    if (!mounted) return;
    final becameEnabled = enabled && !_accessibilityEnabled;
    setState(() => _accessibilityEnabled = enabled);
    if (becameEnabled && !_announcedEnabled) {
      _announcedEnabled = true;
      await NativeFallback.showMessage('无障碍操控服务已开启');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        EchoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const EchoCardHeader(
                icon: Icons.smartphone_outlined,
                title: '本机作为被控端',
                subtitle: '开启本机屏幕共享，主控端输入验证码后即可查看并操控这台手机（需启用无障碍权限）。',
              ),
              const SizedBox(height: EchoUiSpec.spaceLg),
              _CodeBadge(
                code: _accessibilityEnabled &&
                        widget.pairingCode != null &&
                        !widget.codeExpired
                    ? widget.pairingCode!
                    : '******',
              ),
              if (_hostErrorStatus(widget.errorStatus).isNotEmpty) ...[
                const SizedBox(height: EchoUiSpec.spaceSm),
                EchoText(
                  _hostErrorStatus(widget.errorStatus),
                  color: Theme.of(context).colorScheme.error,
                  fontSize: EchoUiSpec.fontSizeCaption,
                ),
              ],
              if (widget.connected) ...[
                const SizedBox(height: EchoUiSpec.spaceSm),
                EchoText(
                  '主控端已连接，可授权并开始屏幕采集',
                  color: colors.primary,
                  fontSize: EchoUiSpec.fontSizeCaption,
                ),
              ] else if (widget.connectionEnded) ...[
                const SizedBox(height: EchoUiSpec.spaceSm),
                EchoText(
                  '连接已结束，验证码已自动失效；2 分钟后可重新生成',
                  color: colors.primary,
                  fontSize: EchoUiSpec.fontSizeCaption,
                ),
              ],
              if (_accessibilityEnabled && widget.pairingCode != null) ...[
                const SizedBox(height: EchoUiSpec.spaceSm),
                EchoText(
                  '验证码 10 分钟内有效',
                  color: colors.onSurfaceVariantSummary,
                  fontSize: EchoUiSpec.fontSizeCaption,
                ),
              ],
              const SizedBox(height: EchoUiSpec.spaceLg),
              if (!_accessibilityEnabled)
                _AccessibilityGuide(
                  enabled: _accessibilityEnabled,
                  onOpenSettings: widget.onOpenAccessibility,
                )
              else
                SizedBox(
                  width: double.infinity,
                  child: EchoButton(
                    onPressed: widget.starting ? null : widget.onStart,
                    colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.starting)
                          const SizedBox(
                            width: EchoUiSpec.iconSizeButton,
                            height: EchoUiSpec.iconSizeButton,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          const EchoIcon(
                            icon: Icons.qr_code_2_outlined,
                            size: EchoUiSpec.iconSizeButton,
                          ),
                        const SizedBox(width: EchoUiSpec.spaceSm),
                        EchoText(widget.starting ? '正在启动监听…' : '生成验证码'),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: EchoUiSpec.spaceMd),
              SizedBox(
                width: double.infinity,
                child: EchoButton(
                  onPressed: widget.onToggleCapture,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      EchoIcon(
                        icon: widget.captureActive
                            ? Icons.cast_connected_outlined
                            : Icons.cast_outlined,
                        size: EchoUiSpec.iconSizeButton,
                      ),
                      const SizedBox(width: EchoUiSpec.spaceSm),
                      EchoText(widget.captureActive ? '结束屏幕采集' : '授权并开始屏幕采集'),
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

class _AccessibilityGuide extends StatelessWidget {
  final bool enabled;
  final VoidCallback onOpenSettings;

  const _AccessibilityGuide({
    required this.enabled,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    if (enabled) return const SizedBox.shrink();
    return SizedBox(
      width: double.infinity,
      child: EchoButton(
        onPressed: () async {
          final confirmed = await showEchoConfirmDialog(
            context,
            title: '无障碍权限说明',
            message:
                '由于局域网内的主控端屏幕操控需要使用无障碍权限，但无障碍权限属于敏感权限，因此请您务必再三确认主控端连接是否无误后，再前往获取权限，避免隐私及其他损失。我们承诺，软件本身并不会获取您的任何信息，请您放心授权并使用。',
            confirmText: '确认并前往',
            confirmButtonWidth: 120,
            cancelText: '取消',
            icon: Icons.settings_accessibility_outlined,
          );
          if (confirmed != true) return;
          onOpenSettings();
        },
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            EchoIcon(
              icon: Icons.settings_accessibility_outlined,
              size: EchoUiSpec.iconSizeButton,
            ),
            SizedBox(width: EchoUiSpec.spaceSm),
            EchoText('前往开启无障碍权限'),
          ],
        ),
      ),
    );
  }
}

class UpdateAnnouncementDialog extends StatefulWidget {
  static const String _debugAnnouncementBody = '''
【更新公告】EchoTone BETA-0.1.0.4-261225.0.1版本现已发布，感谢大家的等待，欢迎大家通过下方安装包，安装体验新版本内容，也可在稍后通过软件内版本检测，直接升级至最新版本后，体验新版本内容。

更新日志：
•新增 设置内显示软件当前版本
•新增 多分类反馈机制，提升问题反馈接收效率
•优化 问题反馈弹窗显示效果及反馈提交逻辑
•优化 问题反馈支持记录软件自身的更多异常问题
•优化 版本检测到更新时，支持直接跳转并安装升级
•修复 主控端局域网连接异常的问题
•修复 主控端与被控端异常无法成功连接的问题
•修复 投屏画面点击全屏后画面无法展开至最大比例的问题''';

  static const String _releaseAnnouncementBody = '''
【更新公告】EchoTone BETA-0.1.0.5-261226.0.1版本现已发布，感谢您的耐心等待。

更新日志：
•优化 返回按钮样式
•优化 局域网连接稳定性
•优化 投屏画面预览稳定性和清晰度
•优化 分享页保存文件时支持弹出已保存提示
•修复 被控端画面解码异常的问题
•修复 部分场景下局域网连接异常的问题
•修复 分享页收发文件时缓存文件不自动清除的问题
•修复 手动结束连接后重新进入应用时，局域网异常触发重连的问题

BETA版本当前仍存在一定的不稳定性。如您遇到任何问题，欢迎前往软件内的「我的-设置-问题反馈」中，按对应问题选项提交反馈，感谢您的理解和支持。同时，也欢迎您提出更多的建议，共创EchoTone软件体验。''';

  static String get announcementBody =>
      kReleaseMode ? _releaseAnnouncementBody : _debugAnnouncementBody;

  static String get announcementContentKey =>
      sha256.convert(utf8.encode(announcementBody)).toString();

  const UpdateAnnouncementDialog({super.key, this.enforceReading = true});

  final bool enforceReading;

  @override
  State<UpdateAnnouncementDialog> createState() =>
      _UpdateAnnouncementDialogState();
}

class _UpdateAnnouncementDialogState extends State<UpdateAnnouncementDialog> {
  final ScrollController _scrollController = ScrollController();
  bool _contentScrollable = true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_evaluateScrollable);
    WidgetsBinding.instance.addPostFrameCallback((_) => _evaluateScrollable());
  }

  @override
  void dispose() {
    _scrollController.removeListener(_evaluateScrollable);
    _scrollController.dispose();
    super.dispose();
  }

  void _evaluateScrollable() {
    if (!_scrollController.hasClients || !mounted) return;
    final scrollable = _scrollController.position.maxScrollExtent > 0;
    if (scrollable != _contentScrollable) {
      setState(() => _contentScrollable = scrollable);
    }
  }

  Future<void> _confirm() async {
    if (widget.enforceReading) {
      await AnnouncementStore.markShown(
        UpdateAnnouncementDialog.announcementContentKey,
      );
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    return PopScope(
      canPop: !widget.enforceReading || !_contentScrollable,
      child: EchoDialogScaffold(
        icon: Icons.campaign_outlined,
        title: '更新公告',
        content: Scrollbar(
          controller: _scrollController,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _scrollController,
            child: EchoText(
              UpdateAnnouncementDialog.announcementBody,
              color: colors.onSurfaceVariantSummary,
              fontSize: EchoDialogSpec.messageFontSize,
              height: 1.45,
            ),
          ),
        ),
        actions: _AnnouncementConfirmButton(
          scrollController: _scrollController,
          enforceReading: widget.enforceReading,
          onConfirm: _confirm,
        ),
      ),
    );
  }
}

/// 公告倒计时与滚动到底状态只驱动按钮自身，避免每秒重建整个弹窗，
/// 进而在进场动画期间引起文字测量、按钮状态切换或界面闪烁。
class _AnnouncementConfirmButton extends StatefulWidget {
  const _AnnouncementConfirmButton({
    required this.scrollController,
    required this.enforceReading,
    required this.onConfirm,
  });

  final ScrollController scrollController;
  final bool enforceReading;
  final VoidCallback onConfirm;

  @override
  State<_AnnouncementConfirmButton> createState() =>
      _AnnouncementConfirmButtonState();
}

class _AnnouncementConfirmButtonState
    extends State<_AnnouncementConfirmButton> {
  static const Duration _readDuration = Duration(seconds: 5);

  Timer? _readTimer;
  bool _contentScrollable = true;
  bool _reachedBottom = false;
  int _remainingSeconds = _readDuration.inSeconds;

  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_evaluateLayout);
    if (widget.enforceReading) {
      _readTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        final remaining =
            (_remainingSeconds - 1).clamp(0, _readDuration.inSeconds);
        setState(() => _remainingSeconds = remaining);
        if (remaining == 0) _readTimer?.cancel();
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _evaluateLayout());
  }

  @override
  void dispose() {
    _readTimer?.cancel();
    widget.scrollController.removeListener(_evaluateLayout);
    super.dispose();
  }

  void _evaluateLayout() {
    if (!widget.scrollController.hasClients || !mounted) return;
    final position = widget.scrollController.position;
    final scrollable = position.maxScrollExtent > 0;
    final reachedBottom =
        !scrollable || position.pixels >= position.maxScrollExtent - 24;

    if (scrollable != _contentScrollable ||
        (reachedBottom && !_reachedBottom)) {
      setState(() {
        _contentScrollable = scrollable;
        if (reachedBottom) _reachedBottom = true;
      });
    }
    if (!scrollable) _readTimer?.cancel();
  }

  bool get _canConfirm {
    if (!widget.enforceReading || !_contentScrollable) return true;
    return _reachedBottom && _remainingSeconds == 0;
  }

  @override
  Widget build(BuildContext context) {
    final canSkip = !widget.enforceReading || !_contentScrollable;
    final buttonLabel = canSkip
        ? '我知道了'
        : _remainingSeconds > 0
            ? '请阅读 $_remainingSeconds 秒'
            : _reachedBottom
                ? '我知道了'
                : '请继续阅读至底部';

    return EchoDialogScaffold.fullWidthAction(
      context,
      label: buttonLabel,
      hapticFeedback: false,
      onPressed: _canConfirm ? widget.onConfirm : null,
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
    animationStyle: AnimationStyle.noAnimation,
    routeSettings: const RouteSettings(name: 'UpdateAnnouncementDialog'),
    builder: (_) => UpdateAnnouncementDialog(enforceReading: enforceReading),
  );
}

class ProfileTab extends StatefulWidget {
  const ProfileTab({super.key, this.active = false});

  final bool active;

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  final ScrollController _scrollController = ScrollController();
  EchoAccountProfile? _profile;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    AccountController.instance.addListener(_onAccountChanged);
    _profile = AccountController.instance.user == null
        ? null
        : EchoAccountProfile.fromUser(AccountController.instance.user!);
    unawaited(_checkForUpdate());
  }

  void _onAccountChanged() {
    if (!mounted) return;
    final user = AccountController.instance.user;
    setState(() =>
        _profile = user == null ? null : EchoAccountProfile.fromUser(user));
  }

  Future<void> _checkForUpdate() async {
    final release = await UpdateChecker.check();
    if (!mounted || release == null) return;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    await showUpdateAvailableDialog(context, release);
  }

  @override
  void dispose() {
    AccountController.instance.removeListener(_onAccountChanged);
    _scrollController.dispose();
    super.dispose();
  }

  Future<bool> _openLogin() async {
    final result = await Navigator.of(context).push<EchoAccountProfile>(
      MaterialPageRoute<EchoAccountProfile>(
        settings: const RouteSettings(name: 'AccountLoginPage'),
        builder: (context) => const AccountLoginPage(),
      ),
    );
    if (result == null || !mounted) return false;
    setState(() => _loading = true);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return false;
    setState(() {
      _profile = result;
      _loading = false;
    });
    return true;
  }

  Future<void> _openProfileDetail() async {
    final current = _profile;
    if (current == null) return;
    final result = await Navigator.of(context).push<EchoAccountProfile>(
      MaterialPageRoute<EchoAccountProfile>(
        settings: const RouteSettings(name: 'ProfileDetailPage'),
        builder: (context) => ProfileDetailPage(profile: current),
      ),
    );
    if (result != null && mounted) {
      setState(() => _profile = result);
    }
  }

  void _openFriends() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'FriendsPage'),
        builder: (context) => const FriendsPage(),
      ),
    );
  }

  void _openShareHistory() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'ShareHistoryPage'),
        builder: (context) => const ShareHistoryPage(),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'SettingsPage'),
        builder: (context) => const _SettingsPage(),
      ),
    );
  }

  Future<void> _showRewardDialog() {
    return showDialog<void>(
      context: context,
      animationStyle: AnimationStyle.noAnimation,
      routeSettings: const RouteSettings(name: 'RewardDialog'),
      builder: (dialogContext) {
        return EchoDialogScaffold(
          icon: Icons.favorite_border,
          title: '扫码投喂鸡腿',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius:
                    BorderRadius.circular(EchoUiSpec.cardCornerRadius),
                child: Image.asset(
                  'assets/images/wechat_reward.jpg',
                  width: 260,
                  height: 260,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: EchoUiSpec.spaceMd),
              EchoText(
                '微信赞赏码',
                color:
                    MiuixTheme.of(dialogContext).colors.onSurfaceVariantSummary,
                fontSize: EchoUiSpec.fontSizeFootnote,
              ),
            ],
          ),
          actions: EchoDialogScaffold.fullWidthAction(
            dialogContext,
            label: '关闭',
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final landscape = AdaptiveLayout.isLandscape(context);
    final viewConstraints = BoxConstraints.tight(MediaQuery.sizeOf(context));
    final scrollPadding = AdaptiveLayout.floatingNavScrollPadding(
      context,
      viewConstraints,
    );
    final colors = MiuixTheme.of(context).colors;
    const title = _PageTitle(
      title: '我的',
      icon: Icons.person_outline,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!landscape) title,
        Expanded(
          child: ListView(
            controller: _scrollController,
            physics: const EchoFitContentScrollPhysics(),
            padding: scrollPadding,
            children: [
              if (landscape) title,
              const SizedBox(height: EchoUiSpec.cardGap),
              EchoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_loading)
                      const Padding(
                        padding:
                            EdgeInsets.symmetric(vertical: EchoUiSpec.spaceLg),
                        child: Center(
                            child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    else if (_profile case final profile?) ...[
                      Row(
                        children: [
                          Container(
                            width: EchoUiSpec.leadingBoxSize,
                            height: EchoUiSpec.leadingBoxSize,
                            decoration: BoxDecoration(
                              color: colors.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(
                                  EchoUiSpec.chipCornerRadius),
                            ),
                            child: const EchoIcon(
                              icon: Icons.person_outline,
                              size: EchoUiSpec.iconSizeCard,
                              selected: true,
                            ),
                          ),
                          const SizedBox(width: EchoUiSpec.spaceMd),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                EchoText(
                                  profile.displayName,
                                  fontSize: EchoUiSpec.fontSizeBody,
                                  fontWeight: EchoUiSpec.fontWeightTitle,
                                ),
                                if (profile.username.trim().isNotEmpty) ...[
                                  const SizedBox(height: EchoUiSpec.spaceXs),
                                  EchoText(
                                    profile.username.trim(),
                                    color: colors.onSurfaceVariantSummary,
                                    fontSize: EchoUiSpec.fontSizeFootnote,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: EchoUiSpec.spaceLg),
                      SizedBox(
                        width: double.infinity,
                        child: EchoButton(
                          onPressed: _openProfileDetail,
                          colors:
                              MiuixButtonDefaults.buttonColorsPrimary(context),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              EchoIcon(
                                icon: Icons.manage_accounts_outlined,
                                size: EchoUiSpec.iconSizeButton,
                              ),
                              SizedBox(width: EchoUiSpec.spaceSm),
                              EchoText('个人信息'),
                            ],
                          ),
                        ),
                      ),
                    ] else ...[
                      const EchoCardHeader(
                        icon: Icons.person_outline,
                        title: '账号登录',
                        subtitle: 'EchoTone功能需登录后使用',
                      ),
                      const SizedBox(height: EchoUiSpec.spaceLg),
                      SizedBox(
                        width: double.infinity,
                        child: EchoButton(
                          onPressed: _openLogin,
                          colors:
                              MiuixButtonDefaults.buttonColorsPrimary(context),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              EchoIcon(
                                icon: Icons.login_outlined,
                                size: EchoUiSpec.iconSizeButton,
                              ),
                              SizedBox(width: EchoUiSpec.spaceSm),
                              EchoText('登录账号'),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: EchoUiSpec.cardGap),
              EchoCard(
                onPressed: _openShareHistory,
                child: const EchoCardHeader(
                  icon: Icons.history_outlined,
                  title: '分享记录',
                  subtitle: '查看分享连接记录',
                  trailing: EchoIcon(
                    icon: Icons.chevron_right_outlined,
                    size: EchoUiSpec.iconSizeSmall,
                  ),
                ),
              ),
              const SizedBox(height: EchoUiSpec.cardGap),
              EchoCard(
                onPressed: _profile == null ? null : _openFriends,
                child: const Align(
                  alignment: Alignment.center,
                  heightFactor: 1,
                  child: Padding(
                    padding: EdgeInsets.only(top: EchoUiSpec.spaceSm),
                    child: EchoCardHeader(
                      icon: Icons.group_outlined,
                      title: '好友',
                      largeTitle: true,
                      trailing: EchoIcon(
                        icon: Icons.chevron_right_outlined,
                        size: EchoUiSpec.iconSizeSmall,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: EchoUiSpec.cardGap),
              EchoCard(
                onPressed: _openSettings,
                child: const EchoCardHeader(
                  icon: Icons.settings_outlined,
                  title: '设置',
                  subtitle: 'EchoTone 功能设置',
                  trailing: EchoIcon(
                    icon: Icons.chevron_right_outlined,
                    size: EchoUiSpec.iconSizeSmall,
                  ),
                ),
              ),
              const SizedBox(height: EchoUiSpec.cardGap),
              EchoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const EchoCardHeader(
                      icon: Icons.favorite_border,
                      title: '赞赏',
                      subtitle: '感谢您对EchoTone的支持，您的支持就是我们持续更新的最大动力',
                    ),
                    const SizedBox(height: EchoUiSpec.spaceLg),
                    SizedBox(
                      width: double.infinity,
                      child: EchoButton(
                        onPressed: _showRewardDialog,
                        colors:
                            MiuixButtonDefaults.buttonColorsPrimary(context),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            EchoIcon(
                              icon: Icons.local_dining_outlined,
                              size: EchoUiSpec.iconSizeButton,
                            ),
                            SizedBox(width: EchoUiSpec.spaceSm),
                            EchoText('投喂我们'),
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

class _SettingsPage extends StatefulWidget {
  const _SettingsPage();

  @override
  State<_SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<_SettingsPage> {
  bool _checkingUpdate = false;

  Future<void> _checkForUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final result = await UpdateChecker.checkWithStatus();
    if (!mounted) return;
    setState(() => _checkingUpdate = false);

    switch (result.status) {
      case UpdateCheckStatus.available:
        final release = result.release;
        if (release != null) {
          await showUpdateAvailableDialog(context, release);
        }
      case UpdateCheckStatus.upToDate:
        await showEchoAlertDialog(
          context,
          title: '已是最新版本',
          message: '当前版本暂未发现可用更新。',
          actionText: '知道了',
          icon: Icons.verified_outlined,
        );
      case UpdateCheckStatus.unavailable:
        await showEchoAlertDialog(
          context,
          title: '暂时无法检测版本',
          message: '版本检测服务暂不可用或网络异常，请稍后再试。',
          actionText: '知道了',
          icon: Icons.cloud_off_outlined,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return MiuixScaffold(
      topBar: MiuixSmallTopAppBar(
        title: '设置',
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
              _buildFeedbackCard(context),
              const SizedBox(height: EchoUiSpec.cardGap),
              _buildAnnouncementCard(context),
              const SizedBox(height: EchoUiSpec.cardGap),
              _buildVersionCheckCard(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFeedbackCard(BuildContext context) {
    return EchoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EchoCardHeader(
            icon: Icons.feedback_outlined,
            title: '问题反馈',
            subtitle: '如您在使用软件的过程中遇到了异常问题，欢迎向我们反馈。我们会尽快处理您的反馈内容。',
          ),
          const SizedBox(height: EchoUiSpec.spaceLg),
          SizedBox(
            width: double.infinity,
            child: EchoButton(
              primary: true,
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    settings: const RouteSettings(name: 'FeedbackHubPage'),
                    builder: (_) => const FeedbackHubPage(),
                  ),
                );
              },
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EchoIcon(
                    icon: Icons.forum_outlined,
                    size: EchoUiSpec.iconSizeButton,
                  ),
                  SizedBox(width: EchoUiSpec.spaceSm),
                  EchoText('前往反馈问题'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnnouncementCard(BuildContext context) {
    return EchoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EchoCardHeader(
            icon: Icons.campaign_outlined,
            title: '更新公告',
            subtitle: '查看本次版本的更新说明。',
          ),
          const SizedBox(height: EchoUiSpec.spaceLg),
          SizedBox(
            width: double.infinity,
            child: EchoButton(
              onPressed: () =>
                  showUpdateAnnouncement(context, enforceReading: false),
              colors: MiuixButtonDefaults.buttonColorsPrimary(context),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EchoIcon(
                    icon: Icons.campaign_outlined,
                    size: EchoUiSpec.iconSizeButton,
                  ),
                  SizedBox(width: EchoUiSpec.spaceSm),
                  EchoText('查看公告内容'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVersionCheckCard(BuildContext context) {
    return EchoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EchoCardHeader(
            icon: Icons.system_update_outlined,
            title: '版本检测',
            subtitle: '检测软件是否有版本升级',
          ),
          const SizedBox(height: EchoUiSpec.spaceLg),
          SizedBox(
            width: double.infinity,
            child: EchoButton(
              onPressed: _checkingUpdate ? null : _checkForUpdate,
              colors: MiuixButtonDefaults.buttonColorsPrimary(context),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_checkingUpdate)
                    const SizedBox(
                      width: EchoUiSpec.iconSizeButton,
                      height: EchoUiSpec.iconSizeButton,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    const EchoIcon(
                      icon: Icons.download_for_offline_outlined,
                      size: EchoUiSpec.iconSizeButton,
                    ),
                  const SizedBox(width: EchoUiSpec.spaceSm),
                  EchoText(_checkingUpdate ? '检测中…' : '检测版本升级'),
                ],
              ),
            ),
          ),
          const SizedBox(height: EchoUiSpec.spaceMd),
          Center(
            child: EchoText(
              '当前APP版本：${AppVersion.versionName}',
              color: MiuixTheme.of(context).colors.onSurfaceVariantSummary,
              fontSize: EchoUiSpec.fontSizeFootnote,
            ),
          ),
        ],
      ),
    );
  }
}

class _CodeBadge extends StatelessWidget {
  final String code;

  const _CodeBadge({required this.code});

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: EchoUiSpec.spaceLg,
        vertical: EchoUiSpec.spaceMd,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(EchoUiSpec.controlCornerRadius),
        border: Border.all(
          color: colors.outline.withValues(alpha: 0.14),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const EchoIcon(
                icon: Icons.password_outlined,
                size: EchoUiSpec.iconSizeSmall,
              ),
              const SizedBox(width: EchoUiSpec.spaceSm),
              EchoText(
                '本机验证码',
                color: colors.onSurfaceVariantSummary,
                fontSize: EchoUiSpec.fontSizeCaption,
              ),
            ],
          ),
          EchoText(
            code,
            fontWeight: EchoUiSpec.fontWeightTitle,
            letterSpacing: 4,
            fontSize: EchoUiSpec.fontSizeBody,
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
