/// PTP 设备属性值的编码 / 解码。
///
/// 移植自 FilmKit（MIT, Copyright (c) 2026 eggricesoy）
/// `src/ptp/session.ts` 的 `decodePropValue` 与 `src/util/binary.ts` 的 `packPTPString`。
library;

import 'dart:typed_data';

import 'preset_translate.dart' show packU16;

/// 智能解码设备属性的原始字节。
///
/// 返回值可能是 [int]（数值）或 [String]（PTP 字符串 / 十六进制兜底）。
///
/// 判定顺序（与源实现一致）：
/// 1. **先猜 PTP 字符串**：首字节是字符数 n，若 `1 + 2n` 恰好等于数据长度
///    （或差 1，容忍个别固件多/少一个终止符），就按字符串解析。
/// 2. 2 字节 → int16 LE（富士属性最常见的形态）
/// 3. 4 字节 → int32 LE
/// 4. 1 字节 → uint8
/// 5. 兜底 → 前 16 字节的十六进制串
Object decodePropValue(Uint8List data) {
  if (data.length >= 3) {
    final numChars = data[0];
    final expectedLen = 1 + numChars * 2;
    if (numChars >= 2 &&
        (expectedLen == data.length || expectedLen == data.length + 1)) {
      return parsePTPStringRaw(data);
    }
  }

  if (data.length == 2) {
    return ByteData.sublistView(data).getInt16(0, Endian.little);
  }
  if (data.length == 4) {
    return ByteData.sublistView(data).getInt32(0, Endian.little);
  }
  if (data.length == 1) {
    return data[0];
  }

  final n = data.length < 16 ? data.length : 16;
  final hex = data
      .sublist(0, n)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  return '0x$hex';
}

/// 解析 PTP 字符串（首字节长度 + UTF-16LE 码元）。
String parsePTPStringRaw(Uint8List data) {
  if (data.isEmpty) return '';
  final numChars = data[0];
  if (numChars == 0) return '';

  final units = <int>[];
  var offset = 1;
  for (var i = 0; i < numChars; i++) {
    if (offset + 1 >= data.length + 1) break;
    if (offset + 2 > data.length) break;
    final ch = data[offset] | (data[offset + 1] << 8);
    offset += 2;
    // 源实现跳过 null 字符而不是在其中截断
    if (ch != 0) units.add(ch);
  }
  return String.fromCharCodes(units);
}

/// 打包 PTP 字符串：长度字节（含终止符）+ UTF-16LE 字符 + null 终止符。
Uint8List packPTPString(String str) {
  if (str.isEmpty) return Uint8List.fromList([0]);

  final out = <int>[];
  final runes = str.runes.toList();
  out.add(runes.length + 1); // 长度含终止符
  for (final r in runes) {
    // 源实现按 UTF-16 码元写；BMP 之外的字符会写成代理对的两个码元
    if (r > 0xFFFF) {
      final v = r - 0x10000;
      final hi = 0xD800 + (v >> 10);
      final lo = 0xDC00 + (v & 0x3FF);
      out.addAll(packU16(hi));
      out.addAll(packU16(lo));
    } else {
      out.addAll(packU16(r));
    }
  }
  out.addAll(packU16(0)); // null 终止符
  return Uint8List.fromList(out);
}
