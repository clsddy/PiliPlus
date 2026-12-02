import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/screen_removal.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter_test/flutter_test.dart';

DanmakuItem<DanmakuExtra> item(String? sourceId, {String text = 't'}) =>
    DanmakuItem<DanmakuExtra>(
      width: 10,
      height: 10,
      content: DanmakuContentItem<DanmakuExtra>(
        text,
        extra: VideoDanmaku(
          id: 1,
          mid: 'u1',
          sourceId: sourceId,
          sourceCid: sourceId == null ? null : 200,
          sourceTitle: sourceId == null ? null : 'source',
        ),
      ),
    );

void main() {
  test('removes only the matching source and repaints exactly once', () {
    final calls = <String>[];
    final nativeScroll = item(null);
    final aScroll = item('BV1A:111');
    final bScroll = item('BV1B:222');
    final aTop = item('BV1A:111');
    final bTop = item('BV1B:222');
    final aSpecial = item('BV1A:111');
    final scroll = [
      [nativeScroll, aScroll, bScroll],
    ];
    final staticItems = <DanmakuItem<DanmakuExtra>?>[aTop, bTop];
    final special = [aSpecial];
    final controller = DanmakuController<DanmakuExtra>(
      addDanmaku: (_) => true,
      updateOption: (_) => calls.add('updateOption'),
      pause: () => calls.add('pause'),
      resume: () => calls.add('resume'),
      clear: () => calls.add('clear'),
      getOption: () => const DanmakuOption(),
      isRunning: () => true,
      findDanmaku: (_) => const [],
      findSingleDanmaku: (_) => null,
      getTrackCount: () => 1,
      scrollDanmaku: scroll,
      staticDanmaku: staticItems,
      specialDanmaku: special,
    );

    final removed = removeDanmakuSourceFromScreen(controller, 'BV1A:111');

    expect(removed, 3);
    expect(calls, ['updateOption'], reason: '只允许一次既有重绘调用');
    expect(scroll.first, [nativeScroll, bScroll]);
    expect(staticItems, [null, bTop]);
    expect(identical(staticItems[1], bTop), isTrue);
    expect(special, isEmpty);

    // 重复移除同一来源：不再移除，也不再触发重绘。
    final again = removeDanmakuSourceFromScreen(controller, 'BV1A:111');
    expect(again, 0);
    expect(calls, ['updateOption']);
  });

  test('native danmaku with a real VideoDanmaku is never removed', () {
    final nativeScroll = item(null);
    final controller = DanmakuController<DanmakuExtra>(
      addDanmaku: (_) => true,
      updateOption: (_) {},
      pause: () {},
      resume: () {},
      clear: () {},
      getOption: () => const DanmakuOption(),
      isRunning: () => true,
      findDanmaku: (_) => const [],
      findSingleDanmaku: (_) => null,
      getTrackCount: () => 1,
      scrollDanmaku: [
        [nativeScroll],
      ],
      staticDanmaku: <DanmakuItem<DanmakuExtra>?>[],
      specialDanmaku: <DanmakuItem<DanmakuExtra>>[],
    );

    expect(removeDanmakuSourceFromScreen(controller, ''), 0);
    expect(removeDanmakuSourceFromScreen(controller, 'BV1A:111'), 0);
    expect(controller.scrollDanmaku.first, [nativeScroll]);
  });
}
