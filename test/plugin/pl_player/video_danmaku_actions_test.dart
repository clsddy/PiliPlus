import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/plugin/pl_player/view/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

Future<void> _pump(
  WidgetTester tester, {
  required VideoDanmaku extra,
  bool selfSend = false,
  int? seekOffset,
  VoidCallback? onLike,
  VoidCallback? onReport,
  VoidCallback? onRecall,
  VoidCallback? onCopy,
  VoidCallback? onSeek,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: VideoDanmakuActions(
            extra: extra,
            selfSend: selfSend,
            seekOffset: seekOffset,
            onLike: () async => onLike?.call(),
            onCopy: () async => onCopy?.call(),
            onRecall: () async => onRecall?.call(),
            onReport: () async => onReport?.call(),
            onSeek: () async => onSeek?.call(),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('external source items hide like/report/recall', () {
    testWidgets('an external item only offers copy', (tester) async {
      await _pump(tester, extra: _external(like: 9), selfSend: true);

      expect(find.byIcon(CustomIcons.player_dm_tip_copy), findsOneWidget);
      // 第一版外部条目不提供点赞/举报/撤回（6.4 再接回来源 CID）。
      expect(find.byIcon(CustomIcons.player_dm_tip_like), findsNothing);
      expect(find.byIcon(CustomIcons.player_dm_tip_like_solid), findsNothing);
      expect(find.byIcon(CustomIcons.player_dm_tip_recall), findsNothing);
      expect(find.byIcon(CustomIcons.player_dm_tip_back), findsNothing);
      // 点赞数也不显示。
      expect(find.text('9'), findsNothing);
    });

    testWidgets('an external item keeps the time-jump action', (tester) async {
      await _pump(tester, extra: _external(), seekOffset: 42);

      expect(find.byIcon(CustomIcons.player_dm_tip_copy), findsOneWidget);
      expect(find.byIcon(Icons.gps_fixed_outlined), findsOneWidget);
      expect(find.byIcon(CustomIcons.player_dm_tip_back), findsNothing);
      expect(find.byIcon(CustomIcons.player_dm_tip_like), findsNothing);
    });

    testWidgets('tapping copy never triggers the hidden write actions', (
      tester,
    ) async {
      var copied = 0;
      var liked = 0;
      var reported = 0;
      var recalled = 0;
      await _pump(
        tester,
        extra: _external(),
        selfSend: true,
        onCopy: () => copied++,
        onLike: () => liked++,
        onReport: () => reported++,
        onRecall: () => recalled++,
      );

      await tester.tap(find.byIcon(CustomIcons.player_dm_tip_copy));
      await tester.pump();

      expect(copied, 1);
      expect(liked, 0);
      expect(reported, 0);
      expect(recalled, 0);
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

    testWidgets('other people native item keeps like + copy + report', (
      tester,
    ) async {
      await _pump(tester, extra: _native());

      expect(find.byIcon(CustomIcons.player_dm_tip_like), findsOneWidget);
      expect(find.byIcon(CustomIcons.player_dm_tip_copy), findsOneWidget);
      expect(find.byIcon(CustomIcons.player_dm_tip_back), findsOneWidget);
      expect(find.byIcon(CustomIcons.player_dm_tip_recall), findsNothing);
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
    test('external items take one slot and native items take three', () {
      expect(
        VideoDanmakuActions.itemCount(isExternal: true, seekOffset: null),
        1,
      );
      expect(
        VideoDanmakuActions.itemCount(isExternal: true, seekOffset: 10),
        2,
      );
      expect(
        VideoDanmakuActions.itemCount(isExternal: false, seekOffset: null),
        3,
      );
      expect(
        VideoDanmakuActions.itemCount(isExternal: false, seekOffset: 10),
        4,
      );
    });
  });
}
