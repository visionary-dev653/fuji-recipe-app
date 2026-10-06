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

## 7. 预设槽机制：已验证成立（2026-10-06 补）

### 7.1 决定性实验

第一次扫描时 7 个槽读到的名称与 24 项参数**完全相同**，存在两种解释：
① 槽位切换没生效；② 相机本来就没有保存任何自定义预设。

判别方法：请用户在机身 C1 存一个特征明显的自定义预设后重扫。

**结果：C1 变了，其它槽不变。**

```
C1: c899e976…   ← 与其它槽不同
C2: 8fa8064a…
C3-C7: 8fa8064a…   ← 全部相同（空槽）
```

C1 的原始字节与用户所设参数**逐项吻合**：

| 寄存器 | 读回 | 解码 | 表预期 |
|---|---|---|---|
| `D190` | `c800` = 200 | DR200 | 原始百分比 ✅ |
| `D192` | `1300` = 0x13 | Reala Ace | RealaAce=0x13 ✅ |
| `D196`/`D197` | `0300` = 3 → UI 2 | 彩色效果·强 / FX蓝·强 | 1-indexed ✅ |
| `D19D` | `f6ff` = −10 | 高光 −1.0 | ×10 ✅ |
| `D19E` | `0a00` = +10 | 阴影 +1.0 | ×10 ✅ |
| `D19F` | `d8ff` = −40 | 色彩 −4.0 | ×10 ✅ |
| `D1A0` | `f6ff` = −10 | 锐度 −1.0 | ×10 ✅ |

**结论**：
- ✅ `0xD18C` 确实是槽位选择器（写 N 后立即回读得到 N）
- ✅ `0xD18E`–`0xD1A5` 确实返回**所选槽的存储值**
- ✅ 寄存器表的编码口径（DR 百分比 / 效果 1-indexed / 影调 ×10 / 常量寄存器）在 X-T30 III 上**成立**

### 7.2 遗留：名称寄存器 `0xD18D` 读回为空

即使 C1 已存预设，`0xD18D` 仍返回 `010000`（长度 1 的 PTP 字符串 = 空名）。
待确认：用户保存时是否设置了自定义名称；以及该寄存器在本机型上是否可写。

### 7.3 `GetDevicePropDesc` 对厂商属性不可用

相机在 DeviceInfo 里声明支持 `0x1014`，但对 `0xD18C/0xD18D/0xD192/0xD199/0xD195/0xD1A1`
一律返回 `GeneralError (0x2002)` —— 即该操作只对**标准属性**有效。

影响：无法用描述符里的枚举列表独立验证胶片模拟/白平衡/降噪编码表。
**替代证据**：C1 实机数据与表逐项吻合（§7.1），强度不低于描述符。

---

## 8. 下一步

- [ ] 确认 `0xD18D` 名称寄存器是否可写（**首次写入测试，选用空槽 C7**）
- [ ] 写入完整预设（必须先备份原槽，写入要能回滚）
- [ ] 保修风险确认弹窗（第三方接入的合规披露）
- [ ] iOS 侧（ImageCaptureCore）—— 可行性风险高于 Android

## 9. 许可与合规

PTP 协议层移植自 [FilmKit](https://github.com/emilva/filmkit)（**MIT**,
Copyright (c) 2026 eggricesoy），需在 App 的「开源致谢」页保留版权与许可声明。
另：FilmCase 为 GPL-3.0，**代码一行都不能抄**，只能参考其公开的寄存器分析结论。
