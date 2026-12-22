import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../core/adaptive_layout.dart';
import '../core/connection_history_store.dart';
import 'echo_layout.dart';
import 'echo_ui.dart';

/// 分享连接记录二级页：展示局域网设备/好友的连接方向、地址与时间。
class ShareHistoryPage extends StatefulWidget {
  const ShareHistoryPage({super.key});

  @override
  State<ShareHistoryPage> createState() => _ShareHistoryPageState();
}

class _ShareHistoryPageState extends State<ShareHistoryPage> {
  late Future<List<ConnectionHistoryRecord>> _recordsFuture;

  @override
  void initState() {
    super.initState();
    _recordsFuture = ConnectionHistoryStore.instance.load();
  }

  Future<void> _refresh() async {
    setState(() {
      _recordsFuture = ConnectionHistoryStore.instance.load();
    });
    await _recordsFuture;
  }

  String _formatTime(DateTime time) {
    final local = time.toLocal();
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${twoDigits(local.month)}-${twoDigits(local.day)} '
        '${twoDigits(local.hour)}:${twoDigits(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return MiuixScaffold(
      topBar: MiuixSmallTopAppBar(
        title: '分享记录',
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
        avoidKeyboard: true,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: FutureBuilder<List<ConnectionHistoryRecord>>(
            future: _recordsFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return const _HistoryMessage(
                  icon: Icons.error_outline,
                  title: '暂时无法读取分享记录',
                  subtitle: '请稍后下拉刷新或重新进入本页。',
                );
              }
              final records = snapshot.data ?? const <ConnectionHistoryRecord>[];
              if (records.isEmpty) {
                return ListView(
                  physics: const EchoFitContentScrollPhysics(),
                  padding: AdaptiveLayout.floatingNavScrollPadding(
                    context,
                    BoxConstraints.tight(MediaQuery.sizeOf(context)),
                  ),
                  children: const [
                    EchoCard(
                      child: EchoEmptyState(
                        icon: Icons.history_outlined,
                        title: '暂无分享连接记录',
                        subtitle: '与局域网设备或好友建立分享连接后，记录会显示在这里。',
                      ),
                    ),
                  ],
                );
              }

              return ListView.separated(
                physics: const EchoFitContentScrollPhysics(),
                padding: AdaptiveLayout.floatingNavScrollPadding(
                  context,
                  BoxConstraints.tight(MediaQuery.sizeOf(context)),
                ),
                itemCount: records.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: EchoUiSpec.cardGap),
                itemBuilder: (context, index) {
                  final record = records[index];
                  final endpoint = record.endpointLabel;
                  return EchoCard(
                    child: EchoCardHeader(
                      icon: record.source == ConnectionHistorySource.friend
                          ? Icons.person_outline
                          : Icons.wifi_outlined,
                      title: record.peerName,
                      subtitle: endpoint.isEmpty
                          ? '${record.sourceLabel} · ${record.directionLabel}'
                          : '${record.sourceLabel} · ${record.directionLabel} · $endpoint',
                      trailing: EchoText(
                        _formatTime(record.connectedAt),
                        color: MiuixTheme.of(context)
                            .colors
                            .onSurfaceVariantSummary,
                        fontSize: EchoUiSpec.fontSizeCaption,
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _HistoryMessage extends StatelessWidget {
  const _HistoryMessage({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const EchoFitContentScrollPhysics(),
      padding: AdaptiveLayout.floatingNavScrollPadding(
        context,
        BoxConstraints.tight(MediaQuery.sizeOf(context)),
      ),
      children: [
        EchoCard(
          child: EchoEmptyState(
            icon: icon,
            title: title,
            subtitle: subtitle,
          ),
        ),
      ],
    );
  }
}
