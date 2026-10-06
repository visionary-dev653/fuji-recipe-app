# Type-C 直连富士相机 · PTP 通路验证记录

> 日期：2026-10-06 · 工作区 `/Users/xingchen/Documents/富士胶片配方 APP`
> 结论：**USB PTP 通路已在真机跑通**（这是前期 uni-app 版从未达到的状态）

## 0. 一句话结论

在 Flutter 工程中实现了 Android USB Host → 富士相机的 PTP 通路，真机验证通过：

```
③ OpenSession…        → OK
④ GetDeviceInfo…      → OK data=377B
✅ 握手成功：FUJIFILM X-T30 III (fw=1.10, sn=593538313031260619454A1012E794, ops=20, props=62)
```

**交叉验证**：Android USB 栈独立读到的 USB 描述符是
`serial null/FUJIFILM X-T30 III/1.10/593538313031260619454A1012E794` ——
型号 / 固件 / 序列号三项与 PTP 解析结果完全一致，证明协议解析正确。

---

## 1. ⚠️ 首要根因：Android `usbfs` 的 16384 字节 bulk 上限

**这是前期 uni-app 版失败（`bulkTransfer` 返回 -1）的真正原因，也是本实现第一版的失败原因。**

Linux 内核 `usbfs` 定义了：

```c
#define MAX_USBFS_BUFFER_SIZE   16384
```

超过它的 bulk 请求被内核**直接以 `-EINVAL` 拒绝**，表现为 `bulkTransfer` **立即**返回 -1
（耗时 **0ms**），而**不是**等到超时；并且**清端点 halt 无效**，因为端点根本没有 stall。

### 诊断依据（实测日志）

```
clearHalt addr0x1  -> 0        ← 控制传输正常
clearHalt addr0x81 -> 0        ← 清 halt 成功
bulkOut ok: len=16 -> 16       ← 写正常
bulkIn 第 1/3 次失败：-1 (0ms, maxLen=65536, timeout=5000ms) ← 0 毫秒
```

**0ms + 清 halt 无效 + 写正常** 这三个特征同时出现，就排除了「相机没回应」（那会等到 5s）
和「端点 stall」（清 halt 会生效），指向「请求本身被内核拒绝」。

### 为什么两边都踩了

| 实现 | 读缓冲 | 结果 |
|---|---|---|
| FilmKit（WebUSB / Chrome） | 512 KB | ✅ WebUSB 能接受大缓冲 |
| uni-app 移植版 | 512 KB | ❌ 照抄了 WebUSB 的参数 |
| 本实现第一版 | 64 KB | ❌ 同上 |

**这是纯平台差异**：WebUSB 与 Android usbfs 对单次 bulk 传输的限制完全不同。

### 修复

- 原生侧 `MAX_BULK_BYTES = 16384`，`bulkOut` 内部自动分块，`bulkIn` 夹紧请求长度
- Dart 侧 `ptpReadChunkSize` / `ptpWriteChunkSize` 均设为 16384，容器超过时循环续读

---

## 2. ⚠️ 修复的另一处真 bug：CLEAR_FEATURE 请求码写错

```kotlin
// ❌ 错误
private const val REQ_CLEAR_FEATURE = 0x02   // 0x02 是 bmRequestType 的「接收方=端点」位
// ✅ 正确
private const val REQ_CLEAR_FEATURE = 0x01   // USB 标准请求 CLEAR_FEATURE = 0x01
```

两者都以 `0x02` 出现，极易混淆。写错时 `controlTransfer` **返回 0（看似成功）**，
但实际发出的是保留请求，端点 stall 从未被清除 —— 属于**静默失效**。

---

## 3. ⚠️ Android 平台差异：USB close/reopen 之后相机不再响应

FilmKit（WebUSB）的 `0x201E stale session` 恢复顺序是
**CloseSession → USB reset（release+close+reopen+claim）→ 重试 OpenSession**。

在 Android 上照抄这个顺序**会失败**。实测：

```
OpenSession → SessionAlreadyOpen
CloseSession → OK                    ← 关闭成功
resetConnection（close + reopen）
bulkOut ok: len=16 -> 16
bulkIn 失败：-1 (5108ms)             ← 5 秒超时，相机完全不回应了
```

**USB 层重置之后相机就不再响应任何请求。** 因此改为**两级恢复**：

1. **阶段一（优先）**：CloseSession + 事务号归零，**在现有 USB 连接上**重试 OpenSession
2. **阶段二（最后手段）**：仅当阶段一仍失败，才做 USB 层重置

阶段一实测成功：

```
OpenSession → SessionAlreadyOpen
CloseSession → OK
OpenSession 重试（同连接）→ OK        ← 恢复成功
```

---

## 4. ⚠️ 富士 DeviceInfo 偏离 PTP 规范：数组是 uint16 而非 uint32

PTP / ISO 15740 规定 `DeviceInfo` 中：

```
AUINT32 OperationsSupported
AUINT32 EventsSupported
AUINT32 DevicePropertiesSupported
AUINT16 CaptureFormats
AUINT16 ImageFormats
```

**但富士实际全部用 uint16 元素。** 最初按规范写成 uint32 元素，解析越界失败：

```
PTP 错误[-]: DeviceInfo 解析失败：FormatException: 数组长度异常：3493974066
```

FilmKit 对全部五个数组统一用 `u16array()`（count=u32 + N×u16），本实现照此修正后通过。

**原始字节直接证实**（`GetDeviceInfo` 返回 377 字节的开头）：

```
64 00            标准版本 = 100
06 00 00 00      厂商扩展 ID = 6（富士）
64 00            扩展版本
16               PTP 字符串长度 22
66 00 75 00 6a 00 69 ...   "fujifilm.co.jp: 1.0; "
00 00            FunctionalMode
14 00 00 00      count = 20                        ← 计数是 uint32
01 10 02 10 03 10 04 10 ...                        ← 元素是 uint16！
```

`01 10 02 10` 按 uint16 读 = `0x1001, 0x1002`（GetDeviceInfo / OpenSession），
按 uint32 读 = `0x10021001`（无意义）。

> 📌 **不要"顺手改回规范"** —— 已在代码注释中标注。

---

## 5. 真机事实

| 项 | 值 |
|---|---|
| 手机 | OPPO Find X8（PKB110），Android 16 / API 36 |
| 相机 | **FUJIFILM X-T30 III**（不是交接文档写的 GFX100RF） |
| USB | vid=0x04CB(1227) / pid=0x0317(791)，固件 1.10 |
| 序列号 | `593538313031260619454A1012E794` |
| 接口 | 1 个：class=6 / subclass=1 / protocol=1（标准 PTP） |
| 端点 | `0x01` Bulk OUT 512B · `0x81` Bulk IN 512B · `0x82` Interrupt IN 24B |
| 连接方式 | 无线 adb（手机 USB 口被相机占用，不能同时连 Mac） |

> ⚠️ **两个端点号的 `endpointNumber` 都是 1**（地址 0x01 与 0x81），
> 只能靠**方向**区分。原生层 `epOf(deviceId, epNum, direction)` 正是按方向消歧。

### 机型风险提示

`FilmKit-PTP-移植拆解.md` 的寄存器表是在 **X100VI** 上验证的，本机是 **X-T30 III**。
两者同属较新世代，但**寄存器行为与胶片模拟支持集可能有差异**，
写入前必须先做**只读回读比对**（见下方验证清单）。

---

## 6. 验证方法（可复现）

```bash
source dev-env.sh
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk

# App 内：配方库页 → 顶栏 USB 图标 → 扫描设备 → 连接并握手
# 或命令行驱动：
adb shell input tap 894 238   # USB 图标
adb shell input tap 928 462   # 连接并握手
adb logcat -d | grep -E "FujiUsb|USB-PROBE"
```

诊断页 `lib/ui/typec/usb_probe_page.dart` 会把每一步（含 PTP 事务收发）实时写进
logcat 与界面，便于取证。

---

## 7. 下一步

- [ ] **只读回读比对**：读取相机现有预设槽，逐字节核对寄存器表在 X-T30 III 上是否成立
- [ ] 槽位扫描 / 预设读取（`0xD18C` 选槽 + 读 `0xD18E`–`0xD1A5`）
- [ ] 写入预设（**必须先备份原槽**，写入失败要能回滚）
- [ ] 保修风险确认弹窗（第三方接入的合规披露）
- [ ] iOS 侧（ImageCaptureCore）—— 可行性风险高于 Android

## 8. 许可与合规

PTP 协议层移植自 [FilmKit](https://github.com/emilva/filmkit)（**MIT**,
Copyright (c) 2026 eggricesoy），需在 App 的「开源致谢」页保留版权与许可声明。
另：FilmCase 为 GPL-3.0，**代码一行都不能抄**，只能参考其公开的寄存器分析结论。
