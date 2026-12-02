import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/screen_removal.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 任务 3.4 的运行时证据：真实 `DanmakuScreen` + 真实 `VideoDanmaku`。
///
/// 原生 item 使用 `extra = VideoDanmaku(sourceId: null)`，与生产中
/// `pages/danmaku/view.dart` 的构造一致；两个外部来源分别使用不同的
/// `sourceId/sourceCid/sourceTitle`。
const _sourceAId = 'BV1A:111';
const _sourceBId = 'BV1B:222';
const _nativeColor = Color(0xFFFF0000);
const _sourceAColor = Color(0xFF00FF00);
const _sourceBColor = Color(0xFF0000FF);

VideoDanmaku _native() => VideoDanmaku(id: 1, mid: 'native');

VideoDanmaku _sourceA() => VideoDanmaku(
  id: 2,
  mid: 'a',
  sourceId: _sourceAId,
  sourceCid: 111,
  sourceTitle: 'source A',
);

VideoDanmaku _sourceB() => VideoDanmaku(
  id: 3,
  mid: 'b',
  sourceId: _sourceBId,
  sourceCid: 222,
  sourceTitle: 'source B',
);

void main() {
  testWidgets('directed removal while playing', (tester) async {
    await _runDirectedRemoval(tester, paused: false);
  });

  testWidgets('directed removal while paused', (tester) async {
    await _runDirectedRemoval(tester, paused: true);
  });
}

Future<void> _runDirectedRemoval(
  WidgetTester tester, {
  required bool paused,
}) async {
  tester.view.physicalSize = const Size(800, 1100);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final boundaryKey = GlobalKey();
  DanmakuController<DanmakuExtra>? created;
  await tester.pumpWidget(
    MaterialApp(
      home: ColoredBox(
        color: Colors.white,
        child: Center(
          child: RepaintBoundary(
            key: boundaryKey,
            child: SizedBox(
              width: 640,
              height: 900,
              child: DanmakuScreen<DanmakuExtra>(
                createdController: (e) => created = e,
                option: const DanmakuOption(
                  fontSize: 20,
                  lineHeight: 1.6,
                  duration: 10,
                  staticDuration: 10,
                  safeArea: false,
                ),
                size: const Size(640, 900),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  final screen = created!;
  _addAll(screen);
  // 滚动弹幕从屏幕右侧开始，先让其进入可见区。
  for (var i = 0; i < 50; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  if (paused) {
    screen.pause();
    await tester.pump();
  }

  try {
    expect(screen.running, paused ? isFalse : isTrue);
    final before = _countColors(await _capture(tester, boundaryKey));
    expect(before.a, greaterThan(0), reason: '来源 A 必须可见');
    expect(before.b, greaterThan(0), reason: '来源 B 必须可见');
    expect(before.native, greaterThan(0), reason: '原生对照必须可见');

    final optionBefore = screen.option;
    final runningBefore = screen.running;
    final staticBefore = <int, DanmakuItem<DanmakuExtra>?>{
      for (var i = 0; i < screen.staticDanmaku.length; i++)
        i: screen.staticDanmaku[i],
    };
    final sourceAItems = _items(
      screen,
    ).where((item) => _sourceIdOf(item) == _sourceAId).toList();
    expect(sourceAItems, hasLength(4));
    for (final item in sourceAItems) {
      expect(item.image, isNotNull, reason: '移除前必须已绘制并缓存图像');
    }

    final removed = removeDanmakuSourceFromScreen(screen, _sourceAId);

    expect(removed, 4, reason: '滚动/顶部/底部/高级各一条');
    for (final item in sourceAItems) {
      expect(item.image, isNull, reason: '被移除 item 的图像必须释放');
    }
    for (final item in _items(screen)) {
      expect(item.image, isNotNull, reason: '保留下来的 item 不应被释放图像');
    }

    // option 未修改，running 状态不变：没有暂停/恢复播放器。
    expect(identical(screen.option, optionBefore), isTrue);
    expect(screen.running, runningBefore);

    expect(_countOrigin(screen, _sourceAId), 0);
    expect(_countOrigin(screen, _sourceBId), 4);
    expect(_countOrigin(screen, null), 4);

    for (var i = 0; i < screen.staticDanmaku.length; i++) {
      final beforeItem = staticBefore[i];
      final afterItem = screen.staticDanmaku[i];
      if (beforeItem == null) {
        expect(afterItem, isNull);
      } else if (_sourceIdOf(beforeItem) == _sourceAId) {
        expect(afterItem, isNull, reason: '目标静态轨道必须置空');
        expect(beforeItem.image, isNull, reason: '被移除 item 的图像必须释放');
      } else {
        expect(identical(afterItem, beforeItem), isTrue);
      }
    }

    await tester.pump();
    final after = _countColors(await _capture(tester, boundaryKey));
    expect(after.a, 0, reason: '来源 A 必须立即从画面消失');
    expect(after.b, greaterThan(0), reason: '来源 B 必须保留');
    expect(after.native, greaterThan(0), reason: '原生对照必须保留');

    if (paused) {
      screen.resume();
    }
    // ticker 恢复后不得重新出现。
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    final later = _countColors(await _capture(tester, boundaryKey));
    expect(later.a, 0, reason: '已移除来源不得重新出现');
    expect(later.b, greaterThan(0));
    expect(later.native, greaterThan(0));
    expect(screen.running, isTrue);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }
}

void _addAll(DanmakuController<DanmakuExtra> c) {
  c.addDanmaku(
    DanmakuContentItem<DanmakuExtra>(
      'N-scroll',
      color: _nativeColor,
      extra: _native(),
    ),
  );
  c.addDanmaku(
    DanmakuContentItem<DanmakuExtra>(
      'A-scroll',
      color: _sourceAColor,
      extra: _sourceA(),
    ),
  );
  c.addDanmaku(
    DanmakuContentItem<DanmakuExtra>(
      'B-scroll',
      color: _sourceBColor,
      extra: _sourceB(),
    ),
  );

  c.addDanmaku(
    DanmakuContentItem<DanmakuExtra>(
      'N-top',
      color: _nativeColor,
      type: DanmakuItemType.top,
      extra: _native(),
    ),
  );
  c.addDanmaku(
    DanmakuContentItem<DanmakuExtra>(
      'A-top',
      color: _sourceAColor,
      type: DanmakuItemType.top,
      extra: _sourceA(),
    ),
  );
  c.addDanmaku(
    DanmakuContentItem<DanmakuExtra>(
      'B-top',
      color: _sourceBColor,
      type: DanmakuItemType.top,
      extra: _sourceB(),
    ),
  );

  c.addDanmaku(
    DanmakuContentItem<DanmakuExtra>(
      'N-bottom',
      color: _nativeColor,
      type: DanmakuItemType.bottom,
      extra: _native(),
    ),
  );
  c.addDanmaku(
    DanmakuContentItem<DanmakuExtra>(
      'A-bottom',
      color: _sourceAColor,
      type: DanmakuItemType.bottom,
      extra: _sourceA(),
    ),
  );
  c.addDanmaku(
    DanmakuContentItem<DanmakuExtra>(
      'B-bottom',
      color: _sourceBColor,
      type: DanmakuItemType.bottom,
      extra: _sourceB(),
    ),
  );

  c.addDanmaku(
    SpecialDanmakuContentItem<DanmakuExtra>(
      'N-special',
      duration: 10000,
      color: _nativeColor,
      fontSize: 20,
      translateXTween: ConstantTween<double>(0.05),
      translateYTween: ConstantTween<double>(0.45),
      extra: _native(),
    ),
  );
  c.addDanmaku(
    SpecialDanmakuContentItem<DanmakuExtra>(
      'A-special',
      duration: 10000,
      color: _sourceAColor,
      fontSize: 20,
      translateXTween: ConstantTween<double>(0.05),
      translateYTween: ConstantTween<double>(0.55),
      extra: _sourceA(),
    ),
  );
  c.addDanmaku(
    SpecialDanmakuContentItem<DanmakuExtra>(
      'B-special',
      duration: 10000,
      color: _sourceBColor,
      fontSize: 20,
      translateXTween: ConstantTween<double>(0.05),
      translateYTween: ConstantTween<double>(0.65),
      extra: _sourceB(),
    ),
  );
}

List<DanmakuItem<DanmakuExtra>> _items(DanmakuController<DanmakuExtra> c) => [
  ...c.scrollDanmaku.expand((track) => track),
  ...c.staticDanmaku.whereType<DanmakuItem<DanmakuExtra>>(),
  ...c.specialDanmaku,
];

String? _sourceIdOf(DanmakuItem<DanmakuExtra> item) {
  final extra = item.content.extra;
  return extra is VideoDanmaku ? extra.sourceId : null;
}

int _countOrigin(DanmakuController<DanmakuExtra> c, String? sourceId) {
  var count = 0;
  for (final item in _items(c)) {
    if (_sourceIdOf(item) == sourceId) count++;
  }
  return count;
}

Future<ByteData> _capture(WidgetTester tester, GlobalKey key) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final data = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return bytes;
  });
  expect(data, isNotNull);
  return data!;
}

({int native, int a, int b}) _countColors(ByteData data) {
  final bytes = data.buffer.asUint8List(
    data.offsetInBytes,
    data.lengthInBytes,
  );
  final nativeArgb = _nativeColor.toARGB32();
  final aArgb = _sourceAColor.toARGB32();
  final bArgb = _sourceBColor.toARGB32();
  final nr = (nativeArgb >> 16) & 0xff;
  final ng = (nativeArgb >> 8) & 0xff;
  final nb = nativeArgb & 0xff;
  final ar = (aArgb >> 16) & 0xff;
  final ag = (aArgb >> 8) & 0xff;
  final ab = aArgb & 0xff;
  final br = (bArgb >> 16) & 0xff;
  final bg = (bArgb >> 8) & 0xff;
  final bb = bArgb & 0xff;
  var native = 0;
  var a = 0;
  var b = 0;
  for (var i = 0; i < bytes.length; i += 4) {
    if (bytes[i + 3] != 255) continue;
    final r = bytes[i];
    final g = bytes[i + 1];
    final blue = bytes[i + 2];
    if (r == nr && g == ng && blue == nb) native++;
    if (r == ar && g == ag && blue == ab) a++;
    if (r == br && g == bg && blue == bb) b++;
  }
  return (native: native, a: a, b: b);
}
