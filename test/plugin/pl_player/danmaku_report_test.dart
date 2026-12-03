import 'package:PiliPlus/http/danmaku.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/video/widgets/danmaku_interaction.dart';
import 'package:PiliPlus/pages/video/widgets/header_control.dart';
import 'package:flutter_test/flutter_test.dart';

/// 目标视频的 CID：原生条目的回退值。
const _targetCid = 100;

/// 一条真实发出的举报请求参数（对应 `DanmakuHttp.danmakuReport` 的 `cid` / `dmid`）。
typedef _Sent = ({
  int cid,
  int dmid,
  int reason,
  String? content,
});

VideoDanmaku _external({int id = 7}) => VideoDanmaku(
  id: id,
  mid: 'u-src',
  sourceId: 'BV1external:200',
  sourceCid: 200,
  sourceTitle: 'source video',
);

VideoDanmaku _native({int id = 8}) => VideoDanmaku(id: id, mid: 'u');

void main() {
  late List<_Sent> sent;

  setUp(() {
    sent = [];
    // 注入同签名记录器：断言的是“真正传给 DanmakuHttp 的参数”，且绝不发网络请求。
    HeaderControl.danmakuReportSender =
        ({
          required int cid,
          required int dmid,
          required int reason,
          String? content,
        }) async {
          sent.add((cid: cid, dmid: dmid, reason: reason, content: content));
          return const Success(null);
        };
  });

  tearDown(() {
    // 还原默认真实实现（本文件的用例都在注入之后运行）。
    HeaderControl.danmakuReportSender =
        ({
          required int cid,
          required int dmid,
          required int reason,
          String? content,
        }) => DanmakuHttp.danmakuReport(
          cid: cid,
          id: dmid,
          reason: reason,
          content: content,
        );
  });

  group('report path uses the resolved target', () {
    test(
      'an external item reports on the source cid and the original id',
      () async {
        final extra = _external();
        final target = DanmakuInteractionTarget.of(
          extra,
          targetCid: _targetCid,
        );

        await HeaderControl.submitDanmakuReport(
          target: target,
          reason: 3,
          content: '垃圾广告',
        );

        expect(sent, hasLength(1));
        expect(sent.single.cid, 200, reason: '必须用来源 CID，而不是目标 CID');
        expect(sent.single.dmid, 7, reason: '使用服务器原始弹幕 ID');
        expect(sent.single.reason, 3);
        expect(sent.single.content, '垃圾广告');
      },
    );

    test('a native item still falls back to the target cid', () async {
      final extra = _native();
      final target = DanmakuInteractionTarget.of(extra, targetCid: _targetCid);

      await HeaderControl.submitDanmakuReport(
        target: target,
        reason: 1,
      );

      expect(sent, hasLength(1));
      expect(sent.single.cid, _targetCid);
      expect(sent.single.dmid, 8);
      expect(sent.single.content, isNull);
    });
  });
}
