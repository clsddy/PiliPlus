import 'dart:async';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/pages/danmaku/controller.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/controller.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/repository.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';

DanmakuElem elem({int id = 1, int progress = 0, String content = 'dm'}) =>
    DanmakuElem(
      id: Int64(id),
      progress: progress,
      content: content,
      mode: 1,
      midHash: 'u1',
      weight: 5,
    );

SourcePartInfo part({
  String bvid = 'BV1source',
  int cid = 200,
  int durationSeconds = 300,
  int page = 1,
}) => SourcePartInfo(
  bvid: bvid,
  cid: cid,
  page: page,
  partTitle: 'P$page',
  durationSeconds: durationSeconds,
  durationOrigin: DurationOrigin.part,
  videoTitle: 'source video',
  validated: true,
);

/// 按调用顺序记录每个分段请求，允许测试决定何时完成。
class _SegmentServer {
  final List<int> requestedCids = [];
  final List<Completer<LoadingState<DmSegMobileReply>>> pending = [];

  Future<LoadingState<DmSegMobileReply>> call({
    required int cid,
    required int segmentIndex,
    CancelToken? cancelToken,
  }) {
    requestedCids.add(cid);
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

  void completeAll(List<DanmakuElem> elems) {
    for (var i = 0; i < pending.length; i++) {
      complete(i, elems);
    }
  }
}

class _FakeHost implements DanmakuPlaybackHost {
  _FakeHost(this.danmakuCid);

  @override
  final int danmakuCid;

  final List<String> attached = [];
  final List<String> rebuilt = [];
  final List<String> detached = [];
  int detachAllCount = 0;
  int? durationMs;
  DanmakuSource? lastSource;
  SourceLoadSnapshot? lastSnapshot;

  @override
  void updateTargetDuration(int? durationMs) => this.durationMs = durationMs;

  @override
  Future<bool> attachExternalSource({
    required DanmakuSource source,
    required SourceLoadSnapshot snapshot,
  }) async {
    attached.add(source.sourceId);
    lastSource = source;
    lastSnapshot = snapshot;
    return true;
  }

  @override
  Future<bool> rebuildExternalSource(String sourceId) async {
    rebuilt.add(sourceId);
    return true;
  }

  @override
  void detachExternalSource(String sourceId) => detached.add(sourceId);

  @override
  void detachAllExternalSources() => detachAllCount++;
}

class _MutableSettings {
  RuleFilter ruleFilter = RuleFilter.empty();

  DanmakuPlaybackSettings get value => DanmakuPlaybackSettings(
    mergeDanmaku: false,
    isLogin: false,
    midHash: 'me',
    filters: () => ruleFilter,
    onDisabledByUp: (_) {},
  );
}

PlDanmakuController _realHost(
  int cid,
  _MutableSettings settings, {
  _SegmentServer? server,
}) => PlDanmakuController(
  cid: cid,
  settings: settings.value,
  segmentLoader:
      server?.call ??
      ({required cid, required segmentIndex}) async =>
          Success(DmSegMobileReply()),
);

void main() {
  late _SegmentServer server;
  late DanmakuMergeController controller;

  DanmakuMergeController buildController({int cid = 100, String? bvid}) {
    return DanmakuMergeController(
      initialTarget: DanmakuTarget(cid: cid, bvid: bvid, durationMs: 600000),
      repository: DanmakuMergeRepository(segmentLoader: server.call),
    );
  }

  setUp(() {
    server = _SegmentServer();
    controller = buildController();
  });

  tearDown(() => controller.dispose());

  group('3.5 target, revision and host lifecycle', () {
    test('the target cid is rejected as a source', () async {
      final outcome = await controller.addSource(part(cid: 100));

      expect(outcome.success, isFalse);
      expect(outcome.isFailure, isTrue);
      expect(outcome.error, contains('当前视频'));
      expect(server.requestedCids, isEmpty);
      expect(controller.sources, isEmpty);
    });

    test('a ready source commits, attaches and keeps its offset', () async {
      final host = _FakeHost(100);
      controller.attachPlayback(host);

      final add = controller.addSource(part(cid: 200), offsetMs: 1000);
      await pumpEventQueue();
      server.complete(0, [elem(id: 1)]);
      final outcome = await add;

      expect(outcome.success, isTrue);
      expect(outcome.snapshot!.cid, 200);
      expect(controller.snapshotOf('BV1source:200'), isNotNull);
      expect(controller.sources.single.progress.isReady, isTrue);
      expect(host.attached, ['BV1source:200']);
      expect(host.lastSource!.offsetMs, 1000);
      expect(host.lastSnapshot!.loadedCount, 1);
    });

    test('an older refresh response cannot overwrite the newer one', () async {
      final host = _FakeHost(100);
      controller.attachPlayback(host);

      final first = controller.addSource(part(cid: 200));
      await pumpEventQueue();
      expect(server.requestedCids, [200]);

      final second = controller.addSource(part(cid: 200));
      await pumpEventQueue();
      expect(server.requestedCids, [200, 200]);

      // 新请求先完成并提交。
      server.complete(1, [elem(id: 1), elem(id: 2, progress: 100)]);
      await second;
      expect(controller.snapshotOf('BV1source:200')!.loadedCount, 2);

      // 旧请求迟到：既不能覆盖快照，也不能再次 attach。
      server.complete(0, List.generate(99, (i) => elem(id: i)));
      await first;
      expect(controller.snapshotOf('BV1source:200')!.loadedCount, 2);
      expect(host.attached, hasLength(1));
      expect(controller.revisionOf('BV1source:200'), 2);
    });

    test(
      'a stale refresh result is reported as cancelled and never committed',
      () async {
        final host = _FakeHost(100);
        controller.attachPlayback(host);

        final first = controller.addSource(part(cid: 200));
        await pumpEventQueue();
        final second = controller.addSource(part(cid: 200));
        await pumpEventQueue();

        // 新 revision 先完成并提交。
        server.complete(1, [elem(id: 1)]);
        final fresh = await second;
        expect(fresh.success, isTrue);

        // 旧 revision 迟到：既不提交，也不得把原结果当成成功返回。
        server.complete(0, [elem(id: 2), elem(id: 3)]);
        final stale = await first;

        expect(stale.cancelled, isTrue);
        expect(stale.success, isFalse);
        expect(stale.isFailure, isFalse, reason: '取消不属于可重试的失败');
        expect(stale.progress.status, DanmakuSourceStatus.cancelled);
        expect(controller.snapshotOf('BV1source:200')!.loadedCount, 1);
        expect(host.attached, hasLength(1));
        expect(controller.sources.single.progress.isReady, isTrue);
      },
    );

    test('a result arriving after the target switched is cancelled', () async {
      final host = _FakeHost(100);
      controller.attachPlayback(host);

      final add = controller.addSource(part(cid: 200));
      await pumpEventQueue();
      controller.switchTarget(
        const DanmakuTarget(cid: 999, bvid: 'BVnew', durationMs: 600000),
      );
      server.complete(0, [elem(id: 1)]);

      final outcome = await add;
      expect(outcome.cancelled, isTrue);
      expect(outcome.success, isFalse);
      expect(controller.sources, isEmpty);
      expect(host.attached, isEmpty);
    });

    test('a failed refresh keeps the previous playable version', () async {
      final settings = _MutableSettings();
      final host = _realHost(100, settings, server: server);
      controller.attachPlayback(host);

      final first = controller.addSource(part(cid: 200));
      await pumpEventQueue();
      server.complete(0, [elem(id: 1)]);
      await first;
      expect(host.externalDanmakuCount('BV1source:200'), 1);

      final second = controller.addSource(part(cid: 200));
      await pumpEventQueue();
      server.fail(1, '网络错误');
      final outcome = await second;

      expect(outcome.isFailure, isTrue);
      expect(controller.snapshotOf('BV1source:200')!.loadedCount, 1);
      expect(host.externalDanmakuCount('BV1source:200'), 1);
      expect(controller.sources.single.progress.isFailed, isTrue);
    });

    test('offset changes rebuild locally without downloading again', () async {
      final settings = _MutableSettings();
      final host = _realHost(100, settings, server: server);
      controller.attachPlayback(host);

      final add = controller.addSource(part(cid: 200));
      await pumpEventQueue();
      server.complete(0, [elem(id: 1, progress: 1000)]);
      await add;
      expect(host.externalBucketAt('BV1source:200', 1000), isNotNull);

      final requestsBefore = server.requestedCids.length;
      final ok = await controller.applyOffset('BV1source:200', 2000);

      expect(ok, isTrue);
      expect(host.externalBucketAt('BV1source:200', 1000), isNull);
      expect(
        host.externalBucketAt('BV1source:200', 3000)!.single.progress,
        3000,
      );
      expect(server.requestedCids, hasLength(requestsBefore));
      expect(controller.sources.single.offsetMs, 2000);
    });

    test('removing a source cancels the in-flight load and detaches', () async {
      final host = _FakeHost(100);
      controller.attachPlayback(host);

      final add = controller.addSource(part(cid: 200));
      await pumpEventQueue();
      controller.removeSource('BV1source:200');

      expect(controller.sources, isEmpty);
      expect(host.detached, ['BV1source:200']);

      server.complete(0, [elem(id: 1)]);
      final outcome = await add;

      expect(outcome.success, isFalse);
      expect(controller.snapshotOf('BV1source:200'), isNull);
      expect(controller.sources, isEmpty);
      expect(host.attached, isEmpty);
    });

    test('20 rapid target switches never commit stale results', () async {
      final host = _FakeHost(100);
      controller.attachPlayback(host);

      final pendingAdds = <Future<SourceLoadOutcome>>[];
      for (var i = 0; i < 20; i++) {
        controller.switchTarget(
          DanmakuTarget(cid: 100 + i, bvid: 'BV$i', durationMs: 600000),
        );
        pendingAdds.add(controller.addSource(part(bvid: 'BV$i', cid: 900 + i)));
        await pumpEventQueue();
      }
      controller.switchTarget(
        const DanmakuTarget(cid: 999, bvid: 'BVfinal', durationMs: 600000),
      );

      server.completeAll([elem(id: 1)]);
      final outcomes = await Future.wait(pendingAdds);

      expect(controller.generation, 21);
      expect(controller.sources, isEmpty);
      expect(host.attached, isEmpty);
      expect(outcomes.every((outcome) => !outcome.success), isTrue);
      for (var i = 0; i < 20; i++) {
        expect(controller.snapshotOf('BV$i:${900 + i}'), isNull);
      }
    });

    test(
      'view detach/attach rebuilds buckets without reloading (PiP)',
      () async {
        final settings = _MutableSettings();
        final firstHost = _realHost(100, settings);
        final merge = buildController();
        addTearDown(merge.dispose);
        merge.attachPlayback(firstHost);

        final add = merge.addSource(part(cid: 200));
        await pumpEventQueue();
        server.complete(0, [elem(id: 1, progress: 1000)]);
        await add;
        expect(firstHost.externalDanmakuCount('BV1source:200'), 1);
        final requestsBefore = server.requestedCids.length;

        // 模拟 pipNoDanmaku 卸载弹幕视图：只分离，不销毁来源。
        merge.detachPlayback(firstHost);
        expect(merge.sources, hasLength(1));

        // 退出 PiP 后重建宿主：只重新附着既有来源。
        final secondHost = _realHost(100, settings);
        merge.attachPlayback(secondHost);
        await pumpEventQueue();

        expect(secondHost.externalDanmakuCount('BV1source:200'), 1);
        expect(secondHost.externalBucketAt('BV1source:200', 1000), isNotNull);
        expect(server.requestedCids, hasLength(requestsBefore));
        expect(merge.sources.single.offsetMs, 0);
      },
    );

    test(
      'repeated attach (visibility/fullscreen rebuild) does not reload',
      () async {
        final settings = _MutableSettings();
        final host = _realHost(100, settings, server: server);
        controller.attachPlayback(host);

        final add = controller.addSource(part(cid: 200));
        await pumpEventQueue();
        server.complete(0, [elem(id: 1, progress: 1000)]);
        await add;
        final requestsBefore = server.requestedCids.length;

        // 弹幕显示开关只改不透明度、不重建控制器；全屏切换会重建视图并重新附着。
        controller
          ..attachPlayback(host)
          ..attachPlayback(host);
        await pumpEventQueue();

        expect(controller.sources, hasLength(1));
        expect(host.externalDanmakuCount('BV1source:200'), 1);
        expect(server.requestedCids, hasLength(requestsBefore));
        expect(controller.generation, 0, reason: '附着不属于目标切换');
      },
    );

    test('a host with another target cid is not attached', () {
      final wrongHost = _FakeHost(999);
      controller.attachPlayback(wrongHost);
      expect(wrongHost.attached, isEmpty);
      expect(wrongHost.durationMs, isNull);
    });

    test('late response after dispose is ignored', () async {
      final host = _FakeHost(100);
      controller.attachPlayback(host);
      final add = controller.addSource(part(cid: 200));
      await pumpEventQueue();

      controller.dispose();
      server.complete(0, [elem(id: 1)]);

      final outcome = await add;
      expect(outcome.success, isFalse);
      expect(controller.sources, isEmpty);
      expect(host.attached, isEmpty);
      expect(host.detachAllCount, 1);
    });

    test('target duration update rebuilds locally only', () async {
      final settings = _MutableSettings();
      final host = _realHost(100, settings, server: server);
      controller.attachPlayback(host);

      final add = controller.addSource(part(cid: 200));
      await pumpEventQueue();
      server.complete(0, [
        elem(id: 1, progress: 1000),
        elem(id: 2, progress: 50000),
      ]);
      await add;
      expect(host.externalDanmakuCount('BV1source:200'), 2);

      final requestsBefore = server.requestedCids.length;
      await controller.updateTargetDuration(10000);

      expect(host.externalDanmakuCount('BV1source:200'), 1);
      expect(server.requestedCids, hasLength(requestsBefore));
      expect(controller.target.durationMs, 10000);
    });

    test('clear removes every source and detaches all', () async {
      final host = _FakeHost(100);
      controller.attachPlayback(host);

      final first = controller.addSource(part(bvid: 'BV1a', cid: 200));
      await pumpEventQueue();
      server.complete(0, [elem(id: 1)]);
      await first;

      final second = controller.addSource(part(bvid: 'BV1b', cid: 300));
      await pumpEventQueue();
      server.complete(1, [elem(id: 2)]);
      await second;

      expect(controller.sources, hasLength(2));

      controller.clearSources();

      expect(controller.sources, isEmpty);
      expect(host.detachAllCount, greaterThanOrEqualTo(1));
      expect(controller.snapshotOf('BV1a:200'), isNull);
      expect(controller.snapshotOf('BV1b:300'), isNull);
    });
  });

  group('3.6 local rebuild', () {
    test('rebuildLocal applies the latest rules without downloading', () async {
      final settings = _MutableSettings();
      final host = _realHost(100, settings, server: server);
      controller.attachPlayback(host);

      final add = controller.addSource(part(cid: 200));
      await pumpEventQueue();
      server.complete(0, [
        elem(id: 1, content: '广告'),
        elem(id: 2, content: '正常'),
      ]);
      await add;
      expect(host.externalDanmakuCount('BV1source:200'), 2);
      final requestsBefore = server.requestedCids.length;

      settings.ruleFilter = RuleFilter(['广告'], [], {});
      final rebuilt = await controller.rebuildLocal('BV1source:200');

      expect(rebuilt, isTrue);
      expect(host.externalDanmakuCount('BV1source:200'), 1);
      expect(server.requestedCids, hasLength(requestsBefore));
      expect(controller.sources.single.offsetMs, 0);
    });

    test('rebuildLocal is a no-op before the source is ready', () async {
      final host = _FakeHost(100);
      controller.attachPlayback(host);
      expect(await controller.rebuildLocal('BV1source:200'), isFalse);
    });
  });
}
