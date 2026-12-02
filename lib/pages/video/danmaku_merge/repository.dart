import 'dart:async';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/search/search_type.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/model.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:dio/dio.dart';

typedef VideoIntroLoader = Future<LoadingState<VideoDetailData>> Function(
  String bvid,
);

typedef VideoSearchLoader = Future<LoadingState<SearchVideoData>> Function(
  String keyword,
  int page,
);

typedef SegmentLoader = Future<LoadingState<DmSegMobileReply>> Function({
  required int cid,
  required int segmentIndex,
  CancelToken? cancelToken,
});

typedef SegmentProcessor = void Function(
  int segmentIndex,
  DmSegMobileReply response,
);

/// Source whose duration comes from the selected part, the video total,
/// or is missing after fallback.
enum DurationOrigin { part, video, missing }

class SourceSearchItem {
  const SourceSearchItem({
    required this.bvid,
    this.aid,
    required this.title,
    this.author,
    this.durationSeconds,
    this.cover,
  });

  final String bvid;
  final int? aid;
  final String title;
  final String? author;
  final int? durationSeconds;
  final String? cover;
}

class SourceSearchResult {
  const SourceSearchResult({
    required this.keyword,
    required this.page,
    required this.items,
  });

  final String keyword;

  /// First version only exposes the first page.
  final int page;
  final List<SourceSearchItem> items;

  bool get isEmpty => items.isEmpty;
}

class SourcePartInfo {
  const SourcePartInfo({
    required this.bvid,
    required this.cid,
    required this.page,
    required this.partTitle,
    required this.durationSeconds,
    required this.durationOrigin,
    this.videoTitle = '',
    this.aid,
    this.author,
    this.cover,
    this.validated = false,
  });

  final String bvid;
  final int cid;
  final int page;
  final String partTitle;
  final int? durationSeconds;
  final DurationOrigin durationOrigin;
  final String videoTitle;
  final int? aid;
  final String? author;
  final String? cover;

  /// True when this part came from an authoritative videoIntro response.
  /// The only allowed -304 as empty case is the final calculated segment.
  final bool validated;

  String get sourceId => '$bvid:$cid';

  bool get hasValidIdentity => cid > 0 && bvid.trim().isNotEmpty && page > 0;

  bool get hasValidDuration => (durationSeconds ?? 0) > 0;

  DanmakuSource toSource({int offsetMs = 0}) => DanmakuSource(
    bvid: bvid,
    cid: cid,
    aid: aid,
    title: videoTitle,
    partTitle: partTitle,
    partPage: page,
    author: author,
    cover: cover,
    offsetMs: offsetMs,
    durationSeconds: durationSeconds,
  );
}

class SourceVideo {
  const SourceVideo({
    required this.bvid,
    this.aid,
    required this.title,
    this.author,
    this.cover,
    required this.parts,
  });

  final String bvid;
  final int? aid;
  final String title;
  final String? author;
  final String? cover;
  final List<SourcePartInfo> parts;

  bool get hasParts => parts.length > 1;
}

class SourceLoadSnapshot {
  SourceLoadSnapshot({
    required this.sourceId,
    required this.bvid,
    required this.cid,
    required this.totalSegments,
    required this.loadedCount,
    required Map<int, List<DanmakuElem>> rawSegments,
  }) : rawSegments = Map.unmodifiable(<int, List<DanmakuElem>>{
         for (final entry in rawSegments.entries)
           entry.key: List.unmodifiable(entry.value),
       });

  final String sourceId;
  final String bvid;
  final int cid;
  final int totalSegments;
  final int loadedCount;
  final Map<int, List<DanmakuElem>> rawSegments;

  int get loadedSegments => rawSegments.length;

  bool get isEmpty => loadedCount == 0;

  Iterable<DanmakuElem> get elems =>
      rawSegments.values.expand((segment) => segment);
}

class SourceLoadOutcome {
  const SourceLoadOutcome({
    required this.success,
    required this.cancelled,
    required this.progress,
    this.snapshot,
    this.error,
  });

  final bool success;
  final bool cancelled;
  final DanmakuLoadProgress progress;
  final SourceLoadSnapshot? snapshot;
  final String? error;

  bool get isFailure => !success && !cancelled;

  factory SourceLoadOutcome.ready(
    SourceLoadSnapshot snapshot,
    DanmakuLoadProgress progress,
  ) => SourceLoadOutcome(
    success: true,
    cancelled: false,
    snapshot: snapshot,
    progress: progress,
  );

  factory SourceLoadOutcome.failed(
    DanmakuLoadProgress progress,
    String error,
  ) => SourceLoadOutcome(
    success: false,
    cancelled: false,
    progress: progress,
    error: error,
  );

  factory SourceLoadOutcome.cancelled(DanmakuLoadProgress progress) =>
      SourceLoadOutcome(
        success: false,
        cancelled: true,
        progress: progress,
        error: '已取消',
      );
}

class SourceLoadStore {
  final Map<String, SourceLoadSnapshot> _snapshots =
      <String, SourceLoadSnapshot>{};

  SourceLoadSnapshot? operator [](String sourceId) => _snapshots[sourceId];

  SourceLoadSnapshot? byCid(int cid) {
    for (final snapshot in _snapshots.values) {
      if (snapshot.cid == cid) return snapshot;
    }
    return null;
  }

  void commit(SourceLoadSnapshot snapshot) {
    // CID is the identity key across BV changes; remove a stale key for the
    // same CID before storing the replacement.
    _snapshots.removeWhere(
      (key, value) => value.cid == snapshot.cid && key != snapshot.sourceId,
    );
    _snapshots[snapshot.sourceId] = snapshot;
  }

  /// Commit only when the caller's generation/revision/CID guard still passes.
  bool commitIf(
    SourceLoadSnapshot snapshot, {
    required bool Function() canCommit,
  }) {
    if (!canCommit()) return false;
    commit(snapshot);
    return true;
  }

  bool remove(String sourceId) => _snapshots.remove(sourceId) != null;

  void clear() => _snapshots.clear();

  Map<String, SourceLoadSnapshot> get snapshots => Map.unmodifiable(_snapshots);
}

class BatchLoadResult {
  const BatchLoadResult(this.outcomes);

  final List<SourceLoadOutcome> outcomes;

  bool get allSuccess => outcomes.every((outcome) => outcome.success);

  bool get hasFailure => outcomes.any((outcome) => outcome.isFailure);

  bool get hasCancelled => outcomes.any((outcome) => outcome.cancelled);
}

/// Six-minute segments. Returns 0 for non-positive duration; callers must
/// reject invalid duration before loading.
int segmentCountForDuration(int durationSeconds) {
  if (durationSeconds <= 0) return 0;
  return (durationSeconds + 359) ~/ 360;
}

class DanmakuMergeRepository {
  DanmakuMergeRepository({
    VideoIntroLoader? videoIntroLoader,
    VideoSearchLoader? videoSearchLoader,
    SegmentLoader? segmentLoader,
    this.maxConcurrentSegments = 3,
    this.segmentProcessor,
  }) : _videoIntroLoader = videoIntroLoader ?? _defaultVideoIntro,
       _videoSearchLoader = videoSearchLoader ?? _defaultVideoSearch,
       _segmentLoader = segmentLoader ?? _defaultSegmentLoader {
    if (maxConcurrentSegments < 1 || maxConcurrentSegments > 3) {
      throw ArgumentError.value(
        maxConcurrentSegments,
        'maxConcurrentSegments',
        'must be between 1 and 3',
      );
    }
  }

  final VideoIntroLoader _videoIntroLoader;
  final VideoSearchLoader _videoSearchLoader;
  final SegmentLoader _segmentLoader;
  final int maxConcurrentSegments;

  /// Optional conversion/filter stage used by tests and later playback wiring.
  /// Production leaves it null in this stage; raw segments stay untouched.
  final SegmentProcessor? segmentProcessor;

  DanmakuSourceInput parseInput(String raw) => DanmakuSourceInput.parse(raw);

  Future<LoadingState<SourceSearchResult>> searchFirstPage(
    String keyword,
  ) async {
    final query = keyword.trim();
    if (query.isEmpty) return const Error('请输入关键词');

    LoadingState<SearchVideoData> result;
    try {
      result = await _videoSearchLoader(query, 1);
    } catch (e) {
      return Error(e.toString());
    }

    if (result case Error(:final errMsg, :final code)) {
      return Error(errMsg, code: code);
    }
    if (result is Loading) return const Error('搜索加载中');
    final data = result.data;
    final items = <SourceSearchItem>[];
    for (final item in data.list ?? const <SearchVideoItemModel>[]) {
      final bvid = item.bvid;
      if (bvid == null || bvid.isEmpty) continue;
      items.add(
        SourceSearchItem(
          bvid: bvid,
          aid: item.aid,
          title: item.title,
          author: item.owner.name,
          durationSeconds: item.duration > 0 ? item.duration : null,
          cover: item.cover,
        ),
      );
    }
    return Success(
      SourceSearchResult(keyword: query, page: 1, items: items),
    );
  }

  Future<LoadingState<SourceVideo>> resolveVideoByInput(String raw) async {
    final input = parseInput(raw);
    if (input is! DirectSourceInput) {
      return const Error('请输入 BV、av 或包含 BV/av 的视频链接');
    }
    return resolveVideo(input.bvid);
  }

  Future<LoadingState<SourceVideo>> resolveVideo(String bvid) async {
    if (!IdUtils.bvRegexExact.hasMatch(bvid)) {
      return const Error('无效的 BV 号');
    }

    LoadingState<VideoDetailData> result;
    try {
      result = await _videoIntroLoader(bvid);
    } catch (e) {
      return Error(e.toString());
    }

    if (result case Error(:final errMsg, :final code)) {
      return Error(errMsg, code: code);
    }
    if (result is Loading) return const Error('详情加载中');
    final data = result.data;
    return _buildSourceVideo(data, requestedBvid: bvid);
  }

  LoadingState<SourceVideo> _buildSourceVideo(
    VideoDetailData data, {
    required String requestedBvid,
  }) {
    final bvid = _nonEmpty(data.bvid) ?? requestedBvid;
    final title = _nonEmpty(data.title) ?? '';
    final author = _nonEmpty(data.owner?.name);
    final cover = _nonEmpty(data.pic);
    final videoDuration = data.duration;

    final pages = data.pages;
    final parts = <SourcePartInfo>[];
    if (pages != null && pages.isNotEmpty) {
      for (var index = 0; index < pages.length; index++) {
        final page = pages[index];
        final cid = page.cid;
        if (cid == null || cid <= 0) continue;

        final partDuration = page.duration;
        final fallbackDuration = videoDuration;
        final (duration, origin) = _resolveDuration(
          partDuration,
          fallbackDuration,
        );

        parts.add(
          SourcePartInfo(
            bvid: bvid,
            cid: cid,
            page: (page.page ?? 0) > 0 ? page.page! : index + 1,
            partTitle: _nonEmpty(page.part) ?? title,
            durationSeconds: duration,
            durationOrigin: origin,
            validated: true,
            videoTitle: title,
            aid: data.aid,
            author: author,
            cover: cover,
          ),
        );
      }
    }

    if (parts.isEmpty) {
      final cid = data.cid;
      if (cid == null || cid <= 0) {
        return const Error('来源缺少 CID');
      }
      final (duration, origin) = _resolveDuration(data.duration, null);
      parts.add(
        SourcePartInfo(
          bvid: bvid,
          cid: cid,
          page: 1,
          partTitle: title,
          durationSeconds: duration,
          durationOrigin: origin,
          validated: true,
          videoTitle: title,
          aid: data.aid,
          author: author,
          cover: cover,
        ),
      );
    }

    return Success(
      SourceVideo(
        bvid: bvid,
        aid: data.aid,
        title: title,
        author: author,
        cover: cover,
        parts: parts,
      ),
    );
  }

  (int?, DurationOrigin) _resolveDuration(
    int? partDuration,
    int? videoDuration,
  ) {
    if ((partDuration ?? 0) > 0) {
      return (partDuration, DurationOrigin.part);
    }
    if ((videoDuration ?? 0) > 0) {
      return (videoDuration, DurationOrigin.video);
    }
    return (null, DurationOrigin.missing);
  }

  Future<SourceLoadOutcome> loadSource(
    SourcePartInfo part, {
    CancelToken? cancelToken,
  }) async {
    if (!part.hasValidIdentity) {
      return SourceLoadOutcome.failed(
        const DanmakuLoadProgress(
          status: DanmakuSourceStatus.failed,
          error: '来源缺少 CID',
        ),
        '来源缺少 CID',
      );
    }
    if (!part.hasValidDuration) {
      return SourceLoadOutcome.failed(
        const DanmakuLoadProgress(
          status: DanmakuSourceStatus.failed,
          error: '来源缺少有效时长',
        ),
        '来源缺少有效时长',
      );
    }

    final totalSegments = segmentCountForDuration(part.durationSeconds!);
    final sourceToken = CancelToken();
    if (cancelToken?.isCancelled case true) {
      return SourceLoadOutcome.cancelled(
        DanmakuLoadProgress(
          status: DanmakuSourceStatus.cancelled,
          totalSegments: totalSegments,
        ),
      );
    }
    cancelToken?.whenCancel.then((_) {
      if (!sourceToken.isCancelled) sourceToken.cancel();
    });

    final staging = <int, List<DanmakuElem>>{};
    var nextSegment = 1;
    var loadedSegments = 0;
    var loadedCount = 0;
    var stopped = false;
    var cancelled = false;
    String? failure;

    final active = <Future<void>>[];

    void schedule() {
      if (stopped || cancelled) return;
      if (sourceToken.isCancelled) {
        cancelled = true;
        stopped = true;
        return;
      }
      while (active.length < maxConcurrentSegments &&
          nextSegment <= totalSegments) {
        final segmentIndex = nextSegment++;
        final future = _loadSegment(
          part,
          segmentIndex,
          sourceToken,
          onSuccess: (response) {
            if (stopped) return;
            try {
              segmentProcessor?.call(segmentIndex, response);
            } catch (e) {
              failure = '转换/过滤失败: $e';
              stopped = true;
              if (!sourceToken.isCancelled) sourceToken.cancel();
              return;
            }
            staging[segmentIndex] = response.elems;
            loadedSegments++;
            loadedCount += response.elems.length;
          },
          onError: (error, code) {
            if (stopped) return;
            final isLastEmpty =
                segmentIndex == totalSegments && part.validated && code == -304;
            if (isLastEmpty) {
              staging[segmentIndex] = <DanmakuElem>[];
              loadedSegments++;
              return;
            }
            failure = error.isEmpty ? 'gRPC ${code ?? 'unknown'}' : error;
            stopped = true;
            if (!sourceToken.isCancelled) sourceToken.cancel();
          },
        );
        active.add(future);
        future.whenComplete(() {
          active.remove(future);
          schedule();
        });
      }
    }

    schedule();
    while (active.isNotEmpty) {
      await Future.any(active);
    }

    final progress = DanmakuLoadProgress(
      status: failure != null
          ? DanmakuSourceStatus.failed
          : cancelled
          ? DanmakuSourceStatus.cancelled
          : DanmakuSourceStatus.ready,
      loadedSegments: loadedSegments,
      totalSegments: totalSegments,
      loadedCount: loadedCount,
      error: failure,
    );

    if (failure != null) {
      return SourceLoadOutcome.failed(progress, failure!);
    }
    if (cancelled || (cancelToken?.isCancelled ?? false)) {
      return SourceLoadOutcome.cancelled(
        progress.copyWith(
          status: DanmakuSourceStatus.cancelled,
          error: '已取消',
        ),
      );
    }

    final snapshot = SourceLoadSnapshot(
      sourceId: part.sourceId,
      bvid: part.bvid,
      cid: part.cid,
      totalSegments: totalSegments,
      loadedCount: loadedCount,
      rawSegments: staging,
    );
    return SourceLoadOutcome.ready(snapshot, progress);
  }

  Future<void> _loadSegment(
    SourcePartInfo part,
    int segmentIndex,
    CancelToken sourceToken, {
    required void Function(DmSegMobileReply response) onSuccess,
    required void Function(String error, int? code) onError,
  }) async {
    if (sourceToken.isCancelled) return;
    LoadingState<DmSegMobileReply> result;
    try {
      result = await _segmentLoader(
        cid: part.cid,
        segmentIndex: segmentIndex,
        cancelToken: sourceToken,
      );
    } catch (e) {
      if (!sourceToken.isCancelled) {
        onError(e.toString(), null);
      }
      return;
    }

    if (sourceToken.isCancelled) return;
    switch (result) {
      case Loading():
        onError('grpc loading', null);
      case Success(:final response):
        onSuccess(response);
      case Error(:final errMsg, :final code):
        onError(errMsg ?? '', code);
    }
  }

  Future<BatchLoadResult> loadBatch(
    Iterable<SourcePartInfo> parts, {
    CancelToken? cancelToken,
  }) async {
    final outcomes = <SourceLoadOutcome>[];
    for (final part in parts) {
      if (cancelToken?.isCancelled case true) {
        final total = part.hasValidDuration
            ? segmentCountForDuration(part.durationSeconds!)
            : 0;
        outcomes.add(
          SourceLoadOutcome.cancelled(
            DanmakuLoadProgress(
              status: DanmakuSourceStatus.cancelled,
              totalSegments: total,
            ),
          ),
        );
        continue;
      }
      outcomes.add(
        await loadSource(part, cancelToken: cancelToken),
      );
    }
    return BatchLoadResult(outcomes);
  }
}

String? _nonEmpty(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

Future<LoadingState<VideoDetailData>> _defaultVideoIntro(String bvid) =>
    VideoHttp.videoIntro(bvid: bvid);

Future<LoadingState<SearchVideoData>> _defaultVideoSearch(
  String keyword,
  int page,
) => SearchHttp.searchByType<SearchVideoData>(
  searchType: SearchType.video,
  keyword: keyword,
  page: page,
  onSuccess: (_) {},
);

Future<LoadingState<DmSegMobileReply>> _defaultSegmentLoader({
  required int cid,
  required int segmentIndex,
  CancelToken? cancelToken,
}) => DmGrpc.dmSegMobile(
  cid: cid,
  segmentIndex: segmentIndex,
  cancelToken: cancelToken,
);
