import 'dart:async';

import 'package:PiliPlus/pages/video/danmaku_merge/model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/repository.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/session_store.dart';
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
    DanmakuSessionStore? sessionStore,
  }) : _target = initialTarget,
       repository = repository ?? DanmakuMergeRepository(),
       sessionStore = sessionStore ?? DanmakuSessionStore() {
    // 目标创建即恢复一轮配置；不 await，原生弹幕加载不受影响（任务 6.2）。
    _scheduleRestore();
  }

  final DanmakuMergeRepository repository;

  /// 目标会话存储：版本化、应用级单一写入队列、最近 20 个目标 LRU。
  final DanmakuSessionStore sessionStore;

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

  /// 已自动恢复过的目标代次：每个 generation 最多一轮，失败不建定时重试。
  final Set<int> _restoredGenerations = <int>{};

  /// 恢复 epoch：清空、切目标和销毁都递增，进行中的恢复循环随即停手。
  ///
  /// generation 只覆盖“目标变了”，而清空来源属于同一目标内的显式管理操作，
  /// 必须有自己的终止信号，否则 `addSource` 返回后循环会继续恢复剩余来源。
  int _restoreEpoch = 0;

  /// 本轮恢复尚未开始处理的已保存来源。
  ///
  /// 恢复是逐条 `addSource` 的，而每次成功都会用当前 `sources` 落盘；
  /// 只写当前列表会把尚未恢复的配置截断，因此持久化时要把这份剩余项合并回去。
  List<DanmakuSource>? _restorePending;

  /// 来源修订号的单调序列。
  ///
  /// 不能按来源自增：清空或移除后重新添加会从 1 重新计数，与仍在途的旧任务撞号，
  /// 旧结果就会被误判为“当前”并覆盖新来源。
  int _revisionSeq = 0;

  /// 最近一轮自动恢复任务，便于测试等待其结束（生产不依赖）。
  Future<void>? _restoreFuture;

  Future<void>? get restoreFuture => _restoreFuture;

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
    // 旧目标的恢复必须立刻停手，剩余项也不能混进新目标的会话。
    _restoreEpoch++;
    _restorePending = null;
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
    // 新目标只恢复它自己的会话；上一个目标的来源集合不参与（任务 6.2）。
    _scheduleRestore();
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
    final revision = ++_revisionSeq;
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
      // 成功即落盘：只写元数据，正文与进度不入存储（任务 6.1）。
      _persistSession();
      await _host?.attachExternalSource(
        source: readySource,
        snapshot: snapshot,
      );
      return outcome;
    }

    _upsertSource(loadingSource.copyWith(progress: outcome.progress));
    // 可恢复的失败也要保留配置：下次进入或手动重试仍可恢复（任务 6.2）。
    if (outcome.isFailure) _persistSession();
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
    // 偏移修改立即入队：队列 FIFO + 修订号保证“保存中再改”不被旧值覆盖。
    _persistSession();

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
    // 该 CID 仍可能排在本轮恢复的剩余项里（用户手动加回来又移除）：
    // 不清理的话，恢复循环会把它重新请求并复活（§34.3）。
    _restorePending?.removeWhere((saved) => saved.cid == source.cid);
    _sourceTokens.remove(sourceId)?.cancel();
    _revisions.remove(sourceId);
    _store.remove(sourceId);
    sources.removeWhere((item) => item.cid == source.cid);
    _host?.detachExternalSource(sourceId);
    _persistSession();
  }

  void clearSources() {
    if (_disposed) return;
    // 清空是显式管理操作，必须终止进行中的恢复：
    // 否则当前 addSource 返回后，循环会把剩余已保存来源重新加回来。
    _restoreEpoch++;
    _restorePending = null;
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
    // 来源为空 → 存储层删除该目标会话，避免清空后又被恢复。
    _persistSession();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _restoreEpoch++;
    _restorePending = null;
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

  // ---------------------------------------------------------------- 会话恢复

  /// 每个目标代次最多自动恢复一轮（设计第 14 节）。
  ///
  /// 不 await、不建定时器：原生弹幕查询与它并行；失败只留下可重试状态，
  /// 由用户手动重试或下次进入目标时再恢复。
  void _scheduleRestore() {
    if (_disposed) return;
    final generation = _generation;
    if (_restoredGenerations.contains(generation)) return;
    _restoredGenerations.add(generation);
    _restoreFuture = _restore(generation, _restoreEpoch);
  }

  Future<void> _restore(int generation, int epoch) async {
    final target = _target;
    // 先排在应用级写入队列之后：来源成功/偏移修改是 fire-and-forget，
    // “改完就退出、立刻重进”必须读到刚落盘的最新配置而不是旧快照。
    final session = await sessionStore.readLatest(target);
    if (session == null || session.sources.isEmpty) return;
    if (!_isRestoreCurrent(generation, epoch, target)) return;

    final pending = <DanmakuSource>[
      for (final saved in session.sources)
        if (saved.hasValidIdentity) saved,
    ];
    _restorePending = pending;
    try {
      // 逐条推进：每条返回后都要重新确认本轮仍然有效，清空来源即可让循环停手。
      while (pending.isNotEmpty) {
        if (!_isRestoreCurrent(generation, epoch, target)) return;
        final saved = pending.removeAt(0);
        // 用户已手动添加/刷新过该来源时以当前来源为准。
        if (sourceById(saved.sourceId) != null) continue;
        try {
          await addSource(_partFromSaved(saved), offsetMs: saved.offsetMs);
        } catch (error) {
          // 单来源的意外异常（例如宿主装配失败）按失败隔离：
          // 继续下一条，且 restoreFuture 不携带未捕获的异步错误（§33.8）。
          _markRestoreFailed(saved.sourceId, error);
        }
      }
    } finally {
      // 只清理自己那一轮：切目标后新一轮可能已经接管了 `_restorePending`。
      if (identical(_restorePending, pending)) _restorePending = null;
    }
  }

  /// 恢复是否仍然有效：目标代次、恢复 epoch 与目标 CID 三者都要匹配。
  bool _isRestoreCurrent(int generation, int epoch, DanmakuTarget target) =>
      !_disposed &&
      _generation == generation &&
      _restoreEpoch == epoch &&
      _target.cid == target.cid;

  /// 把单条恢复的意外异常落成该来源的失败状态（配置保留，可手动重试）。
  void _markRestoreFailed(String sourceId, Object error) {
    if (_disposed) return;
    final source = sourceById(sourceId);
    // 该来源已被移除或从未提交：没有可标记的对象，直接跳过。
    if (source == null) return;
    _upsertSource(
      source.copyWith(
        progress: source.progress.copyWith(
          status: DanmakuSourceStatus.failed,
          error: '来源恢复异常：$error',
        ),
      ),
    );
    _persistSession();
  }

  /// 已保存的元数据 → 加载入口；时长来自保存时的分 P，不重新取详情。
  SourcePartInfo _partFromSaved(DanmakuSource source) => SourcePartInfo(
    bvid: source.bvid,
    cid: source.cid,
    page: (source.partPage ?? 0) > 0 ? source.partPage! : 1,
    partTitle: source.partTitle ?? source.title,
    durationSeconds: source.durationSeconds,
    durationOrigin: source.hasValidDuration
        ? DurationOrigin.part
        : DurationOrigin.missing,
    videoTitle: source.title,
    aid: source.aid,
    author: source.author,
    cover: source.cover,
    validated: true,
  );

  /// 只把元数据交给存储；正文、原始分段与运行期进度都不在此处。
  void _persistSession() {
    if (_disposed) return;
    final target = _target;
    final session = DanmakuTargetSession(
      targetCid: target.cid,
      targetBvid: target.bvid,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      sources: List<DanmakuSource>.unmodifiable(_sessionSources()),
    );
    unawaited(_saveSession(session));
  }

  /// 当前来源 + 本轮尚未开始恢复的已保存来源。
  ///
  /// 恢复期间 `sources` 只是“已恢复的前缀”，直接用它会截断其余配置；
  /// 但也不能一律保留，用户清空或移除的来源必须真的消失，因此只并入剩余项，
  /// 并按 CID 去重（同一来源可能已被手动添加）。
  List<DanmakuSource> _sessionSources() {
    final merged = <DanmakuSource>[...sources];
    final pending = _restorePending;
    if (pending == null || pending.isEmpty) return merged;
    final cids = merged.map((source) => source.cid).toSet();
    for (final saved in pending) {
      if (cids.add(saved.cid)) merged.add(saved);
    }
    return merged;
  }

  Future<void> _saveSession(DanmakuTargetSession session) async {
    try {
      await sessionStore.save(session);
    } catch (_) {
      // 存储失败不影响播放；下次改动会再次写入。
    }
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
