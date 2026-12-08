import 'package:flutter/material.dart';

/// 其他系统对应的新分支 Flutter UI 占位实现。
///
/// 新分支界面尚未上传接入前，非 MIUI / HyperOS 机型以及机型代号 Zircon 只显示本占位页。
/// 后续新分支 Flutter 界面就绪后，在 `RemoteControlApp` 的 home 入口替换本组件即可，
/// 不需要合并实验分支到当前源码基线。
class OtherSystemUiPlaceholder extends StatelessWidget {
  const OtherSystemUiPlaceholder({super.key, required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.devices_outlined,
                  size: 56,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 20),
                Text(
                  '其他系统界面占位',
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  '新分支 Flutter UI 尚未接入；当前页面仅作为预留入口，后续替换为对应分支设计。',
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Text(
                  reason,
                  style: theme.textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
