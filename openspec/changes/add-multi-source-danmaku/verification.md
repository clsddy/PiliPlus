# Verification — add-multi-source-danmaku

> 本文件记录任务 0.1～0.4（实施前技术验证与验收基线）的实际证据。
> 规则：只有同时具备代码差异与测试/验证记录的任务才可勾选；失败与未验证项保留，不删除历史。
> **第三轮复核（2026-12-02）见 §12。§0～§11 保留第二轮内容；第三轮更正在相关段落以“2026-12-02”标注，完整证据见 §12。**
> **第四轮定向移除补探针（2026-12-02）见 §14；探针全部通过。**
> **任务 1.1～2.5 实现与测试（2026-12-02）见 §16；生产代码已开始。**
> **任务 3.1～3.6 播放侧实现与测试（2026-12-02）见 §19。**
> **任务 6.1～6.4 会话存储、自动恢复与来源交互实现与测试（2026-12-02）见 §30；全量 +213 -2（2 例为既有失败）。**

- 仓库：`D:\work\PiliPlus`，分支 `main`，HEAD `217fb54f51f6764176319bbdedab2a7522d75401`（Release 2.2.1，2026-11-14）
- 本轮范围：仅 0.1～0.4。**生产代码零改动**，未新增依赖，未修改生成的 protobuf。
- 第二轮记录时间：2026-12-01 22:20～23:05（GMT+8），为第二轮 0.1～0.4 复核（第一轮结论见 §0）。
- 第三轮复核时间：2026-12-02 09:09（GMT+8），见 §12；本轮生产代码仍为零改动，临时探针已移出仓库。

---

## 0. 修订记录（相对第一轮）

第一轮在本环境无工具链的前提下完成，本轮工具链已由用户安装，因此部分结论必须更正。历史结论保留在此，不删除：

| 第一轮结论 | 本轮复核结果 | 依据 |
|---|---|---|
| B1 阻塞：无 Flutter/Dart 工具链，`flutter test` 无法执行 | **已解除（附条件）**：SDK 位于 `D:\dev\flutter`（未入 PATH），依赖已解析；`flutter test` 可执行 | §1.1、§1.4 |
| 无法获得测试基线 | **已获得**：29 例中 27 通过、2 例既有失败 | §1.5 |
| 取消不会弹 toast（`AccountManager.onError` 只对非 POST 弹 toast） | **更正：会弹 toast**。`Request.post` 自身在 `catch` 后调用 `AccountManager.toast(e)`，与 method 无关 | §4.4 |
| C1：顶部/底部弹幕不支持 `expired` | **已由运行时 widget 测试证实**（不再只是源码推断） | §5.1 |
| 静态分析不可执行 | 已执行：0 error / 38 info（需先打 SDK 补丁，见 §2） | §1.4 |

---

## 1. 环境与基线

### 1.1 工具链

| 项目 | 项目约定 | 实际 | 证据 |
|---|---|---|---|
| Flutter | `pubspec.yaml` `environment.flutter: 3.47.9`；`.fvmrc` 同值；CI 用 `-version-file: pubspec.yaml` | **3.47.9 stable**，framework rev `c197ca5199`（2026-10-29），路径 `D:\dev\flutter`（**不在 PATH**） | `flutter --version` → `Flutter 3.47.9 • channel stable • Dart 3.13.7` |
| Dart | 随 SDK | 3.13.7 | `dart --version` |
| FVM | 仓库有 `.fvmrc` | 未安装；直接使用上述 SDK，版本号与 `.fvmrc` 一致 | `which fvm` → 无 |
| 其他 SDK | — | `D:\dev\f350\flutter` = 3.50.1（Dart 3.14.0），**未被本仓库使用** | `git log -1` in SDK |
| 依赖解析 | `.dart_tool` + pub cache | **已解析**：253 个包，`.dart_tool/version = 3.47.9`，源为 `pub.flutter-io.cn` 镜像 | `.dart_tool/package_config.json` |
| OpenSpec CLI | 文档校验 | `openspec 2.2.0` | `openspec --version` |
| OS | — | Windows 10.0.19044.5737 | `flutter doctor` |

**工作区清洁度**：开工时 `pubspec.lock` 仅有镜像 URL 差异（219 行 `url:` 改动，**版本与 sha256 全部未变**，`grep -c` 非 url 差异 = 0），判定为 `pub get` 使用镜像的副产物；本轮结束时已 `git checkout` 还原。当前 `git status --short` 仅 `?? openspec/`。

### 1.2 本轮为建立基线所做的环境处置（机器级，非仓库改动）

| 步骤 | 内容 | 可复现命令/位置 |
|---|---|---|
| SDK 补丁 | 应用仓库自带 26 个补丁（与 CI 的 android 组合一致）：`modal_barrier, text_selection, mouse_cursor, image_anim, layout_builder, navigation_drawer, popup_menu, fab, null_safety_for_selectable_region, selectable_region, editable_text, text_field, scroll_position, scrollable, scrollable_gesture, draggable_scrollable_sheet, scaffold, text, text_painter, sliver, refresh_indicator, double_tap_gesture, media_query, bottom_sheet_android, scroll_view, navigator` | `git -C D:\dev\flutter apply D:\work\PiliPlus\lib\scripts\<name>.patch`（全部 `OK`） |
| material_ui 补丁 | 8 个成功：`navigation_drawer, popup_menu, fab, text_field, scaffold, refresh_indicator, tabs, bottom_sheet_android`；`modal_barrier` 的 `--check` 失败（未应用） | 目标 `…\Pub\Cache\hosted\pub.flutter-io.cn\material_ui-1.11.0` |
| native assets 开关 | `flutter config --enable-native-assets`（原为 `false`） | 不加此项 flutter 直接 toolExit：`Package(s) cnativeapi objective_c require the dart assets feature` |
| MSVC | `winget install Microsoft.VisualStudio.2022.BuildTools --override "--quiet --wait --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"` → **17.14.45 安装成功**，`cl.exe 14.44.35207` 可用 | `vswhere -requires …VC.Tools.x86.x64` → `C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools` |
| Windows SDK | 机器上已有 `Windows Kits\10\Include\10.0.26100.0`（`windows.h`、`ucrt` 均在） | 无需额外安装；但见 §2.1 |

> 说明：`flutter analyze` 在打补丁前为 **218 issues / 159 errors**（`MediaQuery.shortestSideOf`、`ScrollableGestureRecognizer`、`DraggableScrollableSheetScrollPosition` 等全部来自补丁注入的 API）。未打补丁的 SDK 无法作为基线，**必须打补丁**，这一点与 CI 一致。

### 1.3 主用验收平台（0.4 登记项）

用户确认：**Android 主 + Windows 辅**（Android 为必测平台；Windows 桌面作补充验证）。未运行平台一律标“未验证”。

### 1.4 静态基线与文档校验

```
$ flutter analyze --no-pub
38 issues found.   (error 数 = 0)
# 全部为 info：deprecated_member_use（约 37 条，如 isFocusable / findChildIndexCallback / alpha）
#              + package_names（PiliPlus 非小写下划线）
```

```
$ dart format --output=none --set-exit-if-changed lib test
Formatted 1394 files (1 changed) in 6.79 seconds.
```
→ **既有格式漂移 1 处**：`lib/pages/video/introduction/pgc/controller.dart`（非本变更引入，本轮未修改）。后续 7.1 的格式门禁需与此基线比较。

```
$ openspec validate add-multi-source-danmaku --type change --strict --no-interactive
Change 'add-multi-source-danmaku' is valid     (exit 0)
```

### 1.5 既有测试基线（**已实际运行**）

```
$ flutter test --no-pub test/pages test/utils -r expanded
00:01 +27 -2: Some tests failed.
```

| 文件 | 用例数 | 通过 | 失败 |
|---|---|---|---|
| `test/pages/login/geetest/captcha_config_test.dart` | 7 | 7 | 0 |
| `test/utils/accounts/deleted_account_test.dart` | 2 | 0 | **2** |
| `test/utils/audio_quality_select_test.dart` | 4 | 4 | 0 |
| `test/utils/cdn_url_test.dart` | 9 | 9 | 0 |
| `test/utils/dlna_utils_test.dart` | 4 | 4 | 0 |
| `test/utils/video_quality_select_test.dart` | 3 | 3 | 0 |
| 合计 | **29** | **27** | **2** |

**既有失败（后续必须与基线比较，不得计入本功能）**：

```
test/utils/accounts/deleted_account_test.dart:
  late account changes cannot recreate a deleted account [E]
  delete tombstone is active before asynchronous deletion completes [E]
LateInitializationError: Field 'setting' has not been initialized.
  package:PiliPlus/utils/storage.dart            GStorage.setting
  package:PiliPlus/utils/storage_pref.dart 52:40 Pref._setting
  package:PiliPlus/utils/accounts/account.dart   AnonymousAccount._buvid
```
判定：测试未初始化 `GStorage`/Hive 即触发 `Pref.buvid` 写入，属**既有测试环境缺陷**，与本变更无关。

与本变更相关的既有测试：**无**。`test/` 下没有任何 danmaku / grpc / 播放器测试，本功能测试全部为新增。

### 1.6 运行测试的必要前置（重要，后续所有任务都要用）

本机 **`reg.exe` 与 `wmic.exe` 被宿主安全策略列入程序黑名单**（`flutter doctor` 报 `Flutter failed to run "reg query …"`）。这带来两个后果：

1. `flutter doctor`、`flutter devices` 部分检查崩溃，**无法枚举设备**（见 §7 U1）；
2. `flutter test` / `dart run` 会先执行 dependent packages 的 build hook（`cnativeapi` 需要 MSVC + Windows SDK，而 SDK 定位依赖 `reg query` / vcvars 的 registry 查询）→ 必然失败。

本轮采用的**临时**规避方式（每次运行后立即还原，已核验还原：`hook` 目录存在、253 个包）：

```
# 1) flutter test：临时把 hook 目录移开，使 native assets 步骤无包可构建
mv ~/AppData/Local/Pub/Cache/hosted/pub.flutter-io.cn/cnativeapi-0.5.10/hook \
   ~/AppData/Local/Pub/Cache/hosted/pub.flutter-io.cn/cnativeapi-0.5.10/hook.disabled_for_probe
flutter test --no-pub test/pages test/utils -r expanded
mv …/hook.disabled_for_probe …/hook

# 2) 单个 Dart 脚本：用去掉两个 hook 包的 package_config 运行
dart --packages=D:/tmp/pkg_trim.json script.dart
```

性质说明：`cnativeapi` / `objective_c` 与弹幕、dio、http2 **无任何关系**，临时移除只影响 native assets 构建，不改变被测代码与依赖版本；但这**不是**可长期依赖的做法，必须由用户放开 `reg.exe`（安全中心 → 命令安全 → 程序黑名单）后改回标准 `flutter test`。

---

## 2. 任务证据

> 下表为第二轮证据；第三轮复核见 §12，0.3/0.4 的最终勾选结论以 §12.7 为准。

| 任务 | 实现位置 | 测试/验证 | 结果 | 证据或备注 |
|---|---|---|---|---|
| 0.1 记录工具链/平台/依赖/基线 | 本文件 §1 | 实跑 `flutter analyze`、`flutter test`、`dart format`、`openspec validate` | **完成（附 1 个环境前置条件）** | §1.4、§1.5；生产代码零改动 |
| 0.2 gRPC 分段/空弹幕/失效/限流 + CancelToken | 无代码改动 | ①直连 gRPC 只读探针（`D:\tmp\grpcprobe`）②取消/重试运行时探针（真实 `RetryInterceptor`） | **通过** | §3 |
| 0.3 expired/显示开关/全屏 PiP/过滤刷新/迟到响应 | 无代码改动 | 运行时 widget 探针 + 锁定 commit 源码走查 + 项目源码走查 | **通过（结论含 1 处设计冲突 C1、1 处任务前提不成立 C2、1 处新风险 C6）** | §4、§5 |
| 0.4 场景验收矩阵 + 设计 §14 默认值 | 本文件 §6/§7 | 规格逐条编号映射 | **完成，待评审确认** | 22 需求 / 50 场景 + 11 条默认值 |

---

## 3. 技术验证（0.2）

### 3.1 调用方式（来源：本仓库源码）

- 端点 `HttpString.appBaseUrl + GrpcUrl.dmSegMobile`（`lib/grpc/url.dart:18`、`lib/http/constants.dart:5`）
- 帧格式 `1B 压缩标志 + 4B 大端长度 + payload`（`grpc_req.dart:22-31`）
- `segmentIndex` **1 基**：`PlDanmakuController.queryDanmaku` 传 0 基，`DmGrpc.dmSegMobile` 写 `segmentIndex + 1`（`pages/danmaku/controller.dart:46-49`、`grpc/dm.dart:17`）
- 匿名可用（无 access_key、无 buvid），来源加载不依赖登录态
- `DmGrpc.dmSegMobile` 已固定 `isolate: true`（`grpc/dm.dart:21`），大响应走 `compute()`（阈值 `_isolateSize = 256KB`，`grpc_req.dart:14,73`）

复跑命令：`python D:\tmp\grpcprobe\run_verify.py`

### 3.2 分段完整性（2026-12-01 22:36 实测）

| 场景 | CID / 时长 | 分段 | 结果 |
|---|---|---|---|
| UGC 短视频 | `137649199` / 213s | seg1 | `grpc-status 0`，**10 712 条**，1 213 339 B，907 ms |
| 同上越界 | 同上 | seg2 | `grpc-status 2`，`-304`，0 B |
| UGC 长视频 | `43931927568` / 4239s | seg1/5/11/12/13 | seg1=5 条、seg5=1 条、**seg11=0 条**、seg12=3 条均 `status 0`；**seg13 → `-304`** |
| PGC 分集 | `326840841` / 1436s | seg1/4/5 | seg1=**16 875 条 / 1 719 678 B**、seg4=**17 266 条 / 1 809 914 B**；**seg5 → `-304`** |
| 不存在的 CID | `999999999999` | seg1 | `grpc-status 0`，**0 条**，5 B |
| 非法 CID | `0` | seg1 | `grpc-status 2`，`-400` |

结论（与第一轮一致，本轮复测确认）：

1. 分段数 = `ceil(duration / 360)`，最少 1 段；213s→1、4239s→12、1436s→4，全部与实测一致。
2. **越界不是空成功，而是 `-304`**：绝不能“探测到空分段为止”，也**不得多请求一段**（详情时长比实际分段略大时会整来源失败，见 C7）。
3. **失效 CID 与“零弹幕”在 gRPC 层不可区分**（都是 `status 0` + 0 条）→ 来源有效性只能由 `VideoHttp.videoIntro` 判定。
4. 单段 1.2～1.8 MB 远超 256 KB 阈值 → isolate 解析是常态。
5. 像素材本身在变：同一 PGC 分集两次采样条数不同（16873/16875），压力基线应以“万级/7 MB”量级而非固定条数表述。

### 3.3 并发与限流

| 方式 | 结果 |
|---|---|
| 10 并发同段 | 10/10 `status 0`，总耗时 208 ms，最大 206 ms |
| 第一轮 30 并发 | 29×`status 0` + 1×HTTP 502（无 `grpc-status`） |
| `-412` 风控 | **两轮均未复现**，具体形态**未验证** |

### 3.4 CancelToken 运行时行为（**本轮新增实测**）

被测对象：仓库真实文件 `lib/http/retry_interceptor.dart` + `dio 5.11.1`（未改动）。两种运行方式结论一致：

```
$ dart --packages=D:/tmp/pkg_trim.json _probe_cancel.dart
PASS  retryable connectionError bounded by count  ->  type=connectionError attempts=3 (1 + count2)
PASS  success stops retrying                      ->  status=200 attempts=2
PASS  cancel is not retried                       ->  type=cancel attempts=1 elapsed=34ms isCancelled=true
PASS  cancel returns before retry backoff         ->  elapsed=34ms (backoff would be 200ms/次)
PASS  cancel indistinguishable at value level     ->  AccountManager.dioError(.cancel) = "请求已被取消，请重新请求"
RESULT: all checks passed
```

同两组断言在 `flutter test` 下也通过（临时文件，已删除）：`retryable network error is retried up to _count then surfaces`、`cancelled request is NOT retried and surfaces as cancel`。

代码链路（锁定版本）：

| 环节 | 事实 | 位置 |
|---|---|---|
| `GrpcReq.request` 无取消入口 | 签名只有 `isolate`，`Request().post` 未传 `cancelToken` | `grpc_req.dart:54-64` |
| 底层支持 | `Request.post/get/request/downloadFile` 均接受 `CancelToken?` 并透传 dio | `http/init.dart:256-366` |
| 重试拦截器 | 仅对 `connectionError/connectionTimeout/sendTimeout/unknown` 重试，`_rt` 计数封顶 `_count`；`cancel` 走 `default` → `handler.next(err)`，不重试；`err.response != null`（502）也不重试 | `http/retry_interceptor.dart:18-79` |
| 取消被“错误化” | `Request.post` 捕获 `DioException` → 返回 `Response(data:{'message': …})`；`dioError(.cancel)` = `'请求已被取消，请重新请求'` → `GrpcReq` 见 `Map` 即返回 `Error(...)` | `http/init.dart:290-310`、`account_mgr.dart:247-259` |
| **取消会弹 toast（更正）** | `Request.post` 的 `catch` 内直接调用 `AccountManager.toast(e)`；`toast` 仅在 URL 命中 `skipShow`（heartbeat、`seg.so`、`himg` 等）时静默，`app.bilibili.com/...DmSegMobile` **不在**其中 | `http/init.dart:301`、`account_mgr.dart:163-181` |

**实现必须遵守的约束（否则违反规格）**：

1. 取消在返回值上与真实失败**同形**：调用方必须先查 `cancelToken.isCancelled`，再决定“静默丢弃”还是“标记来源失败”，否则关面板/切目标会显示成来源错误。
2. **取消会触发用户可见 toast**（本轮更正第一轮结论）。任务 2.1 必须解决：或让 `GrpcReq` 层对“已取消”不产生 toast（例如在 `GrpcReq.request` 内先判定 `isCancelled` 后直接返回，避免走 `Request.post` 的错误分支），或在来源加载路径上抑制 toast。**不得**用“取消本来就不弹 toast”的错误假设继续实现。
3. 取消不会抛异常，repository 不能靠 `try/catch` 捕获取消。
4. 重试有界（`_count` 次），502/超时是整段失败 → 与设计“任一必需分段失败即丢弃暂存”一致，由用户手动重试。

---

## 4. 技术验证（0.3 静态事实，锁定版本）

### 4.1 弹幕显示开关

- `enableShowDanmaku` 是 `PlPlayerController` 的 `RxBool`（`pl_player/controller.dart:200`），只影响：`PlDanmaku.build` 的 `AnimatedOpacity`（`pages/danmaku/view.dart:177-182`）、`videoPositionListen` 早退（`:95`）、`initState` 是否立即 `queryDanmaku`（`:54-62`）。
- 切换开关**不重建 `_PlDanmakuState`**（`Obx` 只重建 `build`），`_plDanmakuController` 与已加载分段保留 → **已加载数据不会因开关重复下载**。
- 约束：多源控制器**不得**把“恢复/重载”挂到可见性变化上。

### 4.2 全屏 / PiP

- `PlDanmaku` 的 key 是 `ValueKey(videoDetailController.cid.value)`（`pages/video/view.dart:1238`）。
- 全屏：`didUpdateWidget` 只 `updateOption`（`view.dart:69-80`）→ State 与控制器保留。
- 桌面 PiP：只改窗口尺寸/`isDesktopPip` → 结构不变。
- **Android PiP + `pipNoDanmaku`**：`view.dart:1234-1236` 把 `danmuWidget` 置 `null` → `PlDanmaku` **被卸载**（`dispose`）→ 退出 PiP 后 `initState` 重建 → **再次 `queryDanmaku`**。外层 `build` 还会按 `isPipMode`/横竖屏切换不同 `child`（`:1260-1275`），子树类型变化。
- 结论：**真实风险**——PiP 卸载重建会导致外部来源重复恢复/重复下载；设计 §14 只覆盖了“弹幕显示开关”，未覆盖该路径（C6）。

### 4.3 过滤刷新入口

- `RuleFilter` 只在**入库时**生效：`handleDanmaku` 内 `filters.remove(element)`（`pages/danmaku/controller.dart:83`）；`RuleFilter.remove` 是纯谓词（`models/user/danmaku_rule.dart:37-41`）。
- 规则唯一改动点是屏蔽页 `dispose()`：`plPlayerController.filters = RuleFilter.fromRuleTypeEntries(...)`（`pages/danmaku_block/view.dart:44-49`）。
- `_dmSegMap` 只有 4 处引用，全部在 `pages/danmaku/controller.dart`（声明 29 / 清空 34 / 写入 89 / 读取 103），**全仓库没有“规则变化后重建桶”的流程** → 任务 3.6 的前提不成立（C2）。
- 类型屏蔽（顶/底/滚动/特殊）与彩色/权重屏蔽属渲染/发射期语义（`danmaku_options.dart`、`view.dart:117-155`），外部条目一旦进入同一发射循环即自动一致。

### 4.4 销毁后迟到响应

- `queryDanmaku` 先 `_requestedSeg.add` 再 `await`，**无代次/销毁检查**（`controller.dart:42-49`）。
- 迟到路径：`compute(_parse, …)` 返回 → `handleDanmaku` 写入已被 `dispose()` 清空的 `_dmSegMap`（`:33-36`），可能 `_plPlayerController.dmState.add(_cid)`（`:51-54`）。
- 不崩溃、无 UI 更新，但会向已销毁控制器写入可观察状态；当前代码**不提供**规格要求的代次保护 → 任务 3.5 必须自建 generation/revision/disposed 门禁（C5）。

### 4.5 其他约束

- `handleDanmaku` **原地修改** `DanmakuElem`（`isSelf` `:69`、`count` `:76-79`）→ 外部来源必须**先克隆再转换**。
- 同文合并 `uniques` 是**单次调用内**局部 Map（`:63`），即按分段去重，不是跨段全局去重。
- `VideoDanmaku` 为普通类，`DanmakuContentItem.extra` 是 `final T?`（锁定版）→ 增加 `sourceId/sourceCid/sourceTitle` **不需要改依赖**；`text` 是 `final`，正文不会被改写。
- 屏幕弹幕列表遍历 `ctr.staticDanmaku/scrollDanmaku/specialDanmaku`（`header_control.dart:1512-1519`），点赞用 `plPlayerController.cid!`（`:1556`）、撤回同（`:1586-1590`）、举报用 `extra + ctr`（`:1594-1598`）。
- `Part` 含 `cid/page/part/duration`（`models_new/video/video_detail/page.dart:4-40`），`VideoDetailData.pages`/`hasParts` 可支撑逐 P 时长与多 P 展开；`videoIntro` 只需 `bvid` 且带 Wbi 签名（`http/video.dart:375-386`）。

---

## 5. 技术验证（0.3 运行时，本轮新增）

### 5.1 `expired` 的真实语义 —— 运行时证实（对应 C1）

临时 widget 测试（已删除）直接驱动 `canvas_danmaku`（锁定 commit `435063d0`）的 `DanmakuScreen`，`--lazyTick` 需要 11 帧才触发，故每次观察前 pump 14×20 ms：

```
$ flutter test --no-pub test/_probe_tmp/expired_probe_test.dart
+1 scroll: expired=true removes the item
+2 static (top): expired=true does NOT remove the item
+3 static (bottom): expired=true does NOT remove the item
+4 expired=false control: static item survives as expected
+5 clear() wipes all three collections
All tests passed
```

源码对应关系（`danmaku_screen.dart`）：

| 集合 | 移除条件 | 是否响应 `expired` |
|---|---|---|
| 滚动 `_scrollDanmakuItems` | `item.expired \|\| (!suspend && drawTick!=null && tick-drawTick >= durationMs)`（`:451-455`） | **是** |
| 静态 `_staticDanmakuItems` | `!suspend && drawTick!=null && tick-drawTick >= staticDurationMs`（`:457-460`） | **否** |
| 高级 `_specialDanmakuItems` | `item.expired \|\| (drawTick!=null && tick-drawTick >= duration)`（`:462-467`） | **是** |
| `_clear()` | 清空三类（`:298-309`） | —（会误伤原生，不可用于单来源失效） |

补充：`_lazyTick` 每 11 tick 执行（`_tick` `:130-135`），60 fps 下约 180 ms 一次；`_pause()` 直接 `_ticker.stop()`（`:279-286`）→ **暂停期间任何类型都不会被移除**；`DanmakuController` 无单条移除 API（`danmaku_controller.dart:6-30`），只有 `addDanmaku/pause/resume/clear/updateOption` 与三个集合。

**冲突结论**：设计 §5 / 任务 3.4 的“遍历滚动、顶部/底部和特殊弹幕，统一标记 `expired`”**不成立**——顶部/底部不响应，且暂停时全部不生效。按约定不擅自绕过，提交设计评审（C1）。

### 5.2 其余 0.3 项

| 项 | 方式 | 结论 |
|---|---|---|
| 弹幕显示开关 | 源码 | 不重建 State，不重复下载（§4.1） |
| 全屏 | 源码 | 不重建（§4.2） |
| 桌面 PiP | 源码 | 不重建（§4.2） |
| Android PiP + `pipNoDanmaku` | 源码 | **会卸载重建 → 重复恢复风险**（C6） |
| 过滤刷新入口 | 源码 | **不存在原生重建流程**（C2） |
| 销毁后迟到响应 | 源码 | 无代次保护，会写入已销毁状态（C5） |
| PiP/全屏下 State 是否保留 | 真机 | **未验证**（无法枚举设备，见 U1） |

---

## 6. 规格场景验收矩阵（0.4）

方式：`A` 自动化测试，`M` 真机/模拟器人工，`S` 静态/只读验证（只用于服务端或依赖行为，不单独作为功能完成依据）。
状态：`待实现` = 功能未开发；`服务端已确认` = 本轮只读证据已固定服务端前提；`前提已固定` = 依赖行为已用运行时/源码确认。

### 6.1 capability `multi-source-danmaku`（13 需求 / 30 场景）

| ID | 场景 | 方式 | 测试数据 | 通过标准 | 状态 |
|---|---|---|---|---|---|
| MSD-1.1 | 在线视频合并 UGC 来源 | A+M | UGC `BV1GJ411x7h7` / PGC 咒术回战 ep1 | 来源加载并进入合流 | 待实现 |
| MSD-1.2 | 本地文件或直播页面 | A+M | 本地文件、直播间 | 无入口、不创建任务 | 待实现 |
| MSD-1.3 | 来源视频不可用 | A+M | 无效 BV、失效/受限视频、缺 CID | 显示原因，原生不受影响 | 待实现（前提：失效 CID 在 gRPC 返回 0 条，§3.2） |
| MSD-2.1 | 输入完整视频链接 | A+M | `https://www.bilibili.com/video/BV1GJ411x7h7` | 展示标题/UP/分 P | 待实现 |
| MSD-2.2 | 选择关键词搜索结果 | A+M | mock 首批结果 | 仅选中项成为来源，不导航 | 待实现 |
| MSD-3.1 | 重复添加同一分 P | A+M | 同一 CID 两次 | 仅一个实例，数量不翻倍 | 待实现 |
| MSD-3.2 | 同 BV 两个分 P | A+M | 多 P 视频 P1/P2 | 两个独立来源 | 待实现 |
| MSD-4.1 | 加载长视频来源 | A+M | `43931927568`（12 段） | 全段请求，峰值 ≤ 3 | 待实现（服务端已确认 12 段 + 越界 `-304`） |
| MSD-4.2 | 仅展开多分 P 详情 | A+M | 多 P 详情 | 只读元数据，正文请求数 0 | 待实现 |
| MSD-5.1 | 新来源中途失败 | A | mock 第 2 段失败 | 不入播放，可重试/移除 | 待实现 |
| MSD-5.2 | 批量部分失败 | A+M | 1 有效 + 1 失效 | 成功项独立生效 | 待实现 |
| MSD-5.3 | 已有来源刷新失败 | A | 已就绪 + mock 失败 | 保留旧桶与偏移 | 待实现 |
| MSD-6.1 | 连续修改偏移 | A | 0 → +10s → +20s | 结果 = 原始 +20s | 待实现 |
| MSD-6.2 | 负偏移产生负时间 | A | offset ≤ `-progress` | 不进入时间轴，零点无堆积 | 待实现 |
| MSD-7.1 | 原生 + 两来源共同播放 | A+M | 原生 + 两个偏移来源 | 同一画面层按各自时间显示 | 待实现 |
| MSD-7.2 | 不添加任何外部来源 | A+M | 普通播放（**回归门禁**） | 与基线一致（基线见 §1.5） | 待实现（对应 3.1） |
| MSD-7.3 | 不同来源同文弹幕 | A | 两来源同文本不同 ID | 不误判同源重复；同文计数语义不变 | 待实现（前提：`uniques` 为分段内局部，§4.5） |
| MSD-8.1 | 移除一个来源 | A+M | 2 来源移除 1 | 仅目标消失，其它不变 | 待实现（**依赖 C1 结论**） |
| MSD-8.2 | 清空全部来源 | A+M | 2 来源清空 | 外部与配置移除，原生正常 | 待实现 |
| MSD-9.1 | 播放中调整偏移 | M | 播放态改偏移 | 不暂停、不 seek | 待实现 |
| MSD-9.2 | 暂停时移除来源 | M | 暂停态移除 | 保持暂停，位置不变 | 待实现（**依赖 C1**：暂停时 `expired` 不生效，§5.1 已实测） |
| MSD-10.1 | 加载中快速切分 P | A+M | 连续 20 次切 CID | 旧结果不进入新目标 | 待实现（现有代码无保护，§4.4） |
| MSD-10.2 | 销毁后请求完成 | A | dispose 后放行 mock | 结果丢弃、无 UI 更新 | 待实现（§4.4） |
| MSD-11.1 | 重进同一目标分 P | A+M | 退出后重进 | 恢复配置并重新下载，偏移保留 | 待实现 |
| MSD-11.2 | 切到同 BV 另一分 P | A+M | 同 BV 两 CID | 不套用前一 CID 集合 | 待实现 |
| MSD-11.3 | 存储损坏 | A | 非法 JSON/版本不符/缺 CID | 跳过坏条目，播放器正常启动 | 待实现 |
| MSD-12.1 | 点赞外部弹幕 | A（mock 写接口） | 外部条目 | 使用来源 CID + 原始 ID | 待实现（现网用目标 CID：`header_control.dart:1556`） |
| MSD-12.2 | 自己发送的外部弹幕 | A+M | `isSelf` 外部条目 | 无撤回入口，复制可用 | 待实现 |
| MSD-13.1 | 两个大来源共同播放 | A+M | PGC 约 1.7 万条/段 ×1 + UGC 大来源 | 连续 seek 只读当前桶，不重下载 | 待实现（真实量级见 §3.2） |
| MSD-13.2 | 大批量恢复时取消 | A+M | 多来源恢复中切目标 | 未开始任务停止，旧目标不生效 | 待实现（取消语义见 §3.4） |

### 6.2 capability `danmaku-part-alignment`（9 需求 / 20 场景）

| ID | 场景 | 方式 | 测试数据 | 通过标准 | 状态 |
|---|---|---|---|---|---|
| PA-1.1 | 只选第三分 P | A+M | 4 分 P 只勾 P3 | 仅 P3 建任务 | 待实现 |
| PA-1.2 | 未选择分 P | A+M | 空选择点合并 | 提示且请求数 0 | 待实现 |
| PA-2.1 | 单分 P 来源 | A+M | 1 分 P | 不显示顺延面板，可用普通偏移 | 待实现 |
| PA-2.2 | 重新打开多分 P 来源 | A | 曾开启顺延后重开 | 开关仍关闭 | 待实现 |
| PA-3.1 | 解析合法时长 | A | `420` / `7:00` / `1:02:03` / ` 7:00 ` | 420 / 420 / 3723 / 420 | 待实现 |
| PA-3.2 | 无效时长 | A | `abc` / `1:60` / `-1` / `1.5` / `1::2` / `7:` / 溢出 | 无效，不当作 0 | 待实现 |
| PA-4.1 | 只填本集有效时长 | A | 4 分 P，24:00 | 每 P 候选 6:00 | 待实现 |
| PA-4.2 | 等长覆盖其他输入 | A | 等长 7:00 + P 独立 5:00 + 本集 24:00 | 全部采用 7:00 | 待实现 |
| PA-4.3 | 尾部单独填写无等长 | A | 仅末 P 3:00 | 末 P 3:00，其余均分 | 待实现 |
| PA-5.1 | 选 P1/P2/P4 | A | 7:00/7:00/3:00 | 偏移 0 / 420 / 840 | 待实现 |
| PA-5.2 | 取消中间分 P | A | 取消 P2 重算 | P4 变 420 | 待实现 |
| PA-5.3 | 首个已选分 P 无时长 | A | P1 无、P2 7:00 | P2 偏移 0 | 待实现 |
| PA-6.1 | 修改时长后重算 | A | 7:00 → 6:00 | 420 → 360，不出现 780 | 待实现 |
| PA-6.2 | 关闭顺延模式 | A+M | 关闭开关 | 隐藏输入/预览，恢复普通偏移 | 待实现 |
| PA-7.1 | 连续输入总时长 | A（fake_async） | 连续键入 `24:00` | 停止 350 ms 后仅算一次 | 待实现 |
| PA-7.2 | 合计不一致 | A+M | 24:00 vs 合计 21:00 | 显示不一致提示，仍可确认 | 待实现 |
| PA-7.3 | 无任何有效输入 | A+M | 开关开、全空 | 提示填写方式，无伪造顺延 | 待实现 |
| PA-8.1 | 片长与有效时长不同 | A+M | 片长 30:00、有效 24:00 | 二者并存，仅按 24:00 累计 | 待实现 |
| PA-9.1 | 重开同一来源 | A+M | 填本集/等长后重开 | 两项回填，逐 P 值不恢复 | 待实现 |
| PA-9.2 | 保存状态失败 | A | mock 写入抛错 | 当前输入仍可用 | 待实现 |

统计：**需求 22 / 场景 50**，无“仅凭编译通过即算通过”的条目。

---

## 7. 设计第 14 节边界默认值登记（0.4）

| # | 边界 | 默认值/行为 | 验证方式 | 现状 |
|---|---|---|---|---|
| 1 | 目标 CID 与来源 CID 相同 | 拒绝创建并提示，原生不变 | A | 待实现 |
| 2 | 全部段成功但 0 条 | 就绪 0 提交，不按失败、不无限重试 | A + S | ✅ 服务端已确认（seg11 = 0 条、`status 0`） |
| 3 | 目标时长未知 | 只排除负时间；时长后到仅本地重建 | A | 待实现 |
| 4 | 关键词搜索范围 | 首批结果可选即可；分页/排序非必需 | A+M | 待实现 |
| 5 | 弹幕显示开关 | 只控可见性；不重复恢复/下载；CID 变化照常释放 | A+M | 部分：开关不重建 State 已确认（§4.1） |
| 6 | 自动恢复轮次 | 每 generation 最多一轮 | A | 待实现 |
| 7 | 退后台/断网 | 保留已就绪来源，无无界后台重试 | A+M | 待实现（重试上限 §3.4） |
| 8 | 会话写入 | 应用级单队列或全局修订 | A | 待实现 |
| 9 | 有效时长文本 | 去首尾空白；整数秒/`mm:ss`/`hh:mm:ss`；秒与分秒 0…59；负数/小数/多冒号/缺段/越界/溢出无效 | A | 待实现 |
| 10 | 平台声明 | 未实跑平台只能标“未验证” | 流程 | ✅ 本文件按此执行；主用平台已登记为 Android 主 + Windows 辅 |
| 11 | 任务勾选口径 | 需代码差异 + 测试/验证记录 | 流程 | ✅ 0.1/0.3/0.4 按此判定 |

补充登记（可复跑的技术默认值）：

- 分段数 `ceil(durationSeconds / 360)`，最少 1 段；**禁止多请求一段**（越界 `-304`，§3.2）。
- 分段失败判定：任一必需段非 `status 0` 或解析失败 → 整来源失败，保留旧版本。
- 取消判定：必须用 `cancelToken.isCancelled` 显式判定，且需处理 §3.4 的 toast。
- 禁止“请求到空分段为止”。
- 失效来源判定只来自 `videoIntro`，不来自弹幕接口。
- 压力基线：单段真实量级约 **1.7 万条 / 1.8 MB**，单分集约 **6.6 万条 / 7 MB / 4 段**；7.3 应以该量级 + 构造 5000 条两级指标验收。

---

## 8. 阻塞与待评审事项

| 编号 | 级别 | 问题 | 证据 | 建议 |
|---|---|---|---|---|
| **C1** | **阻塞（设计冲突）** | 顶部/底部弹幕**不响应 `expired`**，且暂停时任何类型都不移除 → 设计 §5 / 任务 3.4 不成立 | §5.1（运行时 5 用例 + 源码行号） | 评审三选一：①仅滚动/高级用 `expired`，静态项等自然到期并在规格写明；②扩展依赖支持显式移除（违反“不新增依赖”）；③接受暂停期不消失并写入规格 |
| **C2** | 高（任务前提不成立） | 任务 3.6 假设存在“过滤规则变化 → 重建原生数据”的流程，实际不存在 | §4.3 | 建议只重建**外部**桶（原生零行为变化），并把“原生重建”另立变更 |
| **C6** | 高（新） | `pipNoDanmaku` 下 Android PiP 卸载 `PlDanmaku`，退出后重建 → 外部来源可能重复恢复/下载 | §4.2 | 建议评审补充“恢复与 `PlDanmaku` 生命周期绑定、PiP 重建不重复恢复”的规则 |
| **C4** | 中（已升级） | 取消与真实失败同形，**且会弹 toast**（本轮更正） | §3.4 | 2.1 必须显式判定 `isCancelled` 并抑制 toast，并在 2.5 固定该行为 |
| **C3** | 中 | 失效 CID 与零弹幕不可区分；`-304`/`-400` 不带 `Grpc-Status-Details-Bin`，`Error.code` 恒为 `null` | §3.2 | 来源有效性只由 `videoIntro` 判定；错误分类另立方案 |
| **C5** | 中 | 现有 `PlDanmakuController` 无代次/销毁保护 | §4.4 | 3.5 自建 generation/revision/disposed 门禁 |
| **C7** | 低 | 详情时长略大于实际分段数时，多请求一段会 `-304` 导致整来源失败 | §3.2 | 建议明确“末段 `-304` 视为空”或“以实际返回段数收敛”，确认后写入 2.4 测试 |
| **B2** | **阻塞（环境）** | 宿主安全策略黑名单禁止 `reg.exe`/`wmic.exe` → `flutter test`、`dart run`、`flutter doctor`、`flutter devices` 均受限；本轮的规避手段（临时移走 `cnativeapi/hook`）不可长期使用 | §1.6、§1.1 | 请在 **安全中心 → 命令安全 → 程序黑名单** 放开 `reg.exe`（无需放开 `wmic.exe`），随后用标准 `flutter test` 复跑 §1.5 |

---

> **2026-12-02 复测：B2 已解除。** `reg.exe` 可正常执行，`flutter doctor` / `flutter devices` 不再崩溃，标准 `flutter test --no-pub` 已无需临时移走 `cnativeapi/hook`（详见 §12.2）。原 B2 记录保留作为历史。

> **2026-12-02 复测更正 C3**：`-304`/`-400` 实际携带 `grpc-status-details-bin`，`GrpcReq` 可解析出 `Error.code == -304/-400`；原“不带 details-bin、code 恒 null”的记录不成立。证据见 §16.3；原 C3 行保留作为历史。

## 9. 未验证项（明确保留，不得当作通过）

1. `flutter test --no-pub` 在**未做 hook 规避**时的标准运行 —— **2026-12-02 已解除**（§12.2 实测通过；B2 不再阻塞）。
2. `dart format --set-exit-if-changed` 对全量仅报 1 个既有文件，该文件是否影响后续门禁 —— 未修复，仅登记；第三轮复跑结果相同（§12.2）。
3. 取消是否真正中断 HTTP/2 流、`compute()` 已启动后取消的解析行为 —— 仅到“不重试、立即返回”的层面（§3.4、§12.4）。
4. `expired` 置位后滚动/高级弹幕的真实消失时延（推算 ≈180 ms）—— 测试环境为帧驱动，真机时延未测。
5. 全屏 / Android PiP / 桌面 PiP 下 `PlDanmaku` State 是否保留 —— 静态判断，**真机未验证**（§12.5 复核仍无真机证据）。
6. `-412` 风控形态、`DmSegMobileReply.state == 1`（UP 主关闭弹幕）样本 —— 未取得。
7. PGC 目标侧 `videoIntro` 适用性、关键词搜索在应用内的可用性 —— 属任务 2.2。
8. **任意平台的真机播放验收 —— 全部未开始**；第三轮 `flutter devices` 已可枚举（Windows desktop / Edge），但 **Android 设备未连接**，且 Android SDK 35.0.0 仍低于 Flutter 要求的 36（§12.2）。
9. Android SDK 35.0.0 < Flutter 要求的 36 —— 影响 Android 构建/真机，暂不影响单元测试。
10. `pubspec.lock` 被 `pub get` 改写为镜像 URL 的副作用 —— 已还原，但再次 `pub get` 会重现。

---

## 10. 门禁结论与勾选建议

**第二轮结论（历史）：第一阶段门禁“部分通过”。可继续做 1.1～2.5，但 3.x 之前必须先裁决 C1/C6，且真机验收在放开 `reg.exe` 前无法开始。**（原文保留）

**第三轮结论（2026-12-02）：0.1/0.2 证据可复现，B2 已解除；0.3/0.4 仍受 C1/C2/C6 阻塞，按任务 0.4 不得开始任务 1。详见 §12.7。**

按执行手册 §6 的六个问题逐条回答：

| 门禁问题 | 结论 | 证据 |
|---|---|---|
| 任意来源 CID 能否取得完整分段？ | **能**（短/长 UGC 与 PGC 均实测；分段数=ceil(dur/360)，越界 `-304`） | §3.2 |
| 空弹幕能否识别为成功 0？ | **能**（seg11/失效 CID 均 `status 0` + 0 条，payload 5～202 B） | §3.2 |
| 取消是否有效？是否仍有结果失效保护？ | **有效**：不重试、34 ms 返回、`isCancelled` 可用；**但会弹 toast**，且结果失效保护必须自建（现有代码没有） | §3.4、§4.4 |
| 外部 item 能否单独从当前屏幕移除？ | **部分能**：滚动/高级可（运行时证实）；**顶部/底部不能，且暂停时全部不能** → C1 阻塞 | §5.1 |
| 弹幕开关与 PiP 是否带来重复控制器/重复恢复？ | 开关**不会**；`pipNoDanmaku` PiP **会卸载重建** → C6 需裁决 | §4.1、§4.2 |
| 主用平台与素材能否实际执行？ | 平台已登记（Android 主 + Windows 辅），但**设备无法枚举**、Android SDK 版本不足、素材未登记 → **暂不可执行** | §1.3、§9 U1 |

> 第三轮勾选建议见 §12.7；第二轮表格保留作为历史。

勾选建议（本轮**未修改** `tasks.md`，仅建议）：

| 任务 | 建议 | 理由 |
|---|---|---|
| 0.1 | **可勾选（附条件）** | 工具链/平台/依赖/基线均已实测记录；29 例中 27 通过、2 例既有失败已归因。条件：B2 放开后需用标准 `flutter test` 复跑一次并回填 §1.5 |
| 0.2 | **可勾选** | 服务端行为实测 + 取消/重试运行时验证；同时更正了“取消不弹 toast”的错误结论并写入约束 |
| 0.3 | **不勾选** | 发现并运行时证实 C1 设计冲突（静态弹幕不响应 `expired`）、C2 前提不成立、C6 新风险；PiP/全屏与迟到窗口运行期仍未验证 |
| 0.4 | **建议评审确认后勾选** | 矩阵与默认值已完备（50 场景 + 11 条默认值），但任务要求“无阻塞性开放问题”，而 C1/C6/B2 尚未裁决 |

---

## 11. 最终验收（占位，未开始）

- OpenSpec strict：`Change 'add-multi-source-danmaku' is valid`（2026-12-01、2026-12-02 复跑）
- 自动化结论：既有 29 例 27 通过 / 2 既有失败；第三轮标准 `flutter test --no-pub` 复跑一致；临时探针 5 例通过（4 cancel + 1 expired），已移出仓库
- 独立评审结论：未开始
- 用户 UAT：未开始
- 验收日期：—
- 最终状态：**5.x 已完成，6.x 未开始**（截至 §29：0.1～0.4、1.1～2.5、3.1～3.6、4.1～4.5、5.1～5.4 已勾选；6～7 未开始）

---

## 12. 第三轮复核记录（2026-12-02）

### 12.1 范围与工作区

- 本轮只执行 tasks.md 的 0.1～0.4，未开始任务 1，未改生产代码。
- 未新增依赖，未修改生成的 protobuf，`pubspec.lock` 未被改写。
- 仓库 HEAD 仍为 `217fb54f5`；`git status --short` 仅 `?? .workbuddy/`、`?? openspec/`。`.workbuddy/` 为本轮开始前已存在的外部目录，未触碰。
- 临时探针：`test/_probe_tmp/cancel_probe_test.dart`、`test/_probe_tmp/expired_probe_test.dart`；运行后已删除，副本保存在 `D:\tmp\danmaku_probe_20261202\`，不计入功能交付。
- 临时探针首次并行运行曾因 `expired_probe_test.dart` 对 `ConstantTween` 误用 `const` 而编译失败；修正后两个探针分别运行通过。该失败只属于临时验证代码，未影响生产代码。
- gRPC 只读探针复用 `D:\tmp\grpcprobe\run_verify.py`。

### 12.2 环境与基线复跑（0.1）

| 项 | 第三轮结果 | 证据 |
|---|---|---|
| Flutter | 3.47.9 stable，framework `c197ca5199`（2026-10-29），engine `89c39edfdf`；Dart 3.13.7 | `flutter --version` |
| 项目约定 | `.fvmrc` = 3.47.9；`pubspec.yaml` `environment.flutter: 3.47.9`、`sdk: >=3.13.0` | 文件读取 |
| 依赖 | 253 个包；`.dart_tool/version = 3.47.9`；`pubspec.lock` 无 git 改动 | `.dart_tool/package_config.json`、`git status` |
| B2 环境阻塞 | **已解除**：`reg.exe` 可执行，`flutter doctor` / `flutter devices` 正常，`flutter test` 不再需要临时移走 `cnativeapi/hook` | `flutter devices` 返回 Windows/Edge；标准测试通过 |
| 设备 | 2 个：Windows (desktop, windows-x64)、Edge (web)；**无 Android 设备** | `flutter devices` |
| Android 工具链 | Android SDK 35.0.0；Flutter 要求 36 与 BuildTools 28.0.3；licenses 已接受；emulator version unknown | `flutter doctor -v` |
| Windows 工具链 | VS BuildTools 2022 17.14.45；Windows 10 SDK 10.0.26100.0 | `flutter doctor -v` |
| 网络 | `flutter doctor` 检查 `maven.google.com` 超时；不影响单元测试 | `flutter doctor -v` |
| 静态分析 | `flutter analyze --no-pub`：**38 issues / 0 error**（37 条左右 deprecated_member_use + package_names），耗时 17.6 s，exit 1（info 也会使命令非零） | 与第二轮 38 issues 基线一致 |
| 格式检查 | `dart format --output=none --set-exit-if-changed lib test`：1394 files，**1 changed**，为既有 `lib/pages/video/introduction/pgc/controller.dart`，非本变更引入 | 与第二轮基线一致 |
| 既有测试 | `flutter test --no-pub test/pages test/utils -r expanded`：**27 passed / 2 failed**，耗时约 1 s | 输出 `00:01 +27 -2: Some tests failed.` |
| 既有失败 | `test/utils/accounts/deleted_account_test.dart` 的 `late account changes cannot recreate a deleted account`、`delete tombstone is active before asynchronous deletion completes`；根因仍是 `GStorage.setting` 未初始化（`LateInitializationError`） | 与第二轮基线完全一致 |
| OpenSpec | `openspec validate add-multi-source-danmaku --type change --strict --no-interactive` → `Change 'add-multi-source-danmaku' is valid`，exit 0 | 2026-12-02 复跑 |

**0.1 结论**：工具链、平台、依赖、分析/格式/测试基线均可复现；B2 已解除。0.1 具备勾选条件。标准测试仍使用 `--no-pub`，原因是依赖已解析且 `pub get` 会把 `pubspec.lock` 改写为镜像 URL；这不再是 native assets hook 规避。

### 12.3 0.2 移动 gRPC 复跑

命令：`python D:\tmp\grpcprobe\run_verify.py`（只读外部请求，未改仓库）。

| 场景 | CID / 时长 | 分段结果 |
|---|---|---|
| UGC 短视频 | `137649199` / 213 s | seg1 `status 0`，**10 713 条**，1 212 813 B，1 975 ms；seg2 `status 2`，`-304`，0 B |
| UGC 长视频 | `43931927568` / 4 239 s（12 段） | seg1=5 条（758 B）、seg5=1 条（319 B）、**seg11=0 条**（202 B）、seg12=3 条（523 B）均 `status 0`；seg13 `-304` |
| PGC 分集 | `326840841` / 1 436 s（4 段） | seg1=**16 875 条 / 1 719 673 B**；seg4=**17 266 条 / 1 809 399 B**；seg5 `-304` |
| 不存在的 CID | `999999999999` | seg1 `status 0`，**0 条**，5 B |
| 非法 CID | `0` | seg1 `status 2`，`-400`，0 B |
| 10 并发同段 | `43931927568` seg1 | 10/10 `status 0`，总耗时 128 ms，最大 126 ms |

结论与 §3.2 一致，并保留了上一轮的约束：
1. 分段数 = `ceil(duration / 360)`，最少 1 段；越界是 `-304`，不是空成功；**不得多请求一段，也不得“探测到空分段为止”**。
2. 失效 CID 与零弹幕在 gRPC 层不可区分（均为 `status 0` + 0 条）；来源有效性只能由 `videoIntro` 判定。
3. 单段 1.2～1.8 MB 远超 256 KB，`isolate: true` 的解析是常态。
4. 弹幕池会变化：短视频 seg1 本轮 10 713 条，上一轮 10 712 条；压力基线按“万级 / 1.8 MB 单段、单集约 6.6 万条 / 7 MB / 4 段”的量级表述。
5. `-412` 风控形态本轮仍未复现，保持未验证。

### 12.4 0.2 CancelToken 与重试拦截器复跑

临时探针：`test/_probe_tmp/cancel_probe_test.dart`（已删除，副本 `D:\tmp\danmaku_probe_20261202\cancel_probe_test.dart`）。

命令：`flutter test --no-pub test/_probe_tmp/cancel_probe_test.dart -r expanded`

结果：`+4: All tests passed!`

| 用例 | 断言与结果 |
|---|---|
| `retryable connection error is attempted 1 + count times` | 本地 socket 接受后立即断开；1 次初始 + 2 次重试共 **3 次**连接；总耗时 ≥150 ms，证明 200 ms 退避生效 |
| `cancel while request is in flight is not retried` | 请求挂起时 50 ms 后取消；服务端只收到 **1 次**请求；`DioException.type = cancel`；耗时 <150 ms |
| `cancel during retry backoff does not start another request` | 首次连接失败后 50 ms 取消；退避期间取消，服务端仍只收到 **1 次**请求；最终错误为 `cancel`，未变成可重试错误 |
| `cancel maps to a user-visible message at value level` | `AccountManager.dioError(.cancel)` 返回值包含“取消” |

源码链路（HEAD 未变）：
- `GrpcReq.request()` 当前签名只有 `isolate`，没有 `CancelToken`（`grpc_req.dart:54-64`）；`Request.post/get/request` 均已接受 `CancelToken?` 并透传给 Dio（`http/init.dart:256-366`）。
- `RetryInterceptor` 只对 `connectionError/connectionTimeout/sendTimeout/unknown` 重试，`cancel` 走 `default` 直接 `handler.next`，不会重试（`retry_interceptor.dart:18-79`）。
- `Request.post` 捕获 `DioException` 后先调用 `AccountManager.toast(e)`，再返回 `Map` 形状的 `Response`（`http/init.dart:290-308`）；`toast` 的 `skipShow` 列表（`account_mgr.dart:163-181`）不包含 `DmSegMobile`。实际 URL 为 `https://app.bilibili.com/bilibili.community.service.dm.v1.DM/DmSegMobile`，所以**取消仍会弹 toast**。
- `GrpcReq` 看到 `Map` 会返回 `Error(message)`（`grpc_req.dart:66-70`），因此取消与真实失败在返回值上同形；repository 必须先查 `cancelToken.isCancelled`，不能靠 `try/catch` 区分。

**0.2 结论**：gRPC 分段、零弹幕、失效/非法 CID、并发与取消/重试行为均有第三轮运行时证据；0.2 具备勾选条件。任务 2.1 必须把“取消不重试但要检查 `isCancelled`”和“抑制取消 toast”写入实现与测试。

### 12.5 0.3 运行时与源码复核

临时探针：`test/_probe_tmp/expired_probe_test.dart`（已删除，副本 `D:\tmp\danmaku_probe_20261202\expired_probe_test.dart`）。

命令：`flutter test --no-pub test/_probe_tmp/expired_probe_test.dart -r expanded`

结果：`+1: All tests passed!`

用例 `expired semantics for scroll/static/special and pause` 的断言全部成立：
- 滚动弹幕 `expired = true` 后被移除；
- 高级弹幕 `expired = true` 后被移除；
- 顶部/底部静态弹幕 `expired = true` 后**仍保留**；
- `clear()` 会清空三类集合；
- `pause()` 后 ticker 停止，`expired` 不被处理，滚动/高级也都不移除；
- `resume()` 后 ticker 恢复，`expired` 重新生效。

源码对应（`canvas_danmaku-435063d0`，locked commit）：
- 滚动移除条件含 `item.expired`（`danmaku_screen.dart:451-455`）；
- 静态移除条件只有 `drawTick` 到期，**不含 `expired`**（`:457-460`）；
- 高级移除条件含 `item.expired`（`:462-467`）；
- `_pause()` 直接 `_ticker.stop()`（`:279-286`）；`_clear()` 清空三类（`:298-309`）；
- `DanmakuController` 没有单条移除 API（`danmaku_controller.dart:6-30`）。

这再次以运行时证据确认 **C1**：设计 §5 / 任务 3.4 的“遍历滚动、顶部/底部和特殊弹幕统一标记 `expired`”不成立；顶部/底部不响应，暂停时全部不响应。

其余 0.3 项（HEAD 未变，仍为源码走查）：
| 项 | 结论 | 证据 |
|---|---|---|
| 弹幕显示开关 | 只改 `AnimatedOpacity` 与监听早退，不重建 `_PlDanmakuState`，已加载数据不会重复下载 | `pages/danmaku/view.dart:95,177-182`；`pl_player/controller.dart:199` |
| 全屏 | `didUpdateWidget` 只 `updateOption`，State/控制器保留 | `pages/danmaku/view.dart:69-80` |
| 桌面 PiP | 只改窗口尺寸/`isDesktopPip`，结构不变 | `pages/video/view.dart` 相关分支 |
| Android PiP + `pipNoDanmaku` | `danmuWidget` 置 `null` → `PlDanmaku` 卸载 → 退出 PiP 后 `initState` 重建并再次 `queryDanmaku`；**C6 仍成立** | `pages/video/view.dart:1234-1236` |
| 过滤刷新入口 | 屏蔽页 `dispose()` 只给 `plPlayerController.filters` 赋值；`_dmSegMap` 全仓库 4 处引用均在 `pages/danmaku/controller.dart`，没有原生重建流程；**C2 仍成立** | `pages/danmaku_block/view.dart:44-49`；`pages/danmaku/controller.dart:29,34,89,103` |
| 销毁后迟到响应 | `queryDanmaku` 先 `_requestedSeg.add` 再 `await`，无 disposed/generation 检查；`dispose()` 只清空 map；迟到 `handleDanmaku` 可向已销毁控制器写入；**C5 仍成立** | `pages/danmaku/controller.dart:42-54`、`:29-36` |
| 全屏/PiP 真机 State 保留 | **未验证**；Windows 设备已可用，但 Android 设备未连接 | §12.2、§9 |

**0.3 结论**：`expired`、显示开关、过滤刷新、迟到响应均有明确证据；但 C1 是运行时确认的设计冲突，C2/C6/C5 仍需按设计评审处理；PiP/全屏真机未验证。0.3 不具备勾选条件。

### 12.6 0.4 场景验收表、默认值与回退条件

- 两个 capability 矩阵见 §6.1（`multi-source-danmaku`，13 需求 / 30 场景）与 §6.2（`danmaku-part-alignment`，9 需求 / 20 场景），合计 **22 需求 / 50 场景**；第三轮未改状态，仍全部为“待实现”。
- 设计第 14 节 11 条边界默认值见 §7，补充技术默认值见 §7 末尾；第三轮复核未发现需要修改的默认值。
- 主用平台：**Android 主 + Windows 辅**（用户在第二轮确认）。第三轮 `flutter devices` 可枚举 Windows/Edge，但无 Android 设备；Android SDK 35.0.0 低于 Flutter 要求的 36。
- 测试数据登记：
  - UGC 短视频：`BV1GJ411x7h7` / `cid=137649199` / 213 s；
  - UGC 长视频：`cid=43931927568` / 4 239 s（12 段，seg11 零弹幕）；
  - PGC 分集：`cid=326840841` / 1 436 s（4 段，单段约 1.7 万条 / 1.8 MB）；
  - 失效 CID：`999999999999`（gRPC 0 条，需由 `videoIntro` 判定）；
  - 非法 CID：`0`（gRPC `-400`）；
  - 多分 P 与 5000 条 × 2 来源：尚无固定素材，压力测试可用构造数据，真机再选可用长视频；
  - 点赞/举报/撤回：只用 mock，不做真实写操作。
- 回退条件（本阶段新增登记）：
  1. 0.4 未获用户/独立评审确认前，**不开始任务 1**；本轮不进入生产代码。
  2. 若发现 gRPC 分段语义、`-304` 边界或“零弹幕/失效 CID”判定与本文件冲突，停止并回到设计评审。
  3. 若实现需要新增依赖、修改生成的 protobuf、或在无外部来源时改变原生弹幕路径，立即停止并重新评审。
  4. 功能入口必须可移除；移除入口和新模块后，原生弹幕、`mergeDanmaku`、既有设置与用户数据不受影响。
  5. 会话存储使用独立版本化键；删除该键即可回退，不需要迁移既有数据。
  6. 主用平台无法实际执行真机验收时，只能标记“未验证”，不得用编译通过或 UI 可打开代替。
- 待裁决的开放问题（不阻塞本轮文档整理，但阻塞 0.4 通过）：
  - **C1**：顶部/底部不响应 `expired`、暂停时全部不响应。建议评审三选一：①只对滚动/高级用 `expired`，静态项等待自然到期并写入规格；②扩展依赖支持显式移除（违反“不新增依赖”，不推荐）；③接受暂停期不消失并写入规格。
  - **C2**：任务 3.6 假设的“过滤变化 → 重建原生数据”流程不存在。建议把 3.6 收窄为“只本地重建外部桶”，原生零行为变化。
  - **C6**：Android `pipNoDanmaku` 下 `PlDanmaku` 卸载重建，退出 PiP 后可能重复恢复/下载。建议明确“恢复与 `PlDanmaku` 生命周期绑定，PiP 重建不重复恢复”，或把多源控制器提升到不被 PiP 卸载的层级。
  - **C5**：现有 `PlDanmakuController` 无 generation/disposed 保护；任务 3.5 必须自建门禁。
  - **C4**：取消与真实失败同形且会弹 toast；任务 2.1/2.5 必须处理。
- **0.4 状态**：矩阵、默认值、测试数据、平台和回退条件已登记；但 C1/C2/C6 尚未裁决，0.4 **不可勾选**，需用户或独立评审确认。

### 12.7 门禁结论与勾选建议

| 任务 | 第三轮建议 | 依据 |
|---|---|---|
| 0.1 | **可勾选** | §12.2：工具链/平台/依赖/分析/格式/既有测试/OpenSpec 均有复跑证据；B2 已解除；生产代码零改动 |
| 0.2 | **可勾选** | §12.3：gRPC 短/长/PGC/零弹幕/失效/非法/并发均复跑；§12.4：取消/重试 4 例运行时通过；源码链路已固定 |
| 0.3 | **不勾选** | §12.5：C1 运行时确认；C2/C6/C5 仍成立；PiP/全屏真机未验证 |
| 0.4 | **评审确认后可勾选** | §12.6：矩阵/默认值/数据/平台/回退条件完备；但 C1/C2/C6 未裁决，任务 0.4 明确要求无阻塞性开放问题 |

按执行手册 §6 的六个门禁问题：

| 门禁问题 | 第三轮结论 | 证据 |
|---|---|---|
| 任意来源 CID 能否取得完整分段？ | **能**（短/长 UGC 与 PGC 实测；分段数 = ceil(dur/360)；越界 `-304`） | §12.3 |
| 空弹幕能否识别为成功 0？ | **能**（seg11 / 失效 CID 均 `status 0` + 0 条） | §12.3 |
| 取消是否有效？是否仍有结果失效保护？ | **有效**：不重试、`isCancelled` 可用、退避期间取消不发起新请求；**但会弹 toast**，且结果失效保护必须自建 | §12.4、§12.5 |
| 外部 item 能否单独从当前屏幕移除？ | **部分能**：滚动/高级可；顶部/底部不能；暂停时全部不能 → **C1 阻塞** | §12.5 |
| 弹幕开关与 PiP 是否带来重复控制器/重复恢复？ | 开关**不会**；Android `pipNoDanmaku` **会卸载重建** → **C6 需裁决** | §12.5 |
| 主用平台与素材能否实际执行？ | 平台已登记；Windows 设备可用；**Android 未连接、SDK 35<36**；真机验收暂不可执行 | §12.2、§12.6 |

> 2026-12-02 §14 补探针通过后：外部 item 定向移除在运行/暂停均验证通过，C1 机制阻塞解除；见 §14.5。

**总体门禁结论：0.1 / 0.2 通过；0.3 / 0.4 未通过。** 按任务 0.4 的字面要求，C1/C2/C6 未获用户或独立评审确认前，**不得开始任务 1**。本轮未修改 `tasks.md`，仅给出上述勾选建议。

> 2026-12-02 补探针通过后，0.3/0.4 的建议已更新为“可勾选”；见 §14.6。§12.7 保留第三轮结论。

### 12.8 本轮未验证项（保留，不得当作通过）

1. Android 真机上的 UGC/PGC 播放、全屏、PiP、退出 PiP 后 State 是否保留、是否重复恢复/下载。
2. `-412` 风控形态、`DmSegMobileReply.state == 1`（UP 主关闭弹幕）样本。
3. 取消是否真正中断 HTTP/2 流；`compute()` 已启动后取消的 isolate 行为（本轮只验证“不重试、立即返回”）。
4. `expired` 置位后滚动/高级弹幕在真机上的实际消失时延（测试环境为帧驱动）。
5. 关键词搜索在应用内的真实可用性、PGC 目标侧 `videoIntro` 适用性（任务 2.2）。
6. Android SDK 36 升级；`flutter doctor` 的 `maven.google.com` 网络超时。
7. 不带 `--no-pub` 的 `flutter test`（会触发 `pub get` 并可能改写 `pubspec.lock`，本轮未执行）；基线使用已解析依赖。
8. `expired` 对顶部/底部/暂停场景的替代方案（C1 裁决前不存在实现验证）—— **2026-12-02 已由 §14 定向移除补探针验证，解除**。

---

## 13. 第四轮独立复核与设计裁决（2026-12-02）

### 13.1 复核范围

本轮核对模型返回报告、`verification.md` §12、临时探针源码、`canvas_danmaku` 锁定源码以及 PiliPlus 的弹幕/播放器生命周期代码；**未重跑模型已经执行的测试**，不新增生产代码。§12 及更早内容保留为历史。

### 13.2 任务勾选决定

- **0.1 接受并勾选**：工具链、基线、既有失败和持久验证记录完整；既有 2 项失败不被计为本变更回归。
- **0.2 接受并勾选**：gRPC 与取消/重试证据足以约束实现；真实错误分类、toast 抑制及末段边界转入任务 2。
- **0.3 暂不勾选**：原 `expired` 方案已证伪，设计第 5 节的定向移除适配器仍需一次运行时探针。
- **0.4 暂不勾选**：C2/C4/C5/C6/C7 已有裁决，但 C1 替代方案尚未获得运行时证据。

> 2026-12-02 补探针通过后：0.3/0.4 已具备勾选建议，见 §14.6；§13.2 保留当时结论。

### 13.3 裁决结果

| 编号 | 裁决 | 后续归属 |
|---|---|---|
| C1 | 不放宽当前屏幕移除需求，不先接受静态/暂停残留。先验证直接操作三类公开可变集合、释放目标 item，并以未修改 option 触发既有重绘的适配器；探针失败则继续设计评审 | 0.3 补探针，3.4 实现 |
| C2 | 首版不新增原生规则变化后的自动重建流程；外部在加载/显式本地重建时应用最新规则，已加载数据保持与原生一致的入库时过滤语义 | design §14、任务 3.6 |
| C4 | 取消不得重试或弹取消 toast，真实错误提示不得被一并屏蔽；repository 必须识别普通 Error 包装下的取消 | 任务 2.1/2.5 |
| C5 | 外部继续使用 generation/revision/CID；原生异步查询也补 disposed/目标有效性检查 | 任务 3.5 |
| C6 | 多源控制器提升到 `VideoDetailController` 持有，`PlDanmaku` 只附着/分离；Android PiP 卸载不得销毁外部数据或重启恢复，原生维持既有行为 | design §1、任务 3.5 |
| C7 | 有效来源仅最后计算分段 `-304` 可视为空末段；中间段仍失败，不额外探测下一段 | design §7、任务 2.4 |

另依据真实单段 10,000～17,000 条样本，转换/过滤必须在**段内**也有界分批让出事件循环；任务 3.2 和 7.3 已增加大分段验证。

### 13.4 平台门禁解释

Windows 可用于当前开发与自动化验证。Android 设备未连接、SDK 36 未升级属于**最终完成门禁**，不再阻塞任务 1～6 的纯技术开发，但任务 7.2 未完成前不得宣布整个功能完成。所有 Android/PiP 真机项继续保留“未验证”。

### 13.5 唯一下一轮补验范围

仍由核心模型执行，**只允许临时探针与 `verification.md` 更新，不开始任务 1，不修改生产代码**：

1. 构造带不同 `sourceId` 的两个外部来源和原生对照，覆盖滚动、顶部、底部、高级弹幕。
2. 分别在运行和暂停状态，直接移除一个来源的匹配 item；滚动/特殊从列表移除，静态对应轨道置空，并释放被移除 item 的图像。
3. 使用未修改的当前 option 调用一次 `updateOption`，验证目标来源立即从画面和集合消失，其他来源及原生保留，option 和 running 状态不变。
4. 验证没有全量 `clear()`、没有恢复/暂停播放器、没有残留已移除 item 的图像引用；后续 ticker 恢复不得重新出现已移除项。
5. 将测试代码、命令和结果写入 `verification.md` §13 或新增 §14，清理临时文件。
6. 探针通过才可建议勾选 0.3/0.4 并开始任务 1.1～2.5；失败则保持门禁，不得自行改成自然到期或放宽规格。

> 2026-12-02 补探针结果：**通过**。测试文件、命令、完整输出与断言见 §14；据此可建议勾选 0.3/0.4（真机项仍按 7.2 保留“未验证”）。

---

## 14. 定向移除补探针（2026-12-02）

### 14.1 范围与文件

- 本轮仍只执行 0.3 的补充技术验证：**未开始任务 1，未修改任何生产代码**，未新增依赖，未修改 protobuf。
- 临时探针：`test/_probe_tmp/directed_removal_probe_test.dart`；运行后已删除，副本保存在 `D:\tmp\danmaku_probe_20261202\directed_removal_probe_test.dart`。
- 工具链：Flutter 3.47.9 / Dart 3.13.7，平台 Windows desktop；`canvas_danmaku` 仍为锁定 commit `435063d0`。
- 环境补充：用户提供代理 `http://192.168.101.28:7890`，用于后续 Android SDK 36 / `maven.google.com` 网络问题；本轮只做 widget 探针，未执行 SDK 升级或网络下载。
- 首次编译失败：探针把 `DanmakuContentItem` 当作 `const` 构造使用，但该构造函数不是 `const`；修正临时探针后通过。该失败只属于临时验证代码，未影响生产代码。
- 命令：

```powershell
& D:\dev\flutter\bin\flutter.bat test --no-pub test/_probe_tmp/directed_removal_probe_test.dart -r expanded
```

### 14.2 探针构造

- 原生对照：`extra == null`，无 `sourceId`。
- 外部来源 A：`sourceId = BV1A:111`，`sourceCid = 111`，`sourceTitle = source A`。
- 外部来源 B：`sourceId = BV1B:222`，`sourceCid = 222`，`sourceTitle = source B`。
- 每个来源都覆盖滚动、顶部、底部、高级弹幕，共 12 个 item；用 `DanmakuContentItem.extra` 承载来源身份，对应生产中的 `VideoDanmaku.sourceId/sourceCid/sourceTitle`。
- 颜色：原生纯红 `#FF0000`、来源 A 纯绿 `#00FF00`、来源 B 纯蓝 `#0000FF`；用 `RepaintBoundary.toImage` + `rawRgba` 逐像素统计，验证“画面”而不只是集合。
- 画布 640 × 900，`DanmakuOption(fontSize: 20, lineHeight: 1.6, duration: 10, staticDuration: 10, safeArea: false)`；添加后先 pump 50×20 ms，让滚动弹幕进入可见区。
- 暂停用例先调用 `controller.pause()`，确认 `controller.running == false` 后再执行移除；运行用例确认 `controller.running == true`。
- 高级弹幕放在 y=0.45 / 0.55 / 0.65 的不同位置，避免与静态轨道重叠。

### 14.3 探针内的移除适配器（模拟，不是生产实现）

> 该逻辑仅存在于临时探针，用于验证设计 §5 的可行机制；生产实现仍属任务 3.4。

1. 滚动：遍历 `controller.scrollDanmaku`，收集 `sourceId` 匹配的 item 并从对应轨道列表移除。
2. 静态：遍历 `controller.staticDanmaku`，把匹配 item 所在轨道位置置 `null`，其他轨道保持原 item 引用。
3. 高级：从 `controller.specialDanmaku` 移除匹配 item。
4. 对每个被移除 item：确认移除前 `image != null`，调用 `item.dispose()`，确认 `image == null`。
5. 以“移除前捕获的当前 option 对象”调用一次 `controller.updateOption(optionBefore)`；不构造新 option，不改任何显示字段。
6. 移除流程不调用 `clear()`、`pause()` 或 `resume()`；暂停/恢复只由测试在验证前后执行。

### 14.4 完整输出

```text
00:00 +0: loading D:/work/PiliPlus/test/_probe_tmp/directed_removal_probe_test.dart
00:00 +0: directed removal while running
[running] before: native=8925 a=8925 b=8925 items=12
[running] removed types: scroll, top, bottom, special
[running] after removal: native=8925 a=0 b=8925 items=8
[running] after ticker restore: native=10385 a=0 b=10385 items=8
00:00 +1: directed removal while paused
[paused] before: native=8925 a=8925 b=8925 items=12
[paused] removed types: scroll, top, bottom, special
[paused] after removal: native=8925 a=0 b=8925 items=8
[paused] after ticker restore: native=10345 a=0 b=10345 items=8
00:00 +2: All tests passed!
```

### 14.5 断言结果

| 要求 | 探针证据 | 结果 |
|---|---|---|
| 构造原生对照 + 两个不同 `sourceId` 来源 | 12 item，native/source A/source B 各 4 类；before 像素 native=8925、a=8925、b=8925 | 通过 |
| 覆盖滚动/顶部/底部/高级 | `removed types: scroll, top, bottom, special` | 通过 |
| 运行状态移除目标来源 | `running` 用例：before a=8925，after a=0；running 前后均为 true | 通过 |
| 暂停状态移除目标来源 | `paused` 用例：before a=8925，after a=0；running 前后均为 false | 通过 |
| 滚动/特殊从对应列表移除 | 移除后 `_countOrigin(sourceA) == 0`，`_totalItems == 8` | 通过 |
| 静态对应轨道置空 | 逐 index 校验：来源 A 的 top/bottom 轨道为 `null`；其他轨道与原 item `identical` | 通过 |
| 释放被移除 item 图像 | 移除前 `image != null`；`dispose()` 后 `image == null`；保留 item 的 image 均非空 | 通过 |
| 未修改 option 触发一次既有重绘 | `identical(controller.option, optionBefore) == true`；一次 `updateOption(optionBefore)` 后目标来源像素立即为 0 | 通过 |
| 目标来源立即消失，其他来源/原生保留 | 画面 after：a=0，native=8925，b=8925；集合：A=0、B=4、native=4 | 通过 |
| option 与 running 不变 | 运行：true→true；暂停：false→false；option 对象 identity 不变 | 通过 |
| 没有全量 clear | item 总数 12→8；native 4 + source B 4 保留 | 通过 |
| 没有暂停/恢复播放器 | 移除与 updateOption 期间 `running` 不变；探针未在适配器内调用 pause/resume | 通过 |
| 恢复 ticker 后不重新出现 | 运行态继续 pump 50 帧、暂停态 `resume()` 后 pump 50 帧：a 仍为 0，items 仍为 8；native/b 仍在画面 | 通过 |

### 14.6 结论与勾选建议

- 设计 §5 的“直接操作公开集合 + 释放 item + 以未修改 option 触发既有重绘”机制已在 Windows widget 环境中通过运行/暂停两套探针；C1 的替代方案首次获得运行时证据，不再依赖 `expired`、自然到期或暂停残留。
- **0.3**：建议可勾选。定向移除适配器已补验；显示开关/全屏/过滤刷新/迟到响应沿用 §12.5 的源码证据；Android 真机/PiP 仍按任务 0.3 与 7.2 标“未验证”，未写成已通过。
- **0.4**：建议可勾选。两个 capability 矩阵、设计第 14 节默认值、测试数据、主用平台和回退条件已在 §12.6 登记；本轮补探针关闭了 C1 的唯一运行时缺口。按 §13.4，Android SDK/设备问题仍属最终完成门禁，不阻塞任务 1～6 的纯技术开发。
- **任务 1.1～2.5**：在 0.3/0.4 获得用户或独立评审确认后可开始；本文件与探针不代替生产实现，任务 3.4 仍需把该机制落到真实 `VideoDanmaku.sourceId`、真实来源桶和正式播放侧测试。
- 本轮未修改 `tasks.md`，未修改生产代码；临时探针已清理，副本仅用于复核。

---

## 15. 第五轮独立复核：补探针验收（2026-12-02）

### 15.1 核验方式

核对模型报告、临时探针源码（`D:\tmp\danmaku_probe_20261202\directed_removal_probe_test.dart`）、`verification.md` §14、锁定的 `canvas_danmaku` 源码和 `test/_probe_tmp` 清理状态。未重跑测试，未修改生产代码。

### 15.2 探针可信度判断

- 探针通过 `DanmakuContentItem.extra.sourceId` 识别来源，与生产中 `VideoDanmaku.sourceId` 的承载方式一致，不是独立假造的数据通道。
- 原生、来源 A、来源 B 均覆盖滚动、顶部、底部、高级四类，共 12 个 item；颜色区分后用 `RepaintBoundary.toImage` + `rawRgba` 逐像素验证，证明的是实际画面而非仅集合长度。
- 运行态与暂停态分别执行；移除前后 `controller.running` 一致，`option` 对象 identity 不变，证明未暂停、未恢复、未改显示配置。
- 被移除 item 的 `image` 在移除前非空、`dispose()` 后为空，保留 item 图像仍非空，说明释放范围正确。
- 静态轨道逐 index 校验：目标轨道为 `null`，其他轨道与移除前 `identical`，没有误伤其他来源或原生。
- 恢复 ticker 后继续 pump 50 帧，来源 A 像素仍为 0、item 总数仍为 8，排除“只是暂时不可见但会重新出现”。
- 源码核对确认 `updateOption` 在 option 未改变显示字段时走 `_notifier.refresh()` + `_staticDanmakuItems.refresh()`，探针观察到的立即消失与该路径一致。

结论：**C1 的机制缺口已关闭，探针证据可接受。**这是 Windows widget 级机制验证，不等同于生产实现或 Android 真机通过。

### 15.3 本轮发现并修正的规划缺陷

- 原任务 3.4 使用 `VideoDanmaku.sourceId`，而该字段原计划在任务 6.3 才添加，核心阶段会缺少依赖。
- 已将字段引入移到任务 3.2（默认 null，原生路径不变），任务 6.3 改为只消费和传递，设计与任务顺序现已自洽。
- 已在 design §5 增加实现约束：重绘必须使用当前未修改的 option，不得构造改过显示字段的 option，也不得落入 `lineHeight` 变化等提前返回分支。

### 15.4 任务勾选与门禁

| 任务 | 结论 | 依据 |
|---|---|---|
| 0.1 | 已勾选 | §12.2、§13.2 |
| 0.2 | 已勾选 | §12.3、§12.4、§13.2 |
| 0.3 | **本轮勾选** | §14 定向移除补探针通过；显示开关/全屏/过滤/迟到响应有源码证据；真机项留待 7.2 |
| 0.4 | **本轮勾选** | 22 需求 / 50 场景矩阵、默认值、平台和回退条件已登记；C1 已关闭，无其他阻塞性开放问题 |

**门禁结论：0 号阶段完成，允许开始任务 1.1～2.5。**

### 15.5 仍保留的限制

1. Android 真机、全屏、PiP、SDK 36 未验证，属任务 7.2 的最终完成门禁。
2. 探针为机制验证；任务 3.4 必须在真实来源桶、真实 `VideoDanmaku` 字段和正式播放侧测试中重新证明。
3. 生产适配器还需处理“同一轨道短时间内多次移除/新增”“外部来源被移除时其 item 尚未完成首次绘制”等探针未覆盖的时序，纳入 3.4 测试。
4. `-412` 风控、`state == 1`、HTTP/2 流中断和 isolate 已启动后取消仍属未验证项，按任务 2.5/7.3 处理。
5. 探针的“原生对照”使用 `extra == null`，而生产中原生弹幕的 `extra` 是 `VideoDanmaku`（`sourceId` 为 null）。定向移除仍按 `sourceId` 匹配，不受影响；但任务 3.4 必须用真实 `VideoDanmaku` 同时覆盖原生与外部来源，不能照搬探针的 null 原生替身。

---

## 16. 任务 1.1～2.5 实现与测试（2026-12-02）

### 16.1 范围与文件

本轮只执行 tasks.md 的 **1.1～2.5**：

- 未开始第 3 章及以后，未接 UI，未修改播放侧。
- 未修改 `lib/pages/danmaku/**`、`lib/pages/video/view.dart`、`lib/pages/video/controller.dart`。
- 未新增依赖，未修改 `pubspec.yaml` / `pubspec.lock`，未修改生成的 protobuf。
- `tasks.md` 未修改，勾选建议见 §16.9。

实际文件：

| 文件 | 类型 | 内容 |
|---|---|---|
| `lib/pages/video/danmaku_merge/model.dart` | 新增 | 目标、来源配置、运行状态/进度、会话 JSON、CID 判重、偏移纯转换 |
| `lib/pages/video/danmaku_merge/repository.dart` | 新增 | 输入解析、首批搜索、权威详情、分段并发/原子提交/取消/错误隔离 |
| `lib/grpc/grpc_req.dart` | 修改 | 可选 `CancelToken`；取消路径不弹 toast，真实错误仍走既有 toast 路径 |
| `lib/grpc/dm.dart` | 修改 | `dmSegMobile` 可选 `CancelToken` 并透传 |
| `test/pages/video/danmaku_merge/model_test.dart` | 新增 | 1.1/1.2 单元测试 |
| `test/pages/video/danmaku_merge/repository_test.dart` | 新增 | 2.1～2.5 repository 测试 |
| `test/pages/video/danmaku_merge/grpc_cancel_test.dart` | 新增 | 2.1 GrpcReq 取消/toast 路径测试 |
| `openspec/changes/add-multi-source-danmaku/verification.md` | 更新 | 本节及 C3 更正、勾选建议 |

`git status --short` 只显示上述新目录/文件与既有 `?? .workbuddy/`、`?? openspec/`；`lib/grpc/*` 两个文件的 diff 仅包含可选取消参数与取消路径，没有无关改动。

### 16.2 任务 1.1 / 1.2 证据

命令：

```powershell
& D:\dev\flutter\bin\flutter.bat test --no-pub test/pages/video/danmaku_merge/model_test.dart -r expanded
```

结果：`+14: All tests passed!`

覆盖：

- 1.1：同 CID 不同 BV 替换、同 BV 不同 CID 独立、当前目标 CID 拒绝、缺 CID/BV 拒绝、来源 JSON 必要字段与 `sourceId` 一致性、会话 JSON 版本/目标 CID/sources 校验、坏来源跳过、同 CID 会话去重、运行状态/正文不持久化。
- 1.2：提前/推迟转 signed `offsetMs`、零偏移、99/100/101 ms 精确保留与 100 ms 桶边界、连续改偏移不累加、负时间返回 `null` 不钳到零、目标时长未知/已知、时长后到仅本地重算且原始 progress 不变。

### 16.3 任务 2.1 证据

代码：

- `GrpcReq.request(..., {bool isolate = false, CancelToken? cancelToken})`。
- `cancelToken == null` 时仍走原 `Request().post` 路径；`DmGrpc.dmSegMobile` 不传 token 的既有调用（`lib/services/download/download_service.dart:351,359`、`lib/pages/danmaku/controller.dart:46`）未改动。
- 传 token 时使用 `Request.dio.post(..., cancelToken: token)`；捕获 `DioException` 后：
  - `token.isCancelled || e.type == DioExceptionType.cancel`：不调用 `AccountManager.toast`；
  - 真实错误：仍调用 `AccountManager.toast(e)`；
  - 两者都返回 `Error(await AccountManager.dioError(e))`，repository 用 token 判定取消。

测试：

```powershell
& D:\dev\flutter\bin\flutter.bat test --no-pub test/pages/video/danmaku_merge/grpc_cancel_test.dart -r expanded
```

结果：`+2: All tests passed!`

- `cancel is not retried and does not enter the toast path`：fake Dio interceptor 记录请求次数；取消后 `requestCount == 1`，`ApiInterceptor` 日志为空，`isCancelled == true`。
- `real error still enters the toast path`：500/badResponse 仅请求 1 次，`ApiInterceptor` 日志非空；SmartDialog 未初始化产生的异步错误由测试 zone 捕获，避免污染测试，但通过条件是 `ApiInterceptor` 日志，而不是该环境错误。

Repository 取消测试：

- `cancel before first segment starts no request`：token 预取消，批量 2 个来源均为 cancelled，segment 请求数 0。
- `cancel mid-load stops unstarted segments and is not retried`：`maxConcurrentSegments=1`，取消后只请求 segment 1，未请求后续段。

### 16.4 任务 2.2 / 2.3 证据

命令：

```powershell
& D:\dev\flutter\bin\flutter.bat test --no-pub test/pages/video/danmaku_merge/repository_test.dart -r expanded
```

结果：`+29: All tests passed!`（含 2.1 的 2 个、2.2 的 7 个、2.3 的 3 个、2.4 的 12 个、2.5 的 5 个）。

2.2 覆盖：

- 完整 BV 链接 -> `videoIntro` 权威分 P；不下载正文；
- av -> `IdUtils.av2bv` 后取详情；
- 关键词只请求 page=1，返回纯数据，不导航；
- 缺 CID / 失效视频 -> `Error`，segment 请求数 0；
- 分 P 无 duration 时回退视频总时长，并标记 `DurationOrigin.video`；
- 无效 BV 不调用 `videoIntro`；
- 展开多 P 后只加载选中的 P3 CID，未选 P 请求数 0（首版不含分页/排序）。

2.3 覆盖：

- `segmentCountForDuration`：1/360/361/2880/2881/0 -> 1/1/2/8/9/0。
- 8 段来源实际请求 1..8，峰值 ≤3；无 segment 9。
- 两个来源批量执行时请求顺序为 source1 全部完成后 source2，峰值 ≤3。

### 16.5 任务 2.4 / 2.5 证据

2.4 覆盖：

- **提交所有权按评审意见修正**：repository 不再内部 `store.commit`，只返回 `SourceLoadOutcome`；宿主必须用 `SourceLoadStore.commitIf(snapshot, canCommit: ...)` 在 generation/revision/CID 校验后提交。
- 新来源第 4 段失败：outcome 失败、snapshot null、不请求第 9 段；宿主对失败结果不提交。
- 有效来源最后计算段 `Error('-304', code: -304)`：按空末段返回快照，loadedSegments=8、loadedCount=7、第 8 段为空、请求 1..8；宿主校验后提交。
- 中间段 `-304`：失败，不返回快照、不探测第 9 段。
- 零弹幕来源：ready、loadedCount=0；宿主校验后提交。
- 已有来源刷新失败：宿主不提交，store 旧 snapshot 保持同一对象。
- 刷新成功：加载期间旧 snapshot 保持；成功后宿主以 `commitIf` 原子替换。
- 批量首来源失败、次来源成功：失败项不提交，成功项独立提交，旧数据不清空。
- **同源并发/迟到结果**：`stale completion cannot replace a newer revision` 验证旧 revision 结果被 `canCommit=false` 丢弃；`late completion after removal does not resurrect a source` 验证移除后迟到的 ready 不会写回。
- **同 CID 换 BV**：store commit 清除同 CID 的旧 `sourceId` 键，`byCid()` 返回新快照；未保留旧键。
- **末段 -304 门禁**：`validated=false` 的末段 `-304` 仍失败；只有 `Error.code == -304` 才视为空，纯字符串 `-304`（code null）不再误判。

2.5 覆盖：

- 无有效时长：明确失败，segment 请求 0；
- 缺 CID：明确失败，请求 0；
- 网络 `Error`、fetcher 抛 `FormatException`、`segmentProcessor` 抛 `StateError`：均转为失败，不返回快照；
- 单段错误：repository 只请求一次，不自行重试；
- 批量预取消：未开始来源不启动任何 segment。

`segmentProcessor` 是当前阶段的测试/后续转换过滤接入点；生产默认 null，原始 `DanmakuElem` 不被改写。

### 16.6 重要更正：gRPC `-304` / `-400` 的 details-bin

2026-12-02 只读探针：

```powershell
python D:\tmp\grpcprobe\probe.py 43931927568 13
python D:\tmp\grpcprobe\probe.py 0 1
```

`-304` 响应实际包含：

```text
grpc-status: 2
grpc-message: -304
bili-status-code: -304
grpc-status-details-bin: CAISBC0zMDQaRA...
```

解码后外层 `Status.code=2/message=-304`，内层 `bilibili.rpc.Status` 的 code 为 `-304`；`-400` 同样带 details-bin。`GrpcReq._handleResponse` 会解析 details，因此仓库能拿到 `Error.code == -304`，任务 2.4 的末段判断有真实依据。

这更正了 §8 C3 中“`-304`/`-400` 不带 details-bin、`Error.code` 恒为 null”的旧记录；旧记录保留，不删除。

### 16.7 全量验证

```powershell
& D:\dev\flutter\bin\flutter.bat test --no-pub test/pages test/utils -r expanded
```

结果：`+72 -2: Some tests failed.`

- 72 通过 = 基线 27 + 本轮 45；2 个既有失败仍是 `test/utils/accounts/deleted_account_test.dart` 的 `GStorage.setting` 未初始化，与本变更无关。
- 本轮新增 45 例全部通过。

```powershell
& D:\dev\flutter\bin\flutter.bat analyze --no-pub
```

结果：`38 issues found.`，0 error；与 0.1 基线 38 info 一致，本轮新增/修改文件无 analyze issue。

```powershell
& D:\dev\flutter\bin\cache\dart-sdk\bin\dart.exe format --output=none --set-exit-if-changed lib test
```

结果：`Changed lib\pages\video\introduction\pgc\controller.dart` 仅既有文件 1 个；`Formatted 1399 files (1 changed)`。本轮新增/修改文件经 `dart format` 后 0 changed。

```powershell
openspec validate add-multi-source-danmaku --type change --strict --no-interactive
```

结果：`Change 'add-multi-source-danmaku' is valid`。

### 16.8 未验证项与限制

1. Repository 默认的 `VideoHttp.videoIntro` / `SearchHttp.searchByType` / `DmGrpc` 真实网络路径未在本轮测试中实跑；测试使用注入 fake，真实 API 可用性仍属任务 2.2/7.2。
2. `-412` 风控、`DmSegMobileReply.state == 1`、HTTP/2 流中断、`compute()` 启动后取消仍未验证（承接 0.2/2.5/7.3）。
3. Android 真机、全屏、PiP、SDK 36 仍未验证，按 §13.4/7.2 处理。
4. `AccountManager.toast` 的真实 SmartDialog 显示未在单元测试中初始化；测试通过 `ApiInterceptor` 日志证明路径进入，未验证实际 UI toast 外观。
5. `segmentProcessor` 是当前测试/接入点，生产转换、过滤、100ms 分桶仍属任务 3.x，本轮未实现。
6. 关键词分页、排序、推荐、Web XML、持久化写入队列、自动恢复均不在本轮范围。
7. 测试 harness 初始失败与修正：`grpc_cancel_test.dart` 曾因生成的 protobuf 与 dio 都导出 `Response` 而编译失败（用 `hide Response` 修正）；真实错误用例触发未初始化的 SmartDialog 抛出 `LateInitializationError`（用 `runZonedGuarded` 捕获，不改变生产逻辑）；取消用例曾因固定等待 5 ms 在串行全量测试中偶发取消早于拦截器（改为等待 `requestStarted` 后取消）。这些均为测试代码问题，生产实现未因它们改变。
8. Repository 只验证 `SourceLoadStore.commitIf` 的 guard 行为；真实 generation/revision/CID 门禁由任务 3.5 接入，本轮未实现，不能在 3.5 之前把 store 当作最终提交层。

### 16.9 勾选建议与门禁

| 任务 | 建议 | 依据 |
|---|---|---|
| 1.1 | **建议勾选** | 模型/会话 JSON/CID 判重测试 8 例通过 |
| 1.2 | **建议勾选** | 偏移纯转换 6 例通过，含 99/100/101ms、负时间、时长未知/已知、重复重算 |
| 2.1 | **建议勾选** | CancelToken 可选透传、取消不重试/不弹 toast、真实错误仍 toast、repository 取消识别均有测试；既有调用未改 |
| 2.2 | **建议勾选** | 链接/av/关键词/权威分 P/缺 CID/失效/时长回退/选择不下载正文均有测试 |
| 2.3 | **建议勾选** | ceil 分段、8 段峰值 ≤3、批量顺序、未选 P 0 请求均有测试 |
| 2.4 | **建议勾选（附提交门禁说明）** | 原子快照、失败保留旧版本、零弹幕 0、末段 -304、中间 -304、批量隔离、stale revision/移除后迟到结果、同 CID 换 BV 键清理、`validated=false`/无 code 的 -304 拒绝均有测试；repository 不自动提交，3.5 必须用 `SourceLoadStore.commitIf` 做 generation/revision/CID 门禁 |
| 2.5 | **建议勾选** | 无时长/缺 CID/网络/解析/转换过滤/cancel/无重试均有测试 |

**门禁结论：任务 1.1～2.5 的实现与测试门禁通过；无阻塞问题。** 其中 2.4 的提交门禁已按评审意见改为宿主责任，任务 3.5 必须使用 `SourceLoadStore.commitIf` 并接入真实 generation/revision/CID 校验。本轮未修改 `tasks.md`，由用户或独立评审确认后勾选并进入第 3 章。`0.1～0.4` 的既有证据与勾选保持不变；Android/PiP/真机项仍按 7.2 保留未验证。

### 16.10 独立评审反馈与处理

| 级别 | 问题 | 处理 | 证据 |
|---|---|---|---|
| 高 | repository 内部自动 `store.commit`，缺少 generation/revision 且提交前不复查取消；并发刷新/移除后迟到结果可覆盖或复活 | repository 改为只返回 `SourceLoadOutcome`；新增 `SourceLoadStore.commitIf(canCommit:)`；2.4 增加 stale revision 与移除后迟到测试 | `stale completion cannot replace a newer revision`、`late completion after removal does not resurrect a source` |
| 中 | store 以 `sourceId` 为键，同 CID 换 BV 后旧键残留 | `commit` 先清除同 CID 的旧 `sourceId` 键；增加测试 | `same CID with a new BV replaces the stale store key` |
| 中 | `SourcePartInfo.validated` 默认 true，末段 `-304` 门槛失效 | 默认改为 false；`_buildSourceVideo` 显式传 true；增加未验证来源末段 -304 失败测试 | `last -304 on an unvalidated part remains a failure` |
| 低 | 真实错误 toast 抛错可能中断错误转换 | `AccountManager.toast` 包裹独立 try/catch，之后仍返回可识别 `Error` | `grpc_req.dart`；真实错误测试仍通过 |
| 低 | `-304` 字符串兼容分支可能误判 | 仅接受 `Error.code == -304`；增加 code null 不视为空的测试 | `last -304 without an error code is not treated as empty` |
| 低 | store 键/CID、`copyWith` 不能清空可选字段、时长上限等 | 本轮只修复影响 1.1～2.5 门禁的项；其余作为后续实现注意事项，不在本轮扩大范围 | — |

评审未重跑测试且未读到测试文件，结论中“测试断言需下轮确认”的限制保留；本轮已实际运行并通过 45 个新增测试与全量相关测试。评审的 high/中问题已在本轮修复并有对应测试，未留到 3.5 作为未修复前置。

---

## 17. 任务 1.1～2.5 复跑复核与补测（2026-12-02，第二轮）

### 17.1 本轮范围、工作区与取证方式

范围与 §16 相同：只做 tasks.md 的 **1.1～2.5**。本轮未开始第 3 章、未接 UI、未修改 `lib/pages/danmaku/**`、`lib/pages/video/view.dart`、`lib/pages/video/controller.dart`、未改 `pubspec.yaml` / `pubspec.lock`、未改生成的 protobuf、未新增依赖。

工作区现状（`git status --short`）：

```text
 M lib/grpc/dm.dart
 M lib/grpc/grpc_req.dart
?? .workbuddy/
?? lib/pages/video/danmaku_merge/
?? openspec/
?? test/pages/video/
```

即 §16 的实现仍在工作区。**本轮没有重写实现**，而是逐文件复核该实现是否真的满足任务与规格，再重跑全部测试并补一个缺失用例；发现的问题与偏差全部写在 §17.5／§17.6，不做“上一轮说通过就算通过”的继承。

环境变化（相对 §1.6）：本轮 `flutter test --no-pub` **直接可运行**，不再需要临时移开 `cnativeapi` 的 `hook` 目录。工具链仍为 Flutter 3.47.9 / Dart 3.13.7（`D:\dev\flutter`），Windows 桌面。§1.6 的临时规避方式本轮**未使用**，也未修改本机 pub cache。

### 17.2 代码复核（逐任务对照）

| 任务 | 复核位置 | 核对结论 |
|---|---|---|
| 1.1 | `model.dart`：`DanmakuTarget`（`key=cid`/`bvid`、`isValid`、`hasKnownDuration`）、`DanmakuSource`（`sourceId=bvid:cid`、`hasValidIdentity`）、`DanmakuLoadProgress`、`DanmakuTargetSession`、`DanmakuSourceCollection.upsert` | 以 CID 判重（跨 BV 替换、同 BV 不同 CID 独立）；`cid == target.cid` 返回 `rejectedTargetCid`；缺 CID／缺 BV 返回 `rejectedInvalid`；会话 JSON 强制 `version`/`targetCid`/`sources`，坏来源逐条跳过，运行状态与正文不入 JSON。符合任务 |
| 1.2 | `OffsetInput`（advance→负、delay→正、负数抛 `ArgumentError`）、`DanmakuTimeline.resolveProgressMs/ bucketIndex / rebuildProgressMs`、`DanmakuSource.applyOffset` | 每次由原始 `progress` 重算，`applyOffset` 只写 `offsetMs` 不叠加旧值；`<0` 返回 `null`（不钳到 0）；`targetDurationMs` 为 null 或 0 视为未知，只排除负值；时长后到仅 `rebuildProgressMs` 本地重算，不触碰原始 progress。符合任务 |
| 2.1 | `grpc_req.dart`：`cancelToken` 可选，`null` 分支与改动前逐行一致；`_handleResponse` 仅做等价抽取（`compute` 改为 `await`，async 展平后语义不变）；非空分支用 `Request.dio.post(..., cancelToken:)` | 既有 39 处 `GrpcReq.request`、3 处 `dmSegMobile` 调用点均未改动（`grep` 全仓确认），零行为变化；取消只跳过 `AccountManager.toast`，真实错误仍 toast 且返回可识别 `Error`；`Request()` 先初始化再取 `Request.dio`，拦截器链（`RetryInterceptor`）照旧生效。符合任务 |
| 2.2 | `parseInput`（`IdUtils.matchAvorBv` → `DirectSourceInput` / `KeywordSourceInput`）、`searchFirstPage`（固定 page=1）、`resolveVideoByInput`/`resolveVideo`/`_buildSourceVideo`/`_resolveDuration` | 链接与 av 走 `av2bv` 后取权威详情；分 P 时长优先 `page.duration`，缺失回退 `data.duration` 并标 `DurationOrigin.video`，再缺失标 `missing`；无 `pages` 时回退 `data.cid`；缺 CID 返回 `Error('来源缺少 CID')`；未选分 P 不发正文请求。repository 无任何导航调用，符合“选择不导航、只首批结果” |
| 2.3 | `segmentCountForDuration`（`(d+359)~/360`）、`loadSource` 滑动窗口、`loadBatch` 顺序 `await` | 分段数 = ceil(d/360)（`d<=0` 由 `hasValidDuration` 前置拒绝，不会进入加载）；窗口上限 `maxConcurrentSegments`，构造函数拒绝 >3；批量按入参顺序逐个等待，不并行来源。无“请求下一段探测结束”的逻辑 |
| 2.4 | `loadSource` 的 `staging` 局部 Map、`isLastEmpty` 判定、`SourceLoadSnapshot`（`Map.unmodifiable` + `List.unmodifiable`）、`SourceLoadStore.commit/commitIf` | 暂存对象在全部必需段成功后一次性构造成不可变快照；任一必需段失败丢暂存、不返回快照；末段 `-304` 需同时满足 `segmentIndex == totalSegments && part.validated && code == -304`；零弹幕以 `ready/loadedCount=0` 返回；repository 不自行写入 store，原子替换由宿主 `commitIf` 完成 |
| 2.5 | `hasValidIdentity`/`hasValidDuration` 前置失败、`_loadSegment` 的 try/catch、`schedule()` 的取消检查、`loadBatch` 的逐来源取消检查 | 无时长／缺 CID 明确失败且零请求；网络、解析（`FormatException`）、转换/过滤（`segmentProcessor` 抛错）均转为该来源失败，不影响其他来源；repository 自身不重试（依赖既有 Dio 有限重试策略）；取消后不再启动未开始分段 |

### 17.3 本轮补测（唯一代码改动）

复核发现 2.1／2.5 的取消用例只覆盖“预取消”和 `maxConcurrentSegments=1` 的串行场景，**没有覆盖默认窗口 3 段同时在飞时取消**，因此“峰值 3 + 取消后未开始分段不再启动 + 批量后续来源不再启动”这一组合此前无证据。已在 `test/pages/video/danmaku_merge/repository_test.dart` 的 2.5 组新增：

- `cancel with three segments in flight stops unstarted segments and later sources`
  - 8 段来源（`8*360s`）+ 1 段来源批量，`maxConcurrentSegments` 取默认 3，handler 全部阻塞在同一个 `Completer`；
  - 先断言已发出的请求恰为 3 条、`peak <= 3`；
  - `token.cancel()` 后等一个事件循环（让页面级 token 传到来源级 token），再放行在飞请求；
  - 断言总请求仍为 3 条（`[1,2,3]`）、第 2 个来源零请求、两个 outcome 均 `cancelled`、首个 outcome `snapshot == null`。

该用例是**新增测试**，未改动生产代码；上一轮 45 例全部保留。

### 17.4 命令与真实结果（本轮实际运行）

```powershell
& D:\dev\flutter\bin\flutter.bat test --no-pub test/pages/video/danmaku_merge/model_test.dart -r compact
# 00:08 +14: All tests passed!

& D:\dev\flutter\bin\flutter.bat test --no-pub test/pages/video/danmaku_merge/repository_test.dart test/pages/video/danmaku_merge/grpc_cancel_test.dart -r compact
# 00:12 +31: All tests passed!        (repository 29 + grpc_cancel 2)

& D:\dev\flutter\bin\flutter.bat test --no-pub test/pages/video/danmaku_merge/repository_test.dart -r compact
# 00:08 +30: All tests passed!        (补测后 repository 30)
```

| 测试文件 | 用例 | 结果 |
|---|---|---|
| `test/pages/video/danmaku_merge/model_test.dart` | 14（1.1×8、1.2×6） | 全部通过 |
| `test/pages/video/danmaku_merge/repository_test.dart` | 30（2.1×2、2.2×7、2.3×3、2.4×12、2.5×6） | 全部通过 |
| `test/pages/video/danmaku_merge/grpc_cancel_test.dart` | 2 | 全部通过 |
| 合计 | **46** | 全部通过 |

全量相关测试与静态门禁：

```powershell
& D:\dev\flutter\bin\flutter.bat test --no-pub test/pages test/utils -r compact
# 00:12 +73 -2: Some tests failed.

& D:\dev\flutter\bin\flutter.bat analyze --no-pub
# 38 issues found.  (0 error)

& D:\dev\flutter\bin\cache\dart-sdk\bin\dart.exe format --output=none --set-exit-if-changed <7 个本轮相关文件>
# Formatted 7 files (0 changed)

openspec validate add-multi-source-danmaku --type change --strict --no-interactive
# Change 'add-multi-source-danmaku' is valid
```

- `+73 -2`：73 = 基线 27 + 本轮新增 46；`-2` 仍为 `test/utils/accounts/deleted_account_test.dart` 的 `GStorage.setting` 未初始化，属 §1.5 既有失败，不计入本变更回归。
- `38 issues`：与 §1.4 基线逐项一致，`lib/pages/video/danmaku_merge/**`、`lib/grpc/grpc_req.dart`、`lib/grpc/dm.dart` 无任何 analyze 输出（单独 `grep` 复核为空）。
- 全量格式检查的既有漂移仍在 `lib/pages/video/introduction/pgc/controller.dart`（非本变更引入，本轮未触碰）。

### 17.5 本轮失败与取证修正（保留，不删除）

1. 本轮**无新增测试失败**，也没有为通过测试修改生产代码。
2. 取证方式修正：首次全量运行时用管道 `grep` 截取汇总，只抓到中间态 `+52 -1`，会造成“用例数变少”的误读；随后改为取输出末 3 行，得到完整汇总 `+72 -2`（补测前）/`+73 -2`（补测后）。记录此事以免后续把中间态当结论。
3. §16.8 列出的历史 harness 失败（protobuf 与 dio 的 `Response` 冲突、未初始化 SmartDialog、固定 5 ms 等待导致取消早于拦截器）仍然保留，本轮未复现。

### 17.6 与设计／规格的偏差登记（非本轮新增，必须由后续任务闭合）

| 偏差 | 说明 | 归属 |
|---|---|---|
| 提交门禁在宿主，不在 repository | design §7 要求“每段完成后检查目标代次和来源修订号”，实现把提交收敛为 `SourceLoadOutcome` + `SourceLoadStore.commitIf(canCommit:)`，repository 不持有 generation/revision。§16.10 已按评审意见确定该形态 | 任务 3.5 必须用真实 `generation`/来源 `revision`/目标 CID 三重门禁调用 `commitIf`，未接入前 store 不得视为最终提交层 |
| `DanmakuSource.copyWith` 无法把可选字段置空 | `copyWith(author: null)` 会保留旧值，需要清空来源标题/封面的路径用不了 | 1.x 门禁不依赖该行为；在 3.x／6.x 真正需要时补齐，本轮不扩大改动 |
| `segmentProcessor` 仅为接入缝 | 生产默认 null，原始 `DanmakuElem` 不被改写；克隆、偏移、过滤、100ms 分桶均未实现 | 任务 3.2（含段内分批让出） |
| 关键词搜索固定 page=1 | 无分页、排序、推荐 | 与 design §14 一致，第一版验收项 |

未发现“规格/设计与真实代码冲突到必须停止”的情况：`-304` 判定依据（`Error.code`，来自 details-bin）已于 §16.6 用真实响应更正并复核，任务 2.4 的末段规则有真实依据。

### 17.7 本轮未验证项（保留，不得当作通过）

1. `VideoHttp.videoIntro`、`SearchHttp.searchByType`、`DmGrpc.dmSegMobile` 的**真实网络路径**未实跑，测试全部注入 fake；真实接口可用性属 2.2／7.2。
2. “选择结果不导航”只有结构性证据（repository 不含导航代码、`searchFirstPage` 只回数据），无 widget 级断言；UI 级证据属 4.2。
3. `-412` 风控、`DmSegMobileReply.state == 1`、HTTP/2 流中断、`compute()` 启动后取消仍属未验证（承接 0.2／2.5／7.3）。
4. Android 真机、全屏、PiP、SDK 36 未验证（§13.4、7.2 最终完成门禁）。
5. `AccountManager.toast` 的真实 SmartDialog 外观未验证；测试只证明“进入/不进入 toast 路径”。
6. 会话持久化写入队列、自动恢复、LRU 20 不在本轮范围（6.1／6.2）。
7. `dart format` 全量仍有 1 处既有漂移文件，未在本轮修复。

### 17.8 勾选建议与门禁结论

| 任务 | 建议 | 代码证据 | 测试证据 |
|---|---|---|---|
| 1.1 | **建议勾选** | `model.dart` 目标/来源/进度/会话/CID 判重 | `model_test.dart` 8 例 |
| 1.2 | **建议勾选** | `OffsetInput` + `DanmakuTimeline` 纯转换 | `model_test.dart` 6 例（99/100/101 ms、负时间、时长未知/已知、重复重算） |
| 2.1 | **建议勾选** | `grpc_req.dart` / `dm.dart` 可选 `CancelToken`，既有调用零改动 | `grpc_cancel_test.dart` 2 例 + `repository_test.dart` 取消识别 2 例 |
| 2.2 | **建议勾选** | `repository.dart` 解析/搜索/详情/时长回退 | `repository_test.dart` 7 例 |
| 2.3 | **建议勾选** | `segmentCountForDuration` + 滑动窗口 + 顺序批量 | `repository_test.dart` 3 例（8 段峰值 ≤3、批量顺序、未选 P 零请求） |
| 2.4 | **建议勾选（附 3.5 提交门禁说明）** | 暂存→不可变快照、末段 `-304`、零弹幕、`commitIf` | `repository_test.dart` 12 例 |
| 2.5 | **建议勾选** | 前置失败、错误隔离、取消停止未开始分段 | `repository_test.dart` 6 例（含本轮新增的 3 段在飞取消） |

**门禁结论：任务 1.1～2.5 的实现与测试门禁在本轮复跑后仍成立，无阻塞问题；本轮补上了 2.1/2.5 缺少的“默认并发窗口下取消”证据。** 本轮未修改 `tasks.md`，勾选请由用户或独立评审核对 §17 后执行；进入第 3 章前需接受 §17.6 的两条前置约定（3.5 用 `commitIf` 接真实门禁，`copyWith` 清空能力在需要时补齐）。`0.1～0.4` 的既有证据不变，Android／PiP／真机项继续按 7.2 保留“未验证”。

---

## 18. 第六轮独立复核：1.1～2.5 验收（2026-12-02）

### 18.1 复核方式与可复现结果

独立读取 `model.dart`、`repository.dart`、`grpc_req.dart`、`dm.dart`、三份测试及 `canvas_danmaku` 无关部分，并实际重跑；本轮未修改生产代码。

| 命令 | 结果 |
|---|---|
| `flutter test --no-pub test/pages/video/danmaku_merge/{model,repository,grpc_cancel}_test.dart -r expanded` | `+46: All tests passed!` |
| `flutter test --no-pub test/pages test/utils -r compact` | `+73 -2`；2 例为 `deleted_account_test.dart` 的 `GStorage.setting` 未初始化，单独复跑确认 |
| `flutter analyze --no-pub` | `38 issues`，0 error，与基线一致 |
| `flutter analyze --no-pub lib/pages/video/danmaku_merge lib/grpc/grpc_req.dart lib/grpc/dm.dart` | `No issues found!` |
| `dart format --output=none --set-exit-if-changed`（7 个相关文件） | `7 files (0 changed)` |
| `openspec validate ... --strict` | `valid` |

`git status` 仅 `M lib/grpc/dm.dart`、`M lib/grpc/grpc_req.dart` 与新增目录；`pubspec.lock`、生成的 protobuf、播放侧与 UI 文件均未改。

### 18.2 关键实现判断

- **2.1**：`cancelToken == null` 分支与改动前 `Request().post` 路径一致，`_handleResponse` 是等价抽取（`compute` 改为 `await`，async 展平后语义不变）；传 token 时先 `Request()` 初始化再直连 `Request.dio`，`RetryInterceptor` 与 `AccountManager` 拦截器仍在链上。取消只跳过 toast，真实错误仍 toast；测试证明取消请求数 1、真实错误进入 toast 路径。
- **2.3**：`while (active.length < maxConcurrentSegments ...)` 在单线程事件循环内最多 3 段在飞；`loadBatch` 逐来源 `await`；无“请求下一段探测结束”逻辑。
- **2.4**：`staging` 仅在全部必需段成功后构造不可变快照；任一失败/取消返回无 snapshot；末段 `-304` 需同时满足 `segmentIndex == totalSegments && validated && code == -304`，中间段、无 code、未验证来源均失败；零弹幕返回 ready/0。repository 不自行写 store，宿主用 `commitIf` 原子替换，符合任务“宿主原子替换”。
- **2.5**：无时长/缺 CID 零请求；网络、解析、`segmentProcessor` 异常均隔离；取消后未开始分段与后续来源不启动（新增 3 段在飞用例）。
- **1.1/1.2**：CID 判重、目标 CID 拒绝、会话 JSON 校验、坏来源跳过；偏移每次从原始 progress 重算，负值丢弃不钳零。

### 18.3 勾选决定

| 任务 | 决定 | 说明 |
|---|---|---|
| 1.1 | 勾选 | 8 例通过 |
| 1.2 | 勾选 | 6 例通过 |
| 2.1 | 勾选 | 2 例 gRPC + 2 例 repository 取消 |
| 2.2 | 勾选 | 7 例；无导航为结构性证据，UI 级留 4.2 |
| 2.3 | 勾选 | 3 例 + 新增 3 段在飞 |
| 2.4 | 勾选（附 3.5 前置） | 12 例；3.5 必须用 `commitIf` 接 generation/revision/CID |
| 2.5 | 勾选（附 3.5 前置） | 6 例；关闭/目标失效的停止由 3.5 把 token 接到生命周期 |

### 18.4 仍保留的非阻塞风险

1. `DanmakuSource.copyWith` 不能清空可选字段；3.x/6.x 需要清空标题/封面时再补 sentinel。
2. `loadSource` 对父 token 注册 `whenCancel.then` 无法注销；同一目标频繁加载会保留少量闭包，3.5 切换目标/销毁时统一取消即可，暂不构成泄漏。
3. 多 P 中某 P 缺时长而回退整视频时长时，超出该 P 实际结尾的中间段会 `-304` 而整体失败。当前是安全失败，不产出半份错误数据；更好提示留到 4.x/6.x 结合 UI 处理。
4. 2.2 的“不导航”与 2.5 的“退后台/断网无界重试”分别只有结构性和既有重试策略证据，未做 widget/真实网络断言；真实网络、toast 外观、`-412`、`state==1`、HTTP/2 中断、`compute` 后取消、Android/PiP 仍按 7.2/7.3 未验证。
5. 全量 `dart format` 仍有 1 处既有漂移（`pgc/controller.dart`），非本变更引入。

**门禁结论：1.1～2.5 通过，允许进入第 3 章；2.4/2.5 的提交与生命周期门禁必须在 3.5 闭合，未闭合前不得对外宣称多源功能可用。**



---

## 19. 任务 3.1～3.6 播放侧实现与测试（2026-12-02）

### 19.1 范围与文件

本轮只执行 tasks.md 的 **3.1～3.6**：播放侧分桶、合流读取、定向移除适配器、控制器归属与生命周期、外部来源本地重建。

- 未开始第 4 章，未新增 UI 入口/弹窗/菜单；第 4 章需要的管理面板、搜索选择、分 P 顺延仍未实现。
- 未修改 `pubspec.yaml` / `pubspec.lock`，未新增依赖，未修改生成的 protobuf，未修改 `canvas_danmaku` 及其 pub 缓存源码（只 `import` 其公开 API）。
- 未修改 `lib/plugin/pl_player/controller.dart`：本轮不需要改动它即可满足生命周期与控制器归属要求（多源控制器由 `VideoDetailController` 持有，`PlDanmaku` 只附着/分离；`PlPlayerController` 既有的 `danmakuController.clear()`（seek 与切换解析）保持原样，外部 item 随位置监听自然重发）。
- 会话持久化、自动恢复、外部点赞/举报/撤回、规则变化自动重建均不在本轮范围（属 6.x）。

实际修改文件：

| 文件 | 类型 | 内容 |
|---|---|---|
| `lib/pages/danmaku/controller.dart` | 修改 | 抽出可指定目标桶的过滤/同文计数/写桶内部路径；原生查询补 disposed 检查；注入式 `DanmakuPlaybackSettings`、`NativeDmSegmentLoader`；外部来源原始分段 + 独立 100ms 桶、段内分批让出、原子替换；当前位置合流；实现 `DanmakuPlaybackHost` |
| `lib/pages/danmaku/danmaku_model.dart` | 修改 | `VideoDanmaku` 增加可选 `sourceId`/`sourceCid`/`sourceTitle`（默认 null）与 `isExternal` |
| `lib/pages/danmaku/view.dart` | 修改 | 构造 `DanmakuPlaybackSettings`；注入屏幕控制器；附着/分离多源控制器（含 `didUpdateWidget`）；渲染时填充来源字段 |
| `lib/pages/video/danmaku_merge/controller.dart` | 新增 | `DanmakuPlaybackHost` 契约 + `DanmakuMergeController`（generation、来源 revision、目标/来源取消、`commitIf` 提交、偏移本地重建、目标时长、dispose） |
| `lib/pages/video/danmaku_merge/screen_removal.dart` | 新增 | 定向移除适配器（列表移除 / 静态轨道置空 / dispose 图像 / 一次 `updateOption`） |
| `lib/pages/video/danmaku_merge/model.dart` | 修改 | 增加 `DanmakuSourceRef` 与 `DanmakuSource.ref` |
| `lib/pages/video/controller.dart` | 修改 | 按目标创建并持有多源控制器；监听 CID 切换 generation；播放信息到达后更新目标时长；`onClose` 取消订阅并 dispose |
| `lib/pages/video/view.dart` | 修改 | 把多源控制器传给 `PlDanmaku` |
| `test/pages/danmaku/pl_danmaku_controller_test.dart` | 新增 | 3.1／3.2／3.3／3.4 接线／3.6 共 18 例 |
| `test/pages/video/danmaku_merge/screen_removal_test.dart` | 新增 | 3.4 适配器单元测试 2 例 |
| `test/pages/video/danmaku_merge/screen_removal_widget_test.dart` | 新增 | 3.4 真实 `DanmakuScreen` + 真实 `VideoDanmaku` 像素级 widget 测试 2 例 |
| `test/pages/video/danmaku_merge/merge_controller_test.dart` | 新增 | 3.5／3.6 生命周期与重建 15 例 |

`git status --short` 仅显示上述文件与既有 `M lib/grpc/dm.dart`、`M lib/grpc/grpc_req.dart`（上一轮 2.1）、`?? .workbuddy/`、`?? openspec/`、`?? lib/pages/video/danmaku_merge/`、`?? test/pages/danmaku/`、`?? test/pages/video/`。

### 19.2 任务 3.1 证据（原生回归）

实现：`handleDanmaku()` 的“过滤 → 同文计数 → 写桶”收敛为 `_DanmakuBucketSink.add()`，原生入口 `handleDanmaku()` 只按原顺序调用它；`_dmSegMap` 仍是原生唯一目标桶。

| 用例 | 断言 |
|---|---|
| `native query uses cid and one-based segment index once` | `getCurrentDanmaku` 先触发 `queryDanmaku` 并返回 null；请求为 `(cid=1001, segmentIndex=1)`；同一六分钟分段内不重复请求；响应到达后桶内可取到条目 |
| `filter, same-text count and self-send are unchanged` | 同文两条只保留首条且 `count == 2`；关键词规则与屏蔽 UID 规则各过滤一条；自己发送（`midHash == 当前账号`）既不过滤也不并入同文计数 |
| `advanced danmaku fields pass through untouched` | `mode == 7` 的两条同文弹幕不被合并，`content/color/fontsize` 原样保留 |
| `state == 1 reports the cid to the player` | `response.state == 1` 仍回调 `dmState.add(cid)` |

### 19.3 任务 3.2 证据（外部分桶）

实现要点：

- 外部 `DanmakuElem` 先 `clone()` 再改 `progress`，原始分段与 `isSelf/count` 不被原地修改；`progress < 0` 或超出已知目标时长直接丢弃（`DanmakuTimeline.resolveProgressMs`）。
- 每个来源一个 `_ExternalBucket`（原始 `SourceLoadSnapshot` + 独立 100ms 桶 + 来源引用表），构建完成后整体替换，旧偏移不累加。
- 每个原始服务端分段使用新的 `_DanmakuBucketSink`，同文计数与过滤按分段隔离，不跨来源/跨分段误判。
- 转换 + 过滤 + 写桶在同一循环内按 `elementBatchSize`（默认 2000）让出事件循环，段内也分批。

| 用例 | 断言 |
|---|---|
| `raw segments are cloned, never offset in place` | 原始 `progress/isSelf/count` 不变；桶内条目 `progress == 原始 + 500`、`isSelf` 已置位、与原始对象非同一实例；`sourceRefOf` 能取回来源身份，原生条目返回 null |
| `re-attaching the same source replaces instead of duplicating` | 同来源二次 attach 后 `externalSourceIds` 仍只有 1 个、数量不翻倍 |
| `identical text in two sources is not cross-counted` | 两个来源同文各 `count == 1` |
| `current filter rules apply to external conversion` | 关键词规则在外部转换时生效，只剩 1 条 |
| `negative and out-of-duration results are dropped` | `progress + offset < 0` 与超出目标时长均丢弃，只剩合法 1 条 |
| `a single 12000-element segment yields the event loop in-segment` | 单段 12000 条构建期间 `Timer.periodic(Duration.zero)` 至少触发 3 次（证明段内让出），最终计数 12000 |
| `offset changes rebuild from raw without accumulation` | 1000→3000 重建后旧桶消失、新桶为 `原始 + 3000`，原始 `progress` 仍为 1000 |
| `same-text counting is scoped to each server segment` | 两个原始分段中的同文条目各自 `count == 1` |

### 19.4 任务 3.3 证据（当前位置合流）

实现：`getCurrentDanmaku()` 仍按原逻辑取原生当前桶；`_external.isEmpty` 时直接返回原生桶（原返回路径，含首次读取返回 null）；有外部来源时只读各来源同一个 `progress ~/ 100` 桶，单列表直接复用、多列表才拼接。

| 用例 | 断言 |
|---|---|
| `no external source returns the native bucket object itself` | 返回的 `List` 与 `_dmSegMap` 内对象 `identical`，未发生拷贝 |
| `only the current bucket of each source is merged` | 1000ms 返回 `[原生1, 外部2]`、2000ms 只返回 `[外部3]`；连续 20 次跨桶读取后分段请求数仍为 1 |

### 19.5 任务 3.4 证据（定向移除适配器）

实现 `screen_removal.dart`：滚动/高级列表移除、静态轨道置 null、逐个 `item.dispose()`、最后以**移除前捕获的原 option** 调一次 `updateOption`；无 `clear()/pause()/resume()`，不构造改过显示字段的 option，不依赖 `lineHeight` 分支。

1. 适配器单元测试（`screen_removal_test.dart`）

| 用例 | 断言 |
|---|---|
| `removes only the matching source and repaints exactly once` | 移除 3 条（滚动/顶部/高级）；回调序列恰为 `['updateOption']`（无 clear/pause/resume）；原生与另一来源 item 保留且为同一实例；第二次移除返回 0 且不再触发重绘 |
| `native danmaku with a real VideoDanmaku is never removed` | 原生 item 的 `extra` 是真实 `VideoDanmaku(sourceId: null)`，空 sourceId 与其它 sourceId 都不会移除它 |

2. 真实 `DanmakuScreen` 像素级测试（`screen_removal_widget_test.dart`，对应 §15.5 第 5 条要求）

构造：原生、来源 A（`BV1A:111`）、来源 B（`BV1B:222`）各 4 类共 12 个 item，全部 `extra` 为真实 `VideoDanmaku`；三色区分后用 `RepaintBoundary.toImage` + `rawRgba` 逐像素统计；运行态与暂停态各执行一次。

| 断言 | 结果 |
|---|---|
| 移除前 A/B/原生三色像素均 > 0（画面可见） | 通过 |
| `removeDanmakuSourceFromScreen` 移除数 == 4（滚动/顶部/底部/高级） | 通过 |
| 被移除 4 个 item 移除前 `image != null`、移除后 `image == null`；保留 item 图像仍非空 | 通过 |
| `identical(screen.option, optionBefore)` 且 `running` 前后一致（运行态 true→true、暂停态 false→false） | 通过 |
| 集合层：A=0、B=4、原生=4；静态轨道中 A 的位置为 null、其他轨道与原 item `identical` | 通过 |
| 画面层：移除后 A 色像素为 0，B 与原生仍 > 0（立即消失，无 clear） | 通过 |
| ticker 恢复（暂停用例 `resume()`、运行用例继续 pump 50 帧）后 A 仍为 0，B/原生仍在 | 通过，排除“暂时不可见后重现” |

### 19.6 任务 3.5 证据（控制器归属与生命周期）

实现要点：

- `DanmakuMergeController` 由 `VideoDetailController` 在 `onInit` 创建并持有，`onClose` 取消 CID 订阅并 dispose；`PlDanmaku` 只在 `initState/didUpdateWidget/dispose` 附着/分离 `PlDanmakuController`，不销毁来源。
- `generation` 在目标切换与 dispose 时递增；每来源 `revision` 在重新加载时递增；目标级与来源级 `CancelToken` 通过 `_linkTokens` 串联。
- 提交必须走 `SourceLoadStore.commitIf(canCommit: isCurrent)`，`isCurrent()` 同时校验 `!_disposed && generation && target.cid && revision`；迟到的成功结果既不提交也不更新 UI。
- 原生异步查询与本地文件弹幕在 `await` 后检查 `_disposed`，迟到响应不写桶、不发 `dmState` 通知。
- 宿主 `attachPlayback` 校验 `host.danmakuCid == target.cid`，不匹配则忽略。

| 用例 | 断言 |
|---|---|
| `the target cid is rejected as a source` | 与目标同 CID 直接失败、零请求、来源列表为空 |
| `a ready source commits, attaches and keeps its offset` | 成功快照写入 store、来源状态 ready、host 收到一次 attach 且带 `offsetMs == 1000` |
| `an older refresh response cannot overwrite the newer one` | 同来源连续两次加载，新 revision 先完成后快照为 2 条；旧 revision 迟到（99 条）不覆盖、不重复 attach、revision 保持 2 |
| `a failed refresh keeps the previous playable version` | 刷新失败后 store 仍为旧快照、host 桶仍为 1 条、来源状态为 failed |
| `offset changes rebuild locally without downloading again` | `applyOffset(2000)` 后旧桶消失、新桶为 `原始+2000`，分段请求数不变 |
| `removing a source cancels the in-flight load and detaches` | 移除后来源列表空、host 收到 detach；随后完成的在飞请求不提交、不 attach |
| `20 rapid target switches never commit stale results` | 20 次“切目标 + 立即发起加载 + 再切走”，最后再切一次：generation == 21，来源为空，host 从未 attach，20 个 outcome 全部非成功，20 个 `BV$i:900+i` 快照均为空 |
| `view detach/attach rebuilds buckets without reloading (PiP)` | 分离旧宿主（等价 `pipNoDanmaku` 卸载）后来源仍保留；新宿主附着后桶被重建（1000ms 桶存在、计数 1），分段请求数不变 |
| `repeated attach (visibility/fullscreen rebuild) does not reload` | 连续两次 attach 不重复来源、不重复请求，`generation` 仍为 0（附着不算目标切换） |
| `a host with another target cid is not attached` | CID 不匹配的宿主不接收任何数据 |
| `late response after dispose is ignored` | dispose 后完成的加载不提交、不 attach，dispose 触发一次 detachAll |
| `target duration update rebuilds locally only` | 目标时长 10s 后，50s 处的条目被本地重建排除（2→1），请求数不变 |
| `clear removes every source and detaches all` | 清空后来源与快照均为空，host 收到 detachAll |

### 19.7 任务 3.6 证据（外部本地重建）

实现：`rebuildExternalSource(sourceId)` 用**已保存的原始分段**与**当前设置的规则**重新克隆/过滤/分桶并原子替换，不触碰网络；`DanmakuMergeController.rebuildLocal()` 是它对外的显式入口。加载与重建都通过 `_settings.filters()` 读取当时规则；未新增任何“规则变化自动重建原生桶”的流程。

| 用例 | 断言 |
|---|---|
| `external elements keep mode/weight/colorful for emission` | 外部分桶不改写 `mode/weight`，高级弹幕仍是 `mode == 7`，发射期仍走既有 `weight` 阈值与 `DmUtils.getPosition` 分支 |
| `rebuild re-applies filters without downloading`（host 级） | 规则改为屏蔽“广告”后重建，计数 2→1，`loader.requests` 为空 |
| `rebuildLocal applies the latest rules without downloading`（控制器级） | `rebuildLocal` 后 host 计数 2→1，请求数不变，偏移不变 |
| `rebuildLocal is a no-op before the source is ready` | 未就绪来源返回 false，不产生副作用 |

### 19.8 命令与真实结果（本轮实际运行）

```text
D:\dev\flutter\bin\flutter.bat test --no-pub test/pages/danmaku/pl_danmaku_controller_test.dart -r expanded
# 00:07 +18: All tests passed!

D:\dev\flutter\bin\flutter.bat test --no-pub test/pages/video/danmaku_merge/screen_removal_test.dart test/pages/video/danmaku_merge/screen_removal_widget_test.dart -r expanded
# 00:00 +4: All tests passed!        (单元 2 + widget 2)

D:\dev\flutter\bin\flutter.bat test --no-pub test/pages/video/danmaku_merge/merge_controller_test.dart -r expanded
# 00:07 +15: All tests passed!

D:\dev\flutter\bin\flutter.bat test --no-pub test/pages test/utils -r compact
# 00:08 +110 -2: Some tests failed.

D:\dev\flutter\bin\flutter.bat analyze --no-pub
# 38 issues found.   (0 error)

D:\dev\flutter\bin\cache\dart-sdk\bin\dart.exe format --output=none --set-exit-if-changed lib/pages/danmaku lib/pages/video test/pages/danmaku test/pages/video
# Formatted 63 files (1 changed) -> 仅既有 lib\pages\video\introduction\pgc\controller.dart
```

| 项目 | 结果 |
|---|---|
| 新增用例 | **37**（18 + 2 + 2 + 15） |
| 全量 `test/pages test/utils` | `+110 -2`：110 = 基线 27 + 上一轮 46 + 本轮 37 |
| 既有失败 | 仍是 `test/utils/accounts/deleted_account_test.dart` 2 例（`GStorage.setting` 未初始化），与本变更无关 |
| analyze | 38 issues（0 error），与 0.1 基线逐项一致；本轮文件单独 analyze 为 `No issues found!` |
| format | 本轮相关文件单独 format：`Formatted 16 files (0 changed)`；扩大范围到 `lib/pages/video` 时仅既有 `pgc/controller.dart` 漂移 |
| 依赖/生成文件 | `pubspec.yaml`、`pubspec.lock`、protobuf、`canvas_danmaku` 均未改动 |

### 19.9 本轮失败与修正（保留，不删除）

1. **测试设计错误（非生产缺陷）**：首版 3.2 用例在 `setUp` 里先创建控制器、再修改 `mergeDanmaku/isLogin`，而 `DanmakuPlaybackSettings` 是值快照，导致 `count`、`isSelf` 断言失败。改为“先配置、后创建控制器”后通过；生产代码未因此改动。
2. **测试数据错误（非生产缺陷）**：`part(durationSeconds: 600)` 实际需要 2 个六分钟分段，用例只完成第 1 段导致 30s 超时。改为 300 秒后全部通过。
3. **断言前提错误（已修正断言）**：`getCurrentDanmaku` 在分段首次读取时按原逻辑返回 null（与改动前一致），原断言“首次即返回原生桶对象”不成立；改为“先触发一次读取，再断言返回同一对象”，同时保留原行为。
4. **widget 测试编译修正**：`ConstantTween` 不是 const 构造；`DanmakuExtra` 上没有 `sourceId`（需先判 `is VideoDanmaku`）。均为测试代码问题。
5. 生产代码在本轮**没有**为让测试通过而放宽断言或降低校验；唯一一轮生产代码调整是给 `PlDanmaku` 补 `didUpdateWidget` 的宿主替换处理（复核时发现遗漏）。

### 19.10 与设计／规格的偏差登记（需在后续任务闭合）

| 偏差 | 说明 | 归属 |
|---|---|---|
| 播放侧设置改为注入 `DanmakuPlaybackSettings` | 原 `PlDanmakuController` 直接依赖 `PlPlayerController`，无法在单元测试中构造（`Pref/Hive` 需要初始化）。现以窄接口注入 `mergeDanmaku/isLogin/midHash/filters/onDisabledByUp`，生产值由 `view.dart` 从 `PlPlayerController` 读取，语义不变 | 3.1／3.2 测试可验证性；后续弹幕设置变化只需改 `view.dart` 构造处 |
| 新增 `NativeDmSegmentLoader` 注入点 | 原生分段请求改为可注入（默认仍 `DmGrpc.dmSegMobile`），用于验证 disposed 后迟到响应 | 3.1／3.5 |
| 新增 `sourceRefOf(elem)` | 3.4 要求当前屏幕 item 带真实 `sourceId`，而 `DanmakuElem` 无来源字段且禁止改 protobuf；改用“外部桶内 `HashMap.identity` 引用表 + 按桶查找”。原生条目返回 null，`getCurrentDanmaku` 签名与返回路径未变 | 3.2 字段引入 + 3.4 生效前提；6.3 只消费不重建 |
| `view.dart` 已在渲染时填充 `sourceId/sourceCid/sourceTitle` | 若不在渲染侧填充，3.4 在真实播放中无从匹配来源。此处只透传元数据，正文仍为 `e.content` 原文；屏幕弹幕列表/点击菜单的消费仍属 6.3 | 3.2 引入、3.4 依赖、6.3 收尾 |
| 目标时长接入 | `VideoDetailController` 在播放信息成功后就调用 `updateTargetDuration`；时长由未知变已知时只本地重建（§14），不重新下载 | 3.5／3.6 |
| `attachExternalSource` 会清理该来源当前屏幕 item | 设计 §5 要求“先移除或替换该来源数据桶，再处理当前屏幕”；因此刷新/改偏移后已显示条目会立即消失，seek 回去后自然重发（§9 语义） | 3.4／4.4 |

### 19.11 本轮未验证项（保留，不得当作通过）

1. **Android 真机 / PiP 未验证**：`pipNoDanmaku` 卸载重建只用“分离宿主 + 新宿主附着”的单元级模拟证明“不重复恢复、不重复下载”，未在真机执行；全屏/PiP 交替同样只有宿主级证据。
2. **弹幕显示开关**：开关只改 `AnimatedOpacity`、不重建 `PlDanmaku`，本轮以“反复 attach 不重复来源/不重复请求 + 结构上无 visibility 分支”作为证据，未做真机观察。
3. **真实网络路径未实跑**：`VideoHttp.videoIntro`、`DmGrpc.dmSegMobile`、`SearchHttp` 仍全部注入 fake；外部来源真实下载、`-412` 风控、`state == 1` 样本、HTTP/2 流中断、`compute()` 启动后取消仍未验证（承接 2.x／7.2／7.3）。
4. **`PlDanmaku` widget 级测试缺失**：该组件强依赖 `PlPlayerController`（其字段初始化即读 `Pref`），在无 Hive 环境的 `flutter test` 中无法构造；附着/分离语义改由 `DanmakuMergeController` 层测试覆盖，`PlDanmaku` 只在 analyze 与代码走查层面验证。这是本轮最大的测试盲区，建议 7.2 真机补齐。
5. **大来源性能**：只验证了单段 12000 条的段内让出与最终计数，未测 2×5000 来源同屏播放的实际帧率与内存（属 7.3）。
6. **跨平台 UI 行为**：`screenController` 只在 `DanmakuScreen.createdController` 时注入；桌面窗口尺寸变化、多窗口/PiP 双实例下屏幕控制器替换未验证。
7. `DanmakuSource.copyWith` 仍不能清空可选字段（§17.6 遗留），本轮未用到该能力。

### 19.12 勾选建议与门禁结论

| 任务 | 建议 | 代码证据 | 测试证据 |
|---|---|---|---|
| 3.1 | **建议勾选** | `_DanmakuBucketSink` 抽出、原生入口行为不变、原生查询补 `_disposed` | `pl_danmaku_controller_test.dart` 3.1 组 5 例 |
| 3.2 | **建议勾选** | `VideoDanmaku` 三个可选字段；来源原始分段 + 独立 100ms 桶；克隆/偏移/过滤/段内分批；原子替换 | 3.2 组 8 例（含 12000 条段内让出） |
| 3.3 | **建议勾选** | `getCurrentDanmaku` 无外部来源走原返回；只读当前桶 | 3.3 组 2 例 |
| 3.4 | **建议勾选** | `screen_removal.dart`：列表移除 / 轨道置空 / dispose / 一次未修改 option 重绘 | 单元 2 例 + 真实 `DanmakuScreen` 运行/暂停像素级 2 例 |
| 3.5 | **建议勾选（附真机缺口）** | `DanmakuMergeController` 归属 `VideoDetailController`；generation/revision/CID 三重门禁 + `commitIf`；目标/来源取消；dispose；原生查询 disposed 检查 | 3.5 组 13 例（含 20 次切 CID、同源连续刷新、PiP 宿主重建、迟到响应） |
| 3.6 | **建议勾选** | `rebuildExternalSource` / `rebuildLocal` 只用已存原始分段与当前规则；无自动重建流程 | 3.6 组 4 例（host 2 + 控制器 2） |

**门禁结论：任务 3.1～3.6 的实现与自动化测试门禁通过，无阻塞问题；第 3 章可在用户或独立评审核对 §19 后勾选并进入第 4 章。**

需要评审特别注意的三点：

1. §19.11 第 4 条：`PlDanmaku` 组件级（真实 `PlPlayerController` + 真实弹幕视图）无法在无 Hive 的测试环境构造，本轮以“控制器层 + 真实 `DanmakuScreen`”组合替代，**不能**据此宣称 PiP/全屏在真机通过。
2. `lib/plugin/pl_player/controller.dart` 本轮**未修改**。若评审认为“弹幕开关/PiP 生命周期”必须在该文件内补钩子，属于范围追加，请先确认后再改。
3. 本轮未修改 `tasks.md`，勾选请由用户或独立评审执行。

---

## 20. 第七轮独立复核：3.1～3.6 验收（2026-12-02）

### 20.1 复跑结果

独立读取 `controller.dart`、`view.dart`、`danmaku_model.dart`、`screen_removal.dart`、`danmaku_merge/controller.dart`、`video/controller.dart`、`video/view.dart` 及四份测试，并实际重跑；本轮未修改生产代码。

| 命令 | 结果 |
|---|---|
| 四个新增测试文件 `-r expanded` | `+37: All tests passed!` |
| `flutter test --no-pub test/pages test/utils -r compact` | `+110 -2`；2 例仍是 `deleted_account_test.dart` 的 `GStorage.setting` 未初始化，与前两轮一致 |
| `flutter analyze --no-pub` | `38 issues`，0 error |
| `flutter analyze --no-pub lib/pages/danmaku lib/pages/video/danmaku_merge lib/pages/video/controller.dart lib/pages/video/view.dart` | `No issues found!` |
| `dart format --output=none --set-exit-if-changed`（16 个相关文件） | `16 files (0 changed)` |
| `openspec validate ... --strict` | `valid` |

`git status` 未出现 `pubspec.*`、protobuf、`canvas_danmaku` 或第 4/6 章 UI 文件；`lib/plugin/pl_player/controller.dart` 未改。

### 20.2 关键实现判断

- **3.1 原生不回归**：`handleDanmaku()` 只把“过滤 → 同文计数 → 写桶”收敛到 `_DanmakuBucketSink`，原生仍写 `_dmSegMap`；`getCurrentDanmaku()` 在 `_external.isEmpty` 时返回原对象，首次读取仍返回 null。5 例覆盖请求、过滤、同文、自己发送、高级弹幕与 `state == 1`。
- **3.2 外部分桶**：外部 `DanmakuElem` 先 `clone()` 再改 `progress`，原始分段不变；每个服务端分段独立 `_DanmakuBucketSink`，同文计数不跨来源/分段；单段 12000 条按 2000 批让出事件循环，实测通过。
- **3.3 合流读取**：只读 `progress ~/ 100` 当前桶；无外部来源返回原生对象本身，外部存在时最多做列表拼接；连续 20 次跨桶读取只触发一次分段请求。
- **3.4 定向移除**：`screen_removal.dart` 移除滚动/高级、静态轨道置 null、释放 image、仅用当前未修改 option 调一次 `updateOption`；真实 `DanmakuScreen` + 真实 `VideoDanmaku` 的运行/暂停像素级测试均通过，原生 item 不被误删，ticker 恢复后不重现。
- **3.5 归属与生命周期**：`DanmakuMergeController` 由 `VideoDetailController` 持有，`PlDanmaku` 只 attach/detach；`commitIf` 同时校验 generation、目标 CID、来源 revision；20 次切 CID、同源刷新、dispose 后迟到响应都有测试。PiP 只做到“宿主级分离/重建不重载”，不是真机 PiP。
- **3.6 本地重建**：`rebuildExternalSource` / `rebuildLocal` 只用已存原始分段和当前规则，测试确认零请求；未新增“规则变化自动重建原生桶”。

### 20.3 勾选决定

| 任务 | 决定 | 依据 |
|---|---|---|
| 3.1 | 勾选 | 原生 5 例 + 返回路径代码核对 |
| 3.2 | 勾选 | 外部分桶 8 例，含 12000 条段内让出 |
| 3.3 | 勾选 | 合流读取 2 例 |
| 3.4 | 勾选 | 适配器单元 2 例 + 真实 `DanmakuScreen` 像素级 2 例 |
| 3.5 | 勾选（附 7.2 真机缺口） | 生命周期 13 例；真实 PiP/全屏/弹幕开关仍未验证 |
| 3.6 | 勾选 | 本地重建 4 例，零请求 |

### 20.4 仍保留的非阻塞风险

1. **最大盲区不变**：`PlDanmaku` 组件级受 `PlPlayerController` 的 `Pref/Hive` 初始化限制，未做 widget 级 PiP/全屏/弹幕开关测试；现有证据是宿主级 + 代码走查，不能据此宣称真机通过，按 7.2 补齐。
2. `DanmakuMergeController.attachPlayback` 对多个来源并发 `attachExternalSource`，视图重建（PiP/全屏）时会并发本地重建全部来源；来源多、单段大时可能带来瞬时 CPU/内存压力，按 7.3 做真机帧率与内存验证。
3. 同一 CID、不同 BV 的替换只在 `sources`/`store` 层按 CID 去重；`DanmakuMergeController.addSource` 用新 `sourceId` 查找旧来源，host 里旧 `sourceId` 的桶不会被主动 detach。真实 B 站 CID 通常不会跨 BV 复用，属防御性边界，建议 4.x/6.x 补一次旧 key 清理。
4. `updateTargetDuration` 没有 generation/revision 守卫；目标切换时旧目标的长时本地重建可能继续向旧宿主 attach。由于切换 CID 会重建 `PlDanmaku` 宿主，旧宿主随即销毁，当前不可见；仍建议 4.x 加 generation 检查。
5. `attachExternalSource` 刷新/改偏移会先移除该来源当前屏幕 item，新数据要到下一次位置更新才出现；暂停时新增来源不会立即显示（与原生位置监听在暂停时不入库一致）。这是设计 §5/§9 的既定语义，不是本轮失败。
6. 现有弹幕点击菜单仍用 `plPlayerController.cid` 给 **所有** `VideoDanmaku` 点赞/举报；外部条目的 `sourceCid` 尚未接入，6.4 之前若把外部条目暴露给菜单，会写错目标 CID。进入 4.x UI 前必须先加“外部条目不提供点赞/举报/撤回”的临时禁用或等待 6.4。
7. `sourceRefOf` 每次调用会新建 `DanmakuSourceRef`；当前只在当前桶逐条调用，量级可接受，7.3 性能测试时再关注。

**门禁结论：3.1～3.6 通过，允许进入第 4 章 UI；3.5 的“通过”仅指宿主级自动化与代码走查，不含 Android 真机 PiP/全屏/弹幕开关。进入 4.x 前必须先处理外部条目在现有菜单中的点赞/举报 CID 风险。**

---

## 21. 任务 4.1～4.4 视频页入口与来源管理 UI（2026-12-02）

### 21.1 范围与文件

本轮只执行 tasks.md 的 **4.1～4.4**，并先完成两项前置小修正（进入 UI 前堵住“外部条目误点赞”和“迟到结果当成功”）。

- 未开始第 5 章（有效时长顺延）与第 6 章（会话恢复、外部 CID 交互）；`tasks.md` 未改动，勾选仍由用户/独立评审判定。
- 未修改 `lib/pages/danmaku/controller.dart`、`lib/pages/video/danmaku_merge/repository.dart`、`danmaku_merge/model.dart`、`screen_removal.dart`；`danmaku_merge/controller.dart` 只改了一处（见 21.3）。
- 未修改 `canvas_danmaku`、`pubspec.yaml`/`pubspec.lock`、任何生成 protobuf、`lib/plugin/pl_player/controller.dart`。

| 文件 | 类型 | 内容 |
|---|---|---|
| `lib/pages/video/danmaku_merge/view.dart` | 新增 | `DanmakuMergePanel` 双视图面板、`DanmakuMergeMenuEntry` 入口、`showDanmakuMergePanel` 响应式 launcher、逐来源偏移编辑器、`DanmakuSourcesChanged` 会话 seam |
| `lib/pages/video/widgets/header_control.dart` | 修改 | 更多菜单（`showSettingSheet`）插入多源弹幕入口，本地文件/无控制器时不显示 |
| `lib/plugin/pl_player/view/view.dart` | 修改 | 外部条目隐藏点赞/举报/撤回；把操作区抽成可测试的 `VideoDanmakuActions`；浮层宽度改用同一操作计数 |
| `lib/pages/video/danmaku_merge/controller.dart` | 修改 | `addSource` 迟到结果改为返回 `cancelled`（代替原 outcome） |
| `test/plugin/pl_player/video_danmaku_actions_test.dart` | 新增 | 前置修正 1 的 widget/单元测试 7 例 |
| `test/pages/video/danmaku_merge/panel_test.dart` | 新增 | 4.1／4.2／4.3 共 14 例 |
| `test/pages/video/danmaku_merge/panel_management_test.dart` | 新增 | 4.4 集成 3 例（两个外部来源 + 真实 `PlDanmakuController` 原生数据） |
| `test/pages/video/danmaku_merge/panel_harness.dart` | 新增 | 共用夹具（文件名不含 `_test`，不会被当作测试执行） |
| `test/pages/video/danmaku_merge/merge_controller_test.dart` | 修改 | 前置修正 2 的单测 +2 例（原 15 例不变） |

`git status --short`：`?? test/plugin/` 为本轮新增（`test/pages/video/`、`lib/pages/video/danmaku_merge/` 本就是未跟踪目录，`controller.dart` 因此不在 `M` 列表里）；`M` 中本轮新增的条目是 `lib/pages/video/widgets/header_control.dart` 与 `lib/plugin/pl_player/view/view.dart`。

### 21.2 前置修正 1：外部来源条目不出现点赞/举报/撤回

实现：`VideoDanmaku.isExternal`（`sourceId != null`）为真时，`VideoDanmakuActions` 只渲染“复制”，以及可解析时间时的跳转；点赞、点赞数、撤回/举报一律不构建。浮层宽度改用 `VideoDanmakuActions.itemCount()`，避免宽度与实际操作数不一致。

抽出的原因：真实 `PLVideoPlayer` 依赖 `PlPlayerController` 的 `Pref/Hive` 初始化，无法在 `flutter test` 中构造；不抽出就只能用“模型层谓词”间接证明可见性。

| 用例 | 断言 |
|---|---|
| `an external item only offers copy` | 外部条目（`selfSend: true`、`like: 9`）只有复制图标；点赞/点赞实心/撤回/举报图标均为 0；点赞数文本 `9` 不出现 |
| `an external item keeps the time-jump action` | 外部 + 可解析时间：复制 + 跳转共 2 项，仍无举报/点赞 |
| `tapping copy never triggers the hidden write actions` | 点击复制只触发复制回调，点赞/举报/撤回回调均为 0 |
| `own native item keeps like + copy + recall` | 原生自己发送：点赞 + 复制 + 撤回，无举报，点赞数显示 |
| `other people native item keeps like + copy + report` | 原生他人：点赞 + 复制 + 举报，无撤回 |
| `liked native item uses the solid icon` | 已点赞用实心图标 |
| `external items take one slot and native items take three` | `itemCount`：外部 1／2（含跳转），原生 3／4 |

原生条目行为不变由后 4 例覆盖；写接口在任何一例中都没有被调用。

### 21.3 前置修正 2：迟到结果返回 `cancelled`

`DanmakuMergeController.addSource` 在 `isCurrent()` 为假时改为返回
`SourceLoadOutcome.cancelled(progress.copyWith(status: cancelled, error: '已取消'))`。
原实现把旧结果原样返回，调用方会把“已被新任务/新目标取代”的结果当成成功。

| 用例（`merge_controller_test.dart`） | 断言 |
|---|---|
| `a stale refresh result is reported as cancelled and never committed` | 新 revision 先完成并提交（1 条、1 次 attach）；旧 revision 迟到（2 条）返回 `cancelled == true`、`success == false`、`isFailure == false`、`progress.status == cancelled`；快照仍为 1 条、attach 次数仍为 1、来源状态仍 ready |
| `a result arriving after the target switched is cancelled` | 切目标后完成的请求返回 `cancelled`，来源列表为空、host 从未 attach |

既有 15 例未修改断言，全部仍通过（`removing a source...` 与 `20 rapid target switches...` 只断言 `success == false`，与 `cancelled` 兼容）。

### 21.4 任务 4.1 证据（入口与响应式面板）

实现：

- 入口放在视频页更多菜单 `showSettingSheet()` 内，紧跟“离线缓存”；`DanmakuMergeMenuEntry.isAvailable = !isFileSource && controller != null`，本地文件（`_initDanmakuMerge` 直接 return，控制器为 null）与直播都没有入口，也不会创建任务。
- 面板经 `PageUtils.showVideoBottomSheet(context, maxWidth: 512)` 打开，与下载/设置面板同一约束：竖屏贴底（0.7 高）、横屏贴右（0.5 宽）、桌面最大 512；深色视频页通过 `theme` 参数沿用面板主题。
- 面板自身不依赖 `PlPlayerController`，可独立构造，`TabBar` 双视图（添加来源 / 已合并）。

| 用例 | 断言 |
|---|---|
| `the menu entry exists for online targets only` | 在线（`isFileSource: false` + 控制器）出现“多源弹幕”且可点击；`isFileSource: true` 不出现；控制器为 null 不出现 |
| `availability predicate matches the spec` | 三种组合下 `isAvailable` 分别为 true/false/false |
| `the panel lays out at portrait size`（400×860） | 标题、输入框、两个 Tab 可见；切到“已合并”显示空状态；`takeException()` 为 null（无溢出） |
| `the panel lays out at landscape size`（820×400） | 同上 |
| `the panel lays out at desktop size`（1280×800） | 同上 |

“在线可进入”的判定用入口 widget 而不是真实视频页：真实视频页需要 `PlPlayerController`（`Pref/Hive`），无法在测试环境构造。菜单是否真的被插入 `showSettingSheet` 只做了代码走查（`header_control.dart` 中 `if (!isFileSource)` 与 `离屏缓存` 同级）。

### 21.5 任务 4.2 证据（输入、搜索、详情、分 P 勾选）

| 用例 | 断言 |
|---|---|
| `a full link resolves authoritative detail without downloads` | 完整链接 → `videoIntro` 被调用 1 次（`details.calls == [bvid]`），关键词搜索 0 次；展示标题、`共 1 个分 P`、`B 站片长`；分段请求 0 次；来源列表为空 |
| `an av number is resolved as a direct source` | `av1` 走直解（`search.keywords` 为空）而非搜索 |
| `keyword results become sources only after explicit selection` | 搜索后展示两条结果，未选择时 `details.calls` 为空、来源为空；点击“合并”提示“请先选择要合并的分 P”且分段请求为 0；点第一条的“选择”后取详情（仍 0 次分段请求）；`NavigatorObserver` 的 push 次数不变（不导航） |
| `only checked parts of a multi-part source are merged` | 三分 P 只勾 P3 → 分段请求仅有 `cid 203`、来源 1 个、host 只 attach `bvid:203` |
| `the target cid cannot be added as a source` | 来源唯一分 P 与目标同 CID 时显示“与当前视频相同，无需合并”、复选框禁用、确认后提示未选择、请求与来源均为 0 |

### 21.6 任务 4.3 证据（逐来源偏移、批量进度、状态与错误）

| 用例 | 断言 |
|---|---|
| `progress text matches the real segment count` | 700 秒 → 2 分段：加载中显示 `0/2 分段`（真实请求数 2）；两段完成后 `已就绪` + `2/2 分段` + `2 条`；`progress.loadedSegments/totalSegments == 2/2` |
| `mixed success and failure apply independently` | 顺序请求 201→202；201 完成后批量进度显示 `正在加载 1/2 个来源`；202 失败后来源 2 条（1 ready / 1 failed），成功项已 attach，界面出现 `加载失败`、错误文案与 `1 个失败` 汇总 |
| `a failed source can be retried and removed` | 失败项“重试”重新发起同 CID 请求，成功后 attach；随后“移除”后来源为空且 host 收到 detach |
| `closing the panel stops UI updates from late callbacks` | 请求未返回即销毁面板；迟到结果不再触发 `setState`（`takeException()` 为 null），数据侧仍提交并 attach，`onSourcesChanged` 仍被调用 |

逐来源偏移：添加视图每个已勾选分 P 有“提前/推迟 + 秒”输入，合并时作为 `offsetMs` 传入；已合并视图的偏移编辑走 300ms 去抖后 `applyOffset`（只重建该来源，不下载）。偏移方向切换的独立用例放在 4.4（见 21.7）。

### 21.7 任务 4.4 证据（已合并视图与集成）

集成方式：真实 `PlDanmakuController` 作宿主（注入 fake 原生分段加载器）先载入 1 条原生弹幕，再用 `DanmakuMergeController.addSource` 加入两个外部来源（A=2 条、B=1 条），然后通过面板 UI 做管理操作。

| 用例 | 断言 |
|---|---|
| `two external sources plus native data stay isolated` | 汇总 `已合并 2 个来源 · 3 条弹幕`，两张来源卡在位；改 A 偏移为推迟 5 秒后：A 旧桶消失、新桶 `原始+5000`，**B 的桶仍是同一实例**、B 计数不变，原生计数与原生桶（`identical`）不变，`positionMs/paused/pauseCalls/seekCalls` 不变；`onSourcesChanged` 被触发且最后一份只含元数据（无 `rawSegments`/`elems`/`content`）；移除 B 后只剩 A、B 计数 0；关闭并重开面板后分段请求数不变（不重复下载）；清空需二次确认，确认后来源与外部桶全空、原生桶仍是同一实例、播放状态不变、视图回到空状态 |
| `cancelling the clear dialog keeps every source` | 取消后来源 2 个、A/B/原生计数不变 |
| `renaming the offset direction only affects that source` | 推迟 5 秒 → 提前 5 秒后 A 的条目因落负被排除（计数 0），B 与原生不变 |

“播放位置和暂停状态不变”的证据强度：面板不持有播放器对象，只能通过 `DanmakuPlaybackHost` 影响数据；用例中的 `_PlayerState`（位置 42000ms、暂停中）没有任何代码路径可改，并逐操作断言未变。**这不是真机 PiP/全屏验证。**

### 21.8 命令与真实结果（本轮实际运行）

```text
D:/dev/flutter/bin/flutter.bat test --no-pub test/plugin/pl_player/video_danmaku_actions_test.dart -r expanded
# 00:08 +7: All tests passed!

D:/dev/flutter/bin/flutter.bat test --no-pub test/pages/video/danmaku_merge/panel_test.dart -r expanded
# 00:10 +14: All tests passed!

D:/dev/flutter/bin/flutter.bat test --no-pub test/pages/video/danmaku_merge/panel_management_test.dart -r expanded
# 00:08 +3: All tests passed!

D:/dev/flutter/bin/flutter.bat test --no-pub test/pages/video/danmaku_merge/merge_controller_test.dart -r expanded
# 00:06 +17: All tests passed!

D:/dev/flutter/bin/flutter.bat test --no-pub test/pages test/utils test/plugin -r compact
# 00:11 +136 -2: Some tests failed.

D:/dev/flutter/bin/flutter.bat analyze --no-pub
# 38 issues found.  (0 error；与 0.1 基线逐项一致)

D:/dev/flutter/bin/flutter.bat analyze --no-pub lib/pages/video/danmaku_merge lib/pages/video/widgets/header_control.dart lib/plugin/pl_player/view/view.dart
# No issues found!

D:/dev/flutter/bin/cache/dart-sdk/bin/dart.exe format --output=none --set-exit-if-changed lib/pages/video/danmaku_merge lib/pages/video/widgets/header_control.dart lib/plugin/pl_player/view/view.dart test/pages/video/danmaku_merge test/plugin/pl_player
# Formatted 17 files (0 changed)

openspec validate add-multi-source-danmaku --type change --strict --no-interactive
# Change 'add-multi-source-danmaku' is valid
```

| 项目 | 结果 |
|---|---|
| 本轮新增用例 | **26**（7 + 14 + 3 + 2） |
| 全量 `test/pages test/utils test/plugin` | `+136 -2`：136 = 前几轮累计 110（基线 27 + 1.x～3.x 的 83）+ 本轮 26 |
| 既有失败 | 仍是 `test/utils/accounts/deleted_account_test.dart` 2 例（`GStorage.setting` 未初始化），与本变更无关 |
| analyze | 38 issues（0 error），与基线一致；本轮文件单独 analyze 为 `No issues found!` |
| format | 17 个相关文件 `0 changed` |
| 依赖/生成文件 | `pubspec.*`、protobuf、`canvas_danmaku` 均未改动 |

### 21.9 本轮失败与修正（保留，不删除）

1. **面板测试首版把目标 CID 当成可选来源**：`_loadDetail` 对单分 P 来源默认勾选，未排除“来源分 P 的 CID == 目标 CID”，导致 `the target cid cannot be added as a source` 用例拿到“当前视频无需重复合并”而不是“请先选择”。修法：默认勾选与 `_togglePart`/`_mergeSelected` 都显式排除目标 CID（本地约束，不依赖服务端）。
2. **进度用例数据错误（非生产缺陷）**：首版用 `completeAll` 把同一批 2 条弹幕同时塞进 2 个分段，实际计数是 4，断言 `2 条` 失败。改为每段各 1 条后通过。
3. **真实宿主没有 `detached`/`detachAllCount` 记录**：4.4 首版照抄 `_FakeHost` 的字段导致编译失败；改为断言 `externalSourceIds` / `externalDanmakuCount` 这类真实可观察状态。
4. **analyze 新增 6 条告警**（未用 import、`_PlayerState` 可选参数从未传入、`cascade_invocations`）：全部在测试代码，已修；修复后全量回到 38。
5. **浮层收起时机的偏差（已回退）**：抽出操作区时首版把 `onTap` 改成同步、立即收起浮层，等于改变了“等写请求返回再收起”的既有行为。已改回 `Future<void>? Function()` + `await`，与改动前一致。

### 21.10 与设计/规格的偏差与 seam 登记

| 偏差／取舍 | 说明 | 归属 |
|---|---|---|
| 面板不依赖 `PlPlayerController` | 整个面板只吃 `DanmakuMergeController` + 可注入 `DanmakuMergeRepository`，因此能独立做 widget 测试；视频页只负责打开和主题 | 4.1 可测试性 |
| 抽出 `VideoDanmakuActions` | 真实播放器视图无法在测试中构造，只能把“操作集合”独立出来断言可见性 | 前置修正 1 的测试前提；6.4 会在这里接回 `sourceCid` |
| 批量合并在面板里逐条调用 `addSource` | `addBatch` 是顺序 await 且中途不通知，界面拿不到逐来源进度；面板循环调用同一公开接口 `addSource` 以获得“加载中→就绪/失败”的逐项状态。`addBatch` 本身未改 | 4.3 |
| 会话 seam 只有 `DanmakuSourcesChanged` | 面板在每次来源集合变化后回调一次，只传元数据；**不写任何存储**。视频页目前传入 null，真正写入（版本化、逐条校验、应用级写入队列、LRU）属 6.1 | **6.1 前置**（按本轮指令只留 seam） |
| 面板内不缓存 `SourcePartInfo` 到磁盘 | 重试优先用本会话内的 `_knownParts`，否则用 `DanmakuSource` 元数据重建且 `validated: false`（不再把“末段 -304 视为空段”） | 4.3 重试 |
| 偏移单位只支持“秒” | 普通偏移输入为整数秒 + 提前/推迟；`mm:ss` 偏移属于 5.1 的有效时长文本解析，不在本轮 | 4.3 |

### 21.11 本轮未验证项与已知限制（保留，不得当作通过）

1. **真机未验证**：Android/Windows 真机上的面板外观、横竖屏切换（尤其全屏/PiP 中打开面板）、深色视频页主题、桌面窗口拖拽均未执行；只有 3 种尺寸的 widget 布局测试。
2. **真实网络未跑**：`SearchHttp.searchByType`、`VideoHttp.videoIntro`、`DmGrpc.dmSegMobile` 仍全部注入 fake；真实搜索首屏、`-412` 风控、受限视频未验证（承接 2.x／7.2）。
3. **真实 UGC/PGC 目标未打开过入口**：入口只在 `header_control` 内插入并靠 analyze + 代码走查，未在真机点击。`DanmakuMergeMenuEntry` 单测覆盖的是判定与渲染，不是“真的插进了更多菜单”。
4. **单来源内部分段进度不流式**：`DanmakuLoadProgress.loadedSegments` 只在整来源提交后变化，所以加载中固定显示 `0/N 分段`。要显示“第 2/3 段”需要 repository 暴露进度回调（该文件归核心模型，本轮不动）——若评审认为这是 4.3 的必需要求，请先批准 interface 变更。
5. **面板打开期间切分 P 无 UI 失效提示**：切换分 P 后 `switchTarget` 会清空来源、generation 递增，旧操作不会跨目标提交（3.5 已验证），但已打开的面板不会主动提示或关闭；属生命周期细化，建议 6.2 一起处理。
6. **`initialKeyword` 未接线**：`DanmakuMergePanel` 支持预填关键词，视频页当前没有传入（设计只要求“可预填、由用户主动搜索”）。
7. **重试对“非本会话添加”的来源**：按元数据重建 `SourcePartInfo` 且 `validated: false`，只有 6.2 恢复场景才会走到；该路径本轮无真实来源可用，未做端到端验证。

### 21.12 勾选建议与门禁结论

| 任务 | 建议 | 代码证据 | 测试证据 |
|---|---|---|---|
| 4.1 | **建议勾选（附真机缺口）** | `DanmakuMergeMenuEntry` + `showSettingSheet` 接入；`showDanmakuMergePanel` 复用 `showVideoBottomSheet`；本地文件/无控制器无入口 | 入口可见性 2 例 + 三种尺寸布局 3 例 |
| 4.2 | **建议勾选** | 链接/BV/av 直解、关键词首屏、选择后取详情展开分 P、多分 P 勾选、未选择提示 | 5 例（含“不导航”“仅展开不下载正文”“空选择零请求”） |
| 4.3 | **建议勾选（附进度流式限制）** | 逐来源偏移（合并前/合并后两条路径，合并后 300ms 去抖）、逐来源状态与错误、重试/移除、关闭后不更新 UI | 4 例（进度文本 0/2→2/2、混合成功失败、重试与移除、关闭面板迟到回调） |
| 4.4 | **建议勾选（附 6.1 前置说明）** | 已合并视图数量/偏移/移除/清空（二次确认）、`DanmakuSourcesChanged` seam | 3 例，含真实 `PlDanmakuController` + 原生桶实例不变 + 播放位置/暂停态不变 + 重开不重复下载 |

**门禁结论：4.1～4.4 的自动化与 widget 门禁通过，无阻塞问题；两项前置修正（外部条目隐藏点赞/举报/撤回、迟到结果返回 `cancelled`）均已落地并有测试。允许进入第 5 章。**

需要评审特别注意：

1. 4.3 的“进度文本与实际分段一致”只保证“文本 == `loadedSegments/totalSegments` 且与实际分段数一致”，**不是**分段级实时进度（21.11 第 4 条）。
2. 4.4 的“持久化同步触发”本轮只是 seam 被调用（且只带元数据），真正写入属 6.1；不要把 4.4 的通过理解为“恢复能力已具备”。
3. 本轮所有“播放不中断”的证据都是结构性的（面板拿不到播放器）+ host 调用记录 + 假播放状态，**没有**真机暂停/seek/倍速/全屏/PiP 观察。

---

## 22. 第八轮独立复核：4.1～4.4 验收与勾选（2026-12-02）

### 22.1 复核方式

- 只读复核 4.x 的实现与测试：`lib/pages/video/danmaku_merge/view.dart`、`lib/pages/video/widgets/header_control.dart`、`lib/plugin/pl_player/view/view.dart`、`lib/pages/video/danmaku_merge/controller.dart`，以及 `panel_test.dart`、`panel_management_test.dart`、`panel_harness.dart`、`video_danmaku_actions_test.dart`、`merge_controller_test.dart`。
- 不采用实现模型自报结果；在 Windows 主机上重新运行下列命令。当前沙箱 PATH 不含系统目录与 Git，执行前仅把 `C:\Windows\System32`、`C:\Windows`、`C:\Program Files\Git\cmd` 加回 PATH，未改仓库环境。
- 本轮复核**未修改生产代码**，只更新本节、`tasks.md` 勾选、`design.md` 与 `EXECUTION_GUIDE.md` 的阶段状态。

### 22.2 复跑命令与真实结果

```text
flutter test --no-pub test/plugin/pl_player/video_danmaku_actions_test.dart \
  test/pages/video/danmaku_merge/panel_test.dart \
  test/pages/video/danmaku_merge/panel_management_test.dart \
  test/pages/video/danmaku_merge/merge_controller_test.dart -r expanded
# 00:02 +41: All tests passed!（7 + 14 + 3 + 17）

flutter test --no-pub test/pages test/utils test/plugin -r compact
# 00:10 +136 -2: Some tests failed.

flutter analyze --no-pub
# 38 issues found.（0 error；与既有基线一致）

flutter analyze --no-pub lib/pages/video/danmaku_merge \
  lib/pages/video/widgets/header_control.dart lib/plugin/pl_player/view/view.dart
# No issues found!

dart format --output=none --set-exit-if-changed \
  lib/pages/video/danmaku_merge lib/pages/video/widgets/header_control.dart \
  lib/plugin/pl_player/view/view.dart test/pages/video/danmaku_merge test/plugin/pl_player
# Formatted 17 files (0 changed)

openspec validate add-multi-source-danmaku --type change --strict --no-interactive
# Change 'add-multi-source-danmaku' is valid
```

| 项目 | 复核结果 |
|---|---|
| 4.x 相关 4 个测试文件 | **41 例全部通过**（7 + 14 + 3 + 17），与 §21 报告一致 |
| 全量 `test/pages test/utils test/plugin` | **+136 -2**，与 §21 报告一致；`-2` 仍是既有 `deleted_account_test.dart` 的 `GStorage.setting` 未初始化 |
| 静态分析 | 38 issues / **0 error**；本轮 3 个 UI 路径单独分析 `No issues found!` |
| 格式 | 17 个相关文件 **0 changed** |
| OpenSpec | strict valid |
| 依赖/生成物 | `git status` 未见 `pubspec.*`、protobuf 或 `canvas_danmaku` 改动；新增仍是 `danmaku_merge/view.dart` 与对应测试 |

### 22.3 逐任务复核结论

| 任务 | 独立结论 | 复核依据与保留项 |
|---|---|---|
| 4.1 | **通过（附真机入口缺口）** | 入口可见性 2 例、三种尺寸布局 3 例通过；`header_control.dart` 的 `showSettingSheet()` 插入位置与“离线缓存”同级，代码走查成立。未在真机点击真实视频页菜单，留 7.2。 |
| 4.2 | **通过** | 完整链接/AV 直解、关键词首获结果后不自动取详情、点击选择才取详情、只勾 P3 只请求 `cid 203`、`NavigatorObserver` push 数不变、空选择提示与零请求，共 5 例。未把“关键词分页/排序”纳入首版。 |
| 4.3 | **通过（附进度与生命周期限制）** | `0/2 → 2/2` 分段文本、混合成功/失败独立生效、失败重试/移除、关闭面板后迟到回调不 `setState`，共 4 例。进度仍是来源级提交后更新，不是分段级实时流（21.11 第 4 条）；批量循环跨目标续跑登记为 6.2 前置（22.4 第 1 条）。 |
| 4.4 | **通过（附 6.1/7.2 说明）** | 真实 `PlDanmakuController` + 原生桶 + 两来源：改 A 偏移时 B 桶 `identical`、原生计数/桶不变；移除 B 只影响 B；清空二次确认、重开不重复下载；播放位置/暂停态/暂停与 seek 调用数不变，共 3 例。持久化仅是 `DanmakuSourcesChanged` seam 被调用，真正写入属 6.1；“播放不中断”仍是结构性证据，非真机 PiP/全屏。 |

### 22.4 代码走查新增发现（不改变 4.x 的 UI 验收，但必须登记）

1. **批量合并跨目标续跑（需在 6.2 前修）**：`_mergeSelected` 只在循环开头检查 `_controller.isDisposed`；面板关闭后循环继续，若此时 `switchTarget` 切了 CID，下一次 `addSource(part)` 会以**新 generation** 发起，旧分 P 可能被加入新目标。这个路径不受“旧请求 generation 门禁”保护，因为它是切目标之后才开始的新请求。当前 4.3 用例只覆盖单来源关闭面板，未覆盖“多来源批量中切目标”；6.2 应加目标 CID 捕获/中止与对应测试，7.3 再验证无跨视频弹幕。
2. **`_batchDone` 不计 `cancelled`**：`success/failed` 之外的结果不推进批量计数；目标切换导致取消时，进度文本可能停在中间值。与第 1 条同属 6.2 生命周期细化。
3. **`_confirmClear` 未取消 `_offsetTimers`**：清空前 300ms 内输入的偏移定时器仍会触发一次 `applyOffset`（源已不存在，返回 false）；无数据后果，但应在清空时清理。
4. **面板不订阅 `sources`**：`_buildMergedView` 直接读 `_controller.sources`，自身操作靠 `_refreshUi()`；6.2 自动恢复或外部来源变化时，面板打开期间不会自动重建列表。已由 §21.11 第 5 条登记，6.2 处理。
5. **`_OffsetEditor` 亚秒截断**：`offsetMs.abs() ~/ 1000` 会把 1500ms 显示成 1 秒；当前普通 UI 只支持整数秒，5.x 写入非整秒前必须修显示/回填。
6. **`DanmakuSourcesChanged` 生产端仍为 null**：4.4 只证明 seam 可被调用且序列化不含正文；“来源变化自动持久化”尚未接线，属 6.1。
7. **入口未判 `isDisposed`**：页面关闭瞬间 `DanmakuMergeMenuEntry.isAvailable` 仍可能为 true；低风险，6.2 一并收紧。

### 22.5 勾选与门禁

- `tasks.md` 的 **4.1、4.2、4.3、4.4 已勾选**。勾选含义是“4.x 的代码/自动化/widget 门禁通过”，不包含 22.4 第 1 条的跨目标批量续跑、6.1 的真实持久化、7.2 的真机入口/PiP/全屏。
- **4.x 门禁通过，允许进入任务 5.1～5.4（多分 P 有效时长顺延）。**
- 进入 6.2 前必须先处理 22.4 第 1、2、3 条；7.3 必须验证“切目标后无跨视频弹幕”。4.1 的真机菜单点击、4.4 的真机播放不中断仍按 7.2 保留为未验证项。
- 本轮没有把任何未验证项写成已通过；§21 的历史限制继续有效，§22 只补充独立复核结论。

---

## 23. 第九轮独立复核：4.x 复跑与 4.5 升级（2026-12-02）

### 23.1 复跑结果

| 命令 | 结果 |
|---|---|
| 4.x 四个测试文件（actions 7 + panel 14 + management 3 + merge 17） | `+41: All tests passed!` |
| `flutter test --no-pub test/pages test/utils test/plugin -r compact` | `+136 -2`；2 例仍是既有 `deleted_account_test.dart` |
| `flutter analyze --no-pub` 三个 UI 路径 | `No issues found!` |
| 17 个相关文件 `dart format` | `0 changed` |
| `openspec validate ... --strict` | `valid` |

`git status` 未见 `pubspec.*`、protobuf、`canvas_danmaku` 改动；4.x 的 41 例与 §22 记录一致。

### 23.2 跨目标批量问题已确认，不是理论风险

`_mergeSelected` 只在每轮开头检查 `_controller.isDisposed`，**没有捕获 generation 或目标 CID**；循环里的 `addSource(part)` 读的是控制器**当前**的 `_target` 与 `_generation`。因此“批量进行中切 CID”后，旧分 P 会作为新 generation 下的全新请求发起，`isCurrent()` 会通过，旧分 P 被加入新目标。`_retry` 有同样缺口。

现有 4.x 测试没有任何 `switchTarget` 调用，41 例不覆盖这条路径；§22.4 第 1 条是真实缺陷，不是理论边界。

影响：用户在批量合并多个分 P 时切到另一 P/另一视频，旧分 P 的弹幕会出现在新目标下，形成跨视频污染；这比 5.x 的顺延显示错误更严重。

### 23.3 处置决定

- 4.1～4.4 仍保持勾选：它们的 UI/自动化范围没有失败，缺陷属于批量生命周期补丁。
- 新增 **4.5**（见 `tasks.md`，未勾选）：捕获 generation/目标 CID 守卫 `_mergeSelected` 与 `_retry`，`_batchDone` 计入 cancelled，`_confirmClear` 取消偏移定时器，并补“批量中切 CID”测试。
- **建议先完成 4.5 再开始 5.1～5.4**。5.x 正好是多分 P 切换场景，先修可避免在顺延功能联调时把跨目标污染误判为顺延问题；若用户坚持先 5.x，4.5 也不得晚于 6.2。
- 7.3 仍需在真机验证“切目标后无跨视频弹幕”。

### 23.4 其余已知项

§22.4 第 2～7 条（`_batchDone`、清空时定时器、面板不订阅 `sources`、亚秒截断、`DanmakuSourcesChanged` 生产端为 null、入口未判 disposed）继续有效；4.5 只闭合前三条中与批量/清空直接相关的部分，其余留 6.1/6.2。真机入口、PiP/全屏、真实网络仍未验证。

**门禁结论：4.x UI 验收成立，但 4.5 未完成前不进入 5.x；4.5 通过后再放行 5.1～5.4。**

---

## 24. 任务 4.5 批量合并跨目标修复（2026-12-02）

### 24.1 背景与范围

§23.2 已确认：`_mergeSelected` 只在每轮开头判断 `_controller.isDisposed`，循环里的 `addSource(part)` 读的是控制器**当前**的 `_target/_generation`，因此“批量进行中切 CID”会让旧分 P 作为新 generation 的全新请求发起，`isCurrent()` 通过并被写入新目标。`_retry` 有同样缺口。

本轮只做 4.5，不改播放核心（`pages/danmaku/**`、`danmaku_merge/controller.dart`、`repository.dart` 均未改动）、不碰 `pubspec.*`/protobuf/`canvas_danmaku`、不提前做第 5/6 章。

实际修改文件：

| 文件 | 类型 | 内容 |
|---|---|---|
| `lib/pages/video/danmaku_merge/view.dart` | 修改 | 目标绑定（`_boundGeneration`/`_boundTargetCid`/`_isTargetBound`）、`_mergeSelected` 逐轮守卫与中止提示、`_retry` 守卫、`_batchDone` 计入 cancelled、`_confirmClear` 取消偏移定时器、已合并空状态显示中止提示 |
| `test/pages/video/danmaku_merge/panel_test.dart` | 修改 | 新增 `4.5 batch target guard` 组 4 例 |
| `test/pages/video/danmaku_merge/panel_management_test.dart` | 修改 | 新增“清空后旧偏移定时器不得污染重新加入的来源”1 例 |

`panel_harness.dart` 无需改动（已有 `switchTarget` 所需的控制器与 `SegmentServer`）。

### 24.2 代码差异说明

1. **目标绑定**：`initState` 记录 `_boundGeneration`/`_boundTargetCid`；`_isTargetBound` 同时校验未销毁、generation 与 CID。面板属于打开时的目标，切 P/切视频后这份 UI 不再发起任何加载。
2. **`_mergeSelected`**：函数开头捕获 `generation` 与 `targetCid`，`isSameTarget()` 每轮 `addSource` 前校验；不满足即 `stopped = true; break;`，**不发起后续请求**。若在最后一个来源在飞时才切目标，循环结束后再补一次判断并标记 `stopped`。启动时若发现已切目标（`!_isTargetBound`），直接以“目标已切换，请重新打开多源弹幕”返回，一个请求都不发。
3. **中止提示**：`stopped` 时 `_mergeHint = '目标已切换，批量已停止'`；由于切目标后 `switchTarget` 会清空来源列表，已合并视图进入空状态，所以空状态也渲染该提示（同一 `dm-merge-hint` key），否则用户根本看不到。
4. **`_retry`**：先捕获 `generation/targetCid` 并校验 `_isTargetBound`，目标已变直接返回，不调用 `addSource`。
5. **`_batchDone`**：改为 `success + failed + cancelled`，取消也属于“已处理”，进度不再停在中途；批量汇总文案改为组合式（`已合并 N 个来源` / `M 个失败，可重试或移除` / `K 个已取消`）。
6. **`_confirmClear`**：在 `clearSources()` 前取消并清空 `_offsetTimers`。
7. **不使用 `mounted` 中止**：循环只以目标/generation 为中止条件；`_refreshUi` 在未挂载时天然 no-op，`_emitSources` 继续执行，因此面板关闭后同目标批量仍会在后台跑完。

### 24.3 新增测试与断言

`panel_test.dart` → `4.5 batch target guard`：

| 用例 | 断言 |
|---|---|
| `switching the target mid batch stops further requests` | 2 个分 P 的批量，第一段请求在飞时 `switchTarget(cid:999)`，再放行该请求：`segments.cids == [201]`（202 从未发起）、`controller.sources` 为空、`snapshotOf('BV1GJ411x7h7:201') == null`（无跨目标快照）、`host.attached` 为空（旧分 P 未附着）、界面出现“目标已切换，批量已停止”、无异常 |
| `a batch started on a stale panel does not fire at all` | 先正常完成 2 个分 P，再切目标；回到添加视图再次点“合并”：分段请求数不变、提示“目标已切换，请重新打开多源弹幕”、来源为空 |
| `retry after a target switch requests nothing` | 单来源失败后切目标，旧卡片仍在屏上时点“重试”：请求数不变、来源为空、host 未 attach |
| `closing the panel keeps the batch running on the same target` | 批量启动后立刻销毁面板：第二个分 P 仍被请求、两个来源都 ready、host 依次 attach 两个来源（证明不是用 `mounted` 粗暴中止） |

`panel_management_test.dart`：

| 用例 | 断言 |
|---|---|
| `a stale offset timer cannot touch a source re-added after clear` | 偏移输入排队 300ms 定时器 → 200ms 时清空并确认 → 立刻重新加入同一 CID（偏移 0）→ 越过 300ms：`offsetMs` 仍为 0、`externalBucketAt(A,1000)` 存在、`externalBucketAt(A,8000)` 为 null |

既有 `4.3 ... closing the panel stops UI updates from late callbacks` 未修改，继续通过（证明关闭面板只会跳过 UI 更新，不会中止批量）。

### 24.4 变异验证（证明新测试有牙，不是空断言）

为确认测试真的能抓住这两个缺陷，临时改坏生产代码、跑对应用例、再恢复（**恢复后已复跑全部命令，见 24.5**）：

| 变异 | 结果 |
|---|---|
| 去掉 `_mergeSelected` 里的 `break`（只标记不停止） | `switching the target mid batch stops further requests` 失败：`Expected: [201] / Actual: [201, 202]`（正是 §23.2 描述的跨目标续跑） |
| 去掉 `_confirmClear` 的定时器取消 | `a stale offset timer cannot touch a source re-added after clear` 失败：`Expected: <0> / Actual: <7000>` |

### 24.5 命令与真实结果（恢复实现后）

```text
D:/dev/flutter/bin/flutter.bat test --no-pub test/pages/video/danmaku_merge -r compact
# 00:11 +89: All tests passed!

D:/dev/flutter/bin/flutter.bat test --no-pub test/pages test/utils test/plugin -r compact
# 00:10 +141 -2: Some tests failed.

D:/dev/flutter/bin/flutter.bat analyze --no-pub
# 38 issues found.（0 error；与既有基线一致）

D:/dev/flutter/bin/flutter.bat analyze --no-pub lib/pages/video/danmaku_merge
# No issues found!

D:/dev/flutter/bin/cache/dart-sdk/bin/dart.exe format --output=none --set-exit-if-changed \
  lib/pages/video/danmaku_merge/view.dart test/pages/video/danmaku_merge
# Formatted 10 files (0 changed)
```

| 项目 | 结果 |
|---|---|
| `test/pages/video/danmaku_merge` 全目录 | **89 例全部通过**（本轮 +5：panel 4 + management 1） |
| 全量 `test/pages test/utils test/plugin` | `+141 -2`；141 = 上一轮 136 + 本轮 5；`-2` 仍是既有 `deleted_account_test.dart`（`GStorage.setting` 未初始化） |
| analyze | 38 issues / 0 error，与基线一致；`danmaku_merge` 单独分析 `No issues found!` |
| format | 本轮 10 个文件 **0 changed** |
| 依赖/生成物 | 未改 `pubspec.*`、protobuf、`canvas_danmaku`；`git status` 无新增依赖文件 |

补充：把 format 范围放大到整个 `lib` 时，只有既有的 `lib/pages/video/introduction/pgc/controller.dart` 报“会变更”（§19.8 已登记的既有漂移，本轮未修改该文件，`git status` 中无该文件）。

### 24.6 本轮失败与修正（保留，不删除）

1. **测试自身缺陷（非生产缺陷）**：`a batch started on a stale panel does not fire at all` 首版在第一段放行后没放行第二段，批量一直停在 `_merging = true`，确认按钮被禁用、点击无效果，导致“目标已切换提示”断言失败。改为两段都放行后通过；生产代码未因此改动。
2. **管理视图测试用错宿主能力**：首版想用 `host.attached` 观察 `applyOffset` 是否被调用，但该用例用的是真实 `PlDanmakuController`（没有 `attached` 记录）。改为“清空后重新加入同一 CID，旧定时器若触发会把 7 秒偏移套到新来源”这一可观察后果，并用 24.4 的变异证明其有效性。

### 24.7 偏差与限制

| 项 | 说明 |
|---|---|
| 面板绑定后不可跨目标复用 | 切 P/切视频后这份面板变为只读（所有发起动作都被拒绝并给提示），需要用户重新打开面板。这是 4.5 的既定语义，换取“旧 UI 绝不向新目标发请求”。 |
| `_isTargetBound` 以面板 `initState` 为基准 | 目标在面板打开后才确定（如播放信息晚到导致 `cid` 首次赋值）时，面板会提前失效。当前 `_initDanmakuMerge` 在建控制器时已固定初始目标，`cid.listen` 只在切换时触发，实测无此路径；如后续 6.2 改成延迟绑定需重新评审。 |
| 中止提示只在“已合并/空状态”显示 | 切目标后来源被清空，提示落在空状态；不额外弹 toast，避免与 `SmartDialog` 初始化要求耦合。 |
| 仍未处理 | 面板不订阅 `sources`（§22.4 第 4 条）、亚秒偏移截断（第 5 条）、`DanmakuSourcesChanged` 生产端为 null（第 6 条）、入口未判 disposed（第 7 条）——均属 6.1/6.2。 |

### 24.8 勾选建议与门禁结论

| 任务 | 建议 | 代码证据 | 测试证据 |
|---|---|---|---|
| 4.5 | **建议勾选** | `view.dart`：目标绑定 + `_mergeSelected` 逐轮 `isSameTarget()` 守卫与 `break` + 结束补判、`_retry` 守卫、`_batchDone` 计入 cancelled、`_confirmClear` 取消定时器、空状态展示中止提示 | panel 4 例 + management 1 例；另有两处变异验证证明测试能抓住原缺陷 |

**门禁结论：4.5 的实现与自动化门禁通过，§23.2 的跨目标续跑缺陷已闭合，无阻塞问题；可以放行 5.1～5.4。**

必须同时记住的限制：

1. 本轮“旧分 P 不进新目标”的证据是 widget 级：`segments.cids`、`controller.sources`、`snapshotOf`、`host.attached`。**真机**“批量中切 P 后画面无跨视频弹幕”仍属 7.3 未验证项。
2. `_retry` 守卫利用的是“面板绑定的目标已变”，不是每个来源自带目标身份；若 6.2 引入跨目标复用的面板实例，需要重新审视。
3. 4.5 只闭合 §22.4 第 1、2、3 条中与批量/清空直接相关的部分，第 4～7 条继续有效。

---

## 25. 第十轮独立复核：4.5 验收（2026-12-02）

### 25.1 复跑结果

| 命令 | 结果 |
|---|---|
| `flutter test --no-pub test/pages/video/danmaku_merge -r compact` | `+89: All tests passed!`（本轮 +5：panel 4 + management 1） |
| `flutter test --no-pub test/pages test/utils test/plugin -r compact` | `+141 -2`；2 例仍是既有 `deleted_account_test.dart` 的 `GStorage.setting` 未初始化 |
| `flutter analyze --no-pub lib/pages/video/danmaku_merge` | `No issues found!` |
| `dart format --output=none --set-exit-if-changed`（`danmaku_merge` + 测试） | `14 files (0 changed)` |
| `openspec validate ... --strict` | `valid` |

`git status` 未见 `pubspec.*`、protobuf、`canvas_danmaku` 或第 5/6 章文件；本轮生产代码只改 `view.dart`。

### 25.2 代码核对

- `initState` 记录 `_boundGeneration/_boundTargetCid`，`_isTargetBound` 同时校验 disposed、generation、目标 CID；目标切回旧 CID 也会因 generation 变化而失效，必须重开面板。
- `_mergeSelected` 在启动前先拒绝过期面板；每轮 `addSource` 前校验捕获的 generation/CID，循环结束后再补判一次，覆盖“最后一个请求在飞时切目标”。
- `_batchDone` 按 success + failed + cancelled 计数；`_confirmClear` 在 `clearSources()` 前取消并清空 `_offsetTimers`。
- 循环内**没有** `mounted` 判断，面板关闭但目标不变时批量继续；这由“closing the panel keeps the batch running on the same target”用例证明，不是用关闭面板粗暴中止。
- 测试断言能看到真实差异：切目标后 `segments.cids == [201]`、`sources` 为空、`snapshotOf('$sourceBvid:201') == null`、`host.attached == []`。报告给出的变异结果（去掉 break 得到 `[201, 202]`、去掉定时器取消得到 `7000`）与这些断言一致；我未重复变异实验，只核对了断言与代码路径。

### 25.3 勾选决定

| 任务 | 决定 | 说明 |
|---|---|---|
| 4.5 | **勾选** | 3 个允许文件；89 例通过；跨目标、过期面板、重试、同目标关闭继续、清空定时器均有测试 |

### 25.4 保留限制

1. 证据是 widget 级；“真机批量中切 P 后画面无跨视频弹幕”仍属 7.3 未验证。
2. 切目标后面板变为只读、需重开，是 4.5 的既定语义；不要在 6.2 复用同一面板实例跨目标。
3. `_retry` 依赖“面板绑定目标”，若 6.2 引入跨目标复用的面板，需要重新评审。
4. §22.4 第 4～7 条（面板不订阅 `sources`、亚秒截断、`DanmakuSourcesChanged` 生产端为 null、入口未判 disposed）继续有效，留 6.1/6.2。
5. 真机入口、PiP/全屏、真实网络与 `-412` 仍按 7.2/7.3 未验证。

**门禁结论：4.5 通过，跨目标批量缺陷闭合；可以进入 5.1～5.4。5.x 若要写入非整秒偏移，先修 `_OffsetEditor` 的 `~/1000` 截断。**

---

## 26. 任务 5.1～5.4 多分 P 有效时长顺延（2026-12-02）

### 26.1 背景与范围

本轮只做 `tasks.md` 的 5.1～5.4（多分 P 有效时长顺延），未进入第 6 章。开始前确认设计第 14 节与两份规格之间没有冲突：顺延控件在“分 P 数 > 1”时出现、开关默认关闭、`mm:ss` 分秒必须 0…59、B 站片长只作对照、逐 P 有效时长不跨会话。

实际修改/新增文件（`git status` 全部内容）：

| 文件 | 类型 | 内容 |
|---|---|---|
| `lib/pages/video/danmaku_merge/part_alignment.dart` | 新增 | `PartAlignmentParser`（解析）、`PartAlignment.compute`（优先级 + 累计）、`AlignmentDebouncer`（350ms 去抖）、`PartAlignmentDraft` / `PartAlignmentStore` / `MemoryPartAlignmentStore` / `PartAlignmentCodec`（窄存储接口、内存实现与编解码） |
| `lib/pages/video/danmaku_merge/view.dart` | 修改 | 顺延面板与预览、开启/关闭语义、去抖重算、偏移写回、`_resetAlignmentFor` 回填与会话重置、`_LocalCachePartAlignmentStore`；`_OffsetEditor` 改为毫秒精度显示/回填/解析 |
| `test/pages/video/danmaku_merge/part_alignment_test.dart` | 新增 | 5.1/5.2/去抖/编解码 25 例 |
| `test/pages/video/danmaku_merge/panel_alignment_test.dart` | 新增 | 5.3/5.4 widget 14 例 |
| `test/pages/video/danmaku_merge/panel_harness.dart` | 修改 | `pumpPanel` 增加可选 `alignmentStore` 注入 |

未改动：`lib/pages/danmaku/**`、`danmaku_merge/{controller,repository,screen_removal,model}.dart`、`pubspec.*`、protobuf、`canvas_danmaku`、第 6 章相关文件。

### 26.2 5.1 解析（代码与边界）

- 先 `trim`，再只接受三种形状：`^\d+$`、`^\d+:\d+$`、`^\d+:\d+:\d+$`（`\d+` 不允许空段，因此 `1:`、`:30`、`1::2` 天然无效）。
- `mm:ss` 校验秒 ∈ 0…59；`hh:mm:ss` 校验分、秒 ∈ 0…59；小时不限但受溢出上限约束。
- 溢出分三层：`int.tryParse` 超出 64 位返回 null；小时 > `maxSeconds ~/ 3600` 直接无效；总秒 > `maxSeconds`（9223372036854775，保证 ×1000 仍在 int64 内）无效。**不做**任何 `pow` 进位或补零推断。
- 负数（`-5`）、小数（`1.5`）、`+5`、含空格（`1 2`）、`0x10`、`abc` 全部返回 null；`isInvalid()` 只对“有输入且解析失败”为真，空输入表示“未填写”而非无效。
- `0` 可被解析为 0 秒，但“有效时长”要求 > 0，因此 0 不会参与累计，也不会被当成伪造的有效值。

### 26.3 5.2 优先级与累计

`PartAlignment.compute` 按 `page` 升序（同 page 按原下标稳定）遍历：

1. 每 P 有效时长按 `等长 > 逐 P > 总时长均分` 取第一个 > 0 的候选；均分使用 `total ~/ 分 P 总数`（整数向下取整，不四舍五入，与“候选值”语义一致）。
2. 只有“已勾选且有效”的分 P 参与：第一个这样的分 P 偏移 0，之后累加此前所有符合条件的有效时长。
3. 累计前检查 `effective > maxSeconds - running`，溢出时该分 P 之后不再给偏移（`offsetSeconds == null`）并置 `hasOverflow`，避免回绕成错误的小数值。
4. 每次计算都从当前输入重新得出，`offsetsMs` 是计算结果而非增量；`AlignedPart.bilibiliDurationSeconds` 只用于展示，`compute` 内不读取。

### 26.4 5.3 UI 与写回

- 只有 `detail.parts.length > 1` 才渲染 `dm-align-panel`；单分 P 来源不显示开关，普通偏移照旧。
- 开关默认关闭且不持久化；开启时立即算一次，关闭时取消待触发计算、隐藏输入与预览、恢复普通偏移编辑（已写回的偏移保留为用户当前值，不再自动重算）。
- 时长输入（等长/本集/逐 P）走 `AlignmentDebouncer`（350ms）；勾选变化属于离散操作，立即重算，不等去抖。
- 写回：每个 `offsetSeconds != null` 的已选分 P 写入 `_pendingOffsetMs[cid] = offsetSeconds * 1000`；上次写过但本次失效的分 P 归零（`_alignManagedCids` 差集），因此不会残留旧的 420 秒。
- 预览：每行展示 `有效 xx:xx` 与 `顺延 xx:xx · 片长 xx:xx`，片长与有效时长并列，符合“片长仅作对照”。
- 提示：无任何可用输入 → “可填写本集有效时长、每 P 等长或逐 P 有效时长”；已选合计与本集相差 > 2 秒 → 不一致提示（差 2 秒不提示，差 3 秒提示；按规格字面判定，未勾选任何分 P 时合计为 0 也提示）；累计溢出 → 单独提示。
- 面板 `dispose` 里 `AlignmentDebouncer.dispose()` + 定时器清零，配合 `mounted` 检查保证关闭后不重算。
- `_OffsetEditor` 修复：`_offsetText` 按毫秒取余展示（1500 → `1.5`、1250 → `1.25`），`_parseMs` 接受最多三位小数、拒绝多余小数点；`didUpdateWidget` 改为比较毫秒，不再用 `~/1000` 截断显示或回填。

### 26.5 5.4 存储边界

- 新键 `danmakuPartAlignment`（`GStorage.localCache`），结构 `{"version":1,"entries":{"<bvid>":{"equal":..,"total":..}}}`；不含 `SourcePartInfo`、来源 CID、弹幕正文、进度或开关状态。
- 只写“可解析且 > 0”的两项；两项都为空时删除该 BV 条目。写入时机为去抖计算后与关闭开关时；读取在 `_loadDetail` 成功时（仅多分 P 来源）。
- 逐 P 有效时长只存在于 `_alignPartControllers`（当前面板会话），不进入存储；切换来源详情时清空但复用同 CID 的控制器（不在同一帧 dispose 仍挂载的 `TextEditingController`）。
- 读取端再做一次 `_usableAlignmentText` 校验，因此存储里的 `1:60`、`abc` 只会被忽略，不会回填。
- 写入失败在两个层次被吞掉（编解码/`put` 的 try-catch、调用处 `_writeAlignmentDraft` 的 try-catch），计算与合并继续可用。
- 单键最多保留 50 个来源（最近写入优先），避免窄存储无界增长；LRU/会话写入队列仍属 6.1，未在本轮实现。

### 26.6 测试用例与断言

`part_alignment_test.dart`（25 例）：

| 组 | 用例 | 关键断言 |
|---|---|---|
| 5.1 | accepts integer seconds, mm:ss and hh:mm:ss | `420→420`、`7:00→420`、`1:02:03→3723`、` 7:00 →420`、`\t24:00\n→1440`、`0→0`、`1:2→62` |
| 5.1 | rejects negative, decimal, extra colon and missing segments | 17 种非法文本（含 `-5`、`1.5`、`1:60`、`1:2:60`、`1:2:3:4`、`1:`、`:30`、`1::2`、`+5`）全部 `isNull` |
| 5.1 | rejects millisecond and hour overflow | `9223372036854775` 合法、`...776` 无效、`2562047788016:00:00` 无效、超长数字无效 |
| 5.1 | empty text is not invalid | `''`/`'   '` 非无效、`0` 非无效、`1:60` 无效 |
| 5.2 | P1/P2/P4 offsets are 0, 420 and 840 | 结果按 page 排序、未选 P3 无偏移、`offsetsMs` 为毫秒 |
| 5.2 | cancelling P2 lowers P4 to 420 | P2 无偏移但仍有有效时长、合计 420+180 |
| 5.2 | selected first part without duration | P1 无有效值且无偏移、P2 偏移 0 |
| 5.2 | equal length wins over per-part and total average | 四 P 全 420、origin 均为 `equalLength`、偏移 0/420/840/1260 |
| 5.2 | non-divisible total splits with integer average | `00:07` / 4 → 每 P 1 秒（向下取整） |
| 5.2 | only the total is filled | 24:00 / 4 → 360，偏移 0/360/720/1080 |
| 5.2 | per-part values stay without equal length | 前三 P 用均分 360、P4 用 180 且 origin 为 `perPart` |
| 5.2 | invalid per-part input is never treated as zero | `1:60` 的 P1 无有效值、无偏移，P2 偏移 0 |
| 5.2 | recomputing never stacks the previous result | 7:00 → 420；改 6:00 → 360；同输入重复计算一致 |
| 5.2 | bilibili part duration never becomes effective | 只有片长时全部无有效值、`offsetsMs` 为空；换片长结果不变 |
| 5.2 | unselected parts never receive an offset | 只写 201/203 |
| 5.2 | total inconsistency beyond two seconds | 差 0/2 秒不提示、差 3 秒与 840 vs 1440 提示；无总时长不提示；填了总时长但未勾选任何分 P（合计 0）也算不一致 |
| 5.2 | hasUsableInput reflects any usable value | `0`、`abc` 不算可用；等长/总时长/逐 P 任一可用即为真 |
| 5.2 | cumulative overflow stops further offsets | 第二个 P 偏移仍为 maxSeconds，第三个为 null，`offsetsMs` 只含前两个 |
| 5.3 | five rapid changes only run once | 5 次 `schedule`（每次 50ms）后 `runs == 0`，再 350ms 后 `runs == 1` |
| 5.3 | cancel drops the pending run | 100ms 后 `cancel`，再 400ms `runs == 0` |
| 5.4 | round trips equal length and total per BV | 两个 BV 分别读回各自两项 |
| 5.4 | invalid or foreign payloads decode to empty | null / 非 JSON / 数组 / version 2 / entries 非 Map |
| 5.4 | bad entries and invalid values are isolated | `1:60`、`abc`、空 key、数值型字段被逐条丢弃，有效条目保留 |
| 5.4 | an empty draft removes the entry | 写入空 draft 后条目消失 |
| 5.4 | payload carries no metadata or body text | 序列化结果不含 `cid`/`content`/`progress`；`maxEntries == 50` |

`panel_alignment_test.dart`（14 例）：

| 组 | 用例 | 关键断言 |
|---|---|---|
| 5.3 | a single part source never shows the panel | 无 `dm-align-panel`/`dm-align-toggle`，普通偏移仍存在 |
| 5.3 | multi part sources default to alignment off | 面板存在、开关 false、无输入框；开启后等长/本集/三个逐 P 输入出现、提示填写方式；勾选 P2 后偏移仍为 0 |
| 5.3 | typing the total only computes once after 350ms | 输入 `2`/`24`/`24:`/`24:0` 期间偏移保持 0；`24:00` 后 100ms 仍为 0；350ms 后 P1/P2/P3 = 0/480/960，预览 `有效 08:00`、`顺延 16:00 · 片长 30:00`，提示消失 |
| 5.3 | recomputing replaces the previous offsets | 等长 7:00 → 420；改 6:00 → 360/720（不是 780） |
| 5.3 | deselecting a part recomputes immediately | 取消 P2 后不等待 350ms，P3 由 840 立刻变 420 |
| 5.3 | an inconsistent total is reported but keeps the result | 出现“相差超过 2 秒”，P2 仍写回 420 |
| 5.3 | invalid text is marked invalid and never counted | `1:60` 显示“无法解析”、提示填写方式、有效值为 `—`、偏移保持 0 |
| 5.3 | turning the switch off hides inputs and stops recomputing | 输入框与逐 P 行消失、`dm-align-off` 出现、手动改偏移为 9 后不被覆盖 |
| 5.3 | closing the panel cancels the pending computation | 100ms 后关闭面板、再推进 400ms 无异常（无迟到 setState） |
| 5.3 | the offset editor keeps millisecond precision | 1500ms 显示 `1.5`；输入 `2.5` → 2500ms 且显示仍为 `2.5`；`1.25` → 1250 且显示 `1.25`；`1.2.5` 不写回 |
| 5.4 | reopening the same BV restores equal and total only | 存储只有 `{equal:7:00,total:24:00}`；重开后开关仍为 false，回填两项，逐 P 输入为空 |
| 5.4 | searching another source starts a fresh edit session | 换来源后开关关闭、逐 P/等长/本集输入为空、存储仍只有旧 BV、无异常 |
| 5.4 | invalid stored values are ignored | 存储里 `1:60` 被忽略（等长为空）、`24:00` 正常回填 |
| 5.4 | a storage failure still computes and merges | 写入抛错时仍写回 720 秒、不抛异常、合并请求照发且来源偏移为 `[0, 720000]` 毫秒 |

### 26.7 变异验证（证明测试有牙）

| 变异 | 结果 |
|---|---|
| `AlignmentDebouncer` 默认延迟改为 0ms | `typing the total only computes once after 350ms` 失败（输入期间就写回偏移） |
| `_offsetText` 恢复 `~/1000` 截断 | `the offset editor keeps millisecond precision` 失败（`Expected '2.5' / Actual '1.5'`） |
| `compute` 把逐 P 提到等长之前 | `equal length wins over per-part and total average` 失败 |

三次变异后均已恢复实现并重跑（见 26.8）。

### 26.8 命令与真实结果

```text
D:/dev/flutter/bin/flutter.bat test --no-pub test/pages/video/danmaku_merge -r compact
# 00:14 +128: All tests passed!

D:/dev/flutter/bin/flutter.bat test --no-pub test/pages test/utils test/plugin -r compact
# 00:17 +180 -2: Some tests failed.
# 2 例仍是既有 test/utils/accounts/deleted_account_test.dart（GStorage.setting 未初始化）

D:/dev/flutter/bin/flutter.bat analyze --no-pub
# 38 issues found.（0 error；与 0.1 基线一致，本轮 0 新增）

D:/dev/flutter/bin/flutter.bat analyze --no-pub lib/pages/video/danmaku_merge test/pages/video/danmaku_merge
# No issues found!

D:/dev/flutter/bin/cache/dart-sdk/bin/dart.exe format --output=none --set-exit-if-changed \
  lib/pages/video/danmaku_merge test/pages/video/danmaku_merge
# Formatted 17 files (0 changed)

openspec validate add-multi-source-danmaku --type change --strict --no-interactive
# Change 'add-multi-source-danmaku' is valid
```

| 项目 | 结果 |
|---|---|
| `danmaku_merge` 全目录 | **128 例通过**（89 + 本轮 39：part_alignment 25 + panel_alignment 14） |
| 全量 `test/pages test/utils test/plugin` | `+180 -2`；180 = 基线 141 + 39；`-2` 与基线同一对既有失败 |
| analyze | 38 issues / 0 error，与基线一致；本轮两个目录单独分析 `No issues found!` |
| format | 17 个文件 `0 changed` |
| OpenSpec | strict valid |
| 依赖/生成物 | `git status` 只有 5 个允许文件；`pubspec.*`、protobuf、`canvas_danmaku` 无改动；全程 `--no-pub` |
| 网络 | 新增测试全部使用 mock repository / `SegmentServer`，无真实请求；播放位置、暂停态与弹幕播放未被触碰 |

### 26.9 本轮失败与修正（保留，不删除）

1. **测试自身期望写错（非生产缺陷）**：`recomputing replaces...` 首版只给 P1 填了时长，P2 没有有效值，`offsetSeconds` 为 null；改为 P1/P2 都有逐 P 时长后通过。
2. **溢出期望写错**：期望“P2 偏移为 null”实际是 P2 偏移等于 maxSeconds、只有 P3 才不可计算；改为断言 P2 == maxSeconds、P3 == null。
3. **24:00 除以分 P 数算错**：首版按 4 分 P 的规格示例写 6:00（360），实际测试来源是 3 分 P（480）；改断言为 0/480/960。同类错误还有把 2 分 P 的期望写成 480，改为 720。
4. **widget 测试里用 `pumpEventQueue()` 挂死**：`pumpEventQueue` 在 `testWidgets` 的 fake async 区里依赖零延时定时器，不推进时钟就永不完成（`setUp` 里用它是另一回事）；改为 `await tester.pump()`。
5. **对未勾选分 P 断言偏移输入框**：多分 P 来源默认不勾选，因此不存在偏移编辑器，`controller.widget()` 抛 `Bad state: No element`；改为先勾选再断言。
6. **直接调用 `controller.applyOffset()` 验证回填不生效**：面板不订阅 `sources`（§22.4 第 4 条），外部改动不会触发重建。改为通过编辑框输入驱动面板自身的 `_applyOffset → _refreshUi` 路径，这样 `didUpdateWidget` 真的执行，旧的 `~/1000` 截断会立刻让断言失败。
7. **分段数误判**：批量用例沿用了 1800 秒的测试分 P，5 个分段让 `segments.cids` 变成 `[201,201,201]`；该用例改用 300 秒分 P。
8. **控制器在同一帧 dispose 的风险**：`_resetAlignmentFor` 首版直接 `dispose()` 旧 `TextEditingController`，而此时旧的 `TextField` 仍挂载在同一帧；改为复用同 CID 的控制器并清空文本，只随面板销毁。

### 26.10 偏差与限制

| 项 | 说明 |
|---|---|
| `_LocalCachePartAlignmentStore` 未被自动化覆盖 | 它依赖 `GStorage.localCache`（Hive 未初始化）。本轮用 `PartAlignmentCodec` + `MemoryPartAlignmentStore` + 注入式 `_ThrowingAlignmentStore` 覆盖校验、隔离与失败降级；真实 `put/get` 只在应用运行时生效，需 7.2 真机复核。 |
| 逐 P 输入在换来源后清空 | 复用同 CID 的控制器并清空文本，因此同一 CID 在新来源里也不会预填旧值；“只保留当前编辑会话”按“当前来源详情”理解。 |
| 关闭开关保留已写回的偏移 | 规格只要求“恢复普通逐 P 偏移编辑且不再自动重算”，未要求回滚；保留用户可见值，避免关闭开关造成静默跳变。 |
| 均分向下取整 | 总秒数不能被分 P 数整除时每 P 取 `total ~/ n`，余数不上抬；规格未定义取整方式，此处选择不产生“总和超过本集”的偏差，已在 5.2 用例中固定。 |
| 溢出语义 | 累计超过 int64 可表示的秒数时，溢出点之后的分 P 不再给偏移并提示，属于极端输入的防御，不影响正常时长。 |
| 面板不订阅 `sources`（历史项） | 仍然存在（§22.4 第 4 条）。因此“顺延写回的偏移”只在面板自身重建时体现在合并视图；本轮未改这一机制，6.2 处理。 |
| 未验证 | 真机上的顺延面板交互、横竖屏布局与 PiP/全屏下的写回（7.2）；真实 `localCache` 写入/回填与 50 条淘汰（7.2/6.1）；`_OffsetEditor` 小数输入在移动端软键盘上的可用性（7.2）。 |

### 26.11 勾选建议与门禁结论

| 任务 | 建议 | 代码证据 | 测试证据 |
|---|---|---|---|
| 5.1 | **建议勾选** | `part_alignment.dart`：`PartAlignmentParser.parseSeconds/isInvalid`，三层溢出校验，无 `pow` 进位 | 4 例（含 ` 7:00 `、负数、小数、`1:60`、额外冒号、缺段、毫秒/小时溢出） |
| 5.2 | **建议勾选** | `part_alignment.dart`：`PartAlignment.compute`（等长 > 逐 P > 均分、只累计已选有效、每次从原始输入重算、片长不参与） | 14 例（P1/P2/P4、取消 P2、首个无效、优先级、重复计算、片长不参与、溢出） |
| 5.3 | **建议勾选** | `view.dart`：`_buildAlignPanel` 等、`_setAlignEnabled`、`_scheduleAlignment`、`_writeBackOffsets`、`_alignmentHint`、`_OffsetEditor` 毫秒精度 | 10 例 widget（多分 P 才显示、默认关闭、350ms 只算一次、独立写回、预览、>2 秒提示、关闭不重算、非整秒显示/回填） |
| 5.4 | **建议勾选** | `part_alignment.dart` 的 `PartAlignmentDraft/Store/Codec` + `view.dart` 的 `_LocalCachePartAlignmentStore`、`_resetAlignmentFor`、`_writeAlignmentDraft` | 5 例编解码 + 4 例 widget（重开回填、无效存储忽略、写入失败不阻塞计算与合并、开关不持久化） |

**门禁结论：5.1～5.4 的实现与自动化门禁通过，未发现阻塞问题；可以进入第 6 章（6.1 会话存储）。**

必须同时记住：

1. 证据是纯单元 + widget 级。真机顺延、`localCache` 真实读写与软键盘小数输入仍属 7.2 未验证项。
2. 缩进开关不持久化、逐 P 时长不跨会话，均由测试固定；若 6.1 想复用这一存储键，需先评审键结构（当前只有 `equal`/`total` 两项）。
3. 面板不订阅 `sources` 的历史限制未在本轮消除，6.2 自动恢复时仍需处理。

---

## 27. 第十一轮独立复核：5.1～5.4 门禁（2026-12-02）

### 27.1 复跑结果

| 命令 | 结果 |
|---|---|
| `flutter test --no-pub test/pages/video/danmaku_merge -r compact` | **+128 全过**（89 + 本轮 39） |
| `flutter test --no-pub test/pages test/utils test/plugin -r compact` | **+180 -2**；2 例仍是既有 `deleted_account_test.dart` |
| `flutter analyze --no-pub` | 38 issues / 0 error；`danmaku_merge` + 测试目录单独分析 `No issues found!` |
| `dart format --output=none --set-exit-if-changed`（相关两目录） | 17 文件 **0 changed** |
| `openspec validate ... --strict` | **valid** |

`git status` 与报告一致：`view.dart`、`verification.md`、`panel_harness.dart`、新增 `part_alignment.dart`、`part_alignment_test.dart`、`panel_alignment_test.dart`；未改播放核心、依赖或第 6 章文件。

### 27.2 阻塞缺陷：无效的逐 P 输入仍回退到总时长均分

规格《有效时长来源优先级》明确“三者均无有效值时该 P 不参与顺延累计”，《只累计已选且有效的分 P》明确“未勾选或无效分 P MUST NOT 产生顺延或参与累计”；任务 5.1 也要求无效值不得静默参与计算。

当前 `PartAlignment.compute` 虽然计算了 `perPartInvalid`，但没有用它阻断回退：

```dart
} else if ((perParsed ?? 0) > 0) {
  effective = perParsed;
  origin = EffectiveDurationOrigin.perPart;
} else if (usableAverage != null) {
  effective = usableAverage;
  origin = EffectiveDurationOrigin.totalAverage;
}
```

因此“某 P 填 `1:60` + 填了本集 24:00”时，该 P 仍拿到 12:00，并且被计入累计。复现结果（直接调用纯函数）：

```text
201 invalid=true effective=720 origin=totalAverage offset=0
202 invalid=false effective=720 origin=totalAverage offset=720
```

期望：P1 `effective == null`、`origin == none`、`offset == null`；P2 作为首个有效已选分 P，`offset == 0`。这是 5.2 的计算缺陷，也会通过 `_writeBackOffsets` 直接污染 5.3 的独立偏移和合并结果。

修复方向：在逐 P 分支中优先判断 `perInvalid`，无效时令 `effective = null`、`origin = none`，不得进入 `usableAverage` 分支；保留“空输入/未填写”才允许均分的语义。新增至少两例：

- 纯函数：`total: '24:00'`、`perPart: {201: '1:60'}`、勾选 201/202，断言 201 无有效值/无偏移，202 偏移为 0；
- widget：开启顺延、填总时长、给 P1 填 `1:60`，断言 P1 预览为“有效 —”、P1 无偏移，P2 偏移为 0，而不是 12:00/24:00。

### 27.3 5.4 的保存边界（待补）

`dispose` 只取消 350ms 去抖，不 flush 当前输入；`_persistAlignment` 只在去抖到点或关闭开关时调用。因此“输入合法时长后 350ms 内直接关闭面板”会把这次输入丢掉，重新打开时无法回填，和 5.4“按来源 BV 保存并在再次打开时回填”不完全一致。建议在 `dispose` 或面板关闭路径同步/异步触发一次 `_persistAlignment`，并补一个“输入后立即关闭再重开仍回填”的 widget 用例；若认为这属于可接受边界，应写入限制，不能默认已覆盖。

### 27.4 其余核对

- `PartAlignmentParser` 的整数秒/`mm:ss`/`hh:mm:ss`、负数/小数/`1:60`/额外冒号/缺段/溢出均符合 5.1；边界 `9223372036854775` 通过，`9223372036854776` 拒绝。
- `PartAlignment.compute` 的等长优先、取消 P2、P1 无效但 P2 有效、重复计算不叠加、B 站片长不参与、两秒阈值、累计溢出均成立；唯一问题就是 27.2 的无效回退。
- `view.dart` 的 350ms 去抖、独立写回、关闭开关不重算、毫秒显示/回填、重开只回填 equal/total、无效存储忽略、写入失败不阻塞合并均有测试；`_LocalCachePartAlignmentStore` 的真实 Hive 读写仍未自动化，继续留 7.2。
- 5.3 的“逐 P 无效”只覆盖了总时长无效，没有覆盖“逐 P 无效 + 总时长有效”，这正好漏掉 27.2。

### 27.5 勾选与门禁

| 任务 | 决定 | 理由 |
|---|---|---|
| 5.1 | **勾选** | 解析器代码与 4 组边界测试通过；未发现回退/截断 |
| 5.2 | **不勾选** | 27.2 的无效逐 P 回退违反规格，需修 |
| 5.3 | **不勾选** | 依赖 5.2 的计算结果，且缺少“逐 P 无效 + 总时长有效”的 widget 断言 |
| 5.4 | **暂不勾选** | 主路径通过，但 27.3 的关闭前未落盘与规格有缺口；补 flush/测试后再复核 |

**门禁结论：5.2/5.3 阻塞，5.4 待补保存边界；本轮不放行第 6 章。** 修复 27.2 并补 27.3 的用例后，重新跑 5.x 与全量（当前基线分别为 +128、+180 -2，新增用例后计数会相应增加），再由独立评审核对 5.2～5.4。

---

## 28. 5.2 / 5.4 修复：无效逐 P 不得回退均分、关闭前落盘（2026-12-02）

### 28.1 范围

只修 §27.2（阻塞）与 §27.3（5.4 保存边界），补 §27.2 要求的纯函数与 widget 用例，未改动播放核心、repository、存储键结构，也未进入第 6 章。文件改动仅 `part_alignment.dart`、`view.dart` 与两个测试文件。

### 28.2 §27.2 修复：无效逐 P 输入不再回退到均分

`PartAlignment.compute` 的逐 P 分支改为（等长仍然最先判断）：

```dart
} else if (perInvalid || (hasPerPartInput && (perParsed ?? 0) <= 0)) {
  // 填了但不可用（无法解析或是 0）：该分 P 本次没有有效时长，
  // 不得回退到总时长均分；只有空输入/未填写才允许均分。
  effective = null;
  origin = EffectiveDurationOrigin.none;
} else if ((perParsed ?? 0) > 0) { ... perPart ... }
else if (usableAverage != null) { ... totalAverage ... }
```

- `perInvalid`（`1:60`、`abc` 等）不再进入 `usableAverage`；该 P 的 `effectiveSeconds == null`、`origin == none`、`offsetSeconds == null`，也不会进 `offsetsMs`。
- 顺带把“显式填 0”并入同一分支：`0` 是合法解析但不是有效时长，规格的优先级链虽可解释为“继续尝试均分”，但复核意见要求“只有空输入/未填写才允许均分”，因此以该口径为准，并在用例中固定。**这是一处刻意的口径选择，若评审希望 `0` 继续回退均分，只需把 `|| (hasPerPartInput && ...)` 去掉。**
- 空输入与纯空白（`''` / `'   '`）仍视为未填写，照常使用均分。

修复后的复现结果（两个分 P、`total: '24:00'`、`perPart: {201: '1:60'}`、勾选 201/202）：

```text
201 invalid=true  effective=null origin=none        offset=null
202 invalid=false effective=720  origin=totalAverage offset=0
```

### 28.3 §27.3 修复：关闭前落盘

`dispose()` 在取消去抖之前补一次落盘：

```dart
if (_alignEnabled || _alignDebouncer.isPending) {
  _persistAlignment();
}
_alignDebouncer.dispose();
```

- 触发条件限定为“顺延面板开着”或“还有待触发的输入”，因此普通打开/关闭（从未开启顺延、也未改动时长）不会写存储，更不会因为单分 P 来源拿到空输入而误删该 BV 的条目。
- 落盘仍是 fire-and-forget（`unawaited` + 双层 try-catch），关闭路径不等待 I/O，写入失败不影响关闭。
- 关闭开关时原本就会落盘一次（§26.5），与本条互补：`350ms` 内关面板走 dispose，先关开关再关面板走前者。

### 28.4 新增用例

`part_alignment_test.dart`（+3，共 28 例）：

| 用例 | 断言 |
|---|---|
| `an invalid per-part input never falls back to the average` | 两个分 P、总时长 24:00、P1=`1:60`、勾选 201/202：P1 `perPartInvalid`、`effective == null`、`origin == none`、`offset == null`、`offsetsMs` 不含 201；P2 有效值 720（均分）且**偏移 0** |
| `an explicitly filled zero does not fall back to the average` | P1=`0`：无有效值、`origin == none`、无偏移，P2 偏移 0 |
| `a blank per-part input still uses the average` | `''` 与 `'   '` 都按未填写处理：P1 有效 720、`origin == totalAverage`、P2 偏移 720 |

`panel_alignment_test.dart`（+2，共 16 例）：

| 用例 | 断言 |
|---|---|
| `an invalid per-part input is never averaged` | 三分 P、总时长 24:00、勾选 201/202：先基线 P2 偏移 480；P1 填 `1:60` 后 P1 预览 `有效 —`、`顺延 —`、偏移框 `0`，**P2 偏移框为 `0`（不是 480/720）**，P2 预览 `有效 08:00` |
| `an input closed before the debounce is still saved` | 填 24:00 后 100ms（去抖未到点）`writeCount == 0` → 立即销毁面板 → 存储里 `total == '24:00'`、无异常 → 重开同一 BV：开关仍为 false，开启后本集字段回填 `24:00` |

### 28.5 变异验证（证明新用例有牙）

| 变异 | 结果 |
|---|---|
| 去掉“填了但不可用”分支（恢复 §27.2 的回退） | 3 例失败：`an invalid per-part input never falls back to the average`、`an explicitly filled zero does not fall back to the average`、`an invalid per-part input is never averaged`（`空白` 用例仍通过，证明它只测“未填写可用均分”） |
| 去掉 `dispose` 里的落盘 | `an input closed before the debounce is still saved` 失败 |

变异后已恢复实现并重跑（见 28.6）。

### 28.6 命令与真实结果

```text
D:/dev/flutter/bin/flutter.bat test --no-pub test/pages/video/danmaku_merge -r compact
# 00:22 +133: All tests passed!

D:/dev/flutter/bin/flutter.bat test --no-pub test/pages test/utils test/plugin -r compact
# 00:26 +185 -2: Some tests failed.
# 2 例仍是既有 deleted_account_test.dart（GStorage.setting 未初始化）

D:/dev/flutter/bin/flutter.bat analyze --no-pub            # 38 issues found.（0 error，与基线一致）
D:/dev/flutter/bin/flutter.bat analyze --no-pub lib/pages/video/danmaku_merge test/pages/video/danmaku_merge
# No issues found!
dart format --output=none --set-exit-if-changed lib/pages/video/danmaku_merge test/pages/video/danmaku_merge
# Formatted 17 files (0 changed)
openspec validate add-multi-source-danmaku --type change --strict --no-interactive
# Change 'add-multi-source-danmaku' is valid
```

| 项目 | 上一轮 | 本轮 | 说明 |
|---|---|---|---|
| `danmaku_merge` 目录 | +128 | **+133** | 128 + 5（part_alignment 3、panel_alignment 2） |
| 全量 `test/pages test/utils test/plugin` | +180 -2 | **+185 -2** | 185 = 180 + 5；`-2` 与基线同一对既有失败 |
| analyze | 38 / 0 | 38 / 0 | 无新增 |
| format | 17 / 0 | 17 / 0 | 无变更 |
| OpenSpec | valid | valid | 文档同步 §27/§28 |

`git status` 仍只有允许文件（`view.dart`、`part_alignment.dart`、两个测试与 `panel_harness.dart`，外加评审更新的 `verification/design/tasks/EXECUTION_GUIDE`）；未改 `pubspec.*`、protobuf、`canvas_danmaku`、播放核心或第 6 章文件；全程 `--no-pub`，新增测试无网络请求。

### 28.7 本轮失败与修正（保留）

1. 新纯函数用例首版沿用 `run()` 默认的 4 个分 P，却按 3 个分 P 的 24:00/3=480 写期望，实际得 360；改为显式 `partCount: 2` 并把期望改成 720，与 §27.2 的复现数据（12:00）对齐。
2. `expect(store.writeCount, 0)` 在销毁前先断言，避免把“已落盘”当成“未落盘”通过；随后用 `pumpWidget(SizedBox.shrink())` 触发 `dispose` 再断言，保证测的是关闭路径而不是去抖路径。

### 28.8 偏差与限制

| 项 | 说明 |
|---|---|
| “显式填 0”按不可用处理 | 见 28.2；规格的优先级链可解释为继续均分，本轮按复核意见选择“只有空输入/未填写才均分”，并已用两处用例固定。若口径要改，改动是一行条件。 |
| 落盘仍是 fire-and-forget | `dispose` 不等待 I/O。`localCache` 的 `put` 在正常生命周期内会完成；进程被系统直接杀死时最后一次写入仍可能丢失，属 6.1 写入队列/修订号要解决的问题。 |
| `_LocalCachePartAlignmentStore` 真机路径未自动化 | 仍依赖 Hive 初始化，留 7.2。 |
| 其余未验证 | 真机顺延交互、横竖屏布局、软键盘小数输入，仍按 7.2 未验证；面板不订阅 `sources`（§22.4 第 4 条）未变。 |

### 28.9 勾选建议与门禁结论

| 任务 | 建议 | 依据 |
|---|---|---|
| 5.2 | **建议勾选** | §27.2 缺陷已闭合（无效/零不回退均分，空输入仍均分）；纯函数 17 例覆盖规格全部场景 + 两处变异验证 |
| 5.3 | **建议勾选** | 补上“逐 P 无效 + 总时长有效”的 widget 断言（P1 `有效 —`、P2 偏移 0），350ms 去抖、独立写回、预览、>2 秒提示、关闭不重算均有用例 |
| 5.4 | **建议勾选** | `dispose` 前落盘 + “输入后立即关闭再重开仍回填”用例，与重开回填、无效存储、写入失败、开关不持久化共同覆盖任务描述 |

**门禁结论：§27.2 阻塞与 §27.3 缺口均已闭合，5.x 自动化与静态门禁通过，无阻塞问题。** 是否勾选 5.2～5.4 仍需独立评审核对；第 6 章暂不进入。

---

## 29. 第十二轮独立复核：5.2～5.4 修复验收（2026-12-02）

### 29.1 复跑结果

| 命令 | 结果 |
|---|---|
| `flutter test --no-pub test/pages/video/danmaku_merge -r compact` | **+133 全过**（上一轮 128 + 5） |
| `flutter test --no-pub test/pages test/utils test/plugin -r compact` | **+185 -2**；2 例仍是既有 `deleted_account_test.dart` |
| `flutter analyze --no-pub` | 38 issues / 0 error；相关两目录单独分析 `No issues found!` |
| `dart format --output=none --set-exit-if-changed`（相关两目录） | 17 文件 **0 changed** |
| `openspec validate ... --strict` | **valid** |

`git status` 仅允许文件；未改播放核心、`pubspec.*`、protobuf、`canvas_danmaku` 或第 6 章文件。

### 29.2 §27.2 核对

`PartAlignment.compute` 的逐 P 分支现在先判断：

```dart
} else if (perInvalid || (hasPerPartInput && (perParsed ?? 0) <= 0)) {
  effective = null;
  origin = EffectiveDurationOrigin.none;
} else if ((perParsed ?? 0) > 0) {
  effective = perParsed;
  origin = EffectiveDurationOrigin.perPart;
} else if (usableAverage != null) {
  effective = usableAverage;
  origin = EffectiveDurationOrigin.totalAverage;
}
```

- 无效输入（`1:60`、`abc`）不再进入均分；`1:60` + `24:00` 的复现结果已变为 P1 `null/none/null`、P2 `720/totalAverage/offset 0`。
- 显式 `0` 也被视为“填了但不可用”，不进入均分；`''`/`'   '` 仍按未填写使用均分。
- 新增 3 个纯函数用例和 1 个 widget 用例覆盖该分支；变异去掉该分支时 3 例失败，说明测试能抓住回退。
- 5.3 的 widget 用例断言 P1 `有效 —`、`顺延 —`、偏移框 `0`，P2 偏移 `0`，与计算层一致。

**口径说明**：显式 `0` 是否应回退均分，规格原文可作两种解释；本次按“只有空输入/未填写才允许均分”固定，并写入测试。若产品口径改为“0 也回退”，删除 `|| (hasPerPartInput && ...)` 即可，需同步改两个用例。

### 29.3 §27.3 核对

`dispose` 在取消去抖前执行：

```dart
if (_alignEnabled || _alignDebouncer.isPending) {
  _persistAlignment();
}
```

- 触发条件限定为“面板开着或还有待触发输入”，普通打开/关闭不会写存储，也不会误删单分 P 的条目。
- 新用例在 100ms 时确认 `writeCount == 0`，销毁面板后存储拿到 `24:00`，重开同 BV 开关仍关闭、开启后回填；去掉 dispose 落盘时该用例失败。
- 落盘仍是 fire-and-forget，真实 `localCache` 的异步完成与进程被杀时最后一次写入仍属 6.1/7.2，不当成 5.4 已完成。

### 29.4 保留边界（不阻塞本轮）

1. **350ms 内切换来源不会 flush 旧 BV**：`_loadDetail` 成功后 `_resetAlignmentFor` 会 cancel 待触发去抖并清空字段；若旧来源的输入还没到 350ms，旧 BV 的这次输入不会落盘。当前用例覆盖“关闭面板”，未覆盖“快速切换来源”。建议 6.1 统一写入队列时，在替换 `_detail` 前对旧 `detail.bvid` 补一次 `_persistAlignment`，并补对应 widget 用例。
2. `_LocalCachePartAlignmentStore` 真实 Hive 读写仍未自动化；5.4 的证据是 codec + Memory store + 注入失败 store，真实 `put/get` 留 7.2。
3. 5.2 的“显式 0 不回退均分”是刻意口径，不是规格唯一解；若后续调整，需同步测试与文档。
4. 面板不订阅 `sources`（§22.4 第 4 条）仍未变，6.2 自动恢复时处理。

### 29.5 勾选与门禁

| 任务 | 决定 | 理由 |
|---|---|---|
| 5.2 | **勾选** | §27.2 已闭合；无效/零不回退，空输入仍均分；纯函数与变异验证通过 |
| 5.3 | **勾选** | 补上“逐 P 无效 + 总时长有效”的 widget 断言；去抖、写回、预览、提示、关闭不重算均有覆盖 |
| 5.4 | **勾选** | dispose 前落盘 + 立即关闭重开用例通过；主路径、无效存储、写入失败、开关不持久化均覆盖；真实 Hive 留 7.2 |

**门禁结论：5.1～5.4 通过，5.x 阶段闭合，可以进入第 6 章（6.1 会话存储）。** 进入 6.x 前先记住 29.4 的快速切换来源 flush 边界，不要在 6.1 的单一写入队列里重复实现一套 5.4 存储。

---

## 30. 第十三轮：6.1～6.4 实现与测试（2026-12-02）

### 30.1 范围与改动文件

本轮只做 `tasks.md` 的 6.1～6.4，未进入第 7 章，未做真机验收，未改动 5.4 的 `danmakuPartAlignment` 键结构，未另造第二套 5.4 存储。

| 文件 | 类型 | 内容 |
|---|---|---|
| `lib/pages/video/danmaku_merge/model.dart` | 改 | 新增 `DanmakuSessionBook`（version=1、`targets` 映射、`upsert/remove/trim/encode/decode`、逐条校验、最近 20 个目标）+ `DanmakuTargetSession.key` |
| `lib/pages/video/danmaku_merge/session_store.dart` | 新增 | `DanmakuSessionSink`（读写原语）、`MemoryDanmakuSessionSink`、`LocalCacheDanmakuSessionSink`（键 `danmakuMergeSessions`）、`DanmakuSessionStore`（**应用级静态写入队列** + 修订号 + LRU） |
| `lib/pages/video/danmaku_merge/controller.dart` | 改 | 注入 `sessionStore`；目标创建/切换时每代次一轮自动恢复；成功/可恢复失败/偏移/移除/清空后落盘；`_partFromSaved` 复用保存的时长与分 P |
| `lib/pages/video/danmaku_merge/view.dart` | 改 | 面板订阅 `controller.sources`（恢复结果可见）；`_loadDetail` 在替换 `_detail` 前 flush 旧 BV 的顺延输入（§29.4 第 1 条） |
| `lib/pages/video/widgets/danmaku_interaction.dart` | 新增 | `DanmakuInteractionTarget.of`（来源 CID / 原始 ID / 是否可撤回）、`DanmakuListActions`（屏幕列表操作区，可 widget 测试） |
| `lib/pages/video/widgets/header_control.dart` | 改 | 屏幕弹幕列表改用 `DanmakuListActions` + 来源副标题；`reportDanmaku` 改 `extra.sourceCid ?? ctr.cid!` |
| `lib/plugin/pl_player/view/view.dart` | 改 | 点击菜单 `VideoDanmakuActions` 接收 `targetCid`，回调携带解析后的目标；外部条目恢复点赞/举报、隐藏撤回；`itemCount` 随之更新 |
| `test/pages/video/danmaku_merge/session_store_test.dart` | 新增 | 11 例（书结构/校验/LRU/只存元数据/全局队列） |
| `test/pages/video/danmaku_merge/session_restore_test.dart` | 新增 | 8 例（重进、切 P、部分失败、切目标、无定时重试、原生不阻塞、面板可见） |
| `test/pages/video/danmaku_merge/external_render_fields_test.dart` | 新增 | 1 例（画面层字段透传、正文不变、原生为 null） |
| `test/pages/video/danmaku_merge/panel_alignment_test.dart` | 改 | +1 例（350ms 内切来源仍落盘旧 BV） |
| `test/plugin/pl_player/video_danmaku_actions_test.dart` | 改 | 重写为 9 例（外部点赞/举报用来源 CID；仅复制+点赞时无撤回；原生回退目标 CID） |
| `test/plugin/pl_player/danmaku_interaction_test.dart` | 新增 | 5 例（解析器 2 + 屏幕列表操作区 3） |

未改动：`lib/pages/danmaku/**`（含 3.2 已加字段的 `danmaku_model.dart`）、`repository.dart`、`screen_removal.dart`、`pubspec.*`、protobuf、`canvas_danmaku`、第 7 章文件。

### 30.2 6.1 会话存储

**结构**（一个键，不新增 box）：

```json
{"version":1,"targets":{"BV1target:100":{"version":1,"targetBvid":"BV1target",
 "targetCid":100,"updatedAt":1700000000123,"sources":[{...元数据...}]}}}
```

- 每个来源只写 `sourceId/bvid/cid/aid/title/partTitle/partPage/author/cover/offsetMs/durationSeconds`；`progress/status/loadedSegments/loadedCount/rawSegments` 由 `DanmakuSource.toJson` 结构性排除，弹幕正文从不进入该路径。
- 键 = `'${targetBvid ?? ''}:$targetCid'`，同 BV 不同 CID 天然隔离；解码时校验 `session.key == 存储键`，不一致按损坏条目跳过。
- 损坏隔离分三层：整本 JSON/版本不可用 → 返回空书；单条目标不可解析/版本不符/缺 CID → 跳过该条；单条来源不可解析 → 只丢该来源。
- LRU：`trim()` 按 `updatedAt` 降序（同时间按 key 升序保证确定）保留最近 20 个。
- 来源清空 → `upsert` 直接删除该目标键，因此“清空后被恢复”不可能发生。

**应用级写入队列**（设计 §14 要求，不是实例内串行）：

```dart
static Future<void> _tail = Future<void>.value();   // 所有 DanmakuSessionStore 实例共享
static int _issued = 0, _applied = 0;               // 入队序号 / 已落盘序号

Future<void> _enqueue(void Function(DanmakuSessionBook) mutate) {
  final revision = ++_issued;
  final task = _tail.then((_) async {
    if (revision < _applied) return;                 // 迟到快照不得覆盖新值
    final book = _sink.read();                       // 读-改-写全部在队列内
    mutate(book); book.trim(maxTargets);
    await _sink.write(book);
    if (revision > _applied) _applied = revision;
  });
  _tail = task;                                      // 任务内部吞异常，链条不断
  return task;
}
```

- 读失败（Hive 不可用）直接跳过写入，避免把整本会话抹成空。
- 写失败只影响下次恢复，不阻塞合并与播放。

**5.4 边界**：`_loadDetail` 成功分支在 `_detail = response` **之前**，若旧 `detail.bvid` 与新来源不同且（顺延面板开着或去抖待触发），先 `_persistAlignment()` 写回旧 BV；随后 `_resetAlignmentFor` 取消旧去抖。仍是 5.4 那一个 `danmakuPartAlignment` 键，没有第二套存储。

### 30.3 6.2 自动恢复

- `DanmakuMergeController` 构造与 `switchTarget` 都调用 `_scheduleRestore()`：每个 generation 只记录一次，读会话后**逐来源顺序** `addSource(part, offsetMs: saved.offsetMs)`。
- 恢复不 `await`、不建定时器：原生 `queryDmSegment`/`handleDanmaku` 与它并行（用例直接断言恢复 pending 时原生桶已入库）。
- 时长取保存时的分 P 时长，**不重新请求详情**；缺时长则走既有的“来源缺少有效时长”失败。
- 失败只写回“可重试”状态并保留配置；不重试、不排队，只有手动 `addSource` 或下次进入时再来一轮。
- 恢复中切目标：`_restore` 每轮检查 generation + target.cid，`addSource` 内部另有 generation/revision/CID 三重门禁，迟到结果按 `cancelled` 丢弃。
- 面板此前不订阅 `sources`（§22.4 第 4 条、§29.4 第 4 条），本轮改为订阅 `controller.sources` 的 stream，恢复完成/切目标清空都会重绘；`_emitSources` 回调语义未变。

### 30.4 6.3 / 6.4 来源字段与交互

- 6.3：画面层（`pages/danmaku/view.dart`，3.2 已接）继续以 `sourceRef` 填 `sourceId/sourceCid/sourceTitle`，正文直接使用 `e.content`；本轮新增用例固定“原文（含空格与 HTML 片段）不被改写、原生三字段为 null”。屏幕弹幕列表新增来源副标题 `来源：<sourceTitle>`（无标题时显示来源 CID），正文仍是原文。
- 6.4：`DanmakuInteractionTarget.of(extra, targetCid)` 统一解析：`cid = extra.sourceCid ?? targetCid`、`id = extra.id`（服务器原始 ID，不加前缀）、`canRecall = !isExternal`。点击菜单与屏幕列表都经它写请求；`reportDanmaku` 内部改为 `extra.sourceCid ?? ctr.cid!`。
- 外部条目：点赞 + 复制 + 举报；**撤回一律不显示**（自己发送的外部条目既不显示撤回也不显示举报，与原生“不举报自己”一致）；`VideoDanmakuActions.itemCount` 相应变为“自己发送的外部条目 2 格”。
- 全部写操作只经注入回调（mock）断言参数，不调用真实点赞/举报/撤回接口。

### 30.5 新增/修改用例

| 文件 | 用例 | 断言要点 |
|---|---|---|
| session_store_test | `an unreadable payload degrades to an empty book` | 非 JSON / 非 Map / 缺 version / version=2 → 空书 |
| session_store_test | `a corrupt entry never blocks the other sessions` | 5 条里 4 条损坏（非 Map、cid=0、version=9、键与内容不一致），仅合法条目留下 |
| session_store_test | `a corrupt source inside a session is dropped alone` | 4 条来源 3 条非法，仅 cid=200 留下，会话本身保留 |
| session_store_test | `the same bv with two cids stays isolated` | 同 BV 两个 CID 各自独立，删一个不影响另一个 |
| session_store_test | `an empty source list removes the target instead of storing it` | 清空 → 删除键 |
| session_store_test | `only the 20 most recent targets survive` | 25 → 20，最旧 5 个被淘汰 |
| session_store_test | `encoding carries metadata only, never progress or bodies` | 编码串无 `progress/loadedSegments/loadedCount/rawSegments/content/status` |
| session_store_test | `two controllers writing at once lose nothing` | **两个不同 store 实例**共享同一 sink，两个目标都留下 |
| session_store_test | `an offset change during a save is not overwritten by the old value` | 写入被挂起时改偏移，最终存 2000 而不是 1000 |
| session_store_test | `clearing sources deletes the stored session` | 控制器 `clearSources` → 存储键消失 |
| session_store_test | `a failing sink never breaks the queue` | 首次写抛错后队列仍可用，后续写入成功 |
| session_restore_test | `the same target restores its sources and offsets` | 按 200/300 顺序各请求一次，偏移 2000 / -1000 恢复，均 ready |
| session_restore_test | `switching to another part of the same bv restores only its own session` | 100 → 101 只恢复 101 的 300，`sourceByCid(200)` 为 null |
| session_restore_test | `a target without a session makes no request at all` | 无会话零请求 |
| session_restore_test | `a partially failed restore isolates the failing source` | 200 ready、300 failed、400 ready；失败配置仍保留 |
| session_restore_test | `a failed restore never retries on a timer` | 失败后 300ms 内请求数不变；手动重试才 +1 |
| session_restore_test | `a restore result is dropped when the target switched` | 切目标后旧结果不提交，`snapshotOf` 为 null，新目标无请求 |
| session_restore_test | `native danmaku loading is not blocked by the restore` | 恢复 pending 时原生 `handleDanmaku` 已入库；恢复后外部 1 条、原生仍 1 条 |
| session_restore_test | `the panel shows sources restored in the background` | 加载中卡片可见 → 恢复后文案变“已就绪”（订阅生效） |
| external_render_fields_test | `external items keep source metadata and the original text` | 正文 `" <b>原文&nbsp;保留</b> "` 原样；外部三字段齐全；原生三字段 null |
| panel_alignment_test | `a source switch inside the debounce still saves the old bv` | 100ms 未落盘 → 切来源后旧 BV 存到 `24:00`，新 BV 无条目 |
| video_danmaku_actions_test | 9 例 | 外部点赞/举报传 `cid=200, id=7`；外部自己发送只有点赞+复制；原生撤回/举报传目标 CID；`itemCount` 3/2/3/4 |
| danmaku_interaction_test | 5 例 | 解析器 2 例（来源/目标 CID、canRecall、sourceTitle）；屏幕列表 3 例（外部用来源 CID、外部自己发送无撤回无举报、原生回退目标 CID） |

### 30.6 变异验证（证明用例有牙）

| 变异 | 期望失败用例 | 实测 |
|---|---|---|
| 写入队列从 `static` 改为实例字段 | `two controllers writing at once lose nothing` | **失败**：`Expected: {BV1a:100, BV1b:101} / Actual: {BV1b:101}`（旧写覆盖新写） |
| 去掉 `applyOffset` 里的 `_persistSession()` | `an offset change during a save is not overwritten by the old value` | **失败**：`writeCount` 只有 1 |
| 去掉 `_loadDetail` 的旧 BV flush | `a source switch inside the debounce still saves the old bv` | **失败**：旧 BV `totalLength` 为 null |
| 面板不订阅 `sources` | `the panel shows sources restored in the background` | **失败**：恢复后找不到“已就绪” |

变异后均已恢复实现并复跑（见 30.7）。

### 30.7 命令与真实结果

```text
# 1) 多源目录
D:/dev/flutter/bin/flutter.bat test --no-pub test/pages/video/danmaku_merge -r compact
# 00:19 +154: All tests passed!            （基线 133，本轮 +21）

# 2) 播放器交互目录
D:/dev/flutter/bin/flutter.bat test --no-pub test/plugin/pl_player -r compact
# 00:10 +14: All tests passed!             （基线 7，本轮 +7）

# 3) 全量相关
D:/dev/flutter/bin/flutter.bat test --no-pub test/pages test/utils test/plugin -r compact
# 00:20 +213 -2: Some tests failed.
# -2 仍是既有 deleted_account_test.dart（GStorage.setting 未初始化），与 §28.6 基线同一对

# 4) 静态分析
D:/dev/flutter/bin/flutter.bat analyze --no-pub
# 38 issues found.（0 error / 0 warning，与基线 38 持平；本轮 5 条新增 lint 已清理）

# 5) 格式
D:/dev/flutter/bin/dart format --output=none --set-exit-if-changed
  lib/pages/video/danmaku_merge lib/pages/video/widgets/danmaku_interaction.dart
  lib/pages/video/widgets/header_control.dart lib/plugin/pl_player/view/view.dart
  test/pages/video/danmaku_merge test/plugin/pl_player
# Formatted 26 files (0 changed)

# 6) OpenSpec
openspec validate add-multi-source-danmaku --type change --strict --no-interactive
# Change 'add-multi-source-danmaku' is valid
```

| 项目 | 上一轮 | 本轮 | 说明 |
|---|---|---|---|
| `danmaku_merge` 目录 | +133 | **+154** | +11 会话存储、+8 恢复、+1 渲染字段、+1 切来源 flush |
| `test/plugin/pl_player` | +7 | **+14** | 动作集重写 +2、屏幕列表 +5 |
| 全量 `test/pages test/utils test/plugin` | +185 -2 | **+213 -2** | 213 = 185 + 28；`-2` 为同一对既有失败 |
| analyze | 38 / 0 | 38 / 0 | 无新增 |
| format | 17 / 0 | 26 / 0 | 覆盖新增文件 |
| OpenSpec | valid | valid | §30 已写入 |

`git status` 仅本轮允许文件（见 30.1）与既有 5.x/文档改动；未改 `pubspec.*`、protobuf、`canvas_danmaku`、播放核心或 repository；全程 `--no-pub`，测试无网络请求（点赞/举报/撤回只用注入回调）。

### 30.8 本轮失败与修正（保留）

1. **面板订阅 API 用错**：`RxList.addListener` 接受的是 `GetStream`，首版按 `VoidCallback` 写导致 2 个编译错误；改为 `sources.listen((_) => setState(...))` + `StreamSubscription` 取消。
2. **恢复用例把顺序请求当成并发**：`_restore` 逐来源顺序 `addSource`，首次断言 `cids == [200, 300]` 时第二个请求还没发出；改为先断言 `[200]`、`complete` 后再断言 `[200, 300]`。
3. **在 widget 测试的 fake async 区里 await 全局写入链挂死**：`DanmakuSessionStore._tail` 是静态链，前序 `test()` 在根 zone 完成过它；在 `testWidgets` 里 await 这条链的微任务不会被推进，测试卡住 6 分钟无失败输出。改为**直接预置 `MemoryDanmakuSessionSink` 的初始内容**，绕过队列。
4. **加载卡片是无限动画**：含 `loading` 来源时 `pumpAndSettle` 永不收敛；改为固定时长 `pump` 并断言“恢复前后文案变化”。
5. **落盘是 fire-and-forget**：断言存储前必须先让队列跑完，否则读到上一条状态；补 `await Future.delayed(20ms)`。
6. **`flutter pub deps --no-dev` 改写了 `.dart_tool/package_config.json`**：把 material_ui 指到 `hosted/pub.dev`，而本地打过补丁的副本在 `hosted/pub.flutter-io.cn`，导致 `mini_scaffold.dart` 报 `Type 'StandardBottomSheet' not found`、14 个测试文件加载失败。**`pubspec.lock` 未被改写**（`git status` 干净）。修复方式：把 `package_config.json` 的 219 条 `pub.dev` 路径改回镜像路径（逐条校验目录存在，全部命中），复跑 `pl_danmaku_controller_test` + `pl_plugin` 32 例通过、全量回到 +213 -2。该文件是本地构建产物，未进仓库；后续不再对该仓库执行任何 pub 子命令。

### 30.9 偏差与限制

| 项 | 说明 |
|---|---|
| `LocalCacheDanmakuSessionSink` 真实 Hive 读写未自动化 | 与 5.4 同一限制：真实 `put/get`、真实 LRU 淘汰与进程重建留 7.2；本轮证据是 codec + Memory sink + 注入失败 sink + 全局队列。 |
| LRU 只在写入时裁剪 | 读取不重排也不裁剪，避免“打开页面就写存储”；`updatedAt` 用设备本地时间，时钟回拨会让 LRU 顺序失真（不影响恢复正确性）。 |
| 恢复是顺序的 | 与批量加载一致，逐来源 `addSource`；多来源大视频的恢复总时长未做并行优化（7.3 压力项）。 |
| 失败配置会保留并每次进入重试一次 | 这是“下次进入再恢复”的实现方式；仍无定时器、无无界重试（用例固定 300ms 内零新请求）。 |
| `_restoredGenerations` 不回收 | 每个目标代次存一个 int，随页面实例销毁释放；长会话（同页切换上百次分 P）内存可忽略但未清理。 |
| 外部“自己发送”不显示举报 | 规格只要求隐藏撤回、复制与其他允许操作可用；本轮选择与原生一致（自己不举报自己），未新增“举报自己的外部弹幕”。 |
| 屏幕列表来源文案未经完整 widget 测试 | `HeaderControl._buildDanmakuList` 依赖 `PlPlayerController`（`Pref/Hive`）无法构造；已抽出 `DanmakuListActions` 覆盖 CID/撤回决策，副标题只在代码层接入。 |
| `reportDanmaku` 的 CID 回退只有代码证据 | 该函数直接调 `DanmakuHttp`，为避免真实写接口未做自动化；表达式与 `DanmakuInteractionTarget.of` 一致（`extra.sourceCid ?? ctr.cid!`），已由后者用例固定语义。 |
| 未验证 | 真机自动恢复与重进、真实 `localCache` 写入/淘汰、PiP 下恢复与重新附着、跨视频弹幕（7.2/7.3）。 |

### 30.10 勾选建议与门禁结论

| 任务 | 建议 | 代码证据 | 测试证据 |
|---|---|---|---|
| 6.1 | **建议勾选** | `session_store.dart` 全局静态队列 + 修订号 + LRU；`model.dart` `DanmakuSessionBook` 版本化与逐条校验；`controller.dart` 五处落盘；`view.dart` 旧 BV flush | 11 例存储 + 1 例 5.4 边界；4 项变异（实例队列/缺偏移落盘/缺 flush/不订阅）全部被抓 |
| 6.2 | **建议勾选** | `controller.dart` `_scheduleRestore/_restore/_partFromSaved`；`view.dart` 订阅 `sources` | 8 例（重进、切 P、无会话、部分失败、无定时重试、切目标丢弃、原生不阻塞、面板可见） |
| 6.3 | **建议勾选** | `danmaku_interaction.dart` + `header_control.dart` 列表副标题；画面层沿用 3.2 | 1 例渲染字段 + 3 例屏幕列表 |
| 6.4 | **建议勾选** | `DanmakuInteractionTarget`、`VideoDanmakuActions` 重构、`reportDanmaku` 来源 CID 回退 | 9 例动作集 + 5 例交互（全部 mock，无真实写接口） |

**门禁结论：6.1～6.4 的代码与自动化证据齐备，未发现阻塞问题；`analyze` 0 error/0 warning、格式 0 变更、OpenSpec valid、全量仅剩基线那 2 例既有失败。** 是否最终勾选仍需独立评审核对；第 7 章（真机、压力、场景矩阵）尚未开始，`LocalCacheDanmakuSessionSink` 真实读写与 PiP/真机恢复仍标为未验证。

进入 7.x 前建议先做的两件事：

1. 在真机上确认“退出应用→重进同一 CID”能恢复来源与偏移，并确认同 BV 另一 P 不会串配置（30.9 未验证项）。
2. 7.3 压力项补“多来源恢复”的时长与内存观测：当前恢复是顺序的，来源多时会明显长于批量并发加载。

---

## §31 6.x 独立复核（2026-12-02）

> 本节是独立复核结论；**§30 的“6.1～6.4 未发现阻塞问题”被本节推翻，保留历史记录**。复核时工作区无未提交改动，临时复现用例运行后已删除，未把复核用例混入交付。

### 31.1 复核结论

| 任务 | 独立结论 | 依据 |
|---|---|---|
| 6.1 | **建议通过**（存储/编解码/写入队列/LRU 自身范围） | 11 例存储用例通过；全局静态队列、修订号、逐条校验和“只存元数据”有代码与测试；`read` 不等待写入队列属于 6.2 的消费时序风险，见 31.5 |
| 6.2 | **不通过（阻塞）** | 两个可复现缺陷：恢复中途落盘会截断尚未恢复的来源；清空来源不会取消正在进行的恢复，剩余来源会被重新加入 |
| 6.3 | **建议通过（自动化范围）** | 外部 item 字段与原文用例通过；屏幕列表 CID/撤回决策有 3 例；副标题与 `reportDanmaku` 仍只有代码证据 |
| 6.4 | **建议通过（自动化范围）** | 9 例动作集 + 5 例交互全部使用 mock；外部来源 CID/原始 ID、原生回退和外部隐藏撤回均有断言；真实写接口未调用 |

**6.x 整体不放行**。`tasks.md` 的 6.1～6.4 复选框本轮未改动；建议先修 31.3、31.4 并补回归用例，再重新复核 6.2（以及受影响的 6.1 读取时序）。

### 31.2 独立命令与真实结果

| 命令 | 结果 |
|---|---|
| `flutter test --no-pub test/pages/video/danmaku_merge test/plugin/pl_player -r compact` | **+168 全过**（133 基线 + 5.x 新增 + 6.x 新增；与报告 154+14 一致） |
| `flutter test --no-pub test/pages test/utils test/plugin -r compact` | **+213 -2**；2 例固定为既有 `deleted_account_test.dart`：`late account changes cannot recreate a deleted account`、`delete tombstone is active before asynchronous deletion completes` |
| `flutter analyze --no-pub` | **38 issues，0 error**（全部为既有 info，与基线一致） |
| `dart format --output=none --set-exit-if-changed`（26 文件） | **0 changed** |
| `openspec validate add-multi-source-danmaku --type change --strict --no-interactive` | **valid** |

复核临时用例（已删除，不在仓库中）：

```text
# 1) 恢复中途落盘
stored sources after first restore: [200]
Expected: [200, 300, 400]

# 2) 恢复中清空
calls after clear: [200, 300], sources: [300]
Expected: calls [200], sources []

# 3) read 绕过未完成写入
read bypasses a pending save  ...  All tests passed
# 断言：store.save(session) 尚未完成时，store.read(target) 返回 null（旧快照）
```

### 31.3 阻塞缺陷 A：恢复逐条落盘会截断未恢复来源

**代码路径**：`controller.dart` 的 `_restore()` 从 `sessionStore.read(target)` 得到完整会话后，逐条 `await addSource(...)`；`addSource()` 成功或失败都会调用 `_persistSession()`（约 237～256 行），而 `_persistSession()` 用**当前 `sources`** 构造 `DanmakuTargetSession` 并异步保存（约 406～415 行）。恢复开始时 `sources` 是空的，因此第一条恢复成功时只写回第一条；若进程在后续来源下载期间退出，或后续恢复被中断，存储中只剩已恢复的前缀。

**复现**：预置目标会话 3 个来源（200/300/400），让 200 先完成、300 仍挂起；在 200 成功后检查 sink，实际：

```text
stored sources after first restore: [200]
```

期望仍保留 `[200, 300, 400]`。这不是测试夹具问题：`session_restore_test` 的 partial-failure 用例只在**全部恢复结束**后断言 3 条，没有覆盖“恢复一半退出/落盘”的中间态；生产上大来源恢复耗时较长，用户退出或系统回收进程时就会丢配置。

**修复方向（建议）**：恢复期间不要用当前前缀覆盖整本会话；把尚未处理的 saved sources 与 `sources` 合并后再持久化，或恢复期间暂停持久化、结束时一次性写入完整集合。清空/移除与恢复并发时同样要合并，不能简单“最后写入覆盖”。补用例：恢复第一个来源成功后立刻杀掉/丢弃控制器，重进仍能恢复剩余来源；恢复失败后进程退出也不能丢后面的配置。

### 31.4 阻塞缺陷 B：清空来源不会取消恢复循环

**代码路径**：`_restore()` 只在每轮开始时检查 `_disposed`、`_generation` 和 `_target.cid`（约 376～380 行）；`clearSources()` 取消来源 token、清空 `sources` 并落盘（约 325～338 行），但**没有递增 generation，也没有恢复专用的取消标记**。当前 `addSource` 因 token 取消返回后，`_restore` 的循环仍继续处理下一个 saved source；`sourceById` 已被清空，于是剩余来源又被重新加入。`view.dart` 的 `_confirmClear()`（约 1288～1316 行）直接调用 `clearSources()`，没有先取消恢复。

**复现**：预置 200/300 两个来源，200 仍在加载时调用 `controller.clearSources()`，再完成 200；实际：

```text
calls after clear: [200, 300], sources: [300]
```

期望不再请求 300，`sources` 为空。清空是 4.4 的明确管理操作，恢复又属于规格“来源加载、索引和恢复 SHALL 分段推进并允许取消”（`specs/multi-source-danmaku/spec.md` 第 222 行）的范围；当前实现让清空在恢复期间失效。

**修复方向（建议）**：引入恢复 epoch / restore token；`clearSources()`（以及需要终止恢复的显式操作）递增 epoch 或取消 token，`_restore` 在 `await addSource` 返回后、启动下一轮前都检查；必要时让 `clearSources()` 也取消 `_restoreFuture` 的后续工作。补用例：恢复第一个来源期间清空，断言不再请求第二个来源、`sources` 为空、存储中目标会话被删除；再补“清空后手动添加来源不会被旧恢复覆盖”。

### 31.5 非阻塞但需在 6.2 一并处理的时序风险

1. **`read()` 不等待静态写入队列**：`session_store.dart` 的 `read()` 直接 `_sink.read()`（83～89 行），而 `_persistSession()` 是 fire-and-forget。临时用例已证明 `save()` 未完成时 `read()` 返回旧快照。快速“添加来源→退出→立即重进”或“修改偏移→重建控制器”可能恢复旧配置；不必把它单独升级为阻塞，但修复 31.3 时应让恢复读取经过写入队列，或提供 `readLatest()` 并 await 队列。
2. **`_enqueue` 只捕获 `read/write`**：`mutate(book)` 和 `book.trim()` 在 try 外（约 111～114 行）；同步异常会让静态 `_tail` 进入 error，后续 `.then` 不再执行，和“永不中断”的注释不一致。正常校验数据不应抛错，但应把同步步骤也包进 catch，或给 `_tail` 挂兜底。
3. **读取不裁剪 LRU**：`trim()` 只在写入时执行；旧数据或手工写入可让 `read()` 返回超过 20 个目标。若规格的“最近 20 个”只约束写入可接受，否则读取也应裁剪。
4. **`sourceCid ?? targetCid` 回退**：`DanmakuInteractionTarget.of` 与 `header_control.reportDanmaku` 都采用该表达式。生产 `view.dart` 的外部条目同时写入 `sourceId` 与 `sourceCid`，正常不会为空；但外部 item 若 `sourceId` 非空而 `sourceCid` 为空，会退回目标 CID，违反“不使用当前目标 CID”。建议在构造/解析处断言，或对外部且无 `sourceCid` 的条目拒绝写请求并补异常用例。
5. **真实 `LocalCacheDanmakuSessionSink`、PiP 恢复重附着、真机退出重进**仍未自动化，继续由 7.2/7.3 承担；本轮不以代码证据替代真机结论。

### 31.6 门禁结论

**6.1** 的存储实现与用例自身通过；**6.2 因 31.3、31.4 两个可复现缺陷不通过**；**6.3/6.4** 的自动化证据通过，保留 31.5 第 4 条与真实写接口未测的限制。**6.x 整体不放行，6.2 复选框保持未勾选**；修复后需重跑 31.2 的全部命令，并新增“恢复一半退出不截断”“清空取消恢复”“未完成保存后立即重进读取最新”三类回归。

---

## §32 6.2 阻塞修复与回归（2026-12-02）

> 本节回应 §31.3、§31.4，并一并处理 §31.5 第 1、2 条与一处同源的修订号撞号。本轮**改动了生产代码**（§31 只补了文档），`tasks.md` 的 6.x 仍未勾选，等待独立复核。

### 32.1 范围与改动文件

| 文件 | 改动 |
|---|---|
| `lib/pages/video/danmaku_merge/controller.dart` | 恢复 epoch（`_restoreEpoch`）、恢复剩余项（`_restorePending`）与落盘合并（`_sessionSources`）、来源修订号改为单调序列（`_revisionSeq`） |
| `lib/pages/video/danmaku_merge/session_store.dart` | 新增 `readLatest()` 与在途计数 `_inFlight`；`_enqueue` 把 `mutate` / `trim` 纳入同一 `catch` |
| `test/pages/video/danmaku_merge/session_restore_test.dart` | +4 例（恢复一半不截断 / 清空终止恢复 / 清空后手动重加不被旧恢复覆盖 / 未完成保存后重进读最新） |
| `test/pages/video/danmaku_merge/session_store_test.dart` | +1 例（`readLatest` 等队列） |

### 32.2 §31.3 修复：恢复期间的落盘改为合并

恢复开始时把“尚未开始恢复”的已保存来源留在 `_restorePending`，循环每轮 `removeAt(0)` 消费一条；`_persistSession()` 不再直接用当前 `sources`，而是 `_sessionSources()`：当前来源 + 剩余项，按 CID 去重。

- 为什么不是“恢复期间不落盘”：设计第 12 节要求成功/失败/偏移/移除/清空都落盘，暂停会连带丢掉用户在此期间改的偏移。
- 为什么只并入“剩余项”而不是整本旧会话：用户清空或移除的来源必须真的消失。清空时 `_restorePending` 被置空，落盘即为空列表，`DanmakuSessionBook.upsert` 据此删除该目标。
- 去重按 CID（`_upsertSource` 与解码校验的判重键一致），因此“恢复期间用户手动添加同一来源”不会写两条。

**与 §31.3 复现同一路径的实测值**（预置 200/300/400，只完成 200 后读存储）：

```text
stored sources after first restore: [200, 300, 400]   // §31.3 修复前为 [200]
```

### 32.3 §31.4 修复：恢复 epoch 让清空真正终止循环

`generation` 只表达“目标变了”，而清空是同一目标内的管理操作，因此新增独立的 `_restoreEpoch`：

- `clearSources()`、`switchTarget()`、`dispose()` 都 `_restoreEpoch++` 并丢弃 `_restorePending`；
- `_restore()` 在**每次 `await addSource()` 返回后、启动下一条前**都过 `_isRestoreCurrent(generation, epoch, target)`（`_disposed` / generation / epoch / target.cid 四者全等）；
- `finally` 里用 `identical` 只清理自己那一轮，避免切目标后旧轮把新一轮的 `_restorePending` 清掉。

`view.dart` 的 `_confirmClear()` 无需改动：清空的语义现在由 `clearSources()` 自身保证。

**与 §31.4 复现同一路径的实测值**（预置 200/300，200 加载中清空）：

```text
calls after clear: [200], sources: []                 // §31.4 修复前为 [200, 300] / [300]
```

### 32.4 顺带处理（原 §31.5 第 1、2 条 + 修订号撞号）

1. **`readLatest()`**：`_restore()` 改用它，先等应用级写入队列再读，覆盖“改偏移/来源成功 → 退出 → 立刻重进读旧快照”。实现上**只在有在途写入时才碰静态链**（`_inFlight > 0`），否则直接返回 `read()`：静态 `_tail` 是跨实例共享的，空闲链条可能在上一个调用方（widget 测试的 fake async 区）之外完成，等它没有语义收益，反而会挂住 `pump`。
2. **`_enqueue` 兜底**：`mutate(book)` 与 `book.trim()` 移入 `try`，与“队列永不中断”的注释一致；读取失败仍然跳过本次写入（不会用空书覆盖既有会话）。
3. **修订号改为单调序列**：原实现按来源 `+1`，清空或移除后重新添加会重新从 1 计数，与仍在途的旧任务撞号——`isCurrent()` 误判为“当前”，把新来源的状态覆盖成 `cancelled`。改为 `++_revisionSeq` 后，`revisionOf()` 的对外语义（单调递增）不变。

### 32.5 新增用例

| 用例 | 断言要点 |
|---|---|
| `a half-finished restore never truncates the stored session` | 只完成 200 时存储仍为 `[200,300,400]`；随后重进能把三条全部恢复 |
| `clearing sources stops the rest of the restore` | 清空后 `server.cids == [200]`、`sources` 为空、`snapshotOf` 为空、存储中该目标被删除 |
| `a manual re-add after clear is not clobbered by the stale restore` | 清空后手动重加 200，旧恢复结果迟到时新来源仍是 `loading`（覆盖为 `cancelled` 即失败），被清掉的 300 不回来 |
| `a reopen right after an unfinished save reads the latest config` | 偏移写入被 `beforeWrite` 挡住时同步读仍为 0，重进恢复后取到 2000 |
| `readLatest waits for an unfinished save`（store 层） | 同步 `read()` 为 `null`，`readLatest()` 返回刚保存的会话 |

### 32.6 变异验证（证明新用例有牙）

| 变异 | 结果 |
|---|---|
| `_persistSession` 改回 `sources.toList()`（去掉合并） | `a half-finished restore never truncates...` 失败，其余通过 |
| `_isRestoreCurrent` 去掉 `_restoreEpoch == epoch` | `clearing sources stops...` 与 `a manual re-add after clear...` 均失败（前者等在 `restoreFuture` 上超时） |
| 修订号改回 `(_revisions[sourceId] ?? 0) + 1` | `a manual re-add after clear...` 失败：`Expected: loading / Actual: cancelled` |

### 32.7 命令与真实结果

| 命令 | 结果 |
|---|---|
| `flutter test --no-pub test/pages/video/danmaku_merge test/plugin/pl_player -r compact` | **+173 全过**（§31 的 168 + 本轮 5 例） |
| `flutter test --no-pub test/pages test/utils test/plugin -r compact` | **+218 -2**；2 例仍是既有 `deleted_account_test.dart`（`late account changes cannot recreate a deleted account`、`delete tombstone is active before asynchronous deletion completes`） |
| `flutter analyze --no-pub` | **38 issues，0 error**（与基线一致） |
| `dart format --output=none --set-exit-if-changed`（本轮 4 个改动文件） | **0 changed** |
| `openspec validate add-multi-source-danmaku --type change --strict --no-interactive` | **valid** |

### 32.8 偏差与限制

1. 全仓 `dart format lib test` 报 1 个**既存**漂移文件 `lib/pages/video/introduction/pgc/controller.dart`（本轮未触碰，与 26 文件基线口径不同是因为本次扫了全仓）；已按基线口径只校验本轮改动文件。
2. `readLatest()` 的 `_inFlight == 0` 快路径是**观测到的事实约束**而非规避：widget 测试的 fake async 区里若真有在途写入，等待静态链会挂住 `pump`。现有 widget 用例都直接预置数据，未触发；若将来要在 fake async 下测“恢复等待落盘”，应显式用 `tester.runAsync`。
3. 恢复仍是**顺序**的（未改并发）：来源多时总时长随条数线性增长，7.3 的性能观测口径不变。
4. `_restorePending` 只覆盖“尚未开始”的来源；已失败来源留在 `sources` 里照常合并，因此“失败后退出”不会丢配置（`a partially failed restore isolates the failing source` 仍通过）。
5. 真实 `LocalCacheDanmakuSessionSink`、PiP 重附着、真机“退出→重进”仍未自动化，继续由 7.2/7.3 承担。
6. §31.5 第 3、4 条（读取不裁剪 LRU、外部 `sourceCid` 为空回退目标 CID）本轮**未处理**，维持非阻塞风险记录。

### 32.9 勾选建议

`6.1`/`6.3`/`6.4` 维持 §31 的“建议通过”；`6.2` 由“不通过”改为**待独立复核**：两项阻塞已有代码修复、5 条回归与 3 组变异证据，但按 §31 的口径，复核结论不由修复方给出。建议复核重点：两个新用例能否真正拦住回退；恢复期间 `removeSource`/`applyOffset` 与合并逻辑组合后的存储内容是否符合预期。`tasks.md` 的 6.x 复选框本轮**未勾选**。

---

## §33 第十四轮独立复核：6.2 阻塞修复复核（2026-12-02）

> 本节由未参与 6.x 实现的独立评审追加，只读复核，**未修改生产代码、测试与 `tasks.md` 复选框**。§31、§32 原文完整保留（含其失败记录与未验证项），本节只追加结论。
> 本轮临时复现用例 `test/pages/video/danmaku_merge/zz_review_tmp_test.dart`（13 例）运行后已删除；生产代码改动仅用于变异验证，每次均从 sha256 备份还原并复核校验和（见 33.4）。最终 `git status` 回到 §32 的 5 个文件。

### 33.1 复核方法与边界

- 先按顺序读 proposal / design / 两份 spec / tasks / EXECUTION_GUIDE / verification（§30～§32）。
- 再读工作区差异（`git diff`）：`controller.dart` +88、`session_store.dart` +40、`session_restore_test.dart` +186、`session_store_test.dart` +13、`verification.md` +175。
- 独立复现：不复用 §32 的用例，按 §31.3/§31.4 的描述重写夹具（自建 `_Server`/`_sink`），并对 `_sessionSources()` 做 7 组组合攻击。
- 变异验证：3 组指定变异 + 2 组附加变异（`finally` 的 `identical`、`readLatest`），逐一记录失败用例与断言。
- 未重审 1.x～5.x；未调用真实点赞/举报/撤回；未跑 `pub get`；未做真机/PiP/真实 `localCache`（仍为未验证）。

### 33.2 A. 任务结论表

| 任务 | 结论 | 代码与测试证据 |
|---|---|---|
| 6.1 会话存储 | **通过** | `session_store.dart:76-141` 静态 `_tail`/`_issued`/`_applied`/`_inFlight` + 读-改-写全在队列内；`model.dart:444-526` `DanmakuSessionBook` 版本化/逐条校验/LRU；`readLatest` 新增（`:102-107`）。11 例存储用例全过；变异「实例队列」在 §30 已被抓；本轮新增实测：`read()` 绕过入队写入、`readLatest()` 等待（33.6 R4）。 |
| 6.2 自动恢复 | **通过** | `controller.dart:391-432` `_scheduleRestore/_restore/_isRestoreCurrent`、`_restoreEpoch`（`:81`）、`_restorePending`（`:87`）、`_sessionSources`（`:469-478`）；`clearSources/switchTarget/dispose` 各递增 epoch（`:150/350/370`）。§31.3、§31.4 两个阻塞已独立复现为**已修复**（33.3），7 组组合攻击无缺陷（33.5）。 |
| 6.3 来源字段消费 | **通过（自动化范围）** | `pages/danmaku/view.dart:148-190` 三字段同源于一个 `sourceRef`、正文用 `e.content`；`external_render_fields_test` 通过。副标题仍只有代码证据（`:1569-1579`），见 33.10-3。 |
| 6.4 来源 CID 交互 | **通过（自动化范围）** | `danmaku_interaction.dart:32-40` 解析器、`header_control.dart:1585-1601` 列表、`pl_player/view/view.dart:2297-2306` 点击菜单；9+5 例 mock 全过。**但举报路径未被这些断言约束**（33.10-4），记为中级问题。 |

6.x 整体：**可放行**（见 33.14/33.15），附 2 项进入 7.x 前建议处理、1 项测试缺口。

### 33.3 §31.3 / §31.4 独立复现（本轮实跑）

复现夹具与 §32 不同（自建 server/sink，按 §31 描述设置 200/300/400），输出为实测打印：

```text
# R1（§31.3）：预置 200/300/400，只让 200 完成
R1 stored after first restore: [200, 300, 400]      # §31 修复前为 [200]
# 随后 dispose 重进：calls [200, 300, 200] → 300 → 400，三条全部 ready
# 断言 reopened.sources == [200,300,400]、三条均 isReady —— 通过

# R2（§31.4）：预置 200/300，200 加载中 clearSources()
R2 calls after clear: [200]                        # §31 修复前为 [200, 300]
# 断言 sources 为空、snapshotOf('BV1source:200') 为 null、存储中该目标键消失 —— 通过
```

结论：§32.2、§32.3 的两项修复在**独立夹具**下同样成立，不是用例与实现共谋的结果。

### 33.4 变异验证（证明新用例有牙）

每次变异前备份、变异后还原并比对 sha256（controller `df9169aa…`、session_store `865d1d2b…`，还原后完全一致）。命令均为 `flutter test --no-pub test/pages/video/danmaku_merge -r expanded`。

| # | 变异 | 失败用例（实测） | 失败断言/现象 |
|---|---|---|---|
| 1 | `_persistSession` 改回 `sources.toList()` | `session_restore_test: a half-finished restore never truncates the stored session`；同时我的 R1 也失败 | `Expected: [200, 300, 400] / Actual: [200]`（精确命中 §31.3 症状） |
| 2 | `_isRestoreCurrent` 去掉 `_restoreEpoch == epoch` | `clearing sources stops the rest of the restore`、`a manual re-add after clear is not clobbered by the stale restore`；我的 R2、R3d 同样失败 | 两例都是 **30s 超时**（`await restoreFuture` 等不到结束），不是断言失败 |
| 3 | 修订号改回 `(_revisions[sourceId] ?? 0) + 1` | `a manual re-add after clear is not clobbered by the stale restore` | `Expected: loading / Actual: cancelled`（精确） |
| 4（附加） | `finally` 去掉 `identical` 判断（无条件 `_restorePending = null`） | **仓库现有用例无一失败**；仅我的 R3e 精确断言失败 | 我的断言：切目标后新一轮 400 就绪、500 未开始时存储为 `[400]`（期望 `[400,500]`），即**新目标会话被旧轮 finally 瞬时长截断** |
| 5（附加） | `readLatest` 改为直接 `read(target)` | `a reopen right after an unfinished save reads the latest config`（`Expected: [200] / Actual: [200,200]`）、`readLatest waits for an unfinished save`（`Expected: not null / Actual: <null>`） | 两例精确命中 |

结论：
- 指定的 3 组变异**都会被抓**，且 1、3 是精确断言，2 是超时（见 D 的第 2 条评价）。
- **`identical` 保护分支目前没有任何回归测试**：把它删掉，仓库 170 例全绿，只有临时断言能发现瞬时长截断。当前代码是对的，但这是本轮唯一“实现正确、测试未保护”的点（问题 P3）。

### 33.5 `_sessionSources()` 与并发操作组合（逐项结论）

| 项 | 操作 | 实测结果 | 结论 |
|---|---|---|---|
| a | 恢复中 `removeSource(已就绪 200)`（300 仍在加载） | `sources=(300) stored=[300]`；200 不再回到存储 | 正确：不复活已移除来源，不截断正在加载的 300 |
| b | 恢复中 `applyOffset(200, 5000)` | `stored=(200:5000, 300:0)`，200 就绪后仍为 5000 | 正确：不丢偏移、旧值不覆盖新值 |
| c1 | 恢复中手动 `addSource(同一 CID 200)` | `sources=(200,300) stored=[200,300]` | 正确：无重复 CID；旧恢复结果按 cancelled 丢弃，手动任务胜出 |
| c2 | 恢复中手动 `addSource(新 CID 500)` | `stored=[200,500,300]` | 正确（集合正确）；顺序变为“当前 + 剩余”，与保存顺序不同，规格未约束顺序，仅记录 |
| d | 清空后立刻手动重加 200 | `calls=[200,200]`、`stored=[200]` | 正确：被清掉的 300 不复活，旧恢复不写回 |
| e1 | 恢复中 `switchTarget(101)` | `old=[200,300] next=[400,500] calls=[200,400,500]`；且 400 就绪临界点存储为 `[400,500]` | 正确：旧目标不截断、新目标不串入旧来源、300 不续跑（`identical` 变异下此临界点会退化为 `[400]`） |
| e2 | 恢复中 `dispose()` | `stored` 保持 `[200,300]`、`calls=[200]` | 正确：无迟到写入、无异常 |
| f | 全部恢复完成后的存储内容与顺序 | `order=(200:2000, 300:-1000, 400:0)`、bvid 顺序一致 | 正确：内容/偏移/顺序与保存一致 |
| g | 失败来源保留与下次重试 | 300 失败后 `stored=[200,300]`；重进 `calls=[200,300,200,300]` | 正确：失败配置保留、下一轮整轮重试、无定时重试 |

未发现「截断 / 复活 / 旧目标来源写入新目标 / 丢偏移 / 重复 CID」五类缺陷。

### 33.6 `readLatest` / `_inFlight` 审查

- **静态队列跨实例语义**：`_tail`/`_issued`/`_applied`/`_inFlight` 均为 static，两个 `DanmakuSessionStore` 实例共享同一条链与同一组计数，符合设计 §14「不能仅在各控制器实例内部串行」（`session_store.dart:76-83`）。
- **`_inFlight == 0` 快路径是否可能读到未落盘数据**：实测不会。`_enqueue` 在**调用栈内同步**执行 `_inFlight++`，而 `_persistSession` → `_saveSession` → `save` → `_enqueue` 之间没有 await，因此「落盘刚发起 → 立刻重进读」时计数必然 >0。R4 实测：`save()` 刚返回 future 时 `read()` 为 `null`，`readLatest()` 会挂起直到 gate 放行再返回新值。
- **是否越过「已入队未执行」的写入**：不会，同上；R4 的 `resolved == false` 断言覆盖了这一点。
- **队列同步异常是否让 `_inFlight` 永久 >0**：`mutate`/`trim` 已移入 `try`，`finally` 必减；读失败、写失败、修订号跳过三条路径实测都能回落（R7 第一例：失败 sink 之后 `readLatest` 2s 内返回，未挂死）。
- **残留风险（低）**：若 `_sink.write` 永不完成，`_inFlight` 停在 >0、`_tail` 永不 resolve，`readLatest` 无超时 → **所有实例的自动恢复都会永久停摆**（R7 第二例实测 `TimeoutException`）。真实 `LocalCacheDanmakuSessionSink` 是 Hive `put`，正常会完成，故不阻塞；但这是「一个挂死的写拖死全部恢复」的单点，建议 7.3 观察或给 `readLatest` 加兜底超时。
- **fire-and-forget 是否仍可能旧覆盖新**：不会。快照在 `_persistSession()` 调用时同步生成并同步入队，入队顺序 == 内容顺序；队列内 `read → mutate → write` 串行且 `revision < _applied` 兜底。跨实例同目标仍是「最后写入生效」，与设计一致（同目标只应有一个控制器）。

### 33.7 `_revisionSeq` 审查

- 全局单调序列（`controller.dart:219`）覆盖所有路径：`addSource`（含恢复、手动、重试）都取 `++_revisionSeq`；`clearSources`/`removeSource`/`switchTarget` 会 `_revisions.remove/clear`，此时 `(_revisions[id] ?? 0) == revision` 必然为假（revision ≥ 1），旧任务一律判为过期 —— 不会再出现 §32.4-3 描述的撞号。
- `_revisionSeq` 不随目标重置，因此不存在跨目标同号；e1/e2 实测无串号提交。
- `revisionOf()` 语义变化：由「按来源自增」变为「全局序列的当前值」。`merge_controller_test:208` 断言 `revisionOf('BV1source:200') == 2` 仍成立（该用例只加了两次同一来源，取到 1、2）。副作用：同一控制器里若先加 300 再加 200，`revisionOf(200)` 会是 2 而非 1；`switchTarget` 后返回 0。生产代码无消费者（仅测试使用），**不构成缺陷**，但已不再是「每来源修订号」，若后续有人按旧语义使用需注意。
- `_revisionSeq` 无回收上限，`int` 溢出在可预见使用下不可达。

### 33.8 `_restore` / `_isRestoreCurrent` 检查点审查

| 检查点 | 位置 | 覆盖情况 |
|---|---|---|
| `readLatest` await 之后 | `:405` | ✅ 有（切目标/清空发生在等待期间会被拦下） |
| 每轮 `addSource` 之前 | `:415`（while 顶部） | ✅ 有 |
| `addSource` 返回后、启动下一条前 | 同 `:415`（下一轮顶部） | ✅ 有（`clearSources` 后不再请求下一条，R2 实测） |
| `sourceById` 命中 `continue` | `:418` | ✅ 安全：`continue` 回到 `while` 顶部即过检查；且被跳过的 saved 项仍在 `sources` 中，落盘不丢 |
| `finally` 的 `identical` | `:421-424` | ✅ 逻辑正确，但**无回归测试**（变异 4 存活，见 P3） |
| 恢复失败/取消是否继续下一条 | `:414-419` | 失败（network/解析）按设计继续下一条（失败隔离）；取消类结果必然伴随 generation/epoch 变化 → `_isRestoreCurrent` 为假 → 立即 return。唯一「取消但仍继续」的情形是同一 CID 被手动刷新（epoch 未变），此时继续是正确的 |
| `_restoreFuture` 未捕获异常 | `:396`、`:419` | ⚠️ `_restore` 只有 `try/finally` 没有 `catch`。R5 实测：宿主 `attachExternalSource` 抛错时 `restoreFuture` 以 `StateError` 结束、**剩余来源不再恢复**（`calls=[200]`，300 未恢复）。生产侧 `_scheduleRestore` 只赋值不 await，按 Dart 语义该错误会成为未捕获异步错误（**该上报行为未单独实测**）。真实宿主 `attachExternalSource` 只 `return false` 不抛错，故判为低风险（P4） |

### 33.9 回归核对（6.x 直接相关）

| 项 | 结论 | 依据 |
|---|---|---|
| 原生弹幕加载不被恢复阻塞 | 通过 | `session_restore_test: native danmaku loading is not blocked by the restore` 通过；构造函数 `_scheduleRestore()` 不 await（`:52-53`） |
| 每个 generation 只恢复一轮 | 通过 | `_restoredGenerations` 集合（`:75/391-397`）；`switchTarget/dispose` 各自 `_generation++`；`cid` 赋值点仅在切 P/切集（`ugc/controller.dart:561`、`pgc/controller.dart:303`），GetX `RxInt` 同值不发射，不会产生重复 generation |
| 无定时重试 | 通过 | 全文件无 `Timer`/`Future.delayed` 循环；`a failed restore never retries on a timer`（300ms 零新请求）通过 |
| 失败隔离 | 通过 | `a partially failed restore isolates the failing source`、R3g 均通过 |
| 恢复顺序执行（已知偏差） | 记录，不作为缺陷 | `_restore` 逐条 `await addSource`，与 §30.9/§32.8-3 一致，性能观测留给 7.3 |
| PiP/视图重建不重复下载（代码层） | 通过（代码层） | `attachPlayback`（`:128-140`）只重放已就绪快照，不调用 `_scheduleRestore`；`detachPlayback` 只清 `_host`；`pages/danmaku/view.dart:71/90-95/201` 只在挂载/换控制器/卸载时 attach/detach。**真机 PiP 未验证** |
| 无跨视频弹幕 | 通过（自动化） | e1/R3e：旧目标不写入新目标；R1：重进只恢复自身会话 |

### 33.10 §31.5 遗留处理

1. **第 3 条「读取不裁剪 LRU」——「只约束写入」可接受**。规格原文是「按 `updatedAt` 最多保留最近 20 个目标」，`trim()` 在**每一次写入**都执行（`session_store.dart:129`），因此稳态一定 ≤20；`read()` 返回超量只可能来自手工写入/旧版本数据，影响是内存与下拉列表长度，不涉及正确性。**判定：接受为低风险，不阻塞 6.1**。建议 7.4 记录一条「外部写入不裁剪」的限制说明即可。
2. **第 4 条（`sourceCid` 为空回退 `targetCid`）——最小复现已完成**：

```text
# 构造 sourceId 非空、sourceCid 为空的 VideoDanmaku，targetCid = 100
R6 cid=100 isExternal=true canRecall=false
# 期望 200（来源 CID），实际 100（目标 CID）→ 违反 spec「不使用当前目标 CID 代替」
```

   但生产路径**不可达**：`DanmakuSourceRef.cid` 是 `required int`（`model.dart:52-60`），`pages/danmaku/view.dart:160-162/184-186` 的 `sourceId` 与 `sourceCid` 同源于同一个 `sourceRef`，`sourceId != null` 必然意味着 `sourceCid != null`。**结论：不阻塞 6.4 勾选，也不必须在 7.4 前修复**；建议作为硬化项（构造处断言 or 外部条目缺 `sourceCid` 时拒绝写请求）随 7.x 一并处理，或在 7.4 明确「以 `DanmakuSourceRef` 不变式为前提」。
3. **6.3「副标题只有代码证据」缺口——可接受**。副标题是纯展示（`来源：<title|cid>`，`header_control.dart:1569-1579`），不参与过滤/CID 选择；构造它需要 `PlPlayerController`（Pref/Hive），与 §30.9 记录一致。风险仅是文案/布局，7.2 真机可目视覆盖。
4. **6.3/6.4「`reportDanmaku` 只有代码证据」——比 §31 描述更严重，见 P2**：`onReport` 回调**丢弃了已解析的 `target`**，`reportDanmaku` 内部用 `extra.sourceCid ?? ctr.cid!` 重算（`header_control.dart:269`、`:1597-1601`；`pl_player/view/view.dart:2302-2306`）。因此「外部举报传 cid=200」那几条断言只验证了被丢弃的值，**不能拦住 `reportDanmaku` 的 CID 回归**。判定：不阻塞 6.4（当前两处表达式一致、R6 已固定解析器语义），但属于「测试提供了虚假保证」，建议 7.4 前把 `reportDanmaku` 改为接收 `DanmakuInteractionTarget`（或 `cid` 与 `id` 参数），一处改动即让既有 mock 断言真正生效。

### 33.11 B. 问题清单

| 级别 | 位置 | 复现步骤 | 期望 / 实际 | 违反条款 |
|---|---|---|---|---|
| 中 | `lib/pages/video/widgets/header_control.dart:1597-1601`、`lib/plugin/pl_player/view/view.dart:2302-2306`、`:245-274` | 看 `onReport` 回调：参数 `target` 未被使用，`reportDanmaku` 内部重算 cid；`video_danmaku_actions_test` / `danmaku_interaction_test` 断言的是这个被丢弃的 `target.cid` | 期望测试能约束真实请求 CID；实际请求 CID 由另一处表达式决定，测试覆盖不到 | spec「外部弹幕操作使用来源身份」的**验证充分性**（功能行为本身正确） |
| 低 | `lib/pages/video/danmaku_merge/controller.dart:421-424` | 变异：`finally` 去掉 `identical` → 仓库 170 例全绿；临时用例在「切目标后新一轮 400 就绪、500 未开始」时读到 `[400]`（期望 `[400,500]`） | 期望该保护有回归测试；实际无 | §32.3 自称的「避免旧轮清掉新一轮 `_restorePending`」缺测试保护 |
| 低 | `lib/pages/video/danmaku_merge/controller.dart:399-425`、`:396` | 让宿主 `attachExternalSource` 抛错（R5）：`restoreFuture` 以 `StateError` 结束，`calls=[200]`，300 不再恢复 | 期望单来源异常被隔离、继续下一条；实际中断整轮 + 未捕获异步错误（生产宿主不抛错，故低） | spec「失败隔离」「恢复 SHALL 分段推进并允许取消」的健壮性 |
| 低 | `lib/pages/video/danmaku_merge/session_store.dart:102-107` | 让 `_sink.write` 永不完成（R7 第二例）：`readLatest` 500ms 超时 | 期望有兜底或超时；实际所有实例的恢复永久等待 | 设计 §14「写入不得互相覆盖」的可用性边界 |
| 低 | `lib/pages/video/danmaku_merge/session_store.dart:86-92` | 手工构造 >20 个目标的存储后 `read()` | 期望 ≤20（若把 LRU 视为读约束）；实际可能 >20（写入时必裁剪） | spec「最近 20 个目标」措辞，判定可接受（33.10-1） |
| 低 | `lib/pages/video/widgets/danmaku_interaction.dart:36`、`header_control.dart:269` | R6：`sourceId` 非空、`sourceCid` 为空 → cid 回退 100 | 期望 200；实际 100（生产不可达） | spec「不使用当前目标 CID 代替」（33.10-2） |
| 低 | `lib/pages/video/danmaku_merge/controller.dart:123`、`:219` | 先加 300 再加 200 → `revisionOf('BV1source:200') == 2` | 语义由「每来源」变为「全局序列」，仅测试使用 | 无（§32.4-3 的有意变更，记录即可） |

阻塞级、高优先级：**0 项**。§31.3、§31.4 的两个阻塞确认已修复。

### 33.12 C. 门禁表（本轮实跑）

| 命令 | 实际输出摘要 | 与基线差异 |
|---|---|---|
| `flutter test --no-pub test/pages/video/danmaku_merge test/plugin/pl_player -r compact` | `00:13 +173: All tests passed!` | 与 §32.7 的 +173 一致，无新增失败 |
| `flutter test --no-pub test/pages test/utils test/plugin -r compact` | `00:14 +218 -2: Some tests failed.` | 与 §32.7 一致；`-2` 经单独复跑确认为 `deleted_account_test.dart` 的 `late account changes cannot recreate a deleted account`、`delete tombstone is active before asynchronous deletion completes`（该文件仅此 2 例，均失败）→ **既有失败，无新增** |
| `flutter analyze --no-pub` | `38 issues found. (ran in 21.8s)`；`grep -c '^ *error'` = 0、`warning -` = 0；`grep -E 'danmaku_merge|session_store'` **无输出** | 与基线 38 / 0 error 一致，改动文件 0 告警 |
| `dart format --output=none --set-exit-if-changed`（controller.dart / session_store.dart / session_restore_test.dart / session_store_test.dart） | `Formatted 4 files (0 changed)`，exit 0 | 与 §32.7 一致 |
| `openspec validate add-multi-source-danmaku --type change --strict --no-interactive` | `Change 'add-multi-source-danmaku' is valid` | 一致 |

环境：Flutter 3.47.9 / Dart 3.13.7（`D:\dev\flutter\bin`，不在 PATH），全部 `--no-pub`。无 native assets / `reg.exe` / 设备阻塞。

### 33.13 D. 对 §32 五条新用例的逐条评价

| 用例 | 是否真拦住回退 | 是否依赖时序 | 断言是否只看 UI |
|---|---|---|---|
| `a half-finished restore never truncates the stored session` | **是**（变异 1 精确失败 `[200,300,400]` vs `[200]`；我的独立 R1 同样失败） | **轻度依赖**：断言前用 `Future.delayed(20ms)` 等落盘；若队列更慢，截断写可能尚未落盘，变异会**侥幸通过**（假阴性方向）。另外后半段断言精确请求序列 `[200,300,200]`，对实现顺序较敏感 | 否，断言底层 sink |
| `clearing sources stops the rest of the restore` | **是**（变异 2 失败） | **依赖超时**：失败表现为 `await restoreFuture` 30s 超时，而不是断言失败。若将来出现「仍会请求 300 但最终能收敛」的较隐蔽回退，该用例可能只是变慢而不报错；诊断信息也弱 | 否，断言 `server.cids`、`sources`、存储 |
| `a manual re-add after clear is not clobbered by the stale restore` | **是**（变异 2、3 均精确失败） | 中等：依赖 `pumpEventQueue` 的微任务顺序，但两处关键断言是状态值（`loading` vs `cancelled`），确定性好 | 否 |
| `a reopen right after an unfinished save reads the latest config` | **是**（变异 5 精确失败 `[200]` vs `[200,200]`） | **依赖时序**：用 `sink.beforeWrite` gate 构造在途写，并以「`server.cids == [200]`（恢复尚未发请求）」作为「正在等队列」的间接证据；若某次队列为空，该断言会误报失败。开头另有 20ms `_settleWrites` | 否 |
| `readLatest waits for an unfinished save`（store 层） | **是**（变异 5 失败 `Expected: not null`） | 低：完全由 gate 控制，最干净的一例 | 否 |

总体：5 例都真正断言了存储/请求/状态，没有「只看 UI」；其中 2 例（第 1、4 条）有 20ms 墙钟窗口，第 2 条只有超时信号。建议（不阻塞）把 `_settleWrites` 换成「显式等待写入队列/`readLatest` 完成」，并把「清空终止恢复」改为先断言 `server.cids` 再 `await restoreFuture`，以免失败只剩超时。

### 33.14 E. 明确回答

- **6.2 能否勾选：能**。§31.3（恢复逐条落盘截断）与 §31.4（清空不终止恢复）均已修复，并用**独立夹具**复现为通过；`_sessionSources` 的 7 组组合攻击、变异的 3 组主项均通过；4 项残留（P2～P5）均为低/中级且不影响规格行为，其中「`identical` 无测试保护」建议在 7.4 前补一条用例。
- **6.1 能否勾选：能**（§31 建议通过，本轮复核同意；`readLatest` 修好 §31.5-1，`_enqueue` 兜底修好 §31.5-2；§31.5-3 判定可接受）。
- **6.3 能否勾选：能**（自动化范围；副标题代码证据可接受，7.2 目视补充）。
- **6.4 能否勾选：能**（行为正确、mock 断言齐备）；但必须同时记录 P2「举报路径断言未约束真实请求」，并在 7.4 前把小改做完，否则「6.4 已通过」的说法对举报项偏乐观。
- **§31.5 第 4 条是否阻塞 6.4 / 最终验收：不阻塞**。生产路径因 `DanmakuSourceRef.cid` 为 `required int` 而不可达；R6 已把「回退行为」固化为已知风险，7.4 需明确「以该不变式为前提」或做硬化。

### 33.15 F. 最终结论

**结论：可完成（6.x 可勾选）**，不退回设计、不需再为 6.2 单独复审。理由：两个阻塞级缺陷在独立夹具下确认修复，且不是靠放宽断言通过；6.x 范围内无阻塞级/高优先级问题。

进入 7.x 前必须完成（按优先级）：

1. **（中，必做）** 让 `reportDanmaku` 使用已解析的 `DanmakuInteractionTarget`（或显式传 `cid`/`id`），消除 `header_control.dart:269` 与 `danmaku_interaction.dart:36` 的重复表达式；改完既有 9+5 例 mock 断言才对举报项真正生效。
2. **（低，必做）** 为 `_restore` 的 `finally identical` 补一条回归用例（切目标时旧轮不得清掉新一轮 `_restorePending`），断言语义参见本轮 R3e（400 就绪、500 未开始时存储应为 `[400,500]`）。
3. **（低，建议）** `_restore` 内对 `addSource` 加 `try/catch`（单来源异常按失败隔离处理，并保证 `restoreFuture` 不携带未捕获异常）；`readLatest` 增加兜底超时或在写链挂死时降级为 `read()`。
4. **（低，建议）** 把「清空终止恢复」「未完成保存后立即重进」两例的失败信号从超时/20ms 窗口改为显式队列同步，降低假阴性。

7.2/7.3 仍需覆盖（本节**未验证**，不得当通过）：真实 `localCache` 读写与 LRU 淘汰、真机「退出→重进」恢复、PiP 卸载重附着不重复下载、真实 `reportDanmaku` 请求参数、多个大来源顺序恢复的时长、跨视频无弹幕。

### 33.16 声明

- 本节只追加，未删除或改写 §31、§32 的任何失败记录、偏差与未验证项。
- 未修改 `tasks.md` 复选框（6.1～6.4 仍为 `[ ]`），未修改生产代码与既有测试（变异均为临时且已按 sha256 还原）。
- 临时用例 `zz_review_tmp_test.dart` 已删除；最终 `git status` 与 §32 起点一致：`controller.dart`、`session_store.dart`、`session_restore_test.dart`、`session_store_test.dart`、`verification.md`（含本节）。
- 未格式化未改动文件（含 `lib/pages/video/introduction/pgc/controller.dart` 的既存漂移）。

---

## §34 补充独立复核：6.2 修复放行与一个管理边界（2026-12-02）

> 本节只追加，不修改 §33 的结论；复核生产代码与既有测试，临时用例运行后已删除。

### 34.1 结论

§31.3 / §31.4 的两个阻塞已确认修复，**6.2 可通过独立复核**；6.1/6.3/6.4 维持 §33 的自动化范围结论。6.x 可以放行，但 §33 的 P2（`reportDanmaku` 测试未约束真实 CID）仍应在 7.x 前处理。

### 34.2 实跑结果

| 命令 | 结果 |
|---|---|
| `flutter test --no-pub test/pages/video/danmaku_merge test/plugin/pl_player -r compact` | **+173 全过** |
| `flutter test --no-pub test/pages test/utils test/plugin -r compact` | **+218 -2**，仍为既有 `deleted_account_test.dart` 两例 |
| `flutter analyze --no-pub` | **38 issues / 0 error** |
| `dart format --output=none --set-exit-if-changed`（本轮 4 文件） | **0 changed** |
| `openspec validate add-multi-source-danmaku --type change --strict --no-interactive` | **valid** |

独立攻击矩阵（R1～R5）全部通过：恢复一半不截断、清空终止恢复、切目标不串、dispose 不写回、失败保留可重进；§33 的 R6（外部 `sourceId` 非空但 `sourceCid` 为空）仍返回目标 CID 100 而非 200，因生产 `DanmakuSourceRef.cid` 必填而不可达，维持低风险。

### 34.3 新增边界：恢复 pending 中来源被手动加后移除会复活

这是 §33 R3a（移除已就绪来源）和 R3c1（手动加同一 CID）没有覆盖的组合：

1. 保存会话有 200/300，恢复 200 仍在加载；
2. 用户手动添加 300，随后移除 300；
3. 200 完成后，`_restorePending` 仍保留 300，恢复循环再次请求并重新加入它。

实测：

```text
calls=[200, 300, 300] sources=[200, 300]
Expected: calls [200, 300], sources []（或至少 300 不再回来）
```

根因：`removeSource()` 只清理 `sources`/`_revisions`/`_store`，没有从 `_restorePending` 中删掉同 CID 的待恢复项。建议在 `removeSource()` 同步移除 pending 中对应 CID（并补一条上述组合的回归），或让 `_restore` 记录“本次恢复被显式移除的 CID”并跳过。该边界需要用户先手动添加同一 pending 来源再移除，属于较低概率组合；本轮**不把它单独升级为阻塞 6.2**，但应在 7.4 前处理或明确接受。

### 34.4 最终建议

- 6.1、6.2、6.3、6.4：**可勾选**；6.2 的两个原始阻塞有独立复现和回归。
- 7.x 前：修 §33 P2（让 `reportDanmaku` 使用已解析 target）、补 `finally identical` 回归、处理或记录 34.3 的 pending 移除边界；`LocalCache`/PiP/真机仍按 7.2/7.3 验证。

---

## §35 6.x 收尾：举报参数、恢复时序与健壮性（2026-12-02）

> 本节只追加，不改动 §31～§34 的任何失败记录、偏差与未验证项。范围严格限定在 §33.15 的“进入 7.x 前必须完成 1～3”与 §34.3 的 pending 移除边界，**未进入 7.x**，未改 `tasks.md` 复选框，未新增依赖，未改 protobuf，未做无关重构。

### 35.1 范围与改动文件

| 文件 | 类型 | 内容 |
|---|---|---|
| `lib/pages/video/widgets/header_control.dart` | 改 | `reportDanmaku` 改为接收 `DanmakuInteractionTarget`；新增 `DanmakuReportSender` 端口、`_defaultDanmakuReportSender`（默认 `DanmakuHttp.danmakuReport`）与 `submitDanmakuReport`；删除举报路径上的 `extra.sourceCid ?? ctr.cid!` 重复表达式；屏幕弹幕列表 `onReport` 传入已解析 `target` |
| `lib/plugin/pl_player/view/view.dart` | 改（1 行） | 点击菜单 `onReport` 传入已解析 `target` |
| `lib/pages/video/danmaku_merge/controller.dart` | 改 | `removeSource` 同步清理 `_restorePending` 同 CID 项；`_restore` 单条 `addSource` 包 `try/catch`，异常经 `_markRestoreFailed` 隔离为单来源失败 |
| `lib/pages/video/danmaku_merge/session_store.dart` | 改 | `_enqueue` 的 `_sink.write` 加 `writeTimeout`（2s）硬上限，超时计入 `writeTimeouts` 并按失败处理，避免一次挂死的写永久占住应用级写链 |
| `test/plugin/pl_player/danmaku_report_test.dart` | 新增 | 2 例：外部条目实际请求参数 `cid=200/dmid=7`；原生条目 `cid=100/dmid=8` |
| `test/pages/video/danmaku_merge/session_restore_test.dart` | 改 | +3 例（旧轮 finally 不清新轮 pending / 移除 pending 来源不复活 / 宿主抛错只失败自己）；新增 `storedCids()` 辅助与 `_ThrowingHost` |
| `test/pages/video/danmaku_merge/session_store_timeout_test.dart` | 新增 | 1 例：写链挂死时队列不永久停摆 |

未改动：`model.dart`、`repository.dart`、`view.dart`、`pages/danmaku/**`、`panel_harness.dart`、`pubspec.*`、protobuf、第 7 章文件；`tasks.md` 复选框未动。

### 35.2 A1 举报请求改用已解析 target（§33 P2，中，必做）

**问题**：`reportDanmaku` 内部用 `extra.sourceCid ?? ctr.cid!` 重算 CID，两处 `onReport` 拿到的 `target` 被丢弃，因此 §30/§32 的“外部举报用 cid=200”断言只验证了被丢弃的值，拦不住真实请求回归。

**修复**：

- `reportDanmaku(context, {required String mid, required DanmakuInteractionTarget target, required ctr})`（§35.11 收口后的签名），`target`/`mid` 为必填，且**不再接收 `VideoDanmaku`**，作用域内没有 `sourceCid` 可供重算。
- 举报请求只经 `submitDanmakuReport(target: target, reason:, content:)` → `danmakuReportSender(cid: target.cid, dmid: target.id, ...)`；CID/ID 只在这一处取值。
- 原生条目的回退仍由 `DanmakuInteractionTarget.of`（`extra.sourceCid ?? targetCid`）完成，举报路径不再保留第二份回退表达式。
- `danmakuReportSender` 是可注入端口，默认实现调用 `DanmakuHttp.danmakuReport(cid:, id: dmid, ...)`；测试注入记录器后**不发任何网络请求**。

**覆盖边界（§35.11 修正后口径）**：上述两个用例只执行 `submitDanmakuReport` 端口，**不执行 `reportDanmaku` 的登录判断与举报弹窗流程**；`reportDanmaku` 的正确性由签名保证（体内不存在 `extra`，引用即编译失败，见 §35.11 M7），不是由这两个用例覆盖。不得据此宣称“已覆盖真实请求路径”。

**用例与结果**（`test/plugin/pl_player/danmaku_report_test.dart`）：

| 用例 | 断言 | 结果 |
|---|---|---|
| `an external item reports on the source cid and the original id` | 外部条目（`sourceCid=200`、`targetCid=100`、`id=7`）→ 真实请求参数 `cid=200`、`dmid=7`、`reason=3`、`content='垃圾广告'` | 通过 |
| `a native item still falls back to the target cid` | 原生条目（`id=8`）→ `cid=100`、`dmid=8`、`content=null` | 通过 |

### 35.3 A2 `_restore` 的 `finally identical` 确定性回归（§33.4 变异 4 / §33.15 第 2 条，低，必做）

**场景**：旧一轮恢复挂在 `addSource(200)` 上，此时 `switchTarget` 启动新一轮（session 含 400/500）；旧轮 `finally` 不得清掉新一轮的 `_restorePending`。

**确定性设计**（不用 20ms 墙钟）：

- 时序全部由 `_SegmentServer` 的 Completer 控制：旧轮 200 挂起 → `switchTarget(101)` → 新一轮发出 400 请求 → 再 `complete(0)` 让旧轮收尾 → `complete(1)` 让 400 就绪。
- 存储断言走新增的 `storedCids()`：内部 `await store.readLatest(target)`，即“先排空应用级写入队列再读快照”，替代 §33.13 批评的 `Future.delayed(20ms)` 窗口。

**用例**：`an old restore round never clears the new round pending list`
断言：400 就绪那一刻存储为 `[400, 500]`（不是 `[400]`）；最终 `sources == [400,500]`、存储同样为 `[400,500]`。**通过**。

### 35.4 A3 `removeSource` 同步清理恢复 pending（§34.3，低，必做）

**修复**：`removeSource` 在清理 `sources/_revisions/_store` 前执行 `_restorePending?.removeWhere((saved) => saved.cid == source.cid)`；`clearSources()` 仍走 `_restoreEpoch++` + 整表丢弃，未把“移除一个来源”扩大成“取消全部恢复”。

**用例**：`removing a pending source keeps it out of the rest of the restore`
场景：会话 200/300；200 仍在加载时手动 `addSource(300)`、随后 `removeSource`。断言：请求序列恰为 `[200, 300]`（不再出现第二次 300）、`sources == [200]`、存储 `== [200]`。**通过**，且失败信号是断言（`Expected: [200, 300] / Actual: [200, 300, 300]`）而不是 30s 超时（§33.13 建议 4）。

### 35.5 A4 健壮性（建议项，已实现）

**A4-a 单来源异常隔离**（§33.8 / §33.11 低）：`_restore` 的每条 `await addSource(...)` 包 `try/catch`，异常交给新增 `_markRestoreFailed(sourceId, error)`：把该来源进度置为 `failed`（`error: '来源恢复异常：…'`）并落盘，然后**继续下一条**；`restoreFuture` 不再携带未捕获异步错误。

用例：`a throwing host only fails its own source`（`_ThrowingHost` 只对 `BV1source:200` 抛 `StateError`）。断言：`cids == [200,300]`（300 仍被请求并按就绪提交）、`host.attached == ['BV1source:200','BV1other:300']`、300 `isReady`、200 `isFailed`、存储两条配置均保留。**通过**。

**A4-b 写链兜底**：实现位置与 §33.6 的建议不同——**不做 `readLatest` 超时**，而是在写入侧加硬上限：`_enqueue` 内 `await _sink.write(book).timeout(writeTimeout)`（2s），`on TimeoutException` 计入 `writeTimeouts` 并按“本次落盘失败”继续，`finally` 照常 `_inFlight--`。这样写链不会因一次挂死的 `write` 永久占住，`readLatest` 的正常语义（有在途写就排队等）保持不变。

用例：`a stalled write never blocks the queue forever`（`_HangingSink.write` 永不完成，独立文件独立 isolate，避免污染同链用例）。断言：`save` 与随后的 `readLatest` 都在 10s 内返回、耗时 ≥ `writeTimeout`、`writeTimeouts` +1、读到空会话（写入从未落盘）。**通过**。

**为什么不按 §33.6 的建议给 `readLatest` 加超时（重要偏差记录）**：先按建议实现过“`readLatest` 用 `Future.timeout` 等待写链”，结果 `panel_test` 的 3 个用例（`switching the target mid batch…`、`a batch started on a stale panel does not fire at all`、`retry after a target switch requests nothing`）全部以 `A Timer is still pending even after the widget tree was disposed` 失败。原因经实测确认：`DanmakuSessionStore._tail` 是**静态跨 zone** 的链，widget 用例在 `setUp` 里构造控制器，链头 `Future<void>.value()` 属于 fake async 之外的 zone，其续体在 fake async 内永远不会被调度，于是“等待 + 2s 定时器”变成必然的 pending timer（这正是 §32.8-2 记录过的事实约束的延伸）。该实现已撤回并改为写侧兜底；撤回期间试过的“harness 注入内存 sink / 重置静态写链”同样不能消除 pending timer（跨 zone 链头依旧），故一并撤回，`panel_harness.dart` 保持逐字节不变。

### 35.6 变异验证（证明新用例有牙）

每次变异前 `cp` 备份、变异后按备份还原并比对 sha256；两次记录均为还原后校验和完全一致。命令为对应单文件 `flutter test --no-pub <file> -r compact`。

| # | 变异（行） | 期望失败用例 | 实测失败信号 | 还原后 sha256 |
|---|---|---|---|---|
| M1 | `header_control.dart:284` `cid: target.cid` → `cid: 100`（即旧 `ctr.cid!` 在 targetCid=100 下的实际取值） | `an external item reports on the source cid and the original id` | `Expected: <200> / Actual: <100>`，原生用例仍通过 | `716450eedbaf…` |
| M2 | `controller.dart:432` `if (identical(_restorePending, pending)) _restorePending = null;` → 无条件 `_restorePending = null;` | `an old restore round never clears the new round pending list` | `Expected: [400, 500] / Actual: [400]`（精确命中 §33 R3e 临界点） | `f7ba92e174dc…` |
| M3 | `controller.dart:340` 删除 `_restorePending?.removeWhere(...)` | `removing a pending source keeps it out of the rest of the restore` | `Expected: [200, 300] / Actual: [200, 300, 300]` | `f7ba92e174dc…` |
| M4 | `controller.dart:423` 去掉 `try/catch`，直接 `await addSource(...)` | `a throwing host only fails its own source` | `Expected: [200, 300] / Actual: [200]`（300 不再恢复，同 §33.8 R5） | `f7ba92e174dc…` |
| M5 | `session_store.dart:143` `await _sink.write(book).timeout(writeTimeout);` → `await _sink.write(book);` | `a stalled write never blocks the queue forever` | `TimeoutException after 0:00:10: Future not completed` | `b821ec13308802b95cfefeaedd12ecb758bd7d5b864e5803b20e115e5b8f26f5` |

还原后 `grep -rn "MUTATION" lib test` 无输出；工作区仅剩 35.1 列出的改动。

### 35.7 命令与真实结果

| 命令 | 结果 | 与基线比较 |
|---|---|---|
| `flutter test --no-pub test/pages/video/danmaku_merge test/plugin/pl_player -r compact` | `00:14 +179: All tests passed!` | 基线 +173 → **+179（+6）**，无新增失败 |
| `flutter test --no-pub test/pages test/utils test/plugin -r compact` | `+224 -2: Some tests failed.` | 基线 +218 -2 → **+224 -2**；`-2` 仍是既有 `deleted_account_test.dart`（`late account changes cannot recreate a deleted account`、`delete tombstone is active before asynchronous deletion completes`），无新增失败 |
| `flutter analyze --no-pub` | `38 issues found.`，`error`/`warning` 计数均为 0 | 与基线 38 / 0 error 一致；本轮新增的 `unused_element_parameter`（warning）与 `annotate_overrides`（info）已修掉后才达标 |
| `dart format --output=none --set-exit-if-changed`（7 个实际改动文件） | `Formatted 7 files (0 changed)`，exit 0 | 0 changed |
| `openspec validate add-multi-source-danmaku --type change --strict --no-interactive` | `Change 'add-multi-source-danmaku' is valid` | valid |

环境：Flutter 3.47.9 / Dart 3.13.7（`D:/dev/flutter/bin`），全部 `--no-pub`；未执行任何 pub 子命令（沿用 §30.8-6 的约束）。

### 35.8 本轮失败与修正（保留）

1. **测试引用了错误的类**：`danmakuReportSender`/`submitDanmakuReport` 定义在 `HeaderControl`（`StatefulWidget` 类，静态成员与既有 `reportDanmaku` 同处），首版测试写成 `HeaderControlState.` 导致 4 个编译错误；改为 `HeaderControl.` 后通过。
2. **`_ThrowingHost` 首版对所有来源抛错**：导致 300 也被标记失败，`a throwing host only fails its own source` 在 `300 isReady` 断言处失败（`Expected: true / Actual: false`）。改为只对 `BV1source:200` 抛错，才真正证明“失败隔离”而非“全部失败”。
3. **A3 用例首版等 `restoreFuture`**：变异 M3 下表现为 38s 后超时失败，而不是断言失败。改为 `complete(0)` 后直接断言请求序列（§33.13 建议 4），变异变成精确断言失败。
4. **A4-b 首版按建议给 `readLatest` 加 `Future.timeout`**：`panel_test` 3 例 `A Timer is still pending…` 失败；定位为静态写链跨 fake-async zone 的既有约束（详见 35.5 末段）。撤回该实现，改为写侧兜底，`panel_harness.dart` 逐字节还原。
5. **格式化把 4 个文件重排**：`dart format` 对 `header_control.dart`、`session_restore_test.dart`、`danmaku_report_test.dart`、`session_store_timeout_test.dart` 有字形级改动；`git diff --stat` 复核后 `header_control.dart` 仅 55 行（全部属于本轮新增代码）。

### 35.9 偏差与限制

| 项 | 说明 |
|---|---|
| A1 的“真实请求”验证边界 | 断言的是 `DanmakuHttp.danmakuReport` 的入参（`cid`/`dmid`），而非 Dio 发出的 HTTP 报文；后者仍属 7.2 真机项。`reportDanmaku` 的登录与举报弹窗交互（`autoWrapReportDialog`）未做 widget 测试，本轮只保证“弹窗确认后走 `submitDanmakuReport`”是唯一路径。 |
| 变异 M1 的字面形式 | 实现中该处已无 `ctr`（正是要消除的重复表达式），故变异写成把 `target.cid` 换成字面量 `100`——即旧 `ctr.cid!` 在本用例（targetCid=100）下的实际取值，语义等价。 |
| A4-b 的超时是写侧而非读侧 | 与 §33.6 建议不同（35.5 说明）。副作用：若某次 `_sink.write` 超过 2s 才真正落盘，该次落盘可能“迟到生效”，理论上可覆盖一次更新的写入；正常 Hive `put` 远快于 2s，且超时有计数与日志，7.3 需观察真实 `localCache` 是否出现 `writeTimeouts` 增长。 |
| `writeTimeouts`/`_inFlight` 为静态 | 与既有 `_tail/_issued/_applied` 同源，进程内累计、不随页面销毁清零；仅用于诊断。 |
| `_markRestoreFailed` 的语义 | 宿主装配失败时来源数据已提交但桶未建成，因此把状态降为 `failed`（配置保留、可手动重试），不谎报 `ready`；`_store` 中的快照不回收。 |
| 恢复仍是顺序执行 | 与 §30.9/§32.8-3 一致，多来源恢复时长留给 7.3 观测。 |
| 未验证（延续 §31～§34） | 真实 `LocalCacheDanmakuSessionSink` 读写与 LRU 淘汰、真机“退出→重进”、PiP 卸载重附着、真实举报请求参数、多个大来源顺序恢复时长、跨视频无弹幕（7.2/7.3）；`sourceCid` 缺失回退目标 CID 的硬化（§33.10-2）与“读取不裁剪 LRU”（§33.10-1）仍按 §33.15 的口径留到 7.4 记录或硬化。 |
| **§35.11 修正（覆盖上两行口径）** | 上两行中“A4-b 的超时是写侧而非读侧”**已被推翻**：`writeTimeout` 会真实造成“旧覆盖新”，本轮已整体回退为严格 FIFO（见 §35.11）；“A1 的‘真实请求’验证边界”改为：测试只覆盖 `submitDanmakuReport` 端口，`reportDanmaku` 的 CID 来源由签名消除重算可能（§35.11 A′2），不宣称覆盖真实请求路径。 |

### 35.10 勾选建议（不改 `tasks.md`）

| 任务 | 建议 | 本轮新增证据 |
|---|---|---|
| 6.1 会话存储 | **建议勾选** | 存储实现未变，仅加写侧超时兜底 + 1 例（`a stalled write never blocks the queue forever`）；§33/§34 已给“可勾选” |
| 6.2 自动恢复 | **建议勾选** | §31.3/§31.4 修复已有独立复核（§33/§34）；本轮补 `identical` 回归（M2）、`removeSource` 清理 pending（§34.3，M3）、单来源异常隔离（M4），三项变异全部被抓 |
| 6.3 来源字段消费 | **建议勾选** | 本轮未改；延续 §33/§34 的“自动化范围通过”，副标题仍只有代码证据（7.2 目视） |
| 6.4 来源 CID 交互 | **建议勾选（本轮补齐 √）** | §33 P2 已修：举报路径只经 `submitDanmakuReport(target)`，2 例直接断言 `cid/dmid`（M1 可捕获回退）；点赞/撤回仍由 §30 的 9+5 例覆盖 |

**门禁结论**：`test/pages/video/danmaku_merge` + `test/plugin/pl_player` 全绿（+179）、全量仅基线 2 例既有失败（+224 -2）、`analyze` 38 / 0 error / 0 warning、格式 0 changed、OpenSpec valid。6.x 收尾要求（§33.15 第 1～3 条、§34.3）已全部落地并有回归与变异证据；**6.x 可以放行进入 7.x**，真机、真实缓存与压力项仍按 7.2/7.3 保留未验证。

> **§35.11 修正**：上表 6.1 的“写侧超时兜底”与 6.4 的“2 例直接断言 cid/dmid”两处口径已被 §35.11 收紧——超时已整体回退（会造成旧覆盖新），6.4 的覆盖改为“端口断言 + 签名消除重算”。勾选建议本身不变。

### 35.11 复核修正：回退 `writeTimeout` 与 `reportDanmaku` 签名收口（2026-12-02）

> 独立复核推翻了 §35 的两处：A4-b 的写侧超时会真实造成“旧覆盖新”；A1 的测试只覆盖端口、`reportDanmaku` 体内仍可复活重算。本轮只做 A′1、A′2 与记录，未进入 7.x，未改 `tasks.md` 复选框。

#### A′1 回退 `writeTimeout`（中，必须修）

**复核给的可复现路径**（`MemoryDanmakuSessionSink.beforeWrite` 只挡第一次写）：① `save(会话 200)` 被 gate 挂起；② 等 `writeTimeout + 100ms`，A4b 超时放行队列；③ `save(会话 300)` 正常完成，存储为 300；④ 释放 gate，迟到的 200 落盘；⑤ 存储变为 200。

**本轮独立复现**（不依赖复核夹具，另建 `_OneShotGateSink`，写入挂 2.4s）：

```text
Expected: <300>
  Actual: <200>          # 迟到的是旧快照，最终存储被旧值覆盖
```

该行为直接违反 6.1「保存中再改偏移、两个控制器同时写入不得旧覆盖新」，属实缺陷而非理论风险：`_enqueue` 的 `setTimeout` 只是让**队列**继续，底层 `_sink.write` 并未取消。

**回退决定**（不做“超时 + 迟到写完成后重写最新快照”的复杂方案：需要在 sink 层引入版本回写协议，收益低、失败面大）：

- 删除 `writeTimeout`、`writeTimeouts`、`_sink.write(book).timeout(...)`、对应的 `on TimeoutException` 分支与 `debugPrint`，以及 `dart:async` 的 `TimeoutException` 导入；
- `_enqueue` 恢复严格 FIFO：`await _sink.write(book)` 必须等到底，并在原位加注释说明“加超时会导致旧覆盖新”（指向本节）；
- `readLatest` 保持“有在途写就等队列”的现状（§32 版本，未回退）；
- 删除 `test/pages/video/danmaku_merge/session_store_timeout_test.dart`（该用例断言的正是被回退的行为）。

**新增回归（防止超时被重新引入）**：`test/pages/video/danmaku_merge/session_store_test.dart` 增 `application level write queue / a stalled first write never lets an older snapshot win`：首次写入被 gate 挂 2400ms（超过任何合理写超时），随后入队新快照，放行 gate 后断言 `writeCount == 2`、最终存储 CID 为 300。**通过**；重新引入 2s 写超时即失败（M6）。

**已知低风险（本轮不修，按复核要求记录）**：`_sink.write` 若永不完成，静态写链会永久挂住，`readLatest` 等待不返回 → 所有实例的自动恢复停摆（§33.6 R7 已实测）。生产 sink 是 Hive `put`，正常会完成；正确修法是“写链看门狗 + 迟到写版本化回写”，需单独立项评审，不在 6.x 收尾范围。7.3 观察真实 `localCache` 写入耗时。

#### A′2 `reportDanmaku` 结构上无法重算 CID（中，必须修）

**复核指出**：`danmaku_report_test.dart` 只调用 `submitDanmakuReport`，从未执行 `reportDanmaku`；把体内改回 `extra.sourceCid ?? ctr.cid!` 后两例仍全绿，原 P1 的“丢弃 target”可原样复活。

**修复**：

```dart
static Future<void> reportDanmaku(
  BuildContext context, {
  required String mid,                      // 仅用于举报对象 mid 与 UID 过滤
  required DanmakuInteractionTarget target, // CID / 弹幕 ID 的唯一来源
  required PlPlayerController ctr,          // 仅用于 filters
})
```

- 体内不再出现 `VideoDanmaku`，`extra.mid` 全部替换为 `mid`；CID/ID 只能经 `submitDanmakuReport(target: ...)` 取得。
- 两处调用点（`header_control.dart` 屏幕弹幕列表、`pl_player/view/view.dart` 点击菜单）改传 `mid: extra.mid`。
- 因此即使有人想“改回旧表达式”，也必须先改签名把 `extra` 传回来——这是编译期约束，不是断言约束。

**变异验证 M7**：在 `reportDanmaku` 体内插入 `extra.sourceCid == null ? ...` 后 `flutter analyze` 直接报错，证明作用域内无 `extra`：

```text
error - Undefined name 'extra'. ... lib\pages\video\widgets\header_control.dart:321:22 - undefined_identifier
```

**未补 `reportDanmaku` widget 测试的理由**：进入该函数先要 `Accounts.main.isLogin`（`Account` 基类 `isLogin` 为 `throw UnimplementedError()`，需构造完整账号并初始化 Hive），随后 `autoWrapReportDialog` 需要 `ReportOptions.danmakuReport` 的真实弹窗与表单交互。补齐这两层 fake 的成本远大于签名带来的确定性收益，因此按复核许可的口径记录为“未覆盖登录/弹窗流程”，不夸大覆盖。

#### §35.11 变异与门禁

| # | 变异 | 期望失败 | 实测 | 还原 sha256 |
|---|---|---|---|---|
| M6 | `session_store.dart` `await _sink.write(book);` → 追加 `.timeout(const Duration(seconds: 2))`（即 A4-b 原实现） | `a stalled first write never lets an older snapshot win` | `Expected: <300> / Actual: <200>`（独立复现复核结论） | `8a3dbe4cdba9…`（完整 `8a3dbe4cdba9660a6f4c15e911d41ae9ed93db5808afa55724eef452688db49e`） |
| M7 | `header_control.dart` `reportDanmaku` 体内引用 `extra` | 编译失败（结构保证） | `error - Undefined name 'extra'` | `24da1d7e056f…`（完整 `24da1d7e056f26ec72c6f989aab0c874b439797c642407c463f0ef83f4e13ffc`） |

还原后 `grep -rn "MUTATION" lib test` 无输出；文件与备份逐字节一致。

| 命令 | 结果 | 与上一轮比较 |
|---|---|---|
| `flutter test --no-pub test/pages/video/danmaku_merge test/plugin/pl_player -r compact` | `+179: All tests passed!` | §35 为 +179（删 1 个超时用例、新增 1 个 FIFO 回归，净持平） |
| `flutter test --no-pub test/pages test/utils test/plugin -r compact` | `+224 -2` | 与 §35 一致；`-2` 仍为 `deleted_account_test.dart` 两例既有失败 |
| `flutter analyze --no-pub` | `38 issues found`，0 error / 0 warning | 无新增 |
| `dart format --output=none --set-exit-if-changed`（6 个改动文件） | `Formatted 6 files (0 changed)` | 0 changed |
| `openspec validate … --strict --no-interactive` | valid | 一致 |

**本轮文件变更**：`session_store.dart`（回退超时）、`header_control.dart`（`reportDanmaku` 签名）、`view.dart`（调用点传 `mid`）、`session_store_test.dart`（+1 例、`_OneShotGateSink`）、删除 `session_store_timeout_test.dart`、本文件。

**勾选建议：不变**。6.1 的“不得旧覆盖新”从“有超时缺陷”回到严格 FIFO 并有 M6 回归保护，仍是**建议勾选**；6.4 的**建议勾选**依据由“断言真实请求参数”修正为“端口断言（`submitDanmakuReport`）+ 签名消除重算（M7 编译期）”，结论不变但覆盖口径收窄；6.2/6.3 不受影响。

---

## §36 7.1 门禁与 7.3 自动化（2026-12-02）

> 本节只追加。本轮只做 `tasks.md` 7.1 与 7.3 的**自动化**部分：未执行 7.2 真机，未把 7.3 写成真机通过。7.3 的全部数据均为**自动化构造，非真机**。`tasks.md` 复选框未改动。

### 36.1 环境

| 项 | 值 |
|---|---|
| Flutter | 3.47.9（stable，revision `c197ca5199`） |
| Dart | 3.13.7 |
| 工具链路径 | `D:/dev/flutter/bin`（不在 PATH，全部用绝对路径） |
| 命令参数 | 全部 `--no-pub`；本轮未执行任何 pub 子命令 |
| 平台 | Windows（开发机自动化）；Android/真机未运行 |

### 36.2 7.1 门禁（实跑）

**1) 全量测试**

```text
D:/dev/flutter/bin/flutter.bat test --no-pub -r compact
00:16 +230 -2: Some tests failed.
```

失败用例（与 0.1 基线完全相同，均为既有失败，非本变更引入）：

```text
test/utils/accounts/deleted_account_test.dart:
  late account changes cannot recreate a deleted account [E]
  delete tombstone is active before asynchronous deletion completes [E]
LateInitializationError: Field 'setting' has not been initialized.
```

**与基线的同口径比较**（口径修正，见下）：

| 口径 | 命令 | 0.1 基线（§1.5） | 本轮 | 说明 |
|---|---|---|---|---|
| **同口径子集** | `test/pages test/utils` | 29 例（27 通过 / 2 失败） | **216 例（214 通过 / 2 失败）** | 唯一可直接与 0.1 对比的范围；新增 187 例全部来自本变更 |
| 全量 | `flutter test`（含 `test/plugin`） | 0.1 **未跑**（`test/plugin` 当时无本变更用例） | **232 例（230 通过 / 2 失败）** | 7.1 要求的全仓执行范围；不能与 0.1 的 29 例直接相减 |
| 失败数 | 两者 | 2 | **2** | 同一对 `deleted_account_test.dart`（`GStorage.setting` 未初始化），无新增失败 |

> 口径说明：0.1 的基线命令只覆盖 `test/pages test/utils`（29 例），而 7.1 的全量命令包含 `test/plugin`，因此 **“27 → 230”不是同口径增量**。本表把两者分开列：可对比的是 29 → 216（失败数不变），全量 232 只用于记录本轮真实执行范围。此前若按 230 与 27 直接相减得出“新增 203 例”属于错误口径，已在此更正。

**2) 静态分析**

```text
D:/dev/flutter/bin/flutter.bat analyze --no-pub
38 issues found. (ran in 21.0s)
```

`error` 计数 0、`warning` 计数 0，与基线 **38 / 0 error / 0 warning** 持平。本轮新增的 1 条 `cascade_invocations`（`stress_7_3_test.dart`）已在提交前修掉（改为构造函数级联），未留新告警。

**3) 格式（仅实际改动的 Dart 文件）**

```text
D:/dev/flutter/bin/dart.bat format --output=none --set-exit-if-changed \
  lib/pages/video/danmaku_merge/controller.dart \
  lib/pages/video/danmaku_merge/session_store.dart \
  lib/pages/video/widgets/header_control.dart \
  lib/plugin/pl_player/view/view.dart \
  test/pages/video/danmaku_merge/session_restore_test.dart \
  test/pages/video/danmaku_merge/session_store_test.dart \
  test/pages/video/danmaku_merge/stress_7_3_test.dart \
  test/plugin/pl_player/danmaku_report_test.dart
Formatted 8 files (0 changed)   # exit 0
```

（全仓 `dart format lib test` 仍有 §1.4 记录的既存漂移 `lib/pages/video/introduction/pgc/controller.dart`，非本变更引入、本轮未触碰，按基线口径不纳入。）

**4) 依赖与生成文件核对**

```text
git status --porcelain | grep -E "pubspec|\.pb\.dart|\.pbjson\.dart|\.pbserver\.dart|\.g\.dart|\.freezed\.dart"
(no output)
```

- `pubspec.yaml` / `pubspec.lock` 未出现在改动列表中 → 无新增依赖。
- `git diff --name-only` 与未跟踪文件均不含 `*.pb.dart` / `*.pbjson.dart` / `*.pbserver.dart` → 未修改生成的 protobuf。

改动文件全清单（7 个已跟踪 + 3 个未跟踪）：

| 文件 | 归属 | 是否本轮改动 |
|---|---|---|
| `lib/pages/video/danmaku_merge/controller.dart` | 6.2 恢复 / §35 | 否（§35 已完成） |
| `lib/pages/video/danmaku_merge/session_store.dart` | 6.1 存储 / §35.11 | 否 |
| `lib/pages/video/widgets/header_control.dart` | 6.3 / 6.4 交互 / §35.11 | 否 |
| `lib/plugin/pl_player/view/view.dart` | 6.4 点击菜单 | 否 |
| `test/pages/video/danmaku_merge/session_restore_test.dart` | 6.2 回归 | 否 |
| `test/pages/video/danmaku_merge/session_store_test.dart` | 6.1 回归（含 §35.11 FIFO） | 否 |
| `test/pages/video/danmaku_merge/stress_7_3_test.dart`（新） | 7.3 自动化 | **是** |
| `test/plugin/pl_player/danmaku_report_test.dart`（新） | 6.4 举报参数 | 否 |
| `openspec/changes/add-multi-source-danmaku/verification.md` | 证据 | **是（本节）** |
| `openspec/changes/add-multi-source-danmaku/PROMPTS-7x.md`（未跟踪） | 会话开始前既存的规划草稿 | 否（非本变更产出） |

未发现无关重构：上述生产代码差异全部对应 6.1～6.4 与 §35/§35.11 的已记录条目；本轮**只新增测试文件与本节文档**，未改任何生产代码。

**5) OpenSpec 严格校验**

```text
openspec validate add-multi-source-danmaku --type change --strict --no-interactive
Change 'add-multi-source-danmaku' is valid
```

### 36.3 7.3 压力与资源（自动化构造，非真机）

新增 `test/pages/video/danmaku_merge/stress_7_3_test.dart`（6 例），全部使用构造数据与 mock loader，无真实网络请求：

| # | 用例名 | 断言要点 | 结果 |
|---|---|---|---|
| 1 | `two ~5000-item sources keep segment concurrency at 3 and report progress` | 两个来源各 **5 段 × 1000 条 = 5000 条**；批量按来源顺序请求（`[201×5, 202×5]`）；`peak <= 3`；每个来源 `loadedSegments == totalSegments == 5`、`loadedCount == 5000`、`progress.loadedSegments/totalSegments` 与实际一致、`fraction == 1.0` | 通过 |
| 2 | `a 12000-item single segment yields the event loop in-segment` | 单分段 12000 条：`Timer.periodic(Duration.zero)` 在 attach 期间至少触发 3 次（段内让出事件循环）；`externalDanmakuCount == 12000` | 通过 |
| 3 | `20 consecutive seeks reuse buckets and never re-download a source` | 单段 5000 条来源就绪后连续 20 次 `getCurrentDanmaku(i*200)`：每次都命中外部来源 item；仓库 loader 调用数保持 **1**（无再次下载）；原生 loader 调用数在预热后不再增长 | 通过 |
| 4 | `switching the target releases the old sources and host items` | 两个大来源就绪后 `switchTarget(999)`：`sources` 为空、两个 `snapshotOf` 均 null、旧宿主 `externalSourceIds` 为空；新目标宿主 `getCurrentDanmaku(0)` 为 null、`externalDanmakuCount('BV1srcA:201') == 0` | 通过 |
| 5 | `cancelling an in-flight source keeps ready sources and never retries` | 201 就绪后取消（`removeSource`）仍在加载的 202：迟到响应按取消丢弃（`!outcome.success`、无快照）；等待 300ms 请求序列仍为 `[201, 202]`（无界重试为 0）；201 仍 `isReady` 且宿主仍有 1000 条 | 通过 |
| 6 | `dispose clears controller, snapshots and host items` | `dispose()` 后 `isDisposed`、`sources` 空、两个快照 null、宿主 `externalSourceIds` 空 | 通过 |

**同时引用既有自动化证据**（不重复实现，用例名可追溯）：

| 7.3 关注点 | 既有用例（文件） |
|---|---|
| 长视频多分 P 只请求已选 CID（3 个分 P 只请求 103） | `repository_test.dart: unselected parts never start body requests` |
| 单来源 8 段并发峰值 ≤3 | `repository_test.dart: eight-segment source requests 1..8 with peak at most 3` |
| 批量来源顺序处理、峰值 ≤3 | `repository_test.dart: batch loads sources sequentially` |
| 单段 12000 条段内让出（3.2 原始证据） | `pl_danmaku_controller_test.dart: a single 12000-element segment yields the event loop in-segment` |
| 快速切目标 20 次不提交迟到结果 | `merge_controller_test.dart: 20 rapid target switches never commit stale results` |
| PiP 视图重建不重复下载（代码层） | `merge_controller_test.dart: view detach/attach rebuilds buckets without reloading (PiP)` |

**变异验证（证明并发断言有牙）**

| # | 变异 | 期望失败 | 实测 | 还原 sha256 |
|---|---|---|---|---|
| M8 | `repository.dart` 构造参数 `maxConcurrentSegments = 3` → `5`，并同步把校验上界 `> 3` → `> 5` | 用例 1 | `Expected: a value less than or equal to <3> / Actual: <5>` | `3468502278a1370acd559d6a0c4f6137d5772833f9c6d8a0a690bd5e9e3a7cef`（还原后与变异前一致） |

还原后 `repository.dart` 不在 `git status` 中（内容与 HEAD 一致），`grep -rn MUTATION lib test` 无输出。

### 36.4 未验证项与限制

| 项 | 说明 |
|---|---|
| **未测 RSS** | 用例 6 只断言 `controller`/`store`/宿主引用被清理（`sources` 空、快照 null、`externalSourceIds` 空），**没有测量内存占用**；“两个 5000 条来源释放后 RSS 回落”属真机/性能剖析项，未验证。 |
| 构造数据 ≠ 真机 | 本轮所有压力数据由测试构造（`DanmakuElem` 生成 + mock loader），未使用真实长视频、真实 gRPC 响应；移动弹幕池与网页 XML 的差异、真实分段大小与抖动未覆盖。 |
| 真实 `localCache` | `LocalCacheDanmakuSessionSink` 的真实 Hive 读写与 LRU 淘汰未自动化（延续 §30.9/§32.8-5）。 |
| 真机 PiP / 全屏 / 退出重进 | 仅代码层用例（`view detach/attach…`）通过；Android `pipNoDanmaku` 卸载重附着、真机“退出→重进”恢复未运行。 |
| 真实长视频多分 P 与连续 seek | 用例 3 是同一原生分段内的 20 次位置读取；真实播放器跨分段、跨 P 的 seek 与解码时序未验证。 |
| 真实写入参数 | 举报/点赞仍只经注入端口断言，真实 HTTP 报文与登录态未测（7.2 只做参数核对，不做真实写操作）。 |
| 平台 | 仅 Windows 自动化；Android/iOS 未运行，不得推断全平台通过。 |

### 36.5 勾选建议

| 任务 | 建议 | 依据 |
|---|---|---|
| 7.1 格式/分析/测试门禁 | **建议勾选** | 全量 `+230 -2`（仅基线 2 例既有失败）、`analyze 38 / 0 error / 0 warning`、格式 0 changed、无依赖与 protobuf 改动、OpenSpec valid，见 36.2 |
| 7.3 压力与资源 | **不勾选：自动化部分完成，真机部分未验证** | 自动化部分：6 例（36.3）+ 6 组既有用例覆盖分段并发、段内让出、选择性请求、连续 seek、切目标释放、取消与引用清理，并有 M8 变异证据；真机部分（真实长视频、真实 `localCache`、PiP、RSS）未运行，见 36.4 |
| 7.2 真机验收 | **不勾选** | 本轮未执行 |

`tasks.md` 复选框本轮未改动；是否勾选 7.1 由用户/独立评审复核本节后决定。

---

## §37 7.2 真机结果（进行中：环境已就绪，验收项未执行）

> 本节为**未完成**记录，仅追加。7.2 的 14 个验收项**没有任何一项被标记为通过**；本节不得作为 7.4 签字依据。

### 37.1 设备与环境（2026-12-02 实测）

| 项 | 值 |
|---|---|
| 设备 | `M2012K11AC`（小米，Android **13** / API 33，arm64） |
| 连接方式 | **adb 无线调试**：`adb-db4fd352-mRJGBI._adb-tls-connect._tcp`，`flutter devices` 可见 |
| 屏幕 | 1080×2400，已解锁（截图验证可用：`adb exec-out screencap -p`） |
| 网络 | 设备侧 VPN 已开启（状态栏可见）；构建机侧经代理 `192.168.101.28:7890` 访问 Google/Gradle 仓库 |
| Flutter / Dart | 3.47.9 / 3.13.7（`D:/dev/flutter/bin`，`--no-pub`） |
| 主用平台口径 | Android 主 + Windows 辅；**本轮 Windows 结果不得替代 Android 结论** |

### 37.2 环境准备（本轮实际完成的部分）

| 项 | 变更前（D0） | 本轮结果 |
|---|---|---|
| Android SDK Platform | 仅 `android-35` | 新增 **`platforms/android-37.0`**（`compileSdk = 37`） |
| Android Build-Tools | 仅 `35.0.0` | 新增 **`37.0.0`** |
| NDK | 未安装 | **`28.2.13676358`**（`flutter.ndkVersion`，由 Gradle 自动安装） |
| 代理 | `maven.google.com` 超时 | 用户级 `~/.gradle/gradle.properties` 增加 `systemProp.{http,https}.proxyHost/Port=192.168.101.28:7890`（**未改仓库内任何 gradle 配置**）；`sdkmanager` 用 `SDKMANAGER_OPTS` 走同一代理成功拉取 |
| 设备 | 曾无可用 Android 设备 | adb 无线调试已连通，`flutter devices` 列出真机 |

命令（节选）：

```text
sdkmanager "platforms;android-37.0" "build-tools;37.0.0"    # 通过代理安装成功
adb devices  ->  adb-db4fd352-mRJGBI._adb-tls-connect._tcp	device
flutter devices -> M2012K11AC (wireless) (mobile) • android-arm64 • Android 13 (API 33)
```

### 37.3 Release 构建状态

```text
D:/dev/flutter/bin/flutter.bat build apk --release --no-pub --target-platform android-arm64
```

- 首轮（仅用 `GRADLE_OPTS` 传代理）**失败**：`plugins.gradle.org` 报 `Remote host terminated the handshake` —— Gradle 守护进程未吃到 `-D` 代理参数；
- 改为用户级 `systemProp.*` 后重跑：SDK 组件自动补齐、Gradle 进入插件配置阶段（`audio_service/audio_session` 的 compileSdk 覆盖提示属既有插件行为，非本变更引入）；
- **本次会话结束时构建仍在进行，未产出 APK**。因此 7.2 无法开始，14 项保持未执行。

> 说明：`android-37.0` 目录名对应 `compileSdk = 37`；若明天构建报 `platform android-37 not found`，应安装 `platforms;android-37`（该包当前仓库只提供 37.0/37.1/37.2 三个 minor 版本）并在此记录。

### 37.4 14 项验收结果

| # | 验收项 | 结果 |
|---|---|---|
| 1 | 原生回归 | **未执行** |
| 2 | 单 P 合流 | **未执行** |
| 3 | 多来源管理 | **未执行** |
| 4 | 多分 P 来源 | **未执行** |
| 5 | 同目标去重 | **未执行** |
| 6 | 空来源 | **未执行** |
| 7 | 错误隔离 | **未执行** |
| 8 | 快速切换（20 次 CID） | **未执行** |
| 9 | 显示切换（开关/全屏/PiP） | **未执行** |
| 10 | 会话隔离（同 BV 两 CID） | **未执行** |
| 11 | 会话恢复（退出重进/切 P） | **未执行** |
| 12 | 大来源（5000×2、>10000 单段、长视频连续 seek） | **未执行** |
| 13 | 取消与断网 | **未执行** |
| 14 | 交互参数（mock/日志） | **未执行** |

阻塞原因：release APK 尚未构建完成（见 37.3），设备上也没有可安装的包；14 项均需在真机上人工操作，无法用自动化/Windows 结果替代。

### 37.5 结论与恢复步骤

**结论：7.2 未通过、未执行；7.4 不得给出“完成”签字。** 本轮完成的是环境前置（SDK 37 / Build-Tools 37 / NDK / 代理 / adb 无线调试）与构建链路打通，属 D0 的解除条件，不等于验收。

明天恢复顺序：

1. `D:/dev/flutter/bin/flutter.bat build apk --release --no-pub --target-platform android-arm64`（依赖、NDK、SDK 已缓存，应显著快于首次）；
2. `adb install -r build/app/outputs/flutter-apk/app-release.apk`，记录构建 commit 与包名；
3. 按 D1 的 14 项逐条执行并截图存档，结果回填本表（每项写“通过 / 失败 / 阻塞原因”）；
4. 记录 UGC 与 PGC 目标各一组素材（BV/CID 与分 P），以及移动弹幕池与网页 XML 的差异观察；
5. 全部完成后更新 §37，再由独立评审按 §C 执行 7.4 终审。

#### 37.3.1 构建最终结果（23:15 补记）

上一条“构建仍在进行”的现场记录已不成立，补记实际结局：**两次构建均失败，未产出 APK**。

| 尝试 | 结束时间 | 失败点 | 原因 |
|---|---|---|---|
| 1（`GRADLE_OPTS` 传代理） | 22:55 | `plugins.gradle.org` / `kotlin-klib-commonizer-api:2.3.20` | `Remote host terminated the handshake` —— 守护进程未使用 `-D` 代理参数 |
| 2（用户级 `systemProp.*` 代理） | 23:04 | `battery_plus` buildscript 的 `com.android.tools:dvlib:31.12.1` | 先 `dl.google.com` **Read timed out**，重试时 **`Connect to 192.168.101.28:7890 failed: Connection timed out`** |

23:15 复测代理：`curl -x http://192.168.101.28:7890 https://dl.google.com/...` → `Connection timed out after 12001 ms`（代理机已不可达），因此**无法在今晚完成构建**；与代码、Gradle 配置和 SDK 组件无关，属网络侧阻塞。

已缓存的成果（明天直接受益）：`platforms/android-37.0`、`build-tools/37.0.0`、`ndk/28.2.13676358`、Gradle 9.5 发行包与已下载的部分依赖；用户级 `~/.gradle/gradle.properties` 代理配置保留可用。

明天恢复（代理可用后）：

```text
D:/dev/flutter/bin/flutter.bat build apk --release --no-pub --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

若再次出现 `dvlib` 解析超时，属 `dl.google.com` 线路问题，可先手工预取该构件或换镜像/代理节点后再构建；不得因此改动仓库内 gradle 配置。

#### 37.6 测试版发布（供他人协助验收，替代不了 §37.4）

为便于多人并行做 7.2，本轮把当前工作区打包成可安装的测试版并发布。**这不改变 37.4 的结论**：14 项仍未由本人/评审在真机上逐条确认。

| 项 | 值 |
|---|---|
| 仓库 | 上游 `bggRGjQaUbCoE/PiliPlus`（**只读，已禁用推送**）；fork `clsddy/PiliPlus` |
| 分支 | `feature/multi-source-danmaku`（基于 `b91341b3f` + 本轮提交 `37d3363dd`） |
| 发布 | fork 上的 **Pre-release** `msdm-test-1` |
| 资产 | `app-release.apk`，39,303,029 字节（37.5 MB） |
| SHA-256 | `8244a620d6fddaa2754164cb78e6278ff2aca86243dee655ea436f2eaa066233` |
| 包名 / ABI | `com.example.piliplus` / 仅 `android-arm64` |
| 签名 | **Android Debug 证书**（`CN=Android Debug`，SHA-256 `c1a0a322df26…`）——安装前须先卸载官方版或其他签名版本 |

下载：

```text
直连（需能访问 GitHub）：
https://github.com/clsddy/PiliPlus/releases/download/msdm-test-1/app-release.apk
国内代理（实测 206 部分内容可下载）：
https://gh-proxy.com/https://github.com/clsddy/PiliPlus/releases/download/msdm-test-1/app-release.apk
```

发布说明（Release notes）内已附「不需要重复测的自动化结论」与「请重点帮忙验证的 14 项」，与本文件 37.4 的编号一致；测试者反馈回来后按项回填 37.4，并标注反馈来源与设备，不把他人的口头结论直接记为通过。

构建命令与环境（复现用）：

```text
ANDROID_HOME=C:/Users/Administrator/AppData/Local/Android/Sdk \
  D:/dev/flutter/bin/flutter.bat build apk --release --no-pub --target-platform android-arm64
# 依赖/NDK/SDK 均已就绪后约 3 分钟出包
```

本轮为打通构建所做的**机器级**处置（均不在仓库内，不影响代码评审）：

| 处置 | 原因 |
|---|---|
| 安装 `platforms;android-37.0`、`build-tools;37.0.0`、`ndk;28.2.13676358` | 项目 `compileSdk = 37`，原机只有 35 |
| 为 `platforms/android-37` 建目录联接 → `android-37.0` | AGP 按 `android-37` 哈希查找，SDK 已改为 37.0/37.1/37.2 的 minor 版本目录名 |
| `git config --global core.longpaths true` 并恢复 pub-cache 中 `flutter_inappwebview`（33 个文件）与 `flutter_chat_packages`（1 个文件） | 缓存 checkout 因 Windows MAX_PATH 被截断，导致 `flutter_inappwebview_android` javac 报 100 个「找不到符号」 |
| 用户级 `~/.gradle/gradle.properties` 追加 `kotlin.incremental=false`（代理项已移除） | 插件源码在 C:、工程在 D: 触发 Kotlin 增量缓存跨根错误 |

> 上述缓存修复改变了 pub-cache 内容（恢复为依赖声明的 commit），未改 `pubspec.lock`；仓库内 `git status` 除本文件与测试外无其他改动。

#### 37.6.1 改用独立包名的测试版（msdm-test-2）

收到「测试版是否换包名以免影响正式版」的意见后核对代码：项目**自带** `dev` 变体，不需要改任何源码——

```kotlin
// android/app/build.gradle.kts（既有代码，本次未修改）
release {
    if (project.hasProperty("dev")) {
        applicationIdSuffix = ".dev"
        resValue(type = "string", name = "app_name", value = "PiliPlus dev")
    }
}
```

因此重新出包，用 Gradle 项目属性激活该变体：

```text
GRADLE_OPTS="-Dorg.gradle.project.dev=true" \
  flutter build apk --release --no-pub --target-platform android-arm64
```

| 项 | 测试版 1（msdm-test-1） | 测试版 2（msdm-test-2，**推荐**） |
|---|---|---|
| 包名 | `com.example.piliplus` | **`com.example.piliplus.dev`** |
| 应用名 | PiliPlus | **PiliPlus dev** |
| 与正式版 | 同包名，需卸载正式版才能装 | **可共存**（独立沙盒，卸载测试版不影响正式版数据） |
| SHA-256 | `8244a620d6fd…` | **`cb5b52e69666f64417dc1c17267848a094d138cd76bc012c44c7b1a2ae2caf8d`** |
| 大小 | 39,303,029 B | 39,303,029 B |
| 校验方式 | `aapt2 dump badging` 显示 `package: name='com.example.piliplus'` | 显示 `package: name='com.example.piliplus.dev'`、`application-label:'PiliPlus dev'` |

下载：

```text
https://github.com/clsddy/PiliPlus/releases/download/msdm-test-2/PiliPlus-dev-msdm-test2.apk
https://gh-proxy.com/https://github.com/clsddy/PiliPlus/releases/download/msdm-test-2/PiliPlus-dev-msdm-test2.apk
```

`msdm-test-1` 的说明已加「已被 test-2 取代」提示（历史保留，未删资产）。

**未完成项**：本机 `adb install` 返回 `INSTALL_FAILED_USER_RESTRICTED`（MIUI 需在手机上手动确认「继续安装/允许来自此来源」），因此「装到真机并确认与正式版共存」这一步**尚未完成**，需设备持有人点一次确认；装好后应能在桌面同时看到「PiliPlus」和「PiliPlus dev」两个图标。这属于 37.4 第 0 步的安装前置，不改变 14 项仍未验收的结论。
