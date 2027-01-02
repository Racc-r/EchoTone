import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../core/adaptive_layout.dart';
import '../core/backend_content.dart';
import 'echo_layout.dart';
import 'echo_ui.dart';
import 'update_announcement_dialog.dart';

/// 官方公告二级页：一条公告占用一个卡片。
class OfficialAnnouncementsPage extends StatefulWidget {
  const OfficialAnnouncementsPage({super.key});

  @override
  State<OfficialAnnouncementsPage> createState() =>
      _OfficialAnnouncementsPageState();
}

class _OfficialAnnouncementsPageState extends State<OfficialAnnouncementsPage> {
  List<OfficialAnnouncement> _items = const [];
  bool _loading = true;
  bool _usingFallback = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final items = await BackendServices.fetchOfficialAnnouncements();
      if (!mounted) return;
      setState(() {
        _items = items;
        _usingFallback = false;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _items = [
          OfficialAnnouncement(
            id: 'local-fallback',
            title: 'EchoTone 官方公告',
            body: UpdateAnnouncementDialog.announcementBody,
            publishedAt: null,
          ),
        ];
        _usingFallback = true;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final constraints = BoxConstraints.tight(MediaQuery.sizeOf(context));
    return MiuixScaffold(
      topBar: EchoSmallTopAppBar(
        title: '官方公告',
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
          onRefresh: _load,
          child: _buildBody(context, constraints),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, BoxConstraints constraints) {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_items.isEmpty) {
      return ListView(
        physics: const EchoFitContentScrollPhysics(),
        padding: AdaptiveLayout.floatingNavScrollPadding(context, constraints),
        children: const [
          EchoCard(
            child: EchoEmptyState(
              icon: Icons.campaign_outlined,
              title: '暂无官方公告',
              subtitle: '官方发布公告后会显示在这里。',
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
        final date = _formatDate(item.publishedAt);
        return EchoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EchoCardHeader(
                icon: Icons.campaign_outlined,
                title: item.title,
                subtitle: _usingFallback
                    ? '本地兜底公告 · 后端接入后自动替换'
                    : (date.isEmpty ? '官方公告' : '发布于 $date'),
              ),
              const SizedBox(height: EchoUiSpec.spaceMd),
              EchoText(
                item.body.trim().isEmpty ? '（公告内容为空）' : item.body.trim(),
                fontSize: EchoUiSpec.fontSizeBody,
                height: EchoUiSpec.lineHeightBody,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 近期更新二级页：展示后端配置的最近三条更新说明。
class RecentUpdatesPage extends StatefulWidget {
  const RecentUpdatesPage({super.key});

  @override
  State<RecentUpdatesPage> createState() => _RecentUpdatesPageState();
}

class _RecentUpdatesPageState extends State<RecentUpdatesPage> {
  List<AppUpdateNote> _items = const [];
  bool _loading = true;
  bool _usingFallback = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final items = await BackendServices.fetchUpdateNotes(limit: 3);
      if (!mounted) return;
      setState(() {
        _items = items;
        _usingFallback = false;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _items = [
          AppUpdateNote(
            id: 'local-fallback',
            versionName: '',
            title: 'EchoTone 近期更新',
            body: UpdateAnnouncementDialog.announcementBody,
            publishedAt: null,
          ),
        ];
        _usingFallback = true;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final constraints = BoxConstraints.tight(MediaQuery.sizeOf(context));
    return MiuixScaffold(
      topBar: EchoSmallTopAppBar(
        title: '近期更新',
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
          onRefresh: _load,
          child: _buildBody(context, constraints),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, BoxConstraints constraints) {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_items.isEmpty) {
      return ListView(
        physics: const EchoFitContentScrollPhysics(),
        padding: AdaptiveLayout.floatingNavScrollPadding(context, constraints),
        children: const [
          EchoCard(
            child: EchoEmptyState(
              icon: Icons.history_outlined,
              title: '暂无近期更新',
              subtitle: '版本更新说明上线后会显示在这里。',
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
        final date = _formatDate(item.publishedAt);
        final title = item.versionName.trim().isEmpty
            ? item.title
            : item.versionName.trim();
        return EchoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EchoCardHeader(
                icon: Icons.system_update_alt_outlined,
                title: title,
                subtitle: _usingFallback
                    ? '本地兜底更新说明 · 后端接入后自动替换'
                    : (date.isEmpty ? '更新说明' : date),
              ),
              const SizedBox(height: EchoUiSpec.spaceMd),
              EchoText(
                item.body.trim().isEmpty ? '（更新说明为空）' : item.body.trim(),
                fontSize: EchoUiSpec.fontSizeBody,
                height: EchoUiSpec.lineHeightBody,
              ),
            ],
          ),
        );
      },
    );
  }
}

String _formatDate(DateTime? value) {
  if (value == null) return '';
  final local = value.toLocal();
  return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';
}
