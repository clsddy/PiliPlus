import 'dart:async';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/pages/danmaku/controller.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/repository.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';

DanmakuElem elem({
  int id = 1,
  int progress = 0,
  String content = 'dm',
  int mode = 1,
  String midHash = 'u1',
  int weight = 5,
  int color = 0xFFFFFF,
  int fontsize = 25,
}) => DanmakuElem(
  id: Int64(id),
  progress: progress,
  mode: mode,
  content: content,
  midHash: midHash,
  weight: weight,
  color: color,
  fontsize: fontsize,
);

class _MutableSettings {
  bool mergeDanmaku = false;
  bool isLogin = false;
  String midHash = 'me';
  RuleFilter ruleFilter = RuleFilter.empty();
  final List<int> disabled = [];

  /// 每次调用都按当前字段生成快照，测试可在配置后创建控制器。
  DanmakuPlaybackSettings get value => DanmakuPlaybackSettings(
    mergeDanmaku: mergeDanmaku,
    isLogin: isLogin,
    midHash: midHash,
    filters: () => ruleFilter,
    onDisabledByUp: disabled.add,
  );
}

class _FakeNativeLoader {
  final List<(int cid, int segmentIndex)> requests = [];
  final List<Completer<LoadingState<DmSegMobileReply>>> _pending = [];

  Future<LoadingState<DmSegMobileReply>> call({
    required int cid,
    required int segmentIndex,
  }) {
    requests.add((cid, segmentIndex));
    final completer = Completer<LoadingState<DmSegMobileReply>>();
    _pending.add(completer);
    return completer.future;
  }

  void complete(int index, List<DanmakuElem> elems, {int state = 0}) {
    _pending[index].complete(
      Success(DmSegMobileReply(elems: elems, state: state)),
    );
  }
}

DanmakuSource source({
  String bvid = 'BV1source',
  int cid = 200,
  int offsetMs = 0,
  String title = 'source',
}) => DanmakuSource(
  bvid: bvid,
  cid: cid,
  title: title,
  offsetMs: offsetMs,
  durationSeconds: 600,
);

SourceLoadSnapshot snapshot({
  String bvid = 'BV1source',
  int cid = 200,
  required Map<int, List<DanmakuElem>> segments,
}) => SourceLoadSnapshot(
  sourceId: '$bvid:$cid',
  bvid: bvid,
  cid: cid,
  totalSegments: segments.length,
  loadedCount: segments.values.fold<int>(0, (sum, e) => sum + e.length),
  rawSegments: segments,
);

DanmakuController<DanmakuExtra> fakeScreen({
  List<List<DanmakuItem<DanmakuExtra>>>? scroll,
  List<DanmakuItem<DanmakuExtra>?>? staticItems,
  List<DanmakuItem<DanmakuExtra>>? special,
  List<String>? calls,
}) {
  return DanmakuController<DanmakuExtra>(
    addDanmaku: (_) => true,
    updateOption: (_) => calls?.add('updateOption'),
    pause: () => calls?.add('pause'),
    resume: () => calls?.add('resume'),
    clear: () => calls?.add('clear'),
    getOption: () => const DanmakuOption(),
    isRunning: () => true,
    findDanmaku: (_) => const [],
    findSingleDanmaku: (_) => null,
    getTrackCount: () => scroll?.length ?? 0,
    scrollDanmaku: scroll ?? <List<DanmakuItem<DanmakuExtra>>>[],
    staticDanmaku: staticItems ?? <DanmakuItem<DanmakuExtra>?>[],
    specialDanmaku: special ?? <DanmakuItem<DanmakuExtra>>[],
  );
}

DanmakuItem<DanmakuExtra> itemOf(String? sourceId, {String text = 't'}) =>
    DanmakuItem<DanmakuExtra>(
      width: 10,
      height: 10,
      content: DanmakuContentItem<DanmakuExtra>(
        text,
        extra: VideoDanmaku(
          id: 1,
          mid: 'u1',
          sourceId: sourceId,
          sourceCid: sourceId == null ? null : 200,
        ),
      ),
    );

void main() {
  group('3.1 native path stays unchanged', () {
    late _FakeNativeLoader loader;
    late _MutableSettings settings;
    late PlDanmakuController controller;

    /// 设置以快照形式传入，必须先配置再创建控制器。
    void create() {
      controller = PlDanmakuController(
        cid: 1001,
        settings: settings.value,
        segmentLoader: loader.call,
      );
    }

    setUp(() {
      loader = _FakeNativeLoader();
      settings = _MutableSettings();
    });

    tearDown(() => controller.dispose());

    test('native query uses cid and one-based segment index once', () async {
      create();
      expect(controller.getCurrentDanmaku(0), isNull);
      expect(loader.requests, [(1001, 1)]);

      // 同一六分钟分段内不再重复请求。
      expect(controller.getCurrentDanmaku(5000), isNull);
      expect(loader.requests, hasLength(1));

      loader.complete(0, [elem(id: 7, progress: 100)]);
      await pumpEventQueue();

      final current = controller.getCurrentDanmaku(100);
      expect(current, isNotNull);
      expect(current!.single.id.toInt(), 7);
    });

    test('filter, same-text count and self-send are unchanged', () {
      settings
        ..mergeDanmaku = true
        ..isLogin = true
        ..midHash = 'me'
        ..ruleFilter = RuleFilter(['广告'], [], {'bad-mid'});
      create();

      controller.handleDanmaku([
        elem(id: 1, content: '重复', midHash: 'u1'),
        elem(id: 2, content: '重复', midHash: 'u2'),
        elem(id: 3, content: '广告在此', midHash: 'u3'),
        elem(id: 4, content: '正常内容', midHash: 'bad-mid'),
        elem(id: 5, content: '广告在此', midHash: 'me'),
      ]);

      final bucket = controller.nativeBucketAt(0)!;
      expect(bucket, hasLength(2));
      // 同文计数：只保留首条并累计 count。
      expect(bucket.first.content, '重复');
      expect(bucket.first.count, 2);
      expect(bucket.first.isSelf, isFalse);
      // 自己发送的弹幕既不过滤也不并入同文计数。
      expect(bucket.last.content, '广告在此');
      expect(bucket.last.isSelf, isTrue);
      expect(bucket.last.count, 0);
    });

    test('advanced danmaku fields pass through untouched', () {
      create();
      const content =
          '["0.5","0.5","1-1","5","高级","0","0","0.5","0.5","5000","0",'
          '"0","1","0"]';
      controller.handleDanmaku([
        elem(id: 9, content: content, mode: 7, color: 0x12AB34, fontsize: 30),
        elem(id: 10, content: content, mode: 7, color: 0x12AB34, fontsize: 30),
      ]);

      final bucket = controller.nativeBucketAt(0)!;
      expect(bucket, hasLength(2));
      for (final element in bucket) {
        expect(element.mode, 7);
        expect(element.content, content);
        expect(element.color, 0x12AB34);
        expect(element.fontsize, 30);
      }
    });

    test('state == 1 reports the cid to the player', () async {
      create();
      controller.getCurrentDanmaku(0);
      loader.complete(0, const [], state: 1);
      await pumpEventQueue();

      expect(settings.disabled, [1001]);
    });

    test('late native response after dispose writes nothing', () async {
      create();
      controller
        ..getCurrentDanmaku(0)
        ..dispose();
      loader.complete(0, [elem(id: 1, progress: 0)], state: 1);
      await pumpEventQueue();

      expect(controller.nativeDanmakuCount, 0);
      expect(controller.getCurrentDanmaku(0), isNull);
      expect(settings.disabled, isEmpty);
    });
  });

  group('3.2 external source buckets', () {
    late _MutableSettings settings;
    late PlDanmakuController controller;

    void create() {
      controller = PlDanmakuController(
        cid: 1001,
        settings: settings.value,
        segmentLoader: _FakeNativeLoader().call,
      );
    }

    setUp(() => settings = _MutableSettings());

    tearDown(() => controller.dispose());

    test('raw segments are cloned, never offset in place', () async {
      settings
        ..mergeDanmaku = true
        ..isLogin = true
        ..midHash = 'me';
      create();
      final raw = elem(id: 10, progress: 1000, content: 'x', midHash: 'me');
      final ext = source(cid: 200, offsetMs: 500);

      final attached = await controller.attachExternalSource(
        source: ext,
        snapshot: snapshot(
          cid: 200,
          segments: {
            1: [raw],
          },
        ),
      );

      expect(attached, isTrue);
      // 原始分段未被原地修改（progress/isSelf/count）。
      expect(raw.progress, 1000);
      expect(raw.isSelf, isFalse);
      expect(raw.count, 0);

      final bucket = controller.externalBucketAt(ext.sourceId, 1500)!;
      expect(bucket.single.progress, 1500);
      expect(bucket.single.isSelf, isTrue);
      expect(identical(bucket.single, raw), isFalse);
      expect(controller.externalDanmakuCount(ext.sourceId), 1);
      expect(
        controller.sourceRefOf(bucket.single)?.sourceId,
        ext.sourceId,
        reason: '渲染层必须能取回来源身份',
      );
      expect(controller.sourceRefOf(raw), isNull, reason: '原生弹幕无来源');
    });

    test(
      're-attaching the same source replaces instead of duplicating',
      () async {
        create();
        final ext = source(cid: 200);
        final data = snapshot(
          cid: 200,
          segments: {
            1: [elem(progress: 0)],
          },
        );

        await controller.attachExternalSource(source: ext, snapshot: data);
        await controller.attachExternalSource(source: ext, snapshot: data);

        expect(controller.externalSourceIds, hasLength(1));
        expect(controller.externalDanmakuCount(ext.sourceId), 1);
      },
    );

    test('identical text in two sources is not cross-counted', () async {
      settings.mergeDanmaku = true;
      create();
      final a = source(bvid: 'BV1a', cid: 300);
      final b = source(bvid: 'BV1b', cid: 400);

      await controller.attachExternalSource(
        source: a,
        snapshot: snapshot(
          bvid: 'BV1a',
          cid: 300,
          segments: {
            1: [elem(id: 1, content: 'same')],
          },
        ),
      );
      await controller.attachExternalSource(
        source: b,
        snapshot: snapshot(
          bvid: 'BV1b',
          cid: 400,
          segments: {
            1: [elem(id: 2, content: 'same')],
          },
        ),
      );

      expect(controller.externalBucketAt(a.sourceId, 0)!.single.count, 1);
      expect(controller.externalBucketAt(b.sourceId, 0)!.single.count, 1);
      expect(controller.externalDanmakuCount(a.sourceId), 1);
      expect(controller.externalDanmakuCount(b.sourceId), 1);
    });

    test('current filter rules apply to external conversion', () async {
      settings.ruleFilter = RuleFilter(['广告'], [], {});
      create();
      final ext = source();

      await controller.attachExternalSource(
        source: ext,
        snapshot: snapshot(
          segments: {
            1: [elem(id: 1, content: '广告'), elem(id: 2, content: '正常')],
          },
        ),
      );

      final bucket = controller.externalBucketAt(ext.sourceId, 0)!;
      expect(bucket.single.content, '正常');
      expect(controller.externalDanmakuCount(ext.sourceId), 1);
    });

    test('negative and out-of-duration results are dropped', () async {
      create();
      final ext = source(offsetMs: -2000);
      controller.updateTargetDuration(3000);

      await controller.attachExternalSource(
        source: ext,
        snapshot: snapshot(
          segments: {
            1: [
              elem(id: 1, progress: 1000), // 1000 - 2000 < 0
              elem(id: 2, progress: 4000), // 4000 - 2000 = 2000 合法
              elem(id: 3, progress: 9000), // 7000 > 3000 超出时长
            ],
          },
        ),
      );

      expect(controller.externalDanmakuCount(ext.sourceId), 1);
      expect(
        controller.externalBucketAt(ext.sourceId, 2000)!.single.id.toInt(),
        2,
      );
    });

    test(
      'a single 12000-element segment yields the event loop in-segment',
      () async {
        create();
        final elements = List<DanmakuElem>.generate(
          12000,
          (i) => elem(id: i, progress: i * 100),
        );
        final ext = source();

        var ticks = 0;
        final timer = Timer.periodic(Duration.zero, (_) {
          ticks++;
        });
        final attached = await controller.attachExternalSource(
          source: ext,
          snapshot: snapshot(
            segments: {1: elements},
          ),
        );
        timer.cancel();

        expect(attached, isTrue);
        expect(
          ticks,
          greaterThanOrEqualTo(3),
          reason: '段内必须分批让出事件循环，而不是一次同步遍历',
        );
        expect(controller.externalDanmakuCount(ext.sourceId), 12000);
        expect(controller.externalBucketAt(ext.sourceId, 1199900), isNotNull);
      },
    );

    test('offset changes rebuild from raw without accumulation', () async {
      create();
      final ext = source(offsetMs: 1000);
      final raw = elem(id: 1, progress: 1000);
      final data = snapshot(
        segments: {
          1: [raw],
        },
      );

      await controller.attachExternalSource(source: ext, snapshot: data);
      expect(
        controller.externalBucketAt(ext.sourceId, 2000)!.single.progress,
        2000,
      );

      final rebuilt = await controller.attachExternalSource(
        source: ext.copyWith(offsetMs: 3000),
        snapshot: data,
      );

      expect(rebuilt, isTrue);
      expect(raw.progress, 1000);
      expect(controller.externalBucketAt(ext.sourceId, 2000), isNull);
      expect(
        controller.externalBucketAt(ext.sourceId, 4000)!.single.progress,
        4000,
      );
    });
    test('same-text counting is scoped to each server segment', () async {
      settings.mergeDanmaku = true;
      create();
      final ext = source();

      await controller.attachExternalSource(
        source: ext,
        snapshot: snapshot(
          segments: {
            1: [elem(id: 1, content: 'same', progress: 0)],
            2: [elem(id: 2, content: 'same', progress: 400000)],
          },
        ),
      );

      final first = controller.externalBucketAt(ext.sourceId, 0)!.single;
      final second = controller.externalBucketAt(ext.sourceId, 400000)!.single;
      expect(first.count, 1);
      expect(second.count, 1, reason: '不同原始分段不得合并同文计数');
      expect(controller.externalDanmakuCount(ext.sourceId), 2);
    });
  });

  group('3.3 current position merge', () {
    late _MutableSettings settings;
    late _FakeNativeLoader loader;
    late PlDanmakuController controller;

    void create() {
      controller = PlDanmakuController(
        cid: 1001,
        settings: settings.value,
        segmentLoader: loader.call,
      );
    }

    setUp(() {
      settings = _MutableSettings();
      loader = _FakeNativeLoader();
    });

    tearDown(() => controller.dispose());

    test('no external source returns the native bucket object itself', () {
      create();
      controller.handleDanmaku([elem(id: 1, progress: 1000)]);

      // 与原逻辑一致：分段首次读取先触发请求并返回 null。
      expect(controller.getCurrentDanmaku(1000), isNull);

      final native = controller.nativeBucketAt(1000);
      expect(identical(controller.getCurrentDanmaku(1000), native), isTrue);
    });

    test('only the current bucket of each source is merged', () async {
      create();
      controller.handleDanmaku([elem(id: 1, progress: 1000)]);
      final ext = source(offsetMs: 0);
      await controller.attachExternalSource(
        source: ext,
        snapshot: snapshot(
          segments: {
            1: [elem(id: 2, progress: 1000), elem(id: 3, progress: 2000)],
          },
        ),
      );

      final at1000 = controller.getCurrentDanmaku(1000)!;
      expect(at1000.map((e) => e.id.toInt()), [1, 2]);

      final at2000 = controller.getCurrentDanmaku(2000)!;
      expect(at2000.map((e) => e.id.toInt()), [3]);

      // 连续读取（模拟 seek 反复经过）不重新请求来源正文。
      for (var i = 0; i < 10; i++) {
        controller
          ..getCurrentDanmaku(1000)
          ..getCurrentDanmaku(2000);
      }
      expect(loader.requests, hasLength(1));
    });
  });

  group('3.4 screen removal is wired through detach', () {
    test('detach removes only that source from the current screen', () async {
      final settings = _MutableSettings();
      final controller = PlDanmakuController(
        cid: 1001,
        settings: settings.value,
        segmentLoader: _FakeNativeLoader().call,
      );
      final calls = <String>[];
      final nativeScroll = itemOf(null);
      final externalScroll = itemOf('BV1source:200');
      final externalTop = itemOf('BV1source:200');
      final retainedTop = itemOf('BV1other:300');
      final externalSpecial = itemOf('BV1source:200');
      final scroll = <List<DanmakuItem<DanmakuExtra>>>[[]];
      final staticItems = <DanmakuItem<DanmakuExtra>?>[null, null];
      final special = <DanmakuItem<DanmakuExtra>>[];
      final screen = fakeScreen(
        scroll: scroll,
        staticItems: staticItems,
        special: special,
        calls: calls,
      );

      final ext = source(cid: 200);
      await controller.attachExternalSource(
        source: ext,
        snapshot: snapshot(
          cid: 200,
          segments: {
            1: [elem(progress: 0)],
          },
        ),
      );
      // 附着时也会清理一次屏幕，因此在附着之后再放入 item。
      controller.screenController = screen;
      scroll.first.addAll([nativeScroll, externalScroll]);
      staticItems[0] = externalTop;
      staticItems[1] = retainedTop;
      special.add(externalSpecial);
      calls.clear();

      controller.detachExternalSource(ext.sourceId);

      expect(screen.scrollDanmaku.first, [nativeScroll]);
      expect(screen.staticDanmaku.first, isNull);
      expect(identical(screen.staticDanmaku[1], retainedTop), isTrue);
      expect(screen.specialDanmaku, isEmpty);
      expect(calls, ['updateOption']);
      expect(controller.externalSourceIds, isEmpty);
      controller.dispose();
    });
  });

  group('3.6 local rebuild uses the latest rules', () {
    test('external elements keep mode/weight/colorful for emission', () async {
      final settings = _MutableSettings();
      final controller = PlDanmakuController(
        cid: 1001,
        settings: settings.value,
        segmentLoader: _FakeNativeLoader().call,
      );
      addTearDown(controller.dispose);
      final ext = source();

      await controller.attachExternalSource(
        source: ext,
        snapshot: snapshot(
          segments: {
            1: [
              elem(id: 1, progress: 0, mode: 4, weight: 1),
              elem(id: 2, progress: 100, mode: 5, weight: 10),
              elem(id: 3, progress: 200, mode: 7, weight: 6),
            ],
          },
        ),
      );

      final bucket = controller.externalBucketAt(ext.sourceId, 0)!;
      expect(bucket.map((e) => e.mode), [4]);
      expect(bucket.single.weight, 1);
      expect(
        controller.externalBucketAt(ext.sourceId, 100)!.single.mode,
        5,
      );
      expect(controller.externalBucketAt(ext.sourceId, 100)!.single.weight, 10);
      expect(
        controller.externalBucketAt(ext.sourceId, 200)!.single.mode,
        7,
        reason: '高级弹幕模式不得被改写，发射期仍走既有分支',
      );
    });

    test('rebuild re-applies filters without downloading', () async {
      final settings = _MutableSettings();
      final loader = _FakeNativeLoader();
      final controller = PlDanmakuController(
        cid: 1001,
        settings: settings.value,
        segmentLoader: loader.call,
      );
      final ext = source();
      await controller.attachExternalSource(
        source: ext,
        snapshot: snapshot(
          segments: {
            1: [elem(id: 1, content: '广告'), elem(id: 2, content: '正常')],
          },
        ),
      );
      expect(controller.externalDanmakuCount(ext.sourceId), 2);

      // 规则变化后仅在显式本地重建时生效。
      settings.ruleFilter = RuleFilter(['广告'], [], {});
      final rebuilt = await controller.rebuildExternalSource(ext.sourceId);

      expect(rebuilt, isTrue);
      expect(controller.externalDanmakuCount(ext.sourceId), 1);
      expect(loader.requests, isEmpty, reason: '本地重建不得下载正文');
      controller.dispose();
    });
  });
}
