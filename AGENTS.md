# AGENTS.md — 本仓库的本地开发环境与约定（给 AI / 协作者看）

> 适用于本机（Windows 10 19044）上的 PiliPlus 开发。`openspec/changes/` 下的验证文档会随变更归档，
> 这里放**长期有效**的环境事实与命令约定。最后更新：2026-12-03。

## 1. 工具链

| 项 | 值 |
|---|---|
| Flutter | **3.47.9**（stable，revision `c197ca5199`）位于 `D:\dev\flutter` |
| Dart | **3.13.7**（`D:\dev\flutter\bin\dart.bat`） |
| PATH | 2026-12-03 起 `D:\dev\flutter\bin` 已加入用户 PATH；**脚本/CI 里仍建议写绝对路径**，避免多版本串味 |
| 项目要求 | `android/app/build.gradle.kts`：`compileSdk = 37`、`targetSdk = 37`、`minSdk = flutter.minSdkVersion` |
| 不用 FVM | 仓库无 `.fvmrc`，直接用上面的 SDK |

## 2. 铁律：所有 flutter/dart 命令都加 `--no-pub`

```bash
flutter test  --no-pub test/pages/video/danmaku_merge -r compact
flutter analyze --no-pub
flutter build apk --release --no-pub --target-platform android-arm64
dart format --output=none --set-exit-if-changed <改动文件>
```

**原因（踩过坑）**：本机 `.dart_tool/package_config.json` 被手工修补过——`material_ui` 指向
`hosted/pub.flutter-io.cn` 的本地补丁副本，而 `pub get` 会把它改回 `hosted/pub.dev`，导致
`Type 'StandardBottomSheet' not found`、十多个测试文件加载失败。

- 只在**首次克隆 / 改了 pubspec** 时才需要 `flutter pub get`；跑完必须把 `package_config.json`
  里被改成 `pub.dev` 的路径改回 `pub.flutter-io.cn`（逐条校验目录存在），再复跑测试。
- `.dart_tool/` 已被 `.gitignore` 忽略，**不要提交**。

## 3. 常用门禁与基线

```bash
# 本变更相关目录
flutter test --no-pub test/pages/video/danmaku_merge test/plugin/pl_player -r compact

# 全量相关
flutter test --no-pub test/pages test/utils test/plugin -r compact
flutter analyze --no-pub
openspec validate add-multi-source-danmaku --type change --strict --no-interactive
```

| 门禁 | 当前基线 | 说明 |
|---|---|---|
| `test/pages test/utils test/plugin` | **+231 -2** | 2 例失败固定为 `test/utils/accounts/deleted_account_test.dart`（`GStorage.setting` 未初始化），**属既有失败，不是回归** |
| `flutter analyze` | **38 issues / 0 error / 0 warning** | 新增 `error`/`warning` 视为不通过；新增 info 也要尽量清零 |
| `dart format` | 只对**实际改动文件**跑，期望 `0 changed` | 全仓存在既存漂移 `lib/pages/video/introduction/pgc/controller.dart`，不要顺手格式化它 |

## 4. Android 构建（本机已就绪）

```bash
export ANDROID_HOME=C:/Users/Administrator/AppData/Local/Android/Sdk
flutter build apk --release --no-pub --target-platform android-arm64
# 产物：build/app/outputs/flutter-apk/app-release.apk（约 37.5 MB）
```

| 组件 | 版本/位置 | 备注 |
|---|---|---|
| Android SDK | `C:\Users\Administrator\AppData\Local\Android\Sdk` | `android/local.properties` 已指向它 |
| Platform | `android-35` / `android-36` / `android-37`(联接) / `android-37.0` | AGP 按 `android-37` 查找，`android-37` 是指向 `android-37.0` 的目录联接（SDK 已改为 37.0/37.1/37.2 的 minor 命名） |
| Build-Tools | `37.0.0` | `compileSdk 37` 需要 |
| NDK | `28.2.13676358` | 由 `flutter.ndkVersion` 决定，Gradle 会自动装 |
| Java | `C:\Program Files\Microsoft\jdk-17.0.21.102-hotspot` | 已在 PATH |

构建相关的**机器级**配置（不在仓库里，勿写入仓库）：

| 位置 | 内容 | 原因 |
|---|---|---|
| `git config --global core.longpaths true` | 允许 >260 字符路径 | 否则 pub-cache 里 `flutter_inappwebview` 等 git 依赖会被截断，javac 报大量「找不到符号」 |
| `~/.gradle/gradle.properties` | `kotlin.incremental=false`、`kotlin.incremental.useClasspathSnapshot=false` | 插件源码在 C:、工程在 D:，Kotlin 增量缓存会报 "different roots" |
| 同上（可选） | `systemProp.https.proxyHost/Port` | 需要代理拉 Google 仓库时才加，**不要写进仓库的 `gradle.properties`** |

**两种包名**（项目自带 `dev` 变体，无需改代码）：

```bash
# 正式包名 com.example.piliplus / 应用名 PiliPlus
flutter build apk --release --no-pub --target-platform android-arm64

# 测试包名 com.example.piliplus.dev / 应用名 PiliPlus dev（可与正式版共存）
GRADLE_OPTS="-Dorg.gradle.project.dev=true" \
  flutter build apk --release --no-pub --target-platform android-arm64
```

签名：仓库无 `android/key.properties` 时 release 走 **debug 证书**，可直接侧载；如需正式签名，本机放 key.properties 即可（**不要提交**）。

## 5. 真机 / 模拟器

```bash
adb devices                     # 本机常驻无线调试设备 M2012K11AC / Android 13
flutter devices
adb install -r build/app/outputs/flutter-apk/app-release.apk   # MIUI 需在手机上点「继续安装」
adb exec-out screencap -p > shot.png                            # 留验收证据
```

MIUI 会返回 `INSTALL_FAILED_USER_RESTRICTED`，属系统限制，需设备端手动确认一次，不是构建问题。

## 6. Git 与远端（重要）

| 远端 | 地址 | 用途与推送 |
|---|---|---|
| `origin` | `gh-proxy.com/https://github.com/clsddy/PiliPlus.git` | 个人 fork（经代理），**日常只推这里**：`git push origin <branch>` |
| `github` | `https://github.com/clsddy/PiliPlus.git` | 同一个 fork 的直连地址；本机直连 github.com 常超时，一般不用 |
| `upstream` | `gh-proxy.com/https://github.com/bggRGjQaUbCoE/PiliPlus.git` | 上游，**只读**；pushurl 已设为 `no-push-to-upstream`，任何推送都会失败 |

> 远端命名以 `git remote -v` 的实时输出为准（历史上曾用过 `fork` 这个别名，现已不存在）。

- 本机直连 `github.com` 会超时，git 操作统一走 `gh-proxy.com` 前缀（`gh api` 走 `api.github.com` 正常）。
- `gh` 已登录 `clsddy`（scope 含 `repo`），`gh auth setup-git` 已配置凭据 helper。
- 分支约定：功能开发在 `feature/*` 分支，提交后 `git push origin <branch>`；**严禁**推上游或开 PR 到上游（除非用户明确要求）。
- 提交信息用英文动宾短语，正文可中文；一个提交聚焦一件事。

## 7. OpenSpec 流程

- 变更目录：`openspec/changes/<change-id>/`（当前：`add-multi-source-danmaku`），含 proposal / design / specs / tasks / verification。
- 优先级：**能力规格 > design > tasks > 执行手册**；发现规格与代码冲突时**停下来请求评审**，不要自行绕过。
- 勾选 `tasks.md` 必须有代码 + 测试证据；`verification.md` 只追加，不删历史失败记录。
- 文档校验：`openspec validate <change-id> --type change --strict --no-interactive`。

## 8. 不要做的事

- 不加新依赖、不改 `*.pb.dart` / `*.pbjson.dart` / `*.pbserver.dart` 等生成文件（除非用户明确要求）。
- 不提交 `build/`、`.dart_tool/`、`*.apk`、`key.properties`。
- 不为「让测试通过」而放宽断言；变异验证后必须按 sha256 还原。
- 不做与本任务无关的重构、格式化或依赖升级。
