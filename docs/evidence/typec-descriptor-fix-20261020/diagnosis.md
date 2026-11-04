# Type-C 属性描述兼容回归 · 2026-10-20

## 用户现象与根因

用户截图（保存为 `user-report.jpg`）报「读取属性描述 0xd18c 失败或返回空数据」，随后页面显示相机断开，颗粒大小按钮不可选。截图没有响应码，不能仅据此区分 GeneralError 与 OK 空描述。本轮 ADB 暂未发现在线手机，未取得这次相机响应的实时事务日志。

代码可确定：错误发生在连接过程的 `getPropDesc(0xD18C)`，位于扫描槽位和建立写入计划之前。上一轮把描述符查询的 GeneralError / 空 OK 当作致命异常，UI 捕获后主动关闭 USB 并清空连接；因此页面的「断开」不能证明用户拔线。

项目既有 `docs/Type-C-PTP-验证记录.md` 第 7.3 节已记录：X-T30 III 的厂商属性描述（含 D18C、D199）返回 GeneralError (0x2002)，实际选槽、属性读取、写入和回读另有验证。本轮漏掉此已知兼容情形。该历史记录不能认定用户这次使用的是相同机型，也不能替代修复后的实机验证。

## 修复边界

- 仅描述符查询兼容厂商属性（>= D000）的 GeneralError，以及 OK 无描述数据，返回 null 并记录响应码和数据长度。
- 标准属性描述的 GeneralError、会话失效、不完整传输、事务错位、USB 超时和断开仍抛出错误；实际属性值读取保持严格。
- 缺描述符继续通过 DeviceInfo 属性表、选槽后回读、完整原始备份、落盘先于写入、写前原值检查、写后逐项回读校验。只读描述符若存在仍有效，不会忽略。
- 白平衡描述缺失不会改写为普通 Auto；仍编译并核对原配方明确指定的模式和 R/B。
- 无当前写入记录时，通信错误不再锁住纯本地颗粒大小选择；有记录且操作失败时仍须先处理记录，不能据此放开写入。

## 回归证据

会话测试首先复现 GeneralError / 空 OK 两项失败，见 `session-red.log`；修复后 9 项通过，见 `session-green.log`。颗粒 UI 测试先复现按钮被锁，见 `ui-red.log`；修复后另覆盖真实 `FujiSession.getPropDesc` 判断收到 D18C / D199 的 GeneralError，连接仍完成，且无写入记录或参数写入。

- 相关会话、UI、白平衡、传输、写入和恢复专项：76 项通过，见 `targeted-tests.log`。
- 全套 `flutter test --no-pub --reporter expanded`：784 项通过，退出码 0，见 `flutter-tests.log`。
- `dart analyze`：No issues found，退出码 0，见 `analyze.log`。
- `git diff --check`：通过。
- 独立只读复查确认选槽、备份、落盘、身份和读回门禁保留，另独立运行会话 9 项通过。

以上是软件和模拟响应验证；本轮未获得在线手机和相机，尚未覆盖安装新包或复测真实相机连接/写入。

## 新版 APK

Release 构建成功（`build-release.log`），63,208,501 字节；构建产物与交付副本 SHA-256 均为 `889dfd4772e115bbd2eb2683ad63c930b052571a4a27c687af7282ad4758b4c3`。交付副本为 `build/app/outputs/flutter-apk/胶片配方顾问-TypeC兼容修复-20261020.apk`。

对最终 APK 执行 aapt 权限检查，有 INTERNET、无蓝牙/定位扫描权限；DEX 中无已移除的 BLE 插件和研究探针。见 `apk-permissions.txt`、`apk-verification.json`。`device-status.txt` 记录本轮 ADB 无在线设备，因此未把生成文件等同于手机已安装。

## 后续新手机安装验收

用户换用 PKB110 / Android 17，经 O+Connect 的 ADB 5037 通道建立无线调试（项目独立的 5038 通道未连接该手机）。按用户要求对同一新版 APK 执行 `install -r`，返回 Success，未执行卸载或清数据。安装后的 base.apk SHA-256 与交付副本一致。

随后强制停止应用并冷启动，`am start -W` 返回 Status: ok / COLD；进程存在，MainActivity 是 topResumedActivity。截图 `new-phone-installed.png` 已打开检查，首页、387 条配方和样片正常显示。本次只验收覆盖安装及启动，未执行相机参数写入。原始结果见 `install-new-phone.log`、`installed-new-phone-sha256.txt`、`launch-new-phone.log`、`foreground-new-phone.txt`。
