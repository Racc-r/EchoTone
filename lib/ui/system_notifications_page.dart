import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../account/account_controller.dart';
import '../core/adaptive_layout.dart';
import '../core/backend_content.dart';
import 'echo_layout.dart';
import 'echo_ui.dart';

/// 系统通知（软件内通知）列表页。通知内容、未读状态和点击跳转路径均由后端配置。
class SystemNotificationsPage extends StatefulWidget {
  const SystemNotificationsPage({super.key});

  @override
  State<SystemNotificationsPage> createState() =>
      _SystemNotificationsPageState();
}

class _SystemNotificationsPageState extends State<SystemNotificationsPage> {
  List<SystemNotificationItem> _items = const [];
  Set<String> _unreadIds = <String>{};
  bool _loading = true;
  bool _error = false;
  bool _marked = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final result = await BackendServices.fetchNotifications();
      final unread = result.items
          .where((item) => item.unread)
          .map((item) => item.id)
          .toSet();
      if (!mounted) return;
      setState(() {
        _items = result.items;
        _unreadIds = unread;
        _loading = false;
      });
      if (!_marked && result.unreadCount > 0) {
        _marked = true;
        await BackendContentCenter.instance
            .markNotificationsRead(all: true);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = true;
      });
    }
  }

  Future<void> _refresh() async {
    _marked = false;
    await _load();
  }

  void _openRoute(String rawPath) {
    final value = rawPath.trim();
    if (value.isEmpty) return;
    final path = value.startsWith('/') ? value : '/$value';
    Navigator.of(context).pushNamed(path);
  }

  @override
  Widget build(BuildContext context) {
    final constraints = BoxConstraints.tight(MediaQuery.sizeOf(context));
    final account = AccountController.instance;
    final canLoad = account.isLoggedIn && !account.localSession;
    return MiuixScaffold(
      topBar: EchoSmallTopAppBar(
        title: '系统通知',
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
        avoidKeyboard: true,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: _buildBody(context, constraints, canLoad),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    BoxConstraints constraints,
    bool canLoad,
  ) {
    if (!canLoad) {
      return ListView(
        physics: const EchoFitContentScrollPhysics(),
        padding: AdaptiveLayout.floatingNavScrollPadding(context, constraints),
        children: const [
          EchoCard(
            child: EchoEmptyState(
              icon: Icons.notifications_none_outlined,
              title: '登录后查看系统通知',
              subtitle: '登录 EchoTone 账号后，可接收反馈回复、官方公告等系统通知。',
            ),
          ),
        ],
      );
    }
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error && _items.isEmpty) {
      return ListView(
        physics: const EchoFitContentScrollPhysics(),
        padding: AdaptiveLayout.floatingNavScrollPadding(context, constraints),
        children: [
          EchoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const EchoEmptyState(
                  icon: Icons.cloud_off_outlined,
                  title: '暂时无法读取系统通知',
                  subtitle: '请检查网络后下拉刷新，或稍后重新进入本页。',
                ),
                const SizedBox(height: EchoUiSpec.spaceMd),
                EchoButton(
                  onPressed: _load,
                  child: const EchoText('重新加载'),
                ),
              ],
            ),
          ),
        ],
      );
    }
    if (_items.isEmpty) {
      return ListView(
        physics: const EchoFitContentScrollPhysics(),
        padding: AdaptiveLayout.floatingNavScrollPadding(context, constraints),
        children: const [
          EchoCard(
            child: EchoEmptyState(
              icon: Icons.notifications_none_outlined,
              title: '暂无系统通知',
              subtitle: '官方公告、反馈处理进度和相关提醒会显示在这里。',
            ),
          ),
        ],
      );
    }
    return ListView.separated(
      physics: const EchoFitContentScrollPhysics(),
      padding: AdaptiveLayout.floatingNavScrollPadding(context, constraints),
      itemCount: _items.length,
      separatorBuilder: (context, index) =>
          const SizedBox(height: EchoUiSpec.cardGap),
      itemBuilder: (context, index) {
        final item = _items[index];
        final route = item.routePath.trim();
        return EchoCard(
          onPressed: route.isEmpty ? null : () => _openRoute(route),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: EchoText(
                      item.title,
                      fontSize: EchoUiSpec.fontSizeBody,
                      fontWeight: EchoUiSpec.fontWeightTitle,
                    ),
                  ),
                  if (_unreadIds.contains(item.id)) ...[
                    const SizedBox(width: 6),
                    const MiuixBadge(),
                  ],
                  if (route.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right,
                      size: EchoUiSpec.iconSizeButton,
                      color: MiuixTheme.of(context)
                          .colors
                          .onSurfaceVariantSummary,
                    ),
                  ],
                ],
              ),
              if (item.body.trim().isNotEmpty) ...[
                const SizedBox(height: EchoUiSpec.spaceSm),
                EchoText(
                  item.body.trim(),
                  fontSize: EchoUiSpec.fontSizeBody,
                  height: EchoUiSpec.lineHeightBody,
                ),
              ],
              if (item.createdAt != null) ...[
                const SizedBox(height: EchoUiSpec.spaceSm),
                EchoText(
                  _formatTime(item.createdAt!),
                  color: MiuixTheme.of(context).colors.onSurfaceVariantSummary,
                  fontSize: EchoUiSpec.fontSizeFootnote,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

String _formatTime(DateTime time) {
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}
