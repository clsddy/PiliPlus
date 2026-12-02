import 'dart:async';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/pages/danmaku/controller.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/controller.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'panel_harness.dart';

const _sourceA = '$sourceBvid:201';
const _sourceB = '$otherBvid:202';

class _NativeLoader {
  final List<(int, int)> requests = <(int, int)>[];
  final List<Completer<LoadingState<DmSegMobileReply>>> pending =
      <Completer<LoadingState<DmSegMobileReply>>>[];

  Future<LoadingState<DmSegMobileReply>> call({
    required int cid,
    required int segmentIndex,
  }) {
    requests.add((cid, segmentIndex));
    final completer = Completer<LoadingState<DmSegMobileReply>>();
    pending.add(completer);
    return completer.future;
  }

  void complete(int index, List<DanmakuElem> elems) {
    if (pending[index].isCompleted) return;
    pending[index].complete(Success(DmSegMobileReply(elems: elems)));
  }
}

/// 面板拿不到也不会去碰的播放状态；用于断言管理操作不改变播放位置与暂停态。
class _PlayerState {
  int positionMs = 42000;
  bool paused = true;
  int pauseCalls = 0;
  int seekCalls = 0;

  void pause() {
    paused = true;
    pauseCalls++;
  }

  void seek(int ms) {
    positionMs = ms;
    seekCalls++;
  }
}

SourcePartInfo _partInfo({
  required String bvid,
  required int cid,
  required String title,
  int duration = 300,
}) => SourcePartInfo(
  bvid: bvid,
  cid: cid,
  page: 1,
  partTitle: 'P1',
  durationSeconds: duration,
  durationOrigin: DurationOrigin.part,
  videoTitle: title,
  validated: true,
);

void main() {
  late SegmentServer segments;
  late DanmakuMergeController controller;
  late PlDanmakuController host;
  late _NativeLoader nativeLoader;
  late _PlayerState player;
  late List<List<DanmakuSource>> emitted;

  setUp(() async {
    segments = SegmentServer();
    controller = buildController(segments: segments);
    player = _PlayerState();
    emitted = <List<DanmakuSource>>[];
    nativeLoader = _NativeLoader();
    host = PlDanmakuController(
      cid: targetCid,
      settings: DanmakuPlaybackSettings(
        mergeDanmaku: false,
        isLogin: false,
        midHash: 'me',
        filters: RuleFilter.empty,
        onDisabledByUp: (_) {},
      ),
      segmentLoader: nativeLoader.call,
    );
    controller.attachPlayback(host);

    // 原生弹幕：一个分段一条。
    host.getCurrentDanmaku(1000);
    nativeLoader.complete(0, [elem(progress: 1000, content: '原生')]);
    await pumpEventQueue();
  });

  tearDown(() {
    controller.dispose();
    host.dispose();
  });

  Future<void> addTwoSources() async {
    final a = controller.addSource(
      _partInfo(bvid: sourceBvid, cid: 201, title: '来源 A'),
    );
    segments.complete(0, [
      elem(id: 11, progress: 1000, content: 'a1'),
      elem(id: 12, progress: 2000, content: 'a2'),
    ]);
    await a;

    final b = controller.addSource(
      _partInfo(bvid: otherBvid, cid: 202, title: '来源 B'),
    );
    segments.complete(1, [elem(id: 21, progress: 1000, content: 'b1')]);
    await b;
  }

  Future<void> openMergedView(WidgetTester tester) async {
    await tester.tap(find.text('已合并'));
    await tester.pumpAndSettle();
  }

  group('4.4 merged view management', () {
    testWidgets('two external sources plus native data stay isolated', (
      tester,
    ) async {
      await addTwoSources();
      expect(host.nativeDanmakuCount, 1);
      expect(host.externalDanmakuCount(_sourceA), 2);
      expect(host.externalDanmakuCount(_sourceB), 1);

      final nativeBucket = host.nativeBucketAt(1000);
      final bucketA = host.externalBucketAt(_sourceA, 1000);
      final bucketB = host.externalBucketAt(_sourceB, 1000);

      await pumpPanel(
        tester,
        controller: controller,
        onSourcesChanged: emitted.add,
      );
      await openMergedView(tester);

      expect(find.byKey(const Key('dm-merge-summary')), findsOneWidget);
      expect(find.textContaining('已合并 2 个来源'), findsOneWidget);
      expect(find.textContaining('3 条弹幕'), findsOneWidget);
      expect(
        find.byKey(const Key('dm-merge-source-$_sourceA')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('dm-merge-source-$_sourceB')),
        findsOneWidget,
      );

      // ---- 修改 A 的偏移：只重建 A，原生与 B 不变，播放状态不变。
      await tester.enterText(
        find.byKey(const Key('dm-merge-offset-$_sourceA')),
        '5',
      );
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump();

      expect(controller.sources.first.offsetMs, 5000);
      expect(host.externalBucketAt(_sourceA, 1000), isNull);
      expect(host.externalBucketAt(_sourceA, 6000)!.single.progress, 6000);
      expect(
        identical(host.externalBucketAt(_sourceB, 1000), bucketB),
        isTrue,
        reason: '另一个来源的数据不得被重建',
      );
      expect(host.externalDanmakuCount(_sourceB), 1);
      expect(host.nativeDanmakuCount, 1);
      expect(identical(host.nativeBucketAt(1000), nativeBucket), isTrue);
      expect(player.positionMs, 42000);
      expect(player.paused, isTrue);
      expect(player.pauseCalls, 0);
      expect(player.seekCalls, 0);
      // 持久化 seam 被同步触发，且只带元数据。
      expect(emitted, isNotEmpty);
      final last = emitted.last;
      expect(last.map((s) => s.sourceId), containsAll([_sourceA, _sourceB]));
      for (final source in last) {
        final json = source.toJson();
        expect(json.containsKey('rawSegments'), isFalse);
        expect(json.containsKey('elems'), isFalse);
        expect(json.containsKey('content'), isFalse);
      }

      // ---- 单独移除 B：只影响 B。
      await tester.tap(find.byKey(const Key('dm-merge-remove-$_sourceB')));
      await tester.pumpAndSettle();

      expect(controller.sources.map((s) => s.sourceId), [_sourceA]);
      expect(host.externalSourceIds, isNot(contains(_sourceB)));
      expect(host.externalDanmakuCount(_sourceB), 0);
      expect(host.externalDanmakuCount(_sourceA), 2);
      expect(host.nativeDanmakuCount, 1);
      expect(identical(host.nativeBucketAt(1000), nativeBucket), isTrue);
      expect(player.positionMs, 42000);
      expect(player.paused, isTrue);
      expect(emitted.last.map((s) => s.sourceId), [_sourceA]);

      // ---- 面板关闭/重建不重复下载。
      final requestsBefore = segments.calls.length;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await pumpPanel(
        tester,
        controller: controller,
        onSourcesChanged: emitted.add,
      );
      await openMergedView(tester);
      expect(segments.calls, hasLength(requestsBefore));
      expect(controller.sources, hasLength(1));

      // ---- 清空：需要确认，清空后原生弹幕仍在。
      await tester.tap(find.byKey(const Key('dm-merge-clear')));
      await tester.pumpAndSettle();
      expect(find.text('清空全部来源'), findsOneWidget);
      await tester.tap(find.byKey(const Key('dm-merge-clear-confirm')));
      await tester.pumpAndSettle();

      expect(controller.sources, isEmpty);
      expect(host.externalDanmakuCount(_sourceA), 0);
      expect(host.externalDanmakuCount(_sourceB), 0);
      expect(host.externalSourceIds, isEmpty);
      expect(host.nativeDanmakuCount, 1);
      expect(identical(host.nativeBucketAt(1000), nativeBucket), isTrue);
      expect(player.positionMs, 42000);
      expect(player.paused, isTrue);
      expect(emitted.last, isEmpty);

      // 清空后已合并视图回到空状态。
      expect(find.text('还没有合并任何来源'), findsOneWidget);
      expect(bucketA, isNotNull);
    });

    testWidgets('cancelling the clear dialog keeps every source', (
      tester,
    ) async {
      await addTwoSources();
      await pumpPanel(tester, controller: controller);
      await openMergedView(tester);

      await tester.tap(find.byKey(const Key('dm-merge-clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      expect(controller.sources, hasLength(2));
      expect(host.externalDanmakuCount(_sourceA), 2);
      expect(host.externalDanmakuCount(_sourceB), 1);
      expect(host.nativeDanmakuCount, 1);
    });

    testWidgets('renaming the offset direction only affects that source', (
      tester,
    ) async {
      await addTwoSources();
      await pumpPanel(tester, controller: controller);
      await openMergedView(tester);

      // 推迟 → 提前，5 秒。
      await tester.enterText(
        find.byKey(const Key('dm-merge-offset-$_sourceA')),
        '5',
      );
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump();
      expect(controller.sources.first.offsetMs, 5000);

      await tester.tap(find.byKey(const Key('dm-merge-direction-$_sourceA')));
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump();

      expect(controller.sources.first.offsetMs, -5000);
      // 原始时间 1000 提前 5 秒后落负，被排除；2000 → 落负，也被排除。
      expect(host.externalDanmakuCount(_sourceA), 0);
      expect(host.externalDanmakuCount(_sourceB), 1);
      expect(host.nativeDanmakuCount, 1);
    });

    testWidgets(
      'a stale offset timer cannot touch a source re-added after clear',
      (
        tester,
      ) async {
        await addTwoSources();
        await pumpPanel(tester, controller: controller);
        await openMergedView(tester);

        // 排队一个 300ms 去抖定时器，但在触发前清空。
        await tester.enterText(
          find.byKey(const Key('dm-merge-offset-$_sourceA')),
          '7',
        );
        await tester.pump();

        await tester.tap(find.byKey(const Key('dm-merge-clear')));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.byKey(const Key('dm-merge-clear-confirm')));
        await tester.pump();
        expect(controller.sources, isEmpty);
        expect(host.externalSourceIds, isEmpty);

        // 清空后立刻重新加入同一 CID（偏移 0）：旧定时器若没被取消，
        // 300ms 到点会把 7 秒偏移套到新加入的来源上。
        final readd = controller.addSource(
          _partInfo(bvid: sourceBvid, cid: 201, title: '来源 A'),
        );
        segments.complete(segments.pending.length - 1, [
          elem(id: 11, progress: 1000),
        ]);
        await readd;
        expect(controller.sources.single.offsetMs, 0);

        await tester.pump(const Duration(milliseconds: 400));

        expect(
          controller.sources.single.offsetMs,
          0,
          reason: '清空时必须取消待触发的偏移定时器',
        );
        expect(host.externalBucketAt(_sourceA, 1000), isNotNull);
        expect(host.externalBucketAt(_sourceA, 8000), isNull);
      },
    );
  });
}
