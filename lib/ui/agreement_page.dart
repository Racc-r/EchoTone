import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../core/adaptive_layout.dart';
import '../core/backend_content.dart';
import 'echo_layout.dart';
import 'echo_ui.dart';

/// EchoTone 用户注册协议独立页面。
///
/// 协议正文由项目组提供，条款文字原样展示，不在页面内做改写。
/// [requireConsent] 为 true 时（注册流程进入），需滚动到底部后才能点击
/// 底部“我已完整阅读并同意”按钮；为 false 时仅作纯文档阅读展示。
class AgreementPage extends StatefulWidget {
  const AgreementPage({super.key, this.requireConsent = false});

  final bool requireConsent;

  static const List<_AgreementSection> _sections = [
    _AgreementSection(
      title: '一、协议范围',
      items: [
        '1.1 在注册账号前，您须完整阅读并点击“同意”按钮，即对协议表示同意或接受，才可按照相关引导完成注册。',
        '1.2 您一旦注册EchoTone账号，将视为同意或接受协议中的全部条款，但不会视为您对协议的修改表示同意或接受，因此，在协议更新后，您须在注册协议更新的弹窗内再次点击“同意”按钮，即对协议的修改再次表示同意或接受，才可继续使用EchoTone。',
        '1.3 如您拒绝同意或接受协议中的各项条款内容，您将无权注册、登录EchoTone账号及使用EchoTone。如您拒绝同意或接受协议的修改，您也将无权再次注册或继续登录EchoTone账号，亦无权继续使用EchoTone。',
        '1.4 您有权在“我的-个人资料-撤销同意注册协议”中，撤销您对协议中的各项条款内容的同意或接受。在您自行撤销同意或接受后，您将无权注册、登录EchoTone账号及使用EchoTone，直至您再次对协议表示同意或接受。',
        '1.5 本协议为西山区七可星网络工作室（下文简称“七可星网络”或“我们”）根据「中华人民共和国国家互联网信息办公室」发布的《移动互联网应用程序信息服务管理规定》中的相关条例，所订立的用户与EchoTone间的合法协议。',
      ],
    ),
    _AgreementSection(
      title: '二、关于「EchoTone」',
      items: [
        '2.1 用户服务提供',
        '2.11 EchoTone为七可星网络所属软件，即七可星网络为EchoTone的所有者或运营者。',
        '2.12 EchoTone提供的用户服务将根据实际情况随时进行更改，用户服务包括但不限于EchoTone的账号注册、设备控制及分享功能等。',
        '2.13 您可能可以通过Windows电脑、Android手机等终端以客户端等形式使用EchoTone，具体请以我们提供的服务为准。同时，我们会不断丰富您使用EchoTone的终端、形式等。当您使用我们提供的用户服务时，您应尽可能选择您与EchoTone相匹配的终端、系统等，否则，您可能无法正常使用部分用户服务。',
        '2.2 EchoTone是由七可星网络于2026年12月23日发行的涉及屏幕共享、远程聊天及文件分享的社交类软件。为保护其他用户隐私安全，部分功能在您注册前将不被允许使用，因此请您尽快完成注册，并希望您能够确认同意或接受协议内容。',
      ],
    ),
    _AgreementSection(
      title: '三、注册须知与免责声明',
      items: [
        '3.1 EchoTone账号所有权归七可星网络所有，您在注册后仅可获得账号使用权。您须向我们提供部分信息，否则我们可能将收回您的账号使用权。如您长期未进行登录（6个月及以上），我们可能将收回您的账号使用权，并清除您账号中的所有数据及使用痕迹。',
        '3.2 您不被允许出售、买卖或租借EchoTone账号，如您违规进行了以上三种行为，造成您的EchoTone账号出现隐私泄露等问题，七可星网络将不负任何法律责任，并可能将予以您封号、禁言等不同程度的处罚。',
        '3.3 您不被允许购买或被授权使用他人账号，如您违规进行了以上两种行为，造成您被诈骗等问题，我们不负任何法律责任，一切后果将由您本人承担。如您通过以上两种方式，造成他人隐私泄露等问题，后续造成的一切法律责任将由您本人承担。',
        '3.4 如EchoTone出现服务器相关异常的问题，请您及时向我们反馈，如您持续未反馈，造成您个人的隐私泄露等问题，一切后果均由您本人承担。',
        '3.5 为保护用户隐私，您不被允许获取EchoTone后端相关的任何代码，如您违规进行该行为，我们将依法追究您的法律责任。',
      ],
    ),
    _AgreementSection(
      title: '四、隐私保护',
      items: [
        '4.1 我们将坚决维护您作为用户的权益，坚决落实各项规定。如您表示同意或接受协议内容，即视为您也同意或接受了本条款中的协议内容。',
        '4.2 根据《中华人民共和国民法典》中第1023条的部分规定，在一定情况下，七可星网络有权查看您的IP地址以及您的部分信息。',
        '4.3 网络服务均由服务器运营商提供，在不透露您信息的前提下，七可星网络有权查询您的网络信息。',
        '4.4 如您严重违反协议内容，我们将有权查询您的IP地址或账号，并对其进行封禁处理。',
        '4.5 在不透露您信息的前提下，七可星网络有权与其他应用或厂商对数据库进行分析。',
      ],
    ),
    _AgreementSection(
      title: '五、声明',
      items: [
        '5.1 以上全部内容解释权归七可星网络所有。',
        '5.2 账号使用权回收后可能将不再归还，问题解释权归七可星网络所有。',
        '5.3 协议修改权归七可星网络所有。',
        '5.4 请勿以任何方式，诋毁、诬陷EchoTone，否则我们将对您追究法律责任，并按照法律程序处理。',
        '5.5 本协议将根据部分情况，不定期做出修改。协议修改后，我们将以开启应用时弹窗的方式通知您。',
        '5.6 因协议涉及您的权益，请务必仔细阅读本协议，否则因违反协议而出现的任何问题，我们将不负任何责任。',
      ],
    ),
  ];

  @override
  State<AgreementPage> createState() => _AgreementPageState();
}

class _AgreementPageState extends State<AgreementPage> {
  final ScrollController _controller = ScrollController();
  bool _reachedBottom = false;
  AgreementDocument? _remoteDocument;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkBottom());
    _loadRemoteAgreement();
  }

  Future<void> _loadRemoteAgreement() async {
    try {
      final document = await BackendServices.fetchAgreement();
      if (document != null && mounted) {
        setState(() => _remoteDocument = document);
      }
    } catch (_) {
      // 后端未接入或网络不可用时保留项目内置协议正文。
    }
  }

  String _formatDate(DateTime? value) {
    if (value == null) return '2026年12月23日';
    final local = value.toLocal();
    return '${local.year}年${local.month}月${local.day}日';
  }

  void _onScroll() => _checkBottom();

  void _checkBottom() {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    if (position.pixels >= position.maxScrollExtent - 24 && !_reachedBottom) {
      setState(() => _reachedBottom = true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _document(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final remote = _remoteDocument;
    final remoteHasSections = remote?.sections.isNotEmpty ?? false;
    final remoteContent = remote?.content.trim() ?? '';
    final sections = remoteHasSections
        ? remote!.sections
        : AgreementPage._sections
            .map((section) => AgreementSection(
                  title: section.title,
                  items: section.items,
                ))
            .toList();
    final usedRemoteContent = remoteHasSections || remoteContent.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EchoText(
          remote?.title ?? 'EchoTone用户注册协议',
          fontSize: EchoUiSpec.fontSizeTitle,
          fontWeight: EchoUiSpec.fontWeightTitle,
        ),
        const SizedBox(height: EchoUiSpec.spaceSm),
        EchoText(
          '协议更新日期：${_formatDate(remote?.updatedAt)}',
          color: colors.onSurfaceVariantSummary,
          fontSize: EchoUiSpec.fontSizeCaption,
        ),
        const SizedBox(height: EchoUiSpec.spaceXs),
        EchoText(
          remote?.version.isNotEmpty == true
              ? '协议版本：${remote!.version}'
              : '协议生效日期：${_formatDate(remote?.updatedAt)}',
          color: colors.onSurfaceVariantSummary,
          fontSize: EchoUiSpec.fontSizeCaption,
        ),
        const SizedBox(height: EchoUiSpec.spaceLg),
        const EchoText(
          '在注册账号前，请务必仔细阅读《EchoTone用户注册协议》（下述简称“协议”）中的相关规定。',
          height: EchoUiSpec.lineHeightBody,
        ),
        const SizedBox(height: EchoUiSpec.spaceLg),
        if (remoteHasSections)
          for (final section in sections) ...[
            EchoText(
              section.title,
              fontSize: EchoUiSpec.fontSizeBody,
              fontWeight: EchoUiSpec.fontWeightTitle,
            ),
            const SizedBox(height: EchoUiSpec.spaceMd),
            for (final item in section.items) ...[
              EchoText(
                item,
                fontSize: EchoUiSpec.fontSizeBody,
                height: EchoUiSpec.lineHeightBody,
              ),
              const SizedBox(height: EchoUiSpec.spaceSm),
            ],
            const SizedBox(height: EchoUiSpec.spaceMd),
          ]
        else if (remoteContent.isNotEmpty)
          EchoText(
            remoteContent,
            fontSize: EchoUiSpec.fontSizeBody,
            height: EchoUiSpec.lineHeightBody,
          )
        else
          for (final section in sections) ...[
            EchoText(
              section.title,
              fontSize: EchoUiSpec.fontSizeBody,
              fontWeight: EchoUiSpec.fontWeightTitle,
            ),
            const SizedBox(height: EchoUiSpec.spaceMd),
            for (final item in section.items) ...[
              EchoText(
                item,
                fontSize: EchoUiSpec.fontSizeBody,
                height: EchoUiSpec.lineHeightBody,
              ),
              const SizedBox(height: EchoUiSpec.spaceSm),
            ],
            const SizedBox(height: EchoUiSpec.spaceMd),
          ],
        if (!usedRemoteContent) ...[
        const SizedBox(height: EchoUiSpec.spaceMd),
        const EchoText(
          '联系我们',
          fontSize: EchoUiSpec.fontSizeBody,
          fontWeight: EchoUiSpec.fontWeightTitle,
        ),
        const SizedBox(height: EchoUiSpec.spaceMd),
        const EchoText(
          '官方微博：https://weibo.com/u/7812836295',
          fontSize: EchoUiSpec.fontSizeBody,
          height: EchoUiSpec.lineHeightBody,
        ),
        const SizedBox(height: EchoUiSpec.spaceSm),
        const EchoText(
          '官方QQ群：1139346388',
          fontSize: EchoUiSpec.fontSizeBody,
          height: EchoUiSpec.lineHeightBody,
        ),
        const SizedBox(height: EchoUiSpec.spaceXl),
        Align(
          alignment: Alignment.centerLeft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              EchoText(
                'EchoTone项目组',
                color: colors.onSurfaceVariantSummary,
                fontSize: EchoUiSpec.fontSizeCaption,
                fontWeight: EchoUiSpec.fontWeightTitle,
              ),
              const SizedBox(height: EchoUiSpec.spaceXs),
              EchoText(
                '西山区七可星网络工作室',
                color: colors.onSurfaceVariantSummary,
                fontSize: EchoUiSpec.fontSizeCaption,
                fontWeight: EchoUiSpec.fontWeightTitle,
              ),
            ],
          ),
        ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final viewConstraints = BoxConstraints.tight(MediaQuery.sizeOf(context));
    final scrollPadding = AdaptiveLayout.floatingNavScrollPadding(
      context,
      viewConstraints,
    );
    final scrollView = SingleChildScrollView(
      controller: _controller,
      padding: scrollPadding,
      physics: const EchoFitContentScrollPhysics(),
      child: _document(context),
    );

    return MiuixScaffold(
      topBar: EchoSmallTopAppBar(
        title: '用户注册协议',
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
        constraints: viewConstraints,
        child: widget.requireConsent
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: scrollView),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.all(EchoUiSpec.spaceMd),
                      child: SizedBox(
                        width: double.infinity,
                        child: EchoButton(
                          onPressed: _reachedBottom
                              ? () => Navigator.of(context).pop(true)
                              : null,
                          colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              EchoIcon(
                                icon: Icons.check_outlined,
                                size: EchoUiSpec.iconSizeButton,
                              ),
                              SizedBox(width: EchoUiSpec.spaceSm),
                              EchoText('我已完整阅读并同意'),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : scrollView,
      ),
    );
  }
}

class _AgreementSection {
  const _AgreementSection({required this.title, required this.items});

  final String title;
  final List<String> items;
}
