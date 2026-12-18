import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'core/adaptive_layout.dart';
import 'core/announcement_store.dart';
import 'core/bug_report.dart';
import 'core/content_audit.dart';
import 'core/display_settings.dart';
import 'core/notification_controller.dart';
import 'core/permission_guard.dart';
import 'core/update_checker.dart';
import 'core/platform_compatibility.dart';
import 'pair/pair_controller.dart';
import 'network/connection_session.dart';
import 'network/lan_discovery.dart';
import 'network/lan_endpoint.dart';
import 'network/ble_pairing.dart';
import 'network/share_session.dart';
import 'remote/screen_media_controller.dart';
import 'ui/account_profile.dart';
import 'ui/display_settings_page.dart';
import 'ui/echo_expand_page_route.dart';
import 'ui/echo_glass_back_button.dart';
import 'ui/echo_glass_dialog.dart';
import 'ui/echo_glass_theme.dart';
import 'ui/echo_glass_ui_scope.dart';
import 'ui/echo_layout.dart';
import 'ui/echo_liquid_button.dart';
import 'ui/echo_ui.dart';
import 'ui/remote_share_panel.dart';

void main() {
  final report = BugReportController.instance;

  runZonedGuarded(
    () async {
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

      await PlatformCompatibility.instance.ensureInitialized();
      await DisplaySettings.load();
      final useLiquidGlass = PlatformCompatibility.instance.usesOtherSystemUi;
      if (useLiquidGlass) {
        await LiquidGlassWidgets.initialize();
      }
      await MiuixGlassRendering.load();
      runApp(
        useLiquidGlass
            ? LiquidGlassWidgets.wrap(
                child: const RemoteControlApp(),
                adaptiveQuality: true,
              )
            : const RemoteControlApp(),
      );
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
    return EchoGlassUiScope(
      enabled: PlatformCompatibility.instance.usesOtherSystemUi,
      child: ValueListenableBuilder<double>(
        valueListenable: DisplaySettings.glassTint,
        builder: (context, tint, child) => GlassTheme(
          data: buildEchoGlassTheme(tint),
          child: child!,
        ),
        child: MiuixSystemTheme(
          textStyles: _appTextStyles(),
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
                  home: DefaultTextStyle.merge(
                    style: const TextStyle(decoration: TextDecoration.none),
                    child: const HomePage(),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with TickerProviderStateMixin {
  final PairController _pair = PairController();
  final ConnectionSession _session = ConnectionSession();
  final PermissionGuard _permissions = PermissionGuard();
  final LanDiscovery _lan = LanDiscovery();
  final BlePairing _ble = BlePairing();
  final ScreenMediaController _screenMedia = ScreenMediaController();
  final TextEditingController _codeController = TextEditingController();
  final MiuixSnackbarHostState _snackbarHostState = MiuixSnackbarHostState();
  final MiuixLayerBackdrop _navBackdrop = MiuixLayerBackdrop();
  Timer? _uiRefreshTimer;
  bool _pairCodeExpired = false;
  bool _discoveryReady = false;
  bool _notificationReady = false;
  String _status = '';
  bool _hostConnected = false;
  bool _remoteConnected = false;
  LanEndpoint? _discovered;
  int _bottomIndex = 0;
  int _roleIndex = 0;
  bool _glassBackdropActive = false;
  final GlobalKey _bodyKey = GlobalKey();
  int _pageSlide = 1;
  late final AnimationController _pageTransition;

  @override
  void initState() {
    super.initState();
    _pageTransition = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      value: 1,
    );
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
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _evaluateGlassBackdrop());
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
    if (discoveryReady) {
      await _lan.startDiscovery();
    }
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
    if (ready) {
      await _lan.startDiscovery();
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
    return showEchoAnimatedConfirm(
      context: context,
      title: '连接请求',
      message: '$model（${endpoint.host}）正在与你发生连接，是否允许？',
      cancelLabel: '拒绝',
      confirmLabel: '允许',
    );
  }

  Future<bool> _confirmOutgoing(LanEndpoint endpoint) async {
    final model = endpoint.model ?? '未知机型';
    return showEchoAnimatedConfirm(
      context: context,
      title: '确认连接',
      message: '将连接 $model（${endpoint.host}），是否继续？',
      cancelLabel: '取消',
      confirmLabel: '连接',
    );
  }

  Future<void> _connectRemote() async {
    await _ensureDiscovery();
    if (!_discoveryReady) return;

    final endpoint = _discovered;
    if (endpoint == null) {
      setState(() => _status = '尚未发现局域网内的被控端设备');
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
    try {
      if (endpoint.host == '0.0.0.0' || !endpoint.isValid) {
        setState(() => _status = '发现的被控端地址无效，请确认两台设备处于同一Wi-Fi');
        return;
      }
      final confirmed = await _confirmOutgoing(endpoint);
      if (!mounted || !confirmed) return;
      await endpoint.connect();
      _session.attach(video: false, control: false, remote: endpoint);
      setState(() {
        _remoteConnected = true;
        _status = '验证码校验通过，局域网连接已建立';
      });
    } catch (error) {
      setState(() {
        _remoteConnected = false;
        _status = '局域网连接失败：$error';
      });
    }
  }

  Future<void> _disconnectRemote() async {
    await _discovered?.close();
    _session.reset();
    _discovered = null;
    if (mounted) {
      setState(() {
        _remoteConnected = false;
        _status = '主控连接已结束';
      });
    }
  }

  Future<void> _startScreenCapture() async {
    bool granted = false;
    try {
      granted = await _screenMedia.requestProjection();
    } catch (_) {
      return;
    }
    if (!granted) return;
    await _screenMedia.startCapture(
      width: 1280,
      height: 720,
      fps: 30,
      bitrate: 4000000,
    );
  }

  Future<void> _toggleScreenDecoder() async {
    await _screenMedia.toggleDecoder(width: 1280, height: 720);
    if (mounted) setState(() {});
  }

  Future<void> _stopScreenCapture() async {
    await _screenMedia.stopCapture();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _pageTransition.dispose();
    _uiRefreshTimer?.cancel();
    _ble.dispose();
    _lan.stop();
    _screenMedia.dispose();
    _codeController.dispose();
    _snackbarHostState.dispose();
    _navBackdrop.dispose();
    super.dispose();
  }

  void _updateGlassBackdrop(ScrollNotification notification) {
    final metrics = notification.metrics;
    final active = metrics.maxScrollExtent > 0;
    if (active != _glassBackdropActive) {
      setState(() => _glassBackdropActive = active);
    }
  }

  void _evaluateGlassBackdrop() {
    if (!mounted) return;
    var active = false;
    void visit(Element element) {
      if (element.widget is Scrollable) {
        final state = (element as StatefulElement).state;
        if (state is ScrollableState) {
          final metrics = state.position;
          if (metrics.maxScrollExtent > 0) {
            active = true;
          }
        }
      }
      element.visitChildren(visit);
    }

    _bodyKey.currentContext?.visitChildElements(visit);
    if (active != _glassBackdropActive) {
      setState(() => _glassBackdropActive = active);
    }
  }

  void _selectTab(int index) {
    if (index == _bottomIndex) return;
    if (EchoGlassUiScope.of(context)) HapticFeedback.selectionClick();
    final forward = index > _bottomIndex;
    setState(() {
      _bottomIndex = index;
      _pageSlide = forward ? 1 : -1;
    });
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _pageTransition.value = 1;
    } else {
      _pageTransition.forward(from: 0);
    }
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _evaluateGlassBackdrop());
  }

  Widget _buildGlassShell(BuildContext context, BoxConstraints constraints) {
    final colors = MiuixTheme.of(context).colors;
    final mediaPadding = MediaQuery.paddingOf(context);
    final safeTop = mediaPadding.top;
    final safeLeft = mediaPadding.left;
    final useSidebar =
        AdaptiveLayout.useSideNavigationBar(context, constraints);
    final sidebarExpanded = constraints.maxWidth >= 700;
    const appBarHeight = 48.0;

    final brand = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(
          'assets/branding/echotone_mark.png',
          width: 26,
          height: 26,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          excludeFromSemantics: true,
        ),
        const SizedBox(width: 8),
        Text(
          '同频 EchoTone',
          style: TextStyle(
            fontFamily: 'MiSans',
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: colors.onSurface,
            decoration: TextDecoration.none,
          ),
        ),
      ],
    );

    final pages = AnimatedBuilder(
      animation: _pageTransition,
      child: IndexedStack(
        key: _bodyKey,
        index: _bottomIndex,
        children: [
          _ControlPanel(
            roleIndex: _roleIndex,
            onRoleChanged: (index) => setState(() => _roleIndex = index),
            master: MasterTab(
              permissionsReady: _discoveryReady,
              status: _status,
              codeController: _codeController,
              connected: _remoteConnected,
              decoderActive: _screenMedia.decoderActive,
              onConnect: _connectRemote,
              onDisconnect: _disconnectRemote,
              onOpenSettings: _permissions.openSettingsIfNeeded,
              textureId: _screenMedia.textureId,
              onToggleDecoder: _toggleScreenDecoder,
            ),
            host: HostTab(
              permissionsReady: _discoveryReady,
              pairingCode: _pair.activeCode,
              codeExpired: _pair.codeExpired,
              connected: _hostConnected,
              captureActive: _screenMedia.captureActive,
              onStart: _startHost,
              onToggleCapture: _screenMedia.captureActive
                  ? _stopScreenCapture
                  : _startScreenCapture,
            ),
          ),
          ShareTab(mediaController: _screenMedia),
          const ProfileTab(),
        ],
      ),
      builder: (context, child) {
        final progress = Curves.easeOutCubic.transform(_pageTransition.value);
        return Opacity(
          opacity: 0.35 + 0.65 * progress,
          child: Transform.translate(
            offset: Offset(_pageSlide * 10 * (1 - progress), 0),
            child: child,
          ),
        );
      },
    );

    final sidebarWidth = sidebarExpanded ? 164.0 : 88.0;
    final sidebarReserve = safeLeft + sidebarWidth + 22;

    final body = EchoGlassBackdrop(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.only(top: safeTop + appBarHeight),
              child: useSidebar
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(width: sidebarReserve),
                        Expanded(
                          child: MediaQuery.removePadding(
                            context: context,
                            removeLeft: true,
                            child: EchoResponsiveBody(
                              scaffoldPadding: EdgeInsets.zero,
                              constraints: constraints,
                              child: pages,
                            ),
                          ),
                        ),
                      ],
                    )
                  : EchoResponsiveBody(
                      scaffoldPadding: EdgeInsets.zero,
                      constraints: constraints,
                      child: pages,
                    ),
            ),
          ),
          if (useSidebar)
            Positioned(
              left: safeLeft + 14,
              top: safeTop + appBarHeight + 6,
              child: _buildGlassSidebar(
                context,
                expanded: sidebarExpanded,
                width: sidebarWidth,
              ),
            ),
        ],
      ),
    );

    return GlassScaffold(
      backgroundColor: colors.surface,
      extendBody: true,
      edgeFade: false,
      appBar: GlassAppBar(
        centerTitle: false,
        toolbarHeight: appBarHeight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        title: brand,
      ),
      bottomBarHeight: 102,
      bottomBar: useSidebar
          ? null
          : ValueListenableBuilder<double>(
              valueListenable: DisplaySettings.glassTint,
              builder: (context, tint, _) => _buildGlassTabBar(context, tint),
            ),
      body: body,
    );
  }

  Widget _buildGlassTabBar(BuildContext context, double tint) {
    final colors = MiuixTheme.of(context).colors;
    // The bar was designed to stay clear by default; only the tinted half of
    // the slider adds a white glass tint to it.
    final barTint = tint <= 0.45
        ? const Color(0x00000000)
        : echoGlassTintColor(Theme.of(context).brightness, tint);
    final barBlur =
        tint <= 0.45 ? 5 * (tint / 0.45) : 5 + 3 * ((tint - 0.45) / 0.55);
    return GlassAdaptiveScope(
      minQuality: GlassQuality.premium,
      initialQuality: GlassQuality.premium,
      child: GlassTabBar.bottom(
        tabs: const [
          GlassTab(icon: Icon(Icons.touch_app_outlined), label: '控制'),
          GlassTab(icon: Icon(Icons.screen_share_outlined), label: '分享'),
          GlassTab(icon: Icon(Icons.person_outline), label: '我的'),
        ],
        selectedIndex: _bottomIndex,
        onTabSelected: _selectTab,
        selectedIconColor: colors.primary,
        unselectedIconColor: colors.onSurfaceVariantSummary,
        selectedLabelColor: colors.primary,
        unselectedLabelColor: colors.onSurfaceVariantSummary,
        labelFontSize: 11,
        quality: GlassQuality.premium,
        backgroundQuality: GlassQuality.premium,
        settings: LiquidGlassSettings(
          glassColor: barTint,
          thickness: 26,
          blur: barBlur,
          lightIntensity: 0.68,
          glowIntensity: 0.92,
          chromaticAberration: 0.022,
          refractiveIndex: 1.32,
        ),
        indicatorSettings: const LiquidGlassSettings(
          thickness: 22,
          lightIntensity: 0.78,
          glowIntensity: 0.92,
        ),
      ),
    );
  }

  Widget _buildGlassSidebar(
    BuildContext context, {
    required bool expanded,
    required double width,
  }) {
    final colors = MiuixTheme.of(context).colors;
    const items = <(IconData, String)>[
      (Icons.touch_app_outlined, '控制'),
      (Icons.screen_share_outlined, '分享'),
      (Icons.person_outline, '我的'),
    ];
    return GlassContainer(
      width: width,
      padding: EdgeInsets.symmetric(
        horizontal: expanded ? 10 : 6,
        vertical: 8,
      ),
      shape: const LiquidRoundedSuperellipse(borderRadius: 30),
      quality: GlassQuality.premium,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            _GlassSidebarItem(
              icon: items[i].$1,
              label: items[i].$2,
              selected: _bottomIndex == i,
              expanded: expanded,
              onTap: () => _selectTab(i),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (EchoGlassUiScope.of(context)) {
      return LayoutBuilder(builder: _buildGlassShell);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail = AdaptiveLayout.useSideNavigation(context, constraints);
        final legacyUi = PlatformCompatibility.instance.legacyUi;
        final navTheme = MiuixTheme.of(context);
        final navDark = navTheme.colors.background.computeLuminance() < .5;
        final navFill =
            navDark ? const Color(0xFF2C2C2C) : const Color(0xFFFFFFFF);
        final navMaterial = MiuixGlassMaterials.puredThinGlass(
          navDark,
        ).copyWith(blurRadius: 12);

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
                color: navFill,
                shape: const StadiumBorder(),
              ),
              child: MiuixGlassNavigationBar(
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
          topBar: const MiuixSmallTopAppBar(title: '同频 EchoTone'),
          snackbarHost: MiuixSnackbarHost(state: _snackbarHostState),
          bottomBar: useRail ? null : (legacyUi ? legacyNavigation : null),
          content: (padding) {
            Widget buildBody(BoxConstraints bodyConstraints) {
              return EchoResponsiveBody(
                scaffoldPadding: padding,
                constraints: bodyConstraints,
                child: MiuixLayerBackdropCapture(
                  backdrop: _navBackdrop,
                  pixelRatio: 1.0,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      _updateGlassBackdrop(notification);
                      return false;
                    },
                    child: AnimatedBuilder(
                      animation: _pageTransition,
                      child: IndexedStack(
                        key: _bodyKey,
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
                              connected: _remoteConnected,
                              decoderActive: _screenMedia.decoderActive,
                              onConnect: _connectRemote,
                              onDisconnect: _disconnectRemote,
                              onOpenSettings: _permissions.openSettingsIfNeeded,
                              textureId: _screenMedia.textureId,
                              onToggleDecoder: _toggleScreenDecoder,
                            ),
                            host: HostTab(
                              permissionsReady: _discoveryReady,
                              pairingCode: _pair.activeCode,
                              codeExpired: _pair.codeExpired,
                              connected: _hostConnected,
                              captureActive: _screenMedia.captureActive,
                              onStart: _startHost,
                              onToggleCapture: _screenMedia.captureActive
                                  ? _stopScreenCapture
                                  : _startScreenCapture,
                            ),
                          ),
                          ShareTab(mediaController: _screenMedia),
                          const ProfileTab(),
                        ],
                      ),
                      builder: (context, child) {
                        final progress = Curves.easeOutCubic
                            .transform(_pageTransition.value);
                        return Opacity(
                          opacity: 0.35 + 0.65 * progress,
                          child: Transform.translate(
                            offset: Offset(_pageSlide * 10 * (1 - progress), 0),
                            child: child,
                          ),
                        );
                      },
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

Future<bool> showEchoAnimatedConfirm({
  required BuildContext context,
  required String title,
  required String message,
  String cancelLabel = '取消',
  String confirmLabel = '确定',
}) async {
  if (!EchoGlassUiScope.of(context)) {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(cancelLabel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result ?? false;
  }
  final disableAnimations =
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierLabel: title,
    barrierColor: Colors.black54,
    transitionDuration:
        disableAnimations ? Duration.zero : const Duration(milliseconds: 240),
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      return Center(
        child: AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(cancelLabel),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(confirmLabel),
            ),
          ],
        ),
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
  return result ?? false;
}

class _GlassSidebarItem extends StatelessWidget {
  const _GlassSidebarItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.expanded,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final foreground =
        selected ? colors.primary : colors.onSurfaceVariantSummary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: EchoMotion.standard,
          curve: EchoMotion.effects,
          height: expanded ? 48 : 64,
          padding: expanded ? const EdgeInsets.symmetric(horizontal: 12) : null,
          decoration: BoxDecoration(
            color: selected
                ? colors.primary.withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(expanded ? 16 : 22),
          ),
          child: expanded
              ? Row(
                  children: [
                    Icon(icon, size: 22, color: foreground),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'MiSans',
                          fontSize: 14,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
                          color: foreground,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 24, color: foreground),
                    const SizedBox(height: 4),
                    Text(
                      label,
                      style: TextStyle(
                        fontFamily: 'MiSans',
                        fontSize: 11,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color: foreground,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ],
                ),
        ),
      ),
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
            glass: true,
            tabs: const ['主控端', '被控端'],
            selectedIndex: roleIndex,
            onSelected: onRoleChanged,
            child: SingleChildScrollView(
              padding: scrollPadding,
              physics: const EchoFitContentScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (landscape) title,
                  EchoGlassUiScope.of(context)
                      ? EchoTabSwitcher(
                          index: roleIndex,
                          children: [master, host],
                        )
                      : IndexedStack(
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

  const ShareTab({super.key, this.mediaController});

  @override
  State<ShareTab> createState() => _ShareTabState();
}

class _ShareTabState extends State<ShareTab> {
  final ShareSession _session = ShareSession();
  final PermissionGuard _permissions = PermissionGuard();

  @override
  void initState() {
    super.initState();
    _session.confirmIncoming = _confirmIncoming;
    _session.attachMediaController(widget.mediaController);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final ready = await _permissions.ensureDiscovery();
      if (ready && mounted) {
        await _session.startDiscovery();
      }
    });
  }

  Future<bool> _confirmIncoming(String remoteAddress, String? model) async {
    return showEchoAnimatedConfirm(
      context: context,
      title: '连接请求',
      message: '${model ?? '未知机型'}（$remoteAddress）正在与你分享连接，是否允许？',
      cancelLabel: '拒绝',
      confirmLabel: '允许',
    );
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
    await _session.startHost();
  }

  @override
  Widget build(BuildContext context) {
    final miuixTheme = MiuixTheme.of(context);
    final colors = miuixTheme.colors;
    final viewConstraints = BoxConstraints.tight(MediaQuery.sizeOf(context));
    final scrollPadding = AdaptiveLayout.floatingNavScrollPadding(
      context,
      viewConstraints,
    );
    return ListenableBuilder(
      listenable: _session,
      builder: (context, _) {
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
                      EchoLiquidButton(
                        onPressed: _session.stopHost,
                        icon: Icons.stop_circle_outlined,
                        label: '关闭本机分享',
                        expand: true,
                      )
                    else
                      EchoLiquidButton(
                        onPressed: _startShare,
                        icon: Icons.wifi_tethering_outlined,
                        label: '开启本机分享',
                        accent: true,
                        expand: true,
                        style: GlassButtonStyle.filled,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: EchoUiSpec.spaceMd),
              if (_session.isActive)
                EchoLiquidButton(
                  onPressed: _openWorkspace,
                  icon: Icons.swap_horiz_outlined,
                  label: '进入设备与消息',
                  accent: true,
                  expand: true,
                  style: GlassButtonStyle.filled,
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: EchoUiSpec.spaceXs,
                      vertical: EchoUiSpec.spaceXs),
                  child: EchoText(
                    '开启本机分享后，可连接同一 Wi-Fi 下的设备并收发消息。',
                    color: colors.onSurfaceVariantSummary,
                    fontSize: EchoUiSpec.fontSizeFootnote,
                    textAlign: TextAlign.start,
                  ),
                ),
            ],
          ),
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
    final model = peer.model ?? '未知机型';
    return showEchoAnimatedConfirm(
      context: context,
      title: '确认连接',
      message: '将连接 $model（${peer.host}），是否继续？',
      cancelLabel: '取消',
      confirmLabel: '连接',
    );
  }

  Future<void> _connect(LanEndpoint peer) async {
    if (widget.session.isSelfPeer(peer)) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('不能连接自己'),
          content: const Text('本机端点不能作为分享对端；请连接同一局域网内的其他手机。'),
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
    final peers = widget.session.peers
        .where((peer) => !widget.session.isSelfEndpoint(peer))
        .toList();
    final localEndpoint = widget.session.localEndpoint;

    final hasLocal = localEndpoint != null;
    final itemCount = (hasLocal ? 1 : 0) + (peers.isEmpty ? 1 : peers.length);
    final connected = widget.session.isConnected;

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: EchoUiSpec.spaceLg),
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
          padding: const EdgeInsets.only(bottom: EchoUiSpec.listRowGap),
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
      margin: const EdgeInsets.only(bottom: EchoUiSpec.listRowGap),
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
                  '本机设备',
                  fontSize: EchoUiSpec.fontSizeBody,
                  fontWeight: EchoUiSpec.fontWeightTitle,
                  color: colors.onSurfaceVariantSummary,
                ),
                const SizedBox(height: EchoUiSpec.spaceXs),
                EchoText(
                  '${endpoint.host}:${endpoint.port}',
                  color: colors.onSurfaceVariantSummary,
                  fontSize: EchoUiSpec.fontSizeCaption,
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
    final title = peer.model ?? '${peer.host}:${peer.port}';
    final subtitle = peer.host;

    return EchoCard(
      margin: EdgeInsets.zero,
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
                    fontSize: EchoUiSpec.fontSizeCaption,
                  ),
                ],
                const SizedBox(height: EchoUiSpec.spaceSm),
                const _PeerTag(text: '局域网 IP'),
              ],
            ),
          ),
          const SizedBox(width: EchoUiSpec.spaceMd),
          if (connected)
            const _PeerTag(text: '已连接', neutral: false)
          else
            MiuixTextButton('连接', onPressed: onConnect),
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
    final localFile = File(path);
    final length = await localFile.length();
    final name = localFile.uri.pathSegments.last;
    final reason = LocalFileAudit.violationReason(name, length);
    if (reason != null) {
      widget.session.rejectFile(name, length, reason);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(reason)),
        );
      }
      return;
    }
    await widget.session.sendFile(localFile);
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
                      subtitle: '连接同一 Wi-Fi 下的设备后，可在此收发消息与文件。',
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
                        );
                      },
                    ),
            ),
            EchoKeyboardInsetPadding(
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
                    child: EchoGlassPanel(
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
        return EchoPageScaffold(
          title: '设备与消息',
          leading: EchoGlassBackButton(
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          content: (_, padding) => EchoResponsiveBody(
            scaffoldPadding: padding,
            topPadding: EchoGlassUiScope.of(context) ? EchoUiSpec.spaceMd : 0,
            constraints: constraints,
            child: EchoTabSection(
              tabs: const ['局域网', '远程', '消息'],
              selectedIndex: _sectionIndex,
              onSelected: (index) => setState(() => _sectionIndex = index),
              child: IndexedStack(
                index: _sectionIndex,
                children: [
                  _PeerPanel(session: widget.session),
                  const RemoteSharePanel(),
                  _MessagePanel(session: widget.session),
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
  final bool decoderActive;
  final String status;
  final TextEditingController codeController;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;
  final VoidCallback onOpenSettings;
  final int? textureId;
  final VoidCallback onToggleDecoder;

  const MasterTab({
    super.key,
    required this.permissionsReady,
    required this.connected,
    required this.decoderActive,
    required this.status,
    required this.codeController,
    required this.onConnect,
    required this.onDisconnect,
    required this.onOpenSettings,
    this.textureId,
    required this.onToggleDecoder,
  });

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
                icon: Icons.security_outlined,
                title: '验证码配对',
                subtitle: '定位与蓝牙用于发现同一 Wi-Fi 或近距离配对设备；通知用于后台分享状态提示。',
              ),
              const SizedBox(height: EchoUiSpec.spaceLg),
              EchoTextField(
                controller: codeController,
                keyboardType: TextInputType.number,
                label: '输入对端 6 位验证码',
                icon: Icons.dialpad_outlined,
                singleLine: true,
                onSubmitted: (_) => onConnect(),
              ),
              const SizedBox(height: EchoUiSpec.spaceLg),
              EchoLiquidButton(
                onPressed: connected ? onDisconnect : onConnect,
                icon: connected ? Icons.link_off_outlined : Icons.link_outlined,
                label: connected ? '结束连接' : '作为主控端，连接对端',
                accent: !connected,
                expand: true,
                style: GlassButtonStyle.filled,
              ),
              if (status.isNotEmpty) ...[
                const SizedBox(height: EchoUiSpec.spaceMd),
                EchoText(
                  status,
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
                title: '投屏预览',
              ),
              if (textureId != null) ...[
                const SizedBox(height: EchoUiSpec.spaceMd),
                GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (context) => ProjectionPage(
                        textureId: textureId!,
                        onClose: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: ClipRRect(
                      borderRadius:
                          BorderRadius.circular(EchoUiSpec.controlCornerRadius),
                      child: Texture(textureId: textureId!),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: EchoUiSpec.spaceLg),
              EchoLiquidButton(
                onPressed: onToggleDecoder,
                icon: decoderActive
                    ? Icons.videocam_off_outlined
                    : Icons.videocam_outlined,
                label: decoderActive ? '停止接收投屏' : '准备接收投屏',
                expand: true,
              ),
            ],
          ),
        ),
        if (!permissionsReady) ...[
          const SizedBox(height: EchoUiSpec.cardGap),
          EchoLiquidButton(
            onPressed: onOpenSettings,
            icon: Icons.settings_outlined,
            label: '前往系统设置开启权限',
            expand: true,
          ),
        ],
      ],
    );
  }
}

class ProjectionPage extends StatelessWidget {
  final int textureId;
  final VoidCallback onClose;

  const ProjectionPage({
    super.key,
    required this.textureId,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const EchoText('投屏画面'),
        actions: [
          IconButton(
            onPressed: onClose,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius:
                    BorderRadius.circular(EchoUiSpec.controlCornerRadius),
                child: Texture(textureId: textureId),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(EchoUiSpec.spaceLg),
              child: EchoButton(
                onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: EchoText('触控控制通道待接入')),
                ),
                colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EchoIcon(icon: Icons.touch_app_outlined),
                    SizedBox(width: EchoUiSpec.spaceSm),
                    EchoText('控制设备'),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class HostTab extends StatelessWidget {
  final bool permissionsReady;
  final String? pairingCode;
  final bool codeExpired;
  final bool connected;
  final bool captureActive;
  final VoidCallback onStart;
  final VoidCallback onToggleCapture;

  const HostTab({
    super.key,
    required this.permissionsReady,
    required this.pairingCode,
    required this.codeExpired,
    required this.connected,
    required this.captureActive,
    required this.onStart,
    required this.onToggleCapture,
  });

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
                subtitle: '开启本机屏幕共享，主控端输入验证码后即可查看并操控这台手机。',
              ),
              const SizedBox(height: EchoUiSpec.spaceLg),
              _CodeBadge(
                code: pairingCode != null && !codeExpired
                    ? pairingCode!
                    : '******',
              ),
              if (connected) ...[
                const SizedBox(height: EchoUiSpec.spaceSm),
                EchoText(
                  '连接已结束，验证码已自动失效；2 分钟后可重新生成',
                  color: colors.primary,
                  fontSize: EchoUiSpec.fontSizeCaption,
                ),
              ],
              if (pairingCode != null) ...[
                const SizedBox(height: EchoUiSpec.spaceSm),
                EchoText(
                  '验证码 10 分钟内有效',
                  color: colors.onSurfaceVariantSummary,
                  fontSize: EchoUiSpec.fontSizeCaption,
                ),
              ],
              const SizedBox(height: EchoUiSpec.spaceLg),
              EchoLiquidButton(
                onPressed: onStart,
                icon: Icons.qr_code_2_outlined,
                label: '生成验证码',
                accent: true,
                expand: true,
                style: GlassButtonStyle.filled,
              ),
              const SizedBox(height: EchoUiSpec.spaceMd),
              EchoLiquidButton(
                onPressed: onToggleCapture,
                icon: captureActive
                    ? Icons.cast_connected_outlined
                    : Icons.cast_outlined,
                label: captureActive ? '结束屏幕采集' : '授权并开始屏幕采集',
                expand: true,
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
【更新公告】BETA-0.1.0.0-34.0.1版本现已发布，感谢大家的耐心等待，同时欢迎大家安装体验新版本内容。

更新日志：
• 新增 白色剪影通知小图标
• 优化 应用通知优先级策略
• 优化 旋转连续性，提升使用体验
• 优化 外设适配，支持更多设备使用
• 优化 分屏功能适配，支持拖拽切换分屏
• 优化 平板端适配，改善字体显示及触控密度
• 优化 挖孔屏适配，支持横屏场景避让挖孔区域''';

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
  bool _contentScrollable = true;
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _evaluateScrollable());
  }

  @override
  void dispose() {
    _readTimer?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _evaluateScrollable() {
    if (!_scrollController.hasClients) return;
    final scrollable = _scrollController.position.maxScrollExtent > 0;
    if (!scrollable) {
      _reachedBottom = true;
      _readTimer?.cancel();
    }
    if (scrollable != _contentScrollable && mounted) {
      setState(() => _contentScrollable = scrollable);
    }
  }

  void _onScroll() {
    _evaluateScrollable();
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 24) {
      if (!_reachedBottom) setState(() => _reachedBottom = true);
    }
  }

  bool get _canConfirm {
    if (!widget.enforceReading || !_contentScrollable) return true;
    return _reachedBottom && _remainingSeconds == 0;
  }

  Future<void> _confirm() async {
    if (!_canConfirm) return;
    if (widget.enforceReading) await AnnouncementStore.markShown();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final size = MediaQuery.sizeOf(context);
    final canSkip = !widget.enforceReading || !_contentScrollable;
    final buttonLabel = canSkip
        ? '我知道了'
        : _remainingSeconds > 0
            ? '请阅读 $_remainingSeconds 秒'
            : _reachedBottom
                ? '我知道了'
                : '请继续阅读至底部';
    if (!EchoGlassUiScope.of(context)) {
      return PopScope(
        canPop: !widget.enforceReading || !_contentScrollable,
        child: Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: EchoUiSpec.spaceXl,
            vertical: EchoUiSpec.spaceXl,
          ),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(EchoUiSpec.cardCornerRadius)),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 420,
              maxHeight: size.height * 0.72,
            ),
            child: Padding(
              padding: const EdgeInsets.all(EchoUiSpec.spaceLg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    children: [
                      EchoIcon(
                        icon: Icons.campaign_outlined,
                        size: EchoUiSpec.iconSizeCard,
                        selected: true,
                      ),
                      SizedBox(width: EchoUiSpec.spaceMd),
                      Expanded(
                        child: EchoText(
                          '更新公告',
                          fontSize: EchoUiSpec.fontSizeTitle,
                          fontWeight: EchoUiSpec.fontWeightTitle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: EchoUiSpec.spaceMd),
                  Flexible(
                    child: Scrollbar(
                      controller: _scrollController,
                      thumbVisibility: true,
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        child: EchoText(
                          UpdateAnnouncementDialog.announcementBody,
                          color: colors.onSurfaceVariantSummary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: EchoUiSpec.spaceLg),
                  SizedBox(
                    width: double.infinity,
                    child: EchoButton(
                      hapticFeedback: false,
                      onPressed: _canConfirm ? _confirm : null,
                      colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          EchoText(buttonLabel),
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
    return PopScope(
      canPop: !widget.enforceReading || !_contentScrollable,
      child: GlassDialog(
        title: '更新公告',
        maxWidth: 420,
        actionShape: const LiquidRoundedRectangle(borderRadius: 24),
        actionTextStyle: const TextStyle(
          fontFamily: 'MiSans',
          fontSize: 15,
          fontWeight: FontWeight.w500,
        ),
        content: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: size.height * 0.45),
          child: Scrollbar(
            controller: _scrollController,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _scrollController,
              child: EchoText(
                UpdateAnnouncementDialog.announcementBody,
                color: colors.onSurfaceVariantSummary,
              ),
            ),
          ),
        ),
        actions: [
          GlassDialogAction(
            label: buttonLabel,
            onPressed: _canConfirm ? _confirm : null,
            tintColor: colors.primary.withValues(alpha: 0.35),
            foregroundColor: colors.onSurface,
          ),
        ],
      ),
    );
  }
}

Future<void> showUpdateAnnouncement(
  BuildContext context, {
  bool enforceReading = true,
}) {
  if (!EchoGlassUiScope.of(context)) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => UpdateAnnouncementDialog(enforceReading: enforceReading),
    );
  }
  return showEchoGlassDialog<void>(
    context: context,
    barrierLabel: '更新公告',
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
  final GlobalKey _loginButtonKey = GlobalKey();
  EchoAccountProfile? _profile;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_checkForUpdate());
  }

  Future<void> _checkForUpdate() async {
    final release = await UpdateChecker.check();
    if (!mounted || release == null) return;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const EchoText('发现新版本'),
        content: EchoText(
          '新版本 ${release.versionName}\n${release.notes}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: const EchoText('知道了'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Rect? _sourceRect(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _openLogin() async {
    final glass = EchoGlassUiScope.of(context);
    final Route<EchoAccountProfile> route = glass
        ? EchoExpandPageRoute<EchoAccountProfile>(
            fromRect: _sourceRect(_loginButtonKey),
            builder: (context) => const AccountLoginPage(),
          )
        : MaterialPageRoute<EchoAccountProfile>(
            builder: (context) => const AccountLoginPage(),
          );
    final result = await Navigator.of(context).push<EchoAccountProfile>(route);
    if (result == null || !mounted) return;
    setState(() => _loading = true);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    setState(() {
      _profile = result;
      _loading = false;
    });
  }

  Future<void> _openProfileDetail() async {
    final current = _profile;
    if (current == null) return;
    final result = await Navigator.of(context).push<EchoAccountProfile>(
      MaterialPageRoute<EchoAccountProfile>(
        builder: (context) => ProfileDetailPage(profile: current),
      ),
    );
    if (result != null && mounted) {
      setState(() => _profile = result);
    }
  }

  void _openFriends() {
    final glass = EchoGlassUiScope.of(context);
    Navigator.of(context).push<void>(
      glass
          ? CupertinoPageRoute<void>(
              builder: (context) => const FriendsPage(),
            )
          : MaterialPageRoute<void>(
              builder: (context) => const FriendsPage(),
            ),
    );
  }

  void _openDisplaySettings() {
    Navigator.of(context).push<void>(
      CupertinoPageRoute<void>(
        builder: (context) => const DisplaySettingsPage(),
      ),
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
              const SizedBox(height: EchoUiSpec.spaceLg),
              EchoCard(
                onPressed: _profile == null ? _openLogin : _openProfileDetail,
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
                                const SizedBox(height: EchoUiSpec.spaceXs),
                                EchoText(
                                  profile.userId,
                                  color: colors.onSurfaceVariantSummary,
                                  fontSize: EchoUiSpec.fontSizeCaption,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(
                            width: 24,
                            child: EchoIcon(
                              icon: Icons.chevron_right_outlined,
                              size: EchoUiSpec.iconSizeButton,
                            ),
                          ),
                        ],
                      ),
                    ] else ...[
                      const EchoCardHeader(
                        icon: Icons.person_outline,
                        title: '账号登录',
                        subtitle: '点击登录后展示账号名与唯一用户 ID。',
                      ),
                      const SizedBox(height: EchoUiSpec.spaceLg),
                      if (EchoGlassUiScope.of(context))
                        EchoLiquidButton(
                          key: _loginButtonKey,
                          onPressed: _openLogin,
                          icon: Icons.login_outlined,
                          label: '登录账号',
                          expand: true,
                          style: GlassButtonStyle.filled,
                        )
                      else
                        SizedBox(
                          width: double.infinity,
                          child: EchoButton(
                            onPressed: _openLogin,
                            colors: MiuixButtonDefaults.buttonColorsPrimary(
                                context),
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
                    EchoMemberPanel(
                        tier: _profile?.tier ?? MembershipTier.none),
                  ],
                ),
              ),
              EchoCard(
                onPressed: _openFriends,
                child: const EchoCardHeader(
                  icon: Icons.group_outlined,
                  title: '好友',
                  trailing: EchoIcon(
                    icon: Icons.chevron_right_outlined,
                    size: EchoUiSpec.iconSizeSmall,
                  ),
                ),
              ),
              const SizedBox(height: EchoUiSpec.cardGap),
              if (EchoGlassUiScope.of(context)) ...[
                EchoCard(
                  onPressed: _openDisplaySettings,
                  child: const EchoCardHeader(
                    icon: Icons.tune_outlined,
                    title: '显示设置',
                    subtitle: '调节液态玻璃的透明度与着色',
                    trailing: EchoIcon(
                      icon: Icons.chevron_right_outlined,
                      size: EchoUiSpec.iconSizeSmall,
                    ),
                  ),
                ),
                const SizedBox(height: EchoUiSpec.cardGap),
              ],
              EchoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const EchoCardHeader(
                      icon: Icons.bug_report_outlined,
                      title: '问题反馈',
                      subtitle: '遇到卡顿、闪退或异常时，可在这里打开原生反馈弹窗；运行日志会随反馈内容一并带出。',
                    ),
                    const SizedBox(height: EchoUiSpec.spaceLg),
                    EchoLiquidButton(
                      onPressed: () =>
                          BugReportController.instance.showFeedback(
                        message: '手动反馈：请描述遇到的现象、操作步骤和设备信息。',
                      ),
                      icon: Icons.bug_report_outlined,
                      label: '反馈问题',
                      accent: true,
                      expand: true,
                      style: GlassButtonStyle.filled,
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
                      icon: Icons.campaign_outlined,
                      title: '更新公告',
                      subtitle: '查看本次版本的更新说明。',
                    ),
                    const SizedBox(height: EchoUiSpec.spaceLg),
                    EchoLiquidButton(
                      onPressed: () => showUpdateAnnouncement(context,
                          enforceReading: false),
                      icon: Icons.campaign_outlined,
                      label: '查看公告',
                      accent: true,
                      expand: true,
                      style: GlassButtonStyle.filled,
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
