import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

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
          EchoCardHeader(
            vector: MiuixIcons.os4.cloudFill,
            title: '好友远程连接',
            subtitle: '远程连接仅允许已添加的好友。',
          ),
          SizedBox(height: EchoUiSpec.spaceLg),
          EchoEmptyState(
            vector: MiuixIcons.os4.community,
            title: '暂无远程设备',
            subtitle: '可在此处与添加的好友连接，连接后支持与TA聊天。',
          ),
        ],
      ),
    );
  }
}
