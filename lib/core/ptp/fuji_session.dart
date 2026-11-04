/// 富士相机 PTP 会话：建立会话、读设备信息。
///
/// 协议行为对齐 FilmKit（MIT, Copyright (c) 2026 eggricesoy）`src/ptp/session.ts`。
library;

import 'dart:typed_data';

import 'preset_translate.dart' show RawProp, packU16;
import 'prop_codec.dart';
import 'prop_desc.dart';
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
    this.operations = const [],
    this.properties = const [],
  });

  final String manufacturer;
  final String model;
  final String deviceVersion;
  final String serialNumber;

  /// 相机支持的操作码数量（用于判断是否为 PTP 相机）。
  final int operationCount;

  /// 相机支持的设备属性数量。
  final int propertyCount;

  /// 相机声明支持的操作码全表。
  final List<int> operations;

  /// 相机声明支持的设备属性全表。
  ///
  /// ⚠️ **这是判断「某个寄存器在本机型/本 USB 模式下是否可用」的权威依据**：
  /// 若 `0xD18D`/`0xD18E` 不在此列表中，说明该寄存器块当前不可用，
  /// 读取得到的值就没有意义。
  final List<int> properties;

  /// 富士厂商私有属性（>= 0xD000）。
  List<int> get fujiProperties =>
      properties.where((p) => p >= 0xD000).toList(growable: false);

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

  /// 建立 PTP 会话，带**泛化恢复**。
  ///
  /// 首次 OpenSession 可能失败，实测有两类原因：
  /// - `0x201E SessionAlreadyOpen`：相机上残留着上一次未正常关闭的会话
  ///   （App 被强杀、直接拔线都会造成）
  /// - **完全无响应**（等满超时）：相机处于短暂未就绪状态，重试即可成功
  ///
  /// 两类都走同一套恢复，**优先在现有 USB 连接上重试**：
  /// 1. CloseSession（尽力而为）+ 事务号归零 → 同连接重试
  /// 2. 仅当仍失败，才做 USB 层重置（release + close + reopen + reclaim）
  ///
  /// ⚠️ 为什么把同连接重试放在前面（真机实测）：FilmKit 原版（WebUSB）的恢复顺序是
  /// 「CloseSession → USB reset → 重试」。但在 **Android 上 USB close/reopen 之后
  /// 相机会不再响应任何请求**（实测：写入成功、读取等满 5 秒超时）。
  /// 因此把代价最小、实测有效的方式放在第一级。
  Future<void> openSession({int timeoutMs = ptpDefaultTimeoutMs}) async {
    // ── 首次尝试 ──
    try {
      final r = await transport.sendCommand(PtpOp.openSession, [
        sessionId,
      ], timeoutMs);
      _log('OpenSession → ${PtpResp.name(r.code)}');
      if (r.code == PtpResp.ok) return;
    } catch (e) {
      _log('OpenSession 首次失败：$e');
    }

    // ── 恢复第 1 级：同连接 ──
    _log('执行恢复①：CloseSession + 事务号归零 + 同连接重试…');
    try {
      final closed = await transport.sendCommand(
        PtpOp.closeSession,
        const [],
        timeoutMs,
      );
      _log('CloseSession → ${PtpResp.name(closed.code)}');
    } catch (e) {
      // 尽力而为：相机未就绪时 CloseSession 也会超时
      _log('CloseSession 失败（忽略）：$e');
    }
    transport.resetTransactionId();

    try {
      final r = await transport.sendCommand(PtpOp.openSession, [
        sessionId,
      ], timeoutMs);
      _log('OpenSession 重试（同连接）→ ${PtpResp.name(r.code)}');
      if (r.code == PtpResp.ok) return;
    } catch (e) {
      _log('同连接重试失败：$e');
    }

    // ── 恢复第 2 级：USB 层重置（最后手段）──
    _log('执行恢复②：USB 层重置（close + reopen）后重试…');
    await transport.resetConnection();
    final r = await transport.sendCommand(PtpOp.openSession, [
      sessionId,
    ], timeoutMs);
    _log('OpenSession 重试（USB 重置后）→ ${PtpResp.name(r.code)}');
    if (r.code != PtpResp.ok) {
      throw PtpException(
        '建立 PTP 会话失败：${PtpResp.name(r.code)}',
        responseCode: r.code,
      );
    }
  }

  /// 读取设备信息（机型、固件、序列号）。
  Future<FujiDeviceInfo> getDeviceInfo({
    int timeoutMs = ptpDefaultTimeoutMs,
  }) async {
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
    _log(
      'DeviceInfo 原始字节（${result.data.length}B）:\n  '
      '${DeviceInfoParser.hexDump(result.data)}',
    );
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

  // ── 设备属性读写 ────────────────────────────────────────────────────────
  // 行为对齐 FilmKit `readProp` / `writeProp*`。

  /// 读取设备属性。仅相机明确声明不支持时返回 null；传输/会话错误向上抛出。
  Future<RawProp?> readProp(
    int propId, {
    int timeoutMs = ptpDefaultTimeoutMs,
  }) async {
    final r = await transport.sendCommand(PtpOp.getDevicePropValue, [
      propId,
    ], timeoutMs);
    if (_unsupported(r.code)) return null;
    if (r.code != PtpResp.ok || r.data.isEmpty) {
      throw PtpException(
        '读取属性 0x${propId.toRadixString(16)} 失败或返回空数据',
        responseCode: r.code,
      );
    }
    return RawProp(id: propId, bytes: r.data, value: decodePropValue(r.data));
  }

  /// 写入设备属性（原始字节）。
  Future<bool> writePropRaw(
    int propId,
    Uint8List bytes, {
    int timeoutMs = ptpDefaultTimeoutMs,
  }) async {
    final r = await transport.sendDataCommand(
      PtpOp.setDevicePropValue,
      [propId],
      bytes,
      timeoutMs: timeoutMs,
    );
    return r.code == PtpResp.ok;
  }

  /// 写入 uint16 属性。
  Future<bool> writePropU16(int propId, int value) =>
      writePropRaw(propId, packU16(value));

  /// 写入 PTP 字符串属性。
  Future<bool> writePropString(int propId, String value) =>
      writePropRaw(propId, packPTPString(value));

  /// 读取一个设备属性的**描述符**（数据类型 / 可写性 / 取值范围）。
  ///
  /// 这是相机**自己声明**的元数据，用来独立验证寄存器表：
  /// 例如 `0xD192` 的枚举列表就是这台相机实际支持的胶片模拟集合。
  /// 部分富士机型对私有属性描述返回 GeneralError，但实际值仍可读写；
  /// 此时返回 null，由调用方通过实际读值、选槽回读和写后校验确认。
  /// USB、会话和不完整传输错误仍向上抛出，不套用此兼容规则。
  Future<PropDesc?> getPropDesc(
    int propId, {
    int timeoutMs = ptpDefaultTimeoutMs,
  }) async {
    final r = await transport.sendCommand(PtpOp.getDevicePropDesc, [
      propId,
    ], timeoutMs);
    if (_unsupported(r.code)) return null;
    if ((propId >= 0xD000 && r.code == PtpResp.generalError) ||
        (r.code == PtpResp.ok && r.data.isEmpty)) {
      _log(
        '属性描述 0x${propId.toRadixString(16)} 不可用：'
        '${PtpResp.name(r.code)} (0x${r.code.toRadixString(16)})，'
        '${r.data.length}B；需通过实际属性读写和回读校验确认。',
      );
      return null;
    }
    if (r.code != PtpResp.ok || r.data.isEmpty) {
      throw PtpException(
        '读取属性描述 0x${propId.toRadixString(16)} 失败：'
        '${PtpResp.name(r.code)} (0x${r.code.toRadixString(16)})，'
        '数据 ${r.data.length}B',
        responseCode: r.code,
      );
    }
    return PropDescParser.parse(r.data);
  }

  static bool _unsupported(int code) =>
      code == PtpResp.devicePropNotSupported ||
      code == PtpResp.operationNotSupported ||
      code == PtpResp.parameterNotSupported;

  // ── 预设槽 ──────────────────────────────────────────────────────────────

  /// 扫描机身预设槽，返回每个槽的名称与参数。
  ///
  /// ⚠️ **这不是纯只读操作**：需要写 `0xD18C`（槽位选择器）来切换相机对后续属性读取
  /// 暴露哪个槽。该写入只改变"当前读取的槽"，**不修改任何槽内已保存的参数**；
  /// 且扫描结束会把原值写回。除此之外全程只读（`0xD18D` 名称 + `0xD18E`–`0xD1A5` 参数）。
  ///
  /// 读取顺序与 FilmKit `scanPresets()` 一致：选槽 → 等 100ms → 读名称 → 逐寄存器读参数。
  Future<List<PresetSlot>> scanPresets({
    int slotCount = 7,
    int timeoutMs = ptpDefaultTimeoutMs,
    Set<int>? supportedProperties,
  }) => _scanPresets(
    slotCount: slotCount,
    timeoutMs: timeoutMs,
    supportedProperties: supportedProperties,
  );

  /// 列表只读取名称、胶片模拟；完整参数在选定目标槽后重新读取并备份。
  Future<List<PresetSlot>> scanPresetSummaries({
    int slotCount = 7,
    Set<int>? supportedProperties,
    void Function(int completed, int total)? onProgress,
  }) => _scanPresets(
    slotCount: slotCount,
    supportedProperties: supportedProperties,
    summaryOnly: true,
    onProgress: onProgress,
  );

  Future<List<PresetSlot>> _scanPresets({
    required int slotCount,
    int timeoutMs = ptpDefaultTimeoutMs,
    Set<int>? supportedProperties,
    bool summaryOnly = false,
    void Function(int completed, int total)? onProgress,
  }) async {
    // 记下当前槽，结束时还原
    final orig = await readProp(0xD18C, timeoutMs: timeoutMs);
    if (orig?.value is! num) throw PtpException('无法读取当前预设槽，停止扫描');
    final origVal = (orig!.value as num).toInt();
    _log('扫描预设槽前，当前槽位 = $origVal（结束会还原）');

    final slots = <PresetSlot>[];

    onProgress?.call(0, slotCount);
    for (var slot = 1; slot <= slotCount; slot++) {
      final selected = await writePropU16(0xD18C, slot);
      if (!selected) {
        _log('C$slot：选槽写入被拒，跳过');
        slots.add(PresetSlot(slot: slot, name: '(选槽失败)', settings: const []));
        onProgress?.call(slot, slotCount);
        continue;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // ★ 回读校验：写入槽位号后立刻读回。
      //   若回读值不等于刚写入的 slot，说明相机**接受但忽略了**这次写入，
      //   后续读到的就都是同一个槽（表现为所有槽字节完全相同）。
      final readBack = await readProp(0xD18C, timeoutMs: timeoutMs);
      final readBackVal = readBack?.value;
      final effective = readBackVal == slot;
      _log(
        'C$slot：选槽回读 = $readBackVal（原始 ${_hex(readBack?.bytes)}）'
        '${effective ? " ✅ 生效" : " ⚠️ 未生效 —— 相机可能忽略了选槽写入"}',
      );

      if (!effective) {
        slots.add(PresetSlot(slot: slot, name: '(无法确认槽位)', settings: const []));
        onProgress?.call(slot, slotCount);
        continue;
      }

      final nameProp = await readProp(0xD18D, timeoutMs: timeoutMs);
      // ⚠️ 名称寄存器**必然是 PTP 字符串**，直接按字符串解析。
      //    不能走 decodePropValue 的启发式判断 —— 它要求字符数 ≥2，
      //    而「空名称」是长度 1 的合法 PTP 字符串（01 00 00），
      //    会被误判成普通字节并回落到十六进制显示（曾显示成 "0x010000"）。
      final nameBytes = nameProp?.bytes ?? Uint8List(0);
      final name = nameBytes.isEmpty ? '(空)' : parsePTPStringRaw(nameBytes);
      _log('C$slot：名称原始 ${_hex(nameProp?.bytes)} → 「$name」');

      final settings = <RawProp>[];
      for (var pid = 0xD18E; pid <= 0xD1A5; pid++) {
        if (summaryOnly && pid != 0xD192) continue;
        if (supportedProperties != null && !supportedProperties.contains(pid)) {
          continue;
        }
        final p = await readProp(pid, timeoutMs: timeoutMs);
        if (p != null) settings.add(p);
      }

      slots.add(
        PresetSlot(
          slot: slot,
          name: name,
          settings: settings,
          slotSelectEffective: effective,
          isSummary: summaryOnly,
        ),
      );
      _log('C$slot：「$name」（读到 ${settings.length} 项）');
      onProgress?.call(slot, slotCount);
    }

    final restored = await writePropU16(0xD18C, origVal);
    if (summaryOnly) {
      if (!restored ||
          (await readProp(0xD18C, timeoutMs: timeoutMs))?.value != origVal) {
        throw PtpException('槽位列表读取后未能还原原选择器，请重新连接相机');
      }
    }
    _log('已还原槽位 = $origVal');
    return slots;
  }
}

/// 一个机身预设槽的内容。
class PresetSlot {
  const PresetSlot({
    required this.slot,
    required this.name,
    required this.settings,
    this.slotSelectEffective = false,
    this.isSummary = false,
  });

  /// 槽位号（C1–C7）。
  final int slot;

  final String name;

  /// 读到的参数（`0xD18E`–`0xD1A5` 中相机实际支持的那些）。
  final List<RawProp> settings;

  /// 写入 `0xD18C` 选槽后，回读是否等于刚写入的槽号。
  ///
  /// 为 false 说明相机**接受但忽略了**选槽写入 —— 此时各槽读到的内容会完全相同，
  /// 不是"槽里真的都一样"，而是"根本没切换"。
  final bool slotSelectEffective;

  /// 仅供选择的列表摘要，不代表完整备份。
  final bool isSummary;

  /// 参数按寄存器地址索引，便于按地址取用。
  Map<int, RawProp> get byId => {for (final s in settings) s.id: s};

  @override
  String toString() => 'C$slot「$name」(${settings.length} 项)';
}

String _hex(Uint8List? b) {
  if (b == null) return '(null)';
  return b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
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
        operations: operations,
        properties: properties,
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
    final v =
        b[off] | (b[off + 1] << 8) | (b[off + 2] << 16) | (b[off + 3] << 24);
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
