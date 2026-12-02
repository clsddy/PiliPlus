import 'package:PiliPlus/pages/video/danmaku_merge/model.dart';
import 'package:flutter_test/flutter_test.dart';

DanmakuSource _source({
  String bvid = 'BV1GJ411x7h7',
  int cid = 100,
  String title = 'source title',
  int offsetMs = 0,
  int? durationSeconds = 3600,
  DanmakuLoadProgress progress = DanmakuLoadProgress.idle,
}) => DanmakuSource(
  bvid: bvid,
  cid: cid,
  aid: 1,
  title: title,
  partTitle: 'P1',
  partPage: 1,
  author: 'UP',
  offsetMs: offsetMs,
  durationSeconds: durationSeconds,
  progress: progress,
);

void main() {
  group('task 1.1 source identity and session JSON', () {
    test('same CID is replaced even when BV changes', () {
      const target = DanmakuTarget(cid: 900, bvid: 'BVtarget');
      final collection = DanmakuSourceCollection();

      expect(
        collection.upsert(_source(bvid: 'BV1A', cid: 100), target: target),
        SourceAddResult.added,
      );
      expect(
        collection.upsert(_source(bvid: 'BV1B', cid: 100), target: target),
        SourceAddResult.replaced,
      );

      expect(collection.length, 1);
      expect(collection.sources.single.sourceId, 'BV1B:100');
    });

    test('same BV with different CID stays independent', () {
      const target = DanmakuTarget(cid: 900, bvid: 'BVtarget');
      final collection = DanmakuSourceCollection()
        ..upsert(_source(bvid: 'BV1A', cid: 100), target: target)
        ..upsert(_source(bvid: 'BV1A', cid: 101), target: target);

      expect(collection.length, 2);
      expect(collection.byCid(100)?.sourceId, 'BV1A:100');
      expect(collection.byCid(101)?.sourceId, 'BV1A:101');
    });

    test('current target CID is rejected as an external source', () {
      const target = DanmakuTarget(cid: 100, bvid: 'BVtarget');
      final collection = DanmakuSourceCollection();

      expect(
        collection.upsert(_source(cid: 100), target: target),
        SourceAddResult.rejectedTargetCid,
      );
      expect(collection.isEmpty, isTrue);
    });

    test('source without CID or BV is rejected', () {
      const target = DanmakuTarget(cid: 900, bvid: 'BVtarget');
      final collection = DanmakuSourceCollection();

      expect(
        collection.upsert(_source(cid: 0), target: target),
        SourceAddResult.rejectedInvalid,
      );
      expect(
        collection.upsert(_source(bvid: ''), target: target),
        SourceAddResult.rejectedInvalid,
      );
      expect(collection.isEmpty, isTrue);
    });

    test('source JSON requires bvid and cid and validates sourceId', () {
      final json = _source().toJson();
      expect(json['bvid'], 'BV1GJ411x7h7');
      expect(json['cid'], 100);
      expect(json['sourceId'], 'BV1GJ411x7h7:100');
      expect(json.containsKey('progress'), isFalse);
      expect(json.containsKey('status'), isFalse);
      expect(json.containsKey('content'), isFalse);

      final missingCid = Map<String, dynamic>.from(json)..remove('cid');
      expect(DanmakuSource.tryFromJson(missingCid), isNull);

      final missingBvid = Map<String, dynamic>.from(json)..remove('bvid');
      expect(DanmakuSource.tryFromJson(missingBvid), isNull);

      final mismatch = Map<String, dynamic>.from(json)
        ..['sourceId'] = 'BVother:100';
      expect(DanmakuSource.tryFromJson(mismatch), isNull);

      expect(DanmakuSource.tryFromJson(json)?.sourceId, 'BV1GJ411x7h7:100');
    });

    test('session JSON requires version, target CID and sources', () {
      final session = DanmakuTargetSession(
        targetCid: 900,
        targetBvid: 'BVtarget',
        updatedAtMs: 123,
        sources: [_source()],
      );
      final json = session.toJson();
      expect(json['version'], DanmakuTargetSession.schemaVersion);
      expect(json['targetCid'], 900);
      expect(json['sources'], hasLength(1));
      expect(json['sources'][0].containsKey('progress'), isFalse);

      final badVersion = Map<String, dynamic>.from(json)..['version'] = 2;
      expect(DanmakuTargetSession.tryFromJson(badVersion), isNull);

      final missingTarget = Map<String, dynamic>.from(json)
        ..remove('targetCid');
      expect(DanmakuTargetSession.tryFromJson(missingTarget), isNull);

      final missingSources = Map<String, dynamic>.from(json)..remove('sources');
      expect(DanmakuTargetSession.tryFromJson(missingSources), isNull);

      expect(DanmakuTargetSession.tryFromJson(json)?.targetCid, 900);
    });

    test('session skips bad sources and dedups by CID', () {
      const target = DanmakuTarget(cid: 900, bvid: 'BVtarget');
      final duplicateA = _source(bvid: 'BV1A', cid: 100);
      final duplicateB = _source(bvid: 'BV1B', cid: 100, title: 'newer');
      final bad = _source(cid: 0);
      final targetCid = _source(cid: 900);
      final validOther = _source(bvid: 'BV1A', cid: 101);

      final session = DanmakuTargetSession(
        targetCid: 900,
        targetBvid: 'BVtarget',
        updatedAtMs: 456,
        sources: [duplicateA, bad, targetCid, duplicateB, validOther],
      );
      final decoded = DanmakuTargetSession.tryFromJson(session.toJson());
      expect(decoded, isNotNull);
      expect(decoded!.sources, hasLength(2));
      expect(decoded.sources.map((e) => e.cid).toSet(), {100, 101});
      final replaced = decoded.sources.firstWhere((e) => e.cid == 100);
      expect(replaced.bvid, 'BV1B');
      expect(replaced.title, 'newer');
      expect(
        DanmakuSourceCollection(decoded.sources)
            .upsert(replaced, target: target),
        SourceAddResult.replaced,
      );
    });

    test('session JSON never persists runtime progress', () {
      final json = DanmakuTargetSession(
        targetCid: 900,
        targetBvid: 'BVtarget',
        updatedAtMs: 1,
        sources: [
          _source(
            progress: const DanmakuLoadProgress(
              status: DanmakuSourceStatus.ready,
              loadedSegments: 10,
              totalSegments: 10,
              loadedCount: 5000,
            ),
          ),
        ],
      ).toJson();

      final sourceJson = json['sources'][0] as Map<String, dynamic>;
      expect(sourceJson.containsKey('status'), isFalse);
      expect(sourceJson.containsKey('loadedSegments'), isFalse);
      expect(sourceJson.containsKey('loadedCount'), isFalse);
      expect(sourceJson.containsKey('rawSegments'), isFalse);
    });
  });

  group('task 1.2 offset conversion from raw progress', () {
    test('offset input maps advance and delay to signed milliseconds', () {
      expect(
        OffsetInput.milliseconds(
          direction: OffsetDirection.delay,
          milliseconds: 1000,
        ).offsetMs,
        1000,
      );
      expect(
        OffsetInput.milliseconds(
          direction: OffsetDirection.advance,
          milliseconds: 1000,
        ).offsetMs,
        -1000,
      );
      expect(const OffsetInput.zero().offsetMs, 0);
    });

    test('zero offset and 99/100/101 ms are preserved exactly', () {
      expect(
        DanmakuTimeline.resolveProgressMs(rawProgressMs: 99, offsetMs: 0),
        99,
      );
      expect(
        DanmakuTimeline.resolveProgressMs(rawProgressMs: 100, offsetMs: 0),
        100,
      );
      expect(
        DanmakuTimeline.resolveProgressMs(rawProgressMs: 101, offsetMs: 0),
        101,
      );

      expect(
        DanmakuTimeline.resolveProgressMs(rawProgressMs: 1000, offsetMs: 99),
        1099,
      );
      expect(
        DanmakuTimeline.resolveProgressMs(rawProgressMs: 1000, offsetMs: 100),
        1100,
      );
      expect(
        DanmakuTimeline.resolveProgressMs(rawProgressMs: 1000, offsetMs: 101),
        1101,
      );
      expect(DanmakuTimeline.bucketIndex(1099), 10);
      expect(DanmakuTimeline.bucketIndex(1100), 11);
      expect(DanmakuTimeline.bucketIndex(1101), 11);
    });

    test('repeated offset edits do not accumulate', () {
      final source = _source(offsetMs: 0);
      final plusTen = source.applyOffset(
        OffsetInput.milliseconds(
          direction: OffsetDirection.delay,
          milliseconds: 10000,
        ),
      );
      final plusTwenty = plusTen.applyOffset(
        OffsetInput.milliseconds(
          direction: OffsetDirection.delay,
          milliseconds: 20000,
        ),
      );

      expect(plusTen.offsetMs, 10000);
      expect(plusTwenty.offsetMs, 20000);
      expect(
        DanmakuTimeline.resolveProgressMs(
          rawProgressMs: 5000,
          offsetMs: plusTwenty.offsetMs,
        ),
        25000,
      );
      expect(
        DanmakuTimeline.resolveProgressMs(
          rawProgressMs: 5000,
          offsetMs: plusTen.offsetMs,
        ),
        15000,
      );
    });

    test('negative time is excluded instead of clamped to zero', () {
      expect(
        DanmakuTimeline.resolveProgressMs(
          rawProgressMs: 500,
          offsetMs: -1000,
        ),
        isNull,
      );
      expect(
        DanmakuTimeline.resolveProgressMs(
          rawProgressMs: 1000,
          offsetMs: -1000,
        ),
        0,
      );
      expect(
        DanmakuTimeline.resolveProgressMs(rawProgressMs: -1, offsetMs: 1000),
        isNull,
      );
    });

    test('unknown duration excludes only negatives; known duration excludes overflow', () {
      expect(
        DanmakuTimeline.resolveProgressMs(
          rawProgressMs: 5000,
          offsetMs: 10000,
          targetDurationMs: null,
        ),
        15000,
      );
      expect(
        DanmakuTimeline.resolveProgressMs(
          rawProgressMs: 5000,
          offsetMs: 10000,
          targetDurationMs: 15000,
        ),
        15000,
      );
      expect(
        DanmakuTimeline.resolveProgressMs(
          rawProgressMs: 5000,
          offsetMs: 10000,
          targetDurationMs: 14999,
        ),
        isNull,
      );
      expect(
        DanmakuTimeline.resolveProgressMs(
          rawProgressMs: 5000,
          offsetMs: 10000,
          targetDurationMs: 0,
        ),
        15000,
      );
    });

    test('duration becoming known only triggers local rebuild', () {
      final rawProgress = [1000, 2000, 3000];
      final unknown = DanmakuTimeline.rebuildProgressMs(
        rawProgress,
        offsetMs: 5000,
      );
      final known = DanmakuTimeline.rebuildProgressMs(
        rawProgress,
        offsetMs: 5000,
        targetDurationMs: 7000,
      );

      expect(unknown, [6000, 7000, 8000]);
      expect(known, [6000, 7000, null]);
      expect(rawProgress, [1000, 2000, 3000]);
    });
  });
}
