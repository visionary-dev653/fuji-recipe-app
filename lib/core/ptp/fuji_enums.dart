/// 富士相机参数枚举表。
///
/// 移植自 FilmKit（MIT, Copyright (c) 2026 eggricesoy）`src/profile/enums.ts`。
/// 这些是**协议层常量**，数值不可臆改 —— 改了就会写坏相机参数。
library;

/// 胶片模拟枚举值。
abstract final class FilmSim {
  static const int provia = 0x01;
  static const int velvia = 0x02;
  static const int astia = 0x03;
  static const int proNegHi = 0x04;
  static const int proNegStd = 0x05;
  static const int monochrome = 0x06;
  static const int monochromeYe = 0x07;
  static const int monochromeR = 0x08;
  static const int monochromeG = 0x09;
  static const int sepia = 0x0A;
  static const int classicChrome = 0x0B;
  static const int acros = 0x0C;
  static const int acrosYe = 0x0D;
  static const int acrosR = 0x0E;
  static const int acrosG = 0x0F;
  static const int eterna = 0x10;
  static const int eternaBleach = 0x11;
  static const int nostalgicNeg = 0x12;
  static const int realaAce = 0x13;
  static const int classicNeg = 0x14;
}

/// 单色（黑白）系胶片模拟 —— 这些模拟下「色彩」参数不适用。
///
/// 用途：① 写预设时跳过 `0xD19F`（色彩）；② 只有这些模拟才读写 `0xD193/0xD194` 单色微调。
const Set<int> monochromeSims = {
  FilmSim.monochrome,
  FilmSim.monochromeYe,
  FilmSim.monochromeR,
  FilmSim.monochromeG,
  FilmSim.sepia,
  FilmSim.acros,
  FilmSim.acrosYe,
  FilmSim.acrosR,
  FilmSim.acrosG,
};

/// 胶片模拟显示名。
const Map<int, String> filmSimLabels = {
  FilmSim.provia: 'Provia (Standard)',
  FilmSim.velvia: 'Velvia (Vivid)',
  FilmSim.astia: 'Astia (Soft)',
  FilmSim.proNegHi: 'PRO Neg. Hi',
  FilmSim.proNegStd: 'PRO Neg. Std',
  FilmSim.monochrome: 'Monochrome',
  FilmSim.monochromeYe: 'Monochrome + Yellow',
  FilmSim.monochromeR: 'Monochrome + Red',
  FilmSim.monochromeG: 'Monochrome + Green',
  FilmSim.sepia: 'Sepia',
  FilmSim.classicChrome: 'Classic Chrome',
  FilmSim.acros: 'Acros',
  FilmSim.acrosYe: 'Acros + Yellow',
  FilmSim.acrosR: 'Acros + Red',
  FilmSim.acrosG: 'Acros + Green',
  FilmSim.eterna: 'Eterna (Cinema)',
  FilmSim.eternaBleach: 'Eterna Bleach Bypass',
  FilmSim.nostalgicNeg: 'Nostalgic Neg.',
  FilmSim.realaAce: 'Reala Ace',
  FilmSim.classicNeg: 'Classic Neg.',
};

/// 白平衡模式（写入 `0xD199` 的 uint16；读回时按 int16，需 `& 0xFFFF`）。
abstract final class WbMode {
  static const int asShot = 0x0000;
  static const int auto = 0x0002;
  static const int daylight = 0x0004;
  static const int incandescent = 0x0006;
  static const int underwater = 0x0008;
  static const int fluorescent1 = 0x8001;
  static const int fluorescent2 = 0x8002;
  static const int fluorescent3 = 0x8003;
  static const int shade = 0x8006;
  static const int colorTemp = 0x8007;
  // 独立的自动白平衡子模式，不等同于普通 Auto。
  // 来源：fujifilm-ptp-recipes/docs/exif-makernote.md 的 X-H2 隔离实验，
  // 与 Filmcase/docs/ptp_encodings.md 的 XSDK_WB 编码相符。
  // 是否适用于当前机身仍由属性能力及实际写入读回确认。
  static const int whitePriority = 0x8020;
  static const int ambiencePriority = 0x8021;
}

/// 白平衡显示名。
const Map<int, String> wbModeLabels = {
  WbMode.asShot: 'As Shot',
  WbMode.auto: 'Auto',
  WbMode.daylight: 'Daylight',
  WbMode.shade: 'Shade',
  WbMode.fluorescent1: 'Fluorescent 1',
  WbMode.fluorescent2: 'Fluorescent 2',
  WbMode.fluorescent3: 'Fluorescent 3',
  WbMode.incandescent: 'Incandescent',
  WbMode.underwater: 'Underwater',
  WbMode.colorTemp: 'Color Temperature',
  WbMode.whitePriority: 'White Priority',
  WbMode.ambiencePriority: 'Ambience Priority',
};

/// 动态范围（UI 枚举口径）。
abstract final class DynRange {
  static const int dr100 = 0x1;
  static const int dr200 = 0x2;
  static const int dr400 = 0x3;
}

/// 颗粒效果 —— 「强度 + 大小」组合编码。
///
/// 低字节 = 强度（0 关 / 2 弱 / 3 强），高字节 = 大小（0 小 / 1 大）。
abstract final class GrainEffect {
  static const int off = 0x0000;
  static const int weakSmall = 0x0002;
  static const int strongSmall = 0x0003;
  static const int weakLarge = 0x0102;
  static const int strongLarge = 0x0103;
}

/// 磨皮（Smooth Skin）。
abstract final class SmoothSkin {
  static const int off = 0;
  static const int weak = 1;
  static const int strong = 2;
}

/// 彩色效果（Color Chrome Effect）。
abstract final class ColorChrome {
  static const int off = 0;
  static const int weak = 1;
  static const int strong = 2;
}

/// 彩色 FX 蓝色。
abstract final class ColorChromeFxBlue {
  static const int off = 0;
  static const int weak = 1;
  static const int strong = 2;
}

/// 动态范围优先（D Range Priority）。
///
/// ⚠️ FilmKit 注释明确标注这些数值是 **speculative**（未经真机确认）。
/// 真机验证前不要依赖它。
abstract final class DRangePriority {
  static const int off = 0;
  static const int auto = 1;
  static const int weak = 2;
  static const int strong = 3;
}
