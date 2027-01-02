import 'package:remote_control_app/core/feedback_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('卡顿反馈应包含投屏画面冻结和解码诊断日志', () {
    final patterns = FeedbackCategory.lag.logPatterns;
    final lines = <String>[
      '投屏画面异常：解码输出停滞；nativeOutput=3, awaitingKeyFrame=true',
      '投屏画面恢复（第1次）：重建解码器 1440x3200',
      '投屏解码器异常：codec error',
      '投屏编码器异常：encoder error',
    ];
    for (final line in lines) {
      expect(
        patterns.any((pattern) => pattern.hasMatch(line)),
        isTrue,
        reason: line,
      );
    }
  });
}
