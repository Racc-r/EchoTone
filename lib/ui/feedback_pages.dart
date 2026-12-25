import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../core/bug_report.dart';
import '../core/feedback_service.dart';
import '../core/native_fallback.dart';
import 'echo_layout.dart';
import 'echo_ui.dart';

/// 问题反馈二级页：六个反馈入口按 6-4-5-3-2-1 排列。
class FeedbackHubPage extends StatelessWidget {
  const FeedbackHubPage({super.key});

  static const List<FeedbackCategory> categories = <FeedbackCategory>[
    FeedbackCategory.popup,
    FeedbackCategory.lag,
    FeedbackCategory.crash,
    FeedbackCategory.ui,
    FeedbackCategory.lan,
    FeedbackCategory.network,
  ];

  @override
  Widget build(BuildContext context) {
    return MiuixScaffold(
      topBar: MiuixSmallTopAppBar(
        title: '问题反馈',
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
        child: ListView.separated(
          physics: const EchoFitContentScrollPhysics(),
          padding: const EdgeInsets.only(top: EchoUiSpec.spaceMd),
          itemCount: categories.length,
          separatorBuilder: (context, index) =>
              const SizedBox(height: EchoUiSpec.cardGap),
          itemBuilder: (context, index) {
            final category = categories[index];
            return EchoCard(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    settings: RouteSettings(
                      name: 'FeedbackFormPage',
                      arguments: category.id,
                    ),
                    builder: (_) => FeedbackFormPage(category: category),
                  ),
                );
              },
              child: EchoCardHeader(
                icon: category.icon,
                title: category.entryTitle,
                subtitle: category.entrySubtitle,
                trailing: const EchoIcon(
                  icon: Icons.chevron_right_outlined,
                  size: EchoUiSpec.iconSizeCard,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 单个分类的反馈表单页。
class FeedbackFormPage extends StatefulWidget {
  const FeedbackFormPage({super.key, required this.category});

  final FeedbackCategory category;

  @override
  State<FeedbackFormPage> createState() => _FeedbackFormPageState();
}

class _FeedbackFormPageState extends State<FeedbackFormPage> {
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _timeController = TextEditingController();
  final TextEditingController _logController = TextEditingController();
  bool _submitting = false;
  bool _generatingLogs = false;

  @override
  void dispose() {
    _descriptionController.dispose();
    _timeController.dispose();
    _logController.dispose();
    super.dispose();
  }

  Future<void> _generateLogs() async {
    if (_generatingLogs) return;
    setState(() => _generatingLogs = true);
    try {
      final lines = BugReportController.instance
          .logsForCategory(widget.category.id);
      final text = lines.join('\n').trim();
      if (text.isEmpty) {
        await NativeFallback.showMessage('未抓取到对应分类的日志，可手动粘贴日志内容');
        return;
      }
      _logController.text = text;
      _logController.selection = TextSelection.fromPosition(
        TextPosition(offset: _logController.text.length),
      );
    } finally {
      if (mounted) setState(() => _generatingLogs = false);
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final description = _descriptionController.text.trim();
    final problemTime = _timeController.text.trim();
    final logContent = _logController.text.trim();

    if (description.isEmpty) {
      await NativeFallback.showMessage('请填写问题描述');
      return;
    }
    if (description.length > 5000) {
      await NativeFallback.showMessage('问题描述最多 5000 字，请精简后再提交');
      return;
    }
    if (widget.category != FeedbackCategory.popup && problemTime.isEmpty) {
      await NativeFallback.showMessage('请填写问题时间');
      return;
    }
    if (problemTime.length > 64) {
      await NativeFallback.showMessage('问题时间最多 64 个字符');
      return;
    }
    if (widget.category.hasLogSection && logContent.isEmpty) {
      await NativeFallback.showMessage('请生成或填写日志内容');
      return;
    }
    if (logContent.length > 200000) {
      await NativeFallback.showMessage(
        '日志内容超过 200000 字符，请精简后再提交',
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      await FeedbackService.submit(
        FeedbackReport(
          category: widget.category,
          description: description,
          problemTime: problemTime,
          logContent: logContent,
        ),
      );
      if (!mounted) return;
      await showEchoAlertDialog(
        context,
        title: '提交成功',
        message: '反馈已提交，感谢你的支持。',
        actionText: '好的',
        icon: Icons.check_circle_outline,
      );
      if (mounted) Navigator.of(context).maybePop();
    } catch (error) {
      if (mounted) {
        await NativeFallback.showMessage(error.toString());
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _section({
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EchoText(
          title,
          fontSize: EchoUiSpec.fontSizeBody,
          fontWeight: EchoUiSpec.fontWeightTitle,
        ),
        const SizedBox(height: EchoUiSpec.spaceXs),
        EchoText(
          subtitle,
          color: MiuixTheme.of(context).colors.onSurfaceVariantSummary,
          fontSize: EchoUiSpec.fontSizeFootnote,
        ),
        const SizedBox(height: EchoUiSpec.spaceSm),
        child,
      ],
    );
  }

  Widget _buildDescriptionField() {
    final isPopup = widget.category == FeedbackCategory.popup;
    return _section(
      title: '问题描述',
      subtitle: isPopup
          ? '请描述您遇到的问题'
          : '请填写您在使用中遇到的详细问题（需包含出现问题的场景及问题现象）。',
      child: MiuixTextField(
        controller: _descriptionController,
        minLines: 4,
        maxLines: 6,
        textInputAction: TextInputAction.newline,
      ),
    );
  }

  Widget _buildTimeField() {
    return _section(
      title: '问题时间',
      subtitle: '请填写您遇到问题的时间。',
      child: MiuixTextField(
        controller: _timeController,
        singleLine: true,
        keyboardType: TextInputType.text,
      ),
    );
  }

  Widget _buildLogField() {
    if (widget.category == FeedbackCategory.popup) {
      return _section(
        title: '提交日志',
        subtitle: '请填写您刚刚通过弹窗生成在剪贴板内的日志。',
        child: MiuixTextField(
          controller: _logController,
          singleLine: true,
        ),
      );
    }

    return _section(
      title: '抓取并提交日志',
      subtitle: '请点击抓取问题日志并填写在输入框内',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: MiuixTextField(
              controller: _logController,
              singleLine: true,
            ),
          ),
          const SizedBox(width: EchoUiSpec.spaceSm),
          EchoButton(
            onPressed: _generatingLogs ? null : _generateLogs,
            child: _generatingLogs
                ? const SizedBox(
                    width: EchoUiSpec.iconSizeButton,
                    height: EchoUiSpec.iconSizeButton,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const EchoText('生成日志'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPopup = widget.category == FeedbackCategory.popup;
    return MiuixScaffold(
      topBar: MiuixSmallTopAppBar(
        title: widget.category.entryTitle,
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
        child: SingleChildScrollView(
          physics: const EchoFitContentScrollPhysics(),
          padding: const EdgeInsets.only(top: EchoUiSpec.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EchoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildDescriptionField(),
                    if (!isPopup) ...[
                      const SizedBox(height: EchoUiSpec.spaceLg),
                      _buildTimeField(),
                    ],
                    if (widget.category.hasLogSection) ...[
                      const SizedBox(height: EchoUiSpec.spaceLg),
                      _buildLogField(),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: EchoUiSpec.spaceLg),
              SizedBox(
                width: double.infinity,
                child: EchoButton(
                  primary: true,
                  onPressed: _submitting ? null : _submit,
                  child: _submitting
                      ? const SizedBox(
                          width: EchoUiSpec.iconSizeButton,
                          height: EchoUiSpec.iconSizeButton,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const EchoText('提交反馈'),
                ),
              ),
              const SizedBox(height: EchoUiSpec.spaceXl),
            ],
          ),
        ),
      ),
    );
  }
}
