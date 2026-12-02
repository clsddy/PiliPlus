import 'dart:async';

import 'package:PiliPlus/pages/video/danmaku_merge/model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/repository.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:get/get.dart';

/// 播放侧宿主契约。
///
/// 由 `PlDanmakuController` 实现，负责把来源原始分段转换为独立 100ms 桶、
/// 与原生桶合流读取，并在移除来源时定向清理当前屏幕。
/// 多源控制器只负责来源生命周期，不直接操作播放器或渲染集合。
abstract class DanmakuPlaybackHost {
  /// 宿主实际承载的目标 CID；与控制器目标不一致时不得附着。
  int get danmakuCid;

  /// 目标时长（毫秒）。未知时传 null，此时只排除负时间。
  void updateTargetDuration(int? durationMs);

  /// 以来源的最新偏移与当前规则重建该来源的桶，并原子替换。
  ///
  /// 原始分段来自 [snapshot]，不会重新下载正文。
  Future<bool> attachExternalSource({
    required DanmakuSource source,
    required SourceLoadSnapshot snapshot,
  });

  /// 仅用已保存的原始分段与当前规则/当前偏移本地重建（任务 3.6）。
  Future<bool> rebuildExternalSource(String sourceId);

  /// 移除来源数据并定向清理当前屏幕中该来源的 item。
  void detachExternalSource(String sourceId);

  /// 移除全部外部来源数据与屏幕 item；原生数据不受影响。
  void detachAllExternalSources();
}

/// 多源弹幕控制器：目标代次、来源修订号、取消、原子提交与本地重建。
///
/// 生命周期由 `VideoDetailController` 持有；`PlDanmaku` 只调用
/// [attachPlayback] / [detachPlayback] 附着或分离播放宿主，
/// 因此 PiP 卸载重建视图不会销毁来源，也不会重复下载。
class DanmakuMergeController {
  DanmakuMergeController({
    required DanmakuTarget initialTarget,
    DanmakuMergeRepository? repository,
  }) : _target = initialTarget,
       repository = repository ?? DanmakuMergeRepository();

  final DanmakuMergeRepository repository;

  final SourceLoadStore _store = SourceLoadStore();

  /// 当前目标的来源列表（按 CID 判重，来源进度随加载更新）。
  final RxList<DanmakuSource> sources = <DanmakuSource>[].obs;

  DanmakuTarget _target;
  int _generation = 0;
  CancelToken _targetToken = CancelToken();
  final Map<String, int> _revisions = <String, int>{};
  final Map<String, CancelToken> _sourceTokens = <String, CancelToken>{};
  DanmakuPlaybackHost? _host;
  bool _disposed = false;

  DanmakuTarget get target => _target;

  /// 目标代次：目标创建、切换或销毁时递增。
  int get generation => _generation;

  bool get isDisposed => _disposed;

  DanmakuSource? sourceByCid(int cid) {
    for (final source in sources) {
      if (source.cid == cid) return source;
    }
    return null;
  }

  DanmakuSource? sourceById(String sourceId) {
    for (final source in sources) {
      if (source.sourceId == sourceId) return source;
    }
    return null;
  }

  SourceLoadSnapshot? snapshotOf(String sourceId) => _store[sourceId];

  int revisionOf(String sourceId) => _revisions[sourceId] ?? 0;

  // ---------------------------------------------------------------- 宿主附着

  /// 附着播放宿主。只接受 CID 与当前目标一致的宿主。
  void attachPlayback(DanmakuPlaybackHost host) {
    if (_disposed || host.danmakuCid != _target.cid) return;
    _host = host;
    host.updateTargetDuration(_target.durationMs);
    // 视图重建（PiP/全屏）后仅用已就绪数据重建桶，不重新下载。
    for (final source in sources) {
      final snapshot = _store[source.sourceId];
      if (snapshot == null) continue;
      unawaited(
        host.attachExternalSource(source: source, snapshot: snapshot),
      );
    }
  }

  /// 分离播放宿主。来源、原始分段与偏移全部保留。
  void detachPlayback(DanmakuPlaybackHost host) {
    if (identical(_host, host)) _host = null;
  }

  // ---------------------------------------------------------------- 目标生命周期

  /// 切换目标：代次递增、取消全部旧任务、丢弃旧目标数据。
  void switchTarget(DanmakuTarget target) {
    if (_disposed) return;
    _generation++;
    _target = target;
    _targetToken.cancel();
    _targetToken = CancelToken();
    for (final token in _sourceTokens.values) {
      token.cancel();
    }
    _sourceTokens.clear();
    _revisions.clear();
    _store.clear();
    sources.clear();
    _host?.detachAllExternalSources();
    _host?.updateTargetDuration(target.durationMs);
  }

  /// 目标时长已知后只更新范围并本地重建，不重新下载正文（设计第 14 节）。
  Future<void> updateTargetDuration(int? durationMs) async {
    if (_disposed || durationMs == null || durationMs <= 0) return;
    if (_target.durationMs == durationMs) return;
    _target = _target.withDurationMs(durationMs);
    _host?.updateTargetDuration(durationMs);
    for (final source in sources.toList(growable: false)) {
      final snapshot = _store[source.sourceId];
      if (snapshot == null) continue;
      await _host?.attachExternalSource(source: source, snapshot: snapshot);
    }
  }

  // ---------------------------------------------------------------- 来源加载

  /// 添加或替换一个来源，成功后就地原子提交并交给宿主重建桶。
  Future<SourceLoadOutcome> addSource(
    SourcePartInfo part, {
    int? offsetMs,
  }) async {
    final sourceId = part.sourceId;
    if (_disposed) {
      return SourceLoadOutcome.cancelled(
        const DanmakuLoadProgress(status: DanmakuSourceStatus.cancelled),
      );
    }
    if (!part.hasValidIdentity) {
      return SourceLoadOutcome.failed(
        const DanmakuLoadProgress(
          status: DanmakuSourceStatus.failed,
          error: '来源缺少 CID',
        ),
        '来源缺少 CID',
      );
    }
    if (part.cid == _target.cid) {
      return SourceLoadOutcome.failed(
        const DanmakuLoadProgress(
          status: DanmakuSourceStatus.failed,
          error: '当前视频无需重复合并',
        ),
        '当前视频无需重复合并',
      );
    }

    final generation = _generation;
    final targetCid = _target.cid;
    final revision = (_revisions[sourceId] ?? 0) + 1;
    _revisions[sourceId] = revision;

    final existing = sourceById(sourceId);
    _sourceTokens.remove(sourceId)?.cancel();
    final sourceToken = CancelToken();
    _sourceTokens[sourceId] = sourceToken;
    final linkedToken = _linkTokens(_targetToken, sourceToken);

    final loadingSource = part
        .toSource(offsetMs: offsetMs ?? existing?.offsetMs ?? 0)
        .copyWith(
          progress: DanmakuLoadProgress(
            status: DanmakuSourceStatus.loading,
            totalSegments: segmentCountForDuration(part.durationSeconds ?? 0),
          ),
        );
    _upsertSource(loadingSource);

    bool isCurrent() =>
        !_disposed &&
        _generation == generation &&
        _target.cid == targetCid &&
        (_revisions[sourceId] ?? 0) == revision;

    final outcome = await repository.loadSource(part, cancelToken: linkedToken);

    // 迟到结果：既不提交数据，也不更新界面状态。
    // 代价是必须把“已被新任务/新目标取代”显式暴露为取消，
    // 不能把旧结果原样当成成功返回给调用方。
    if (!isCurrent()) {
      return SourceLoadOutcome.cancelled(
        outcome.progress.copyWith(
          status: DanmakuSourceStatus.cancelled,
          error: '已取消',
        ),
      );
    }

    if (outcome.success && outcome.snapshot != null) {
      final snapshot = outcome.snapshot!;
      final committed = _store.commitIf(snapshot, canCommit: isCurrent);
      if (!committed) return outcome;
      // 加载期间偏移可能已被修改，提交时以当前来源为准。
      final latest = sourceById(sourceId) ?? loadingSource;
      final readySource = latest.copyWith(progress: outcome.progress);
      _upsertSource(readySource);
      await _host?.attachExternalSource(
        source: readySource,
        snapshot: snapshot,
      );
      return outcome;
    }

    _upsertSource(loadingSource.copyWith(progress: outcome.progress));
    return outcome;
  }

  /// 批量添加：逐来源顺序加载，单个来源失败不影响其他来源。
  Future<BatchLoadResult> addBatch(
    Iterable<SourcePartInfo> parts, {
    Map<int, int>? offsetMsByCid,
  }) async {
    final outcomes = <SourceLoadOutcome>[];
    for (final part in parts) {
      if (_disposed) {
        outcomes.add(
          SourceLoadOutcome.cancelled(
            const DanmakuLoadProgress(status: DanmakuSourceStatus.cancelled),
          ),
        );
        continue;
      }
      outcomes.add(
        await addSource(part, offsetMs: offsetMsByCid?[part.cid]),
      );
    }
    return BatchLoadResult(outcomes);
  }

  // ---------------------------------------------------------------- 本地操作

  /// 修改偏移：只重建该来源的桶，不下载正文、不影响其他来源。
  Future<bool> applyOffset(String sourceId, int offsetMs) async {
    if (_disposed) return false;
    final source = sourceById(sourceId);
    if (source == null) return false;
    if (source.offsetMs == offsetMs) return true;

    final updated = source.copyWith(offsetMs: offsetMs);
    _upsertSource(updated);

    final snapshot = _store[sourceId];
    if (snapshot == null) return true;
    return await _host?.attachExternalSource(
          source: updated,
          snapshot: snapshot,
        ) ??
        true;
  }

  /// 本地重建：用已保存的原始分段与最新入库规则重建，不下载正文（任务 3.6）。
  Future<bool> rebuildLocal(String sourceId) async {
    if (_disposed) return false;
    if (_store[sourceId] == null) return false;
    if (sourceById(sourceId) == null) return false;
    return await _host?.rebuildExternalSource(sourceId) ?? false;
  }

  void removeSource(String sourceId) {
    if (_disposed) return;
    final source = sourceById(sourceId);
    if (source == null) return;
    _sourceTokens.remove(sourceId)?.cancel();
    _revisions.remove(sourceId);
    _store.remove(sourceId);
    sources.removeWhere((item) => item.cid == source.cid);
    _host?.detachExternalSource(sourceId);
  }

  void clearSources() {
    if (_disposed) return;
    for (final id in sources.map((source) => source.sourceId).toList()) {
      _sourceTokens.remove(id)?.cancel();
      _revisions.remove(id);
      _store.remove(id);
    }
    _sourceTokens.clear();
    _revisions.clear();
    _store.clear();
    sources.clear();
    _host?.detachAllExternalSources();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _targetToken.cancel();
    for (final token in _sourceTokens.values) {
      token.cancel();
    }
    _sourceTokens.clear();
    _revisions.clear();
    _store.clear();
    sources.clear();
    final host = _host;
    _host = null;
    host?.detachAllExternalSources();
  }

  // ---------------------------------------------------------------- 内部

  void _upsertSource(DanmakuSource source) {
    final index = sources.indexWhere((item) => item.cid == source.cid);
    if (index >= 0) {
      sources[index] = source;
    } else {
      sources.add(source);
    }
  }

  /// 目标或来源任一取消即取消实际请求。
  static CancelToken _linkTokens(CancelToken a, CancelToken b) {
    final linked = CancelToken();
    if (a.isCancelled || b.isCancelled) {
      linked.cancel();
      return linked;
    }
    a.whenCancel.then((_) {
      if (!linked.isCancelled) linked.cancel();
    });
    b.whenCancel.then((_) {
      if (!linked.isCancelled) linked.cancel();
    });
    return linked;
  }
}
