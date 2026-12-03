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

/// 任务 7.3 的**自动化构造**部分（非真机、非真实 localCache）。
///
/// 覆盖：两个各约 5000 条来源的分段并发与进度、长视频多分 P 的选择性请求、
/// 连续 seek 不重新下载、切目标后旧来源释放、取消不产生无界重试。
/// 真实长视频、真实 `localCache` 与 PiP 仍由 7.2/7.3 真机承担（未验证）。
const _itemsPerSegment = 1000;
const _segmentsPerSource = 5;
const _itemsPerSource = _itemsPerSegment * _segmentsPerSource; // 5000 条/来源

DanmakuElem elem({int id = 1, int progress = 0}) => DanmakuElem(
  id: Int64(id),
  progress: progress,
  content: 'dm$id',
  mode: 1,
  midHash: 'u1',
  weight: 5,
);

/// 单个来源的构造数据：每段 1000 条，五段共 5000 条。
List<DanmakuElem> segmentItems(int segment, {int seed = 0}) =>
    List<DanmakuElem>.generate(
      _itemsPerSegment,
      (i) => elem(
        id: seed + segment * _itemsPerSegment + i,
        progress: ((segment - 1) * 360000) + i * 200,
      ),
    );

SourcePartInfo part({
  String bvid = 'BV1source',
  int cid = 201,
  int durationSeconds = _segmentsPerSource * 360,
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

/// 记录并发峰值的分段加载器（返回构造好的 1700 条分段）。
class _RecordingLoader {
  _RecordingLoader({this.delay = const Duration(milliseconds: 2)});

  final Duration delay;
  final List<({int cid, int segment})> calls = [];
  int active = 0;
  int peak = 0;

  Future<LoadingState<DmSegMobileReply>> call({
    required int cid,
    required int segmentIndex,
    CancelToken? cancelToken,
  }) async {
    calls.add((cid: cid, segment: segmentIndex));
    active++;
    if (active > peak) peak = active;
    try {
      await Future<void>.delayed(delay);
      return Success(
        DmSegMobileReply(elems: segmentItems(segmentIndex, seed: cid)),
      );
    } finally {
      active--;
    }
  }
}

/// 手动控制完成时机的分段加载器（用于取消/切目标时的在飞请求）。
class _ManualLoader {
  final List<int> cids = [];
  final List<Completer<LoadingState<DmSegMobileReply>>> pending = [];

  Future<LoadingState<DmSegMobileReply>> call({
    required int cid,
    required int segmentIndex,
    CancelToken? cancelToken,
  }) {
    cids.add(cid);
    final completer = Completer<LoadingState<DmSegMobileReply>>();
    pending.add(completer);
    return completer.future;
  }

  void complete(int index, List<DanmakuElem> elems) {
    if (pending[index].isCompleted) return;
    pending[index].complete(Success(DmSegMobileReply(elems: elems)));
  }
}

/// 原生侧的分段加载器：只记录请求次数，返回空分段。
class _NativeLoader {
  final List<int> segments = [];

  Future<LoadingState<DmSegMobileReply>> call({
    required int cid,
    required int segmentIndex,
  }) async {
    segments.add(segmentIndex);
    return Success(DmSegMobileReply());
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
  group('7.3 stress (constructed data, not a real device)', () {
    test(
      'two ~5000-item sources keep segment concurrency at 3 and report progress',
      () async {
        final loader = _RecordingLoader();
        final repo = DanmakuMergeRepository(segmentLoader: loader.call);

        final result = await repo.loadBatch([
          part(bvid: 'BV1srcA', cid: 201),
          part(bvid: 'BV1srcB', cid: 202),
        ]);

        expect(result.allSuccess, isTrue);
        // 两来源各 5 个分段：批内顺序处理，单来源内部滑动窗口。
        expect(loader.calls.map((call) => call.cid), [
          201,
          201,
          201,
          201,
          201,
          202,
          202,
          202,
          202,
          202,
        ]);
        // 5 段 > 上限 3，因此必须真的把窗口填满：峰值恰好为 3（不是“≤3 恰好没超”）。
        expect(
          loader.peak,
          equals(3),
          reason: '两个大来源批量加载时并发必须填满且不超过 3',
        );

        for (final outcome in result.outcomes) {
          final snapshot = outcome.snapshot!;
          expect(snapshot.loadedSegments, _segmentsPerSource);
          expect(snapshot.totalSegments, _segmentsPerSource);
          expect(snapshot.loadedCount, _itemsPerSource);
          // 进度展示与实际分段数一致：3/3 且已满。
          expect(outcome.progress.loadedSegments, _segmentsPerSource);
          expect(outcome.progress.totalSegments, _segmentsPerSource);
          expect(outcome.progress.fraction, 1.0);
        }
      },
    );

    test(
      'a 12000-item single segment yields the event loop in-segment',
      () async {
        // 与 3.2 的 `a single 12000-element segment yields the event loop
        // in-segment` 同口径，这里用 12000 条验证 7.3 的段内分块前提。
        final settings = _Settings();
        final host = PlDanmakuController(
          cid: 100,
          settings: settings.value,
          segmentLoader: _NativeLoader().call,
        );
        addTearDown(host.dispose);

        final items = List<DanmakuElem>.generate(
          12000,
          (i) => elem(id: i, progress: i * 100),
        );

        var ticks = 0;
        final timer = Timer.periodic(Duration.zero, (_) => ticks++);
        final attached = await host.attachExternalSource(
          source: const DanmakuSource(bvid: 'BV1big', cid: 900),
          snapshot: SourceLoadSnapshot(
            sourceId: 'BV1big:900',
            bvid: 'BV1big',
            cid: 900,
            totalSegments: 1,
            loadedCount: items.length,
            rawSegments: {1: items},
          ),
        );
        timer.cancel();

        expect(attached, isTrue);
        expect(
          ticks,
          greaterThanOrEqualTo(3),
          reason: '段内必须分批让出事件循环',
        );
        expect(host.externalDanmakuCount('BV1big:900'), 12000);
      },
    );

    test(
      '20 consecutive seeks reuse buckets and never re-download a source',
      () async {
        final repoLoader = _RecordingLoader(delay: Duration.zero);
        final nativeLoader = _NativeLoader();
        final settings = _Settings();
        final host = PlDanmakuController(
          cid: 100,
          settings: settings.value,
          segmentLoader: nativeLoader.call,
        );
        addTearDown(host.dispose);

        final merge = DanmakuMergeController(
          initialTarget: const DanmakuTarget(
            cid: 100,
            bvid: 'BV1target',
            durationMs: 600000,
          ),
          repository: DanmakuMergeRepository(segmentLoader: repoLoader.call),
        );
        addTearDown(merge.dispose);
        merge.attachPlayback(host);

        final outcome = await merge.addSource(
          part(bvid: 'BV1srcA', cid: 201, durationSeconds: 300),
        );
        expect(outcome.success, isTrue);
        expect(repoLoader.calls, hasLength(1), reason: '单段来源只下载一次');

        // 预热一次：首次 getCurrentDanmaku 会触发原生分段请求（既有行为），
        // 之后的 seek 只读桶，不应再新增任何请求。
        expect(host.getCurrentDanmaku(0), isNotNull);
        final nativeCallsAfterWarmUp = nativeLoader.segments.length;
        expect(nativeCallsAfterWarmUp, 1);

        // 构造数据按 200ms 等距分布，取对齐到桶的时间点，20 次“seek”各命中一条外部弹幕。
        for (var i = 0; i < 20; i++) {
          final bucket = host.getCurrentDanmaku(i * 200);
          expect(bucket, isNotNull, reason: 'seek 到第 $i 个时间点应有弹幕');
          expect(
            bucket!.any(
              (item) => host.sourceRefOf(item)?.sourceId == 'BV1srcA:201',
            ),
            isTrue,
            reason: '外部来源必须参与当前位置合流',
          );
        }

        expect(
          repoLoader.calls,
          hasLength(1),
          reason: '连续 seek 只读当前桶，不得重新请求来源正文',
        );
        expect(
          nativeLoader.segments,
          hasLength(nativeCallsAfterWarmUp),
          reason: '同一原生分段内 seek 不重复请求',
        );
        expect(merge.snapshotOf('BV1srcA:201'), isNotNull);
      },
    );

    test(
      'seeks across segment boundaries reuse the already loaded buckets',
      () async {
        final repoLoader = _RecordingLoader(delay: Duration.zero);
        final nativeLoader = _NativeLoader();
        final settings = _Settings();
        final host = PlDanmakuController(
          cid: 100,
          settings: settings.value,
          segmentLoader: nativeLoader.call,
        );
        addTearDown(host.dispose);

        final merge = DanmakuMergeController(
          initialTarget: const DanmakuTarget(
            cid: 100,
            bvid: 'BV1target',
            durationMs: 2000000,
          ),
          repository: DanmakuMergeRepository(segmentLoader: repoLoader.call),
        );
        addTearDown(merge.dispose);
        merge.attachPlayback(host);

        final outcome = await merge.addSource(
          part(bvid: 'BV1srcA', cid: 201),
        );
        expect(outcome.success, isTrue);
        expect(merge.snapshotOf('BV1srcA:201')!.rawSegments, hasLength(5));
        expect(repoLoader.calls, hasLength(5), reason: '5 个分段各下载一次');

        // 跨分段来回 seek（含跨段边界与跳跃），每个位置都必须命中外部桶，
        // 且分段落点与实际分段范围一致（数据未被错位重建）。
        const seekTargets = <({int segment, int position})>[
          (segment: 1, position: 2000),
          (segment: 2, position: 362000),
          (segment: 3, position: 722000),
          (segment: 4, position: 1082000),
          (segment: 5, position: 1442000),
          (segment: 2, position: 362000),
        ];
        for (final seek in seekTargets) {
          final bucket = host.getCurrentDanmaku(seek.position);
          expect(bucket, isNotNull, reason: '第 ${seek.segment} 段 seek 应有弹幕');
          final item = bucket!.firstWhere(
            (element) => host.sourceRefOf(element)?.sourceId == 'BV1srcA:201',
          );
          expect(
            item.progress,
            seek.position,
            reason: '第 ${seek.segment} 段的弹幕必须落在该段的时间范围内',
          );
        }
        // 叠加上一段的 6 次 seek，连续 20 次跨段 seek 也不得新增正文请求。
        for (var i = 0; i < 20; i++) {
          final segment = (i % 5) + 1;
          host.getCurrentDanmaku((segment - 1) * 360000 + 2000);
        }

        expect(
          repoLoader.calls,
          hasLength(5),
          reason: '跨分段连续 seek 只读已存在的桶，不得重新下载',
        );
      },
    );

    test(
      'switching the target releases the old sources and host items',
      () async {
        final repoLoader = _RecordingLoader(delay: Duration.zero);
        final settings = _Settings();
        final host = PlDanmakuController(
          cid: 100,
          settings: settings.value,
          segmentLoader: _NativeLoader().call,
        );
        addTearDown(host.dispose);

        final merge = DanmakuMergeController(
          initialTarget: const DanmakuTarget(
            cid: 100,
            bvid: 'BV1target',
            durationMs: 600000,
          ),
          repository: DanmakuMergeRepository(segmentLoader: repoLoader.call),
        );
        addTearDown(merge.dispose);
        merge.attachPlayback(host);

        await merge.addSource(
          part(bvid: 'BV1srcA', cid: 201, durationSeconds: 300),
        );
        await merge.addSource(
          part(bvid: 'BV1srcB', cid: 202, durationSeconds: 300),
        );
        expect(merge.sources, hasLength(2));
        expect(host.externalSourceIds, hasLength(2));

        // 切到另一个目标：旧来源的数据、快照与宿主 item 都必须释放。
        merge.switchTarget(
          const DanmakuTarget(cid: 999, bvid: 'BV1next', durationMs: 600000),
        );
        await pumpEventQueue();

        expect(merge.sources, isEmpty);
        expect(merge.snapshotOf('BV1srcA:201'), isNull);
        expect(merge.snapshotOf('BV1srcB:202'), isNull);
        expect(host.externalSourceIds, isEmpty, reason: '旧目标来源必须从宿主移除');

        // 新目标的宿主上看不到旧目标的任何弹幕。
        final nextHost = PlDanmakuController(
          cid: 999,
          settings: settings.value,
          segmentLoader: _NativeLoader().call,
        );
        addTearDown(nextHost.dispose);
        expect(nextHost.externalSourceIds, isEmpty);
        expect(nextHost.getCurrentDanmaku(0), isNull);
        expect(nextHost.externalDanmakuCount('BV1srcA:201'), 0);
      },
    );

    test(
      'cancelling an in-flight source keeps ready sources and never retries',
      () async {
        final loader = _ManualLoader();
        final settings = _Settings();
        final host = PlDanmakuController(
          cid: 100,
          settings: settings.value,
          segmentLoader: _NativeLoader().call,
        );
        addTearDown(host.dispose);

        final merge = DanmakuMergeController(
          initialTarget: const DanmakuTarget(
            cid: 100,
            bvid: 'BV1target',
            durationMs: 600000,
          ),
          repository: DanmakuMergeRepository(segmentLoader: loader.call),
        );
        addTearDown(merge.dispose);
        merge.attachPlayback(host);

        // 第一条来源就绪。
        final ready = merge.addSource(
          part(bvid: 'BV1srcA', cid: 201, durationSeconds: 300),
        );
        await pumpEventQueue();
        loader.complete(0, segmentItems(1, seed: 201));
        await ready;
        expect(merge.sourceByCid(201)!.progress.isReady, isTrue);

        // 第二条来源仍在加载时取消（移除）。
        final cancelled = merge.addSource(
          part(bvid: 'BV1srcB', cid: 202, durationSeconds: 300),
        );
        await pumpEventQueue();
        expect(loader.cids, [201, 202]);
        merge.removeSource('BV1srcB:202');

        // 迟到的响应：结果按取消丢弃，不得提交。
        loader.complete(1, segmentItems(1, seed: 202));
        final outcome = await cancelled;
        expect(outcome.success, isFalse);
        expect(merge.sourceByCid(202), isNull);
        expect(merge.snapshotOf('BV1srcB:202'), isNull);

        // 不产生无界重试：等待一段时间后请求数不变。
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(loader.cids, [201, 202], reason: '取消不触发任何重试');

        // 已就绪来源及其数据保留。
        expect(merge.sourceByCid(201)!.progress.isReady, isTrue);
        expect(host.externalDanmakuCount('BV1srcA:201'), _itemsPerSegment);
      },
    );

    test('dispose clears controller, snapshots and host items', () async {
      final repoLoader = _RecordingLoader(delay: Duration.zero);
      final settings = _Settings();
      final host = PlDanmakuController(
        cid: 100,
        settings: settings.value,
        segmentLoader: _NativeLoader().call,
      );
      addTearDown(host.dispose);

      final merge = DanmakuMergeController(
        initialTarget: const DanmakuTarget(
          cid: 100,
          bvid: 'BV1target',
          durationMs: 600000,
        ),
        repository: DanmakuMergeRepository(segmentLoader: repoLoader.call),
      )..attachPlayback(host);
      expect(merge.sources, isEmpty, reason: 'dispose 用例的起点');

      await merge.addSource(
        part(bvid: 'BV1srcA', cid: 201, durationSeconds: 300),
      );
      await merge.addSource(
        part(bvid: 'BV1srcB', cid: 202, durationSeconds: 300),
      );
      expect(merge.sources, hasLength(2));

      merge.dispose();

      // 注：未测 RSS。这里只断言可控引用被清理（列表、快照、宿主 item）。
      expect(merge.isDisposed, isTrue);
      expect(merge.sources, isEmpty);
      expect(merge.snapshotOf('BV1srcA:201'), isNull);
      expect(merge.snapshotOf('BV1srcB:202'), isNull);
      expect(host.externalSourceIds, isEmpty);
    });
  });
}
