import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/video/widgets/danmaku_interaction.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _targetCid = 100;

VideoDanmaku _external({int id = 7, String? title = 'source video'}) =>
    VideoDanmaku(
      id: id,
      mid: 'u-src',
      sourceId: 'BV1external:200',
      sourceCid: 200,
      sourceTitle: title,
    );

VideoDanmaku _native({int id = 8}) => VideoDanmaku(id: id, mid: 'u');

void main() {
  group('DanmakuInteractionTarget', () {
    test('an external item resolves to the source cid and cannot recall', () {
      final target = DanmakuInteractionTarget.of(
        _external(),
        targetCid: _targetCid,
      );

      expect(target.cid, 200);
      expect(target.id, 7);
      expect(target.isExternal, isTrue);
      expect(target.canRecall, isFalse);
      expect(target.sourceTitle, 'source video');
    });

    test('a native item falls back to the target cid and can recall', () {
      final target = DanmakuInteractionTarget.of(
        _native(),
        targetCid: _targetCid,
      );

      expect(target.cid, _targetCid);
      expect(target.id, 8);
      expect(target.isExternal, isFalse);
      expect(target.canRecall, isTrue);
      expect(target.sourceTitle, isNull);
    });
  });

  group('DanmakuListActions (screen danmaku list)', () {
    Future<_ListRecorder> pump(
      WidgetTester tester, {
      required VideoDanmaku extra,
      required bool selfSend,
    }) async {
      final recorder = _ListRecorder();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DanmakuListActions(
              extra: extra,
              selfSend: selfSend,
              targetCid: _targetCid,
              onLike: (target) async => recorder.liked.add(target),
              onRecall: (target) async => recorder.recalled.add(target),
              onReport: (target) async => recorder.reported.add(target),
            ),
          ),
        ),
      );
      return recorder;
    }

    testWidgets('an external item likes/reports with the source cid', (
      tester,
    ) async {
      final recorder = await pump(tester, extra: _external(), selfSend: false);

      expect(find.byIcon(CustomIcons.player_dm_tip_recall), findsNothing);
      await tester.tap(find.byIcon(CustomIcons.player_dm_tip_like));
      await tester.pump();
      await tester.tap(find.byIcon(CustomIcons.player_dm_tip_back));
      await tester.pump();

      expect(recorder.liked.single.cid, 200);
      expect(recorder.liked.single.id, 7);
      expect(recorder.reported.single.cid, 200);
      expect(recorder.reported.single.id, 7);
      // 全部走注入的 mock，没有真实点赞/举报/撤回请求。
      expect(recorder.recalled, isEmpty);
    });

    testWidgets('an own external item has no recall and no report', (
      tester,
    ) async {
      final recorder = await pump(tester, extra: _external(), selfSend: true);

      expect(find.byIcon(CustomIcons.player_dm_tip_like), findsOneWidget);
      expect(find.byIcon(CustomIcons.player_dm_tip_recall), findsNothing);
      expect(find.byIcon(CustomIcons.player_dm_tip_back), findsNothing);
      expect(recorder.recalled, isEmpty);
    });

    testWidgets('native items keep recall/report on the target cid', (
      tester,
    ) async {
      final own = await pump(tester, extra: _native(), selfSend: true);
      await tester.tap(find.byIcon(CustomIcons.player_dm_tip_recall));
      await tester.pump();
      expect(own.recalled.single.cid, _targetCid);
      expect(own.recalled.single.id, 8);

      final other = await pump(tester, extra: _native(), selfSend: false);
      await tester.tap(find.byIcon(CustomIcons.player_dm_tip_back));
      await tester.pump();
      expect(other.reported.single.cid, _targetCid);
      expect(other.recalled, isEmpty);
    });
  });
}

class _ListRecorder {
  final List<DanmakuInteractionTarget> liked = [];
  final List<DanmakuInteractionTarget> recalled = [];
  final List<DanmakuInteractionTarget> reported = [];
}
