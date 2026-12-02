import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/video/widgets/danmaku_interaction.dart';
import 'package:PiliPlus/plugin/pl_player/view/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 目标视频的 CID：原生条目的回退值。
const _targetCid = 100;

VideoDanmaku _external({int like = 0, int id = 7}) => VideoDanmaku(
  id: id,
  mid: 'u-src',
  like: like,
  sourceId: 'BV1external:200',
  sourceCid: 200,
  sourceTitle: 'source video',
);

VideoDanmaku _native({int like = 0, int id = 8}) =>
    VideoDanmaku(id: id, mid: 'u', like: like);

/// 记录每次操作实际使用的交互目标，证明写入用的是来源 CID 而不是目标 CID。
class _Recorder {
  final List<DanmakuInteractionTarget> liked = [];
  final List<DanmakuInteractionTarget> reported = [];
  final List<DanmakuInteractionTarget> recalled = [];
  int copied = 0;
  int sought = 0;
}

Future<void> _pump(
  WidgetTester tester, {
  required VideoDanmaku extra,
  bool selfSend = false,
  int? seekOffset,
  _Recorder? recorder,
}) async {
  final r = recorder ?? _Recorder();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: VideoDanmakuActions(
            extra: extra,
            selfSend: selfSend,
            targetCid: _targetCid,
            seekOffset: seekOffset,
            onLike: (target) async => r.liked.add(target),
            onCopy: () async => r.copied++,
            onRecall: (target) async => r.recalled.add(target),
            onReport: (target) async => r.reported.add(target),
            onSeek: () async => r.sought++,
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('external items act on the source cid', () {
    testWidgets('an external item offers like, copy and report', (
      tester,
    ) async {
      await _pump(tester, extra: _external(like: 9), selfSend: true);

      expect(find.byIcon(CustomIcons.player_dm_tip_like), findsOneWidget);
      expect(find.byIcon(CustomIcons.player_dm_tip_copy), findsOneWidget);
      // 外部条目第一版没有撤回（规格：外部弹幕操作使用来源身份）。
      expect(find.byIcon(CustomIcons.player_dm_tip_recall), findsNothing);
      expect(find.text('9'), findsOneWidget);
    });

    testWidgets('like and report use the source cid and the original id', (
      tester,
    ) async {
      final recorder = _Recorder();
      await _pump(tester, extra: _external(), recorder: recorder);

      await tester.tap(find.byIcon(CustomIcons.player_dm_tip_like));
      await tester.pump();
      await tester.tap(find.byIcon(CustomIcons.player_dm_tip_back));
      await tester.pump();

      expect(recorder.liked.single.cid, 200, reason: '必须用来源 CID');
      expect(recorder.liked.single.id, 7);
      expect(recorder.liked.single.isExternal, isTrue);
      expect(recorder.reported.single.cid, 200);
      expect(recorder.reported.single.id, 7);
      expect(recorder.recalled, isEmpty);
    });

    testWidgets('an own external item still hides recall', (tester) async {
      final recorder = _Recorder();
      await _pump(
        tester,
        extra: _external(),
        selfSend: true,
        recorder: recorder,
      );

      expect(find.byIcon(CustomIcons.player_dm_tip_recall), findsNothing);
      expect(find.byIcon(CustomIcons.player_dm_tip_back), findsNothing);
      await tester.tap(find.byIcon(CustomIcons.player_dm_tip_copy));
      await tester.pump();
      expect(recorder.copied, 1);
      expect(recorder.recalled, isEmpty);
      expect(recorder.reported, isEmpty);
    });

    testWidgets('an external item keeps the time-jump action', (tester) async {
      await _pump(tester, extra: _external(), seekOffset: 42);

      expect(find.byIcon(CustomIcons.player_dm_tip_copy), findsOneWidget);
      expect(find.byIcon(Icons.gps_fixed_outlined), findsOneWidget);
    });
  });

  group('native items keep their previous actions', () {
    testWidgets('own native item keeps like + copy + recall', (tester) async {
      await _pump(tester, extra: _native(like: 3), selfSend: true);

      expect(find.byIcon(CustomIcons.player_dm_tip_like), findsOneWidget);
      expect(find.byIcon(CustomIcons.player_dm_tip_copy), findsOneWidget);
      expect(find.byIcon(CustomIcons.player_dm_tip_recall), findsOneWidget);
      expect(find.byIcon(CustomIcons.player_dm_tip_back), findsNothing);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('own native recall falls back to the target cid', (
      tester,
    ) async {
      final recorder = _Recorder();
      await _pump(
        tester,
        extra: _native(),
        selfSend: true,
        recorder: recorder,
      );

      await tester.tap(find.byIcon(CustomIcons.player_dm_tip_recall));
      await tester.pump();

      expect(recorder.recalled.single.cid, _targetCid);
      expect(recorder.recalled.single.id, 8);
      expect(recorder.recalled.single.canRecall, isTrue);
    });

    testWidgets('other people native item keeps like + copy + report', (
      tester,
    ) async {
      final recorder = _Recorder();
      await _pump(tester, extra: _native(), recorder: recorder);

      expect(find.byIcon(CustomIcons.player_dm_tip_like), findsOneWidget);
      expect(find.byIcon(CustomIcons.player_dm_tip_copy), findsOneWidget);
      expect(find.byIcon(CustomIcons.player_dm_tip_back), findsOneWidget);
      expect(find.byIcon(CustomIcons.player_dm_tip_recall), findsNothing);

      await tester.tap(find.byIcon(CustomIcons.player_dm_tip_like));
      await tester.pump();
      await tester.tap(find.byIcon(CustomIcons.player_dm_tip_back));
      await tester.pump();

      expect(recorder.liked.single.cid, _targetCid);
      expect(recorder.reported.single.cid, _targetCid);
      expect(recorder.recalled, isEmpty);
    });

    testWidgets('liked native item uses the solid icon', (tester) async {
      final extra = _native(like: 1)..isLike = true;
      await _pump(tester, extra: extra);

      expect(
        find.byIcon(CustomIcons.player_dm_tip_like_solid),
        findsOneWidget,
      );
    });
  });

  group('action count used for overlay width', () {
    test('counts match the rendered slots', () {
      // 外部：点赞 + 复制 + 举报。
      expect(
        VideoDanmakuActions.itemCount(
          isExternal: true,
          selfSend: false,
          seekOffset: null,
        ),
        3,
      );
      // 外部且自己发送：只有点赞 + 复制（撤回隐藏，举报也不显示）。
      expect(
        VideoDanmakuActions.itemCount(
          isExternal: true,
          selfSend: true,
          seekOffset: null,
        ),
        2,
      );
      // 原生：点赞 + 复制 + 撤回/举报。
      expect(
        VideoDanmakuActions.itemCount(
          isExternal: false,
          selfSend: true,
          seekOffset: null,
        ),
        3,
      );
      expect(
        VideoDanmakuActions.itemCount(
          isExternal: false,
          selfSend: false,
          seekOffset: 10,
        ),
        4,
      );
    });
  });
}
