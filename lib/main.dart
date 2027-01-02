import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'core/adaptive_layout.dart';
import 'core/announcement_store.dart';
import 'core/app_preferences.dart';
import 'core/app_restart.dart';
import 'core/app_version.dart';
import 'core/backend_content.dart';
import 'core/back_gesture_settings.dart';
import 'core/bug_report.dart';
import 'core/content_audit.dart';
import 'core/connection_history_service.dart';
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
import 'ui/backend_route_fallback_page.dart';
import 'ui/echo_layout.dart';
import 'ui/echo_ui.dart';
import 'ui/echo_symbol_icons.dart';
import 'ui/feedback_history_page.dart';
import 'ui/feedback_pages.dart';
import 'ui/official_announcements_page.dart';
import 'ui/remote_share_panel.dart';
import 'ui/system_notifications_page.dart';
import 'ui/share_history_page.dart';
import 'ui/update_announcement_dialog.dart';
import 'widgets/echo_glass_navigation_bar.dart';
import 'widgets/echo_page_transitions.dart';
import 'widgets/echo_top_bar_scroll_physics.dart';

/// 用户主动使用功能时，若缺少局域网权限，先弹说明再进入系统授权。
Future<bool> _confirmLanPermissionReason(
  BuildContext context,
  PermissionGuard permissions,
) async {
  try {
    if (await permissions.checkDiscovery()) return true;
  } catch (_) {
    // 权限状态查询失败时沿用原流程，让后续系统授权入口自行处理。
    return true;
  }
  if (!context.mounted) return false;
  return showLanPermissionExplanationDialog(context);
}

void main() {
  final report = BugReportController.instance;

  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      await AppVersion.ensureInitialized();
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

      await AppPreferences.instance.initialize();
      await PlatformCompatibility.instance.ensureInitialized();
      await BackGestureSettings.instance.initialize();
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
    cancelText: '稍后更新',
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

TextStyle _noDecorationTextStyle(TextStyle style) =>
    style.copyWith(
      decoration: TextDecoration.none,
      // 所有 Miuix 组件文字统一使用项目内开源 MiSans，与 Compose 预览保持一致。
      fontFamily: 'MiSans',
    );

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

  String _normalizeRouteName(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) return '/';
    final uri = Uri.tryParse(value);
    var path = uri?.path ?? value;
    if (path.isEmpty) path = '/';
    if (!path.startsWith('/')) path = '/$path';
    while (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return path;
  }

  Route<dynamic>? _onGenerateRoute(RouteSettings settings) {
    final path = _normalizeRouteName(settings.name);
    final WidgetBuilder? builder = switch (path) {
      '/notifications' || '/system-notifications' =>
        (_) => const SystemNotificationsPage(),
      '/feedback/records' || '/feedback-history' =>
        (_) => const FeedbackHistoryPage(),
      '/feedback' => (_) => const FeedbackHubPage(),
      '/official-announcements' || '/announcements' =>
        (_) => const OfficialAnnouncementsPage(),
      '/recent-updates' || '/app/updates' =>
        (_) => const RecentUpdatesPage(),
      '/settings' => (_) => const _SettingsPage(),
      '/connection-records' || '/share-history' =>
        (_) => const ShareHistoryPage(),
      _ => null,
    };
    return MaterialPageRoute<void>(
      settings: settings,
      builder: builder ?? (_) => BackendRouteFallbackPage(path: path),
    );
  }

  ThemeData _materialTheme(
    MiuixThemeData miuixTheme,
    bool predictiveBackEnabled,
  ) {
    final compatibility = PlatformCompatibility.instance.legacyUi;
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
      // 低 Android 兼容模式使用 Android 原生页面转场；正常模式保留 EchoTone
      // 自定义转场和预测性返回。
      pageTransitionsTheme: compatibility
          ? null
          : PageTransitionsTheme(
              builders: {
                TargetPlatform.android: predictiveBackEnabled
                    ? const EchoPredictiveBackPageTransitionsBuilder()
                    : const EchoHyperOsPageTransitionsBuilder(),
                TargetPlatform.iOS: const EchoHyperOsPageTransitionsBuilder(),
                TargetPlatform.macOS: const EchoHyperOsPageTransitionsBuilder(),
                TargetPlatform.fuchsia:
                    const EchoHyperOsPageTransitionsBuilder(),
                TargetPlatform.linux: const EchoHyperOsPageTransitionsBuilder(),
                TargetPlatform.windows:
                    const EchoHyperOsPageTransitionsBuilder(),
              },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MiuixSystemTheme(
      textStyles: _appTextStyles(),
      child: ListenableBuilder(
        listenable: BackGestureSettings.instance,
        builder: (context, _) {
          final predictiveBackEnabled = BackGestureSettings.instance.isEnabled;
          final baseMediaQuery = AdaptiveLayout.mediaQuery(context);
          return MediaQuery(
            data: baseMediaQuery.copyWith(
              disableAnimations:
                  baseMediaQuery.disableAnimations ||
                  PlatformCompatibility.instance.legacyUi,
            ),
            child: MaterialApp(
              navigatorKey: NativeFallback.navigatorKey,
              navigatorObservers: [
                appRouteObserver,
                BugReportNavigatorObserver(),
              ],
              onNavigationNotification: (notification) {
                // 关闭预测性返回时，让 Flutter 框架持续接管返回事件，
                // 避免根路由直接走系统预测返回动画；开启时保留框架默认行为。
                final frameworkHandlesBack =
                    BackGestureSettings.instance.isEnabled
                        ? notification.canHandlePop
                        : true;
                SystemNavigator.setFrameworkHandlesBack(frameworkHandlesBack);
                return true;
              },
              title: 'EchoTone',
              debugShowCheckedModeBanner: false,
              scrollBehavior: const EchoAdaptiveScrollBehavior(),
              onGenerateRoute: _onGenerateRoute,
              theme: _materialTheme(
                MiuixThemeData.light(),
                predictiveBackEnabled,
              ),
              darkTheme: _materialTheme(
                MiuixThemeData.dark(),
                predictiveBackEnabled,
              ),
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
  final TextEditingController _manualControlController = TextEditingController();
  final MiuixLayerBackdrop _navBackdrop = MiuixLayerBackdrop();
  final MiuixExitUntilCollapsedScrollBehavior _topBarBehavior =
      MiuixExitUntilCollapsedScrollBehavior();
  Timer? _uiRefreshTimer;
  bool _pairCodeExpired = false;
  String? _lastDisplayedHostCode;
  bool _discoveryReady = false;
  bool _notificationReady = false;
  String _status = '';
  bool _hostConnected = false;
  bool _hostConnectionEnded = false;
  bool _remoteConnected = false;
  bool _connectingRemote = false;
  bool _disconnectingRemote = false;
  bool _isControlHost = false;
  bool _hostLanStarting = false;
  String? _trustedControlHost;
  LanEndpoint? _discovered;
  String? _lastDiscoveredKey;
  int _bottomIndex = 0;
  int _roleIndex = 0;
  bool _manualPairingMode = false;
  // 玻璃导航默认开启；是否真正采样由切页动画和旧系统降级决定。
  bool _glassBackdropActive = true;
  bool _tabTransitioning = false;
  bool _secondaryRouteActive = false;
  final GlobalKey _bodyKey = GlobalKey();
  int _pageSlide = 1;
  late final AnimationController _pageTransition;
  late final AnimationController _topBarSettleController;
  double _topBarSettleFrom = 0;
  double _topBarSettleTo = 0;
  Widget? _cachedHomePages;
  bool _homePagesDirty = true;

  Widget _cachedHomePagesOrBuild(Widget Function() builder) {
    if (_homePagesDirty || _cachedHomePages == null) {
      _cachedHomePages = builder();
      _homePagesDirty = false;
    }
    return _cachedHomePages!;
  }

  Timer? _permissionRefreshTimer;
  Timer? _updateAutoCheckTimer;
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
    _topBarSettleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        final t = Curves.easeOutCubic.transform(
          _topBarSettleController.value,
        );
        _topBarBehavior.state.heightOffset =
            _topBarSettleFrom + (_topBarSettleTo - _topBarSettleFrom) * t;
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
        ConnectionHistoryService.instance.record(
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
      if (endpoint.hasPairingCode) {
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
    unawaited(_initializeStartupServices());
    _updateAutoCheckTimer = Timer(
      const Duration(seconds: 10),
      () => unawaited(_autoCheckForUpdate()),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NotificationController.onOpenRoute = _handleSystemRoute;
      unawaited(NotificationController.instance.installRouteHandler());
    });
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
      final displayedHostCode = _displayedHostCode;
      if (mounted &&
          (expired != _pairCodeExpired ||
              displayedHostCode != _lastDisplayedHostCode)) {
        _pairCodeExpired = expired;
        _lastDisplayedHostCode = displayedHostCode;
        setState(() {});
      }
    });
  }

  String? get _displayedHostCode =>
      _pair.activeCode ?? (_hostConnectionEnded ? _pair.reconnectCode : null);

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
    if (!await _confirmLanPermissionReason(context, _permissions)) return;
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
        // 控制通道失效后立即停止自动放行新的分享连接；只有再次完成
        // 控制确认后才恢复同 IP 的分享信任。
        _shareSession.autoAcceptIncoming = false;
        _shareSession.trustedIncomingHost = null;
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
          _status = _connectionRejectionText(
            rejection,
            isWindows: _controlSession.peer?.isWindows ?? false,
          );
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

  String _connectionRejectionText(String reason, {bool isWindows = false}) {
    final peer = isWindows ? 'Windows 端' : '对方';
    switch (reason) {
      case ConnectionOfferReasons.userDenied:
        return '$peer已拒绝本次连接，不会自动重复请求';
      case ConnectionOfferReasons.duplicate:
        return '连接请求正在处理中，请等待对方确认';
      case ConnectionOfferReasons.busy:
      case ConnectionOfferReasons.alreadyConnected:
        return '对方已有设备连接，重复请求已自动屏蔽';
      case ConnectionOfferReasons.tieLost:
        return '两台设备同时发起连接，本次由另一侧受理';
      default:
        return '$peer已拒绝本次连接，不会自动重复请求';
    }
  }

  Future<void> _connectRemote() async {
    if (_connectingRemote || _disconnectingRemote) return;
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
    final manualInput = _manualControlController.text.trim();
    late final LanEndpoint endpoint;
    var localCodeVerified = false;

    if (_manualPairingMode) {
      final manualEndpoint = LanEndpoint.parseManualAddress(
        manualInput,
        defaultPort: ControlSession.servicePort,
        model: LanEndpoint.windowsModel,
      );
      if (manualEndpoint == null) {
        setState(() {
          _status = '手动地址格式不正确，请输入 IPv4[:端口]，例如 192.168.1.20:47821';
        });
        return;
      }
      final localNetworkReady = await _permissions.ensureLocalNetwork();
      if (!mounted) return;
      if (!localNetworkReady) {
        setState(() {
          _status = '需要允许本地网络权限后才能连接 Windows设备';
        });
        return;
      }
      // 手动地址没有发现报文中的 pairingCode；不能复用上一次的 peer code。
      _pair.clearPeerCode();
      endpoint = manualEndpoint;
    } else {
      await _ensureDiscovery();
      if (!_discoveryReady) return;

      final discovered = _discovered;
      if (discovered == null) {
        final discoveryError = _lan.discoveryError;
        setState(() {
          if (discoveryError != null) {
            _status = '局域网发现监听异常：$discoveryError';
          } else if (!_lan.isDiscovering) {
            _status = '局域网发现监听未启动，请重新进入主控页或检查本地网络权限';
          } else {
            _status = '尚未发现局域网内的被控端设备；请确认被控端已启动且与本机在同一可互通 Wi-Fi，'
                '或切换为手动配对后填写 Windows设备 IP[:端口] 手动连接';
          }
        });
        return;
      }

      if (discovered.hasPairingCode) {
        _pair.acceptPeerCode(discovered.pairingCode!);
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
        localCodeVerified = true;
      } else {
        // 发现报文不带验证码时不复用旧 peer code，仍由被控端确认允许。
        _pair.clearPeerCode();
      }
      endpoint = discovered;
    }

    setState(() {
      if (endpoint.isWindows) {
        _status = '正在连接 Windows设备…';
      } else if (localCodeVerified) {
        _status = '验证码校验通过，正在连接局域网…';
      } else {
        _status = '正在连接局域网…';
      }
    });
    var tcpChannelReady = false;
    try {
      if (endpoint.host == '0.0.0.0' || !endpoint.isValid) {
        setState(() => _status = '设备地址无效，请确认两台设备处于同一Wi-Fi或重新输入IPv4地址');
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
      if (mounted) {
        setState(() {
          _status = endpoint.isWindows
              ? '等待 Windows 端允许'
              : '等待被控端确认连接';
        });
      }
      await _controlSession.connect(endpoint);
      BugReportController.instance.log('主控端控制通道已确认建立');
      _lan.clearOutgoingAttempt();
      _session.attach(video: false, control: true, remote: endpoint);
      setState(() {
        _remoteConnected = true;
        _status = endpoint.isWindows
            ? 'Windows设备已允许连接，可接收画面'
            : '控制通道已建立，可接收被控端画面';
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
            ? _connectionRejectionText(
                rejection,
                isWindows: endpoint.isWindows,
              )
            : acceptanceTimeout
                ? (endpoint.isWindows
                    ? '等待 Windows 端允许超时，请在 Windows 上点击允许后重试'
                    : '等待被控端确认连接超时，请确认被控端已允许连接后重试')
                : tcpTimeout
                    ? (endpoint.isWindows
                        ? '无法连接 Windows设备：请确认两台设备处于同一可互通 Wi-Fi，关闭 VPN/私人 DNS，路由器未开启 AP 隔离或访客网络，检查 Windows 防火墙专用网络，并确认 Windows 端已开启控制服务'
                        : '无法连接被控端：请确认两台手机在同一可互通 Wi-Fi，关闭 VPN/私人 DNS，路由器未开启 AP 隔离或访客网络，并保持被控端在控制页')
                    : connectionRefused
                        ? (endpoint.isWindows
                            ? 'Windows 端控制端口未就绪；请确认 Windows 端已开启控制服务后重试'
                            : '被控端已被发现，但控制端口未就绪；请在被控端重新开启控制页后重试')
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
    if (_disconnectingRemote) return;
    _disconnectingRemote = true;
    try {
      _screenReconnectTimer?.cancel();
      _screenReconnectTimer = null;
      _screenReconnectAttempts = 0;
      _hostControlDisconnectTimer?.cancel();
      _hostControlDisconnectTimer = null;
      _projectionOpen = false;
      _remoteScreenSize = null;
      // 先通知对端再关闭控制通道，避免对端把用户主动断开误判为弱网断开。
      await _controlSession.sendConnectionEnded();
      await _controlSession.stop();
      await _discovered?.close();
      _lan.clearOutgoingAttempt();
      _shareSession.autoReconnect = false;
      await _shareSession.disconnect();
      _shareSession.autoAcceptIncoming = false;
      _shareSession.trustedIncomingHost = null;
      await _screenMedia.releaseDecoder();
      _session.reset();
      // 保留最近一次发现结果，用户可立即重连；后续广播会刷新端点信息。
    } catch (error, stackTrace) {
      BugReportController.instance.log('断开控制连接清理失败：$error\n$stackTrace');
    } finally {
      _disconnectingRemote = false;
      if (mounted) {
        setState(() {
          _remoteConnected = false;
          _hostConnected = false;
          _isControlHost = false;
          _status = '主控连接已结束';
        });
      }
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
        setState(() {
          _status = _controlSession.peer?.isWindows == true
              ? '投屏通道已建立；如 Windows 未自动共享屏幕，请在 Windows 上点击开始共享屏幕'
              : '投屏通道已建立，等待被控端画面…';
        });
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

  Future<void> _initializeStartupServices() async {
    await BackendContentCenter.instance.initialize();
    await ConnectionHistoryService.instance.initialize();
    await AccountController.instance.init();
  }

  Future<void> _autoCheckForUpdate() async {
    final release = await UpdateChecker.check();
    if (!mounted || release == null) return;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    await showUpdateAvailableDialog(context, release);
  }

  void _handleSystemRoute(String rawPath) {
    final value = rawPath.trim();
    if (value.isEmpty) return;
    final path = value.startsWith('/') ? value : '/$value';
    final navigator = NativeFallback.navigatorKey.currentState;
    if (navigator != null) {
      unawaited(navigator.pushNamed(path));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    appRouteObserver.unsubscribe(this);
    _pageTransition.dispose();
    _topBarSettleController.dispose();
    _topBarBehavior.state.dispose();
    _uiRefreshTimer?.cancel();
    _permissionRefreshTimer?.cancel();
    _updateAutoCheckTimer?.cancel();
    _screenReconnectTimer?.cancel();
    _hostControlDisconnectTimer?.cancel();
    _ble.dispose();
    _lan.stop();
    _controlSession.removeListener(_onRemoteControlConnectionChanged);
    _controlSession.dispose();
    _shareSession.dispose();
    _screenMedia.dispose();
    _codeController.dispose();
    _manualControlController.dispose();
    _navBackdrop.dispose();
    BackendContentCenter.instance.shutdown();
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

  void _cancelTopBarSettle() {
    if (_topBarSettleController.isAnimating) {
      _topBarSettleController.stop();
    }
  }

  void _settleTopBar() {
    final state = _topBarBehavior.state;
    final limit = state.heightOffsetLimit;
    if (!limit.isFinite || limit >= 0) return;
    final current = state.heightOffset;
    final target = state.collapsedFraction >= 0.5 ? limit : 0.0;
    if ((current - target).abs() < 0.5) {
      _cancelTopBarSettle();
      return;
    }
    _topBarSettleFrom = current;
    _topBarSettleTo = target;
    _topBarSettleController.forward(from: 0);
  }

  void _selectTab(int index) {
    if (index == _bottomIndex) return;
    final forward = index > _bottomIndex;
    const tabLabels = ['控制', '分享', '我的'];
    BugReportController.instance.setActiveTab(tabLabels[index]);
    _cancelTopBarSettle();
    _topBarBehavior.state.heightOffset = 0;
    _topBarBehavior.state.contentOffset = 0;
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
    _homePagesDirty = true;
    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail = AdaptiveLayout.useSideNavigation(context, constraints);
        final legacyUi = PlatformCompatibility.instance.legacyUi;
        final useClassicNav =
            legacyUi || !AppPreferences.instance.floatingNavigationEnabled;
        final navTheme = MiuixTheme.of(context);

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
          child: DefaultTextStyle.merge(
            style: const TextStyle(
              fontFamily: 'MiSans',
              fontSize: 11,
              fontWeight: FontWeight.w400,
              height: 1.2,
            ),
            child: RepaintBoundary(
              child: EchoGlassNavigationBar(
              items: [
                EchoGlassNavigationItem(
                  icon: Align(
                    alignment: Alignment.center,
                    child: EchoIcon(
                      icon: Icons.touch_app_outlined,
                      vectorOverride: EchoSymbolIcons.screenMirroring,
                      size: EchoUiSpec.iconSizeNav,
                      selected: _bottomIndex == 0,
                      label: '控制',
                    ),
                  ),
                  label: '控制',
                  contentDescription: '控制',
                ),
                EchoGlassNavigationItem(
                  icon: Align(
                    alignment: Alignment.center,
                    child: EchoIcon(
                      icon: Icons.screen_share_outlined,
                      vectorOverride: EchoSymbolIcons.share,
                      size: EchoUiSpec.iconSizeNav,
                      selected: _bottomIndex == 1,
                      label: '分享',
                    ),
                  ),
                  label: '分享',
                  contentDescription: '分享',
                ),
                EchoGlassNavigationItem(
                  icon: Align(
                    alignment: Alignment.center,
                    child: EchoIcon(
                      icon: Icons.person_outline,
                      vectorOverride: EchoSymbolIcons.contactsCircle,
                      size: EchoUiSpec.iconSizeNav,
                      selected: _bottomIndex == 2,
                      label: '我的',
                    ),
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

        final pageTitle = switch (_bottomIndex) {
          0 => '控制设备',
          1 => '分享',
          _ => '我的',
        };
        final homePhysics = EchoTopBarScrollPhysics(
          topBarState: _topBarBehavior.state,
          onUserOffset: _cancelTopBarSettle,
        );

        return MiuixScaffold(
          containerColor: navTheme.colors.surface,
          // 页面标题使用透明玻璃顶栏；标题先折叠、内容不乱跑，避免旧版
          // 纯白 surface 形成遮罩。
          topBar: EchoTopBarTypography(
            child: legacyUi
                ? MiuixTopAppBar(
                    title: pageTitle,
                    scrollBehavior: _topBarBehavior,
                  )
                : MiuixGlassTopAppBar(
                    title: pageTitle,
                    largeTitle: pageTitle,
                    largeTitleBlurRadius: 0,
                    scrollBehavior: _topBarBehavior,
                  ),
          ),
          snackbarHost: NativeFallback.buildSnackbarHost(),
          bottomBar: useRail ? null : (useClassicNav ? legacyNavigation : null),
          content: (padding) {
            Widget buildBody(BoxConstraints bodyConstraints) {
              return ColoredBox(
                color: navTheme.colors.surface,
                child: EchoResponsiveBody(
                  scaffoldPadding: padding,
                  constraints: bodyConstraints,
                  extendBehindBottomBar: !useRail && !useClassicNav,
                  child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerUp: (_) => _settleTopBar(),
                    onPointerCancel: (_) => _settleTopBar(),
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: _pageTransition,
                        child: _cachedHomePagesOrBuild(
                          () => RepaintBoundary(
                            child: IndexedStack(
                            key: _bodyKey,
                            index: _bottomIndex,
                            children: [
                            _ControlPanel(
                              scrollPhysics: homePhysics,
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
                                manualAddressController: _manualControlController,
                                manualPairingMode: _manualPairingMode,
                                onManualPairingModeChanged: (manual) {
                                  if (_manualPairingMode == manual) return;
                                  setState(() => _manualPairingMode = manual);
                                },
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
                                pairingCode: _displayedHostCode,
                                codeExpired: _displayedHostCode == null,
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
                              scrollPhysics: homePhysics,
                              mediaController: _screenMedia,
                              session: _shareSession,
                            ),
                            ProfileTab(
                              active: _bottomIndex == 2,
                              scrollPhysics: homePhysics,
                            ),
                            ],
                          ),
                          ),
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
                    iconSize: 22,
                    itemVerticalPadding: 6,
                    expandedItemVerticalPadding: 8,
                    labelFontSize: 12,
                    children: [
                      MiuixNavigationRailItem(
                        selected: _bottomIndex == 0,
                        onPressed: () => _selectTab(0),
                        icon: Align(
                          alignment: Alignment.center,
                          child: EchoIcon(
                            icon: Icons.touch_app_outlined,
                            vectorOverride: EchoSymbolIcons.screenMirroring,
                            size: EchoUiSpec.iconSizeNav,
                            selected: _bottomIndex == 0,
                          ),
                        ),
                        label: '控制',
                      ),
                      MiuixNavigationRailItem(
                        selected: _bottomIndex == 1,
                        onPressed: () => _selectTab(1),
                        icon: Align(
                          alignment: Alignment.center,
                          child: EchoIcon(
                            icon: Icons.screen_share_outlined,
                            vectorOverride: EchoSymbolIcons.share,
                            size: EchoUiSpec.iconSizeNav,
                            selected: _bottomIndex == 1,
                          ),
                        ),
                        label: '分享',
                      ),
                      MiuixNavigationRailItem(
                        selected: _bottomIndex == 2,
                        onPressed: () => _selectTab(2),
                        icon: Align(
                          alignment: Alignment.center,
                          child: EchoIcon(
                            icon: Icons.person_outline,
                            vectorOverride: EchoSymbolIcons.contactsCircle,
                            size: EchoUiSpec.iconSizeNav,
                            selected: _bottomIndex == 2,
                          ),
                        ),
                        label: '我的',
                      ),
                    ],
                  );

            if (!useRail && useClassicNav) {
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
                Padding(
                  padding: EdgeInsets.only(top: padding.top),
                  child: railNavigation,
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

class _ControlPanel extends StatelessWidget {
  final int roleIndex;
  final ValueChanged<int> onRoleChanged;
  final Widget master;
  final Widget host;
  final ScrollPhysics scrollPhysics;

  const _ControlPanel({
    required this.roleIndex,
    required this.onRoleChanged,
    required this.master,
    required this.host,
    required this.scrollPhysics,
  });

  @override
  Widget build(BuildContext context) {
    final viewConstraints = BoxConstraints.tight(MediaQuery.sizeOf(context));
    final scrollPadding = AdaptiveLayout.floatingNavScrollPadding(
      context,
      viewConstraints,
    );
    return Padding(
      padding: const EdgeInsets.only(top: EchoUiSpec.spaceSm),
      child: EchoTabSection(
        tabs: const ['主控端', '被控端'],
        selectedIndex: roleIndex,
        onSelected: onRoleChanged,
        child: SingleChildScrollView(
          padding: scrollPadding,
          physics: scrollPhysics,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              EchoLazyIndexedStack(
                index: roleIndex,
                children: [master, host],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ShareTab extends StatefulWidget {
  final ScreenMediaController? mediaController;
  final ShareSession session;
  final ScrollPhysics? scrollPhysics;

  const ShareTab({
    super.key,
    this.mediaController,
    required this.session,
    this.scrollPhysics,
  });

  @override
  State<ShareTab> createState() => _ShareTabState();
}

class _ShareTabState extends State<ShareTab> with TickerProviderStateMixin {
  late final ShareSession _session = widget.session;
  final PermissionGuard _permissions = PermissionGuard();

  /// 开启分享后的序列动画：顶部中央圆点淡入并横向、纵向展开成按钮。
  late final AnimationController _sharePanelController;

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
    if (PlatformCompatibility.instance.legacyUi) {
      controller.stop();
      controller.value = active ? 1 : 0;
      setState(() {
        _opening = active;
        _entryButtonVisible = active;
        _entryAnimating = false;
      });
      return;
    }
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

    // 反向播放时按钮收缩到 0。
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
    if (!await _confirmLanPermissionReason(context, _permissions)) return;
    if (!mounted) return;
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
    ).copyWith(top: EchoUiSpec.spaceSm);
    return AnimatedBuilder(
      animation: _sharePanelController,
      builder: (context, _) {
        return ListenableBuilder(
          listenable: _session,
          builder: (context, _) {
            final shareActionBlocked = _entryAnimating || _shareActionBusy;
            return SingleChildScrollView(
              padding: scrollPadding,
              physics:
                  widget.scrollPhysics ?? const EchoFitContentScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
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
                        EchoText(
                          '开启本机分享后，可连接同一Wi-Fi下的设备并收发消息、分享文件，或远程连接好友设备收发消息。',
                          color: colors.onSurfaceVariantSummary,
                          fontSize: EchoUiSpec.fontSizeFootnote,
                          textAlign: TextAlign.start,
                        ),
                        const SizedBox(height: 14),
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
                                        child: t < 0.5
                                            ? Transform.scale(
                                                scale: 0.55 + 0.45 * t,
                                                child: MiuixIcon(
                                                  vector: MiuixIcons.os4.replace,
                                                  size: EchoUiSpec.iconSizeButton,
                                                  tint: buttonColors.contentColor,
                                                  contentDescription: '进入设备与消息',
                                                ),
                                              )
                                            : Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  MiuixIcon(
                                                    vector: MiuixIcons.os4.replace,
                                                    size: EchoUiSpec.iconSizeButton,
                                                    tint: buttonColors.contentColor,
                                                  ),
                                                  const SizedBox(
                                                    width: EchoUiSpec.spaceSm,
                                                  ),
                                                  EchoText(
                                                    '进入设备与消息',
                                                    color: buttonColors.contentColor,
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
        message: '本机端点不能作为分享对端；请连接同一局域网内的其他设备。',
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

  Future<void> _openWindowsConnectPage() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'WindowsConnectPage'),
        builder: (_) => WindowsConnectPage(session: widget.session),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final localEndpoint = widget.session.localEndpoint;
    final hasLocal = localEndpoint != null;
    final phonePeers = widget.session.peers
        .where((peer) =>
            !widget.session.isSelfEndpoint(peer) && !peer.isWindows)
        .toList();
    final connected = widget.session.isConnected;
    final connectedPeer = connected ? widget.session.connectedPeer : null;
    final manualConnectedPeer =
        connectedPeer?.isManual == true ? connectedPeer : null;
    final windowsConnected = connectedPeer?.isWindows == true;
    final children = <Widget>[];
    if (hasLocal) {
      children.add(
        _LocalPeerCard(
          key: const ValueKey('local-endpoint'),
          endpoint: localEndpoint,
        ),
      );
    }
    children.add(
      _WindowsConnectEntryCard(
        connected: windowsConnected,
        onTap: _openWindowsConnectPage,
      ),
    );
    if (manualConnectedPeer != null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: EchoUiSpec.cardGap),
          child: _PeerCard(
            peer: manualConnectedPeer,
            connected: true,
            onConnect: () {},
            displayTitle: '已手动连接，详情请查看手动连接页。',
            titleMaxLines: 2,
          ),
        ),
      );
    }
    for (final peer in phonePeers) {
      final isConnectedPeer =
          connected && widget.session.connectedHost == peer.host;
      children.add(
        Padding(
          key: ValueKey('${peer.host}:${peer.port}'),
          padding: const EdgeInsets.only(bottom: EchoUiSpec.cardGap),
          child: _PeerCard(
            peer: peer,
            connected: isConnectedPeer,
            onConnect: () => _connect(peer),
          ),
        ),
      );
    }
    if (phonePeers.isEmpty && !windowsConnected) {
      children.add(
        const EchoEmptyState(
          key: ValueKey('peers-empty'),
          icon: Icons.phone_iphone,
          title: '等待发现局域网设备…',
          subtitle: '同一 Wi-Fi 下开启分享的设备会出现在这里',
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: EchoUiSpec.spaceLg),
      children: children,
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
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(EchoUiSpec.chipCornerRadius),
            ),
            child: EchoIcon(
              icon: echoDeviceIcon(isWindows: endpoint.isWindows),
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

/// 分享局域网里的 Windows 设备连接入口：显示未连接/已连接两种图标状态。
class _WindowsConnectEntryCard extends StatelessWidget {
  const _WindowsConnectEntryCard({
    required this.connected,
    required this.onTap,
  });

  final bool connected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final primary = colors.primary;
    return EchoCard(
      key: const ValueKey('windows-connect-entry'),
      margin: EchoUiSpec.cardMargin.copyWith(bottom: EchoUiSpec.cardGap),
      padding: const EdgeInsets.symmetric(
        horizontal: EchoUiSpec.spaceMd,
        vertical: EchoUiSpec.spaceSm,
      ),
      onPressed: EchoHaptic.tapGuard(onTap),
      child: Row(
        children: [
          Container(
            width: EchoUiSpec.leadingBoxSize,
            height: EchoUiSpec.leadingBoxSize,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(EchoUiSpec.chipCornerRadius),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Icon(
                  Icons.computer,
                  size: EchoUiSpec.iconSizeCard,
                  color: primary,
                ),
                if (connected)
                  Positioned(
                    right: -3,
                    bottom: -3,
                    child: Container(
                      padding: const EdgeInsets.all(1),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.phone_iphone,
                        size: 11,
                        color: primary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: EchoUiSpec.spaceMd),
          Expanded(
            child: EchoText(
              connected ? '您已连接至Windows设备' : 'Windows设备连接',
              fontSize: EchoUiSpec.fontSizeBody,
              fontWeight: EchoUiSpec.fontWeightTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: EchoUiSpec.spaceMd),
          const EchoIcon(
            icon: Icons.chevron_right,
            size: EchoUiSpec.iconSizeCard,
          ),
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
    this.displayTitle,
    this.titleMaxLines = 1,
  });

  final LanEndpoint peer;
  final bool connected;
  final VoidCallback onConnect;
  final String? displayTitle;
  final int titleMaxLines;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final title = displayTitle ?? '${peer.displayName}（${peer.host}）';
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
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(EchoUiSpec.chipCornerRadius),
            ),
            child: EchoIcon(
              icon: echoDeviceIcon(isWindows: peer.isWindows),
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
                  maxLines: titleMaxLines,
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
          topBar: EchoSmallTopAppBar(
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
              tabs: const ['局域网', '好友', '消息'],
              selectedIndex: _sectionIndex,
              onSelected: (index) => setState(() => _sectionIndex = index),
              child: EchoLazyIndexedStack(
                index: _sectionIndex,
                children: [
                  _PeerPanel(session: widget.session),
                  const FriendsRemoteTab(),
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

class WindowsConnectPage extends StatefulWidget {
  final ShareSession session;

  const WindowsConnectPage({super.key, required this.session});

  @override
  State<WindowsConnectPage> createState() => WindowsConnectPageState();
}

class WindowsConnectPageState extends State<WindowsConnectPage> {
  int _sectionIndex = 0;
  final TextEditingController _manualAddressController = TextEditingController();
  bool _manualConnecting = false;
  String? _manualError;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.session.removeListener(_refresh);
    _manualAddressController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _connectLanPeer(LanEndpoint peer) async {
    if (widget.session.isSelfPeer(peer)) {
      await showEchoAlertDialog(
        context,
        title: '不能连接自己',
        message: '本机端点不能作为分享对端；请连接同一局域网内的其他设备。',
        actionText: '关闭',
      );
      return;
    }
    final confirmed = await showEchoConfirmDialog(
      context,
      title: '确认连接',
      message: '将连接 ${peer.displayName}（${peer.host}），是否继续？',
      confirmText: '连接',
      cancelText: '取消',
    );
    if (!mounted || !(confirmed ?? false)) return;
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

  Future<void> _connectManualWindows() async {
    if (_manualConnecting) return;
    final input = _manualAddressController.text.trim();
    if (input.isEmpty) {
      setState(() => _manualError = '请输入 Windows设备 IP[:端口]');
      return;
    }
    final peer = LanEndpoint.parseManualAddress(
      input,
      defaultPort: ShareSession.servicePort,
      model: LanEndpoint.windowsModel,
      isManual: true,
    );
    if (peer == null) {
      setState(() {
        _manualError = '地址格式不正确，请输入 IPv4[:端口]，例如 192.168.1.20:47831';
      });
      return;
    }
    if (widget.session.isSelfPeer(peer)) {
      setState(() => _manualError = '不能连接本机端点');
      return;
    }
    setState(() {
      _manualError = null;
      _manualConnecting = true;
    });
    try {
      final confirmed = await showEchoConfirmDialog(
        context,
        title: '确认连接',
        message: '将连接 ${peer.displayName}（${peer.host}），是否继续？',
        confirmText: '连接',
        cancelText: '取消',
      );
      if (!mounted || !(confirmed ?? false)) return;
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
    } finally {
      if (mounted) setState(() => _manualConnecting = false);
    }
  }

  Widget _buildLanConnectTab(BuildContext context) {
    final session = widget.session;
    final connectedPeer = session.isConnected ? session.connectedPeer : null;
    final manualPeer =
        connectedPeer?.isManual == true ? connectedPeer : null;
    final windowsPeers = session.peers
        .where((peer) =>
            !session.isSelfEndpoint(peer) && peer.isWindows)
        .where((peer) => manualPeer == null || peer.host != manualPeer.host)
        .toList();
    final hasCards = manualPeer != null || windowsPeers.isNotEmpty;

    final children = <Widget>[];
    if (manualPeer != null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: EchoUiSpec.cardGap),
          child: _PeerCard(
            peer: manualPeer,
            connected: true,
            onConnect: () {},
            displayTitle: '已手动连接，详情请查看手动连接页。',
            titleMaxLines: 2,
          ),
        ),
      );
    }
    for (final peer in windowsPeers) {
      final isConnected =
          session.isConnected && session.connectedHost == peer.host;
      children.add(
        Padding(
          key: ValueKey('windows-lan-peer-${peer.host}:${peer.port}'),
          padding: const EdgeInsets.only(bottom: EchoUiSpec.cardGap),
          child: _PeerCard(
            peer: peer,
            connected: isConnected,
            onConnect: () => _connectLanPeer(peer),
          ),
        ),
      );
    }
    if (!hasCards) {
      children.add(
        const EchoEmptyState(
          key: ValueKey('windows-lan-empty'),
          icon: Icons.computer,
          title: '等待发现局域网设备…',
          subtitle: '同一 Wi-Fi 下开启分享的设备会出现在这里\n'
              '若无法发现Windows设备则需切换至手动连接，完成连接后请退出至上一页面进行分享。',
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: EchoUiSpec.spaceLg),
      children: children,
    );
  }

  Widget _buildManualConnectTab(BuildContext context) {
    final session = widget.session;
    final connectedPeer = session.isConnected ? session.connectedPeer : null;
    final manualConnectedPeer =
        connectedPeer != null && connectedPeer.isManual
            ? connectedPeer
            : null;
    return ListView(
      padding: const EdgeInsets.only(bottom: EchoUiSpec.spaceLg),
      children: [
        EchoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const EchoCardHeader(
                icon: Icons.computer,
                title: '手动连接Windows设备',
                subtitle: '若无法发现Windows设备，请填写对应设备的「IP:端口」进行连接。',
              ),
              const SizedBox(height: EchoUiSpec.spaceMd),
              MiuixTextField(
                controller: _manualAddressController,
                keyboardType: TextInputType.url,
                label: '默认分享端口${ShareSession.servicePort}',
                useLabelAsPlaceholder: true,
                leadingIcon: const Padding(
                  padding: EdgeInsets.only(left: 12, right: 10),
                  child: EchoIcon(icon: Icons.computer),
                ),
                singleLine: true,
                enabled: !_manualConnecting,
                onSubmitted: (_) => _connectManualWindows(),
              ),
              if (_manualError != null) ...[
                const SizedBox(height: EchoUiSpec.spaceSm),
                EchoText(
                  _manualError!,
                  color: Theme.of(context).colorScheme.error,
                  fontSize: EchoUiSpec.fontSizeCaption,
                ),
              ],
              const SizedBox(height: EchoUiSpec.spaceLg),
              SizedBox(
                width: double.infinity,
                child: EchoButton(
                  onPressed: _manualConnecting ? null : _connectManualWindows,
                  colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const EchoIcon(
                        icon: Icons.computer,
                        size: EchoUiSpec.iconSizeButton,
                      ),
                      const SizedBox(width: EchoUiSpec.spaceSm),
                      EchoText(_manualConnecting ? '正在连接…' : '连接设备'),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (manualConnectedPeer != null)
          Padding(
            padding: const EdgeInsets.only(top: EchoUiSpec.cardGap),
            child: _PeerCard(
              peer: manualConnectedPeer,
              connected: true,
              onConnect: () {},
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return MiuixScaffold(
          topBar: EchoSmallTopAppBar(
            title: 'Windows设备连接',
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
              tabs: const ['局域网连接', '手动连接'],
              selectedIndex: _sectionIndex,
              onSelected: (index) => setState(() => _sectionIndex = index),
              child: EchoLazyIndexedStack(
                index: _sectionIndex,
                children: [
                  _buildLanConnectTab(context),
                  _buildManualConnectTab(context),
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
  final TextEditingController manualAddressController;
  final bool manualPairingMode;
  final ValueChanged<bool> onManualPairingModeChanged;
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
    required this.manualAddressController,
    required this.manualPairingMode,
    required this.onManualPairingModeChanged,
    required this.onConnect,
    required this.onDisconnect,
    required this.onOpenSettings,
    required this.onOpenFullscreen,
    required this.onToggleDecoder,
    required this.onControlEvent,
  });

  @override
  Widget build(BuildContext context) {
    // 屏幕采集状态只用于内部日志和按钮态，不在主控页展示提示。
    final visibleStatus = status.contains('屏幕采集') ? '' : status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _PairingCard(
          connected: connected,
          connecting: connecting,
          manualMode: manualPairingMode,
          onManualModeChanged: onManualPairingModeChanged,
          codeController: codeController,
          manualAddressController: manualAddressController,
          visibleStatus: visibleStatus,
          onConnect: onConnect,
          onDisconnect: onDisconnect,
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


/// 控制页配对卡片：验证码/手动配对模式切换；参考登录方式切换的动画形式，
/// 但本卡片单独使用稍慢的切换速率，不影响登录方式切换。
class _PairingCard extends StatefulWidget {
  final bool connected;
  final bool connecting;
  final bool manualMode;
  final ValueChanged<bool> onManualModeChanged;
  final TextEditingController codeController;
  final TextEditingController manualAddressController;
  final String visibleStatus;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;

  const _PairingCard({
    required this.connected,
    required this.connecting,
    required this.manualMode,
    required this.onManualModeChanged,
    required this.codeController,
    required this.manualAddressController,
    required this.visibleStatus,
    required this.onConnect,
    required this.onDisconnect,
  });

  @override
  State<_PairingCard> createState() => _PairingCardState();
}

class _PairingCardState extends State<_PairingCard>
    with SingleTickerProviderStateMixin {
  // 只调整配对方式切换动画；登录方式切换保持 account_profile.dart 原速率。
  // 低 Android 兼容模式下关闭切换动画。
  Duration get _switchIconDuration => PlatformCompatibility.instance.legacyUi
      ? Duration.zero
      : const Duration(milliseconds: 320);
  Duration get _switchContentDuration => PlatformCompatibility.instance.legacyUi
      ? Duration.zero
      : const Duration(milliseconds: 650);
  late final AnimationController _switchIconController;
  late final CurvedAnimation _switchRotation;
  Timer? _switchTimer;
  bool _switching = false;
  bool _switchToManual = false;

  @override
  void initState() {
    super.initState();
    _switchIconController = AnimationController(
      vsync: this,
      duration: _switchIconDuration,
    );
    _switchRotation = CurvedAnimation(
      parent: _switchIconController,
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  void dispose() {
    _switchTimer?.cancel();
    _switchRotation.dispose();
    _switchIconController.dispose();
    super.dispose();
  }

  void _toggleMode() {
    if (_switching) return;
    final nextManual = !widget.manualMode;
    setState(() {
      _switchToManual = nextManual;
      _switching = true;
    });
    _switchIconController.forward(from: 0);
    _switchTimer?.cancel();
    _switchTimer = Timer(_switchContentDuration, () {
      if (mounted) setState(() => _switching = false);
    });
    widget.onManualModeChanged(nextManual);
  }

  Widget _modeTransition(
    Widget child,
    Animation<double> animation, {
    required Key currentKey,
  }) {
    final entering = child.key == currentKey;
    if (entering) {
      final enter = CurvedAnimation(
        parent: animation,
        curve: const Interval(0.45, 1.0, curve: Curves.easeOut),
      );
      return FadeTransition(
        opacity: enter,
        child: ScaleTransition(
          scale: Tween<double>(begin: 1.15, end: 1.0).animate(enter),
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
  }

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final manualMode = widget.manualMode;
    final fieldKey = ValueKey(manualMode
        ? 'pairing-field-manual'
        : 'pairing-field-code');
    const subtitle =
        '若无法发现Windows设备，请切换为手动配对，填写对应设备的「IP:端口」进行连接。';
    return EchoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: EchoUiSpec.leadingBoxSize,
                height: EchoUiSpec.leadingBoxSize,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(
                    EchoUiSpec.chipCornerRadius,
                  ),
                ),
                child: EchoIcon(
                  icon: Icons.security_outlined,
                  vectorOverride: EchoSymbolIcons.lock,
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
                    Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 4,
                        runSpacing: 2,
                        children: [
                          EchoText(
                            manualMode ? '手动配对' : '验证码配对',
                            fontSize: EchoUiSpec.fontSizeBody,
                            fontWeight: EchoUiSpec.fontWeightTitle,
                          ),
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
                                        _switchToManual ? 1.0 : -1.0;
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
                                  manualMode ? '可切换验证码配对' : '可切换手动配对',
                                  color: colors.onSurfaceVariantSummary,
                                  fontSize: EchoUiSpec.fontSizeCaption,
                                ),
                              ],
                            ),
                          ),
                        ],
                    ),
                    const SizedBox(height: EchoUiSpec.spaceXs),
                    EchoText(
                      subtitle,
                      color: colors.onSurfaceVariantSummary,
                      fontSize: EchoUiSpec.fontSizeFootnote,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: EchoUiSpec.spaceMd),
          AnimatedSwitcher(
            duration: _switchContentDuration,
            transitionBuilder: (child, animation) => _modeTransition(
              child,
              animation,
              currentKey: fieldKey,
            ),
            child: manualMode
                ? MiuixTextField(
                    key: fieldKey,
                    controller: widget.manualAddressController,
                    keyboardType: TextInputType.url,
                    label:
                        '默认控制端口${ControlSession.servicePort}',
                    useLabelAsPlaceholder: true,
                    leadingIcon: const Padding(
                      padding: EdgeInsets.only(left: 12, right: 10),
                      child: EchoIcon(icon: Icons.computer),
                    ),
                    singleLine: true,
                    enabled: !widget.connected,
                    onSubmitted: (_) => widget.onConnect(),
                  )
                : MiuixTextField(
                    key: fieldKey,
                    controller: widget.codeController,
                    keyboardType: TextInputType.number,
                    label: '输入对端 6 位验证码',
                    leadingIcon: const Padding(
                      padding: EdgeInsets.only(left: 12, right: 10),
                      child: EchoIcon(icon: Icons.dialpad_outlined),
                    ),
                    singleLine: true,
                    onSubmitted: (_) => widget.onConnect(),
                  ),
          ),
          const SizedBox(height: EchoUiSpec.spaceMd),
          SizedBox(
            width: double.infinity,
            child: EchoButton(
              onPressed: widget.connected
                  ? widget.onDisconnect
                  : (widget.connecting ? null : widget.onConnect),
              colors: widget.connected
                  ? null
                  : MiuixButtonDefaults.buttonColorsPrimary(context),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.connecting && !widget.connected)
                    const SizedBox(
                      width: EchoUiSpec.iconSizeButton,
                      height: EchoUiSpec.iconSizeButton,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    EchoIcon(
                      icon: widget.connected
                          ? Icons.link_off_outlined
                          : Icons.link_outlined,
                      size: EchoUiSpec.iconSizeButton,
                    ),
                  const SizedBox(width: EchoUiSpec.spaceSm),
                  EchoText(widget.connected
                      ? '结束连接'
                      : widget.connecting
                          ? '正在连接…'
                          : '作为主控端，连接对端'),
                ],
              ),
            ),
          ),
          if (widget.visibleStatus.isNotEmpty) ...[
            const SizedBox(height: EchoUiSpec.spaceSm),
            EchoText(
              widget.visibleStatus,
              color: colors.onSurfaceVariantSummary,
              fontSize: EchoUiSpec.fontSizeCaption,
            ),
          ],
        ],
      ),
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
                      icon: MiuixIcon(
                        vector: MiuixIcons.os4.expandLess,
                        tint: Colors.white,
                      ),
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
                  widget.pairingCode != null
                      ? '连接已结束，可继续使用当前验证码重新连接；2 分钟后可重新生成'
                      : '连接已结束，验证码已自动失效；2 分钟后可重新生成',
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

class ProfileTab extends StatefulWidget {
  const ProfileTab({super.key, this.active = false, this.scrollPhysics});

  final bool active;
  final ScrollPhysics? scrollPhysics;

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  final ScrollController _scrollController = ScrollController();
  EchoAccountProfile? _profile;
  bool _loading = false;
  bool _agreementChecking = false;

  @override
  void initState() {
    super.initState();
    AccountController.instance.addListener(_onAccountChanged);
    BackendContentCenter.instance.addListener(_onContentChanged);
    _profile = AccountController.instance.user == null
        ? null
        : EchoAccountProfile.fromUser(AccountController.instance.user!);
    if (widget.active) {
      unawaited(_checkAgreementOnEnter());
    }
  }

  @override
  void didUpdateWidget(covariant ProfileTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      unawaited(_checkAgreementOnEnter());
    }
  }

  void _onAccountChanged() {
    if (!mounted) return;
    final user = AccountController.instance.user;
    setState(() =>
        _profile = user == null ? null : EchoAccountProfile.fromUser(user));
  }

  void _onContentChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AccountController.instance.removeListener(_onAccountChanged);
    BackendContentCenter.instance.removeListener(_onContentChanged);
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _checkAgreementOnEnter() async {
    if (_agreementChecking) return;
    final account = AccountController.instance;
    if (!account.isLoggedIn || account.localSession) return;
    final user = account.user;
    if (user == null) return;
    final accountKey = user.id.isNotEmpty ? user.id : user.username;
    if (accountKey.isEmpty) return;
    _agreementChecking = true;
    try {
      final document = await BackendServices.fetchAgreement();
      if (!mounted || document == null || document.version.isEmpty) return;
      final accepted =
          AppPreferences.instance.acceptedAgreementVersion(accountKey);
      if (accepted == document.version) return;
      final agreed = await showEchoConfirmDialog(
        context,
        title: '注册协议更新',
        message: '《EchoTone用户注册协议》内容有更新，是否同意？\n\n如不同意，将退出当前账号。',
        confirmText: '同意',
        cancelText: '不同意',
        icon: Icons.description_outlined,
      );
      if (!mounted) return;
      if (agreed == true) {
        await AppPreferences.instance.acceptAgreement(
          accountKey,
          document.version,
        );
        try {
          await BackendServices.acceptAgreement(document.version);
        } catch (_) {
          // 本地已记录同意，服务端确认失败不阻塞用户继续使用。
        }
      } else {
        await account.logout();
      }
    } catch (_) {
      // 协议接口不可用时不打扰用户，保留现有登录状态。
    } finally {
      _agreementChecking = false;
    }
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
    unawaited(_checkAgreementOnEnter());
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

  void _openSystemNotifications() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'SystemNotificationsPage'),
        builder: (context) => const SystemNotificationsPage(),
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
      animationStyle: PlatformCompatibility.instance.legacyUi
          ? null
          : AnimationStyle.noAnimation,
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
    final viewConstraints = BoxConstraints.tight(MediaQuery.sizeOf(context));
    final baseScrollPadding = AdaptiveLayout.floatingNavScrollPadding(
      context,
      viewConstraints,
    );
    final scrollPadding = baseScrollPadding.copyWith(top: EchoUiSpec.spaceSm);
    final colors = MiuixTheme.of(context).colors;
    return ListView(
      controller: _scrollController,
      physics:
          widget.scrollPhysics ?? const EchoFitContentScrollPhysics(),
      padding: scrollPadding,
      children: [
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
                            alignment: Alignment.center,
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
              const SizedBox(height: EchoUiSpec.cardGap),
              EchoCard(
                padding: EdgeInsets.zero,
                // 箭头设置行自身的按压高亮没有圆角；用与卡片一致的 squircle
                // 轮廓裁剪，避免上下边缘出现纯直角高亮。
                child: ClipPath(
                  clipper: const ShapeBorderClipper(
                    shape: MiuixSquircleBorder(
                      cornerRadius: EchoUiSpec.cardCornerRadius,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      MiuixArrowPreference(
                        title: '连接记录',
                        summary: '查看连接记录',
                        startAction: EchoIcon(
                          icon: Icons.history_outlined,
                          vectorOverride: EchoSymbolIcons.browsingHistory,
                          size: EchoUiSpec.iconSizeCard,
                          selected: true,
                        ),
                        onClick: _openShareHistory,
                      ),
                      MiuixArrowPreference(
                        title: '系统通知',
                        summary: '查看系统通知与提醒',
                        startAction: EchoIcon(
                          icon: Icons.notifications_outlined,
                          size: EchoUiSpec.iconSizeCard,
                          selected: true,
                        ),
                        endActions: [
                          if (BackendContentCenter.instance.unreadNotifications > 0)
                            const MiuixBadge(),
                        ],
                        onClick: _openSystemNotifications,
                      ),
                      MiuixArrowPreference(
                        title: '设置',
                        summary: 'EchoTone 功能设置',
                        startAction: EchoIcon(
                          icon: Icons.settings_outlined,
                          vectorOverride: EchoSymbolIcons.settings,
                          size: EchoUiSpec.iconSizeCard,
                          selected: true,
                        ),
                        onClick: _openSettings,
                      ),
                    ],
                  ),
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
  final BackGestureSettings _backGestureSettings = BackGestureSettings.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_backGestureSettings.refreshNavigationMode());
    });
  }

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
    final compatibility = PlatformCompatibility.instance.legacyUi;
    return MiuixScaffold(
      topBar: EchoSmallTopAppBar(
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
          child: ListenableBuilder(
            listenable: Listenable.merge(<Listenable>[
              _backGestureSettings,
              AppPreferences.instance,
              ConnectionHistoryService.instance,
              BackendContentCenter.instance,
            ]),
            builder: (context, _) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildLowAndroidCompatibilityCard(context),
                  _buildLowAndroidCompatibilityNote(context),
                  const SizedBox(height: EchoUiSpec.cardGap),
                  if (!compatibility) ...[
                    _buildFloatingNavigationCard(context),
                    const SizedBox(height: EchoUiSpec.cardGap),
                    if (_backGestureSettings.showSwitch) ...[
                      _buildPredictiveBackCard(context),
                      const SizedBox(height: EchoUiSpec.cardGap),
                    ],
                  ],
                  _buildConnectionRecordRetentionCard(context),
                  const SizedBox(height: EchoUiSpec.cardGap),
                  _buildFeedbackCard(context),
                  const SizedBox(height: EchoUiSpec.cardGap),
                  _buildAnnouncementCard(context),
                  const SizedBox(height: EchoUiSpec.cardGap),
                  _buildVersionCheckCard(context),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildSwitchCard({
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    return EchoCard(
      onPressed: onChanged == null ? null : () => onChanged(!value),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: EchoText(
                  title,
                  fontSize: 16,
                  fontWeight: EchoUiSpec.fontWeightTitle,
                ),
              ),
              MiuixSwitch(value: value, onChanged: onChanged),
            ],
          ),
          if (subtitle != null && subtitle.isNotEmpty) ...[
            const SizedBox(height: EchoUiSpec.spaceSm),
            EchoText(
              subtitle,
              color: MiuixTheme.of(context).colors.onSurfaceVariantSummary,
              fontSize: EchoUiSpec.fontSizeCaption,
              height: EchoUiSpec.lineHeightBody,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLowAndroidCompatibilityCard(BuildContext context) {
    final forced = PlatformCompatibility.instance.compatibilityForced;
    final value =
        forced || AppPreferences.instance.lowAndroidCompatibilityMode;
    return _buildSwitchCard(
      title: '低Android版本兼容模式',
      subtitle: '*该调整需在软件重启后生效。',
      value: value,
      onChanged: forced
          ? null
          : (next) => unawaited(_toggleLowAndroidCompatibility(next)),
    );
  }

  Widget _buildLowAndroidCompatibilityNote(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        EchoUiSpec.spaceMd,
        EchoUiSpec.spaceSm,
        EchoUiSpec.spaceMd,
        0,
      ),
      child: EchoText(
        'Android 9及以下版本强制启用，如您在使用过程中遇到卡顿及显示等问题，也可尝试开启。',
        color: MiuixTheme.of(context).colors.onSurfaceVariantSummary,
        fontSize: EchoUiSpec.fontSizeFootnote,
        height: EchoUiSpec.lineHeightBody,
      ),
    );
  }

  Future<void> _toggleLowAndroidCompatibility(bool value) async {
    if (PlatformCompatibility.instance.compatibilityForced) return;
    final confirmed = await showEchoConfirmDialog(
      context,
      title: '需要重新启动',
      message: value
          ? '开启低Android版本兼容模式后需要重新启动软件才能生效。'
          : '关闭低Android版本兼容模式后需要重新启动软件才能生效。',
      confirmText: '确定',
      cancelText: '取消',
    );
    if (confirmed != true || !mounted) return;
    await AppPreferences.instance.setLowAndroidCompatibilityMode(value);
    if (!mounted) return;
    final restarted = await AppRestart.restart();
    if (!restarted && mounted) {
      await showEchoAlertDialog(
        context,
        title: '无法自动重启',
        message: '设置已保存，请手动关闭并重新打开软件使兼容模式生效。',
        actionText: '知道了',
        icon: Icons.restart_alt_outlined,
      );
    }
  }

  Widget _buildFloatingNavigationCard(BuildContext context) {
    return _buildSwitchCard(
      title: '悬浮导航栏',
      subtitle: '*该调整需在软件重启后生效。',
      value: AppPreferences.instance.floatingNavigationEnabled,
      onChanged: (value) =>
          unawaited(AppPreferences.instance.setFloatingNavigationEnabled(value)),
    );
  }

  Widget _buildConnectionRecordRetentionCard(BuildContext context) {
    final service = ConnectionHistoryService.instance;
    return _buildSwitchCard(
      title: '保留局域网连接记录',
      subtitle: service.available ? null : '本地账号或未登录时默认关闭，登录后端账号后可用。',
      value: service.enabled,
      onChanged: service.available
          ? (value) => unawaited(_toggleConnectionRecordRetention(value))
          : null,
    );
  }

  Future<void> _toggleConnectionRecordRetention(bool value) async {
    final saved = await ConnectionHistoryService.instance.setEnabled(value);
    if (!saved && mounted) {
      await showEchoAlertDialog(
        context,
        title: '设置失败',
        message: '暂时无法保存连接记录留存设置，请检查网络后重试。',
        actionText: '知道了',
        icon: Icons.cloud_off_outlined,
      );
    }
  }

  void _openFeedbackHistory() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'FeedbackHistoryPage'),
        builder: (_) => const FeedbackHistoryPage(),
      ),
    );
  }

  void _openOfficialAnnouncements() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'OfficialAnnouncementsPage'),
        builder: (_) => const OfficialAnnouncementsPage(),
      ),
    );
  }

  void _openRecentUpdates() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'RecentUpdatesPage'),
        builder: (_) => const RecentUpdatesPage(),
      ),
    );
  }

  Widget _buildPredictiveBackCard(BuildContext context) {
    return EchoCard(
      onPressed: () => unawaited(
        _backGestureSettings.setEnabled(!_backGestureSettings.enabled),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Expanded(
            child: EchoText(
              '预测性返回动画（Beta）',
              fontSize: 16,
              fontWeight: EchoUiSpec.fontWeightTitle,
            ),
          ),
          MiuixSwitch(
            value: _backGestureSettings.enabled,
            onChanged: (value) =>
                unawaited(_backGestureSettings.setEnabled(value)),
          ),
        ],
      ),
    );
  }

  Widget _buildFeedbackCard(BuildContext context) {
    final unread = BackendContentCenter.instance.unreadFeedback;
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
          const SizedBox(height: EchoUiSpec.spaceMd),
          SizedBox(
            width: double.infinity,
            child: EchoButton(
              onPressed: _openFeedbackHistory,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const EchoIcon(
                    icon: Icons.history_outlined,
                    size: EchoUiSpec.iconSizeButton,
                  ),
                  const SizedBox(width: EchoUiSpec.spaceSm),
                  const EchoText('查看反馈记录'),
                  if (unread > 0) ...[
                    const SizedBox(width: 6),
                    const MiuixBadge(),
                  ],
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
      onPressed: _openOfficialAnnouncements,
      child: const EchoCardHeader(
        icon: Icons.campaign_outlined,
        title: '官方公告',
        subtitle: '查看最新官方公告',
        trailing: EchoIcon(
          icon: Icons.chevron_right,
          size: EchoUiSpec.iconSizeButton,
        ),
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
          SizedBox(
            width: double.infinity,
            child: EchoButton(
              onPressed: _openRecentUpdates,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EchoIcon(
                    icon: Icons.history_outlined,
                    size: EchoUiSpec.iconSizeButton,
                  ),
                  SizedBox(width: EchoUiSpec.spaceSm),
                  EchoText('查看近期更新'),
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
