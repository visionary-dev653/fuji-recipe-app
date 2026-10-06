# 胶片配方顾问 · 双端 APP

微信小程序「胶片配方顾问」→ **Flutter（Android + iOS）** 迁移工程。

## 当前进度

**两条主线都已跑通，551 项测试全绿。** 全局视图与验收证据见
[`docs/验收总览.md`](docs/验收总览.md)。

| 目标 | 状态 |
|---|---|
| 小程序页面迁移 | ✅ 配方库 / 详情 / 我的配方 / 玩法 / 取景分析 / 导入照片 —— **六个页面全部完成** |
| 手机 Type-C 直连富士相机写预设 | ✅ **真机验证通过**（读槽 / 写槽 / 备份回滚 / 配方→寄存器映射 / UI 全链路） |
| 导入照片的 43 款边框 | ✅ 经典白边 + 6 款艺术 + 37 款社交/拍立得 |

尚未完成的两件事：
1. **DR–ISO 最终确证** —— `0xD190` 写 400 被拒，疑似与富士的 DR–ISO 绑定有关，
   需把相机 ISO 设为固定 800 再测一次（相机当前未连接）。
2. **iOS 侧完全未验证** —— USB 直连在 iOS 要走 ImageCaptureCore，
   可行性风险显著高于 Android，尚未评估。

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
assets/data/          664KB 配方数据（由小程序仓库导出，sha256 见 manifest.json）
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
test/                 57 项测试
  golden/                 黄金文件：由源仓库原始 JS 生成，供 Dart 移植版比对
docs/                 迁移文档（验收总览 / 环境搭建 / 移植记录 / Type-C 验证）
```

## 纯逻辑层用「差分测试」保证移植忠实

移植 JS 纯函数最怕「看着对、细节错」。因此本项目把**源仓库原始 JS** 在真实数据上的输出
固化成黄金文件，再让 Dart 移植版逐条比对 —— 期望值不是我手写的，机器判定对错。

```bash
node tool/gen_golden.js   # 重新生成黄金文件（源仓库 JS 有改动时）
flutter test              # 57 项，含 358 条全量 + 525 个取值组合 + 63 组特征向量比对
```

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

## 数据来源与版权

配方数据来自 [Fuji X Weekly](https://fujixweekly.com/)，快照 `2026-08-30`，358 条，
涉及 Fujifilm 商标。上架前必须落实来源标注与图片方案，详见 `docs/环境搭建记录.md` 的待决策项。
