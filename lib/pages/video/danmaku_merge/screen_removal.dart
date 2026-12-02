import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';

/// 当前屏幕“定向移除”适配器（设计第 5 节）。
///
/// 只操作 `canvas_danmaku` 的公开可变集合，不依赖 `expired`、自然到期或
/// 暂停期残留：
///
/// - 滚动弹幕：从所在轨道列表移除；
/// - 高级弹幕：从高级列表移除；
/// - 顶部/底部静态弹幕：把对应轨道位置置 `null`，其他轨道保持原引用；
/// - 每个被移除的 item 立即 `dispose()` 释放已缓存的图像；
/// - 最后以“移除前捕获、未被修改的 option”调用一次 [DanmakuController.updateOption]，
///   只借用其既有重绘通知。
///
/// 不调用 `clear()`、`pause()`、`resume()`，不构造改过显示字段的 option，
/// 也不依赖 `lineHeight` 变化之类的提前返回分支。
///
/// 返回实际移除的 item 数量。
int removeDanmakuSourceFromScreen(
  DanmakuController<DanmakuExtra> controller,
  String sourceId,
) {
  if (sourceId.isEmpty) return 0;

  // 必须在修改集合之前捕获，之后原样回传。
  final option = controller.option;
  var removed = 0;

  bool matches(DanmakuItem<DanmakuExtra> item) {
    final extra = item.content.extra;
    return extra is VideoDanmaku && extra.sourceId == sourceId;
  }

  for (final track in controller.scrollDanmaku) {
    track.removeWhere((item) {
      if (!matches(item)) return false;
      item.dispose();
      removed++;
      return true;
    });
  }

  final staticItems = controller.staticDanmaku;
  for (var i = 0; i < staticItems.length; i++) {
    final item = staticItems[i];
    if (item == null || !matches(item)) continue;
    staticItems[i] = null;
    item.dispose();
    removed++;
  }

  controller.specialDanmaku.removeWhere((item) {
    if (!matches(item)) return false;
    item.dispose();
    removed++;
    return true;
  });

  if (removed > 0) {
    controller.updateOption(option);
  }
  return removed;
}
