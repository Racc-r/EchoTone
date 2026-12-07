import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import 'echo_ui.dart';

/// 远程分享占位面板。好友关系、连接验证、中继转发与会话记录属于后端服务；
/// 前端只提供“局域网 / 远程”分区入口与统一视觉骨架。
class RemoteSharePanel extends StatelessWidget {
  const RemoteSharePanel({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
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
          const SizedBox(height: EchoUiSpec.spaceMd),
          EchoText(
            '远程分享仅允许聊天；文件上传需年度会员，月度会员不可上传文件。局域网传输不区分会员。',
            color: colors.onSurfaceVariantSummary,
            fontSize: EchoUiSpec.fontSizeCaption,
            height: EchoUiSpec.lineHeightBody,
          ),
        ],
      ),
    );
  }
}
