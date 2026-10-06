/// 富士相机 PTP 会话：建立会话、读设备信息。
///
/// 协议行为对齐 FilmKit（MIT, Copyright (c) 2026 eggricesoy）`src/ptp/session.ts`。
library;

import 'dart:typed_data';

import 'ptp_constants.dart';
import 'ptp_transport.dart';

/// 设备信息（DeviceInfo 数据集中我们关心的字段）。
class FujiDeviceInfo {
  const FujiDeviceInfo({
    required this.manufacturer,
    required this.model,
    required this.deviceVersion,
    required this.serialNumber,
    required this.operationCount,
    required this.propertyCount,
  });

  final String manufacturer;
  final String model;
  final String deviceVersion;
  final String serialNumber;

  /// 相机支持的操作码数量（用于判断是否为 PTP 相机）。
  final int operationCount;

  /// 相机支持的设备属性数量。
  final int propertyCount;

  @override
  String toString() =>
      '$manufacturer $model (fw=$deviceVersion, sn=$serialNumber, '
      'ops=$operationCount, props=$propertyCount)';
}

/// PTP 会话。
class FujiSession {
  FujiSession(this.transport, {this.log, this.sessionId = 1});

  final PtpTransport transport;
  final void Function(String message)? log;
  final int sessionId;

  void _log(String m) => log?.call(m);

  /// 建立 PTP 会话。
  ///
  /// `0x201E SessionAlreadyOpen` 表示相机上残留着上一次未正常关闭的会话
  /// （App 异常退出、或上一次连接直接拔线都会造成）。采用**两级恢复**：
  ///
  /// - **阶段一**：CloseSession 清掉相机侧会话 + 事务号归零，**在现有 USB 连接上**重试。
  /// - **阶段二**：仅当阶段一仍失败，才做 USB 层重置（release + close + reopen + reclaim）。
  ///
  /// ⚠️ 为什么把阶段一放在前面（真机实测结论）：FilmKit 原版（WebUSB）的恢复顺序是
  /// 「CloseSession → USB reset → 重试」。但在 **Android 上 USB close/reopen 之后
  /// 相机会不再响应任何请求**（实测：写入成功、读取等满 5 秒超时）。
  /// 而 CloseSession 本身是成功的，因此优先用代价最小的方式恢复。
  Future<void> openSession({int timeoutMs = ptpDefaultTimeoutMs}) async {
    var result = await transport.sendCommand(
      PtpOp.openSession,
      [sessionId],
      timeoutMs,
    );
    _log('OpenSession → ${PtpResp.name(result.code)}');

    if (result.code == PtpResp.sessionAlreadyOpen) {
      _log('检测到残留会话（0x201E），开始恢复…');

      // ── 阶段一：同连接恢复 ──
      try {
        final closed = await transport.sendCommand(
          PtpOp.closeSession,
          const [],
          timeoutMs,
        );
        _log('CloseSession → ${PtpResp.name(closed.code)}');
      } catch (e) {
        // 尽力而为：CloseSession 失败不影响后续重试
        _log('CloseSession 失败（忽略）：$e');
      }
      transport.resetTransactionId();

      try {
        result = await transport.sendCommand(
          PtpOp.openSession,
          [sessionId],
          timeoutMs,
        );
        _log('OpenSession 重试（同连接）→ ${PtpResp.name(result.code)}');
      } catch (e) {
        _log('同连接重试失败：$e');
        result = PtpResult(code: 0, params: const [], data: Uint8List(0));
      }

      // ── 阶段二：USB 层重置（最后手段）──
      if (result.code != PtpResp.ok) {
        _log('同连接重试未成功，执行 USB 层重置（close + reopen）…');
        await transport.resetConnection();
        result = await transport.sendCommand(
          PtpOp.openSession,
          [sessionId],
          timeoutMs,
        );
        _log('OpenSession 重试（USB 重置后）→ ${PtpResp.name(result.code)}');
      }
    }

    if (result.code != PtpResp.ok) {
      throw PtpException(
        '建立 PTP 会话失败：${PtpResp.name(result.code)}',
        responseCode: result.code,
      );
    }
  }

  /// 读取设备信息（机型、固件、序列号）。
  Future<FujiDeviceInfo> getDeviceInfo({int timeoutMs = ptpDefaultTimeoutMs}) async {
    final result = await transport.sendCommand(
      PtpOp.getDeviceInfo,
      const [],
      timeoutMs,
    );
    if (result.code != PtpResp.ok) {
      throw PtpException(
        'GetDeviceInfo 失败：${PtpResp.name(result.code)}',
        responseCode: result.code,
      );
    }
    // 记录原始字节：解析失败时靠它人工核对布局，不必再跑一趟真机
    _log('DeviceInfo 原始字节（${result.data.length}B）:\n  '
        '${DeviceInfoParser.hexDump(result.data)}');
    return DeviceInfoParser.parse(result.data);
  }

  /// 关闭会话（忽略失败 —— 设备可能已物理拔出）。
  Future<void> closeSession({int timeoutMs = ptpDefaultTimeoutMs}) async {
    try {
      await transport.sendCommand(PtpOp.closeSession, const [], timeoutMs);
    } catch (e) {
      _log('CloseSession 失败（忽略）：$e');
    }
  }

  /// 一步到位：建会话 → 读设备信息 → 关会话。返回设备信息便于核对机型。
  Future<FujiDeviceInfo> probe({int timeoutMs = ptpDefaultTimeoutMs}) async {
    await openSession(timeoutMs: timeoutMs);
    final info = await getDeviceInfo(timeoutMs: timeoutMs);
    await closeSession(timeoutMs: timeoutMs);
    return info;
  }
}

/// DeviceInfo 数据集解析器。
///
/// 布局（PTP / ISO 15740）：
/// ```
/// UINT16  StandardVersion
/// UINT32  VendorExtensionID
/// UINT16  VendorExtensionVersion
/// STRING  VendorExtensionDesc
/// UINT16  FunctionalMode
/// AUINT32 OperationsSupported
/// AUINT32 EventsSupported
/// AUINT32 DevicePropertiesSupported
/// AUINT16 CaptureFormats
/// AUINT16 ImageFormats
/// STRING  Manufacturer
/// STRING  Model
/// STRING  DeviceVersion
/// STRING  SerialNumber
/// ```
/// 其中 `STRING` 为 PTP 字符串：1 字节长度 + 该数量的 UTF-16LE 码元，末位是 0x0000。
///
/// ⚠️ **刻意偏离规范的一处**：按 PTP 规范，前三个数组是 `AUINT32`（元素 4 字节），
/// 但**富士相机的 DeviceInfo 实际按 uint16 元素排布**。FilmKit 对全部五个数组
/// 统一用 `u16array()`（count=u32 + N×u16）—— 这是它在真机上验证通过的做法。
/// 本实现起初按规范写成 u32 元素，实测解析越界失败（读出的 count 是垃圾值），
/// 改为与 FilmKit 一致后通过。**不要"顺手改回规范"。**
abstract final class DeviceInfoParser {
  /// 解析设备信息。[raw] 至少要包含到 SerialNumber。
  static FujiDeviceInfo parse(Uint8List raw) {
    final c = _Cursor(raw);
    try {
      c.u16(); // StandardVersion
      c.u32(); // VendorExtensionID
      c.u16(); // VendorExtensionVersion
      c.ptpString(); // VendorExtensionDesc
      c.u16(); // FunctionalMode

      final operations = c.u16Array();
      c.u16Array(); // EventsSupported
      final properties = c.u16Array();
      c.u16Array(); // CaptureFormats
      c.u16Array(); // ImageFormats

      final manufacturer = c.ptpString();
      final model = c.ptpString();
      final deviceVersion = c.ptpString();
      final serial = c.ptpString();

      return FujiDeviceInfo(
        manufacturer: manufacturer,
        model: model,
        deviceVersion: deviceVersion,
        serialNumber: serial,
        operationCount: operations.length,
        propertyCount: properties.length,
      );
    } catch (e) {
      throw PtpException('DeviceInfo 解析失败：$e');
    }
  }

  /// 前 [maxBytes] 字节的十六进制转储，用于人工核对布局。
  static String hexDump(Uint8List raw, {int maxBytes = 96}) {
    final n = raw.length < maxBytes ? raw.length : maxBytes;
    final b = StringBuffer();
    for (var i = 0; i < n; i++) {
      if (i > 0 && i % 16 == 0) b.write('\n  ');
      b.write(raw[i].toRadixString(16).padLeft(2, '0'));
      b.write(' ');
    }
    if (raw.length > n) b.write('… (+${raw.length - n}B)');
    return b.toString();
  }
}

class _Cursor {
  _Cursor(this.b);

  final Uint8List b;
  int off = 0;

  void _need(int n) {
    if (off + n > b.length) {
      throw FormatException('DeviceInfo 越界：需要 $n 字节，剩余 ${b.length - off}');
    }
  }

  int u8() {
    _need(1);
    return b[off++];
  }

  int u16() {
    _need(2);
    final v = b[off] | (b[off + 1] << 8);
    off += 2;
    return v;
  }

  int u32() {
    _need(4);
    final v = b[off] | (b[off + 1] << 8) | (b[off + 2] << 16) | (b[off + 3] << 24);
    off += 4;
    return v;
  }

  /// PTP 字符串：长度字节 + 若干 UTF-16LE 码元（末位为 0）。
  String ptpString() {
    final len = u8();
    if (len == 0) return '';
    final units = <int>[];
    for (var i = 0; i < len; i++) {
      final u = u16();
      if (i < len - 1) units.add(u); // 最后一个是 null 终止符
    }
    return String.fromCharCodes(units);
  }

  /// 数组前缀是 uint32 元素个数。
  List<int> u32Array() {
    final n = u32();
    // 防御：畸形长度不应导致巨量分配
    if (n > 4096) throw FormatException('数组长度异常：$n');
    return List<int>.generate(n, (_) => u32(), growable: false);
  }

  List<int> u16Array() {
    final n = u32();
    if (n > 4096) throw FormatException('数组长度异常：$n');
    return List<int>.generate(n, (_) => u16(), growable: false);
  }
}
