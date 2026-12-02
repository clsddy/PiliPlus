import 'dart:async';
import 'dart:collection';
import 'dart:io' show File;

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/controller.dart'
    show DanmakuPlaybackHost;
import 'package:PiliPlus/pages/video/danmaku_merge/model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/repository.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/screen_removal.dart';
import 'package:PiliPlus/utils/danmaku_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as path;

typedef NativeDmSegmentLoader =
    Future<LoadingState<DmSegMobileReply>> Function({
      required int cid,
      required int segmentIndex,
    });

/// 播放器侧弹幕设置。控制器只依赖这份窄接口，便于在测试中构造。
class DanmakuPlaybackSettings {
  const DanmakuPlaybackSettings({
    required this.mergeDanmaku,
    required this.isLogin,
    required this.midHash,
    required this.filters,
    required this.onDisabledByUp,
  });

  /// 同文弹幕计数合并（既有 `mergeDanmaku` 设置，非多源功能）。
  final bool mergeDanmaku;

  final bool isLogin;

  final String midHash;

  /// 读取当前屏蔽规则；每次入库/本地重建都重新读取，以便使用最新规则。
  final RuleFilter Function() filters;

  /// 服务端返回 `state == 1`（UP 主关闭弹幕）时回调。
  final void Function(int cid) onDisabledByUp;
}

/// 播放侧弹幕宿主：原生桶、外部来源桶、合流读取与当前屏幕定向移除。
///
/// 原生路径在没有外部来源时保持原有行为；外部来源按原始服务端分段克隆、
/// 应用偏移、过滤后写入各来源独立的 100ms 桶，提交时整体替换。
class PlDanmakuController implements DanmakuPlaybackHost {
  PlDanmakuController({
    required this.cid,
    required this.settings,
    this.isFileSource = false,
    this.fileDirectory,
    NativeDmSegmentLoader? segmentLoader,
    int elementBatchSize = 2000,
  }) : _segmentLoader = segmentLoader ?? _defaultSegmentLoader,
       _elementBatchSize = elementBatchSize {
    if (elementBatchSize <= 0) {
      throw ArgumentError.value(
        elementBatchSize,
        'elementBatchSize',
        'must be positive',
      );
    }
  }

  /// 本宿主承载的目标 CID。
  final int cid;

  final DanmakuPlaybackSettings settings;

  final bool isFileSource;

  /// 本地文件弹幕目录（仅 [isFileSource] 为 true 时使用）。
  final String? Function()? fileDirectory;

  final NativeDmSegmentLoader _segmentLoader;
  final int _elementBatchSize;

  /// 原生弹幕桶（100ms）。
  final Map<int, List<DanmakuElem>> _dmSegMap = HashMap();

  // 已请求的段落标记
  late final Set<int> _requestedSeg = HashSet();

  bool _disposed = false;
  int? _targetDurationMs;

  /// 当前屏幕控制器（由视图在 `DanmakuScreen.createdController` 中注入）。
  DanmakuController<DanmakuExtra>? _screenController;

  /// 外部来源桶，key 为 `bvid:cid`。
  final Map<String, _ExternalBucket> _external = <String, _ExternalBucket>{};

  /// 每个来源的构建令牌，用于丢弃迟到的重建结果。
  final Map<String, int> _externalBuildToken = <String, int>{};

  bool get isDisposed => _disposed;

  @override
  int get danmakuCid => cid;

  set screenController(DanmakuController<DanmakuExtra>? value) =>
      _screenController = value;

  @visibleForTesting
  int get nativeDanmakuCount {
    var count = 0;
    for (final list in _dmSegMap.values) {
      count += list.length;
    }
    return count;
  }

  @visibleForTesting
  List<DanmakuElem>? nativeBucketAt(int progress) => _dmSegMap[progress ~/ 100];

  @visibleForTesting
  Iterable<String> get externalSourceIds => _external.keys;

  @visibleForTesting
  DanmakuSource? externalSourceOf(String sourceId) =>
      _external[sourceId]?.source;

  @visibleForTesting
  int externalDanmakuCount(String sourceId) => _external[sourceId]?.count ?? 0;

  @visibleForTesting
  List<DanmakuElem>? externalBucketAt(String sourceId, int progress) =>
      _external[sourceId]?.buckets[progress ~/ 100];

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _dmSegMap.clear();
    _requestedSeg.clear();
    _external.clear();
    _externalBuildToken.clear();
    _screenController = null;
  }

  // ------------------------------------------------------------------ 原生

  Future<void> queryDanmaku(int segmentIndex) async {
    if (isFileSource || _disposed) {
      return;
    }
    if (_requestedSeg.contains(segmentIndex)) {
      return;
    }
    _requestedSeg.add(segmentIndex);
    final res = await _segmentLoader(
      cid: cid,
      segmentIndex: segmentIndex + 1,
    );

    // 宿主已销毁：迟到结果不得写入已清空集合，也不得再发状态通知。
    if (_disposed) return;

    if (res case Success(:final response)) {
      if (response.state == 1) {
        settings.onDisabledByUp(cid);
      }
      handleDanmaku(response.elems);
    } else {
      _requestedSeg.remove(segmentIndex);
    }
  }

  /// 原生入口：过滤、同文计数、写桶与外部来源共用同一条内部路径。
  void handleDanmaku(List<DanmakuElem> elems) {
    if (elems.isEmpty || _disposed) return;
    final sink = _newSink(_dmSegMap);
    for (final element in elems) {
      sink.add(element);
    }
  }

  // ------------------------------------------------------------------ 读取

  List<DanmakuElem>? getCurrentDanmaku(int progress) {
    if (_disposed) return null;

    if (isFileSource) {
      initFileDmIfNeeded();
      final native = _dmSegMap[progress ~/ 100];
      if (_external.isEmpty) return native;
      return _mergeExternal(progress, native);
    }

    final int segmentIndex = DmUtils.calcSegment(progress);
    if (!_requestedSeg.contains(segmentIndex)) {
      queryDanmaku(segmentIndex);
      // 无外部来源：保持原行为，本 tick 返回 null。
      if (_external.isEmpty) return null;
    }

    final native = _dmSegMap[progress ~/ 100];
    if (_external.isEmpty) return native;
    return _mergeExternal(progress, native);
  }

  /// 只合并原生桶与各外部来源的“同一个”当前桶，不扫描历史数据。
  List<DanmakuElem>? _mergeExternal(int progress, List<DanmakuElem>? native) {
    final index = progress ~/ 100;
    List<DanmakuElem>? merged = native;
    for (final bucket in _external.values) {
      final list = bucket.buckets[index];
      if (list == null || list.isEmpty) continue;
      merged = merged == null ? list : <DanmakuElem>[...merged, ...list];
    }
    return merged;
  }

  /// 读取某条弹幕的来源身份；原生弹幕返回 null。
  DanmakuSourceRef? sourceRefOf(DanmakuElem elem) {
    if (_external.isEmpty) return null;
    for (final bucket in _external.values) {
      if (bucket.refs.containsKey(elem)) return bucket.ref;
    }
    return null;
  }

  // ------------------------------------------------------------------ 宿主

  @override
  void updateTargetDuration(int? durationMs) {
    if (_disposed || durationMs == null || durationMs <= 0) return;
    _targetDurationMs = durationMs;
  }

  @override
  Future<bool> attachExternalSource({
    required DanmakuSource source,
    required SourceLoadSnapshot snapshot,
  }) async {
    if (_disposed) return false;
    final sourceId = source.sourceId;
    final token = (_externalBuildToken[sourceId] ?? 0) + 1;
    _externalBuildToken[sourceId] = token;

    final built = await _buildExternalBuckets(source, snapshot, token);
    if (built == null || _disposed || _externalBuildToken[sourceId] != token) {
      return false;
    }

    // 一次性替换该来源的数据桶，旧偏移不会累加。
    _external[sourceId] = _ExternalBucket(
      source: source,
      snapshot: snapshot,
      buckets: built.buckets,
      refs: built.refs,
      count: built.count,
    );
    _removeSourceFromScreen(sourceId);
    return true;
  }

  @override
  Future<bool> rebuildExternalSource(String sourceId) async {
    if (_disposed) return false;
    final bucket = _external[sourceId];
    if (bucket == null) return false;
    return attachExternalSource(
      source: bucket.source,
      snapshot: bucket.snapshot,
    );
  }

  @override
  void detachExternalSource(String sourceId) {
    if (_external.remove(sourceId) == null) return;
    _externalBuildToken[sourceId] = (_externalBuildToken[sourceId] ?? 0) + 1;
    _removeSourceFromScreen(sourceId);
  }

  @override
  void detachAllExternalSources() {
    if (_external.isEmpty) return;
    final sourceIds = _external.keys.toList(growable: false);
    _external.clear();
    for (final sourceId in sourceIds) {
      _externalBuildToken[sourceId] = (_externalBuildToken[sourceId] ?? 0) + 1;
      _removeSourceFromScreen(sourceId);
    }
  }

  void _removeSourceFromScreen(String sourceId) {
    final controller = _screenController;
    if (controller == null) return;
    removeDanmakuSourceFromScreen(controller, sourceId);
  }

  // ------------------------------------------------------------------ 转换

  _DanmakuBucketSink _newSink(Map<int, List<DanmakuElem>> target) =>
      _DanmakuBucketSink(
        target: target,
        mergeDanmaku: settings.mergeDanmaku,
        isLogin: settings.isLogin,
        midHash: settings.midHash,
        filters: settings.filters(),
      );

  /// 按原始服务端分段克隆、平移、过滤并建立暂存桶。
  ///
  /// 同文计数与过滤按原始分段独立执行；转换、过滤和写桶都在段内有界分批
  /// 让出事件循环（单段可能超过一万条）。
  Future<_BuiltExternal?> _buildExternalBuckets(
    DanmakuSource source,
    SourceLoadSnapshot snapshot,
    int token,
  ) async {
    final buckets = <int, List<DanmakuElem>>{};
    final refs = HashMap<DanmakuElem, DanmakuSourceRef>.identity();
    final ref = source.ref;
    final targetDurationMs = _targetDurationMs;
    final segmentIndexes = snapshot.rawSegments.keys.toList()..sort();
    var processed = 0;
    var count = 0;

    for (final segmentIndex in segmentIndexes) {
      final raw = snapshot.rawSegments[segmentIndex]!;
      if (raw.isEmpty) continue;
      final sink = _newSink(buckets);
      for (final item in raw) {
        final adjusted = DanmakuTimeline.resolveProgressMs(
          rawProgressMs: item.progress,
          offsetMs: source.offsetMs,
          targetDurationMs: targetDurationMs,
        );
        if (adjusted != null) {
          // 原始分段永不被改写：先克隆再原地改 isSelf/count/progress。
          final clone = item.clone()..progress = adjusted;
          if (sink.add(clone)) {
            refs[clone] = ref;
            count++;
          }
        }
        processed++;
        if (processed % _elementBatchSize == 0) {
          await Future<void>.delayed(Duration.zero);
          if (_disposed || _externalBuildToken[source.sourceId] != token) {
            return null;
          }
        }
      }
    }

    return _BuiltExternal(buckets: buckets, refs: refs, count: count);
  }

  // ------------------------------------------------------------------ 本地文件

  bool _fileDmLoaded = false;

  void initFileDmIfNeeded() {
    if (_disposed || _fileDmLoaded) return;
    _fileDmLoaded = true;
    _initFileDm();
  }

  @pragma('vm:notify-debugger-on-exception')
  Future<void> _initFileDm() async {
    try {
      final directory = fileDirectory?.call();
      if (directory == null) return;
      final file = File(path.join(directory, PathUtils.danmakuName));
      if (!file.existsSync()) return;
      final bytes = await file.readAsBytes();
      if (_disposed || bytes.isEmpty) return;
      final elem = DmSegMobileReply.fromBuffer(bytes).elems;
      handleDanmaku(elem);
    } catch (e, s) {
      Utils.reportError(e, s);
    }
  }
}

Future<LoadingState<DmSegMobileReply>> _defaultSegmentLoader({
  required int cid,
  required int segmentIndex,
}) => DmGrpc.dmSegMobile(cid: cid, segmentIndex: segmentIndex);

/// 原生与外部来源共用的“过滤 → 同文计数 → 写桶”流程。
class _DanmakuBucketSink {
  _DanmakuBucketSink({
    required this.target,
    required this.mergeDanmaku,
    required this.isLogin,
    required this.midHash,
    required this.filters,
  }) : shouldFilter = filters.count != 0;

  final Map<int, List<DanmakuElem>> target;
  final bool mergeDanmaku;
  final bool isLogin;
  final String midHash;
  final RuleFilter filters;
  final bool shouldFilter;

  /// 同文计数按“一个来源的一个原始分段”独立，避免跨来源误判重复。
  final HashMap<String, DanmakuElem> uniques = HashMap<String, DanmakuElem>();

  /// 返回是否写入桶。
  bool add(DanmakuElem element) {
    if (isLogin) {
      element.isSelf = element.midHash == midHash;
    }

    if (!element.isSelf) {
      if (mergeDanmaku) {
        final elem = uniques[element.content];
        if (elem == null) {
          uniques[element.content] = element..count = 1;
        } else {
          elem.count++;
          return false;
        }
      }

      if (shouldFilter && filters.remove(element)) {
        return false;
      }
    }

    final int pos = element.progress ~/ 100; //每0.1秒存储一次
    (target[pos] ??= <DanmakuElem>[]).add(element);
    return true;
  }
}

class _ExternalBucket {
  const _ExternalBucket({
    required this.source,
    required this.snapshot,
    required this.buckets,
    required this.refs,
    required this.count,
  });

  final DanmakuSource source;
  final SourceLoadSnapshot snapshot;
  final Map<int, List<DanmakuElem>> buckets;
  final Map<DanmakuElem, DanmakuSourceRef> refs;
  final int count;

  DanmakuSourceRef get ref => source.ref;
}

class _BuiltExternal {
  const _BuiltExternal({
    required this.buckets,
    required this.refs,
    required this.count,
  });

  final Map<int, List<DanmakuElem>> buckets;
  final Map<DanmakuElem, DanmakuSourceRef> refs;
  final int count;
}
