import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 任务 6.3：画面层完整消费 `sourceId/sourceCid/sourceTitle`，
/// 正文保持原文（不过滤、不改写），原生 item 的三个字段仍为 null。
void main() {
  testWidgets('external items keep source metadata and the original text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    DanmakuController<DanmakuExtra>? created;
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 640,
          height: 900,
          child: DanmakuScreen<DanmakuExtra>(
            createdController: (controller) => created = controller,
            option: const DanmakuOption(
              fontSize: 20,
              lineHeight: 1.6,
              duration: 10,
              staticDuration: 10,
              safeArea: false,
            ),
            size: const Size(640, 900),
          ),
        ),
      ),
    );
    await tester.pump();
    final screen = created!;

    // 原文包含需要解码的字符与前后空白：渲染层不得改写或裁剪。
    const rawText = ' <b>原文&nbsp;保留</b> ';
    screen.addDanmaku(
      DanmakuContentItem<DanmakuExtra>(
        rawText,
        extra: VideoDanmaku(
          id: 42,
          mid: 'u-src',
          sourceId: 'BV1source:200',
          sourceCid: 200,
          sourceTitle: '来源标题',
        ),
      ),
    );
    screen.addDanmaku(
      DanmakuContentItem<DanmakuExtra>(
        '原生',
        extra: VideoDanmaku(id: 43, mid: 'u-native'),
      ),
    );
    await tester.pump();

    final items = screen.scrollDanmaku.expand((track) => track).toList();
    expect(items, hasLength(2));

    final external = items.firstWhere(
      (item) => (item.content.extra! as VideoDanmaku).isExternal,
    );
    final native = items.firstWhere(
      (item) => !(item.content.extra! as VideoDanmaku).isExternal,
    );

    expect(external.content.text, rawText, reason: '正文必须保持原文');
    final externalExtra = external.content.extra! as VideoDanmaku;
    expect(externalExtra.sourceId, 'BV1source:200');
    expect(externalExtra.sourceCid, 200);
    expect(externalExtra.sourceTitle, '来源标题');
    expect(externalExtra.id, 42);

    expect(native.content.text, '原生');
    final nativeExtra = native.content.extra! as VideoDanmaku;
    expect(nativeExtra.sourceId, isNull);
    expect(nativeExtra.sourceCid, isNull);
    expect(nativeExtra.sourceTitle, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
