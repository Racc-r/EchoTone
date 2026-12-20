import 'package:flutter/material.dart';

import 'echo_ui.dart';

/// 远程分享占位面板。好友关系、连接验证、中继转发与会话记录属于后端服务；
/// 前端只提供“局域网 / 远程”分区入口与统一视觉骨架。
class RemoteSharePanel extends StatelessWidget {
  const RemoteSharePanel({super.key});

  @override
  Widget build(BuildContext context) {
    return EchoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EchoCardHeader(
            icon: Icons.cloud_outlined,
            title: '好友远程连接',
            subtitle: '远程连接仅允许已添加的好友；中继转发与连接验证由后端服务处理。',
          ),
          const SizedBox(height: EchoUiSpec.spaceLg),
          const EchoEmptyState(
            icon: Icons.group_outlined,
            title: '暂无远程设备',
            subtitle: '添加好友并通过后端验证后，可在这里发起远程分享。',
          ),
        ],
      ),
    );
  }
}
