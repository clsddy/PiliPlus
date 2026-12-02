import 'package:PiliPlus/pages/video/danmaku_merge/model.dart';
import 'package:PiliPlus/utils/storage.dart';

/// 会话存储的读写原语：整本读取、整本写入。
///
/// 只暴露“一本会话”的粒度，读-改-写由 [DanmakuSessionStore] 的全局队列串行，
/// 实现本身不需要关心并发；读取失败应抛出，交给队列决定是否跳过本次写入。
abstract class DanmakuSessionSink {
  DanmakuSessionBook read();

  Future<void> write(DanmakuSessionBook book);
}

/// 进程内实现：测试夹具，也可作为无持久化时的降级实现。
class MemoryDanmakuSessionSink implements DanmakuSessionSink {
  MemoryDanmakuSessionSink([Map<String, DanmakuTargetSession>? sessions])
    : _sessions = <String, DanmakuTargetSession>{...?sessions};

  final Map<String, DanmakuTargetSession> _sessions;

  /// 实际写入次数，供测试断言“每次改动只落盘一次”。
  int writeCount = 0;

  /// 测试可挂起某次写入，用于构造“保存中再改偏移”的竞争。
  Future<void> Function()? beforeWrite;

  Map<String, DanmakuTargetSession> get sessions =>
      Map<String, DanmakuTargetSession>.unmodifiable(_sessions);

  @override
  DanmakuSessionBook read() => DanmakuSessionBook(_sessions);

  @override
  Future<void> write(DanmakuSessionBook book) async {
    await beforeWrite?.call();
    writeCount++;
    _sessions
      ..clear()
      ..addAll(book.sessions);
  }
}

/// `localCache` 上的版本化 JSON 键（任务 6.1）。
///
/// 与 5.4 的 `danmakuPartAlignment` 键完全独立，不复用也不改写其结构。
class LocalCacheDanmakuSessionSink implements DanmakuSessionSink {
  static const String storageKey = 'danmakuMergeSessions';

  @override
  DanmakuSessionBook read() =>
      DanmakuSessionBook.decode(GStorage.localCache.get(storageKey));

  @override
  Future<void> write(DanmakuSessionBook book) =>
      GStorage.localCache.put(storageKey, book.encode());
}

/// 目标会话的窄存储：版本化、逐条校验、应用级单一写入队列与 LRU。
///
/// 队列是 **静态** 的：[DanmakuMergeController] 可能同时存在多个实例
/// （主页面 / PiP / 多页面），只在实例内串行仍会让两个控制器读到同一旧快照
/// 并互相覆盖，因此读-改-写必须全部排进同一条应用级 Future 链。
///
/// 修订号用于丢弃“已被更新写入超越”的迟到任务；正常 FIFO 下不会触发，
/// 属于防御性检查，也让“保存中再改偏移”有确定的最终值。
class DanmakuSessionStore {
  DanmakuSessionStore({
    DanmakuSessionSink? sink,
    this.maxTargets = DanmakuSessionBook.maxTargets,
  }) : _sink = sink ?? LocalCacheDanmakuSessionSink();

  final DanmakuSessionSink _sink;
  final int maxTargets;

  /// 应用级写入链：所有实例共享，永不因单个任务失败而中断。
  static Future<void> _tail = Future<void>.value();

  /// 入队序号与实际落盘的最大序号。
  static int _issued = 0;
  static int _applied = 0;

  /// 读取单个目标；存储不可用或条目损坏时返回 null（不影响播放）。
  DanmakuTargetSession? read(DanmakuTarget target) {
    try {
      return _sink.read()[target.key];
    } catch (_) {
      return null;
    }
  }

  /// 保存一个目标会话；来源为空时删除该目标。
  Future<void> save(DanmakuTargetSession session) =>
      _enqueue((book) => book.upsert(session));

  /// 删除一个目标的会话。
  Future<void> remove(DanmakuTarget target) =>
      _enqueue((book) => book.remove(target.key));

  Future<void> _enqueue(void Function(DanmakuSessionBook book) mutate) {
    final revision = ++_issued;
    final task = _tail.then((_) async {
      // 已有更新的修订落盘：旧快照不得把新值覆盖回去。
      if (revision < _applied) return;
      final DanmakuSessionBook book;
      try {
        book = _sink.read();
      } catch (_) {
        // 读取失败多半是存储不可用：此时写入会抹掉既有会话，直接跳过。
        return;
      }
      mutate(book);
      book.trim(maxTargets);
      try {
        await _sink.write(book);
        if (revision > _applied) _applied = revision;
      } catch (_) {
        // 写入失败只影响下次恢复，不阻塞合并或播放。
      }
    });
    // 任务内部已吞掉异常，这里只是让链条继续可用。
    _tail = task;
    return task;
  }
}
