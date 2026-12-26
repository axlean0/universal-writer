// 专注 / 全屏 相关状态的单元测试（控制器层）。
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_writer/pages/editor/editor_controller.dart';

void main() {
  test('专注模式：三区收起；退出后恢复', () {
    final c = EditorController();
    expect(c.isFocus, isFalse);

    c.enterFocus();
    expect(c.topVisible, isFalse);
    expect(c.leftVisible, isFalse);
    expect(c.rightVisible, isFalse);
    expect(c.isFocus, isTrue);

    c.exitFocus();
    expect(c.isFocus, isFalse);
    expect(c.topVisible, isTrue);
    expect(c.leftVisible, isTrue);
    expect(c.rightVisible, isTrue);
  });
}
