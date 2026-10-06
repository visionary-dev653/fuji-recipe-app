/// PTP 容器封包 / 解包 —— PTP/USB 通信的基本单元。
///
/// 逐行移植自 FilmKit（MIT, Copyright (c) 2026 eggricesoy）`src/ptp/container.ts`。
/// 每个 PTP 消息（命令 / 数据 / 响应）都是 12 字节头 + 载荷：
///
/// ```
/// [0-3]  uint32 LE  总长度（含头）
/// [4-5]  uint16 LE  容器类型
/// [6-7]  uint16 LE  操作码 / 响应码
/// [8-11] uint32 LE  事务 ID
/// [12+]  最多 5 个 uint32 参数，或原始数据载荷
/// ```
library;

import 'dart:typed_data';

import 'ptp_constants.dart';

/// 容器头长度。
const int ptpHeaderSize = 12;

/// 单个命令最多携带的参数个数（PTP 规范限定 5 个）。
const int ptpMaxParams = 5;

/// 一个 PTP 容器。
class PtpContainer {
  const PtpContainer({
    required this.type,
    required this.code,
    required this.transactionId,
    this.params = const <int>[],
    this.data = const <int>[],
  });

  /// 容器类型，见 [ContainerType]。
  final int type;

  /// 操作码（COMMAND）或响应码（RESPONSE）。
  final int code;

  final int transactionId;

  /// 参数列表。封包时只取前 [ptpMaxParams] 个。
  final List<int> params;

  /// 数据载荷。
  final List<int> data;

  @override
  String toString() =>
      'PtpContainer(${ContainerType.name(type)}, code=${code.toRadixString(16)}, '
      'txn=$transactionId, params=$params, data=${data.length}B)';
}

Uint8List _packU16(int v) {
  final b = ByteData(2)..setUint16(0, v & 0xFFFF, Endian.little);
  return b.buffer.asUint8List();
}

Uint8List _packU32(int v) {
  final b = ByteData(4)..setUint32(0, v & 0xFFFFFFFF, Endian.little);
  return b.buffer.asUint8List();
}

int _unpackU16(Uint8List raw, int offset) =>
    ByteData.sublistView(raw).getUint16(offset, Endian.little);

int _unpackU32(Uint8List raw, int offset) =>
    ByteData.sublistView(raw).getUint32(offset, Endian.little);

/// 把 [c] 封包成可经 USB 发送的字节。
///
/// 参数按源实现只取前 5 个。
Uint8List packContainer(PtpContainer c) {
  final paramBytes = <int>[];
  for (final p in c.params.take(ptpMaxParams)) {
    paramBytes.addAll(_packU32(p));
  }
  final totalLength = ptpHeaderSize + paramBytes.length + c.data.length;

  final out = Uint8List(totalLength);
  out.setRange(0, 4, _packU32(totalLength));
  out.setRange(4, 6, _packU16(c.type));
  out.setRange(6, 8, _packU16(c.code));
  out.setRange(8, 12, _packU32(c.transactionId));
  out.setRange(ptpHeaderSize, ptpHeaderSize + paramBytes.length, paramBytes);
  out.setRange(ptpHeaderSize + paramBytes.length, totalLength, c.data);
  return out;
}

/// 解析容器；返回结构体而非仅字节，便于调用方读取。
PtpContainer parseContainer(Uint8List raw) {
  if (raw.length < ptpHeaderSize) {
    throw FormatException('容器过短：${raw.length} 字节（至少需要 $ptpHeaderSize）');
  }

  final type = _unpackU16(raw, 4);
  final code = _unpackU16(raw, 6);
  final transactionId = _unpackU32(raw, 8);

  final rest = Uint8List.sublistView(raw, ptpHeaderSize);
  final params = <int>[];
  var data = const <int>[];

  if (type == ContainerType.data) {
    data = rest;
  } else if (type == ContainerType.response) {
    var offset = 0;
    while (offset + 4 <= rest.length && params.length < ptpMaxParams) {
      params.add(_unpackU32(rest, offset));
      offset += 4;
    }
  }

  return PtpContainer(
    type: type,
    code: code,
    transactionId: transactionId,
    params: params,
    data: data,
  );
}

/// 读取原始容器前 4 字节里的总长度字段（后续字节可能还没收完）。
int containerLength(Uint8List raw) {
  if (raw.length < 4) return 0;
  return _unpackU32(raw, 0);
}
