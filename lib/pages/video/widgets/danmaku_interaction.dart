import 'package:PiliPlus/common/widgets/button/icon_button.dart';
import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:material_ui/material_ui.dart';

/// 一条弹幕的交互目标：点赞/举报/撤回作用在哪个 CID 与哪条服务器 ID。
///
/// 外部来源（`sourceId != null`）必须使用来源 CID 与来源服务器原始 ID；
/// 原生弹幕没有来源身份，回退到当前目标 CID。字符串前缀不存在，正文不改写。
class DanmakuInteractionTarget {
  const DanmakuInteractionTarget({
    required this.cid,
    required this.id,
    required this.isExternal,
    this.sourceTitle,
  });

  /// 请求应使用的 CID。
  final int cid;

  /// 服务器原始弹幕 ID。
  final int id;

  final bool isExternal;

  /// 来源标题，仅用于展示（如屏幕弹幕列表的来源标注）。
  final String? sourceTitle;

  /// 第一版不提供外部弹幕撤回（规格：外部弹幕操作使用来源身份）。
  bool get canRecall => !isExternal;

  static DanmakuInteractionTarget of(
    VideoDanmaku extra, {
    required int targetCid,
  }) => DanmakuInteractionTarget(
    cid: extra.sourceCid ?? targetCid,
    id: extra.id,
    isExternal: extra.isExternal,
    sourceTitle: extra.sourceTitle,
  );
}

/// 屏幕弹幕列表右侧的操作区（点赞 / 撤回或举报）。
///
/// 从 `HeaderControl` 抽出：列表本身依赖 `PlPlayerController` 的
/// `Pref/Hive` 初始化，无法在 `flutter test` 中构造，而“用哪个 CID 写请求”
/// 与“是否显示撤回”必须能被直接断言（任务 6.4）。
class DanmakuListActions extends StatelessWidget {
  const DanmakuListActions({
    required this.extra,
    required this.selfSend,
    required this.targetCid,
    required this.onLike,
    required this.onRecall,
    required this.onReport,
    super.key,
  });

  final VideoDanmaku extra;

  /// 是否为当前账号自己发送（决定撤回还是举报）。
  final bool selfSend;

  /// 当前目标 CID：原生条目的回退值。
  final int targetCid;

  // 与既有实现一致：先 await 操作，再由调用方决定是否重建。
  final Future<void>? Function(DanmakuInteractionTarget target) onLike;
  final Future<void>? Function(DanmakuInteractionTarget target) onRecall;
  final Future<void>? Function(DanmakuInteractionTarget target) onReport;

  @override
  Widget build(BuildContext context) {
    final target = DanmakuInteractionTarget.of(extra, targetCid: targetCid);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            iconButton(
              onPressed: () => onLike(target),
              icon: extra.isLike
                  ? const Icon(CustomIcons.player_dm_tip_like_solid)
                  : const Icon(CustomIcons.player_dm_tip_like),
            ),
            if (extra.like > 0)
              Positioned(
                left: 24.5,
                top: 1.5,
                child: Text(
                  extra.like.toString(),
                  style: const TextStyle(fontSize: 10.5, letterSpacing: 0),
                ),
              ),
          ],
        ),
        // 撤回只对原生条目开放；外部条目 sourceId 非空时一律隐藏。
        if (selfSend && target.canRecall)
          iconButton(
            onPressed: () => onRecall(target),
            icon: const Icon(CustomIcons.player_dm_tip_recall),
          )
        else if (!selfSend)
          iconButton(
            onPressed: () => onReport(target),
            icon: const Icon(CustomIcons.player_dm_tip_back),
          ),
      ],
    );
  }
}
