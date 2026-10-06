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
  /// （App 异常退出、或上一次连接直接拔线都会造成）。恢复流程：
  /// 尽力发一次 CloseSession → **重置 USB 连接** → 事务号归零 → 重试 OpenSession。
  ///
  /// 重置这一步是不能省的：只发 CloseSession 的话，传输层的事务号与相机的
  /// 内部状态会对不齐（FilmKit 原注释明确记录了这个现象）。
  Future<void> openSession({int timeoutMs = ptpDefaultTimeoutMs}) async {
    var result = await transport.sendCommand(
      PtpOp.openSession,
      [sessionId],
      timeoutMs,
    );
    _log('OpenSession → ${PtpResp.name(result.code)}');

    if (result.code == PtpResp.sessionAlreadyOpen) {
      _log('检测到残留会话（0x201E），执行 CloseSession + USB 重置后重试…');
      try {
        await transport.sendCommand(PtpOp.closeSession, const [], timeoutMs);
      } catch (e) {
        // 尽力而为：CloseSession 失败不影响后续重置
        _log('CloseSession 失败（忽略）：$e');
      }
      await transport.resetConnection(); // 内部已把事务号归零

      result = await transport.sendCommand(
        PtpOp.openSession,
        [sessionId],
        timeoutMs,
      );
      _log('OpenSession 重试 → ${PtpResp.name(result.code)}');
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
abstract final class DeviceInfoParser {
  static FujiDeviceInfo parse(Uint8List raw) {
    final c = _Cursor(raw);
    try {
      c.u16(); // StandardVersion
      c.u32(); // VendorExtensionID
      c.u16(); // VendorExtensionVersion
      c.ptpString(); // VendorExtensionDesc
      c.u16(); // FunctionalMode
      final ops = c.u32Array();
      c.u32Array(); // EventsSupported
      final props = c.u32Array();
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
        operationCount: ops.length,
        propertyCount: props.length,
      );
    } catch (e) {
      throw PtpException('DeviceInfo 解析失败：$e');
    }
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
