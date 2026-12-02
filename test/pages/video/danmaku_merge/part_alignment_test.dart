import 'package:PiliPlus/pages/video/danmaku_merge/part_alignment.dart';
import 'package:flutter_test/flutter_test.dart';

/// 5.1 / 5.2 的纯逻辑测试：解析、优先级、累计顺延、输入记忆编解码。
void main() {
  group('5.1 effective duration parsing', () {
    const parser = PartAlignmentParser();

    test('accepts integer seconds, mm:ss and hh:mm:ss', () {
      expect(parser.parseSeconds('420'), 420);
      expect(parser.parseSeconds('7:00'), 420);
      expect(parser.parseSeconds('1:02:03'), 3723);
      // 规格示例里带空白的输入按 trim 后处理。
      expect(parser.parseSeconds(' 7:00 '), 420);
      expect(parser.parseSeconds('\t24:00\n'), 1440);
      expect(parser.parseSeconds('0'), 0);
      expect(parser.parseSeconds('00:00'), 0);
      expect(parser.parseSeconds('0:00:00'), 0);
      expect(parser.parseSeconds('1:2'), 62);
      expect(parser.parseSeconds('1:2:3'), 3723);
    });

    test('rejects negative, decimal, extra colon and missing segments', () {
      for (final text in <String>[
        '-5',
        '-7:00',
        '1.5',
        '7:00.5',
        '1:60',
        '1:2:60',
        '1:2:3:4',
        '1:',
        ':30',
        '1::2',
        '',
        '   ',
        'abc',
        '7:0a',
        '1 2',
        '0x10',
        '+5',
      ]) {
        expect(
          parser.parseSeconds(text),
          isNull,
          reason: '「$text」必须被判定为无效，不得当成零或错误进位',
        );
        expect(parser.isInvalid(text), text.trim().isNotEmpty);
      }
    });

    test('rejects millisecond and hour overflow instead of wrapping', () {
      // 秒 → 毫秒换算边界：9223372036854775 * 1000 仍可表示。
      expect(parser.parseSeconds('9223372036854775'), 9223372036854775);
      expect(parser.parseSeconds('9223372036854776'), isNull);
      expect(parser.parseSeconds('2562047788016:00:00'), isNull);
      expect(parser.parseSeconds('999999999999999999999999'), isNull);
      expect(parser.parseSeconds('999999999999999999:00:00'), isNull);
    });

    test('empty text is not invalid, it means "not filled"', () {
      expect(parser.isInvalid(''), isFalse);
      expect(parser.isInvalid('   '), isFalse);
      expect(parser.isInvalid('0'), isFalse);
      expect(parser.isInvalid('1:60'), isTrue);
    });
  });

  group('5.2 priority and cumulative offset', () {
    List<AlignedPart> partsOf(int count) => <AlignedPart>[
      for (var index = 0; index < count; index++)
        AlignedPart(
          cid: 201 + index,
          page: index + 1,
          // B 站片长只作对照：故意设成一个会被误用的显眼值。
          bilibiliDurationSeconds: 1800,
        ),
    ];

    PartAlignmentResult run({
      int partCount = 4,
      Set<int>? selected,
      String? equal,
      String? total,
      Map<int, String> perPart = const <int, String>{},
    }) => PartAlignment.compute(
      parts: partsOf(partCount),
      selectedCids:
          selected ?? <int>{for (var i = 0; i < partCount; i++) 201 + i},
      equalLengthText: equal,
      totalLengthText: total,
      perPartTexts: perPart,
    );

    test('P1/P2/P4 offsets are 0, 420 and 840 seconds', () {
      final result = run(
        selected: {201, 202, 204},
        perPart: {201: '7:00', 202: '7:00', 204: '3:00'},
      );

      expect(result.entryOf(201)!.offsetSeconds, 0);
      expect(result.entryOf(202)!.offsetSeconds, 420);
      expect(result.entryOf(204)!.offsetSeconds, 840);
      expect(result.entryOf(203)!.offsetSeconds, isNull);
      expect(result.offsetsMs, {201: 0, 202: 420000, 204: 840000});
      expect(
        result.entries.map((entry) => entry.cid),
        [201, 202, 203, 204],
        reason: '结果按分 P 原始顺序排列',
      );
    });

    test('cancelling P2 removes its offset and lowers P4 to 420', () {
      final result = run(
        selected: {201, 204},
        perPart: {201: '7:00', 202: '7:00', 204: '3:00'},
      );

      expect(result.entryOf(202)!.offsetSeconds, isNull);
      expect(result.entryOf(202)!.effectiveSeconds, 420);
      expect(result.entryOf(204)!.offsetSeconds, 420);
      expect(result.selectedEffectiveCount, 2);
      expect(result.selectedEffectiveTotalSeconds, 420 + 180);
    });

    test('a selected first part without duration does not accumulate', () {
      final result = run(
        selected: {201, 202},
        perPart: {202: '7:00'},
      );

      expect(result.entryOf(201)!.effectiveSeconds, isNull);
      expect(result.entryOf(201)!.offsetSeconds, isNull);
      expect(result.entryOf(202)!.offsetSeconds, 0);
    });

    test('equal length wins over per-part and total average', () {
      final result = run(
        equal: '7:00',
        total: '24:00',
        perPart: {202: '5:00'},
      );

      for (final entry in result.entries) {
        expect(entry.effectiveSeconds, 420, reason: 'P${entry.page}');
        expect(entry.origin, EffectiveDurationOrigin.equalLength);
      }
      expect(
        result.entries.map((entry) => entry.offsetSeconds),
        [0, 420, 840, 1260],
      );
    });

    test('a non-divisible total splits with integer average', () {
      final result = run(total: '00:07');

      // 7 秒 / 4 个分 P = 1 秒（向下取整，不四舍五入）。
      for (final entry in result.entries) {
        expect(entry.effectiveSeconds, 1);
        expect(entry.origin, EffectiveDurationOrigin.totalAverage);
      }
      expect(
        result.entries.map((entry) => entry.offsetSeconds),
        [0, 1, 2, 3],
      );
    });

    test('only the total is filled: every part uses total / part count', () {
      final result = run(total: '24:00');

      for (final entry in result.entries) {
        expect(entry.effectiveSeconds, 360);
        expect(entry.origin, EffectiveDurationOrigin.totalAverage);
      }
      expect(
        result.entries.map((entry) => entry.offsetSeconds),
        [0, 360, 720, 1080],
      );
    });

    test('per-part values stay when there is no equal length', () {
      final result = run(total: '24:00', perPart: {204: '3:00'});

      expect(result.entryOf(201)!.effectiveSeconds, 360);
      expect(result.entryOf(202)!.effectiveSeconds, 360);
      expect(result.entryOf(203)!.effectiveSeconds, 360);
      expect(result.entryOf(204)!.effectiveSeconds, 180);
      expect(result.entryOf(204)!.origin, EffectiveDurationOrigin.perPart);
      expect(result.entryOf(204)!.offsetSeconds, 1080);
    });

    test('an invalid per-part input is never treated as zero', () {
      final result = run(perPart: {201: '1:60', 202: '7:00'});

      expect(result.entryOf(201)!.effectiveSeconds, isNull);
      expect(result.entryOf(201)!.perPartInvalid, isTrue);
      expect(result.entryOf(201)!.offsetSeconds, isNull);
      expect(result.entryOf(202)!.offsetSeconds, 0);
    });

    test('an invalid per-part input never falls back to the average', () {
      // 两个分 P：24:00 均分为 12:00。回退缺陷会让 P1 也拿到 12:00。
      final result = run(
        partCount: 2,
        total: '24:00',
        perPart: {201: '1:60'},
        selected: {201, 202},
      );

      final p1 = result.entryOf(201)!;
      expect(p1.perPartInvalid, isTrue);
      expect(p1.effectiveSeconds, isNull, reason: '无效输入不得被总时长均分顶替');
      expect(p1.origin, EffectiveDurationOrigin.none);
      expect(p1.offsetSeconds, isNull);
      expect(result.offsetsMs.containsKey(201), isFalse);

      // P2 成为首个有效已选分 P，偏移为零，而不是继承 12:00/24:00。
      final p2 = result.entryOf(202)!;
      expect(p2.effectiveSeconds, 720, reason: '未填写的分 P 仍可用均分');
      expect(p2.offsetSeconds, 0);
    });

    test('an explicitly filled zero does not fall back to the average', () {
      final result = run(
        partCount: 2,
        total: '24:00',
        perPart: {201: '0'},
        selected: {201, 202},
      );

      expect(result.entryOf(201)!.effectiveSeconds, isNull);
      expect(result.entryOf(201)!.origin, EffectiveDurationOrigin.none);
      expect(result.entryOf(201)!.offsetSeconds, isNull);
      expect(result.entryOf(202)!.offsetSeconds, 0);
    });

    test('a blank per-part input still uses the average', () {
      for (final blank in <String>['', '   ']) {
        final result = run(
          partCount: 2,
          total: '24:00',
          perPart: {201: blank},
          selected: {201, 202},
        );
        expect(result.entryOf(201)!.effectiveSeconds, 720, reason: '空白=未填写');
        expect(
          result.entryOf(201)!.origin,
          EffectiveDurationOrigin.totalAverage,
        );
        expect(result.entryOf(202)!.offsetSeconds, 720);
      }
    });

    test('recomputing from new inputs never stacks the previous result', () {
      final first = run(
        perPart: {201: '7:00', 202: '7:00'},
        selected: {201, 202},
      );
      expect(first.entryOf(202)!.offsetSeconds, 420);

      final second = run(
        perPart: {201: '6:00', 202: '7:00'},
        selected: {201, 202},
      );
      expect(second.entryOf(202)!.offsetSeconds, 360);

      // 同一份输入重复计算结果一致，不累加。
      final again = run(
        perPart: {201: '6:00', 202: '7:00'},
        selected: {201, 202},
      );
      expect(again.entryOf(202)!.offsetSeconds, 360);
      expect(
        again.entries.map((entry) => entry.offsetSeconds),
        second.entries.map((entry) => entry.offsetSeconds),
      );
    });

    test('bilibili part duration never becomes an effective duration', () {
      final result = run(selected: {201, 202, 203, 204});

      expect(result.hasUsableInput, isFalse);
      for (final entry in result.entries) {
        expect(entry.effectiveSeconds, isNull);
        expect(entry.offsetSeconds, isNull);
        expect(entry.origin, EffectiveDurationOrigin.none);
      }

      // 换成任意 B 站片长，结果必须完全一致。
      final other = PartAlignment.compute(
        parts: const [
          AlignedPart(cid: 201, page: 1, bilibiliDurationSeconds: 90),
          AlignedPart(cid: 202, page: 2, bilibiliDurationSeconds: 7200),
        ],
        selectedCids: {201, 202},
      );
      expect(
        other.entries.every((entry) => entry.effectiveSeconds == null),
        true,
      );
      expect(other.offsetsMs, isEmpty);
    });

    test('unselected parts never receive an offset', () {
      final result = run(equal: '7:00', selected: {201, 203});

      expect(result.entryOf(201)!.offsetSeconds, 0);
      expect(result.entryOf(202)!.offsetSeconds, isNull);
      expect(result.entryOf(203)!.offsetSeconds, 420);
      expect(result.offsetsMs.keys, [201, 203]);
    });

    test('total inconsistency beyond two seconds is reported', () {
      final consistent = run(
        total: '14:00',
        selected: {201, 202},
        perPart: {201: '7:00', 202: '7:00'},
      );
      expect(consistent.isInconsistentWithTotal, isFalse);

      // 差 2 秒不算“超过两秒”。
      final boundary = run(
        total: '7:02',
        selected: {201},
        perPart: {201: '7:00'},
      );
      expect(boundary.isInconsistentWithTotal, isFalse);

      final boundaryOver = run(
        total: '7:03',
        selected: {201},
        perPart: {201: '7:00'},
      );
      expect(boundaryOver.isInconsistentWithTotal, isTrue);

      final inconsistent = run(
        total: '24:00',
        selected: {201, 202},
        perPart: {201: '7:00', 202: '7:00'},
      );
      expect(inconsistent.isInconsistentWithTotal, isTrue);
      expect(inconsistent.selectedEffectiveTotalSeconds, 840);

      // 没有总时长时不提示不一致。
      final noTotal = run(selected: {201}, perPart: {201: '7:00'});
      expect(noTotal.isInconsistentWithTotal, isFalse);

      // 填了本集时长但一个分 P 都没勾选：合计为 0，按规格同样算不一致。
      final nothingSelected = run(total: '24:00', selected: <int>{});
      expect(nothingSelected.isInconsistentWithTotal, isTrue);
      expect(nothingSelected.selectedEffectiveCount, 0);
    });

    test('hasUsableInput reflects any usable value', () {
      expect(run().hasUsableInput, isFalse);
      expect(run(equal: '0').hasUsableInput, isFalse);
      expect(run(total: '0').hasUsableInput, isFalse);
      expect(run(perPart: {201: 'abc'}).hasUsableInput, isFalse);
      expect(run(equal: '7:00').hasUsableInput, isTrue);
      expect(run(total: '24:00').hasUsableInput, isTrue);
      expect(run(perPart: {201: '7:00'}).hasUsableInput, isTrue);
    });

    test('cumulative overflow stops further offsets instead of wrapping', () {
      final result = run(
        equal: '${PartAlignment.maxSeconds}',
        selected: {201, 202, 203},
      );

      expect(result.entryOf(201)!.offsetSeconds, 0);
      // 第二个分 P 的偏移仍等于前一个有效时长，尚可表示。
      expect(result.entryOf(202)!.offsetSeconds, PartAlignment.maxSeconds);
      // 再往后累加会溢出，宁可不出结果，也不能回绕成错误的小数值。
      expect(result.entryOf(203)!.offsetSeconds, isNull);
      expect(result.hasOverflow, isTrue);
      expect(result.offsetsMs.keys, [201, 202]);
    });
  });

  group('5.3 debounce', () {
    testWidgets('five rapid changes only run once', (tester) async {
      final debouncer = AlignmentDebouncer();
      addTearDown(debouncer.dispose);

      for (var i = 0; i < 5; i++) {
        debouncer.schedule(() {});
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(debouncer.runs, 0, reason: '350ms 内不得执行');
      expect(debouncer.isPending, isTrue);

      await tester.pump(const Duration(milliseconds: 350));
      expect(debouncer.runs, 1, reason: '连续输入只算一次');
      expect(debouncer.isPending, isFalse);
    });

    testWidgets('cancel drops the pending run', (tester) async {
      final debouncer = AlignmentDebouncer();
      addTearDown(debouncer.dispose);

      debouncer.schedule(() {});
      await tester.pump(const Duration(milliseconds: 100));
      debouncer.cancel();
      await tester.pump(const Duration(milliseconds: 400));

      expect(debouncer.runs, 0);
      expect(debouncer.isPending, isFalse);
    });
  });

  group('5.4 narrow storage codec', () {
    test('round trips equal length and total per BV', () {
      final encoded = PartAlignmentCodec.encode({
        'BV1xx411c7mD': const PartAlignmentDraft(
          equalLength: '7:00',
          totalLength: '24:00',
        ),
        'BV1GJ411x7h7': const PartAlignmentDraft(totalLength: '1:02:03'),
      });
      final decoded = PartAlignmentCodec.decode(encoded);

      expect(decoded.keys, containsAll(['BV1xx411c7mD', 'BV1GJ411x7h7']));
      expect(decoded['BV1xx411c7mD']!.equalLength, '7:00');
      expect(decoded['BV1xx411c7mD']!.totalLength, '24:00');
      expect(decoded['BV1GJ411x7h7']!.equalLength, isNull);
      expect(decoded['BV1GJ411x7h7']!.totalLength, '1:02:03');
    });

    test('invalid or foreign payloads decode to empty', () {
      expect(PartAlignmentCodec.decode(null), isEmpty);
      expect(PartAlignmentCodec.decode('not json'), isEmpty);
      expect(PartAlignmentCodec.decode('[]'), isEmpty);
      expect(
        PartAlignmentCodec.decode('{"version":2,"entries":{"BV1":{}}}'),
        isEmpty,
      );
      expect(
        PartAlignmentCodec.decode('{"version":1,"entries":"nope"}'),
        isEmpty,
      );
    });

    test('bad entries and invalid values are isolated, not fatal', () {
      final decoded = PartAlignmentCodec.decode(
        '{"version":1,"entries":{'
        '"BV1good":{"equal":"7:00","total":"24:00"},'
        '"BV1bad":{"equal":"1:60"},'
        '"BV1mix":{"equal":"abc","total":"9:00"},'
        '"":{"equal":"7:00"},'
        '"BV1num":{"equal":420}'
        '}}',
      );

      expect(decoded.keys, ['BV1good', 'BV1mix']);
      expect(decoded['BV1mix']!.equalLength, isNull);
      expect(decoded['BV1mix']!.totalLength, '9:00');
    });

    test('an empty draft removes the entry', () async {
      final store = MemoryPartAlignmentStore({
        'BV1xx': const PartAlignmentDraft(equalLength: '7:00'),
      });
      expect(store.read('BV1xx'), isNotNull);

      await store.write('BV1xx', const PartAlignmentDraft());
      expect(store.read('BV1xx'), isNull);
      expect(store.entries, isEmpty);
      expect(store.writeCount, 1);
    });

    test('the stored payload carries no source metadata or body text', () {
      final encoded = PartAlignmentCodec.encode({
        'BV1xx': const PartAlignmentDraft(
          equalLength: '7:00',
          totalLength: '24:00',
        ),
      });

      expect(encoded, isNot(contains('cid')));
      expect(encoded, isNot(contains('content')));
      expect(encoded, isNot(contains('progress')));
      expect(PartAlignmentCodec.maxEntries, 50);
    });
  });
}
