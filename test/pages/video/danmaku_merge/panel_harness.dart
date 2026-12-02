import 'dart:async';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/controller.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/model.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/part_alignment.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/repository.dart';
import 'package:PiliPlus/pages/video/danmaku_merge/view.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 第 4 章 UI 测试的共用夹具。
///
/// 面板本身不依赖 `PlPlayerController`（`Pref/Hive`），因此可以独立构造；
/// 播放侧只通过 [DanmakuPlaybackHost] 或真实的 `PlDanmakuController` 接入。
const targetCid = 100;
const targetBvid = 'BV1target0001';
const sourceBvid = 'BV1GJ411x7h7';
const otherBvid = 'BV1xx411c7mD';

DanmakuElem elem({int id = 1, int progress = 1000, String content = 'dm'}) =>
    DanmakuElem(
      id: Int64(id),
      progress: progress,
      content: content,
      mode: 1,
      midHash: 'u1',
      weight: 5,
    );

Part sourcePart({
  required int cid,
  required int page,
  required int duration,
  String? title,
}) => Part(
  cid: cid,
  page: page,
  part: title ?? 'P$page',
  duration: duration,
);

VideoDetailData sourceVideo({
  String bvid = sourceBvid,
  String title = '来源视频',
  String author = 'UP 名',
  int? cid,
  int? duration,
  List<Part>? pages,
}) => VideoDetailData(
  bvid: bvid,
  aid: 1,
  title: title,
  duration: duration,
  cid: cid,
  owner: Owner(name: author),
  pages: pages,
);

SearchVideoItemModel searchItem({
  required String bvid,
  required String title,
  String author = 'UP',
}) => SearchVideoItemModel.fromJson(<String, dynamic>{
  'id': 1,
  'aid': 1,
  'bvid': bvid,
  'title': title,
  'description': 'desc',
  'pic': 'https://example.invalid/cover.jpg',
  'pubdate': 1,
  'senddate': 1,
  'duration': '07:00',
  'mid': 1,
  'author': author,
  'upic': 'https://example.invalid/avatar.jpg',
  'play': 1,
  'danmaku': 1,
  'favorite': 1,
  'review': 1,
  'like': 1,
});

/// 允许测试决定每个分段请求何时完成，用于断言进度与请求数。
class SegmentServer {
  final List<({int cid, int segment})> calls = <({int cid, int segment})>[];
  final List<Completer<LoadingState<DmSegMobileReply>>> pending =
      <Completer<LoadingState<DmSegMobileReply>>>[];

  List<int> get cids => calls.map((call) => call.cid).toList();

  Future<LoadingState<DmSegMobileReply>> call({
    required int cid,
    required int segmentIndex,
    CancelToken? cancelToken,
  }) {
    calls.add((cid: cid, segment: segmentIndex));
    final completer = Completer<LoadingState<DmSegMobileReply>>();
    pending.add(completer);
    return completer.future;
  }

  bool get hasPending => pending.any((item) => !item.isCompleted);

  void complete(int index, List<DanmakuElem> elems) {
    if (pending[index].isCompleted) return;
    pending[index].complete(Success(DmSegMobileReply(elems: elems)));
  }

  void completeAll(List<DanmakuElem> elems) {
    for (var i = 0; i < pending.length; i++) {
      complete(i, elems);
    }
  }

  void fail(int index, String message) {
    if (pending[index].isCompleted) return;
    pending[index].complete(Error(message));
  }
}

/// 权威详情：只有被解析/被选择的 BV 才会返回，用于证明“仅展开不下载正文”。
class DetailServer {
  DetailServer([Map<String, VideoDetailData>? videos])
    : videos = videos ?? <String, VideoDetailData>{};

  final Map<String, VideoDetailData> videos;
  final List<String> calls = <String>[];

  Future<LoadingState<VideoDetailData>> call(String bvid) async {
    calls.add(bvid);
    final data = videos[bvid];
    if (data == null) return const Error('视频不存在或已失效');
    return Success(data);
  }
}

class SearchServer {
  SearchServer([List<SearchVideoItemModel>? items])
    : items = items ?? const <SearchVideoItemModel>[];

  final List<SearchVideoItemModel> items;
  final List<String> keywords = <String>[];

  Future<LoadingState<SearchVideoData>> call(String keyword, int page) async {
    keywords.add(keyword);
    return Success(SearchVideoData(list: items));
  }
}

/// 记录宿主收到哪些来源操作，断言“只影响目标来源”。
class FakeHost implements DanmakuPlaybackHost {
  FakeHost(this.danmakuCid);

  @override
  final int danmakuCid;

  final List<String> attached = <String>[];
  final List<String> detached = <String>[];
  final List<String> rebuilt = <String>[];
  final List<String> calls = <String>[];
  int detachAllCount = 0;
  int? durationMs;

  @override
  void updateTargetDuration(int? durationMs) {
    this.durationMs = durationMs;
    calls.add('updateDuration');
  }

  @override
  Future<bool> attachExternalSource({
    required DanmakuSource source,
    required SourceLoadSnapshot snapshot,
  }) async {
    attached.add(source.sourceId);
    calls.add('attach:${source.sourceId}');
    return true;
  }

  @override
  Future<bool> rebuildExternalSource(String sourceId) async {
    rebuilt.add(sourceId);
    calls.add('rebuild:$sourceId');
    return true;
  }

  @override
  void detachExternalSource(String sourceId) {
    detached.add(sourceId);
    calls.add('detach:$sourceId');
  }

  @override
  void detachAllExternalSources() {
    detachAllCount++;
    calls.add('detachAll');
  }
}

DanmakuMergeController buildController({
  required SegmentServer segments,
  DetailServer? details,
  SearchServer? search,
  int cid = targetCid,
  String bvid = targetBvid,
}) => DanmakuMergeController(
  initialTarget: DanmakuTarget(cid: cid, bvid: bvid, durationMs: 600000),
  repository: DanmakuMergeRepository(
    videoIntroLoader: details?.call,
    videoSearchLoader: search?.call,
    segmentLoader: segments.call,
  ),
);

/// 固定画布尺寸后构造面板；`Reset` 在用例结束时归还。
Future<void> pumpPanel(
  WidgetTester tester, {
  required DanmakuMergeController controller,
  Size size = const Size(420, 860),
  DanmakuSourcesChanged? onSourcesChanged,
  String? initialKeyword,
  List<NavigatorObserver>? observers,
  PartAlignmentStore? alignmentStore,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    MaterialApp(
      navigatorObservers: observers ?? <NavigatorObserver>[],
      home: Scaffold(
        body: DanmakuMergePanel(
          controller: controller,
          onSourcesChanged: onSourcesChanged,
          initialKeyword: initialKeyword,
          alignmentStore: alignmentStore,
        ),
      ),
    ),
  );
  await tester.pump();
}

class RouteCounter extends NavigatorObserver {
  int pushes = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
    super.didPush(route, previousRoute);
  }
}
