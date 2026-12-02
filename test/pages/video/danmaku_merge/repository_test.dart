import 'dart:async';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/repository.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:dio/dio.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';

const _bvid = 'BV1GJ411x7h7';
const _otherBvid = 'BV1xx411c7mD';

class RecordingVideoIntro {
  final List<String> calls = <String>[];

  Future<LoadingState<VideoDetailData>> Function(String bvid)? handler;

  Future<LoadingState<VideoDetailData>> call(String bvid) {
    calls.add(bvid);
    return handler!(bvid);
  }
}

class RecordingSearch {
  final List<({String keyword, int page})> calls =
      <({String keyword, int page})>[];

  Future<LoadingState<SearchVideoData>> Function(String keyword, int page)?
  handler;

  Future<LoadingState<SearchVideoData>> call(String keyword, int page) {
    calls.add((keyword: keyword, page: page));
    return handler!(keyword, page);
  }
}

class RecordingSegmentLoader {
  RecordingSegmentLoader({this.delay = Duration.zero});

  final Duration delay;
  final List<({int cid, int segment})> calls = <({int cid, int segment})>[];
  int active = 0;
  int peak = 0;

  Future<LoadingState<DmSegMobileReply>> Function(
    int cid,
    int segment,
    CancelToken? token,
  )?
  handler;

  Future<LoadingState<DmSegMobileReply>> call({
    required int cid,
    required int segmentIndex,
    CancelToken? cancelToken,
  }) async {
    calls.add((cid: cid, segment: segmentIndex));
    active++;
    if (active > peak) peak = active;
    try {
      if (handler != null) {
        return await handler!(cid, segmentIndex, cancelToken);
      }
      if (delay != Duration.zero) {
        await Future<void>.delayed(delay);
      }
      return Success(DmSegMobileReply());
    } finally {
      active--;
    }
  }
}

VideoDetailData _video({
  String bvid = _bvid,
  int? cid = 100,
  int? duration,
  List<Part>? pages,
  String title = 'video title',
  String author = 'UP',
}) => VideoDetailData(
  bvid: bvid,
  aid: 1,
  title: title,
  duration: duration,
  cid: cid,
  owner: Owner(name: author),
  pages: pages,
);

Part _part({
  int? cid,
  int? duration,
  int page = 1,
  String title = 'P1',
}) => Part(cid: cid, page: page, part: title, duration: duration);

SearchVideoItemModel _searchItem({
  String bvid = _bvid,
  String title = 'search video',
  String author = 'UP',
  String duration = '07:00',
}) => SearchVideoItemModel.fromJson(<String, dynamic>{
  'id': 1,
  'aid': 1,
  'bvid': bvid,
  'title': title,
  'description': 'desc',
  'pic': 'https://example.invalid/cover.jpg',
  'pubdate': 1,
  'senddate': 1,
  'duration': duration,
  'mid': 1,
  'author': author,
  'upic': 'https://example.invalid/avatar.jpg',
  'play': 1,
  'danmaku': 1,
  'favorite': 1,
  'review': 1,
  'like': 1,
});

SourcePartInfo _partInfo({
  String bvid = _bvid,
  int cid = 100,
  int? durationSeconds = 2880,
  int page = 1,
  String partTitle = 'P1',
  bool validated = true,
}) => SourcePartInfo(
  bvid: bvid,
  cid: cid,
  page: page,
  partTitle: partTitle,
  durationSeconds: durationSeconds,
  durationOrigin: durationSeconds == null
      ? DurationOrigin.missing
      : DurationOrigin.part,
  videoTitle: 'video title',
  validated: validated,
);

SourceLoadSnapshot _snapshot({
  String sourceId = '$_bvid:100',
  String bvid = _bvid,
  int cid = 100,
  int totalSegments = 2,
}) => SourceLoadSnapshot(
  sourceId: sourceId,
  bvid: bvid,
  cid: cid,
  totalSegments: totalSegments,
  loadedCount: totalSegments,
  rawSegments: <int, List<DanmakuElem>>{
    for (var i = 1; i <= totalSegments; i++)
      i: <DanmakuElem>[
        DanmakuElem(id: Int64(i), progress: i * 1000, content: 'old$i'),
      ],
  },
);

/// Test host: commit only successful outcomes, optionally behind a revision
/// or active-source guard. The repository itself never commits.
void _commit(
  SourceLoadStore store,
  SourceLoadOutcome outcome, {
  bool Function()? canCommit,
}) {
  if (!outcome.success) return;
  store.commitIf(
    outcome.snapshot!,
    canCommit: canCommit ?? () => true,
  );
}

void main() {
  group('task 2.1 cancel token wiring in repository', () {
    test('cancel before first segment starts no request', () async {
      final segments = RecordingSegmentLoader();
      final repo = DanmakuMergeRepository(segmentLoader: segments.call);
      final token = CancelToken()..cancel();

      final outcome = await repo.loadSource(
        _partInfo(durationSeconds: 720),
        cancelToken: token,
      );
      final batch = await repo.loadBatch(<SourcePartInfo>[
        _partInfo(durationSeconds: 720),
        _partInfo(cid: 201, durationSeconds: 720),
      ], cancelToken: token);

      expect(outcome.cancelled, isTrue);
      expect(outcome.success, isFalse);
      expect(batch.allSuccess, isFalse);
      expect(batch.hasCancelled, isTrue);
      expect(batch.outcomes, hasLength(2));
      expect(batch.outcomes.every((item) => item.cancelled), isTrue);
      expect(segments.calls, isEmpty);
    });

    test(
      'cancel mid-load stops unstarted segments and is not retried',
      () async {
        final segments = RecordingSegmentLoader();
        final firstStarted = Completer<void>();
        final release = Completer<void>();
        final token = CancelToken();
        segments.handler = (cid, segment, requestToken) async {
          if (segment == 1) {
            firstStarted.complete();
            await release.future;
            return const Error('请求已被取消，请重新请求');
          }
          return Success(DmSegMobileReply());
        };

        final repo = DanmakuMergeRepository(
          segmentLoader: segments.call,
          maxConcurrentSegments: 1,
        );
        final future = repo.loadSource(
          _partInfo(durationSeconds: 720),
          cancelToken: token,
        );

        await firstStarted.future;
        token.cancel();
        release.complete();
        final outcome = await future;

        expect(outcome.cancelled, isTrue);
        expect(segments.calls, <({int cid, int segment})>[
          (cid: 100, segment: 1),
        ]);
      },
    );
  });

  group('task 2.2 input parsing, search and authoritative details', () {
    test(
      'complete BV link resolves authoritative parts without body download',
      () async {
        final intro = RecordingVideoIntro()
          ..handler = (_) async => Success(
            _video(
              pages: [
                _part(cid: 101, duration: 360, page: 1, title: 'P1'),
                _part(cid: 102, duration: 720, page: 2, title: 'P2'),
              ],
            ),
          );
        final segments = RecordingSegmentLoader();
        final repo = DanmakuMergeRepository(
          videoIntroLoader: intro.call,
          segmentLoader: segments.call,
        );
        final input = repo.parseInput(
          'https://www.bilibili.com/video/BV1GJ411x7h7?p=1',
        );
        expect(input, isA<DirectSourceInput>());
        expect((input as DirectSourceInput).bvid, _bvid);

        final result = await repo.resolveVideoByInput(
          'https://www.bilibili.com/video/BV1GJ411x7h7?p=1',
        );
        expect(result, isA<Success<SourceVideo>>());
        final video = result.data;
        expect(intro.calls, [_bvid]);
        expect(video.parts, hasLength(2));
        expect(video.parts[0].partTitle, 'P1');
        expect(video.parts[1].cid, 102);
        expect(video.parts[1].durationSeconds, 720);
        expect(segments.calls, isEmpty);
      },
    );

    test('av input converts to BV before videoIntro', () async {
      final intro = RecordingVideoIntro()
        ..handler = (_) async => Success(_video(cid: 100, duration: 60));
      final repo = DanmakuMergeRepository(videoIntroLoader: intro.call);
      final converted = IdUtils.av2bv(170001);

      final result = await repo.resolveVideoByInput('av170001');
      expect(result, isA<Success<SourceVideo>>());
      expect(intro.calls, [converted]);
    });

    test('keyword search uses only page 1 and returns data only', () async {
      var pageTwoCalled = false;
      final search = RecordingSearch()
        ..handler = (keyword, page) async {
          if (page != 1) pageTwoCalled = true;
          return Success(
            SearchVideoData(
              numResults: 2,
              list: [
                _searchItem(),
                _searchItem(bvid: _otherBvid, title: 'second'),
              ],
            ),
          );
        };
      final repo = DanmakuMergeRepository(videoSearchLoader: search.call);

      final result = await repo.searchFirstPage('  关键词  ');
      expect(result, isA<Success<SourceSearchResult>>());
      final page = result.data;
      expect(page.page, 1);
      expect(page.keyword, '关键词');
      expect(page.items, hasLength(2));
      expect(search.calls, hasLength(1));
      expect(search.calls.single.keyword, '关键词');
      expect(search.calls.single.page, 1);
      expect(pageTwoCalled, isFalse);
    });

    test(
      'missing CID and failed video return errors without body requests',
      () async {
        final intro = RecordingVideoIntro()
          ..handler = (bvid) async => bvid == _bvid
              ? Success(_video(cid: null, duration: 100))
              : const Error('视频不可用');
        final segments = RecordingSegmentLoader();
        final repo = DanmakuMergeRepository(
          videoIntroLoader: intro.call,
          segmentLoader: segments.call,
        );

        final missing = await repo.resolveVideo(_bvid);
        final failed = await repo.resolveVideo(_otherBvid);
        expect(missing, isA<Error>());
        expect(failed, isA<Error>());
        expect(segments.calls, isEmpty);
      },
    );

    test('part duration falls back to video duration', () async {
      final intro = RecordingVideoIntro()
        ..handler = (_) async => Success(
          _video(
            duration: 600,
            pages: [
              _part(cid: 101, duration: null, page: 1, title: 'missing'),
              _part(cid: 102, duration: 300, page: 2, title: 'present'),
            ],
          ),
        );
      final repo = DanmakuMergeRepository(videoIntroLoader: intro.call);

      final result = await repo.resolveVideo(_bvid);
      expect(result, isA<Success<SourceVideo>>());
      final parts = result.data.parts;
      expect(parts[0].durationSeconds, 600);
      expect(parts[0].durationOrigin, DurationOrigin.video);
      expect(parts[1].durationSeconds, 300);
      expect(parts[1].durationOrigin, DurationOrigin.part);
    });

    test('invalid BV is rejected without videoIntro', () async {
      final intro = RecordingVideoIntro();
      final repo = DanmakuMergeRepository(videoIntroLoader: intro.call);
      final result = await repo.resolveVideo('not-a-bv');
      expect(result, isA<Error>());
      expect(intro.calls, isEmpty);
    });

    test('unselected parts never start body requests', () async {
      final intro = RecordingVideoIntro()
        ..handler = (_) async => Success(
          _video(
            pages: [
              _part(cid: 101, duration: 360, page: 1, title: 'P1'),
              _part(cid: 102, duration: 360, page: 2, title: 'P2'),
              _part(cid: 103, duration: 360, page: 3, title: 'P3'),
            ],
          ),
        );
      final segments = RecordingSegmentLoader();
      final repo = DanmakuMergeRepository(
        videoIntroLoader: intro.call,
        segmentLoader: segments.call,
      );

      final result = await repo.resolveVideo(_bvid);
      expect(result, isA<Success<SourceVideo>>());
      expect(segments.calls, isEmpty);

      final selected = result.data.parts[2];
      final outcome = await repo.loadSource(selected);
      expect(outcome.success, isTrue);
      expect(segments.calls.map((e) => e.cid), everyElement(103));
      expect(segments.calls.map((e) => e.segment), [1]);
    });
  });

  group('task 2.3 bounded segment loading', () {
    test('segment count is ceil(duration/360) and minimum one', () {
      expect(segmentCountForDuration(1), 1);
      expect(segmentCountForDuration(360), 1);
      expect(segmentCountForDuration(361), 2);
      expect(segmentCountForDuration(2880), 8);
      expect(segmentCountForDuration(2881), 9);
      expect(segmentCountForDuration(0), 0);
    });

    test('eight-segment source requests 1..8 with peak at most 3', () async {
      final segments = RecordingSegmentLoader(
        delay: const Duration(milliseconds: 2),
      );
      final repo = DanmakuMergeRepository(segmentLoader: segments.call);
      final outcome = await repo.loadSource(
        _partInfo(durationSeconds: 8 * 360),
      );

      expect(outcome.success, isTrue);
      expect(segments.calls, hasLength(8));
      expect(segments.calls.map((e) => e.segment), [
        1,
        2,
        3,
        4,
        5,
        6,
        7,
        8,
      ]);
      expect(segments.peak, lessThanOrEqualTo(3));
      expect(outcome.snapshot!.loadedSegments, 8);
      expect(outcome.snapshot!.loadedCount, 0);
      expect(segments.calls.any((e) => e.segment == 9), isFalse);
    });

    test('batch loads sources sequentially', () async {
      final segments = RecordingSegmentLoader(
        delay: const Duration(milliseconds: 2),
      );
      final repo = DanmakuMergeRepository(segmentLoader: segments.call);
      final first = _partInfo(cid: 201, durationSeconds: 720);
      final second = _partInfo(cid: 202, durationSeconds: 1080);

      final result = await repo.loadBatch(<SourcePartInfo>[first, second]);
      expect(result.allSuccess, isTrue);
      final cids = segments.calls.map((e) => e.cid).toList();
      expect(cids, [201, 201, 202, 202, 202]);
      expect(segments.peak, lessThanOrEqualTo(3));
    });
  });

  group('task 2.4 atomic commit and failure isolation', () {
    test('middle failure does not commit a partial source', () async {
      final segments = RecordingSegmentLoader()
        ..handler = (cid, segment, token) async {
          if (segment == 4) return const Error('network failed');
          return Success(
            DmSegMobileReply(
              elems: [
                DanmakuElem(id: Int64(segment), progress: segment * 1000),
              ],
            ),
          );
        };
      final repo = DanmakuMergeRepository(segmentLoader: segments.call);

      final outcome = await repo.loadSource(
        _partInfo(durationSeconds: 8 * 360),
      );
      expect(outcome.isFailure, isTrue);
      expect(outcome.snapshot, isNull);
      expect(segments.calls.any((e) => e.segment == 9), isFalse);
    });

    test('last calculated -304 is an empty final segment', () async {
      final segments = RecordingSegmentLoader()
        ..handler = (cid, segment, token) async {
          if (segment == 8) return const Error('-304', code: -304);
          return Success(
            DmSegMobileReply(
              elems: [
                DanmakuElem(id: Int64(segment), progress: segment * 1000),
              ],
            ),
          );
        };
      final store = SourceLoadStore();
      final repo = DanmakuMergeRepository(segmentLoader: segments.call);

      final outcome = await repo.loadSource(
        _partInfo(durationSeconds: 8 * 360),
      );
      expect(outcome.success, isTrue);
      expect(outcome.snapshot!.loadedSegments, 8);
      expect(outcome.snapshot!.loadedCount, 7);
      expect(outcome.snapshot!.rawSegments[8], isEmpty);
      expect(segments.calls.map((e) => e.segment), [1, 2, 3, 4, 5, 6, 7, 8]);
      _commit(store, outcome);
      expect(store[outcome.snapshot!.sourceId], same(outcome.snapshot));
    });

    test('middle -304 is a failure and is not probed further', () async {
      final segments = RecordingSegmentLoader()
        ..handler = (cid, segment, token) async {
          if (segment == 4) return const Error('-304', code: -304);
          return Success(DmSegMobileReply());
        };
      final repo = DanmakuMergeRepository(segmentLoader: segments.call);

      final outcome = await repo.loadSource(
        _partInfo(durationSeconds: 8 * 360),
      );
      expect(outcome.isFailure, isTrue);
      expect(outcome.snapshot, isNull);
      expect(segments.calls.any((e) => e.segment == 9), isFalse);
    });

    test('zero-danmaku source commits ready with count 0', () async {
      final segments = RecordingSegmentLoader();
      final store = SourceLoadStore();
      final repo = DanmakuMergeRepository(segmentLoader: segments.call);

      final outcome = await repo.loadSource(
        _partInfo(durationSeconds: 720),
      );
      expect(outcome.success, isTrue);
      expect(outcome.snapshot!.loadedCount, 0);
      expect(outcome.snapshot!.isEmpty, isTrue);
      expect(outcome.progress.isReady, isTrue);
      expect(outcome.progress.loadedCount, 0);
      _commit(store, outcome);
      expect(store[outcome.snapshot!.sourceId], same(outcome.snapshot));
    });

    test('refresh failure keeps the old ready snapshot', () async {
      final store = SourceLoadStore()..commit(_snapshot(totalSegments: 2));
      final old = store['$_bvid:100'];
      final segments = RecordingSegmentLoader()
        ..handler = (cid, segment, token) async =>
            const Error('refresh failed');
      final repo = DanmakuMergeRepository(segmentLoader: segments.call);

      final outcome = await repo.loadSource(
        _partInfo(durationSeconds: 720),
      );
      expect(outcome.isFailure, isTrue);
      _commit(store, outcome);
      expect(store['$_bvid:100'], same(old));
    });

    test('successful refresh replaces the old snapshot atomically', () async {
      final store = SourceLoadStore()..commit(_snapshot(totalSegments: 2));
      final old = store['$_bvid:100'];
      final gate = Completer<void>();
      final segments = RecordingSegmentLoader()
        ..handler = (cid, segment, token) async {
          if (segment == 1) {
            await gate.future;
          }
          return Success(
            DmSegMobileReply(
              elems: [
                DanmakuElem(id: Int64(segment), progress: 1000),
              ],
            ),
          );
        };
      final repo = DanmakuMergeRepository(segmentLoader: segments.call);

      final future = repo.loadSource(
        _partInfo(durationSeconds: 720),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(store['$_bvid:100'], same(old));

      gate.complete();
      final outcome = await future;
      expect(outcome.success, isTrue);
      _commit(store, outcome);
      expect(store['$_bvid:100'], same(outcome.snapshot));
      expect(store['$_bvid:100'], isNot(same(old)));
    });

    test('batch partial failure does not clear other sources', () async {
      final segments = RecordingSegmentLoader()
        ..handler = (cid, segment, token) async {
          if (cid == 201) return const Error('first failed');
          return Success(DmSegMobileReply());
        };
      final store = SourceLoadStore();
      final repo = DanmakuMergeRepository(segmentLoader: segments.call);

      final result = await repo.loadBatch(
        <SourcePartInfo>[
          _partInfo(cid: 201, durationSeconds: 360),
          _partInfo(cid: 202, durationSeconds: 360),
        ],
      );

      expect(result.hasFailure, isTrue);
      expect(result.outcomes[0].isFailure, isTrue);
      expect(result.outcomes[1].success, isTrue);
      for (final outcome in result.outcomes) {
        _commit(store, outcome);
      }
      expect(store.snapshots.keys, ['$_bvid:202']);
    });

    test('stale completion cannot replace a newer revision', () {
      final store = SourceLoadStore();
      final newer = _snapshot(totalSegments: 3);
      store.commit(newer);

      final stale = _snapshot(totalSegments: 2);
      final committed = store.commitIf(
        stale,
        canCommit: () => false,
      );

      expect(committed, isFalse);
      expect(store['$_bvid:100'], same(newer));
    });

    test('late completion after removal does not resurrect a source', () {
      final store = SourceLoadStore()
        ..commit(_snapshot(totalSegments: 2))
        ..remove('$_bvid:100');

      final late = _snapshot(totalSegments: 2);
      final committed = store.commitIf(
        late,
        canCommit: () => store['$_bvid:100'] != null,
      );

      expect(committed, isFalse);
      expect(store['$_bvid:100'], isNull);
    });

    test('same CID with a new BV replaces the stale store key', () {
      final old = _snapshot(totalSegments: 2);
      final replacement = _snapshot(
        sourceId: '$_otherBvid:100',
        bvid: _otherBvid,
        totalSegments: 3,
      );
      final store = SourceLoadStore()
        ..commit(old)
        ..commit(replacement);

      expect(store.snapshots, hasLength(1));
      expect(store['$_bvid:100'], isNull);
      expect(store['$_otherBvid:100'], same(replacement));
      expect(store.byCid(100), same(replacement));
    });

    test('last -304 on an unvalidated part remains a failure', () async {
      final segments = RecordingSegmentLoader()
        ..handler = (cid, segment, token) async =>
            const Error('-304', code: -304);
      final repo = DanmakuMergeRepository(segmentLoader: segments.call);

      final outcome = await repo.loadSource(
        _partInfo(durationSeconds: 360, validated: false),
      );
      expect(outcome.isFailure, isTrue);
      expect(outcome.snapshot, isNull);
    });

    test('last -304 without an error code is not treated as empty', () async {
      final segments = RecordingSegmentLoader()
        ..handler = (cid, segment, token) async => const Error('-304');
      final repo = DanmakuMergeRepository(segmentLoader: segments.call);

      final outcome = await repo.loadSource(
        _partInfo(durationSeconds: 360),
      );
      expect(outcome.isFailure, isTrue);
      expect(outcome.snapshot, isNull);
    });
  });

  group('task 2.5 error and cancellation isolation', () {
    test('missing duration fails clearly without any request', () async {
      final segments = RecordingSegmentLoader();
      final repo = DanmakuMergeRepository(segmentLoader: segments.call);

      final outcome = await repo.loadSource(_partInfo(durationSeconds: null));
      expect(outcome.isFailure, isTrue);
      expect(outcome.error, contains('有效时长'));
      expect(segments.calls, isEmpty);
    });

    test('missing CID fails clearly without any request', () async {
      final segments = RecordingSegmentLoader();
      final repo = DanmakuMergeRepository(segmentLoader: segments.call);

      final outcome = await repo.loadSource(_partInfo(cid: 0));
      expect(outcome.isFailure, isTrue);
      expect(outcome.error, contains('CID'));
      expect(segments.calls, isEmpty);
    });

    test('network, parse and conversion failures are isolated', () async {
      final network = RecordingSegmentLoader()
        ..handler = (cid, segment, token) async => const Error('network');
      final first = await DanmakuMergeRepository(
        segmentLoader: network.call,
      ).loadSource(_partInfo(durationSeconds: 360));
      expect(first.isFailure, isTrue);

      final parse = RecordingSegmentLoader()
        ..handler = (cid, segment, token) {
          throw const FormatException('bad protobuf');
        };
      final second = await DanmakuMergeRepository(
        segmentLoader: parse.call,
      ).loadSource(_partInfo(durationSeconds: 360));
      expect(second.isFailure, isTrue);
      expect(second.error, contains('bad protobuf'));

      final convert = RecordingSegmentLoader();
      final third = await DanmakuMergeRepository(
        segmentLoader: convert.call,
        segmentProcessor: (segment, response) {
          throw StateError('filter failed');
        },
      ).loadSource(_partInfo(durationSeconds: 360));
      expect(third.isFailure, isTrue);
      expect(third.error, contains('转换/过滤失败'));
    });

    test('a segment error is not retried by the repository', () async {
      final segments = RecordingSegmentLoader()
        ..handler = (cid, segment, token) async =>
            const Error('connection error');
      final repo = DanmakuMergeRepository(
        segmentLoader: segments.call,
        maxConcurrentSegments: 1,
      );

      final outcome = await repo.loadSource(
        _partInfo(durationSeconds: 360),
      );
      expect(outcome.isFailure, isTrue);
      expect(segments.calls, hasLength(1));
      expect(segments.calls.single.segment, 1);
    });

    test(
      'cancel with three segments in flight stops unstarted segments and '
      'later sources',
      () async {
        final segments = RecordingSegmentLoader();
        final gate = Completer<void>();
        final token = CancelToken();
        segments.handler = (cid, segment, requestToken) async {
          await gate.future;
          return Success(DmSegMobileReply());
        };
        final repo = DanmakuMergeRepository(segmentLoader: segments.call);

        final future = repo.loadBatch(<SourcePartInfo>[
          _partInfo(cid: 201, durationSeconds: 8 * 360),
          _partInfo(cid: 202, durationSeconds: 360),
        ], cancelToken: token);

        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(segments.calls, hasLength(3), reason: 'peak window is three');
        expect(segments.peak, lessThanOrEqualTo(3));

        token.cancel();
        // Let the page-level token propagate to the source token before the
        // in-flight segments complete, so a freed slot cannot start segment 4.
        await Future<void>.delayed(Duration.zero);
        gate.complete();
        final result = await future;

        expect(segments.calls, hasLength(3));
        expect(segments.calls.map((e) => e.segment), [1, 2, 3]);
        expect(segments.calls.any((e) => e.cid == 202), isFalse);
        expect(result.outcomes, hasLength(2));
        expect(result.outcomes.every((outcome) => outcome.cancelled), isTrue);
        expect(result.outcomes.first.snapshot, isNull);
      },
    );

    test('batch cancel stops unstarted sources', () async {
      final segments = RecordingSegmentLoader();
      final token = CancelToken()..cancel();
      final repo = DanmakuMergeRepository(segmentLoader: segments.call);

      final result = await repo.loadBatch(
        <SourcePartInfo>[
          _partInfo(durationSeconds: 360),
          _partInfo(cid: 201, durationSeconds: 360),
        ],
        cancelToken: token,
      );

      expect(result.hasCancelled, isTrue);
      expect(result.outcomes, hasLength(2));
      expect(result.outcomes.every((e) => e.cancelled), isTrue);
      expect(segments.calls, isEmpty);
    });
  });
}
