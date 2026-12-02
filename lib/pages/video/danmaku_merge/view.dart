import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/controller.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/part_alignment.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/repository.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:material_ui/material_ui.dart';

/// 会话持久化的唯一 seam（任务 6.1 前置）。
///
/// 面板只在一组来源发生变化时回调一次，参数只有元数据（标识、标题、分 P、
/// 时长、偏移），不含弹幕正文，也不含运行期进度。版本化存储、逐条校验、
/// 应用级写入队列与 LRU 属于 6.1，本轮不在此处写任何缓存，避免出现第二套
/// 会话存储；真正接上时只需实现这一个回调。
typedef DanmakuSourcesChanged = void Function(List<DanmakuSource> sources);

/// 在在线视频页打开“多源弹幕”面板。
///
/// 沿用下载/设置面板的响应式 BottomSheet：竖屏贴底、横屏贴右，
/// 最大宽度 512，桌面宽度下不会铺满。
Future<void>? showDanmakuMergePanel(
  BuildContext context, {
  required DanmakuMergeController controller,
  DanmakuSourcesChanged? onSourcesChanged,
  String? initialKeyword,
  ThemeData? theme,
}) {
  final panel = DanmakuMergePanel(
    controller: controller,
    onSourcesChanged: onSourcesChanged,
    initialKeyword: initialKeyword,
  );
  return PageUtils.showVideoBottomSheet(
    context,
    maxWidth: 512,
    child: theme == null ? panel : Theme(data: theme, child: panel),
  );
}

/// 视频页“更多”菜单里的多源弹幕入口。
///
/// 本地文件与直播不显示入口（规格：在线播放目标与来源范围），没有多源
/// 控制器时同样不显示；两种情况都不创建任何加载任务。
class DanmakuMergeMenuEntry extends StatelessWidget {
  const DanmakuMergeMenuEntry({
    required this.isFileSource,
    required this.controller,
    required this.onOpen,
    this.titleStyle,
    super.key,
  });

  final bool isFileSource;
  final DanmakuMergeController? controller;
  final VoidCallback onOpen;
  final TextStyle? titleStyle;

  static bool isAvailable({
    required bool isFileSource,
    DanmakuMergeController? controller,
  }) => !isFileSource && controller != null;

  @override
  Widget build(BuildContext context) {
    if (!isAvailable(isFileSource: isFileSource, controller: controller)) {
      return const SizedBox.shrink();
    }
    return ListTile(
      key: const Key('dm-merge-menu-entry'),
      dense: true,
      onTap: onOpen,
      leading: const Icon(Icons.merge_type, size: 20),
      title: Text('多源弹幕', style: titleStyle),
    );
  }
}

/// 多源弹幕双视图面板：添加来源 / 已合并。
///
/// 面板不持有播放器，也不调用暂停、seek、倍速或播放地址重载；
/// 所有数据变更都通过 [DanmakuMergeController] 的公开接口完成。
class DanmakuMergePanel extends StatefulWidget {
  const DanmakuMergePanel({
    required this.controller,
    this.onSourcesChanged,
    this.initialKeyword,
    this.onClose,
    this.alignmentStore,
    super.key,
  });

  final DanmakuMergeController controller;

  /// 有效时长输入记忆的窄存储；为空时使用 `localCache` 实现。
  ///
  /// 只保存来源 BV 对应的“本集有效时长”和“每 P 等长时长”，
  /// 逐 P 有效时长与顺延开关都只属于当前编辑会话。
  final PartAlignmentStore? alignmentStore;

  /// 来源集合变化后的回调；面板关闭后仍会回调，UI 更新则不再发生。
  final DanmakuSourcesChanged? onSourcesChanged;

  /// 可预填当前标题，但由用户主动触发搜索。
  final String? initialKeyword;

  /// 关闭面板；为空时 pop 当前路由。
  final VoidCallback? onClose;

  @override
  State<DanmakuMergePanel> createState() => _DanmakuMergePanelState();
}

class _DanmakuMergePanelState extends State<DanmakuMergePanel>
    with SingleTickerProviderStateMixin {
  late final DanmakuMergeController _controller;
  late final DanmakuMergeRepository _repository;
  late final DanmakuSourcesChanged? _onSourcesChanged;
  late final TabController _tabController;
  late final TextEditingController _inputController;

  /// 控制器侧来源变化（自动恢复、切目标清空）的订阅。
  StreamSubscription<void>? _sourcesSub;

  final Set<int> _selectedCids = <int>{};
  final Map<int, int> _pendingOffsetMs = <int, int>{};
  final Map<String, SourcePartInfo> _knownParts = <String, SourcePartInfo>{};
  final Map<String, Timer> _offsetTimers = <String, Timer>{};

  /// 有效时长顺延：开关默认关闭、不持久化（规格：重新打开多分 P 来源）。
  bool _alignEnabled = false;
  final TextEditingController _equalLengthController = TextEditingController();
  final TextEditingController _totalLengthController = TextEditingController();
  final Map<int, TextEditingController> _alignPartControllers =
      <int, TextEditingController>{};
  final AlignmentDebouncer _alignDebouncer = AlignmentDebouncer();
  PartAlignmentResult? _alignResult;
  String? _alignHint;
  bool _alignHintError = false;

  /// 顺延写回过的分 P；再次计算时要把已失效的偏移清掉，避免残留。
  Set<int> _alignManagedCids = <int>{};

  late final PartAlignmentStore _alignmentStore;

  List<SourceSearchItem> _results = const <SourceSearchItem>[];
  SourceVideo? _detail;
  bool _searching = false;
  bool _merging = false;

  /// 批量加载进度：已处理的来源数 / 本次批量总数。
  int _batchDone = 0;
  int _batchTotal = 0;
  String? _searchError;

  /// 添加视图提示（未选择分 P 等）。
  String? _addHint;

  /// 已合并视图提示（批量结果、重试失败等）。
  String? _mergeHint;

  /// 面板绑定的目标：打开面板时的代次与 CID。
  ///
  /// 分 P/视频切换后这份 UI 已经过期，不得再从它发起新的来源加载，
  /// 否则旧分 P 会以新 generation 进入新目标（4.5）。
  late final int _boundGeneration;
  late final int _boundTargetCid;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller;
    _repository = _controller.repository;
    _onSourcesChanged = widget.onSourcesChanged;
    _alignmentStore = widget.alignmentStore ?? _LocalCachePartAlignmentStore();
    _inputController = TextEditingController(text: widget.initialKeyword ?? '');
    _tabController = TabController(length: 2, vsync: this)
      ..addListener(_onTabChanged);
    _boundGeneration = _controller.generation;
    _boundTargetCid = _controller.target.cid;
    // 自动恢复在后台进行（任务 6.2），面板必须跟随来源集合变化重绘，
    // 否则恢复完成/失败后“已合并”视图仍停在空状态。
    _sourcesSub = _controller.sources.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    for (final timer in _offsetTimers.values) {
      timer.cancel();
    }
    _offsetTimers.clear();
    // 关闭面板前把还没到 350ms 的输入落盘，否则“输入后立即关闭”会丢配置
    // （规格：按来源 BV 保存并在再次打开时回填）。
    if (_alignEnabled || _alignDebouncer.isPending) {
      _persistAlignment();
    }
    // 关闭面板后不得再触发待计算的顺延（规格：关闭后不重算）。
    _alignDebouncer.dispose();
    _sourcesSub?.cancel();
    _equalLengthController.dispose();
    _totalLengthController.dispose();
    for (final controller in _alignPartControllers.values) {
      controller.dispose();
    }
    _alignPartControllers.clear();
    _tabController
      ..removeListener(_onTabChanged)
      ..dispose();
    _inputController.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (_tabController.indexIsChanging || !mounted) return;
    setState(() {});
  }

  // ------------------------------------------------------------------ 构建

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 6, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('多源弹幕', style: theme.textTheme.titleMedium),
                        Text(
                          '把其他视频或分 P 的弹幕合入当前播放',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('dm-merge-close'),
                    tooltip: '关闭',
                    onPressed:
                        widget.onClose ?? () => Navigator.maybePop(context),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),
            TabBar(
              controller: _tabController,
              tabs: const [
                Tab(text: '添加来源'),
                Tab(text: '已合并'),
              ],
            ),
            Expanded(
              child: _tabController.index == 0
                  ? _buildAddView(theme)
                  : _buildMergedView(theme),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ 添加来源

  Widget _buildAddView(ThemeData theme) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const Key('dm-merge-input'),
                controller: _inputController,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _onSubmit(),
                decoration: const InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(),
                  hintText: 'BV / av / 视频链接 / 关键词',
                  labelText: '来源',
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const Key('dm-merge-search'),
              onPressed: _searching ? null : _onSubmit,
              child: const Text('搜索'),
            ),
          ],
        ),
        if (_searching)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('请求中…', style: theme.textTheme.bodySmall),
          ),
        if (_searchError case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              error,
              key: const Key('dm-merge-search-error'),
              style: TextStyle(color: theme.colorScheme.error, fontSize: 12),
            ),
          ),
        if (_results.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('搜索结果（选择后展开分 P）', style: theme.textTheme.bodySmall),
          for (final item in _results) _buildResultTile(theme, item),
        ],
        if (_detail case final detail?) ...[
          const SizedBox(height: 12),
          _buildDetailHeader(theme, detail),
          // 只有多分 P 来源才提供有效时长顺延（规格：单分 P 不显示）。
          if (detail.parts.length > 1) _buildAlignPanel(theme, detail),
          for (final part in detail.parts) _buildPartTile(theme, part),
        ],
        const SizedBox(height: 16),
        FilledButton.tonal(
          key: const Key('dm-merge-confirm'),
          onPressed: _merging ? null : _mergeSelected,
          child: Text(
            _merging ? '合并中…' : '合并选中项（${_selectedCids.length}）',
          ),
        ),
        if (_addHint case final hint?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              hint,
              key: const Key('dm-merge-hint'),
              style: TextStyle(color: theme.colorScheme.outline, fontSize: 12),
            ),
          ),
      ],
    );
  }

  Widget _buildResultTile(ThemeData theme, SourceSearchItem item) {
    final duration = DurationUtils.formatDuration(item.durationSeconds);
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: ListTile(
        dense: true,
        title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${item.author ?? '未知 UP'} · $duration',
          style: theme.textTheme.bodySmall,
        ),
        trailing: TextButton(
          key: Key('dm-merge-result-${item.bvid}'),
          onPressed: _searching ? null : () => _loadDetail(item.bvid),
          child: const Text('选择'),
        ),
      ),
    );
  }

  Widget _buildDetailHeader(ThemeData theme, SourceVideo detail) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          detail.title.isEmpty ? '未命名视频' : detail.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium,
        ),
        Text(
          '${detail.author ?? '未知 UP'} · 共 ${detail.parts.length} 个分 P',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.outline,
          ),
        ),
      ],
    );
  }

  Widget _buildPartTile(ThemeData theme, SourcePartInfo part) {
    final isTarget = part.cid == _controller.target.cid;
    final selected = _selectedCids.contains(part.cid);
    final duration = part.hasValidDuration
        ? DurationUtils.formatDuration(part.durationSeconds)
        : '未知';
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: isTarget ? null : () => _togglePart(part.cid),
            child: Row(
              children: [
                Checkbox(
                  key: Key('dm-merge-part-${part.cid}'),
                  value: selected && !isTarget,
                  onChanged: isTarget ? null : (_) => _togglePart(part.cid),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'P${part.page} ${part.partTitle}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                      Text(
                        'B 站片长 $duration',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (isTarget)
            Padding(
              padding: const EdgeInsets.only(left: 40, bottom: 4),
              child: Text(
                '与当前视频相同，无需合并',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            )
          else if (selected)
            Padding(
              padding: const EdgeInsets.only(left: 40, bottom: 4),
              child: _OffsetEditor(
                initialOffsetMs: _pendingOffsetMs[part.cid] ?? 0,
                fieldKey: Key('dm-merge-part-offset-${part.cid}'),
                directionKey: Key('dm-merge-part-direction-${part.cid}'),
                onChanged: (offsetMs) => _pendingOffsetMs[part.cid] = offsetMs,
              ),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------ 有效时长顺延（5.x）

  Widget _buildAlignPanel(ThemeData theme, SourceVideo detail) {
    return Card(
      key: const Key('dm-align-panel'),
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('有效时长顺延', style: theme.textTheme.bodyMedium),
                      Text(
                        '按已选分 P 的正片时长累计推迟',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  key: const Key('dm-align-toggle'),
                  value: _alignEnabled,
                  onChanged: _setAlignEnabled,
                ),
              ],
            ),
            if (!_alignEnabled)
              Text(
                'B 站片长只作对照，不参与顺延计算',
                key: const Key('dm-align-off'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              )
            else ...[
              _buildAlignField(
                theme,
                fieldKey: const Key('dm-align-equal'),
                controller: _equalLengthController,
                label: '每 P 等长',
                invalid: _alignResult?.equalLengthInvalid ?? false,
              ),
              _buildAlignField(
                theme,
                fieldKey: const Key('dm-align-total'),
                controller: _totalLengthController,
                label: '本集有效时长',
                invalid: _alignResult?.totalLengthInvalid ?? false,
              ),
              if (_alignHint case final hint?)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    hint,
                    key: const Key('dm-align-hint'),
                    style: TextStyle(
                      fontSize: 12,
                      color: _alignHintError
                          ? theme.colorScheme.error
                          : theme.colorScheme.outline,
                    ),
                  ),
                ),
              const SizedBox(height: 2),
              for (final part in detail.parts) _buildAlignRow(theme, part),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAlignField(
    ThemeData theme, {
    required Key fieldKey,
    required TextEditingController controller,
    required String label,
    required bool invalid,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          SizedBox(
            width: 86,
            child: Text(label, style: theme.textTheme.bodySmall),
          ),
          Expanded(
            child: TextField(
              key: fieldKey,
              controller: controller,
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                hintText: '如 7:00 或 420',
                errorText: invalid ? '无法解析' : null,
                errorStyle: const TextStyle(fontSize: 10),
              ),
              onChanged: (_) => _scheduleAlignment(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlignRow(ThemeData theme, SourcePartInfo part) {
    final entry = _alignResult?.entryOf(part.cid);
    final selected = _selectedCids.contains(part.cid);
    final effective = entry?.effectiveSeconds;
    final offset = entry?.offsetSeconds;
    final bilibili = part.hasValidDuration
        ? DurationUtils.formatDuration(part.durationSeconds)
        : '未知';
    final muted = theme.colorScheme.outline;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 28,
            child: Text('P${part.page}', style: theme.textTheme.bodySmall),
          ),
          SizedBox(
            width: 88,
            child: TextField(
              key: Key('dm-align-part-${part.cid}'),
              controller: _alignPartControllers[part.cid],
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                hintText: '时长',
                errorText: (entry?.perPartInvalid ?? false) ? '' : null,
                errorStyle: const TextStyle(fontSize: 10),
              ),
              onChanged: (_) => _scheduleAlignment(),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '有效 ${effective == null ? '—' : DurationUtils.formatDuration(effective)}',
                  key: Key('dm-align-effective-${part.cid}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: selected ? null : muted,
                  ),
                ),
                Text(
                  '顺延 ${offset == null ? '—' : DurationUtils.formatDuration(offset)}'
                  ' · 片长 $bilibili',
                  key: Key('dm-align-offset-${part.cid}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: selected ? theme.colorScheme.primary : muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 顺延开关：默认关闭；开启时立刻按当前输入算一次，关闭时取消待计算结果。
  void _setAlignEnabled(bool value) {
    _alignDebouncer.cancel();
    if (!value) {
      setState(() {
        _alignEnabled = false;
        _alignResult = null;
        _alignHint = null;
        _alignHintError = false;
      });
      // 关闭只停止自动重算，已经输入的时长仍按来源 BV 记住。
      _persistAlignment();
      return;
    }
    setState(() => _alignEnabled = true);
    _recomputeAlignment();
  }

  /// 时长输入变化：350ms 去抖后只算一次。
  void _scheduleAlignment() {
    if (!_alignEnabled) return;
    _alignDebouncer.schedule(_applyScheduledAlignment);
  }

  void _applyScheduledAlignment() {
    if (!mounted || !_alignEnabled) return;
    _recomputeAlignment();
    _persistAlignment();
  }

  void _recomputeAlignment() {
    final detail = _detail;
    if (!_alignEnabled || detail == null) return;
    final result = PartAlignment.compute(
      parts: <AlignedPart>[
        for (final part in detail.parts)
          AlignedPart(
            cid: part.cid,
            page: part.page,
            bilibiliDurationSeconds: part.durationSeconds,
          ),
      ],
      selectedCids: _selectedCids,
      equalLengthText: _equalLengthController.text,
      totalLengthText: _totalLengthController.text,
      perPartTexts: <int, String>{
        for (final entry in _alignPartControllers.entries)
          entry.key: entry.value.text,
      },
    );
    final (hint, isError) = _alignmentHint(result);
    setState(() {
      _alignResult = result;
      _writeBackOffsets(result);
      _alignHint = hint;
      _alignHintError = isError;
    });
  }

  /// 每个已选分 P 写回自己的独立推迟偏移；上次写过但本次失效的归零。
  void _writeBackOffsets(PartAlignmentResult result) {
    final next = <int>{};
    for (final entry in result.entries) {
      final offsetSeconds = entry.offsetSeconds;
      if (offsetSeconds == null) continue;
      _pendingOffsetMs[entry.cid] = offsetSeconds * 1000;
      next.add(entry.cid);
    }
    for (final cid in _alignManagedCids.difference(next)) {
      _pendingOffsetMs[cid] = 0;
    }
    _alignManagedCids = next;
  }

  (String?, bool) _alignmentHint(PartAlignmentResult result) {
    if (result.hasOverflow) {
      return ('有效时长合计超出可计算范围，后续分 P 未写入顺延', true);
    }
    if (!result.hasUsableInput) {
      return ('可填写本集有效时长、每 P 等长或逐 P 有效时长', false);
    }
    if (result.isInconsistentWithTotal) {
      final total = result.totalLengthSeconds!;
      return (
        '已选分 P 有效合计 '
            '${DurationUtils.formatDuration(result.selectedEffectiveTotalSeconds)}'
            ' 与本集 ${DurationUtils.formatDuration(total)} 相差超过 2 秒，请检查',
        true,
      );
    }
    return (null, false);
  }

  /// 只把可解析且大于零的两项按来源 BV 写入窄存储。
  void _persistAlignment() {
    final detail = _detail;
    if (detail == null) return;
    unawaited(
      _writeAlignmentDraft(
        detail.bvid,
        PartAlignmentDraft(
          equalLength: _usableAlignmentText(_equalLengthController.text),
          totalLength: _usableAlignmentText(_totalLengthController.text),
        ),
      ),
    );
  }

  Future<void> _writeAlignmentDraft(
    String bvid,
    PartAlignmentDraft draft,
  ) async {
    try {
      await _alignmentStore.write(bvid, draft);
    } catch (_) {
      // 存储失败只影响回填，不阻止计算与合并（规格：保存状态失败）。
    }
  }

  static String? _usableAlignmentText(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    return (const PartAlignmentParser().parseSeconds(text) ?? 0) > 0
        ? text
        : null;
  }

  /// 重新打开同一来源时回填；无效存储按未填写处理，且不恢复开关状态。
  void _resetAlignmentFor(SourceVideo detail) {
    _alignDebouncer.cancel();
    // 复用同 CID 的控制器、清空内容，而不是就地 dispose：
    // 此刻旧的 TextField 仍挂载在同一帧里，控制器只能随面板一起销毁。
    for (final part in detail.parts) {
      final controller = _alignPartControllers.putIfAbsent(
        part.cid,
        TextEditingController.new,
      );
      if (controller.text.isNotEmpty) controller.text = '';
    }
    _alignEnabled = false;
    _alignResult = null;
    _alignHint = null;
    _alignHintError = false;
    _alignManagedCids = <int>{};
    _equalLengthController.text = '';
    _totalLengthController.text = '';

    if (detail.parts.length < 2) return;
    final draft = _readAlignmentDraft(detail.bvid);
    if (draft == null) return;
    _equalLengthController.text =
        _usableAlignmentText(draft.equalLength ?? '') ?? '';
    _totalLengthController.text =
        _usableAlignmentText(draft.totalLength ?? '') ?? '';
  }

  PartAlignmentDraft? _readAlignmentDraft(String bvid) {
    try {
      return _alignmentStore.read(bvid);
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------------ 已合并

  Widget _buildMergedView(ThemeData theme) {
    final sources = _controller.sources;
    if (sources.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('还没有合并任何来源', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 6),
              Text(
                '在“添加来源”中选择视频分 P 后合并',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
              // 批量中止等提示在来源被清空（切目标）后仍要可见。
              if (_mergeHint case final hint?)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    hint,
                    key: const Key('dm-merge-hint'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: theme.colorScheme.error,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    final total = sources.fold<int>(
      0,
      (sum, source) =>
          sum + (source.progress.isReady ? source.progress.loadedCount : 0),
    );

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 6, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '已合并 ${sources.length} 个来源 · $total 条弹幕',
                      key: const Key('dm-merge-summary'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  TextButton(
                    key: const Key('dm-merge-clear'),
                    onPressed: _merging ? null : _confirmClear,
                    child: const Text('清空'),
                  ),
                ],
              ),
              if (_merging && _batchTotal > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '正在加载 $_batchDone/$_batchTotal 个来源',
                    key: const Key('dm-merge-batch-progress'),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              if (_mergeHint case final hint?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    hint,
                    key: const Key('dm-merge-hint'),
                    style: TextStyle(
                      color: theme.colorScheme.outline,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
            children: [
              for (final source in sources) _buildSourceCard(theme, source),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSourceCard(ThemeData theme, DanmakuSource source) {
    final progress = source.progress;
    final failed = progress.isFailed || progress.isCancelled;
    final title = source.title.trim().isEmpty ? '未命名来源' : source.title;
    final partTitle = source.partTitle;
    return Card(
      key: Key('dm-merge-source-${source.sourceId}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    partTitle == null || partTitle == title
                        ? title
                        : '$title · $partTitle',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                Text(
                  _statusLabel(progress.status),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: progress.isFailed
                        ? theme.colorScheme.error
                        : theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '${progress.loadedSegments}/${progress.totalSegments} 分段 · '
              '${progress.loadedCount} 条',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
            if (progress.error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  error,
                  style: TextStyle(
                    color: theme.colorScheme.error,
                    fontSize: 12,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: _OffsetEditor(
                initialOffsetMs: source.offsetMs,
                fieldKey: Key('dm-merge-offset-${source.sourceId}'),
                directionKey: Key('dm-merge-direction-${source.sourceId}'),
                enabled: !_merging,
                onChanged: (offsetMs) => _scheduleOffset(source, offsetMs),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (failed)
                  TextButton(
                    key: Key('dm-merge-retry-${source.sourceId}'),
                    onPressed: _merging ? null : () => _retry(source),
                    child: const Text('重试'),
                  ),
                TextButton(
                  key: Key('dm-merge-remove-${source.sourceId}'),
                  onPressed: _merging ? null : () => _removeSource(source),
                  child: const Text('移除'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ 搜索与选择

  Future<void> _onSubmit() async {
    final raw = _inputController.text.trim();
    if (raw.isEmpty) {
      setState(() => _searchError = '请输入 BV、av、视频链接或关键词');
      return;
    }
    final input = _repository.parseInput(raw);
    if (input is DirectSourceInput) {
      await _loadDetail(input.bvid);
      return;
    }
    await _search(raw);
  }

  Future<void> _search(String keyword) async {
    setState(() {
      _searching = true;
      _searchError = null;
      _results = const <SourceSearchItem>[];
    });
    final res = await _repository.searchFirstPage(keyword);
    if (!mounted) return;
    switch (res) {
      case Success(:final response):
        setState(() {
          _searching = false;
          _results = response.items;
          if (response.items.isEmpty) _searchError = '没有找到相关视频';
        });
      case Error(:final errMsg):
        setState(() {
          _searching = false;
          _searchError = errMsg ?? '搜索失败';
        });
      case Loading():
        setState(() => _searching = false);
    }
  }

  /// 只取权威详情并展开分 P；不下载任何弹幕正文，也不导航。
  Future<void> _loadDetail(String bvid) async {
    setState(() {
      _searching = true;
      _searchError = null;
    });
    final res = await _repository.resolveVideo(bvid);
    if (!mounted) return;
    switch (res) {
      case Success(:final response):
        // 5.4 边界：350ms 去抖内切换来源时，旧来源的输入还没落盘，
        // 而 `_resetAlignmentFor` 会清空输入框。这里先把旧 BV 的输入写回，
        // 再替换详情，避免旧来源的这次输入丢失（不新增第二套存储键）。
        if (_detail case final previous? when previous.bvid != response.bvid) {
          if (_alignEnabled || _alignDebouncer.isPending) {
            _persistAlignment();
          }
        }
        setState(() {
          _searching = false;
          _detail = response;
          _results = const <SourceSearchItem>[];
          _selectedCids.clear();
          _pendingOffsetMs.clear();
          _knownParts.clear();
          for (final part in response.parts) {
            _knownParts[part.sourceId] = part;
          }
          _resetAlignmentFor(response);
          // 单分 P 来源只有一种选择，默认勾选；多分 P 必须显式勾选。
          // 当前视频自身的 CID 永远不会成为来源（与服务端无关的本地约束）。
          if (response.parts.length == 1 &&
              response.parts.single.cid != _controller.target.cid) {
            _selectedCids.add(response.parts.single.cid);
          }
        });
      case Error(:final errMsg):
        setState(() {
          _searching = false;
          _searchError = errMsg ?? '无法获取视频详情';
        });
      case Loading():
        setState(() => _searching = false);
    }
  }

  void _togglePart(int cid) {
    if (cid == _controller.target.cid) return;
    setState(() {
      if (!_selectedCids.remove(cid)) _selectedCids.add(cid);
    });
    // 勾选变化会改变累计顺序，立即重算，不等待输入去抖。
    if (_alignEnabled) _recomputeAlignment();
  }

  // ------------------------------------------------------------------ 合并

  Future<void> _mergeSelected() async {
    final detail = _detail;
    if (detail == null || _selectedCids.isEmpty) {
      setState(() => _addHint = '请先选择要合并的分 P');
      return;
    }
    final parts = detail.parts
        .where(
          (part) =>
              _selectedCids.contains(part.cid) &&
              part.cid != _controller.target.cid,
        )
        .toList(growable: false);
    if (parts.isEmpty) {
      setState(() => _addHint = '请先选择要合并的分 P');
      return;
    }

    // 批量绑定启动时的目标：每轮 addSource 前都要重新校验。
    final generation = _controller.generation;
    final targetCid = _controller.target.cid;
    bool isSameTarget() =>
        !_controller.isDisposed &&
        _controller.generation == generation &&
        _controller.target.cid == targetCid;

    if (!isSameTarget() || !_isTargetBound) {
      setState(() => _addHint = '目标已切换，请重新打开多源弹幕');
      return;
    }

    setState(() {
      _addHint = null;
      _mergeHint = null;
      _merging = true;
      _batchDone = 0;
      _batchTotal = parts.length;
    });
    // 切到“已合并”以便看到逐来源进度。
    _tabController.animateTo(1);

    var success = 0;
    var failed = 0;
    var cancelled = 0;
    var stopped = false;

    for (final part in parts) {
      // 目标切走后立即停止批量：不再发起任何后续请求，
      // 也不靠 mounted 中断（面板关闭后同目标应继续后台加载）。
      if (!isSameTarget()) {
        stopped = true;
        break;
      }
      // addSource 在第一个 await 前已把 loading 状态写入来源列表，
      // 因此先重建一次即可看到该来源的加载中卡片。
      final future = _controller.addSource(
        part,
        offsetMs: _pendingOffsetMs[part.cid] ?? 0,
      );
      _refreshUi();
      final outcome = await future;
      // 取消同样是“已处理”，否则切目标后批量进度会停在中途。
      if (outcome.success) {
        success++;
      } else if (outcome.isFailure) {
        failed++;
      } else {
        cancelled++;
      }
      _emitSources();
      _refreshUi(() {
        _batchDone = success + failed + cancelled;
      });
    }

    // 最后一个来源在飞时切了目标：没有后续请求可拦，但同样要标记中止。
    if (!isSameTarget()) stopped = true;

    _refreshUi(() {
      _merging = false;
      _batchTotal = 0;
      _batchDone = 0;
      _mergeHint = stopped
          ? '目标已切换，批量已停止'
          : _batchSummary(
              success: success,
              failed: failed,
              cancelled: cancelled,
            );
    });
  }

  static String _batchSummary({
    required int success,
    required int failed,
    required int cancelled,
  }) {
    final parts = <String>[];
    if (success > 0) parts.add('已合并 $success 个来源');
    if (failed > 0) parts.add('$failed 个失败，可重试或移除');
    if (cancelled > 0) parts.add('$cancelled 个已取消');
    if (parts.isEmpty) return '没有来源被合并';
    return parts.join('，');
  }

  Future<void> _retry(DanmakuSource source) async {
    if (_controller.isDisposed) return;
    // 目标已切换：这张卡片属于旧目标，不能再发起加载。
    final generation = _controller.generation;
    final targetCid = _controller.target.cid;
    if (!_isTargetBound ||
        _controller.generation != generation ||
        _controller.target.cid != targetCid) {
      return;
    }
    setState(() {
      _mergeHint = null;
      // 复用批量忙碌标记，避免同一来源被连点重复加载。
      _merging = true;
    });
    final future = _controller.addSource(
      _partInfoOf(source),
      offsetMs: source.offsetMs,
    );
    _refreshUi();
    final outcome = await future;
    _emitSources();
    _refreshUi(
      () => _mergeHint = outcome.isFailure ? '重试失败，可再次重试或移除该来源' : null,
    );
    _refreshUi(() => _merging = false);
  }

  /// 失败来源的配置可能不是本面板添加的（例如 6.2 的恢复），
  /// 此时按已保存的元数据重建，且不再按“末段 -304 视为空段”处理。
  SourcePartInfo _partInfoOf(DanmakuSource source) {
    final known = _knownParts[source.sourceId];
    if (known != null) return known;
    return SourcePartInfo(
      bvid: source.bvid,
      cid: source.cid,
      page: source.partPage ?? 1,
      partTitle: source.partTitle ?? source.title,
      durationSeconds: source.durationSeconds,
      durationOrigin: source.hasValidDuration
          ? DurationOrigin.part
          : DurationOrigin.missing,
      videoTitle: source.title,
      aid: source.aid,
      author: source.author,
      cover: source.cover,
    );
  }

  // ------------------------------------------------------------------ 管理

  void _scheduleOffset(DanmakuSource source, int offsetMs) {
    _offsetTimers.remove(source.sourceId)?.cancel();
    // 去抖：不在每个字符变化时重建来源桶。
    _offsetTimers[source.sourceId] = Timer(
      const Duration(milliseconds: 300),
      () {
        _offsetTimers.remove(source.sourceId);
        unawaited(_applyOffset(source.sourceId, offsetMs));
      },
    );
  }

  Future<void> _applyOffset(String sourceId, int offsetMs) async {
    final ok = await _controller.applyOffset(sourceId, offsetMs);
    if (_controller.isDisposed || !ok) return;
    _emitSources();
    _refreshUi();
  }

  void _removeSource(DanmakuSource source) {
    _offsetTimers.remove(source.sourceId)?.cancel();
    _knownParts.remove(source.sourceId);
    _controller.removeSource(source.sourceId);
    _emitSources();
    _refreshUi();
  }

  Future<void> _confirmClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空全部来源'),
        content: const Text('将移除当前视频的全部外部弹幕来源，原生弹幕不受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            key: const Key('dm-merge-clear-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // 清空前先取消待触发的偏移定时器，避免 300ms 内对已移除来源再 applyOffset。
    for (final timer in _offsetTimers.values) {
      timer.cancel();
    }
    _offsetTimers.clear();
    _knownParts.clear();
    _controller.clearSources();
    _emitSources();
    _refreshUi();
  }

  // ------------------------------------------------------------------ 内部

  /// 目标是否仍是面板打开时绑定的那个（分 P/视频切换后为 false）。
  bool get _isTargetBound =>
      !_controller.isDisposed &&
      _controller.generation == _boundGeneration &&
      _controller.target.cid == _boundTargetCid;

  /// UI 更新：面板已关闭时直接丢弃迟到的回调。
  void _refreshUi([VoidCallback? mutate]) {
    if (!mounted) return;
    if (mutate == null) {
      setState(() {});
      return;
    }
    setState(mutate);
  }

  /// 数据侧通知：面板关闭后仍需告知宿主（会话写入属 6.1）。
  void _emitSources() {
    if (_controller.isDisposed) return;
    _onSourcesChanged?.call(
      List<DanmakuSource>.unmodifiable(_controller.sources),
    );
  }

  static String _statusLabel(DanmakuSourceStatus status) => switch (status) {
    DanmakuSourceStatus.idle => '待加载',
    DanmakuSourceStatus.loading => '加载中',
    DanmakuSourceStatus.ready => '已就绪',
    DanmakuSourceStatus.failed => '加载失败',
    DanmakuSourceStatus.cancelled => '已取消',
  };
}

/// 普通逐来源偏移编辑：提前/推迟 + 秒数。
///
/// 支持到毫秒精度：非整秒偏移显示为 `1.5`，不再用 `~/1000` 截断。
/// `mm:ss` 形式的偏移输入不在本组件范围内（偏移以“秒”为单位）。
class _OffsetEditor extends StatefulWidget {
  const _OffsetEditor({
    required this.initialOffsetMs,
    required this.onChanged,
    this.fieldKey,
    this.directionKey,
    this.enabled = true,
  });

  final int initialOffsetMs;
  final ValueChanged<int> onChanged;
  final Key? fieldKey;
  final Key? directionKey;
  final bool enabled;

  @override
  State<_OffsetEditor> createState() => _OffsetEditorState();
}

class _OffsetEditorState extends State<_OffsetEditor> {
  /// 整数秒或最多三位小数（毫秒）；负数、多余小数点都视为无效。
  static final RegExp _offsetPattern = RegExp(r'^(\d+)(?:\.(\d{1,3}))?$');

  /// 秒数安全上限：保证换算毫秒后不溢出。
  static const int _maxWholeSeconds = 9223372036854774;

  late bool _advance;
  late final TextEditingController _textController;
  bool _invalid = false;

  @override
  void initState() {
    super.initState();
    _advance = widget.initialOffsetMs < 0;
    _textController = TextEditingController(
      text: _offsetText(widget.initialOffsetMs),
    );
  }

  @override
  void didUpdateWidget(covariant _OffsetEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialOffsetMs == oldWidget.initialOffsetMs) return;
    final currentMs = _parseMs(_textController.text);
    if (currentMs != null && _signedMs(currentMs) == widget.initialOffsetMs) {
      return;
    }
    _advance = widget.initialOffsetMs < 0;
    _textController.text = _offsetText(widget.initialOffsetMs);
    _invalid = false;
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  /// 毫秒 → 秒文本，保留毫秒精度（1500ms → `1.5`）。
  static String _offsetText(int offsetMs) {
    final abs = offsetMs.abs();
    final whole = abs ~/ 1000;
    final fraction = abs % 1000;
    if (fraction == 0) return '$whole';
    final digits = fraction
        .toString()
        .padLeft(3, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    return '$whole.$digits';
  }

  /// 秒文本 → 毫秒；非法返回 null，不静默截断。
  static int? _parseMs(String raw) {
    final match = _offsetPattern.firstMatch(raw.trim());
    if (match == null) return null;
    final whole = int.tryParse(match.group(1)!);
    if (whole == null || whole > _maxWholeSeconds) return null;
    final fraction = match.group(2);
    final fractionMs = fraction == null
        ? 0
        : int.parse(fraction.padRight(3, '0'));
    return whole * 1000 + fractionMs;
  }

  int _signedMs(int milliseconds) => _advance ? -milliseconds : milliseconds;

  void _onTextChanged(String value) {
    final text = value.trim();
    final milliseconds = _parseMs(text);
    final invalid = text.isNotEmpty && milliseconds == null;
    if (invalid != _invalid) setState(() => _invalid = invalid);
    if (milliseconds == null) return;
    widget.onChanged(_signedMs(milliseconds));
  }

  void _toggleDirection() {
    setState(() => _advance = !_advance);
    final milliseconds = _parseMs(_textController.text);
    if (milliseconds == null) return;
    widget.onChanged(_signedMs(milliseconds));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Text('偏移', style: theme.textTheme.bodySmall),
        const SizedBox(width: 6),
        TextButton(
          key: widget.directionKey,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: widget.enabled ? _toggleDirection : null,
          child: Text(_advance ? '提前' : '推迟'),
        ),
        SizedBox(
          width: 64,
          child: TextField(
            key: widget.fieldKey,
            controller: _textController,
            enabled: widget.enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
            ],
            textAlign: TextAlign.center,
            decoration: InputDecoration(
              isDense: true,
              border: const OutlineInputBorder(),
              errorText: _invalid ? '' : null,
              hintText: '0',
            ),
            onChanged: _onTextChanged,
          ),
        ),
        const SizedBox(width: 4),
        Text('秒', style: theme.textTheme.bodySmall),
      ],
    );
  }
}

/// `localCache` 上的窄存储：一个版本化 JSON 键，只保存来源 BV 对应的两项输入。
///
/// 不写入来源元数据、弹幕正文或任何任务状态；读取/写入失败都静默降级，
/// 因为输入记忆不能阻塞计算与合并（任务 5.4）。
class _LocalCachePartAlignmentStore implements PartAlignmentStore {
  static const String storageKey = 'danmakuPartAlignment';

  @override
  PartAlignmentDraft? read(String bvid) {
    try {
      return PartAlignmentCodec.decode(
        GStorage.localCache.get(storageKey),
      )[bvid];
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String bvid, PartAlignmentDraft draft) async {
    try {
      final stored = PartAlignmentCodec.decode(
        GStorage.localCache.get(storageKey),
      );
      // 先移除旧值再追加，保证 Map 顺序即最近写入顺序。
      final entries = <String, PartAlignmentDraft>{
        for (final entry in stored.entries)
          if (entry.key != bvid) entry.key: entry.value,
        if (!draft.isEmpty) bvid: draft,
      };
      // 保持最近的 50 个来源，避免窄存储无界增长。
      final keys = entries.keys.toList(growable: false);
      final overflow = keys.length - PartAlignmentCodec.maxEntries;
      for (final key in keys.take(overflow > 0 ? overflow : 0)) {
        entries.remove(key);
      }
      await GStorage.localCache.put(
        storageKey,
        PartAlignmentCodec.encode(entries),
      );
    } catch (_) {
      // 存储不可用时忽略：界面上的输入与计算结果仍然可用。
    }
  }
}
