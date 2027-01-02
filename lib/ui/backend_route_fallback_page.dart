import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import 'echo_layout.dart';
import 'echo_ui.dart';

/// 后端通知配置了前端尚未支持的页面路径时的兜底页面。
class BackendRouteFallbackPage extends StatelessWidget {
  const BackendRouteFallbackPage({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final constraints = BoxConstraints.tight(MediaQuery.sizeOf(context));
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
        child: ListView(
          physics: const EchoFitContentScrollPhysics(),
          padding: EdgeInsets.zero,
          children: [
            EchoCard(
              child: EchoEmptyState(
                icon: Icons.link_off_outlined,
                title: '该页面暂不可用',
                subtitle: '通知配置的页面路径为：$path',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
