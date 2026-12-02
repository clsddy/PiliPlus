import 'dart:convert';

import 'package:PiliPlus/utils/id_utils.dart';

/// Current playing target. CID is mandatory; BV is optional for PGC targets.
class DanmakuTarget {
  const DanmakuTarget({
    required this.cid,
    this.bvid,
    this.durationMs,
  });

  final int cid;
  final String? bvid;
  final int? durationMs;

  String get key => '${bvid ?? ''}:$cid';

  bool get isValid => cid > 0;

  bool get hasKnownDuration => (durationMs ?? 0) > 0;

  DanmakuTarget withDurationMs(int? durationMs) =>
      DanmakuTarget(cid: cid, bvid: bvid, durationMs: durationMs);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'cid': cid,
    if (bvid case final bvid? when bvid.isNotEmpty) 'bvid': bvid,
    if (durationMs case final durationMs? when durationMs > 0)
      'durationMs': durationMs,
  };

  static DanmakuTarget? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final cid = _asInt(json['cid']);
    if (cid == null || cid <= 0) return null;
    final bvid = _asNonEmptyString(json['bvid']);
    final durationMs = _asInt(json['durationMs']);
    if (durationMs != null && durationMs < 0) return null;
    return DanmakuTarget(
      cid: cid,
      bvid: bvid,
      durationMs: durationMs,
    );
  }
}

enum DanmakuSourceStatus { idle, loading, ready, failed, cancelled }

/// 外部来源在渲染层的身份。原生弹幕不携带该对象。
class DanmakuSourceRef {
  const DanmakuSourceRef({
    required this.sourceId,
    required this.cid,
    required this.title,
  });

  final String sourceId;
  final int cid;
  final String title;

  @override
  String toString() => 'DanmakuSourceRef($sourceId)';
}

class DanmakuLoadProgress {
  const DanmakuLoadProgress({
    this.status = DanmakuSourceStatus.idle,
    this.loadedSegments = 0,
    this.totalSegments = 0,
    this.loadedCount = 0,
    this.error,
  });

  static const idle = DanmakuLoadProgress();

  final DanmakuSourceStatus status;
  final int loadedSegments;
  final int totalSegments;
  final int loadedCount;
  final String? error;

  bool get isReady => status == DanmakuSourceStatus.ready;
  bool get isFailed => status == DanmakuSourceStatus.failed;
  bool get isCancelled => status == DanmakuSourceStatus.cancelled;

  double get fraction {
    if (totalSegments <= 0) return 0;
    return (loadedSegments / totalSegments).clamp(0, 1);
  }

  DanmakuLoadProgress copyWith({
    DanmakuSourceStatus? status,
    int? loadedSegments,
    int? totalSegments,
    int? loadedCount,
    Object? error = _unset,
  }) {
    return DanmakuLoadProgress(
      status: status ?? this.status,
      loadedSegments: loadedSegments ?? this.loadedSegments,
      totalSegments: totalSegments ?? this.totalSegments,
      loadedCount: loadedCount ?? this.loadedCount,
      error: identical(error, _unset) ? this.error : error as String?,
    );
  }
}

const _unset = Object();

/// External source metadata + runtime progress.
///
/// Only [toJson] content is persisted; runtime progress/status is never saved.
class DanmakuSource {
  const DanmakuSource({
    required this.bvid,
    required this.cid,
    this.aid,
    this.title = '',
    this.partTitle,
    this.partPage,
    this.author,
    this.cover,
    this.offsetMs = 0,
    this.durationSeconds,
    this.progress = DanmakuLoadProgress.idle,
  });

  final String bvid;
  final int cid;
  final int? aid;
  final String title;
  final String? partTitle;
  final int? partPage;
  final String? author;
  final String? cover;
  final int offsetMs;
  final int? durationSeconds;
  final DanmakuLoadProgress progress;

  String get sourceId => '$bvid:$cid';

  bool get hasValidIdentity => cid > 0 && bvid.trim().isNotEmpty;

  bool get hasValidDuration => (durationSeconds ?? 0) > 0;

  /// 渲染层携带的来源身份，对应 `VideoDanmaku.sourceId/sourceCid/sourceTitle`。
  DanmakuSourceRef get ref => DanmakuSourceRef(
    sourceId: sourceId,
    cid: cid,
    title: title,
  );

  DanmakuSource copyWith({
    String? bvid,
    int? cid,
    int? aid,
    String? title,
    String? partTitle,
    int? partPage,
    String? author,
    String? cover,
    int? offsetMs,
    int? durationSeconds,
    DanmakuLoadProgress? progress,
  }) {
    return DanmakuSource(
      bvid: bvid ?? this.bvid,
      cid: cid ?? this.cid,
      aid: aid ?? this.aid,
      title: title ?? this.title,
      partTitle: partTitle ?? this.partTitle,
      partPage: partPage ?? this.partPage,
      author: author ?? this.author,
      cover: cover ?? this.cover,
      offsetMs: offsetMs ?? this.offsetMs,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      progress: progress ?? this.progress,
    );
  }

  DanmakuSource applyOffset(OffsetInput input) =>
      copyWith(offsetMs: input.offsetMs);

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{
      'sourceId': sourceId,
      'bvid': bvid,
      'cid': cid,
      'title': title,
      'offsetMs': offsetMs,
    };
    if (aid != null) json['aid'] = aid;
    if (partTitle != null) json['partTitle'] = partTitle;
    if (partPage != null) json['partPage'] = partPage;
    if (author != null) json['author'] = author;
    if (cover != null) json['cover'] = cover;
    if (durationSeconds != null) {
      json['durationSeconds'] = durationSeconds;
    }
    return json;
  }

  static DanmakuSource? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final bvid = _asNonEmptyString(json['bvid']);
    final cid = _asInt(json['cid']);
    if (bvid == null || cid == null || cid <= 0) return null;

    final sourceId = json['sourceId'];
    if (sourceId != null && sourceId != '$bvid:$cid') return null;

    final aid = _asInt(json['aid']);
    if (aid != null && aid <= 0) return null;

    final offsetMs = _asInt(json['offsetMs']);
    if (offsetMs == null && json.containsKey('offsetMs')) return null;

    final durationSeconds = _asInt(json['durationSeconds']);
    if (durationSeconds != null && durationSeconds < 0) return null;

    final partPage = _asInt(json['partPage']);
    if (partPage != null && partPage <= 0) return null;

    final title = _asNonEmptyString(json['title']) ?? '';
    final partTitle = _asNonEmptyString(json['partTitle']);
    final author = _asNonEmptyString(json['author']);
    final cover = _asNonEmptyString(json['cover']);

    return DanmakuSource(
      bvid: bvid,
      cid: cid,
      aid: aid,
      title: title,
      partTitle: partTitle,
      partPage: partPage,
      author: author,
      cover: cover,
      offsetMs: offsetMs ?? 0,
      durationSeconds: durationSeconds,
    );
  }
}

enum SourceAddResult { added, replaced, rejectedTargetCid, rejectedInvalid }

/// In-memory source list. CID is the dedup key across BV changes.
class DanmakuSourceCollection {
  DanmakuSourceCollection([Iterable<DanmakuSource> sources = const []])
    : _sources = List.of(sources);

  final List<DanmakuSource> _sources;

  List<DanmakuSource> get sources => List.unmodifiable(_sources);

  int get length => _sources.length;

  bool get isEmpty => _sources.isEmpty;

  DanmakuSource? byCid(int cid) {
    for (final source in _sources) {
      if (source.cid == cid) return source;
    }
    return null;
  }

  DanmakuSource? bySourceId(String sourceId) {
    for (final source in _sources) {
      if (source.sourceId == sourceId) return source;
    }
    return null;
  }

  SourceAddResult upsert(
    DanmakuSource source, {
    required DanmakuTarget target,
  }) {
    if (!source.hasValidIdentity) return SourceAddResult.rejectedInvalid;
    if (source.cid == target.cid) return SourceAddResult.rejectedTargetCid;

    final index = _sources.indexWhere((item) => item.cid == source.cid);
    if (index >= 0) {
      _sources[index] = source;
      return SourceAddResult.replaced;
    }
    _sources.add(source);
    return SourceAddResult.added;
  }

  bool removeByCid(int cid) {
    final index = _sources.indexWhere((item) => item.cid == cid);
    if (index < 0) return false;
    _sources.removeAt(index);
    return true;
  }

  void clear() => _sources.clear();
}

enum OffsetDirection { advance, delay }

/// UI input "提前/推迟 + 数值", normalized to a signed millisecond offset.
class OffsetInput {
  OffsetInput.milliseconds({
    required this.direction,
    required int milliseconds,
  }) : milliseconds = _checkNonNegative(milliseconds);

  OffsetInput.seconds({
    required this.direction,
    required int seconds,
  }) : milliseconds = _checkNonNegative(seconds) * 1000;

  const OffsetInput.zero()
    : direction = OffsetDirection.delay,
      milliseconds = 0;

  final OffsetDirection direction;
  final int milliseconds;

  int get offsetMs =>
      direction == OffsetDirection.advance ? -milliseconds : milliseconds;

  static int _checkNonNegative(int value) {
    if (value < 0) {
      throw ArgumentError.value(value, 'value', 'must be non-negative');
    }
    return value;
  }
}

/// Pure time conversion. Every call starts from raw progress; old offsets are
/// never added to a previous result.
abstract final class DanmakuTimeline {
  static int? resolveProgressMs({
    required int rawProgressMs,
    required int offsetMs,
    int? targetDurationMs,
  }) {
    if (rawProgressMs < 0) return null;
    final value = rawProgressMs + offsetMs;
    if (value < 0) return null;
    if (targetDurationMs != null &&
        targetDurationMs > 0 &&
        value > targetDurationMs) {
      return null;
    }
    return value;
  }

  static int bucketIndex(int progressMs) {
    if (progressMs < 0) return -1;
    return progressMs ~/ 100;
  }

  static List<int?> rebuildProgressMs(
    Iterable<int> rawProgressMs, {
    required int offsetMs,
    int? targetDurationMs,
  }) {
    return rawProgressMs
        .map(
          (raw) => resolveProgressMs(
            rawProgressMs: raw,
            offsetMs: offsetMs,
            targetDurationMs: targetDurationMs,
          ),
        )
        .toList(growable: false);
  }
}

/// Versioned session metadata. Body text and runtime state are excluded.
class DanmakuTargetSession {
  DanmakuTargetSession({
    required this.targetCid,
    this.targetBvid,
    required this.updatedAtMs,
    Iterable<DanmakuSource> sources = const [],
  }) : version = schemaVersion,
       sources = List.unmodifiable(sources);

  static const int schemaVersion = 1;

  final int version;
  final String? targetBvid;
  final int targetCid;
  final int updatedAtMs;
  final List<DanmakuSource> sources;

  /// 会话键：与 [DanmakuTarget.key] 一致（BV 可空，CID 必填）。
  String get key => '${targetBvid ?? ''}:$targetCid';

  DanmakuTarget get target => DanmakuTarget(cid: targetCid, bvid: targetBvid);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'version': version,
    if (targetBvid case final targetBvid? when targetBvid.isNotEmpty)
      'targetBvid': targetBvid,
    'targetCid': targetCid,
    'updatedAt': updatedAtMs,
    'sources': sources.map((source) => source.toJson()).toList(),
  };

  static DanmakuTargetSession? tryFromJson(Object? json) {
    if (json is! Map) return null;
    if (_asInt(json['version']) != schemaVersion) return null;

    final targetCid = _asInt(json['targetCid']);
    if (targetCid == null || targetCid <= 0) return null;

    final targetBvid = _asNonEmptyString(json['targetBvid']);
    final updatedAtMs = _asInt(json['updatedAt']);
    if (updatedAtMs == null || updatedAtMs < 0) return null;

    final rawSources = json['sources'];
    if (rawSources is! List) return null;

    final target = DanmakuTarget(cid: targetCid, bvid: targetBvid);
    final collection = DanmakuSourceCollection();
    for (final rawSource in rawSources) {
      final source = DanmakuSource.tryFromJson(rawSource);
      if (source == null) continue;
      final result = collection.upsert(source, target: target);
      if (result == SourceAddResult.rejectedTargetCid ||
          result == SourceAddResult.rejectedInvalid) {
        continue;
      }
    }

    return DanmakuTargetSession(
      targetCid: targetCid,
      targetBvid: targetBvid,
      updatedAtMs: updatedAtMs,
      sources: collection.sources,
    );
  }
}

/// 版本化会话集合：一个存储键内按目标保存，最近 [maxTargets] 个目标。
///
/// 只承载 [DanmakuTargetSession]（来源元数据），不含弹幕正文、原始分段或
/// 任何运行期进度；解码逐条校验，坏条目只跳过自己，不影响其他会话。
class DanmakuSessionBook {
  DanmakuSessionBook([Map<String, DanmakuTargetSession>? sessions])
    : sessions = <String, DanmakuTargetSession>{...?sessions};

  static const int schemaVersion = 1;

  /// 最近目标数量上限（LRU）。
  static const int maxTargets = 20;

  final Map<String, DanmakuTargetSession> sessions;

  int get length => sessions.length;

  bool get isEmpty => sessions.isEmpty;

  DanmakuTargetSession? operator [](String key) => sessions[key];

  /// 写入或替换一个目标；来源被清空等价于删除该目标，避免清空后又被恢复。
  void upsert(DanmakuTargetSession session) {
    if (session.sources.isEmpty) {
      sessions.remove(session.key);
      return;
    }
    sessions[session.key] = session;
  }

  bool remove(String key) => sessions.remove(key) != null;

  /// 按 `updatedAt` 只保留最近 [maxTargets] 个目标，超出的移除最旧项。
  void trim([int maxTargets = DanmakuSessionBook.maxTargets]) {
    if (maxTargets <= 0) {
      sessions.clear();
      return;
    }
    if (sessions.length <= maxTargets) return;
    final keys = sessions.keys.toList(growable: false)
      ..sort((a, b) {
        final byTime = sessions[b]!.updatedAtMs.compareTo(
          sessions[a]!.updatedAtMs,
        );
        return byTime != 0 ? byTime : a.compareTo(b);
      });
    for (final key in keys.skip(maxTargets)) {
      sessions.remove(key);
    }
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'version': schemaVersion,
    'targets': <String, dynamic>{
      for (final entry in sessions.entries) entry.key: entry.value.toJson(),
    },
  };

  String encode() => jsonEncode(toJson());

  /// 解码并逐条校验；任何一层失败都按“没有可用会话”降级，绝不抛出。
  static DanmakuSessionBook decode(Object? raw) {
    final book = DanmakuSessionBook();
    if (raw is! String || raw.trim().isEmpty) return book;
    Object? parsed;
    try {
      parsed = jsonDecode(raw);
    } catch (_) {
      return book;
    }
    if (parsed is! Map) return book;
    if (_asInt(parsed['version']) != schemaVersion) return book;
    final targets = parsed['targets'];
    if (targets is! Map) return book;
    for (final entry in targets.entries) {
      final key = entry.key;
      if (key is! String) continue;
      final session = DanmakuTargetSession.tryFromJson(entry.value);
      if (session == null) continue;
      // 键与内容不一致视为损坏条目：跳过它，其他会话照常可用。
      if (session.key != key) continue;
      if (session.sources.isEmpty) continue;
      book.sessions[key] = session;
    }
    return book;
  }
}

sealed class DanmakuSourceInput {
  const DanmakuSourceInput();

  static DanmakuSourceInput parse(String raw) {
    final input = raw.trim();
    if (input.isEmpty) return const KeywordSourceInput('');

    final match = IdUtils.matchAvorBv(input: input);
    if (match.bv case final bvid?) {
      return DirectSourceInput(bvid: bvid);
    }
    if (match.av case final aid?) {
      return DirectSourceInput(bvid: IdUtils.av2bv(aid));
    }
    return KeywordSourceInput(input);
  }
}

class DirectSourceInput extends DanmakuSourceInput {
  const DirectSourceInput({required this.bvid});

  final String bvid;
}

class KeywordSourceInput extends DanmakuSourceInput {
  const KeywordSourceInput(this.keyword);

  final String keyword;

  bool get isEmpty => keyword.isEmpty;
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num && value == value.toInt()) return value.toInt();
  return null;
}

String? _asNonEmptyString(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}
