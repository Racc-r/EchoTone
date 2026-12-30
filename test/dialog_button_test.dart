import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/ui/echo_ui.dart';

void main() {
  testWidgets('双按钮宽度随文案自适应，不裁切四个汉字', (tester) async {
    await tester.pumpWidget(
      const MiuixSystemTheme(
        child: MaterialApp(
          home: Scaffold(
            body: EchoConfirmDialog(
              title: '发现新版本',
              message: '请更新后继续使用。',
              confirmText: '立即更新',
              cancelText: '稍后更新',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final label in ['立即更新', '稍后更新']) {
      final text = tester.renderObject<RenderParagraph>(find.text(label));
      final constraintBoxes = tester.renderObjectList<RenderBox>(
        find.ancestor(
          of: find.text(label),
          matching: find.byType(ConstrainedBox),
        ),
      );
      final buttonBox = constraintBoxes.firstWhere(
        (box) => box.size.height == EchoDialogSpec.compactActionHeight,
      );

      expect(
        buttonBox.size.width,
        greaterThanOrEqualTo(text.size.width + 20),
        reason: '$label 的按钮宽度必须容纳文字和左右内边距',
      );
    }
  });
}
