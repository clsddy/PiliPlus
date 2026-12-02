import 'dart:async';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/pages/danmaku/controller.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/controller.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/repository.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/session_store.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'panel_harness.dart';

/// 任务 6.2：目标创建时恢复一轮配置并重新下载，原生加载不被阻塞，
/// 失败只允许手动或下次进入再恢复，恢复结果必须过 generation 门禁。
const _targetBvid = 'BV1target0001';
const _targetCid = 100;
const _nextTargetCid = 101;

DanmakuElem _elem({int id = 1}) => DanmakuElem(
  id: Int64(id),
  progress: 1000,
  content: 'dm',
  mode: 1,
  midHash: 'u1',
  weight: 5,
);

DanmakuSource _savedSource({
  String bvid = 'BV1source',
  int cid = 200,
  int offsetMs = 0,
  int? durationSeconds = 300,
}) => DanmakuSource(
  bvid: bvid,
  cid: cid,
  title: '来源视频',
  partTitle: 'P1',
  partPage: 1,
  author: 'UP',
  durationSeconds: durationSeconds,
  offsetMs: offsetMs,
);

DanmakuTargetSession _session({
  int cid = _targetCid,
  String bvid = _targetBvid,
  required List<DanmakuSource> sources,
}) => DanmakuTargetSession(
  targetCid: cid,
  targetBvid: bvid,
  updatedAtMs: DateTime.now().millisecondsSinceEpoch,
  sources: sources,
);

class _SegmentServer {
  final List<({int cid, int segment})> calls = [];
  final List<Completer<LoadingState<DmSegMobileReply>>> pending = [];

  List<int> get cids => calls.map((call) => call.cid).toList();

  Future<LoadingState<DmSegMobileReply>> call({
    required int cid,
    required int segmentIndex,
    CancelToken? cancelToken,
  }) {
    calls.add((cid: cid, segment: segmentIndex));
    final completer = Completer<LoadingState<DmSegMobileReply>>();
    pending.add(completer);
    return completer.future;
  }

  void complete(int index, List<DanmakuElem> elems) {
    if (pending[index].isCompleted) return;
    pending[index].complete(Success(DmSegMobileReply(elems: elems)));
  }

  void fail(int index, String message) {
    if (pending[index].isCompleted) return;
    pending[index].complete(Error(message));
  }
}

class _Settings {
  RuleFilter ruleFilter = RuleFilter.empty();

  DanmakuPlaybackSettings get value => DanmakuPlaybackSettings(
    mergeDanmaku: false,
    isLogin: false,
    midHash: 'me',
    filters: () => ruleFilter,
    onDisabledByUp: (_) {},
  );
}

void main() {
  late MemoryDanmakuSessionSink sink;
  late DanmakuSessionStore store;
  late _SegmentServer server;

  setUp(() {
    sink = MemoryDanmakuSessionSink();
    store = DanmakuSessionStore(sink: sink);
    server = _SegmentServer();
  });

  DanmakuMergeController build({
    int cid = _targetCid,
    String bvid = _targetBvid,
    DanmakuSessionStore? sessionStore,
  }) => DanmakuMergeController(
    initialTarget: DanmakuTarget(cid: cid, bvid: bvid, durationMs: 600000),
    repository: DanmakuMergeRepository(segmentLoader: server.call),
    sessionStore: sessionStore ?? store,
  );

  group('6.2 automatic restore on target creation', () {
    test('the same target restores its sources and offsets', () async {
      await store.save(
        _session(
          sources: [
            _savedSource(cid: 200, offsetMs: 2000),
            _savedSource(bvid: 'BV1other', cid: 300, offsetMs: -1000),
          ],
        ),
      );

      final controller = build();
      addTearDown(controller.dispose);
      await pumpEventQueue();

      // 重新下载：按来源 CID 顺序请求，不重新解析视频详情。
      expect(server.cids, [200]);

      server.complete(0, [_elem()]);
      await pumpEventQueue();
      expect(server.cids, [200, 300]);
      server.complete(1, [_elem(id: 2)]);
      await controller.restoreFuture;

      expect(controller.sources, hasLength(2));
      expect(controller.sources.first.offsetMs, 2000);
      expect(controller.sources.last.offsetMs, -1000);
      expect(controller.sources.every((item) => item.progress.isReady), isTrue);
    });

    test(
      'switching to another part of the same bv restores only its own session',
      () async {
        await store.save(_session(sources: [_savedSource(cid: 200)]));
        await store.save(
          _session(
            cid: _nextTargetCid,
            sources: [_savedSource(bvid: 'BV1other', cid: 300)],
          ),
        );

        final controller = build();
        addTearDown(controller.dispose);
        await pumpEventQueue();
        expect(server.cids, [200]);

        server.complete(0, [_elem()]);
        await controller.restoreFuture;
        expect(controller.sources.single.cid, 200);

        controller.switchTarget(
          const DanmakuTarget(cid: _nextTargetCid, bvid: _targetBvid),
        );
        await pumpEventQueue();

        // 新分 P 只请求自己的来源，不套用上一个 CID 的集合。
        expect(server.cids, [200, 300]);
        expect(controller.sources.single.cid, 300);
        expect(controller.sourceByCid(200), isNull);
      },
    );

    test('a target without a session makes no request at all', () async {
      final controller = build(cid: 999, bvid: 'BV1empty');
      addTearDown(controller.dispose);
      await pumpEventQueue();

      expect(server.calls, isEmpty);
      expect(controller.sources, isEmpty);
    });

    test('a partially failed restore isolates the failing source', () async {
      await store.save(
        _session(
          sources: [
            _savedSource(cid: 200),
            _savedSource(bvid: 'BV1other', cid: 300),
            _savedSource(bvid: 'BV1third', cid: 400),
          ],
        ),
      );

      final controller = build();
      addTearDown(controller.dispose);
      await pumpEventQueue();

      server.complete(0, [_elem()]);
      await pumpEventQueue();
      server.fail(1, '网络错误');
      await pumpEventQueue();
      server.complete(2, [_elem(id: 3)]);
      await controller.restoreFuture;

      expect(controller.sources, hasLength(3));
      expect(controller.sourceByCid(200)!.progress.isReady, isTrue);
      expect(controller.sourceByCid(300)!.progress.isFailed, isTrue);
      expect(controller.sourceByCid(400)!.progress.isReady, isTrue);
      // 失败配置保留，供手动重试或下次进入再恢复（写入是异步的，先等队列）。
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sink.sessions['$_targetBvid:$_targetCid']!.sources, hasLength(3));
    });

    test('a failed restore never retries on a timer', () async {
      await store.save(_session(sources: [_savedSource(cid: 200)]));

      final controller = build();
      addTearDown(controller.dispose);
      await pumpEventQueue();

      server.fail(0, '网络错误');
      await controller.restoreFuture;
      final callsAfterFailure = server.calls.length;

      // 退后台/断网都不产生无界重试：没有任何定时任务再次发请求。
      await Future<void>.delayed(const Duration(milliseconds: 300));

      expect(server.calls, hasLength(callsAfterFailure));
      expect(controller.sources.single.progress.isFailed, isTrue);

      // 手动重试仍然是显式动作，会重新请求同一来源。
      final retry = controller.addSource(
        const SourcePartInfo(
          bvid: 'BV1source',
          cid: 200,
          page: 1,
          partTitle: 'P1',
          durationSeconds: 300,
          durationOrigin: DurationOrigin.part,
          videoTitle: '来源视频',
          validated: true,
        ),
      );
      await pumpEventQueue();
      expect(server.calls, hasLength(callsAfterFailure + 1));
      server.complete(server.pending.length - 1, [_elem(id: 9)]);
      await retry;
      expect(controller.sourceByCid(200)!.progress.isReady, isTrue);
    });

    test('a restore result is dropped when the target switched', () async {
      await store.save(_session(sources: [_savedSource(cid: 200)]));

      final controller = build();
      addTearDown(controller.dispose);
      await pumpEventQueue();
      expect(server.cids, [200]);

      controller.switchTarget(
        const DanmakuTarget(cid: _nextTargetCid, bvid: _targetBvid),
      );
      // 迟到的旧结果仍然可以完成，但必须被 generation 门禁丢弃。
      server.complete(0, [_elem()]);
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(controller.generation, 1);
      expect(controller.sources, isEmpty);
      expect(controller.snapshotOf('BV1source:200'), isNull);
      expect(server.cids, [200], reason: '新目标没有会话，不发新请求');
    });

    test('native danmaku loading is not blocked by the restore', () async {
      await store.save(_session(sources: [_savedSource(cid: 200)]));

      final settings = _Settings();
      final host = PlDanmakuController(
        cid: _targetCid,
        settings: settings.value,
        segmentLoader: ({required cid, required segmentIndex}) async =>
            Success(DmSegMobileReply()),
      );
      addTearDown(host.dispose);

      final controller = build();
      addTearDown(controller.dispose);
      controller.attachPlayback(host);
      await pumpEventQueue();

      // 恢复仍在等网络：来源处于 loading，而原生弹幕已经可以入库。
      expect(
        controller.sources.single.progress.status,
        DanmakuSourceStatus.loading,
      );
      host.handleDanmaku([_elem(id: 77)]);
      expect(host.nativeDanmakuCount, 1);

      server.complete(0, [_elem(id: 78)]);
      await controller.restoreFuture;

      expect(host.nativeDanmakuCount, 1, reason: '原生桶不受外部来源影响');
      expect(host.externalDanmakuCount('BV1source:200'), 1);
    });

    testWidgets('the panel shows sources restored in the background', (
      tester,
    ) async {
      // 直接预置存储内容：widget 测试的 fake async 区里不等待写入队列，
      // 避免“等待根 zone 完成过的静态写入链”造成挂起。
      final seeded = DanmakuSessionStore(
        sink: MemoryDanmakuSessionSink({
          '$_targetBvid:$_targetCid': _session(
            sources: [_savedSource(cid: 200)],
          ),
        }),
      );

      final controller = build(sessionStore: seeded);
      addTearDown(controller.dispose);
      await pumpPanel(tester, controller: controller);

      // 恢复与面板并行：面板打开时来源处于加载中，恢复完成后自动变为已就绪，
      // 说明面板订阅了控制器侧来源变化（此前它不订阅，恢复结果不可见）。
      // 加载卡片带无限进度动画，只能用固定时长 pump，不能 pumpAndSettle。
      await tester.tap(find.text('已合并'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.byKey(const Key('dm-merge-source-BV1source:200')),
        findsOneWidget,
      );
      expect(find.text('已就绪'), findsNothing);

      server.complete(0, [_elem()]);
      await controller.restoreFuture;
      await tester.pump();

      expect(find.text('已就绪'), findsOneWidget);
    });
  });
}
