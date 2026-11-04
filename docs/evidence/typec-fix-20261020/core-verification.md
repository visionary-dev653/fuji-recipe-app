# Type-C 核心写入与持久恢复验证

日期：2026-10-20。全部为离线假 IO 与本地文件测试，没有对真实相机执行写入。

## 实现

- `PresetWriter` 在备份、写入、恢复前均选择槽位并回读 `0xD18C`，必须与请求槽号一致。真实 FujiSession 适配器选槽成功后等待既有扫描路径采用的 100ms，再交由核心回读；测试假 IO 不等待。
- 计划携带槽位原始备份；拟写字段缺少备份、名称 PTP 原始字节截断或槽号不一致时拒绝建立/执行计划。写入前再次比对原值，确认期间机身设置变化时不会覆盖。
- 所有明确目标均回读，包括被拒字段及原先已相等的目标。被拒、读不到、值不一致均不能得到完整成功。
- 白平衡模式或色温变化时，R/B 漂移加入依赖恢复，按模式→色温→R/B 执行；未指定轴用备份原值保持。假相机模拟模式/色温写入重置漂移，验证最终两轴保持。
- 回滚只写实际不同的字段，并逐字节完整回读。Auto 等模式拒绝色温时，仅在存在模式、色温、R/B 完整备份且色温确实不同的条件下，执行临时 Kelvin→原色温→原模式→原 R/B。任一步被拒或回读不符立即返回失败，事务保留。
- `PresetRecoveryCoordinator` 绑定型号、固件、序列号；写入和恢复都要求三项完整且一致。prepared 及 writing 状态均在修改名称/参数前落盘。prepared 可取消，完整成功后 written 保留备份且只能显式放弃；writing/failed/restoring 不允许直接丢弃。
- 前置检查已证明没有开始参数修改时，失败保留 prepared，允许重新读取机身新设置。真正开始写入后的异常保留 failed 或已落盘的 writing，重新连接后可恢复。
- 文件存储采用临时文件写入、flush、rename；损坏记录明确报错，不当作不存在。仅完整验证恢复后删除事务。

## 红绿记录

最初针对旧 writer 的安全复现出现 7 项预期失败：选槽被忽略、无匹配备份写入、缺少名称备份、拟写字段缺少备份、被拒字段误报校验通过、回滚重写未变化条件字段等。修复后原范围 20 项通过。

随后 WB 模式/色温重置漂移的 2 项复现失败，依赖顺序与备份轴保持修复后通过。

保存的可复查日志：

- `core-red.log`：名称原始字节截断、写前机身变化误进入 failed 两项失败。
- `core-wb-restore-red.log`：Auto 下色温被拒、缺依赖备份仍尝试写、依赖失败仍继续其他写入三项失败。
- `core-recovery-red.log`：损坏名称备份仍可载入的一项失败。
- `core-green.log`：最终两个测试文件合计 **41 项全部通过**，含名称及部分参数写入后 USB 异常、磁盘记录重载、进程仅留下 writing 状态、不同序列号/固件拒绝恢复、恢复失败可重试。
- `core-analyze.log`：本次核心、存储及两个测试文件静态检查 **No issues found**。

执行命令：

```sh
source dev-env.sh
flutter test test/preset_writer_test.dart test/preset_recovery_test.dart --reporter expanded
dart analyze lib/core/typec/preset_writer.dart lib/core/typec/preset_recovery.dart lib/platform/preset_recovery_store.dart test/preset_writer_test.dart test/preset_recovery_test.dart
```

真实机型的最终持久性仍需读原值、写入、读回、拔线重连和相机菜单核对；本记录不将假 IO 通过等同于真实相机验收。
