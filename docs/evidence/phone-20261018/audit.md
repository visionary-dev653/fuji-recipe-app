# Android 真机 UI 验收 · 2026-10-18

结论：本轮已执行路径通过。记录包含真机已操作范围、自动化结果及未覆盖项，不表示全部功能或所有平台均已验收。

## 设备、构建与安装

| 项目 | 事实 |
|---|---|
| 设备 | PHK110，Android 16，API 36 |
| 屏幕 | 1240 × 2772，density 560，逻辑宽约 354 |
| 连接 | 无线 ADB |
| 运行版本 | Flutter arm64 profile，最终玻璃版本 APK 约 46 MB |
| 安装结果 | 覆盖安装返回 Success，最终版本冷启动成功 |
| 构建日志 | `/tmp/film-glass-latest-build.log` |

本目录的 01–02 为旧深色 Dock 基准；03–31 记录玻璃改版与逐项操作过程；32–40 为最终版本首页、搜索、玻璃下滚动和列表末端验证。中途截图保留问题与验证过程，不能都视为最终构建的截图。[dock-before-after.png](dock-before-after.png) 拼接了 01 与 32 的底部裁图，作为真机 Dock 前后对照。

## 最终视觉与交互变更

- 玻璃 Dock 使用圆角内局部 sigma 20 模糊、暖白半透明渐变、细高光描边和柔阴影。三个入口继续用网格、星芒、书签表示，选中项采用白色圆底，图标为深墨色。
- 搜索沿用同一胶囊表面横向变形，结果面板使用更厚的同系材质，背景为 12% 轻遮罩。高对比、辅助导航或减弱动态设置下不执行模糊，采用实底保证可读。
- 页面延伸到 Dock 背后，各页滚动内容末端保留 `88 + safeBottom` 留白。
- Dock 搜索时仅冻结背景子树的键盘 insets，修复内嵌 Scaffold 被键盘挤动；关闭动画结束后再解除冻结。
- 修复快速关闭再打开搜索时的旧关键词残留，缩短首页搜索提示以避免截断。
- 收藏徽标有数量时，导航的名称、数量与点击动作由外层 Semantics 明确提供，内部重复语义被排除；画廊入口补齐无障碍标签。

材质方向参考 [Apple Materials](https://developer.apple.com/design/human-interface-guidelines/materials) 和 [Liquid Glass](https://developer.apple.com/documentation/TechnologyOverviews/liquid-glass)，本次实现及真机验证均基于 Flutter Android。

## 真机操作记录

| 操作 | 结果与证据 |
|---|---|
| 首页基准 | 旧版本首页和搜索状态已留档：[01-baseline-home.png](01-baseline-home.png)、[02-baseline-search.png](02-baseline-search.png)。 |
| 玻璃首页与键盘 | 已查看玻璃首页、展开 Dock 搜索及真实软键盘：[03-glass-home.png](03-glass-home.png)、[04-glass-search-keyboard.png](04-glass-search-keyboard.png)。搜索框位于键盘上方，结果文字可读。 |
| 真实搜索 | 输入 `CC`，返回 8 条配方：[06-search-committed.png](06-search-committed.png)。 |
| 搜索结果进入详情 | 已进入正确配方详情：[07-recipe-detail.png](07-recipe-detail.png)。 |
| 收藏新增与取消 | 已新增收藏，进入收藏页并取消，恢复 0 条：[08-favorite-feedback.png](08-favorite-feedback.png)、[15-favorites.png](15-favorites.png)、[16-favorites-removed.png](16-favorites-removed.png)。 |
| 全屏画廊 | 已进入全屏照片并左右滑动：[09-photo-viewer.png](09-photo-viewer.png)、[10-photo-swipe.png](10-photo-swipe.png)。 |
| 详情参数 | 已展开查看参数：[11-detail-parameters.png](11-detail-parameters.png)。 |
| 机身导入页面 | 已打开导入页面：[12-camera-import.png](12-camera-import.png)。未连接机身执行写入。 |
| 玩法与取景分析 | 已进入玩法及取景分析空态：[18-play-retry.png](18-play-retry.png)、[19-capture-entry.png](19-capture-entry.png)。未进行现场拍摄。 |
| 系统相册选择 | 已打开系统相册，仅选取项目自有样片，完成加载：[21-import-entry.png](21-import-entry.png)、[23-import-photo-loaded.png](23-import-photo-loaded.png)。 |
| 照片款式 | 已从拍立得切换到锡纸，查看预览：[24-import-styles.png](24-import-styles.png)、[25-import-style-changed.png](25-import-style-changed.png)。 |
| 表单与保存入口 | 已滚动查看表单及保存按钮，仅聚焦作者署名字段：[26-import-form.png](26-import-form.png)。未保存或导出。 |
| 最终构建回归 | 最终玻璃版本已安装并冷启动，已查看首页、展开与关闭搜索：[32-final-home.png](32-final-home.png)、[33-final-search.png](33-final-search.png)、[34-final-search-closed.png](34-final-search-closed.png)。 |
| 滚动玻璃质感 | 已滚动首页，确认真实照片从 Dock 背后经过：[35-final-scroll-through-glass.png](35-final-scroll-through-glass.png)。 |
| 列表末端可达性 | 顶部搜索 `CC` 得到 8 条结果，滚至末端，最后一排底边为 2366、Dock 顶边为 2520，卡片完整露出且可点击：[39-library-end-clearance.png](39-library-end-clearance.png)。 |
| 筛选恢复 | 已清空测试关键词，返回首页浏览状态：[40-library-filter-cleared.png](40-library-filter-cleared.png)。 |

## 证据解释与观察边界

- `04-glass-search-keyboard.png` 是真实软键盘下的 Dock 验证。后期微信输入法出现零高度 IME 框，照片编辑页只确认了字段聚焦；`27-import-keyboard.png` 至 `31-import-input-reopen.png` 不作为该页真实软键盘布局通过的证据。
- `05-search-result.png` 的候选浮层由 ADB 注入字母触发，属于输入法界面，不能据此认定产品出现异常浮层。
- 从取消收藏后的空状态第一次点玩法未切换，第二次进入正常，后续暂未复现；保留该观察，不给出未经验证的原因或宣称已修复。
- 最终截图中玻璃与背景图片的关系、入口图标和中文结果可读性已检查；没有进行帧率、掉帧率或触感的量化测试。

## 自动化与构建结果

| 检查 | 结果 | 记录 |
|---|---|---|
| Flutter 测试 | 623 项通过，0 失败 | `/tmp/film-glass-final-tests.log` |
| Dart 静态检查 | No issues found | `/tmp/film-glass-final-analysis.log` |
| 差异格式检查 | `git diff --check` 通过 | 本轮命令检查 |
| Android 构建 | arm64 profile 成功，APK 约 46 MB | `/tmp/film-glass-latest-build.log` |
| 真机安装与启动 | 覆盖安装 Success，冷启动成功 | 最终截图 32–34 |

## 收尾与未覆盖

- 列表末端可达性已确认，测试筛选已清空。
- 项目自有样片仅有一个媒体条目 id `1000173932`。已删除该媒体条目、精确路径对应的测试文件及空目录，复查返回 `No result found`，清理完成。
- 尝试系统 `screenrecord` 时，写入 `/sdcard` 和 `/data/local/tmp` 均被拒绝，返回 `Permission denied`。本轮未生成视频，也未绕过系统录屏限制；使用截图和 `dock-before-after.png` 留证。

未进行现场拍摄、保存或导出成片、真实机身参数写入。照片编辑页的真实软键盘布局尚未确认，iOS 真机和设备性能量化未覆盖。

上一阶段 4 组视口/字号共 53 状态的 Flutter 离屏验收仍保存在仓库，并由 [design-qa.md](../../../design-qa.md) 单独作为历史记录保留；它们不能替代本轮真机操作证据。
