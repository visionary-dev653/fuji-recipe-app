/// 相机预设寄存器（0xD18E–0xD1A5）↔ UI 值的双向翻译。
///
/// 移植自 FilmKit（MIT, Copyright (c) 2026 eggricesoy）`src/profile/preset-translate.ts`。
///
/// 各字段的编码口径**互不相同**，这是最容易写错的地方：
/// ```
/// 效果类(CC/CCFxBlue/磨皮)  预设 1/2/3  →  UI 0/1/2
/// 颗粒                      预设扁平枚举 1–5  →  UI 组合值
/// 动态范围                  预设原始百分比 100/200/400  →  UI 枚举 1/2/3
/// 白平衡                    预设 uint16（读回是 int16）→ 需 & 0xFFFF
/// 影调/色彩/锐度/清晰度      预设 ×10  →  UI 整数（÷10）
/// 高ISO降噪                 **富士专有非线性编码，必须查表，不可推算**
/// ```
///
/// 正确性由 `test/preset_translate_golden_test.dart` 对 FilmKit 编译产物做差分比对保证。
library;

import 'dart:typed_data';

import 'fuji_enums.dart';

/// 从相机读回的原始属性：寄存器地址 + 原始字节 + 解码后的数值。
class RawProp {
  const RawProp({
    required this.id,
    required this.bytes,
    this.name = '',
    this.value,
  });

  final int id;
  final String name;
  final Uint8List bytes;

  /// 解码后的数值。
  ///
  /// 类型是 `Object?` 而非 `int`，是为了忠实对应源实现 —— 它会检查
  /// `typeof value === 'number'`，非数值（如字符串或 undefined）一律按
  /// 「无此属性」处理。收窄成 `int` 就表达不了这个区分。
  final Object? value;
}

/// 预设的 UI 值。
class PresetUIValues {
  PresetUIValues({
    this.filmSimulation = 0,
    this.dynamicRange = 0,
    this.grainEffect = 0,
    this.smoothSkin = 0,
    this.colorChrome = 0,
    this.colorChromeFxBlue = 0,
    this.whiteBalance = 0,
    this.wbShiftR = 0,
    this.wbShiftB = 0,
    this.wbColorTemp = 6500,
    this.highlightTone = 0,
    this.shadowTone = 0,
    this.color = 0,
    this.sharpness = 0,
    this.noiseReduction = 0,
    this.clarity = 0,
    this.exposure = 0,
    this.dRangePriority = 0,
    this.monoWC = 0,
    this.monoMG = 0,
  });

  /// 胶片模拟，见 [FilmSim]。
  int filmSimulation;

  /// 动态范围 UI 枚举，见 [DynRange]。
  int dynamicRange;

  /// 颗粒组合值，见 [GrainEffect]。
  int grainEffect;
  int smoothSkin;
  int colorChrome;
  int colorChromeFxBlue;

  /// 白平衡模式，见 [WbMode]。
  int whiteBalance;

  /// 白平衡漂移 R / B（-9..+9）。
  int wbShiftR;
  int wbShiftB;

  /// 色温 K（仅 [WbMode.colorTemp] 有效）。
  int wbColorTemp;

  /// 下列影调参数单位为「档」，可为半档（-2.0 表示 -2）。
  double highlightTone;
  double shadowTone;
  double color;
  double sharpness;
  double noiseReduction;
  double clarity;

  double exposure;
  int dRangePriority;

  /// 单色微调 暖冷 / 品红-绿（-9..+9），仅单色系胶片模拟有效。
  double monoWC;
  double monoMG;

  PresetUIValues clone() => PresetUIValues(
        filmSimulation: filmSimulation,
        dynamicRange: dynamicRange,
        grainEffect: grainEffect,
        smoothSkin: smoothSkin,
        colorChrome: colorChrome,
        colorChromeFxBlue: colorChromeFxBlue,
        whiteBalance: whiteBalance,
        wbShiftR: wbShiftR,
        wbShiftB: wbShiftB,
        wbColorTemp: wbColorTemp,
        highlightTone: highlightTone,
        shadowTone: shadowTone,
        color: color,
        sharpness: sharpness,
        noiseReduction: noiseReduction,
        clarity: clarity,
        exposure: exposure,
        dRangePriority: dRangePriority,
        monoWC: monoWC,
        monoMG: monoMG,
      );

  Map<String, Object> toJson() => {
        'filmSimulation': filmSimulation,
        'dynamicRange': dynamicRange,
        'grainEffect': grainEffect,
        'smoothSkin': smoothSkin,
        'colorChrome': colorChrome,
        'colorChromeFxBlue': colorChromeFxBlue,
        'whiteBalance': whiteBalance,
        'wbShiftR': wbShiftR,
        'wbShiftB': wbShiftB,
        'wbColorTemp': wbColorTemp,
        'highlightTone': highlightTone,
        'shadowTone': shadowTone,
        'color': color,
        'sharpness': sharpness,
        'noiseReduction': noiseReduction,
        'clarity': clarity,
        'exposure': exposure,
        'dRangePriority': dRangePriority,
        'monoWC': monoWC,
        'monoMG': monoMG,
      };
}

/// 预设默认值（与 FilmKit `PRESET_DEFAULTS` 一致）。
PresetUIValues presetDefaults() => PresetUIValues();

/// JavaScript `Math.round` 语义：四舍五入到最接近的整数，**.5 一律向上取整**。
///
/// ⚠️ 不能直接用 Dart 的 `num.round()` —— 它对 .5 是「远离零取整」，
/// 对负数会与 JS 分叉（`Math.round(-0.5)` = 0，而 `(-0.5).round()` = -1）。
int jsRound(num x) => (x + 0.5).floor();

Uint8List packU16(int v) {
  final b = ByteData(2)..setUint16(0, v & 0xFFFF, Endian.little);
  return b.buffer.asUint8List();
}

Uint8List packI16(int v) {
  final b = ByteData(2)..setInt16(0, v.clamp(-32768, 32767), Endian.little);
  return b.buffer.asUint8List();
}

// ── 编码表（数值不可臆改）────────────────────────────────────────────────

/// 预设 DR 百分比 → UI 枚举。
const Map<int, int> _drMap = {100: DynRange.dr100, 200: DynRange.dr200, 400: DynRange.dr400};

/// UI DR 枚举 → 预设百分比。
const Map<int, int> _uiDrToPreset = {DynRange.dr100: 100, DynRange.dr200: 200, DynRange.dr400: 400};

/// 预设颗粒扁平枚举 → UI 组合值。
const Map<int, int> _grainMap = {
  1: GrainEffect.off,
  2: GrainEffect.weakSmall,
  3: GrainEffect.strongSmall,
  4: GrainEffect.weakLarge,
  5: GrainEffect.strongLarge,
};

/// UI 颗粒组合值 → 预设扁平枚举。
const Map<int, int> _uiGrainToPreset = {
  GrainEffect.off: 1,
  GrainEffect.weakSmall: 2,
  GrainEffect.strongSmall: 3,
  GrainEffect.weakLarge: 4,
  GrainEffect.strongLarge: 5,
};

/// 高 ISO 降噪**解码**表：富士专有非线性编码 → UI 档位（-4..+4）。
const Map<int, int> nrDecode = {
  0x8000: -4, 0x7000: -3, 0x4000: -2, 0x3000: -1,
  0x2000: 0, 0x1000: 1, 0x0000: 2, 0x6000: 3, 0x5000: 4,
};

/// 高 ISO 降噪**编码**表：UI 档位（-4..+4）→ 富士专有编码。
///
/// 这张表毫无规律（-4→0x8000、0→0x2000、+2→0x0000、+3→0x6000），
/// 是抓包逆向的结果，**只能查表，不能推算**。
const Map<int, int> nrEncode = {
  -4: 0x8000, -3: 0x7000, -2: 0x4000, -1: 0x3000,
  0: 0x2000, 1: 0x1000, 2: 0x0000, 3: 0x6000, 4: 0x5000,
};

/// 未知/不可编辑寄存器的观测默认值（来自真机扫描）。
const Map<int, int> _unknownDefaults = {
  0xD18E: 7, // 图像尺寸 L 3:2
  0xD18F: 4, // 图像质量
  0xD191: 0, // 未知
  0xD1A1: 0x4000, // 高ISO降噪（抓包得到的默认）
  0xD1A3: 1, // 长曝降噪 = 开
  0xD1A4: 1, // 色彩空间 = sRGB
  0xD1A5: 7, // 未知
};

// ── 内部工具 ─────────────────────────────────────────────────────────────

int? _prop(List<RawProp> settings, int id) {
  for (final p in settings) {
    if (p.id == id) {
      // 源实现要求 value 必须是数值，否则视为「无此属性」
      final v = p.value;
      return v is num ? v.toInt() : null;
    }
  }
  return null;
}

/// ×10 编码的影调值解码；`0x8000` / `-32768` 是哨兵，按 0 处理。
double _decodeTone(int raw) {
  if (raw == 0x8000 || raw == -32768) return 0;
  return raw / 10;
}

int _decodeNr(int raw) {
  final u16 = raw & 0xFFFF;
  return nrDecode[u16] ?? 0;
}

// ── 寄存器 → UI ──────────────────────────────────────────────────────────

/// 把从相机读回的预设属性翻译成 UI 值。
PresetUIValues translatePresetToUI(List<RawProp> settings) {
  final v = presetDefaults();

  final filmSim = _prop(settings, 0xD192);
  if (filmSim != null) v.filmSimulation = filmSim;

  final dr = _prop(settings, 0xD190);
  if (dr != null) v.dynamicRange = _drMap[dr] ?? 0;

  final grain = _prop(settings, 0xD195);
  if (grain != null) v.grainEffect = _grainMap[grain] ?? 0;

  // 效果类：预设 1=关 / 2=弱 / 3=强 → UI 0/1/2
  final skin = _prop(settings, 0xD198);
  if (skin != null) v.smoothSkin = skin - 1 < 0 ? 0 : skin - 1;

  final cc = _prop(settings, 0xD196);
  if (cc != null) v.colorChrome = cc - 1 < 0 ? 0 : cc - 1;

  final ccBlue = _prop(settings, 0xD197);
  if (ccBlue != null) v.colorChromeFxBlue = ccBlue - 1 < 0 ? 0 : ccBlue - 1;

  // D193/D194 单色微调：×10 编码，仅单色系有效
  if (monochromeSims.contains(v.filmSimulation)) {
    final monoWC = _prop(settings, 0xD193);
    if (monoWC != null) v.monoWC = monoWC / 10;

    final monoMG = _prop(settings, 0xD194);
    if (monoMG != null) v.monoMG = monoMG / 10;
  }

  // 白平衡：读回是 int16，需掩码成 uint16
  final wb = _prop(settings, 0xD199);
  if (wb != null) v.whiteBalance = wb & 0xFFFF;

  final wbR = _prop(settings, 0xD19A);
  if (wbR != null) v.wbShiftR = wbR;

  final wbB = _prop(settings, 0xD19B);
  if (wbB != null) v.wbShiftB = wbB;

  final ct = _prop(settings, 0xD19C);
  if (ct != null && ct > 0) v.wbColorTemp = ct;

  final ht = _prop(settings, 0xD19D);
  if (ht != null) v.highlightTone = _decodeTone(ht);

  final st = _prop(settings, 0xD19E);
  if (st != null) v.shadowTone = _decodeTone(st);

  final col = _prop(settings, 0xD19F);
  if (col != null) v.color = _decodeTone(col);

  final shp = _prop(settings, 0xD1A0);
  if (shp != null) v.sharpness = _decodeTone(shp);

  final nr = _prop(settings, 0xD1A1);
  if (nr != null) v.noiseReduction = _decodeNr(nr).toDouble();

  final cla = _prop(settings, 0xD1A2);
  if (cla != null) v.clarity = _decodeTone(cla);

  return v;
}

// ── UI → 寄存器 ──────────────────────────────────────────────────────────

/// 把 UI 值反向翻译成待写入相机的预设属性（`0xD18E`–`0xD1A5`）。
///
/// **条件写入**（源实现的核心约定，写错会被相机拒绝）：
/// - `0xD193`/`0xD194` 单色微调：仅单色系模拟 **且值非 0** 才写（写 0 会被拒）
/// - `0xD19C` 色温：仅当白平衡模式 = 色温 且 K 值 > 0 才写，且必须紧跟 `0xD199`
/// - `0xD19F` 色彩：仅非单色系才写
///
/// [base] 是相机当前的原始属性（写入前扫描所得），用于未知寄存器的字节回退 ——
/// 传 null 时用 [_unknownDefaults] 兜底。
List<RawProp> translateUIToPresetProps(PresetUIValues values, [List<RawProp>? base]) {
  final baseMap = <int, RawProp>{for (final p in base ?? const <RawProp>[]) p.id: p};

  RawProp makeRaw(int propId, [Uint8List? computed]) {
    final bytes = computed ??
        baseMap[propId]?.bytes ??
        packU16(_unknownDefaults[propId] ?? 0);
    return RawProp(id: propId, bytes: bytes);
  }

  final props = <RawProp>[];
  final isMono = monochromeSims.contains(values.filmSimulation);

  // D18E-D18F：图像尺寸 / 质量 —— 用 base 或默认值
  props.add(makeRaw(0xD18E));
  props.add(makeRaw(0xD18F));

  props.add(makeRaw(0xD190, packU16(_uiDrToPreset[values.dynamicRange] ?? 100)));
  props.add(makeRaw(0xD191));
  props.add(makeRaw(0xD192, packU16(values.filmSimulation == 0 ? 1 : values.filmSimulation)));

  // D193-D194：单色微调，仅单色系且非 0
  if (isMono && values.monoWC != 0) {
    props.add(makeRaw(0xD193, packI16(jsRound(values.monoWC * 10))));
  }
  if (isMono && values.monoMG != 0) {
    props.add(makeRaw(0xD194, packI16(jsRound(values.monoMG * 10))));
  }

  props.add(makeRaw(0xD195, packU16(_uiGrainToPreset[values.grainEffect] ?? 1)));
  props.add(makeRaw(0xD196, packU16(values.colorChrome + 1)));
  props.add(makeRaw(0xD197, packU16(values.colorChromeFxBlue + 1)));
  props.add(makeRaw(0xD198, packU16(values.smoothSkin + 1)));
  props.add(makeRaw(0xD199, packU16(values.whiteBalance)));

  // D19C 色温：必须紧跟 D199 之后
  if (values.whiteBalance == WbMode.colorTemp && values.wbColorTemp > 0) {
    props.add(makeRaw(0xD19C, packU16(values.wbColorTemp)));
  }

  props.add(makeRaw(0xD19A, packI16(values.wbShiftR)));
  props.add(makeRaw(0xD19B, packI16(values.wbShiftB)));

  props.add(makeRaw(0xD19D, packI16(jsRound(values.highlightTone * 10))));
  props.add(makeRaw(0xD19E, packI16(jsRound(values.shadowTone * 10))));

  // D19F 色彩：单色系跳过
  if (!isMono) {
    props.add(makeRaw(0xD19F, packI16(jsRound(values.color * 10))));
  }

  props.add(makeRaw(0xD1A0, packI16(jsRound(values.sharpness * 10))));

  // D1A1 高ISO降噪：专有编码查表；越界值回退 base
  final encoded = nrEncode[values.noiseReduction];
  props.add(encoded == null ? makeRaw(0xD1A1) : makeRaw(0xD1A1, packU16(encoded)));

  props.add(makeRaw(0xD1A2, packI16(jsRound(values.clarity * 10))));
  props.add(makeRaw(0xD1A3));
  props.add(makeRaw(0xD1A4));
  props.add(makeRaw(0xD1A5));

  return props;
}

/// 写入顺序全表（官方 App 顺序），供日志与自检使用。
const List<int> presetWriteOrder = [
  0xD18E, 0xD18F, 0xD190, 0xD191, 0xD192,
  // 0xD193/0xD194 仅单色系
  0xD195, 0xD196, 0xD197, 0xD198, 0xD199,
  // 0xD19C 仅色温白平衡
  0xD19A, 0xD19B, 0xD19D, 0xD19E,
  // 0xD19F 仅非单色
  0xD1A0, 0xD1A1, 0xD1A2, 0xD1A3, 0xD1A4, 0xD1A5,
];
