import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/controller.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/repository.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/session_store.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';

/// 任务 6.1：版本化会话、逐条校验、应用级写入队列、LRU 与“只存元数据”。

DanmakuElem elem({int id = 1}) => DanmakuElem(
  id: Int64(id),
  progress: 1000,
  content: 'dm',
  mode: 1,
  midHash: 'u1',
  weight: 5,
);

SourcePartInfo part({String bvid = 'BV1source', int cid = 200}) =>
    SourcePartInfo(
      bvid: bvid,
      cid: cid,
      page: 1,
      partTitle: 'P1',
      durationSeconds: 300,
      durationOrigin: DurationOrigin.part,
      videoTitle: 'source video',
      validated: true,
    );

DanmakuSource source({
  String bvid = 'BV1source',
  int cid = 200,
  int offsetMs = 0,
  int? durationSeconds = 300,
}) => DanmakuSource(
  bvid: bvid,
  cid: cid,
  title: 'source video',
  partTitle: 'P1',
  partPage: 1,
  offsetMs: offsetMs,
  durationSeconds: durationSeconds,
);

DanmakuTargetSession session({
  int cid = 100,
  String? bvid = 'BV1target',
  int updatedAt = 1700000000000,
  Iterable<DanmakuSource>? sources,
}) => DanmakuTargetSession(
  targetCid: cid,
  targetBvid: bvid,
  updatedAtMs: updatedAt,
  sources: sources ?? [source()],
);

String targetKey({int cid = 100, String? bvid = 'BV1target'}) =>
    '${bvid ?? ''}:$cid';

/// 允许测试挂起一次写入，制造“保存中再改偏移”的竞争窗口。
class _DelayedSink implements DanmakuSessionSink {
  static const Duration delay = Duration(milliseconds: 15);

  final Map<String, DanmakuTargetSession> _sessions = {};
  int writeCount = 0;

  @override
  DanmakuSessionBook read() => DanmakuSessionBook(_sessions);

  @override
  Future<void> write(DanmakuSessionBook book) async {
    await Future<void>.delayed(delay);
    writeCount++;
    _sessions
      ..clear()
      ..addAll(book.sessions);
  }

  Map<String, DanmakuTargetSession> get sessions => Map.unmodifiable(_sessions);
}

/// 只挂起第一次写入、其余直通的 sink：复现“旧快照迟到落盘”的竞争。
class _OneShotGateSink implements DanmakuSessionSink {
  _OneShotGateSink(this.gate);

  final Completer<void> gate;
  final Map<String, DanmakuTargetSession> _sessions = {};
  int writeCount = 0;
  int _attempts = 0;

  @override
  DanmakuSessionBook read() => DanmakuSessionBook(_sessions);

  @override
  Future<void> write(DanmakuSessionBook book) async {
    if (++_attempts == 1) await gate.future;
    writeCount++;
    _sessions
      ..clear()
      ..addAll(book.sessions);
  }

  Map<String, DanmakuTargetSession> get sessions => Map.unmodifiable(_sessions);
}

class _SegmentServer {
  final List<int> requested = [];
  final List<Completer<LoadingState<DmSegMobileReply>>> pending = [];

  Future<LoadingState<DmSegMobileReply>> call({
    required int cid,
    required int segmentIndex,
    CancelToken? cancelToken,
  }) {
    requested.add(cid);
    final completer = Completer<LoadingState<DmSegMobileReply>>();
    pending.add(completer);
    return completer.future;
  }

  void complete(int index, List<DanmakuElem> elems) {
    pending[index].complete(Success(DmSegMobileReply(elems: elems)));
  }
}

void main() {
  group('versioned book', () {
    test('an unreadable payload degrades to an empty book', () {
      expect(DanmakuSessionBook.decode(null).isEmpty, isTrue);
      expect(DanmakuSessionBook.decode('').isEmpty, isTrue);
      expect(DanmakuSessionBook.decode('not json').isEmpty, isTrue);
      expect(DanmakuSessionBook.decode('[]').isEmpty, isTrue);
      // 版本不兼容：整本拒绝，而不是猜测字段。
      expect(
        DanmakuSessionBook.decode('{"version":2,"targets":{}}').isEmpty,
        isTrue,
      );
      expect(
        DanmakuSessionBook.decode('{"targets":{}}').isEmpty,
        isTrue,
        reason: '缺少 version',
      );
    });

    test('a corrupt entry never blocks the other sessions', () {
      final good = session(cid: 100).toJson();
      final raw =
          '{"version":1,"targets":{'
          '"BV1target:100":${jsonEncode(good)},'
          '"BV1target:101":"broken",'
          '"BV1target:102":{"version":1,"targetCid":0,'
          '"updatedAt":1,"sources":[]},'
          '"BV1target:103":{"version":9,"targetCid":103,'
          '"updatedAt":1,"sources":[]},'
          '"mismatched:104":${jsonEncode(session(cid: 104).toJson())}'
          '}}';

      final book = DanmakuSessionBook.decode(raw);

      expect(book.sessions.keys, ['BV1target:100']);
      expect(book['BV1target:100']!.sources.single.cid, 200);
    });

    test('a corrupt source inside a session is dropped alone', () {
      const raw =
          '{"version":1,"targets":{"BV1target:100":'
          '{"version":1,"targetCid":100,"targetBvid":"BV1target",'
          '"updatedAt":1,"sources":['
          '{"bvid":"BV1source","cid":200,"offsetMs":0},'
          '{"bvid":"","cid":201,"offsetMs":0},'
          '{"bvid":"BV1source","cid":0,"offsetMs":0},'
          '{"bvid":"BV1source","cid":202,"offsetMs":"x"}'
          ']}}}';

      final book = DanmakuSessionBook.decode(raw);
      final sources = book['BV1target:100']!.sources;

      expect(sources.map((item) => item.cid), [200]);
    });

    test('the same bv with two cids stays isolated', () {
      final book = DanmakuSessionBook()
        ..upsert(session(cid: 100, bvid: 'BV1same'))
        ..upsert(
          session(cid: 101, bvid: 'BV1same', sources: [source(cid: 300)]),
        );

      expect(book.length, 2);
      expect(book['BV1same:100']!.sources.single.cid, 200);
      expect(book['BV1same:101']!.sources.single.cid, 300);

      book.remove('BV1same:100');
      expect(book['BV1same:101'], isNotNull);
      expect(book['BV1same:100'], isNull);
    });

    test('an empty source list removes the target instead of storing it', () {
      final book = DanmakuSessionBook()..upsert(session(cid: 100));
      expect(book.length, 1);

      book.upsert(session(cid: 100, sources: const []));
      expect(book.isEmpty, isTrue, reason: '清空后不得再被恢复');
    });

    test('only the 20 most recent targets survive', () {
      final book = DanmakuSessionBook();
      for (var i = 0; i < 25; i++) {
        book.upsert(session(cid: 100 + i, updatedAt: 1000 + i));
      }
      book.trim();

      expect(book.length, DanmakuSessionBook.maxTargets);
      expect(book['BV1target:100'], isNull, reason: '最旧的 5 个必须淘汰');
      expect(book['BV1target:104'], isNull);
      expect(book['BV1target:105'], isNotNull);
      expect(book['BV1target:124'], isNotNull);
    });

    test('encoding carries metadata only, never progress or bodies', () {
      final ready = source(cid: 200).copyWith(
        progress: const DanmakuLoadProgress(
          status: DanmakuSourceStatus.ready,
          loadedSegments: 2,
          totalSegments: 2,
          loadedCount: 512,
        ),
      );
      final encoded =
          (DanmakuSessionBook()..upsert(session(cid: 100, sources: [ready])))
              .encode();

      expect(encoded, contains('"offsetMs"'));
      expect(encoded, contains('"targetCid":100'));
      expect(encoded, isNot(contains('progress')));
      expect(encoded, isNot(contains('loadedSegments')));
      expect(encoded, isNot(contains('loadedCount')));
      expect(encoded, isNot(contains('rawSegments')));
      expect(encoded, isNot(contains('content')));
      expect(encoded, isNot(contains('"status"')));
    });
  });

  group('application level write queue', () {
    late _DelayedSink sink;
    late DanmakuSessionStore store;

    setUp(() {
      sink = _DelayedSink();
      store = DanmakuSessionStore(sink: sink);
    });

    test('two controllers writing at once lose nothing', () async {
      final server = _SegmentServer();
      // 两个**不同**的 store 实例共享同一份存储：生产中每个控制器各自
      // 构造 `DanmakuSessionStore()`，只有应用级队列才能避免互相覆盖。
      final storeA = DanmakuSessionStore(sink: sink);
      final storeB = DanmakuSessionStore(sink: sink);
      final a = DanmakuMergeController(
        initialTarget: const DanmakuTarget(cid: 100, bvid: 'BV1a'),
        repository: DanmakuMergeRepository(segmentLoader: server.call),
        sessionStore: storeA,
      );
      final b = DanmakuMergeController(
        initialTarget: const DanmakuTarget(cid: 101, bvid: 'BV1b'),
        repository: DanmakuMergeRepository(segmentLoader: server.call),
        sessionStore: storeB,
      );
      addTearDown(a.dispose);
      addTearDown(b.dispose);

      final addA = a.addSource(part(bvid: 'BV1sa', cid: 200));
      final addB = b.addSource(part(bvid: 'BV1sb', cid: 300));
      await pumpEventQueue();
      // 两个控制器的写入都已入队且都还没落盘。
      expect(sink.writeCount, 0);
      server
        ..complete(0, [elem()])
        ..complete(1, [elem(id: 2)]);
      await Future.wait([addA, addB]);

      // 等队列把两次写入都完成。
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(_DelayedSink.delay);
      }

      expect(
        sink.sessions.keys.toSet(),
        {'BV1a:100', 'BV1b:101'},
        reason: '两个控制器互不覆盖',
      );
      expect(sink.sessions['BV1a:100']!.sources.single.sourceId, 'BV1sa:200');
      expect(sink.sessions['BV1b:101']!.sources.single.sourceId, 'BV1sb:300');
    });

    test(
      'an offset change during a save is not overwritten by the old value',
      () async {
        final server = _SegmentServer();
        final controller = DanmakuMergeController(
          initialTarget: const DanmakuTarget(cid: 100, bvid: 'BV1target'),
          repository: DanmakuMergeRepository(segmentLoader: server.call),
          sessionStore: store,
        );
        addTearDown(controller.dispose);

        final add = controller.addSource(part());
        await pumpEventQueue();
        server.complete(0, [elem()]);
        await add;
        await Future<void>.delayed(_DelayedSink.delay);

        // 第一次偏移写入还在队列里（写入被 delay 挂起），紧接着改成 2000。
        final first = controller.applyOffset('BV1source:200', 1000);
        await Future<void>.delayed(const Duration(milliseconds: 1));
        final second = controller.applyOffset('BV1source:200', 2000);
        await Future.wait([first, second]);

        for (var i = 0; i < 6; i++) {
          await Future<void>.delayed(_DelayedSink.delay);
        }

        expect(sink.writeCount, greaterThanOrEqualTo(2));
        expect(
          sink.sessions[targetKey()]!.sources.single.offsetMs,
          2000,
          reason: '旧偏移不得覆盖新偏移',
        );
        expect(controller.sources.single.offsetMs, 2000);
      },
    );

    test('a stalled first write never lets an older snapshot win', () async {
      // 队列必须严格 FIFO：给写入加超时会让被挡住的旧快照在超时后“放手”，
      // 新快照先落盘、旧快照后落盘，最终被旧值覆盖（§35.11 复核复现）。
      final gate = Completer<void>();
      final gated = _OneShotGateSink(gate);
      final gatedStore = DanmakuSessionStore(sink: gated);

      final older = gatedStore.save(session(sources: [source(cid: 200)]));
      // 挂住时间超过任何“写入超时”阈值：一旦实现里塞了超时，这里就会放行。
      await Future<void>.delayed(const Duration(milliseconds: 2400));
      final newer = gatedStore.save(
        session(sources: [source(bvid: 'BV1newer', cid: 300)]),
      );

      gate.complete();
      await Future.wait([older, newer]);

      expect(gated.writeCount, 2, reason: '两次写入都必须真正落盘');
      expect(
        gated.sessions[targetKey()]!.sources.single.cid,
        300,
        reason: '迟到的是旧快照，最终存储必须是新快照',
      );
    });

    test('clearing sources deletes the stored session', () async {
      final server = _SegmentServer();
      final controller = DanmakuMergeController(
        initialTarget: const DanmakuTarget(cid: 100, bvid: 'BV1target'),
        repository: DanmakuMergeRepository(segmentLoader: server.call),
        sessionStore: store,
      );
      addTearDown(controller.dispose);

      final add = controller.addSource(part());
      await pumpEventQueue();
      server.complete(0, [elem()]);
      await add;
      await Future<void>.delayed(_DelayedSink.delay);
      expect(sink.sessions[targetKey()], isNotNull);

      controller.clearSources();
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(_DelayedSink.delay);
      }

      expect(sink.sessions.containsKey(targetKey()), isFalse);
    });

    test('readLatest waits for an unfinished save', () async {
      const target = DanmakuTarget(cid: 100, bvid: 'BV1target');
      final save = store.save(session(cid: 100));

      // 写入被挂起时，同步读取只能看到旧快照。
      expect(store.read(target), isNull);

      final latest = await store.readLatest(target);
      expect(latest, isNotNull, reason: 'readLatest 必须等队列排空');
      expect(latest!.sources.single.cid, 200);
      await save;
    });

    test('a failing sink never breaks the queue', () async {
      var calls = 0;
      final failing = _FailingSink(
        before: () async {
          calls++;
          if (calls == 1) throw StateError('disk');
        },
      );
      final failingStore = DanmakuSessionStore(sink: failing);

      await failingStore.save(session(cid: 100));
      await failingStore.save(session(cid: 101));

      expect(calls, 2, reason: '第一次失败后队列仍然可用');
      expect(failing.sessions.containsKey('BV1target:101'), isTrue);
    });
  });
}

class _FailingSink implements DanmakuSessionSink {
  _FailingSink({required this.before});

  final Future<void> Function() before;
  final Map<String, DanmakuTargetSession> _sessions = {};

  @override
  DanmakuSessionBook read() => DanmakuSessionBook(_sessions);

  @override
  Future<void> write(DanmakuSessionBook book) async {
    await before();
    _sessions
      ..clear()
      ..addAll(book.sessions);
  }

  Map<String, DanmakuTargetSession> get sessions => Map.unmodifiable(_sessions);
}
