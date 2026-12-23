# 胶片配方顾问 · 双端 APP

微信小程序「胶片配方顾问」→ **Flutter（Android + iOS）** 迁移工程。

## 当前进度

**APP与小程序现共用360条静态配方，另有27条个人收录。** 数据同步和Flutter性能结果见
[`双端配方同步与性能优化`](docs/双端配方同步与性能优化.md)；原有迁移与USB/PTP真机记录见
[`验收总览`](docs/验收总览.md)。新增配方的离线转换不扩大既有机型/固件的硬件验证结论。

相机连接统一使用 **Android Type-C / USB PTP**。蓝牙页面、实现、原生注册、权限和研究探针已移除。
正式包联网权限、白平衡优先模式、写入校验及持久备份/重连恢复的当前实现与验证见
[`Type-C 安全写入与恢复`](docs/Type-C-安全写入与恢复-20261020.md)。历史研究材料仅作记录，不代表当前产品功能。

| 目标 | 状态 |
|---|---|
| 小程序页面迁移 | ✅ 配方库 / 详情 / 我的配方 / 玩法 / 取景分析 / 导入照片 —— **六个页面全部完成** |
| 手机 Type-C 直连富士相机写预设 | Android 已实现；历史 X-T30 III 局部读写/回滚曾通过，当前改动的相机验收范围见新记录 |
| 导入照片的 43 款边框 | ✅ 经典白边 + 6 款艺术 + 37 款社交/拍立得 |

硬件与平台验收边界：
1. **DR–ISO 最终确证** —— `0xD190` 写 400 被拒，疑似与富士的 DR–ISO 绑定有关，
   需把相机 ISO 设为固定 800 再测一次（相机当前未连接）。
2. **本轮新增安全恢复和白平衡优先模式** —— 离线故障注入与正式包验证不等于机身实测；
   仍需相机连接后读回、重连并核对菜单。
3. **iOS USB 尚未实现** —— 当前相机导入仅开放 Android，iOS 需单独评估与验收。

**故意不做**：小程序「配方收录」页依赖微信云函数 `checkAdmin`，没有后端。
放一个点了没反应的卡片比不显示更糟。

## 快速开始

```bash
source dev-env.sh      # 必须！所有工具链在外置盘，见下
flutter pub get
dart analyze           # ⚠️ 用 dart analyze，不要用 flutter analyze（见「已知问题」）
flutter test
flutter run
```

## 关键前提：工具链在外置盘

本机内置盘仅剩 ~42Gi，装不下 Xcode + Android SDK + 模拟器镜像，
因此**全部大体积组件放在外置盘 `/Volumes/mac外置尿袋`**（954Gi）。

| 组件 | 位置 | 体积 |
|---|---|---|
| Flutter 3.47.6 | `$EXT/flutter` | 3.4G |
| Xcode 27.0 | `$EXT/Xcode.app` | 3.7G |
| Android SDK | `$EXT/dev-cache/android-sdk` | 822M |
| Gradle 9.3.1 + 缓存 | `$EXT/dev-cache/gradle-home` | 749M |
| pub-cache | `$EXT/dev-cache/pub-cache` | — |
| JDK 17（brew，在内置盘） | `/opt/homebrew/opt/openjdk@17` | 304M |

> **外置盘未挂载时 `dev-env.sh` 会直接报错退出**，避免静默回落到旧的内置盘 SDK。
> 外置盘一旦丢失，`flutter` / `xcodebuild` / `gradlew` 全部不可用 —— 这是把工具链外置的固有代价。

详细记录（含踩坑与验证证据）见 [`docs/环境搭建记录.md`](docs/环境搭建记录.md)。

## 网络：必须走国内镜像

本机网络下 **`maven.google.com` 完全不可达**、`services.gradle.org` 大文件传输会中断，
因此工程内已固化了镜像配置：

- `android/settings.gradle.kts` / `android/build.gradle.kts` → 阿里云 Maven 镜像（镜像优先、官方兜底）
- `android/gradle/wrapper/gradle-wrapper.properties` → 腾讯云 Gradle 发行包镜像

改动这两个文件前请先读 `docs/环境搭建记录.md`，否则 Android 构建会卡死。

## 目录结构

```
assets/data/          与小程序同源的JSON数据（sha256与来源见manifest.json）
lib/core/             纯逻辑层（零 Flutter UI 依赖）
  models.dart             数据模型（含机型空数组语义、_curated 策展标记）
  recipe_search.dart      搜索纯函数（移植自 utils/recipeSearch.js）
  library_view.dart       配方库详情视图（移植自 detail/utils/libraryView.js）
  recipe_explain.dart     参数解释文案（移植自 detail/utils/recipeExplain.js）
  recipe_matcher.dart     推荐打分引擎（移植自 capture/utils/recipe-matcher.js）
  recipe_repository.dart  资产加载与查询
lib/ui/library/       配方库列表页
lib/main.dart         入口
tool/gen_golden.js    差分测试黄金文件生成器（只读源仓库，见下）
test/                 单元、差分、界面与协议回归测试
  golden/                 黄金文件：由源仓库原始 JS 生成，供 Dart 移植版比对
docs/                 迁移文档（验收总览 / 环境搭建 / 移植记录 / Type-C 验证）
```

## 纯逻辑层用「差分测试」保证移植忠实

移植 JS 纯函数最怕「看着对、细节错」。因此本项目把**源仓库原始 JS** 在真实数据上的输出
固化成黄金文件，再让 Dart 移植版逐条比对 —— 期望值不是我手写的，机器判定对错。

```bash
node tool/gen_golden.js   # 重新生成黄金文件（源仓库 JS 有改动时）
flutter test              # 当前全套，含360条全量展示、参数字节、搜索与界面比对
```

静态库更新只从小程序已经校验的源导出；个人收录仍由原有独立链路管理：

```bash
node tool/export_app_data.js
node tool/gen_golden.js
node tool/gen_favorites_golden.js
node tool/gen_fxw_camera_contract.mjs
python3 -m unittest test/export_app_data_test.py
```

默认源目录是相邻的`微信小程序大赛。`，可向导出器显式传入源目录和输出目录。生成前完整校验；
新源保留原文参数、来源指纹和兼容复核依据，不再运行历史Film Simulation补全流程覆盖新值。

细节见 [`docs/纯逻辑层移植记录.md`](docs/纯逻辑层移植记录.md)；
移植纪律抓到的**全部 10 个真实缺陷**（含 5 个单元测试看不见、只靠真机与独立审计
才暴露的）汇总在 [`docs/验收总览.md`](docs/验收总览.md) 第 3 节。

## 已知问题

### 无线调试地址换网后会变

`Android.local` 只在 mDNS 下有效，换网络即失效。用 `adb mdns services`
重新发现地址后再 `adb connect <ip>:<port>`。

### `flutter analyze` 在本工程路径下会崩溃

工作区路径 `富士胶片配方 APP` 含**中文 + 空格**，`flutter analyze` 的 LSP 客户端在
解析含该路径的消息时抛 `FormatException: Unterminated string` 并退出码 255。

**绕过方式：改用 `dart analyze`**（功能等价，已验证可用）。

彻底解决需把工作区改成纯 ASCII 路径（如 `~/Documents/film-recipe-app`）——
因为路径同时影响 IDE 与 CI，**建议尽早改名**。

## 文档索引

| 文档 | 看它做什么 |
|---|---|
| [验收总览](docs/验收总览.md) | **先看这份**：做了什么、怎么证明它对、还差什么；含 10 个真实缺陷的汇总与测试构成 |
| [环境搭建记录](docs/环境搭建记录.md) | 工具链为何在外置盘、国内镜像、无线调试、商标来源等待决策项 |
| [纯逻辑层移植记录](docs/纯逻辑层移植记录.md) | 「差分测试」这套方法怎么用，以及移植中的典型陷阱 |
| [Type-C-PTP 验证记录](docs/Type-C-PTP-验证记录.md) | Type-C 直连相机的协议细节与真机验证证据 |
| [Type-C 安全写入与恢复](docs/Type-C-安全写入与恢复-20261020.md) | 当前写入判定、白平衡、持久备份和断线恢复，以及本轮测试/正式包证据 |
| [相机菜单参数统一](docs/相机菜单参数统一-20261020.md) | 全库颗粒粗糙度/尺寸、缺尺寸补小政策、官方菜单术语和逐条审计 |
| [样片缓存与冷启动](docs/样片缓存与冷启动-20261020.md) | 冷启动重复下载的原因、共享磁盘缓存、失败重试与真机验证 |
| [云端收录同步与机身命名](docs/云端收录同步与机身命名.md) | 27 条实时收录快照、中文展示与机身短名、参数转换边界与验证证据 |
| [双端配方同步与性能优化](docs/双端配方同步与性能优化.md) | APP与小程序同源数据、参数及Flutter性能优化的任务和验证 |

## 数据来源与版权

配方数据来自 [Fuji X Weekly](https://fujixweekly.com/)，快照 `2026-10-18`，360 组常规X-T/GFX配方，
涉及 Fujifilm 商标。上架前必须落实来源标注与图片方案，详见 `docs/环境搭建记录.md` 的待决策项。

### 开源协议

本仓库原创源代码与脚本采用 [MIT License](LICENSE)。第三方配方数据、样片图片与 Fuji X Weekly 快照，以及 Fujifilm / FUJIFILM 商标与产品名称，均不在该协议授权范围内，详见 [NOTICE.md](NOTICE.md)。
