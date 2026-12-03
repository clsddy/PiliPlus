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

const SourcePartInfo _manualPart = SourcePartInfo(
  bvid: 'BV1source',
  cid: 200,
  page: 1,
  partTitle: 'P1',
  durationSeconds: 300,
  durationOrigin: DurationOrigin.part,
  videoTitle: '来源视频',
  validated: true,
);

/// 让应用级写入队列（fire-and-forget）跑完，再断言存储内容。
Future<void> _settleWrites() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

/// 会话里第二个来源的手动加载入口（用于“手动加回来又移除”的组合）。
const SourcePartInfo _manualPart300 = SourcePartInfo(
  bvid: 'BV1other',
  cid: 300,
  page: 1,
  partTitle: 'P1',
  durationSeconds: 300,
  durationOrigin: DurationOrigin.part,
  videoTitle: '来源视频2',
  validated: true,
);

/// 宿主装配会抛错的播放宿主，用于验证单来源异常被隔离。
///
/// 只对 [failFor] 抛错、其余来源正常装配，才能证明“失败隔离”而不是“全部失败”。
class _ThrowingHost implements DanmakuPlaybackHost {
  _ThrowingHost(this.danmakuCid);

  @override
  final int danmakuCid;

  /// 只让这一条来源装配失败，其余来源正常装配。
  final String failFor = 'BV1source:200';

  final List<String> attached = [];

  @override
  void updateTargetDuration(int? durationMs) {}

  @override
  Future<bool> attachExternalSource({
    required DanmakuSource source,
    required SourceLoadSnapshot snapshot,
  }) async {
    attached.add(source.sourceId);
    if (source.sourceId == failFor) throw StateError('host exploded');
    return true;
  }

  @override
  Future<bool> rebuildExternalSource(String sourceId) async => false;

  @override
  void detachExternalSource(String sourceId) {}

  @override
  void detachAllExternalSources() {}
}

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

  /// 通过存储自身的读链同步取回目标会话的来源 CID。
  ///
  /// 落盘是 fire-and-forget，断言存储前必须等应用级写入队列；
  /// 这里用 `readLatest` 而不是墙钟 sleep，避免 20ms 窗口带来的假阴性。
  Future<List<int>> storedCids({int cid = _targetCid}) async {
    final session = await store.readLatest(
      DanmakuTarget(cid: cid, bvid: _targetBvid),
    );
    return session?.sources.map((source) => source.cid).toList() ??
        const <int>[];
  }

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

    test(
      'a half-finished restore never truncates the stored session',
      () async {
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
        expect(server.cids, [200]);

        // 只恢复完第一个来源，300/400 仍在下载：此时落盘不得只写回前缀。
        server.complete(0, [_elem()]);
        await pumpEventQueue();
        await _settleWrites();

        expect(
          sink.sessions['$_targetBvid:$_targetCid']!.sources.map(
            (source) => source.cid,
          ),
          [200, 300, 400],
          reason: '恢复中途落盘必须保留尚未恢复的配置',
        );

        // 模拟用户此刻退出应用后重进：整本配置仍在，三个来源都能恢复。
        // 旧控制器已经发出、尚未返回的 300 随 dispose 作废，不再参与断言。
        controller.dispose();
        final reopened = build();
        addTearDown(reopened.dispose);
        await pumpEventQueue();
        expect(server.cids, [200, 300, 200]);

        server.complete(2, [_elem(id: 2)]);
        await pumpEventQueue();
        expect(server.cids, [200, 300, 200, 300]);
        server.complete(3, [_elem(id: 3)]);
        await pumpEventQueue();
        expect(server.cids, [200, 300, 200, 300, 400]);
        server.complete(4, [_elem(id: 4)]);
        await reopened.restoreFuture;

        expect(reopened.sources.map((source) => source.cid), [200, 300, 400]);
      },
    );

    test('clearing sources stops the rest of the restore', () async {
      await store.save(
        _session(
          sources: [
            _savedSource(cid: 200),
            _savedSource(bvid: 'BV1other', cid: 300),
          ],
        ),
      );

      final controller = build();
      addTearDown(controller.dispose);
      await pumpEventQueue();
      expect(server.cids, [200]);

      // 200 仍在加载时清空：剩余来源不得再被恢复，也不得被重新加回来。
      controller.clearSources();
      server.complete(0, [_elem()]);
      await controller.restoreFuture;
      await _settleWrites();

      expect(server.cids, [200], reason: '清空后不得再请求下一个来源');
      expect(controller.sources, isEmpty);
      expect(controller.snapshotOf('BV1source:200'), isNull);
      expect(
        sink.sessions.containsKey('$_targetBvid:$_targetCid'),
        isFalse,
        reason: '清空等价于删除该目标会话',
      );
    });

    test(
      'a manual re-add after clear is not clobbered by the stale restore',
      () async {
        await store.save(
          _session(
            sources: [
              _savedSource(cid: 200),
              _savedSource(bvid: 'BV1other', cid: 300),
            ],
          ),
        );

        final controller = build();
        addTearDown(controller.dispose);
        await pumpEventQueue();
        expect(server.cids, [200]);

        controller.clearSources();
        final manual = controller.addSource(_manualPart);
        await pumpEventQueue();
        expect(server.cids, [200, 200]);

        // 旧恢复请求迟到：不得把重新添加的来源改回 cancelled。
        server.complete(0, [_elem(id: 1)]);
        await pumpEventQueue();
        await controller.restoreFuture;
        expect(
          controller.sourceByCid(200)!.progress.status,
          DanmakuSourceStatus.loading,
        );

        server.complete(1, [_elem(id: 2)]);
        await manual;

        expect(controller.sourceByCid(200)!.progress.isReady, isTrue);
        expect(controller.sources, hasLength(1), reason: '被清掉的 300 不得回来');
        expect(server.cids, [200, 200]);
      },
    );

    test(
      'a reopen right after an unfinished save reads the latest config',
      () async {
        await store.save(_session(sources: [_savedSource(cid: 200)]));
        await _settleWrites();

        // 之后的落盘全部被 gate 挡住：读快照与读队列会出现差异。
        final gate = Completer<void>();
        sink.beforeWrite = () => gate.future;

        final first = build();
        addTearDown(first.dispose);
        await pumpEventQueue();
        server.complete(0, [_elem()]);
        await first.restoreFuture;
        await pumpEventQueue();

        // 偏移修改已入队但未落盘：底层快照仍是 0。
        final offsetWrite = first.applyOffset('BV1source:200', 2000);
        await pumpEventQueue();
        expect(
          sink.sessions['$_targetBvid:$_targetCid']!.sources.single.offsetMs,
          0,
          reason: '写入被挡在队列里',
        );

        // 立刻退出再重进：恢复必须等队列，而不是读到旧偏移。
        first.dispose();
        final reopened = build();
        addTearDown(reopened.dispose);
        await pumpEventQueue();
        expect(server.cids, [200], reason: '恢复在等写入队列，尚未发请求');

        sink.beforeWrite = null;
        gate.complete();
        await pumpEventQueue();
        expect(server.cids, [200, 200], reason: '读到的必须是刚落盘的最新配置');

        server.complete(1, [_elem(id: 2)]);
        await reopened.restoreFuture;
        await offsetWrite;

        expect(reopened.sources.single.cid, 200);
        expect(reopened.sources.single.offsetMs, 2000, reason: '偏移不得回退');
        expect(reopened.sources.single.progress.isReady, isTrue);
      },
    );

    test(
      'an old restore round never clears the new round pending list',
      () async {
        await store.save(
          _session(
            sources: [
              _savedSource(cid: 200),
              _savedSource(bvid: 'BV1other', cid: 300),
            ],
          ),
        );
        await store.save(
          _session(
            cid: _nextTargetCid,
            sources: [
              _savedSource(bvid: 'BV1four', cid: 400),
              _savedSource(bvid: 'BV1five', cid: 500),
            ],
          ),
        );

        final controller = build();
        addTearDown(controller.dispose);
        await pumpEventQueue();
        expect(server.cids, [200], reason: '旧目标只恢复了第一条');

        // 旧一轮的 200 还挂在网络上时切换目标：新一轮立刻开始 400。
        controller.switchTarget(
          const DanmakuTarget(cid: _nextTargetCid, bvid: _targetBvid),
        );
        await pumpEventQueue();
        expect(server.cids, [200, 400]);

        // 旧一轮此刻才返回：它的 finally 只许清理自己那一轮的 pending，
        // 不得把新一轮尚未开始的 500 一起抹掉。
        server.complete(0, [_elem()]);
        await pumpEventQueue();

        // 新一轮 400 就绪时落盘：必须同时包含尚未开始的 500。
        server.complete(1, [_elem(id: 2)]);
        await pumpEventQueue();
        expect(
          await storedCids(cid: _nextTargetCid),
          [400, 500],
          reason: '旧轮 finally 不得清空新一轮的 _restorePending',
        );

        server.complete(2, [_elem(id: 3)]);
        await controller.restoreFuture;

        expect(controller.sources.map((source) => source.cid), [400, 500]);
        expect(await storedCids(cid: _nextTargetCid), [400, 500]);
      },
    );

    test(
      'removing a pending source keeps it out of the rest of the restore',
      () async {
        await store.save(
          _session(
            sources: [
              _savedSource(cid: 200),
              _savedSource(bvid: 'BV1other', cid: 300),
            ],
          ),
        );

        final controller = build();
        addTearDown(controller.dispose);
        await pumpEventQueue();
        expect(server.cids, [200]);

        // 用户手动把仍在 pending 里的 300 加回来，随后又移除它。
        final manual = controller.addSource(_manualPart300);
        await pumpEventQueue();
        expect(server.cids, [200, 300]);
        controller.removeSource('BV1other:300');
        expect(controller.sourceByCid(300), isNull);

        // 手动添加的请求回来：来源已被移除，结果按取消丢弃。
        server.complete(1, [_elem(id: 2)]);
        await pumpEventQueue();
        await manual;
        expect(controller.sourceByCid(300), isNull);

        // 旧一轮 200 完成后不得再次请求或复活 300。
        // 断言放在请求序列上而不是 await restoreFuture：回退时会直接以
        // “多出一次 300 请求”失败，而不是等到超时（§33.13 建议 4）。
        server.complete(0, [_elem()]);
        await pumpEventQueue();

        expect(server.cids, [200, 300], reason: '被移除的来源不得被恢复重新请求');
        expect(controller.sources.map((source) => source.cid), [200]);
        expect(await storedCids(), [200], reason: '存储中也不得留下 300');
      },
    );

    test('a throwing host only fails its own source', () async {
      await store.save(
        _session(
          sources: [
            _savedSource(cid: 200),
            _savedSource(bvid: 'BV1other', cid: 300),
          ],
        ),
      );

      final host = _ThrowingHost(_targetCid);
      final controller = build();
      addTearDown(controller.dispose);
      controller.attachPlayback(host);
      await pumpEventQueue();
      expect(server.cids, [200]);

      server.complete(0, [_elem()]);
      await pumpEventQueue();
      // 宿主抛错后恢复必须继续：300 仍要请求并最终就绪，restoreFuture 不携带异常。
      expect(server.cids, [200, 300]);
      server.complete(1, [_elem(id: 2)]);
      await controller.restoreFuture;

      expect(host.attached, ['BV1source:200', 'BV1other:300']);
      expect(controller.sourceByCid(300)!.progress.isReady, isTrue);
      expect(controller.sourceByCid(200)!.progress.isFailed, isTrue);
      expect(await storedCids(), [200, 300], reason: '两条配置都保留');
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
