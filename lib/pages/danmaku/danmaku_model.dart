sealed class DanmakuExtra {
  Object get mid;
  Object get id;

  const DanmakuExtra();
}

class VideoDanmaku extends DanmakuExtra {
  @override
  final int id;
  @override
  final String mid;

  int like;

  bool isLike;

  /// 外部来源可读标识（`bvid:cid`）。原生弹幕为 null。
  ///
  /// 只用于交互与管理，不参与正文过滤或同文判断。
  final String? sourceId;

  /// 外部来源的 CID；原生弹幕为 null。点赞/举报使用该 CID。
  final int? sourceCid;

  /// 外部来源标题，仅用于展示。
  final String? sourceTitle;

  VideoDanmaku({
    required this.id,
    required this.mid,
    this.like = 0,
    this.isLike = false,
    this.sourceId,
    this.sourceCid,
    this.sourceTitle,
  });

  /// 是否来自外部合并来源。原生弹幕恒为 false。
  bool get isExternal => sourceId != null;
}

class LiveDanmaku extends DanmakuExtra {
  @override
  final Object id;
  @override
  final int mid;

  final int dmType;

  final Object ts;
  final Object ct;

  const LiveDanmaku({
    required this.id,
    required this.mid,
    required this.dmType,
    required this.ts,
    required this.ct,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'mid': mid,
    'dm_type': dmType,
    'ts': ts,
    'ct': ct,
  };
}
