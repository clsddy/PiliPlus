import 'package:PiliPlus/pages/video/danmaku_merge/controller.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/part_alignment.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'panel_harness.dart';

/// 5.3 / 5.4 的 widget 测试：顺延面板、去抖、写回、预览、输入记忆。
void main() {
  const alignmentSize = Size(420, 1300);

  late SegmentServer segments;
  late DetailServer details;
  late DanmakuMergeController controller;
  late FakeHost host;

  setUp(() {
    segments = SegmentServer();
    details = DetailServer({
      sourceBvid: sourceVideo(
        pages: [
          sourcePart(cid: 201, page: 1, duration: 1800),
          sourcePart(cid: 202, page: 2, duration: 1800),
          sourcePart(cid: 203, page: 3, duration: 1800),
        ],
      ),
    });
    controller = buildController(segments: segments, details: details);
    host = FakeHost(targetCid);
    controller.attachPlayback(host);
  });

  tearDown(() => controller.dispose());

  String fieldTextOf(WidgetTester tester, Finder finder) =>
      tester.widget<TextField>(finder).controller!.text;

  String fieldText(WidgetTester tester, Key key) =>
      fieldTextOf(tester, find.byKey(key));

  bool toggleValue(WidgetTester tester) =>
      tester.widget<Switch>(find.byKey(const Key('dm-align-toggle'))).value;

  Future<void> openDetail(WidgetTester tester) async {
    await tester.enterText(find.byKey(const Key('dm-merge-input')), sourceBvid);
    await tester.tap(find.byKey(const Key('dm-merge-search')));
    await tester.pumpAndSettle();
  }

  Future<void> selectParts(WidgetTester tester, List<int> cids) async {
    for (final cid in cids) {
      await tester.ensureVisible(find.byKey(Key('dm-merge-part-$cid')));
      await tester.tap(find.byKey(Key('dm-merge-part-$cid')));
      await tester.pump();
    }
  }

  Future<void> enableAlignment(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('dm-align-toggle')));
    await tester.tap(find.byKey(const Key('dm-align-toggle')));
    await tester.pump();
  }

  /// 依次键入多个中间态，模拟连续输入。
  Future<void> typeTotal(WidgetTester tester, List<String> steps) async {
    for (final step in steps) {
      await tester.enterText(find.byKey(const Key('dm-align-total')), step);
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  group('5.3 alignment panel', () {
    testWidgets('a single part source never shows the panel', (tester) async {
      details.videos[sourceBvid] = sourceVideo(
        pages: [sourcePart(cid: 201, page: 1, duration: 1800)],
      );
      await pumpPanel(tester, controller: controller, size: alignmentSize);
      await openDetail(tester);

      expect(find.byKey(const Key('dm-align-panel')), findsNothing);
      expect(find.byKey(const Key('dm-align-toggle')), findsNothing);
      // 单分 P 仍可用普通偏移。
      expect(find.byKey(const Key('dm-merge-part-offset-201')), findsOneWidget);
    });

    testWidgets('multi part sources default to alignment off', (tester) async {
      await pumpPanel(tester, controller: controller, size: alignmentSize);
      await openDetail(tester);

      expect(find.byKey(const Key('dm-align-panel')), findsOneWidget);
      expect(toggleValue(tester), isFalse);
      expect(find.byKey(const Key('dm-align-equal')), findsNothing);
      expect(find.byKey(const Key('dm-align-part-201')), findsNothing);
      expect(find.text('B 站片长只作对照，不参与顺延计算'), findsOneWidget);

      await enableAlignment(tester);

      expect(toggleValue(tester), isTrue);
      expect(find.byKey(const Key('dm-align-equal')), findsOneWidget);
      expect(find.byKey(const Key('dm-align-total')), findsOneWidget);
      for (final cid in [201, 202, 203]) {
        expect(find.byKey(Key('dm-align-part-$cid')), findsOneWidget);
      }
      // 没有任何有效输入时提示填写方式，且不产生伪造顺延。
      expect(find.byKey(const Key('dm-align-hint')), findsOneWidget);
      expect(find.text('可填写本集有效时长、每 P 等长或逐 P 有效时长'), findsOneWidget);

      // 勾选后才出现普通偏移编辑，此时仍为 0，说明没有伪造顺延。
      await selectParts(tester, [202]);
      expect(fieldText(tester, const Key('dm-merge-part-offset-202')), '0');
    });

    testWidgets('typing the total only computes once after 350ms', (
      tester,
    ) async {
      await pumpPanel(tester, controller: controller, size: alignmentSize);
      await openDetail(tester);
      await selectParts(tester, [201, 202, 203]);
      await enableAlignment(tester);

      // 连续输入期间不得计算：每个中间态之后偏移仍是 0。
      await typeTotal(tester, ['2', '24', '24:', '24:0']);
      expect(fieldText(tester, const Key('dm-merge-part-offset-202')), '0');
      expect(fieldText(tester, const Key('dm-merge-part-offset-203')), '0');

      await tester.enterText(find.byKey(const Key('dm-align-total')), '24:00');
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        fieldText(tester, const Key('dm-merge-part-offset-202')),
        '0',
        reason: '350ms 未到，不得写回偏移',
      );

      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();

      // 24:00 / 3 个分 P = 8:00，累计 0 / 480 / 960 秒。
      expect(fieldText(tester, const Key('dm-merge-part-offset-201')), '0');
      expect(fieldText(tester, const Key('dm-merge-part-offset-202')), '480');
      expect(fieldText(tester, const Key('dm-merge-part-offset-203')), '960');
      expect(
        tester
            .widget<Text>(find.byKey(const Key('dm-align-effective-202')))
            .data,
        '有效 08:00',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('dm-align-offset-203'))).data,
        '顺延 16:00 · 片长 30:00',
      );
      expect(find.byKey(const Key('dm-align-hint')), findsNothing);
    });

    testWidgets('recomputing replaces the previous offsets instead of adding', (
      tester,
    ) async {
      await pumpPanel(tester, controller: controller, size: alignmentSize);
      await openDetail(tester);
      await selectParts(tester, [201, 202, 203]);
      await enableAlignment(tester);

      await tester.enterText(find.byKey(const Key('dm-align-equal')), '7:00');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(fieldText(tester, const Key('dm-merge-part-offset-202')), '420');

      await tester.enterText(find.byKey(const Key('dm-align-equal')), '6:00');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      // 6:00 = 360 秒；不得出现 420 + 360 = 780。
      expect(fieldText(tester, const Key('dm-merge-part-offset-202')), '360');
      expect(fieldText(tester, const Key('dm-merge-part-offset-203')), '720');
    });

    testWidgets('deselecting a part recomputes immediately', (tester) async {
      await pumpPanel(tester, controller: controller, size: alignmentSize);
      await openDetail(tester);
      await selectParts(tester, [201, 202, 203]);
      await enableAlignment(tester);

      await tester.enterText(find.byKey(const Key('dm-align-equal')), '7:00');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(fieldText(tester, const Key('dm-merge-part-offset-203')), '840');

      // 取消 P2 立刻重算，不等待 350ms。
      await tester.ensureVisible(find.byKey(const Key('dm-merge-part-202')));
      await tester.tap(find.byKey(const Key('dm-merge-part-202')));
      await tester.pump();

      expect(fieldText(tester, const Key('dm-merge-part-offset-203')), '420');
      expect(
        tester.widget<Text>(find.byKey(const Key('dm-align-offset-202'))).data,
        contains('顺延 —'),
      );
    });

    testWidgets('an inconsistent total is reported but keeps the result', (
      tester,
    ) async {
      await pumpPanel(tester, controller: controller, size: alignmentSize);
      await openDetail(tester);
      await selectParts(tester, [201, 202]);
      await enableAlignment(tester);

      await tester.enterText(find.byKey(const Key('dm-align-total')), '24:00');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('dm-align-part-201')),
        '7:00',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      expect(find.byKey(const Key('dm-align-hint')), findsOneWidget);
      expect(find.textContaining('相差超过 2 秒'), findsOneWidget);
      // 提示不阻止结果：仍按逐 P 填写累计。
      expect(fieldText(tester, const Key('dm-merge-part-offset-202')), '420');
    });

    testWidgets('invalid text is marked invalid and never counted', (
      tester,
    ) async {
      await pumpPanel(tester, controller: controller, size: alignmentSize);
      await openDetail(tester);
      await selectParts(tester, [201, 202]);
      await enableAlignment(tester);

      await tester.enterText(find.byKey(const Key('dm-align-total')), '1:60');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      expect(find.text('无法解析'), findsOneWidget);
      expect(find.text('可填写本集有效时长、每 P 等长或逐 P 有效时长'), findsOneWidget);
      expect(fieldText(tester, const Key('dm-merge-part-offset-202')), '0');
      expect(
        tester
            .widget<Text>(find.byKey(const Key('dm-align-effective-202')))
            .data,
        '有效 —',
      );
    });

    testWidgets('turning the switch off hides inputs and stops recomputing', (
      tester,
    ) async {
      await pumpPanel(tester, controller: controller, size: alignmentSize);
      await openDetail(tester);
      await selectParts(tester, [201, 202]);
      await enableAlignment(tester);

      await tester.enterText(find.byKey(const Key('dm-align-equal')), '7:00');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(fieldText(tester, const Key('dm-merge-part-offset-202')), '420');

      await enableAlignment(tester);

      expect(toggleValue(tester), isFalse);
      expect(find.byKey(const Key('dm-align-equal')), findsNothing);
      expect(find.byKey(const Key('dm-align-part-201')), findsNothing);
      expect(find.byKey(const Key('dm-align-off')), findsOneWidget);
      // 恢复普通偏移编辑，且不再自动重算。
      expect(fieldText(tester, const Key('dm-merge-part-offset-202')), '420');
      await tester.enterText(
        find.byKey(const Key('dm-merge-part-offset-202')),
        '9',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(fieldText(tester, const Key('dm-merge-part-offset-202')), '9');
    });

    testWidgets('an invalid per-part input is never averaged', (tester) async {
      await pumpPanel(tester, controller: controller, size: alignmentSize);
      await openDetail(tester);
      await selectParts(tester, [201, 202]);
      await enableAlignment(tester);

      // 24:00 / 3 个分 P = 8:00，此时两个分 P 都靠均分。
      await tester.enterText(find.byKey(const Key('dm-align-total')), '24:00');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(fieldText(tester, const Key('dm-merge-part-offset-202')), '480');

      // P1 填无法解析的时长：P1 不得被 12:00/8:00 顶替，P2 回到首个有效位置。
      await tester.enterText(
        find.byKey(const Key('dm-align-part-201')),
        '1:60',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      expect(
        tester
            .widget<Text>(find.byKey(const Key('dm-align-effective-201')))
            .data,
        '有效 —',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('dm-align-offset-201'))).data,
        contains('顺延 —'),
      );
      expect(fieldText(tester, const Key('dm-merge-part-offset-201')), '0');
      expect(
        fieldText(tester, const Key('dm-merge-part-offset-202')),
        '0',
        reason: 'P2 是首个有效已选分 P，不能是 480/720',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('dm-align-effective-202')))
            .data,
        '有效 08:00',
      );
    });

    testWidgets('closing the panel cancels the pending computation', (
      tester,
    ) async {
      await pumpPanel(tester, controller: controller, size: alignmentSize);
      await openDetail(tester);
      await selectParts(tester, [201, 202]);
      await enableAlignment(tester);

      await tester.enterText(find.byKey(const Key('dm-align-total')), '24:00');
      await tester.pump(const Duration(milliseconds: 100));

      // 去抖未到点就关闭面板：不得再 setState。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.takeException(), isNull);
    });

    testWidgets('the offset editor keeps millisecond precision', (
      tester,
    ) async {
      final add = controller.addSource(
        const SourcePartInfo(
          bvid: sourceBvid,
          cid: 201,
          page: 1,
          partTitle: 'P1',
          durationSeconds: 300,
          durationOrigin: DurationOrigin.part,
          videoTitle: '来源视频',
          validated: true,
        ),
        offsetMs: 1500,
      );
      segments.complete(0, [elem(progress: 2000)]);
      await add;

      await pumpPanel(tester, controller: controller, size: alignmentSize);
      await tester.tap(find.text('已合并'));
      await tester.pumpAndSettle();

      // 1500ms 必须显示为 1.5 秒，而不是被 ~/1000 截断成 1。
      expect(
        fieldText(tester, const Key('dm-merge-offset-$sourceBvid:201')),
        '1.5',
      );
      expect(controller.sources.single.offsetMs, 1500);

      final offsetField = find.byKey(
        const Key('dm-merge-offset-$sourceBvid:201'),
      );

      // 输入 2.5 秒后写回 2500ms；随后的重建不得把编辑框改写成 2。
      await tester.enterText(offsetField, '2.5');
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump();
      expect(controller.sources.single.offsetMs, 2500);
      expect(fieldTextOf(tester, offsetField), '2.5');

      // 输入 1.25 秒保留小数，不被格式化成整数。
      await tester.enterText(offsetField, '1.25');
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump();
      expect(controller.sources.single.offsetMs, 1250);
      expect(fieldTextOf(tester, offsetField), '1.25');

      // 多余的小数点属于无效输入，不写回任何值。
      await tester.enterText(offsetField, '1.2.5');
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump();
      expect(controller.sources.single.offsetMs, 1250);
    });
  });

  group('5.4 input memory', () {
    testWidgets('reopening the same BV restores equal and total only', (
      tester,
    ) async {
      final store = MemoryPartAlignmentStore();
      await pumpPanel(
        tester,
        controller: controller,
        size: alignmentSize,
        alignmentStore: store,
      );
      await openDetail(tester);
      await selectParts(tester, [202]);
      await enableAlignment(tester);

      await tester.enterText(find.byKey(const Key('dm-align-equal')), '7:00');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byKey(const Key('dm-align-total')), '24:00');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(
        find.byKey(const Key('dm-align-part-202')),
        '5:00',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      expect(store.entries[sourceBvid]!.equalLength, '7:00');
      expect(store.entries[sourceBvid]!.totalLength, '24:00');

      // 关闭并重新打开面板（同一来源 BV）。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await pumpPanel(
        tester,
        controller: controller,
        size: alignmentSize,
        alignmentStore: store,
      );
      await openDetail(tester);

      // 开关本身不持久化。
      expect(toggleValue(tester), isFalse);

      await enableAlignment(tester);
      expect(fieldText(tester, const Key('dm-align-equal')), '7:00');
      expect(fieldText(tester, const Key('dm-align-total')), '24:00');
      // 逐 P 有效时长只属于上次编辑会话。
      expect(fieldText(tester, const Key('dm-align-part-202')), '');
    });

    testWidgets('searching another source starts a fresh edit session', (
      tester,
    ) async {
      details.videos[otherBvid] = sourceVideo(
        bvid: otherBvid,
        pages: [
          sourcePart(cid: 301, page: 1, duration: 600),
          sourcePart(cid: 302, page: 2, duration: 600),
        ],
      );
      final store = MemoryPartAlignmentStore();
      await pumpPanel(
        tester,
        controller: controller,
        size: alignmentSize,
        alignmentStore: store,
      );
      await openDetail(tester);
      await enableAlignment(tester);
      await tester.enterText(find.byKey(const Key('dm-align-equal')), '7:00');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(
        find.byKey(const Key('dm-align-part-201')),
        '5:00',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      // 换一个来源：顺延开关回到默认关闭，逐 P 输入不带到新来源。
      await tester.enterText(
        find.byKey(const Key('dm-merge-input')),
        otherBvid,
      );
      await tester.tap(find.byKey(const Key('dm-merge-search')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(toggleValue(tester), isFalse);
      await enableAlignment(tester);
      expect(fieldText(tester, const Key('dm-align-part-301')), '');
      expect(fieldText(tester, const Key('dm-align-equal')), '');
      expect(fieldText(tester, const Key('dm-align-total')), '');
      expect(store.entries.keys, [sourceBvid]);
    });

    testWidgets('an input closed before the debounce is still saved', (
      tester,
    ) async {
      final store = MemoryPartAlignmentStore();
      await pumpPanel(
        tester,
        controller: controller,
        size: alignmentSize,
        alignmentStore: store,
      );
      await openDetail(tester);
      await selectParts(tester, [202]);
      await enableAlignment(tester);

      await tester.enterText(find.byKey(const Key('dm-align-total')), '24:00');
      await tester.pump(const Duration(milliseconds: 100));
      // 去抖未到点，尚未落盘。
      expect(store.writeCount, 0);

      // 350ms 内直接关闭面板：关闭前必须把当前输入落盘。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(store.entries[sourceBvid]?.totalLength, '24:00');

      // 重新打开同一 BV：回填，开关仍为关闭。
      await pumpPanel(
        tester,
        controller: controller,
        size: alignmentSize,
        alignmentStore: store,
      );
      await openDetail(tester);
      expect(toggleValue(tester), isFalse);
      await enableAlignment(tester);
      expect(fieldText(tester, const Key('dm-align-total')), '24:00');
    });

    testWidgets('invalid stored values are ignored', (tester) async {
      final store = MemoryPartAlignmentStore({
        sourceBvid: const PartAlignmentDraft(
          equalLength: '1:60',
          totalLength: '24:00',
        ),
      });
      await pumpPanel(
        tester,
        controller: controller,
        size: alignmentSize,
        alignmentStore: store,
      );
      await openDetail(tester);
      await enableAlignment(tester);

      expect(fieldText(tester, const Key('dm-align-equal')), '');
      expect(fieldText(tester, const Key('dm-align-total')), '24:00');
    });

    testWidgets('a storage failure still computes and merges', (tester) async {
      details.videos[sourceBvid] = sourceVideo(
        pages: [
          sourcePart(cid: 201, page: 1, duration: 300),
          sourcePart(cid: 202, page: 2, duration: 300),
        ],
      );
      final store = _ThrowingAlignmentStore();
      await pumpPanel(
        tester,
        controller: controller,
        size: alignmentSize,
        alignmentStore: store,
      );
      await openDetail(tester);
      await selectParts(tester, [201, 202]);
      await enableAlignment(tester);

      await tester.enterText(find.byKey(const Key('dm-align-total')), '24:00');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      expect(store.attempts, greaterThan(0));
      expect(tester.takeException(), isNull);
      // 24:00 / 2 个分 P = 12:00。
      expect(fieldText(tester, const Key('dm-merge-part-offset-202')), '720');

      // 合并仍然发起请求，并使用写回的独立偏移。
      await tester.ensureVisible(find.byKey(const Key('dm-merge-confirm')));
      await tester.tap(find.byKey(const Key('dm-merge-confirm')));
      await tester.pump();
      expect(segments.cids, [201]);

      segments.completeAll([elem()]);
      await tester.pump();
      segments.completeAll([elem(id: 2)]);
      await tester.pumpAndSettle();

      // 写回的是毫秒偏移：0 与 12 分钟。
      expect(controller.sources.map((source) => source.offsetMs), [0, 720000]);
    });

    testWidgets('a source switch inside the debounce still saves the old bv', (
      tester,
    ) async {
      // 检视意见 §29.4 第 1 条：350ms 内切换来源不得丢掉旧 BV 的这次输入。
      details.videos[otherBvid] = sourceVideo(
        bvid: otherBvid,
        pages: [
          sourcePart(cid: 301, page: 1, duration: 600),
          sourcePart(cid: 302, page: 2, duration: 600),
        ],
      );
      final store = MemoryPartAlignmentStore();
      await pumpPanel(
        tester,
        controller: controller,
        size: alignmentSize,
        alignmentStore: store,
      );
      await openDetail(tester);
      await selectParts(tester, [202]);
      await enableAlignment(tester);

      await tester.enterText(find.byKey(const Key('dm-align-total')), '24:00');
      await tester.pump(const Duration(milliseconds: 100));
      expect(store.writeCount, 0, reason: '去抖未到点');

      // 去抖到点前切换来源：旧来源这一刻的输入必须写回旧 BV。
      await tester.enterText(
        find.byKey(const Key('dm-merge-input')),
        otherBvid,
      );
      await tester.tap(find.byKey(const Key('dm-merge-search')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(store.entries[sourceBvid]?.totalLength, '24:00');
      expect(store.entries[otherBvid], isNull, reason: '新来源没有输入');
    });
  });
}

class _ThrowingAlignmentStore implements PartAlignmentStore {
  int attempts = 0;

  @override
  PartAlignmentDraft? read(String bvid) => null;

  @override
  Future<void> write(String bvid, PartAlignmentDraft draft) {
    attempts++;
    return Future<void>.error(StateError('storage unavailable'));
  }
}
