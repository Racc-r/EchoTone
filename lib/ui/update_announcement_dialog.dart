import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../core/announcement_store.dart';
import '../core/platform_compatibility.dart';
import 'echo_ui.dart';

class UpdateAnnouncementDialog extends StatefulWidget {
  static const String _debugAnnouncementBody = '''
【更新公告】EchoTone BETA-0.1.0.4-261225.0.1版本现已发布，感谢大家的等待，欢迎大家通过下方安装包，安装体验新版本内容，也可在稍后通过软件内版本检测，直接升级至最新版本后，体验新版本内容。

更新日志：
•新增 设置内显示软件当前版本
•新增 多分类反馈机制，提升问题反馈接收效率
•优化 问题反馈弹窗显示效果及反馈提交逻辑
•优化 问题反馈支持记录软件自身的更多异常问题
•优化 版本检测到更新时，支持直接跳转并安装升级
•修复 主控端局域网连接异常的问题
•修复 主控端与被控端异常无法成功连接的问题
•修复 投屏画面点击全屏后画面无法展开至最大比例的问题''';

  static const String _releaseAnnouncementBody = '''
【更新公告】EchoTone BETA-0.2.0.1-270102.0.1版本，现已正式发布。欢迎您升级至最新版本，体验新版本的全新内容。

更新日志：
•修复 部分场景下主控端操控异常的问题
•修复 设备控制断开连接后，异常无法再次尝试连接的问题
•修复 平板端的横屏场景下，侧边导航栏与顶部标题位置异常重叠的问题

BETA版本当前仍存在一定的不稳定性。如您遇到任何问题，欢迎前往软件内的「我的-设置-问题反馈」中，按对应问题选项提交反馈，感谢您的理解和支持。同时，也欢迎您提出更多的建议，共创EchoTone软件体验。''';

  static String get announcementBody =>
      kReleaseMode ? _releaseAnnouncementBody : _debugAnnouncementBody;

  static String get announcementContentKey =>
      sha256.convert(utf8.encode(announcementBody)).toString();

  const UpdateAnnouncementDialog({super.key, this.enforceReading = true});

  final bool enforceReading;

  @override
  State<UpdateAnnouncementDialog> createState() =>
      _UpdateAnnouncementDialogState();
}

class _UpdateAnnouncementDialogState extends State<UpdateAnnouncementDialog> {
  final ScrollController _scrollController = ScrollController();
  bool _contentScrollable = true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_evaluateScrollable);
    WidgetsBinding.instance.addPostFrameCallback((_) => _evaluateScrollable());
  }

  @override
  void dispose() {
    _scrollController.removeListener(_evaluateScrollable);
    _scrollController.dispose();
    super.dispose();
  }

  void _evaluateScrollable() {
    if (!_scrollController.hasClients || !mounted) return;
    final scrollable = _scrollController.position.maxScrollExtent > 0;
    if (scrollable != _contentScrollable) {
      setState(() => _contentScrollable = scrollable);
    }
  }

  Future<void> _confirm() async {
    if (widget.enforceReading) {
      await AnnouncementStore.markShown(
        UpdateAnnouncementDialog.announcementContentKey,
      );
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    return PopScope(
      canPop: !widget.enforceReading || !_contentScrollable,
      child: EchoDialogScaffold(
        icon: Icons.campaign_outlined,
        title: '更新公告',
        content: Scrollbar(
          controller: _scrollController,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _scrollController,
            child: EchoText(
              UpdateAnnouncementDialog.announcementBody,
              color: colors.onSurfaceVariantSummary,
              fontSize: EchoDialogSpec.messageFontSize,
              height: 1.45,
            ),
          ),
        ),
        actions: _AnnouncementConfirmButton(
          scrollController: _scrollController,
          enforceReading: widget.enforceReading,
          onConfirm: _confirm,
        ),
      ),
    );
  }
}

/// 公告倒计时与滚动到底状态只驱动按钮自身，避免每秒重建整个弹窗，
/// 进而在进场动画期间引起文字测量、按钮状态切换或界面闪烁。
class _AnnouncementConfirmButton extends StatefulWidget {
  const _AnnouncementConfirmButton({
    required this.scrollController,
    required this.enforceReading,
    required this.onConfirm,
  });

  final ScrollController scrollController;
  final bool enforceReading;
  final VoidCallback onConfirm;

  @override
  State<_AnnouncementConfirmButton> createState() =>
      _AnnouncementConfirmButtonState();
}

class _AnnouncementConfirmButtonState
    extends State<_AnnouncementConfirmButton> {
  static const Duration _readDuration = Duration(seconds: 5);

  Timer? _readTimer;
  bool _contentScrollable = true;
  bool _reachedBottom = false;
  int _remainingSeconds = _readDuration.inSeconds;

  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_evaluateLayout);
    if (widget.enforceReading) {
      _readTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        final remaining =
            (_remainingSeconds - 1).clamp(0, _readDuration.inSeconds);
        setState(() => _remainingSeconds = remaining);
        if (remaining == 0) _readTimer?.cancel();
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _evaluateLayout());
  }

  @override
  void dispose() {
    _readTimer?.cancel();
    widget.scrollController.removeListener(_evaluateLayout);
    super.dispose();
  }

  void _evaluateLayout() {
    if (!widget.scrollController.hasClients || !mounted) return;
    final position = widget.scrollController.position;
    final scrollable = position.maxScrollExtent > 0;
    final reachedBottom =
        !scrollable || position.pixels >= position.maxScrollExtent - 24;

    if (scrollable != _contentScrollable ||
        (reachedBottom && !_reachedBottom)) {
      setState(() {
        _contentScrollable = scrollable;
        if (reachedBottom) _reachedBottom = true;
      });
    }
    if (!scrollable) _readTimer?.cancel();
  }

  bool get _canConfirm {
    if (!widget.enforceReading || !_contentScrollable) return true;
    return _reachedBottom && _remainingSeconds == 0;
  }

  @override
  Widget build(BuildContext context) {
    final canSkip = !widget.enforceReading || !_contentScrollable;
    final buttonLabel = canSkip
        ? '我知道了'
        : _remainingSeconds > 0
            ? '请阅读 $_remainingSeconds 秒'
            : _reachedBottom
                ? '我知道了'
                : '请继续阅读至底部';

    return EchoDialogScaffold.fullWidthAction(
      context,
      label: buttonLabel,
      hapticFeedback: false,
      onPressed: _canConfirm ? widget.onConfirm : null,
    );
  }
}

Future<void> showUpdateAnnouncement(
  BuildContext context, {
  bool enforceReading = true,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    animationStyle: PlatformCompatibility.instance.legacyUi
        ? null
        : AnimationStyle.noAnimation,
    routeSettings: const RouteSettings(name: 'UpdateAnnouncementDialog'),
    builder: (_) => UpdateAnnouncementDialog(enforceReading: enforceReading),
  );
}
