/// 原始属性转成用户可核对的菜单值；未知编码保留原值，避免显示默认值。
library;

import 'dart:typed_data';

import '../ptp/fuji_enums.dart';
import '../ptp/preset_translate.dart' show nrDecode;
import '../ptp/preset_value_codec.dart';
import '../ptp/prop_codec.dart' show parsePTPStringRaw;

String presetValueLabel(int propId, Uint8List bytes) {
  if (propId == 0xD18D) {
    if (bytes.isEmpty || bytes.length < 1 + bytes.first * 2) {
      return '名称数据不完整';
    }
    final name = parsePTPStringRaw(bytes);
    return name.isEmpty ? '（无名称）' : name;
  }
  if (bytes.length != 2) return '未知编码（${presetBytesLabel(bytes)}）';
  final data = ByteData.sublistView(bytes);
  final unsigned = data.getUint16(0, Endian.little);
  final signed = data.getInt16(0, Endian.little);
  String unknown() => '未知值（0x${unsigned.toRadixString(16).padLeft(4, '0')}）';
  switch (propId) {
    case 0xD190:
      return const {100, 200, 400}.contains(unsigned)
          ? 'DR$unsigned'
          : unknown();
    case 0xD192:
      return filmSimLabels[unsigned] ?? unknown();
    case 0xD195:
      return presetGrainLabels[unsigned] ?? unknown();
    case 0xD196:
    case 0xD197:
    case 0xD198:
      return const {1: '关', 2: '弱', 3: '强'}[unsigned] ?? unknown();
    case 0xD199:
      return const {
            WbMode.asShot: '拍摄时设置',
            WbMode.auto: '自动',
            WbMode.daylight: '日光',
            WbMode.shade: '阴影',
            WbMode.incandescent: '白炽灯',
            WbMode.underwater: '水下',
            WbMode.fluorescent1: '荧光灯1',
            WbMode.fluorescent2: '荧光灯2',
            WbMode.fluorescent3: '荧光灯3',
            WbMode.colorTemp: '色温',
            WbMode.whitePriority: '白色优先',
            WbMode.ambiencePriority: '氛围优先',
          }[unsigned] ??
          unknown();
    case 0xD19A:
    case 0xD19B:
      return _signed(signed);
    case 0xD19C:
      return '${unsigned}K';
    case 0xD1A1:
      final value = nrDecode[unsigned];
      return value == null ? unknown() : _signed(value);
    case 0xD193:
    case 0xD194:
    case 0xD19D:
    case 0xD19E:
    case 0xD19F:
    case 0xD1A0:
    case 0xD1A2:
      return unsigned == 0x8000 ? '未指定' : _signed(signed / 10);
    default:
      return unknown();
  }
}

String _signed(num value) {
  final text = value == value.toInt()
      ? value.toInt().toString()
      : value.toString();
  return value > 0 ? '+$text' : text;
}

String presetBytesLabel(Uint8List bytes) =>
    bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join(' ');
