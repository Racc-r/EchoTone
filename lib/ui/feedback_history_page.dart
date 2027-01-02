import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../account/account_controller.dart';
import '../core/adaptive_layout.dart';
import '../core/backend_content.dart';
import 'echo_layout.dart';
import 'echo_ui.dart';

/// 问题反馈记录页：展示每条反馈的处理进度、官方回复与未读状态。
class FeedbackHistoryPage extends StatefulWidget {
  const FeedbackHistoryPage({super.key});

  @override
  State<FeedbackHistoryPage> createState() => _FeedbackHistoryPageState();
}

class _FeedbackHistoryPageState extends State<FeedbackHistoryPage> {
  List<FeedbackReportEntry> _items = const [];
  bool _loading = true;
  bool _error = false;
  Set<String> _unreadIds = <String>{};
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
      final result = await BackendServices.fetchFeedbackReports();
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
      if (!_marked && unread.isNotEmpty) {
        _marked = true;
        await BackendContentCenter.instance.markFeedbackRead(unread);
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

  @override
  Widget build(BuildContext context) {
    final constraints = BoxConstraints.tight(MediaQuery.sizeOf(context));
    final account = AccountController.instance;
    final canLoad = account.isLoggedIn && !account.localSession;
    return MiuixScaffold(
      topBar: EchoSmallTopAppBar(
        title: '反馈记录',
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
              icon: Icons.login_outlined,
              title: '登录后查看反馈记录',
              subtitle: '登录 EchoTone 账号后，可查看提交过的反馈、处理进度与官方回复。',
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
                  title: '暂时无法读取反馈记录',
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
              icon: Icons.history_outlined,
              title: '暂无反馈记录',
              subtitle: '提交问题反馈后，处理进度和官方回复会显示在这里。',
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
        return _FeedbackHistoryCard(
          item: item,
          unread: _unreadIds.contains(item.id),
        );
      },
    );
  }
}

class _FeedbackHistoryCard extends StatelessWidget {
  const _FeedbackHistoryCard({required this.item, required this.unread});

  final FeedbackReportEntry item;
  final bool unread;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final time = item.createdAt?.toLocal();
    final timeLabel = time == null
        ? ''
        : '${time.year}-${_two(time.month)}-${_two(time.day)} '
            '${_two(time.hour)}:${_two(time.minute)}';
    return EchoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EchoCardHeader(
            icon: _categoryIcon(item.categoryName),
            title: item.categoryName,
            subtitle: timeLabel.isEmpty ? '问题反馈' : '提交于 $timeLabel',
            trailing: unread ? const MiuixBadge() : null,
          ),
          const SizedBox(height: EchoUiSpec.spaceMd),
          EchoText(
            item.description.isEmpty ? '（未填写问题描述）' : item.description,
            fontSize: EchoUiSpec.fontSizeBody,
            height: EchoUiSpec.lineHeightBody,
          ),
          const SizedBox(height: EchoUiSpec.spaceMd),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: EchoUiSpec.spaceSm,
            runSpacing: EchoUiSpec.spaceXs,
            children: [
              EchoText(
                '处理进度',
                color: colors.onSurfaceVariantSummary,
                fontSize: EchoUiSpec.fontSizeCaption,
              ),
              _StatusChip(label: item.displayStatus, status: item.status),
            ],
          ),
          if (item.progressNote.trim().isNotEmpty) ...[
            const SizedBox(height: EchoUiSpec.spaceSm),
            EchoText(
              item.progressNote.trim(),
              color: colors.onSurfaceVariantSummary,
              fontSize: EchoUiSpec.fontSizeCaption,
              height: EchoUiSpec.lineHeightBody,
            ),
          ],
          if (item.replies.isNotEmpty) ...[
            const SizedBox(height: EchoUiSpec.spaceLg),
            EchoText(
              '官方回复',
              fontSize: EchoUiSpec.fontSizeBody,
              fontWeight: EchoUiSpec.fontWeightTitle,
            ),
            const SizedBox(height: EchoUiSpec.spaceSm),
            for (final reply in item.replies) ...[
              _ReplyBlock(reply: reply),
              const SizedBox(height: EchoUiSpec.spaceSm),
            ],
          ],
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.status});

  final String label;
  final String status;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final normalized = status.trim().toLowerCase();
    final isResolved = normalized == 'resolved' || label == '已解决';
    final isIgnored =
        normalized == 'ignored' || normalized == 'closed' || label == '暂不处理';
    final isProcessing =
        normalized == 'processing' || label == '处理中';
    final color = isResolved
        ? colors.primary
        : isIgnored
            ? colors.onSurfaceVariantSummary
            : isProcessing
                ? colors.primary
                : colors.onSurfaceVariantSummary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(EchoUiSpec.chipCornerRadius),
      ),
      child: EchoText(
        label,
        color: color,
        fontSize: EchoUiSpec.fontSizeCaption,
        fontWeight: EchoUiSpec.fontWeightTitle,
      ),
    );
  }
}

class _ReplyBlock extends StatelessWidget {
  const _ReplyBlock({required this.reply});

  final FeedbackReplyItem reply;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final time = reply.createdAt?.toLocal();
    final timeLabel = time == null
        ? ''
        : '${time.year}-${_two(time.month)}-${_two(time.day)} '
            '${_two(time.hour)}:${_two(time.minute)}';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(EchoUiSpec.spaceMd),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(EchoUiSpec.controlCornerRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EchoText(
            reply.content.isEmpty ? '（无回复内容）' : reply.content,
            fontSize: EchoUiSpec.fontSizeBody,
            height: EchoUiSpec.lineHeightBody,
          ),
          const SizedBox(height: EchoUiSpec.spaceSm),
          EchoText(
            [
              reply.authorName,
              if (timeLabel.isNotEmpty) timeLabel,
            ].join(' · '),
            color: colors.onSurfaceVariantSummary,
            fontSize: EchoUiSpec.fontSizeFootnote,
          ),
        ],
      ),
    );
  }
}

IconData _categoryIcon(String categoryName) {
  if (categoryName.contains('卡顿')) return Icons.speed_outlined;
  if (categoryName.contains('闪退')) return Icons.bug_report_outlined;
  if (categoryName.contains('动画') || categoryName.contains('UI')) {
    return Icons.animation_outlined;
  }
  if (categoryName.contains('局域网')) return Icons.wifi_outlined;
  if (categoryName.contains('网络')) return Icons.cloud_off_outlined;
  if (categoryName.contains('弹窗')) return Icons.feedback_outlined;
  return Icons.forum_outlined;
}

String _two(int value) => value.toString().padLeft(2, '0');
