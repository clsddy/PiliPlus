import 'package:PiliPlus/pages/video/danmaku_merge/controller.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'panel_harness.dart';

void main() {
  late SegmentServer segments;
  late DetailServer details;
  late SearchServer search;
  late DanmakuMergeController controller;
  late FakeHost host;

  setUp(() {
    segments = SegmentServer();
    details = DetailServer({
      sourceBvid: sourceVideo(
        pages: [sourcePart(cid: 201, page: 1, duration: 1800)],
      ),
    });
    search = SearchServer([
      searchItem(bvid: sourceBvid, title: '搜索结果一'),
      searchItem(bvid: otherBvid, title: '搜索结果二'),
    ]);
    controller = buildController(
      segments: segments,
      details: details,
      search: search,
    );
    host = FakeHost(targetCid);
    controller.attachPlayback(host);
  });

  tearDown(() => controller.dispose());

  group('4.1 entry and responsive panel', () {
    testWidgets('the menu entry exists for online targets only', (
      tester,
    ) async {
      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                DanmakuMergeMenuEntry(
                  isFileSource: false,
                  controller: controller,
                  onOpen: () => opened++,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('多源弹幕'), findsOneWidget);
      await tester.tap(find.text('多源弹幕'));
      expect(opened, 1);

      // 本地文件：没有入口，也不会创建来源任务。
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                DanmakuMergeMenuEntry(
                  isFileSource: true,
                  controller: controller,
                  onOpen: () => opened++,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('多源弹幕'), findsNothing);

      // 没有多源控制器（直播/本地文件路径）：同样没有入口。
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                DanmakuMergeMenuEntry(
                  isFileSource: false,
                  controller: null,
                  onOpen: () => opened++,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('多源弹幕'), findsNothing);
      expect(opened, 1);
    });

    testWidgets('availability predicate matches the spec', (tester) async {
      expect(
        DanmakuMergeMenuEntry.isAvailable(
          isFileSource: false,
          controller: controller,
        ),
        isTrue,
      );
      expect(
        DanmakuMergeMenuEntry.isAvailable(
          isFileSource: true,
          controller: controller,
        ),
        isFalse,
      );
      expect(
        DanmakuMergeMenuEntry.isAvailable(
          isFileSource: false,
          controller: null,
        ),
        isFalse,
      );
    });

    for (final (label, size) in <(String, Size)>[
      ('portrait', const Size(400, 860)),
      ('landscape', const Size(820, 400)),
      ('desktop', const Size(1280, 800)),
    ]) {
      testWidgets('the panel lays out at $label size', (tester) async {
        await pumpPanel(tester, controller: controller, size: size);

        expect(find.text('多源弹幕'), findsOneWidget);
        expect(find.byKey(const Key('dm-merge-input')), findsOneWidget);
        expect(find.text('添加来源'), findsOneWidget);
        expect(find.text('已合并'), findsOneWidget);

        // 切到“已合并”也要能布局（空状态）。
        await tester.tap(find.text('已合并'));
        await tester.pumpAndSettle();
        expect(find.text('还没有合并任何来源'), findsOneWidget);

        expect(tester.takeException(), isNull, reason: '不得出现布局溢出');
      });
    }
  });

  group('4.2 input, selection and detail', () {
    testWidgets('a full link resolves authoritative detail without downloads', (
      tester,
    ) async {
      await pumpPanel(tester, controller: controller);

      await tester.enterText(
        find.byKey(const Key('dm-merge-input')),
        'https://www.bilibili.com/video/$sourceBvid?p=1',
      );
      await tester.tap(find.byKey(const Key('dm-merge-search')));
      await tester.pumpAndSettle();

      expect(details.calls, [sourceBvid]);
      expect(search.keywords, isEmpty, reason: '链接不走关键词搜索');
      expect(find.text('来源视频'), findsOneWidget);
      expect(find.textContaining('共 1 个分 P'), findsOneWidget);
      expect(find.textContaining('B 站片长'), findsOneWidget);
      // 只取详情，不下载任何分 P 正文。
      expect(segments.calls, isEmpty);
      expect(controller.sources, isEmpty);
    });

    testWidgets('an av number is resolved as a direct source', (tester) async {
      details.videos[sourceBvid] = sourceVideo(
        pages: [sourcePart(cid: 201, page: 1, duration: 1800)],
      );
      await pumpPanel(tester, controller: controller);

      await tester.enterText(find.byKey(const Key('dm-merge-input')), 'av1');
      await tester.tap(find.byKey(const Key('dm-merge-search')));
      await tester.pumpAndSettle();

      // av1 会被转换成对应的 BV，再取详情；这里只断言走了链接直解而不是搜索。
      expect(search.keywords, isEmpty);
      expect(details.calls, hasLength(1));
    });

    testWidgets(
      'keyword results become sources only after explicit selection',
      (
        tester,
      ) async {
        final routes = RouteCounter();
        await pumpPanel(
          tester,
          controller: controller,
          observers: [routes],
        );
        final pushesBefore = routes.pushes;

        await tester.enterText(find.byKey(const Key('dm-merge-input')), '弹幕素材');
        await tester.tap(find.byKey(const Key('dm-merge-search')));
        await tester.pumpAndSettle();

        expect(search.keywords, ['弹幕素材']);
        expect(find.text('搜索结果一'), findsOneWidget);
        expect(find.text('搜索结果二'), findsOneWidget);
        // 未选择任何结果时不会取详情、不会成为来源。
        expect(details.calls, isEmpty);
        expect(controller.sources, isEmpty);

        // 空选择确认：有提示且请求数为零。
        await tester.tap(find.byKey(const Key('dm-merge-confirm')));
        await tester.pumpAndSettle();
        expect(find.text('请先选择要合并的分 P'), findsOneWidget);
        expect(segments.calls, isEmpty);
        expect(controller.sources, isEmpty);

        // 选择第一个结果 → 展开详情（不下载正文）。
        await tester.tap(find.byKey(const Key('dm-merge-result-$sourceBvid')));
        await tester.pumpAndSettle();
        expect(details.calls, [sourceBvid]);
        expect(find.textContaining('共 1 个分 P'), findsOneWidget);
        expect(segments.calls, isEmpty);
        // 选择不导航。
        expect(routes.pushes, pushesBefore);
      },
    );

    testWidgets('only checked parts of a multi-part source are merged', (
      tester,
    ) async {
      details.videos[sourceBvid] = sourceVideo(
        pages: [
          sourcePart(cid: 201, page: 1, duration: 360),
          sourcePart(cid: 202, page: 2, duration: 360),
          sourcePart(cid: 203, page: 3, duration: 360),
        ],
      );
      await pumpPanel(tester, controller: controller);

      await tester.enterText(
        find.byKey(const Key('dm-merge-input')),
        sourceBvid,
      );
      await tester.tap(find.byKey(const Key('dm-merge-search')));
      await tester.pumpAndSettle();

      expect(find.textContaining('共 3 个分 P'), findsOneWidget);
      expect(find.byKey(const Key('dm-merge-part-203')), findsOneWidget);

      await tester.tap(find.byKey(const Key('dm-merge-part-203')));
      await tester.pump();
      expect(find.textContaining('合并选中项（1）'), findsOneWidget);

      await tester.tap(find.byKey(const Key('dm-merge-confirm')));
      await tester.pump();
      expect(segments.cids, [203]);

      segments.completeAll([elem()]);
      await tester.pumpAndSettle();

      expect(controller.sources, hasLength(1));
      expect(controller.sources.single.cid, 203);
      expect(host.attached, ['$sourceBvid:203']);
    });

    testWidgets('the target cid cannot be added as a source', (tester) async {
      details.videos[sourceBvid] = sourceVideo(
        pages: [sourcePart(cid: targetCid, page: 1, duration: 360)],
      );
      await pumpPanel(tester, controller: controller);

      await tester.enterText(
        find.byKey(const Key('dm-merge-input')),
        sourceBvid,
      );
      await tester.tap(find.byKey(const Key('dm-merge-search')));
      await tester.pumpAndSettle();

      expect(find.text('与当前视频相同，无需合并'), findsOneWidget);
      await tester.tap(find.byKey(const Key('dm-merge-confirm')));
      await tester.pumpAndSettle();

      expect(find.text('请先选择要合并的分 P'), findsOneWidget);
      expect(segments.calls, isEmpty);
      expect(controller.sources, isEmpty);
    });
  });

  group('4.3 per-source offset, batch progress and errors', () {
    testWidgets('progress text matches the real segment count', (tester) async {
      details.videos[sourceBvid] = sourceVideo(
        pages: [sourcePart(cid: 201, page: 1, duration: 700)],
      );
      await pumpPanel(tester, controller: controller);

      await tester.enterText(
        find.byKey(const Key('dm-merge-input')),
        sourceBvid,
      );
      await tester.tap(find.byKey(const Key('dm-merge-search')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dm-merge-confirm')));
      await tester.pump();

      // 700 秒 → 2 个六分钟分段。
      expect(find.textContaining('加载中'), findsOneWidget);
      expect(find.textContaining('0/2 分段'), findsOneWidget);
      expect(segments.calls.length, 2);

      segments
        ..complete(0, [elem(progress: 1000)])
        ..complete(1, [elem(id: 2, progress: 400000)]);
      await tester.pumpAndSettle();

      expect(find.textContaining('已就绪'), findsOneWidget);
      expect(find.textContaining('2/2 分段'), findsOneWidget);
      expect(find.textContaining('2 条'), findsWidgets);
      expect(controller.sources.single.progress.loadedSegments, 2);
      expect(controller.sources.single.progress.totalSegments, 2);
    });

    testWidgets('mixed success and failure apply independently', (
      tester,
    ) async {
      details.videos[sourceBvid] = sourceVideo(
        pages: [
          sourcePart(cid: 201, page: 1, duration: 300),
          sourcePart(cid: 202, page: 2, duration: 300),
        ],
      );
      await pumpPanel(tester, controller: controller);

      await tester.enterText(
        find.byKey(const Key('dm-merge-input')),
        sourceBvid,
      );
      await tester.tap(find.byKey(const Key('dm-merge-search')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dm-merge-part-201')));
      await tester.tap(find.byKey(const Key('dm-merge-part-202')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('dm-merge-confirm')));
      await tester.pump();

      expect(segments.cids, [201]);
      segments.complete(0, [elem()]);
      await tester.pump();
      expect(segments.cids, [201, 202]);
      // 批量进度按来源推进。
      expect(find.text('正在加载 1/2 个来源'), findsOneWidget);
      segments.fail(1, '网络错误');
      await tester.pumpAndSettle();

      expect(controller.sources, hasLength(2));
      expect(controller.sources.first.progress.isReady, isTrue);
      expect(controller.sources.last.progress.isFailed, isTrue);
      // 成功项独立生效。
      expect(host.attached, ['$sourceBvid:201']);
      expect(find.textContaining('加载失败'), findsOneWidget);
      expect(find.textContaining('网络错误'), findsOneWidget);
      expect(find.textContaining('1 个失败'), findsOneWidget);
    });

    testWidgets('a failed source can be retried and removed', (tester) async {
      details.videos[sourceBvid] = sourceVideo(
        pages: [sourcePart(cid: 201, page: 1, duration: 300)],
      );
      await pumpPanel(tester, controller: controller);

      await tester.enterText(
        find.byKey(const Key('dm-merge-input')),
        sourceBvid,
      );
      await tester.tap(find.byKey(const Key('dm-merge-search')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dm-merge-confirm')));
      await tester.pump();
      segments.fail(0, '网络错误');
      await tester.pumpAndSettle();
      expect(controller.sources.single.progress.isFailed, isTrue);

      // 重试：重新发起同一 CID 的请求。
      await tester.tap(find.byKey(const Key('dm-merge-retry-$sourceBvid:201')));
      await tester.pump();
      expect(segments.cids, [201, 201]);
      segments.completeAll([elem()]);
      await tester.pumpAndSettle();
      expect(controller.sources.single.progress.isReady, isTrue);
      expect(host.attached, ['$sourceBvid:201']);

      // 失败项也可以直接移除。
      await tester.tap(
        find.byKey(const Key('dm-merge-remove-$sourceBvid:201')),
      );
      await tester.pumpAndSettle();
      expect(controller.sources, isEmpty);
      expect(host.detached, ['$sourceBvid:201']);
    });

    testWidgets('closing the panel stops UI updates from late callbacks', (
      tester,
    ) async {
      details.videos[sourceBvid] = sourceVideo(
        pages: [sourcePart(cid: 201, page: 1, duration: 300)],
      );
      final emitted = <List<DanmakuSource>>[];
      await pumpPanel(
        tester,
        controller: controller,
        onSourcesChanged: emitted.add,
      );

      await tester.enterText(
        find.byKey(const Key('dm-merge-input')),
        sourceBvid,
      );
      await tester.tap(find.byKey(const Key('dm-merge-search')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dm-merge-confirm')));
      await tester.pump();
      expect(segments.calls, hasLength(1));

      // 加载还没回来就关闭面板。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      segments.completeAll([elem()]);
      await tester.pump();
      await tester.pump();

      // 迟到回调不得再 setState（否则这里会捕获到异常）。
      expect(tester.takeException(), isNull);
      // 数据侧仍然完成并通知宿主，但 UI 已经不再更新。
      expect(controller.sources.single.progress.isReady, isTrue);
      expect(host.attached, ['$sourceBvid:201']);
      expect(emitted, isNotEmpty);
    });
  });

  group('4.5 batch target guard', () {
    /// 选中两个分 P 并开始批量，返回后第一段请求处于 pending。
    Future<void> startTwoPartBatch(WidgetTester tester) async {
      details.videos[sourceBvid] = sourceVideo(
        pages: [
          sourcePart(cid: 201, page: 1, duration: 300),
          sourcePart(cid: 202, page: 2, duration: 300),
        ],
      );
      await pumpPanel(tester, controller: controller);
      await tester.enterText(
        find.byKey(const Key('dm-merge-input')),
        sourceBvid,
      );
      await tester.tap(find.byKey(const Key('dm-merge-search')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dm-merge-part-201')));
      await tester.tap(find.byKey(const Key('dm-merge-part-202')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('dm-merge-confirm')));
      await tester.pump();
      expect(segments.cids, [201]);
    }

    testWidgets('switching the target mid batch stops further requests', (
      tester,
    ) async {
      await startTwoPartBatch(tester);

      // 批量进行中切到另一个 CID。
      controller.switchTarget(
        const DanmakuTarget(cid: 999, bvid: 'BV1new00001', durationMs: 600000),
      );
      // 放行在飞请求（它已属于旧目标）。
      segments.completeAll([elem()]);
      await tester.pumpAndSettle();

      expect(segments.cids, [201], reason: '第二个分 P 不得再发起请求');
      expect(controller.sources, isEmpty, reason: '新目标不应有来源');
      expect(
        controller.snapshotOf('$sourceBvid:201'),
        isNull,
        reason: '旧分 P 不得提交为新目标快照',
      );
      expect(host.attached, isEmpty, reason: '旧分 P 不得被附着到播放宿主');
      expect(find.textContaining('目标已切换，批量已停止'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a batch started on a stale panel does not fire at all', (
      tester,
    ) async {
      await startTwoPartBatch(tester);
      segments.completeAll([elem()]);
      await tester.pump();
      expect(segments.cids, [201, 202]);
      segments.completeAll([elem(id: 2)]);
      await tester.pumpAndSettle();
      expect(controller.sources, hasLength(2));

      // 再切目标后，同一面板上的再次合并请求不得发起。
      controller.switchTarget(
        const DanmakuTarget(cid: 999, bvid: 'BV1new00001', durationMs: 600000),
      );
      final callsBefore = segments.calls.length;
      await tester.tap(find.text('添加来源'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dm-merge-confirm')));
      await tester.pumpAndSettle();

      expect(segments.calls, hasLength(callsBefore));
      expect(find.text('目标已切换，请重新打开多源弹幕'), findsOneWidget);
      expect(controller.sources, isEmpty);
    });

    testWidgets('retry after a target switch requests nothing', (tester) async {
      details.videos[sourceBvid] = sourceVideo(
        pages: [sourcePart(cid: 201, page: 1, duration: 300)],
      );
      await pumpPanel(tester, controller: controller);
      await tester.enterText(
        find.byKey(const Key('dm-merge-input')),
        sourceBvid,
      );
      await tester.tap(find.byKey(const Key('dm-merge-search')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dm-merge-confirm')));
      await tester.pump();
      segments.fail(0, '网络错误');
      await tester.pumpAndSettle();
      expect(controller.sources.single.progress.isFailed, isTrue);

      final callsBefore = segments.calls.length;
      controller.switchTarget(
        const DanmakuTarget(cid: 999, bvid: 'BV1new00001', durationMs: 600000),
      );
      // 旧目标卡片仍在屏上（面板未重建）：此时点击重试不得发起请求。
      await tester.tap(find.byKey(const Key('dm-merge-retry-$sourceBvid:201')));
      await tester.pumpAndSettle();

      expect(segments.calls, hasLength(callsBefore));
      expect(controller.sources, isEmpty);
      expect(host.attached, isEmpty);
    });

    testWidgets(
      'closing the panel keeps the batch running on the same target',
      (
        tester,
      ) async {
        await startTwoPartBatch(tester);

        // 关闭面板不等于中止批量（只有目标变化才中止）。
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        segments.complete(0, [elem()]);
        await tester.pump();
        expect(segments.cids, [201, 202], reason: '同目标下后续分 P 仍应加载');

        segments.complete(1, [elem(id: 2)]);
        await tester.pump();

        expect(
          controller.sources.map((source) => source.progress.isReady),
          [isTrue, isTrue],
        );
        expect(host.attached, ['$sourceBvid:201', '$sourceBvid:202']);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
