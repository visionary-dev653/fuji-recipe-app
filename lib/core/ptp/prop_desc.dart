/// PTP 设备属性描述符（DevicePropDesc）解析。
///
/// `GetDevicePropDesc`（0x1014）返回某个属性的**元数据**：数据类型、是否可写、
/// 出厂默认值、当前值、以及**取值形式**（范围或枚举）。
///
/// 为什么它对本项目很关键：它给出的是**相机自己声明的取值范围**，是验证
/// 寄存器表（在 X100VI 上逆向得出）是否适用于其它机型的**独立权威依据**。
/// 例如 `0xD192`（胶片模拟）的枚举列表就是这台相机实际支持的胶片模拟集合。
///
/// 数据集布局（PTP / ISO 15740）：
/// ```
/// UINT16      DevicePropertyCode
/// UINT16      DataType
/// UINT8       GetSet              (0x00 只读 / 0x01 可读可写)
/// <DataType>  FactoryDefaultValue
/// <DataType>  CurrentValue
/// UINT8       FormFlag            (0x00 无 / 0x01 范围 / 0x02 枚举)
/// -- FormFlag == 0x01:
/// <DataType>  MinimumValue
/// <DataType>  MaximumValue
/// <DataType>  StepSize
/// -- FormFlag == 0x02:
/// UINT16      NumberOfValues
/// <DataType>  SupportedValue[NumberOfValues]
/// ```
library;

import 'dart:typed_data';

import 'ptp_transport.dart';

/// PTP 数据类型码。
abstract final class PtpDataType {
  static const int int8 = 0x0001;
  static const int uint8 = 0x0002;
  static const int int16 = 0x0003;
  static const int uint16 = 0x0004;
  static const int int32 = 0x0005;
  static const int uint32 = 0x0006;
  static const int string = 0xFFFF;

  static String name(int t) {
    switch (t) {
      case int8:
        return 'INT8';
      case uint8:
        return 'UINT8';
      case int16:
        return 'INT16';
      case uint16:
        return 'UINT16';
      case int32:
        return 'INT32';
      case uint32:
        return 'UINT32';
      case string:
        return 'STRING';
      default:
        return '0x${t.toRadixString(16)}';
    }
  }
}

/// 取值形式。
abstract final class PropFormFlag {
  static const int none = 0x00;
  static const int range = 0x01;
  static const int enumeration = 0x02;

  static String name(int f) {
    switch (f) {
      case none:
        return '无';
      case range:
        return '范围';
      case enumeration:
        return '枚举';
      default:
        return '0x${f.toRadixString(16)}';
    }
  }
}

/// 范围形式：最小 / 最大 / 步长。
class PropRange {
  const PropRange({required this.min, required this.max, required this.step});

  final Object min;
  final Object max;
  final Object step;

  @override
  String toString() => '$min … $max（步长 $step）';
}

/// 属性描述符。
class PropDesc {
  const PropDesc({
    required this.code,
    required this.dataType,
    required this.writable,
    required this.factoryDefault,
    required this.current,
    required this.formFlag,
    this.range,
    this.enumValues,
  });

  /// 属性号，例如 0xD192。
  final int code;

  /// 数据类型码，见 [PtpDataType]。
  final int dataType;

  /// 是否可写（GetSet == 0x01）。
  final bool writable;

  final Object? factoryDefault;
  final Object? current;

  /// 取值形式，见 [PropFormFlag]。
  final int formFlag;

  /// 范围形式时的取值区间。
  final PropRange? range;

  /// 枚举形式时的可选值列表。
  final List<Object>? enumValues;

  bool get isEnumeration => formFlag == PropFormFlag.enumeration && enumValues != null;

  @override
  String toString() {
    final form = isEnumeration
        ? '枚举(${enumValues!.length}): ${enumValues!.join(', ')}'
        : (range != null ? '范围: $range' : '形式=${PropFormFlag.name(formFlag)}');
    return '0x${code.toRadixString(16).toUpperCase()} '
        '${PtpDataType.name(dataType)} '
        '${writable ? '可读写' : '只读'} '
        '默认=$factoryDefault 当前=$current | $form';
  }
}

/// DevicePropDesc 解析器。
abstract final class PropDescParser {
  static PropDesc parse(Uint8List raw) {
    final c = _Cursor(raw);
    try {
      final code = c.u16();
      final dataType = c.u16();
      final getSet = c.u8();
      final factoryDefault = c.byType(dataType);
      final current = c.byType(dataType);
      final formFlag = c.u8();

      PropRange? range;
      List<Object>? enumValues;

      if (formFlag == PropFormFlag.range) {
        range = PropRange(
          min: c.byType(dataType),
          max: c.byType(dataType),
          step: c.byType(dataType),
        );
      } else if (formFlag == PropFormFlag.enumeration) {
        final count = c.u16();
        if (count > 4096) {
          throw FormatException('枚举项数异常：$count');
        }
        enumValues = List<Object>.generate(count, (_) => c.byType(dataType));
      }

      return PropDesc(
        code: code,
        dataType: dataType,
        writable: getSet == 0x01,
        factoryDefault: factoryDefault,
        current: current,
        formFlag: formFlag,
        range: range,
        enumValues: enumValues,
      );
    } on PtpException {
      rethrow;
    } catch (e) {
      throw PtpException('DevicePropDesc 解析失败：$e');
    }
  }
}

class _Cursor {
  _Cursor(this.b);

  final Uint8List b;
  int off = 0;

  void _need(int n) {
    if (off + n > b.length) {
      throw FormatException('DevicePropDesc 越界：需要 $n 字节，剩余 ${b.length - off}');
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

  int i16() {
    _need(2);
    final v = b[off] | (b[off + 1] << 8);
    off += 2;
    return v >= 0x8000 ? v - 0x10000 : v;
  }

  int u32() {
    _need(4);
    final v = b[off] | (b[off + 1] << 8) | (b[off + 2] << 16) | (b[off + 3] << 24);
    off += 4;
    return v;
  }

  int i32() {
    final v = u32();
    return v >= 0x80000000 ? v - 0x100000000 : v;
  }

  /// PTP 字符串：长度字节（含终止符）+ UTF-16LE 码元。
  String ptpString() {
    final len = u8();
    if (len == 0) return '';
    final units = <int>[];
    for (var i = 0; i < len; i++) {
      final u = u16();
      if (i < len - 1) units.add(u);
    }
    return String.fromCharCodes(units);
  }

  /// 按数据类型读取一个值。
  Object byType(int dataType) {
    switch (dataType) {
      case PtpDataType.int8:
        final v = u8();
        return v >= 0x80 ? v - 0x100 : v;
      case PtpDataType.uint8:
        return u8();
      case PtpDataType.int16:
        return i16();
      case PtpDataType.uint16:
        return u16();
      case PtpDataType.int32:
        return i32();
      case PtpDataType.uint32:
        return u32();
      case PtpDataType.string:
        return ptpString();
      default:
        // 与 FilmKit 一致：未知类型按 uint32 猜测
        return u32();
    }
  }
}
