/// 有效时长顺延的纯逻辑：文本解析、来源优先级、累计顺延、输入记忆。
///
/// 本文件不依赖 Flutter、播放器或网络，可在不启动播放器的前提下被单元测试
/// 覆盖（设计第 13 节）。UI 只负责把文本交给 [PartAlignment.compute]，
/// 再把结果写回各分 P 的独立偏移。
library;

import 'dart:async';
import 'dart:convert';

/// 有效时长的取值来源，按规格给出的优先级排列。
enum EffectiveDurationOrigin {
  /// 每 P 等长时长。
  equalLength,

  /// 逐 P 填写的时长。
  perPart,

  /// 本集有效时长按总分 P 数均分。
  totalAverage,

  /// 无任何有效值，该分 P 不参与累计。
  none,
}

/// 参与对齐计算的分 P。
///
/// [bilibiliDurationSeconds] 只用于界面上的“B 站片长”对照，
/// [PartAlignment.compute] 完全忽略它：B 站片长不得成为候选值。
class AlignedPart {
  const AlignedPart({
    required this.cid,
    required this.page,
    this.bilibiliDurationSeconds,
  });

  final int cid;
  final int page;

  /// 仅作对照展示；不参与任何顺延计算。
  final int? bilibiliDurationSeconds;
}

/// 单个分 P 的计算明细。
class PartAlignmentEntry {
  const PartAlignmentEntry({
    required this.cid,
    required this.page,
    required this.selected,
    required this.perPartText,
    required this.perPartInvalid,
    required this.effectiveSeconds,
    required this.origin,
    required this.offsetSeconds,
  });

  final int cid;
  final int page;

  /// 是否已勾选进入合并范围。
  final bool selected;

  /// 逐 P 输入的原始文本（已 trim，可能为空）。
  final String perPartText;

  /// 有输入但无法解析；不得当作零秒参与计算。
  final bool perPartInvalid;

  /// 该分 P 的有效时长；为空表示不参与累计。
  final int? effectiveSeconds;

  final EffectiveDurationOrigin origin;

  /// 顺延（秒）。只有已勾选且有效的分 P 才有值；首个为 0。
  final int? offsetSeconds;
}

/// 一次计算的完整结果。每次计算都从当前输入重新得出，不叠加历史结果。
class PartAlignmentResult {
  const PartAlignmentResult({
    required this.entries,
    required this.equalLengthSeconds,
    required this.totalLengthSeconds,
    required this.equalLengthInvalid,
    required this.totalLengthInvalid,
    required this.selectedEffectiveTotalSeconds,
    required this.selectedEffectiveCount,
    required this.hasOverflow,
  });

  /// 按分 P 原始顺序（page 升序）排列。
  final List<PartAlignmentEntry> entries;

  final int? equalLengthSeconds;
  final int? totalLengthSeconds;
  final bool equalLengthInvalid;
  final bool totalLengthInvalid;

  /// 已勾选且有效的分 P 有效时长合计；溢出时只含可累计的前缀。
  final int selectedEffectiveTotalSeconds;

  /// 已勾选且有效的分 P 数量。
  final int selectedEffectiveCount;

  /// 累计超出可表示范围；此时后续分 P 的顺延不可计算。
  final bool hasOverflow;

  /// 是否至少提供了一个可用的有效时长（> 0）。
  bool get hasUsableInput {
    if ((equalLengthSeconds ?? 0) > 0) return true;
    if ((totalLengthSeconds ?? 0) > 0) return true;
    return entries.any(
      (entry) =>
          (const PartAlignmentParser().parseSeconds(entry.perPartText) ?? 0) >
          0,
    );
  }

  /// 已选有效时长合计与本集有效时长相差超过两秒。
  ///
  /// 按规格的字面要求判定：未勾选任何分 P 时合计为 0，仍然属于不一致，
  /// 因此不会因为“还没勾选”而跳过提示。
  bool get isInconsistentWithTotal {
    final total = totalLengthSeconds;
    if (total == null || total <= 0) return false;
    final diff = selectedEffectiveTotalSeconds - total;
    return diff.abs() > 2;
  }

  PartAlignmentEntry? entryOf(int cid) {
    for (final entry in entries) {
      if (entry.cid == cid) return entry;
    }
    return null;
  }

  /// 需要写回各分 P 的独立偏移（毫秒）。无顺延的分 P 不出现在结果里。
  Map<int, int> get offsetsMs => <int, int>{
    for (final entry in entries)
      if (entry.offsetSeconds case final seconds?) entry.cid: seconds * 1000,
  };
}

/// 纯计算入口。
abstract final class PartAlignment {
  /// 累计可达的秒数上限：保证秒换算毫秒后仍在 64 位整数内。
  static const int maxSeconds = 9223372036854775;

  /// 按“等长 > 逐 P > 总时长均分”的优先级计算每 P 有效时长，
  /// 并按已选且有效的分 P 累计顺延。
  ///
  /// 未勾选或无效分 P 不产生顺延，也不参与累计；首个满足条件的分 P 偏移为 0。
  static PartAlignmentResult compute({
    required List<AlignedPart> parts,
    required Set<int> selectedCids,
    String? equalLengthText,
    String? totalLengthText,
    Map<int, String> perPartTexts = const <int, String>{},
  }) {
    final ordered =
        <(int, AlignedPart)>[
          for (var index = 0; index < parts.length; index++)
            (index, parts[index]),
        ]..sort((a, b) {
          final byPage = a.$2.page.compareTo(b.$2.page);
          return byPage != 0 ? byPage : a.$1.compareTo(b.$1);
        });

    const parser = PartAlignmentParser();
    final equalParsed = parser.parseSeconds(equalLengthText);
    final equalInvalid = parser.isInvalid(equalLengthText);
    final totalParsed = parser.parseSeconds(totalLengthText);
    final totalInvalid = parser.isInvalid(totalLengthText);

    final equal = (equalParsed ?? 0) > 0 ? equalParsed : null;
    final total = (totalParsed ?? 0) > 0 ? totalParsed : null;
    final average = (total != null && ordered.isNotEmpty)
        ? total ~/ ordered.length
        : null;
    final usableAverage = (average ?? 0) > 0 ? average : null;

    final entries = <PartAlignmentEntry>[];
    var running = 0;
    var broken = false;
    var effectiveCount = 0;

    for (final (_, part) in ordered) {
      final raw = perPartTexts[part.cid];
      final perParsed = parser.parseSeconds(raw);
      final perInvalid = parser.isInvalid(raw);
      final hasPerPartInput = (raw ?? '').trim().isNotEmpty;
      final selected = selectedCids.contains(part.cid);

      final int? effective;
      final EffectiveDurationOrigin origin;
      if (equal != null) {
        effective = equal;
        origin = EffectiveDurationOrigin.equalLength;
      } else if (perInvalid || (hasPerPartInput && (perParsed ?? 0) <= 0)) {
        // 填了但不可用（无法解析或是 0）：该分 P 本次没有有效时长，
        // 不得回退到总时长均分；只有空输入/未填写才允许均分。
        effective = null;
        origin = EffectiveDurationOrigin.none;
      } else if ((perParsed ?? 0) > 0) {
        effective = perParsed;
        origin = EffectiveDurationOrigin.perPart;
      } else if (usableAverage != null) {
        effective = usableAverage;
        origin = EffectiveDurationOrigin.totalAverage;
      } else {
        effective = null;
        origin = EffectiveDurationOrigin.none;
      }

      int? offset;
      if (selected && effective != null) {
        effectiveCount++;
        if (broken) {
          // 累计已溢出：继续累加会得到错误增量，宁可不给结果。
          offset = null;
        } else {
          offset = running;
          if (effective > maxSeconds - running) {
            broken = true;
          } else {
            running += effective;
          }
        }
      }

      entries.add(
        PartAlignmentEntry(
          cid: part.cid,
          page: part.page,
          selected: selected,
          perPartText: (raw ?? '').trim(),
          perPartInvalid: perInvalid,
          effectiveSeconds: effective,
          origin: origin,
          offsetSeconds: offset,
        ),
      );
    }

    return PartAlignmentResult(
      entries: List<PartAlignmentEntry>.unmodifiable(entries),
      equalLengthSeconds: equal,
      totalLengthSeconds: total,
      equalLengthInvalid: equalInvalid,
      totalLengthInvalid: totalInvalid,
      selectedEffectiveTotalSeconds: running,
      selectedEffectiveCount: effectiveCount,
      hasOverflow: broken,
    );
  }
}

/// 有效时长文本解析。
///
/// 先去除首尾空白，只接受：
/// - 非负整数秒（`420`）；
/// - `mm:ss`（秒必须为 0…59）；
/// - `hh:mm:ss`（分、秒必须为 0…59）。
///
/// 负数、小数、额外冒号、缺段、分秒越界与毫秒换算溢出都返回 `null`，
/// 不会被静默当成零或被错误进位。
class PartAlignmentParser {
  const PartAlignmentParser();

  static const int maxSeconds = PartAlignment.maxSeconds;

  static final RegExp _pattern = RegExp(r'^(\d+)(?::(\d+))?(?::(\d+))?$');

  /// 解析为秒；无效输入返回 `null`（`0` 是合法解析结果但不算有效时长）。
  int? parseSeconds(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return null;
    final match = _pattern.firstMatch(text);
    if (match == null) return null;

    final first = int.tryParse(match.group(1)!);
    if (first == null) return null;

    final second = match.group(2);
    final third = match.group(3);

    // 纯数字：非负整数秒。
    if (second == null) {
      return first > maxSeconds ? null : first;
    }

    final secondValue = int.tryParse(second);
    if (secondValue == null || secondValue > 59) return null;

    // mm:ss：分钟不限，秒必须 0…59。
    if (third == null) {
      if (first > maxSeconds ~/ 60) return null;
      final total = first * 60 + secondValue;
      return total > maxSeconds ? null : total;
    }

    // hh:mm:ss：小时不限，分、秒必须 0…59。
    final thirdValue = int.tryParse(third);
    if (thirdValue == null || thirdValue > 59) return null;
    if (first > maxSeconds ~/ 3600) return null;
    final total = first * 3600 + secondValue * 60 + thirdValue;
    return total > maxSeconds ? null : total;
  }

  /// 是否“有输入但无法解析”。空输入不算无效（表示未填写）。
  bool isInvalid(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return false;
    return parseSeconds(text) == null;
  }
}

/// 输入记忆：本集有效时长与每 P 等长时长按来源 BV 保存。
///
/// 逐 P 填写的有效时长只属于当前编辑会话，不进入该对象，也不持久化。
class PartAlignmentDraft {
  const PartAlignmentDraft({this.equalLength, this.totalLength});

  /// 已 trim 的原始输入；只有可解析且大于零时才会被保存。
  final String? equalLength;
  final String? totalLength;

  bool get isEmpty => equalLength == null && totalLength == null;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'equal': ?equalLength,
    'total': ?totalLength,
  };

  /// 无效字段被丢弃；两项都无效时返回 `null`（整条存储忽略）。
  static PartAlignmentDraft? tryFromJson(Object? json) {
    if (json is! Map) return null;
    const parser = PartAlignmentParser();
    String? read(String key) {
      final value = json[key];
      if (value is! String) return null;
      final trimmed = value.trim();
      if ((parser.parseSeconds(trimmed) ?? 0) <= 0) return null;
      return trimmed;
    }

    final draft = PartAlignmentDraft(
      equalLength: read('equal'),
      totalLength: read('total'),
    );
    return draft.isEmpty ? null : draft;
  }
}

/// 窄存储接口：只按来源 BV 保存两项输入。
///
/// 实现不得写入 `SourcePartInfo`、弹幕正文或任何临时任务状态。
abstract class PartAlignmentStore {
  PartAlignmentDraft? read(String bvid);

  Future<void> write(String bvid, PartAlignmentDraft draft);
}

/// 窄存储的内存实现：测试夹具，也可作为无持久化时的降级实现。
class MemoryPartAlignmentStore implements PartAlignmentStore {
  MemoryPartAlignmentStore([Map<String, PartAlignmentDraft>? entries])
    : _entries = <String, PartAlignmentDraft>{...?entries};

  final Map<String, PartAlignmentDraft> _entries;

  /// 便于测试断言“是否写、写了几次”。
  int writeCount = 0;

  Map<String, PartAlignmentDraft> get entries =>
      Map<String, PartAlignmentDraft>.unmodifiable(_entries);

  @override
  PartAlignmentDraft? read(String bvid) => _entries[bvid];

  @override
  Future<void> write(String bvid, PartAlignmentDraft draft) async {
    writeCount++;
    if (draft.isEmpty) {
      _entries.remove(bvid);
    } else {
      // 先移除再写入，保持 Map 顺序即最近写入顺序，便于按最旧淘汰。
      _entries
        ..remove(bvid)
        ..[bvid] = draft;
    }
  }
}

/// 单个存储键的编解码：`{"version":1,"entries":{"BV1xx":{...}}}`。
///
/// 与存储实现分离，便于在没有 Hive 的环境里验证逐条校验与坏数据隔离。
abstract final class PartAlignmentCodec {
  static const int version = 1;

  /// 单键最多保留的来源数，避免窄存储无界增长。
  static const int maxEntries = 50;

  static String encode(Map<String, PartAlignmentDraft> entries) {
    final encoded = <String, dynamic>{};
    for (final entry in entries.entries) {
      if (entry.key.trim().isEmpty || entry.value.isEmpty) continue;
      encoded[entry.key] = entry.value.toJson();
    }
    return jsonEncode(<String, dynamic>{
      'version': version,
      'entries': encoded,
    });
  }

  /// 逐条校验；版本不符、坏条目、无效时长都被隔离，不阻断其他条目。
  static Map<String, PartAlignmentDraft> decode(Object? raw) {
    final decoded = _jsonDecode(raw);
    if (decoded is! Map) return <String, PartAlignmentDraft>{};
    if (_asInt(decoded['version']) != version) {
      return <String, PartAlignmentDraft>{};
    }
    final rawEntries = decoded['entries'];
    if (rawEntries is! Map) return <String, PartAlignmentDraft>{};

    final result = <String, PartAlignmentDraft>{};
    for (final entry in rawEntries.entries) {
      final bvid = entry.key;
      if (bvid is! String || bvid.trim().isEmpty) continue;
      final draft = PartAlignmentDraft.tryFromJson(entry.value);
      if (draft == null) continue;
      result[bvid] = draft;
    }
    return result;
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num && value == value.toInt()) return value.toInt();
    return null;
  }

  static Object? _jsonDecode(Object? raw) {
    if (raw is Map) return raw;
    if (raw is! String || raw.isEmpty) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }
}

/// 350ms 去抖器：连续输入只在停止变化后触发一次。
///
/// 单独成类而非直接写在面板里，是为了能在不构造 UI 的情况下验证
/// “连续输入只算一次”和“取消后不再触发”。
class AlignmentDebouncer {
  AlignmentDebouncer({this.delay = const Duration(milliseconds: 350)});

  final Duration delay;

  Timer? _timer;

  /// 已实际执行的动作次数。
  int runs = 0;

  bool get isPending => _timer != null;

  void schedule(void Function() action) {
    _timer?.cancel();
    _timer = Timer(delay, () {
      _timer = null;
      runs++;
      action();
    });
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() => cancel();
}
