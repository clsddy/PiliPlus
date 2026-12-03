# 7.x 阶段提示词（按 EXECUTION_GUIDE §12 生成）

> 生成时间：2026-12-02
> 前置状态：6.1～6.4 已实现并提交（`b91341b3f`）；A（§35）、A′（§35.11）与 B（§36）已完成；7.1 门禁全绿，7.3 仅自动化部分完成。
> 当前下一步：**7.2 真机验收**（本机环境暂不具备 Android 构建/设备条件，见 D0），之后才是 C（7.4 独立评审）。
> 使用顺序：**A（6.x 收尾）→ A′（复核修正，见下）→ B（7.1 + 7.3 自动化）→ 用户执行 7.2 真机 → C（7.4 独立评审）**。
> 每次只把一个代码块交给对应模型；不要把 A/B/C 同时交给同一个会话。

## 0. 本轮基线（所有提示词共用）

| 项 | 基线 |
|---|---|
| Flutter / Dart | 3.47.9 / 3.13.7（`D:\dev\flutter\bin`，不在 PATH） |
| `danmaku_merge` + `pl_player` | `+173` 全过 |
| `pages` + `utils` + `plugin` | `+218 -2`（仅 `deleted_account_test.dart` 两例既有失败） |
| `flutter analyze --no-pub` | `38 issues`，0 error / 0 warning |
| `dart format` | 改动文件 `0 changed` |
| `openspec validate --strict` | valid |
| 已知未验证 | 真机、PiP、真实 `localCache`、真实举报请求 |

---

## A. 核心实现模型：6.x 收尾（先做这一份）

```text
你是本变更的核心实现模型，仓库为 D:\work\PiliPlus，变更目录为 openspec/changes/add-multi-source-danmaku。

先完整阅读：proposal.md、design.md、specs/multi-source-danmaku/spec.md、specs/danmaku-part-alignment/spec.md、tasks.md、EXECUTION_GUIDE.md、verification.md（重点 §31～§34）。

当前状态：
- 6.1～6.4 已实现并提交（b91341b3f）；§32 的修复仍在工作区，未提交。
- §33、§34 是独立复核，结论为 6.x 可放行；tasks.md 的 6.1～6.4 仍未勾选。
- 本轮只做 6.x 收尾，不进入 7.x，不新增依赖，不修改生成的 protobuf，不做无关重构。
- 优先级：能力规格 > design > tasks > 执行手册。发现规格或设计与真实代码冲突时停止并请求评审，不擅自绕过。

本轮任务（全部完成后再跑门禁）：

A1（中，必做）举报请求必须使用已解析的 DanmakuInteractionTarget
- 现状：`header_control.dart` 的 `reportDanmaku(context, {extra, ctr})` 内部用 `extra.sourceCid ?? ctr.cid!` 重新计算 CID；`header_control.dart` 与 `pl_player/view/view.dart` 的 `onReport` 已经拿到 `target` 却将其丢弃。
- 要求：让 `reportDanmaku` 接收并使用 `DanmakuInteractionTarget`（`target.cid`、`target.id`），删除举报路径上的重复表达式；两处 `onReport` 传入已解析的 `target`。原生条目仍回退目标 CID。
- 测试要求：必须断言真实请求参数，而不是只断言回调收到的 target。可把请求参数构造提取为可注入/可观察的函数（默认仍调用 `DanmakuHttp.danmakuReport`），测试断言外部条目（sourceCid=200、targetCid=100、id=7）实际收到 cid=200、dmid=7；原生条目（id=8）收到 cid=100。测试不得发起真实网络请求。
- 验收：把实现中的 `target.cid` 临时改回 `ctr.cid!`，新增测试必须失败；按 sha256 还原后再跑一遍全绿。

A2（低，必做）为 `_restore` 的 `finally identical` 补确定性回归
- 场景：旧一轮恢复在 `addSource` 中挂起，此时切换目标并启动新一轮恢复；旧轮 finally 不得把新一轮的 `_restorePending` 清空。
- 断言：新一轮全部完成后，存储会话应包含新旧来源（如 `[400, 500]`），而不是只剩第一条。
- 不要用 20ms `Future.delayed` 碰运气；用 store/host gate 控制时序。
- 验收：删除 `if (identical(_restorePending, pending))` 后该用例必须失败。

A3（低，必做）`removeSource` 同步清理恢复 pending（§34.3）
- 场景：保存会话有 200/300；恢复 200 仍在加载；用户手动添加 300 后移除 300；200 完成后不得再次请求或复活 300。
- 断言：请求序列为 `[200, 300]`，最终 `sources == [200]`（或至少不含 300）。
- 实现可在 `removeSource` 中移除 `_restorePending` 同 CID 项，或记录本轮被显式移除的 CID 并跳过；不要把「移除一个来源」扩大成取消所有恢复。

A4（低，建议，做不做都要说明）健壮性
- `_restore` 对单条 `addSource` 加 try/catch：单来源异常按失败隔离，继续下一条，`restoreFuture` 不携带未捕获异常；用宿主抛错的测试验证剩余来源仍恢复。
- `readLatest` 在写链挂死时提供兜底（正常路径仍必须等待队列，超时后才降级 `read()` 并记录）；用永不完成的 sink 验证不会永久停摆。
- 若判断不宜实现，需在报告中说明理由和风险。

约束：
- 不修改 tasks.md 复选框，只在报告中给 6.1～6.4 的勾选建议。
- 更新 verification.md，新增「§35 6.x 收尾」一节，只追加，不删改 §31～§34 的任何失败记录、偏差、未验证项。
- 临时变异测试必须删除或还原，报告 sha256。

完成后运行并报告：
D:\dev\flutter\bin\flutter.bat test --no-pub test/pages/video/danmaku_merge test/plugin/pl_player -r compact
D:\dev\flutter\bin\flutter.bat test --no-pub test/pages test/utils test/plugin -r compact
D:\dev\flutter\bin\flutter.bat analyze --no-pub
D:\dev\flutter\bin\dart.bat format --output=none --set-exit-if-changed <实际改动文件>
openspec validate add-multi-source-danmaku --type change --strict --no-interactive

基线：+173；+218 -2（仅 deleted_account_test 两例既有失败）；38 issues / 0 error；0 changed；valid。新增用例后总数可增加，但不得出现新失败、新告警。

交付：
1. 实际修改文件清单；
2. 每项任务对应的测试名与结果；
3. 变异验证记录（改了哪一行、哪个用例失败、sha256 还原值）；
4. verification.md §35 的更新摘要；
5. 6.1～6.4 勾选建议；
6. 剩余风险与未验证项。

没有代码与测试证据不得宣称完成。
```

---

## A′. 核心实现模型：A 复核修正（B 之前必须做）

```text
你是本变更的核心实现模型，仓库 D:\work\PiliPlus。A 已完成，但独立复核发现两处必须收口；本轮只做 A′1、A′2 与记录，不进入 7.x。

先读 verification.md §35、lib/pages/video/danmaku_merge/session_store.dart、lib/pages/video/widgets/header_control.dart 及 test/plugin/pl_player/danmaku_report_test.dart。

A′1（中，必须修）回退 writeTimeout：它会真实造成“旧覆盖新”
- 现状：`_enqueue` 对 `_sink.write(book)` 加了 2s timeout；超时后队列继续，但底层 write 并未取消。
- 已用临时用例复现（MemoryDanmakuSessionSink 的 beforeWrite 只挡第一次写）：
  1) save(会话 200) 被 gate 挂起；
  2) 等 `writeTimeout + 100ms`，让 A4b 超时；
  3) save(会话 300) 正常完成，存储为 300；
  4) 释放 gate，让迟到的 200 落盘；
  5) 实际存储变为 200。Expected: 300 / Actual: 200。
- 该行为直接违反 6.1「保存中再改偏移、两个控制器同时写入不得旧覆盖新」，不是“理论风险”。
- 要求：删除 `writeTimeout`、`writeTimeouts`、`_sink.write(...).timeout(...)`、相关 debugPrint 与 `dart:async` 的 TimeoutException 导入；恢复严格 FIFO 写入；删除 `test/pages/video/danmaku_merge/session_store_timeout_test.dart`。
- `readLatest` 保持“有在途写就等队列”的现状；把「写链挂死则恢复永久停摆」作为已知低风险记录，本轮不修（若坚持保留超时，必须给出迟到写完成后重写最新快照的防覆盖方案，并补一条上述竞争的回归用例；做不到就不要保留）。
- 更新 verification.md：在 §35.9 追加一行修正（不要删原句），并新增 §35.11「复核修正」，记录复现步骤、Expected/Actual、回退决定与删除的用例。

A′2（中，必须修）让 `reportDanmaku` 结构上无法重算 CID
- 现状：`danmaku_report_test.dart` 只调用 `submitDanmakuReport`，从未执行 `reportDanmaku`；把 `reportDanmaku` 内改回 `extra.sourceCid ?? ctr.cid!`，这两个用例仍会全绿。原 P1 的“丢弃 target”可以在 `reportDanmaku` 体内原样复活。
- 要求：`reportDanmaku` 不再接收 `VideoDanmaku extra`，改为：
  `reportDanmaku(BuildContext context, {required String mid, required DanmakuInteractionTarget target, required PlPlayerController ctr})`；
  内部只用 `target.cid`、`target.id` 与 `mid`，删除对 `extra` 的任何引用。两处调用点改传 `extra.mid`。
- 这样 `reportDanmaku` 作用域内没有 `sourceCid` 可供重算，举报 CID/ID 只有一个来源。
- 更新 §35.2：明确“测试覆盖 `submitDanmakuReport` 端口；`reportDanmaku` 由签名消除重算可能，未执行登录/举报弹窗流程”，不再写“已覆盖真实请求路径”。
- 若能在不引入大量 fake 的前提下补 `reportDanmaku` 的 widget 测试，优先做；做不到就按上述口径记录，不得夸大覆盖。

约束：不改 tasks.md 复选框；只追加 verification.md，不删 §31～§34；不改依赖、protobuf、无关文件；临时用例删除，变异按 sha256 还原。

完成后运行：
D:\dev\flutter\bin\flutter.bat test --no-pub test/pages/video/danmaku_merge test/plugin/pl_player -r compact
D:\dev\flutter\bin\flutter.bat test --no-pub test/pages test/utils test/plugin -r compact
D:\dev\flutter\bin\flutter.bat analyze --no-pub
D:\dev\flutter\bin\dart.bat format --output=none --set-exit-if-changed <改动文件>
openspec validate add-multi-source-danmaku --type change --strict --no-interactive

说明：删除 1 个超时用例后，本轮预期约为 +178 与 +223 -2（以实际输出为准）；不得出现新失败/新告警。交付修改文件、复现与回退记录、门禁结果、§35.11 摘要、6.x 勾选建议是否变化。
```

---

## B. 核心实现模型：7.1 门禁 + 7.3 自动化

```text
你是本变更的核心实现模型，仓库 D:\work\PiliPlus。

前置：提示词 A 与 A′ 已完成，verification.md 已有 §35 与 §35.11，6.x 收尾用例全绿。若 §35.11 不存在或门禁不绿，停止并先完成 A′。

先读 proposal.md、design.md、两份 specs、tasks.md、EXECUTION_GUIDE.md、verification.md（§31～§35.11）。

本轮只执行 tasks.md 7.1 与 7.3 的自动化部分，不执行 7.2 真机，不把 7.3 写成真机通过。

7.1 自动化与仓库门禁
1. 使用项目 Flutter 工具链（D:\dev\flutter\bin，若不在 PATH 用绝对路径），全部 --no-pub。
2. 跑全量 `flutter test`，记录通过/失败数与失败用例名；与 verification.md 0.1 基线比较，区分既有失败与新增失败。
3. 跑 `flutter analyze --no-pub`，记录 issue 总数、error/warning 数；与基线 38 / 0 error 比较。
4. 对本次全部改动 Dart 文件跑 `dart format --output=none --set-exit-if-changed`。
5. 核对依赖与生成文件：`pubspec.yaml`、`pubspec.lock` 无新增依赖；`git diff` 不含 `*.pb.dart`、`*.pbjson.dart`、`*.pbserver.dart` 等生成文件；列出全部改动文件，确认没有无关重构。
6. `openspec validate add-multi-source-danmaku --type change --strict --no-interactive`。
7. 在 verification.md 新增「§36 7.1 门禁与 7.3 自动化」，贴命令与真实输出摘要。

7.3 压力与资源（自动化可验证部分）
至少覆盖并在 §36 记录用例名：
- 两个各 5000 条弹幕的来源：单来源分段并发峰值 ≤3；两来源批量时仍不超过设计上限；加载进度与实际分段数一致。
- 一个单分段 >10000 条：段内分块让出事件循环，事件队列不被长时间阻塞（沿用 3.2 的计时器让出证据）。
- 长视频多分 P：只请求已选 CID；连续 seek 20 次不新增正文请求；切目标后旧来源数据释放（controller 清空、host detach、无旧目标弹幕进入新目标）。
- 取消：加载中取消/切目标/关闭，不产生无界重试；已就绪来源保留。
- 双来源 5000 条下的资源释放：至少断言 controller/store/host 引用被清理；如无法可靠测量 RSS，明确写「未测 RSS」。
- 以上若使用构造数据，必须标注「自动化构造，非真机」；真实长视频、真实 localCache、PiP 留给 7.2/7.3 真机。

约束：
- 只改测试与 verification.md；若发现需要改生产代码的缺陷，先停止，给出复现、影响和最小修复方案，不擅自扩大改动。
- 不修改 tasks.md；给出 7.1 勾选建议，7.3 只能给「自动化部分完成，真机部分未验证」。
- 只追加 verification.md，不删改历史。

交付：修改文件、7.1 全量测试结果与基线对比、7.3 用例与结果、未验证项、勾选建议。
```

---

## C. 独立评审模型：7.4 最终验收

```text
你是未参与实现的独立验收评审。仓库 D:\work\PiliPlus，变更目录 openspec/changes/add-multi-source-danmaku。

先完整阅读 proposal、design、两份 specs、tasks、EXECUTION_GUIDE、verification（§1～§36，重点 §31～§36），再检查实际代码差异、测试与任务复选框。

前提：实现模型已完成 6.x 收尾（§35）、7.1 门禁与 7.3 自动化（§36）；用户已执行 7.2 真机并在 verification 记录。若 7.2 没有记录，不得给出「完成」结论，只能给「自动化通过、真机未验证」。

本轮只读评审，不直接重写功能：
1. 建立两个 capability 的全部 SHALL/MUST 场景 → 代码/测试/真机证据映射，逐条标通过、失败、未验证；不得用「代码看起来正确」代替证据。
2. 独立复核 §33 P1、P2 与 §34.3 是否真的关闭：
   - 举报路径是否使用已解析 target，新增测试是否能拦住「改回 ctr.cid」的变异；
   - finally identical 是否有确定性回归，去掉保护是否失败；
   - removeSource 后 pending 是否还会复活。
3. 对抗性检查：快速切 CID、同源连续刷新、迟到 isolate、多实例存储写入、部分分段失败、弹幕开关/PiP、空弹幕、来源 CID 交互、恢复中清空/移除/手动重加、大来源与连续 seek。
4. 自己运行格式、静态分析、相关测试与 openspec strict；不采信实现模型贴的结果。
5. 核对 tasks.md 复选框与实际证据是否一致；检查未验证平台、依赖、生成文件、无关改动；检查 verification 是否删除或弱化历史失败。
6. 按阻塞/高/中/低列出问题，给复现步骤与违反条款；给出「可完成 / 修复后复审 / 需回到设计」结论。
7. 若发现问题，修复后必须重跑受影响门禁；不得把未执行场景写成通过。

输出：A 任务结论表、B 问题清单、C 门禁实跑表、D 规格场景矩阵结论、E 未验证项、F 最终结论。临时用例运行后删除，变异按 sha256 还原，并在报告中声明。
```

---

## D. 用户 7.2 真机验收清单（Android 主 + Windows 辅）

### D0. 本机环境前置（2026-12-02 实测，当前不满足）

| 检查 | 实测 | 影响 |
|---|---|---|
| `flutter devices` | 仅 Windows (desktop) 与 Edge (web)，**无 Android 设备** | 无法安装/操作 Android 真机 |
| `flutter doctor` Android | Android SDK **35.0.0**；Flutter 要求 SDK 36 + BuildTools 28.0.3 | Android 构建前置不完整 |
| 项目 Gradle | `android/app/build.gradle.kts`：`compileSdk = 37`、`targetSdk = 37` | 需要 Android SDK Platform 37 |
| 网络 | `flutter doctor` 访问 `maven.google.com` 超时 | Gradle 依赖可能无法拉取 |

**7.2 开始前必须完成（任选其一）**：

1. 本机构建：安装 Android SDK Platform 37 + 对应 BuildTools，修复 `maven.google.com` 访问（代理/镜像），连接开启 USB 调试的真机；`flutter devices` 能看到设备后，再 `flutter run --release -d <deviceId> --no-pub`。
2. 异机构建：在 CI/另一台已配好 Android SDK 37 的机器构建同 commit 的 APK，安装到真机；构建机与安装包版本必须记录在 §37。

未完成上述前置前，7.2 只能标“未执行”，不得用 Windows 结果替代 Android 结论。

### D1. 验收项

> 手册登记的主用平台是 **Android 主 + Windows 辅**。7.2 必须在 Android 真机执行；Windows 只作补充，不能替代 Android 结论。全程不执行真实点赞、举报、撤回。

| # | 验收项 | 操作 | 通过标准 |
|---|---|---|---|
| 1 | 原生回归 | 不启用多源，播放普通 UGC | 与基线一致，无新增来源请求 |
| 2 | 单 P 合流 | 链接添加单 P 来源并 seek | 原生/外部按各自时间显示，无重复 |
| 3 | 多来源管理 | 添加两个来源，分别调偏移并删除一个 | 只影响目标来源，不暂停、不跳转 |
| 4 | 多分 P 来源 | 只选部分分 P 并计算顺延 | 只下载已选 CID，顺延符合规格 |
| 5 | 同目标去重 | 尝试添加当前目标 CID | 明确拒绝，原生弹幕不变 |
| 6 | 空来源 | 添加零弹幕来源 | 就绪 0，不报假错误、不重试 |
| 7 | 错误隔离 | 失效/受限来源与有效来源批量添加 | 有效项成功，失败项独立可重试 |
| 8 | 快速切换 | 加载中连续切换 20 次 CID | 无旧来源、旧提示或旧状态进入新目标 |
| 9 | 显示切换 | 弹幕开关、全屏、Android PiP 交替 | 外部来源不重复恢复/下载，原生生命周期不变 |
| 10 | 会话隔离 | 同 BV 两个 CID 分别配置并重启 | 各恢复各的来源和偏移 |
| 11 | 会话恢复 | 配置多来源后退出应用再进入；同 BV 切另一 P | 恢复一轮、不重复下载；不套用错误会话 |
| 12 | 大来源 | 两个各 5000 条来源、长视频、单段超 10000 条连续 seek | 不重新下载、不全量重建，UI 可交互 |
| 13 | 取消与断网 | 加载中断网、退后台、关闭页面 | 无无界重试，已就绪数据保留 |
| 14 | 交互参数 | 用 mock/日志检查点赞/举报 | 来源 CID/ID 正确，无真实写请求 |

完成 7.2 后，在 `verification.md` 新增「§37 7.2 真机结果」，记录：日期、设备型号与 Android 版本、构建方式、UGC/PGC 素材、逐项结果、未验证项与阻塞原因。7.4 评审只认这份记录，不认聊天里的口头结论。

---

## E. 放行规则

- A 完成后：6.1～6.4 才可勾选；勾选前确认 §35 有对应测试名与真实输出。
- B 完成后：7.1 可勾选；7.3 只能勾「自动化部分」，真机部分保持未勾选。
- C 给出「完成」的前提：§37 真机记录齐全，且无阻塞级/高优先级问题；否则只能「修复后复审」或「自动化通过、真机未验证」。
