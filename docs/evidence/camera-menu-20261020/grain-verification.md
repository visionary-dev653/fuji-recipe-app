# 颗粒官方菜单语义与写入映射验证

2026-10-20。仅离线解析、映射与编码验证，未操作真实相机。

## 修改

- 新增 `lib/core/grain_menu.dart`。独立表示粗糙度（关、弱、强）和尺寸（小、大），默认严格保留未知尺寸；启用 `defaultMissingSize: true` 时仅将缺失尺寸补为小，并记录 `sizeWasDefaulted`。
- `canonicalValue` 使用 `Off`、`Weak, Small` 等统一值；`menuText` 使用官方中文菜单字段，补全尺寸明确附注“尺寸按小补全”。关闭不补尺寸，明确的大尺寸不修改。
- `parseGrainDetailed`、`parseGrain` 保持严格解析缺尺寸的行为；配方映射按用户明确确认的补小政策执行，原文与具体粗糙度、尺寸均保留在映射说明。
- 两条精确的旧机型兼容注释可解析；其他条件文字、多个备选值、强弱或尺寸冲突均保留原文，禁止产生 D195 写目标。
- 残留 `Grain Size` 表示分列尺寸未能合法合并，不能视为简单缺尺寸；多个原始颗粒别名给出不同值也阻止写入。
- 删除未经证明的 `Neo Classic → Classic Chrome` 单一猜测，明确的 Classic Chrome、CC 别名保留。
- 范围优先仍不引入未知寄存器写入，并明确说明不自动降为 DR400。

## 编码边界

内部 `GrainEffect.weakLarge = 0x0102`，通过既有 `preset_translate` 转换后 D195 实际值为 4，原始字节 `0400`；强、大同理为内部 `0x0103` → D195 值 5 → `0500`。本次没有直接发送内部枚举或修改该协议转换表。

## 验证

- `grain-red.log`：新增共享解析尚不存在，且旧配方映射在补小、官方菜单与旧机型精确注释、PTP 编码三个新增期望上失败。
- `grain-split-and-alias-red.log`：Neo Classic 猜测与非法分列尺寸两项失败。
- `grain-dimensions-red.log`：错误地把“粗糙度：小，尺寸：弱”解析为弱、小，修复后拒绝。
- `grain-alias-conflict-red.log`：多个别名强弱冲突被第一项吞掉，修复后禁止写入。
- `grain-explicit-size-alias-red.log`：别名中的明确大尺寸被第一项缺尺寸补小覆盖，修复后禁止写入。
- `grain-green.log`：最终 **40 项全部通过**。
- `grain-analyze.log`：4 个修改/新增核心与测试文件静态检查 **No issues found**。

```sh
source dev-env.sh
flutter test test/grain_menu_test.dart test/recipe_to_preset_test.dart --reporter expanded
dart analyze lib/core/grain_menu.dart lib/core/ptp/recipe_to_preset.dart test/grain_menu_test.dart test/recipe_to_preset_test.dart
```

官方菜单依据：[富士 X100VI 中文手册](https://app.fujifilm-dsc.com/zhs/manual/x100vi/menu_shooting/image_quality_setting/)。其中粗糙度与尺寸是两个菜单项；补小是用户确认的统一政策，不是官方从“弱”推导“小”的规则。
