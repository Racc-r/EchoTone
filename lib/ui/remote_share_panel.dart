import 'package:flutter/material.dart';

import 'echo_layout.dart';
import 'echo_ui.dart';

/// 好友分享卡片。由分享页原“远程”位置和旧好友二级页共用。
class FriendsSharePanel extends StatelessWidget {
  const FriendsSharePanel({super.key});

  @override
  Widget build(BuildContext context) {
    return const EchoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EchoCardHeader(
            icon: Icons.group_outlined,
            title: '好友',
          ),
          SizedBox(height: EchoUiSpec.spaceLg),
          EchoEmptyState(
            icon: Icons.group_outlined,
            title: '暂无好友',
            subtitle: '登录后可通过唯一用户 ID 添加好友。',
          ),
        ],
      ),
    );
  }
}

/// 原“远程”标签位置：好友在上，远程连接内容在其下方。
class FriendsRemoteTab extends StatelessWidget {
  const FriendsRemoteTab({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const EchoFitContentScrollPhysics(),
      padding: EdgeInsets.zero,
      children: const [
        FriendsSharePanel(),
        SizedBox(height: EchoUiSpec.cardGap),
        RemoteSharePanel(),
      ],
    );
  }
}

/// 远程分享占位面板。好友关系、连接验证、中继转发与会话记录属于后端服务；
/// 前端只提供“好友 / 远程”分区入口与统一视觉骨架。
class RemoteSharePanel extends StatelessWidget {
  const RemoteSharePanel({super.key});

  @override
  Widget build(BuildContext context) {
    return const EchoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EchoCardHeader(
            icon: Icons.cloud_outlined,
            title: '好友远程连接',
            subtitle: '远程连接仅允许已添加的好友。',
          ),
          SizedBox(height: EchoUiSpec.spaceLg),
          EchoEmptyState(
            icon: Icons.group_outlined,
            title: '暂无远程设备',
            subtitle: '可在此处与添加的好友连接，连接后支持与TA聊天。',
          ),
        ],
      ),
    );
  }
}
