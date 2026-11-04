/// 仅依据相机明确返回的元数据检查拟修改字段，缺描述符时交给实际写入及回读。
library;

import 'dart:typed_data';

import '../ptp/prop_desc.dart';
import '../ptp/preset_value_codec.dart';
import 'preset_preview.dart';
import 'preset_writer.dart';

String? presetCapabilityIssue(
  PresetWritePlan plan,
  Set<int> supported,
  Map<int, PropDesc?> descriptors,
) {
  final changing = plan.changes.map((change) => change.propId).toSet();
  for (final change in plan.changes) {
    final id = change.propId;
    if (!supported.contains(id)) return '${change.label}：相机未开放此参数';
    final descriptor = descriptors[id];
    // 模式切换前的条件描述符不代表切换后的可写性或范围。
    // 这些字段仍必须被设备公布，随后按依赖顺序写入并逐项回读。
    final modeWillChange =
        (const {0xD19A, 0xD19B, 0xD19C}.contains(id) &&
            changing.contains(0xD199)) ||
        (const {0xD193, 0xD194, 0xD19F}.contains(id) &&
            changing.contains(0xD192));
    if (descriptor == null || modeWillChange) continue;
    if (!descriptor.writable) return '${change.label}：相机声明此参数为只读';
    if (change.after.length != 2) continue;
    final bytes = ByteData.sublistView(change.after);
    final int value;
    switch (descriptor.dataType) {
      case PtpDataType.int16:
        value = bytes.getInt16(0, Endian.little);
      case PtpDataType.uint16:
        value = bytes.getUint16(0, Endian.little);
      default:
        continue;
    }
    final label = presetValueLabel(id, change.after);
    // 描述符可能列出关闭的回读表示6/7，而关闭的实际写入码仍是1。
    final candidates = <num>[
      value,
      if (id == 0xD195 && presetU16(change.after) == 1) ...[6, 7],
    ];
    if (descriptor.isEnumeration &&
        !candidates.any(descriptor.enumValues!.whereType<num>().contains)) {
      return '${change.label}：相机当前不支持目标值 $label';
    }
    final range = descriptor.range;
    if (range != null &&
        range.min is num &&
        range.max is num &&
        range.step is num) {
      final minimum = range.min as num;
      final maximum = range.max as num;
      final step = range.step as num;
      if (!candidates.any(
        (candidate) =>
            candidate >= minimum &&
            candidate <= maximum &&
            (step <= 0 || (candidate - minimum) % step == 0),
      )) {
        return '${change.label}：目标值 $label 不符合相机当前范围或步长';
      }
    }
  }
  return null;
}
