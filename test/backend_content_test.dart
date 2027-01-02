import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/core/backend_content.dart';

void main() {
  test('反馈已忽略/旧标签统一显示为暂不处理，并保留单独的官方回复', () {
    final legacy = FeedbackReportEntry.fromMap(<String, dynamic>{
      'id': 'r1',
      'categoryName': '应用卡顿问题',
      'description': '切换页面时卡顿',
      'status': 'ignored',
      'statusLabel': '已忽略',
      'progressNote': '已记录，暂不处理',
      'unread': true,
      'replies': [
        {
          'id': 'reply-1',
          'content': '感谢反馈，已记录该问题。',
          'authorName': 'EchoTone 官方',
        },
      ],
    });
    expect(legacy.displayStatus, '暂不处理');
    expect(legacy.progressNote, '已记录，暂不处理');
    expect(legacy.unread, isTrue);
    expect(legacy.replies, hasLength(1));
    expect(legacy.replies.first.content, '感谢反馈，已记录该问题。');

    final status = FeedbackReportEntry.fromMap(<String, dynamic>{
      'id': 'r2',
      'status': 'processing',
      'statusLabel': '处理中',
    });
    expect(status.displayStatus, '处理中');
  });

  test('系统通知解析页面路径和未读状态', () {
    final item = SystemNotificationItem.fromMap(<String, dynamic>{
      'id': 'n1',
      'title': '反馈有新回复',
      'body': '您有一条官方回复',
      'pagePath': '/feedback/records',
      'unread': true,
    });
    expect(item.title, '反馈有新回复');
    expect(item.routePath, '/feedback/records');
    expect(item.unread, isTrue);
  });

  test('协议文档解析后端章节内容', () {
    final doc = AgreementDocument.fromMap(<String, dynamic>{
      'version': '2027-01-03',
      'title': 'EchoTone用户注册协议',
      'updatedAt': '2027-01-03T00:00:00Z',
      'sections': [
        {
          'title': '一、协议范围',
          'items': ['1.1 测试条款'],
        },
      ],
    });
    expect(doc.version, '2027-01-03');
    expect(doc.sections.single.title, '一、协议范围');
    expect(doc.sections.single.items, ['1.1 测试条款']);
  });
}
