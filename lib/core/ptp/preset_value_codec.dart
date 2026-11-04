/// 富士预设值的读写兼容规则。未知值保持原样，恢复最终仍逐字节校验。
library;

import 'dart:typed_data';

import 'fuji_enums.dart';

// libgphoto2 camlibs/ptp2/config.c 的 fuji_graineffect；
// X-T50 1.32 实测确认写1回读6/7，6/7本身不可写。
const presetGrainUiValues = {
  1: GrainEffect.off, // 兼容旧的关闭表示；同时也是关闭的写入码。
  2: GrainEffect.weakSmall,
  3: GrainEffect.strongSmall,
  4: GrainEffect.weakLarge,
  5: GrainEffect.strongLarge,
  6: GrainEffect.off,
  7: GrainEffect.off,
};

const presetGrainLabels = {
  1: '关',
  2: '弱／小',
  3: '强／小',
  4: '弱／大',
  5: '强／大',
  6: '关（尺寸：小）',
  7: '关（尺寸：大）',
};

int? presetU16(Uint8List bytes) => bytes.length == 2
    ? ByteData.sublistView(bytes).getUint16(0, Endian.little)
    : null;

/// 仅关闭写入目标1允许机身回读6/7；不把6、7彼此等同，也不用于恢复校验。
bool matchesPresetTarget(int id, Uint8List actual, Uint8List target) {
  if (actual.length == target.length &&
      Iterable<int>.generate(actual.length)
          .every((i) => actual[i] == target[i])) {
    return true;
  }
  return id == 0xD195 &&
      presetU16(target) == 1 &&
      const {6, 7}.contains(presetU16(actual));
}

/// 原始关闭编码不可写时，先恢复颗粒尺寸，再关闭；最终必须回读原始6/7。
List<int>? grainOffRestoreValues(Uint8List expected) =>
    switch (presetU16(expected)) {
      6 => const [2, 1],
      7 => const [4, 1],
      _ => null,
    };
