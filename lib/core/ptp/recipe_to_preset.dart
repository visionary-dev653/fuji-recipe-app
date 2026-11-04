/// 配方库参数 → 机身预设寄存器值 的映射层。
///
/// 这是「把配方写进相机」的最后一块拼图：把配方库里**人工可读的字符串**
/// 翻译成 `preset_translate.dart` 需要的 `PresetUIValues`。
///
/// 例如：
/// ```
/// "Dynamic Range": "DR400"                      → dynamicRange = 3
/// "Film Simulation": "Classic Chrome"           → filmSimulation = 0x0B
/// "Highlight": "+2 (Hard)"                      → highlightTone = 2.0
/// "White Balance": "Daylight, +4 Red & -5 Blue" → wb=0x0004, shiftR=+4, shiftB=-5
/// ```
///
/// **设计原则：宁可漏，不可错。**
/// 解析不出来的一律记入 [RecipeMappingResult.unmapped]，绝不猜一个相近的值 ——
/// 猜错意味着把错误参数真正写进用户的相机。
/// 颗粒仅按用户已确认的统一政策补缺失尺寸为小，并在说明中标记。
library;

import '../grain_menu.dart';
import 'fuji_enums.dart';
import 'param_keys.dart';
import 'preset_translate.dart';

/// 参数名 → 它会影响到的寄存器地址集合。
///
/// ⚠️ **这是「只写配方明确指定的字段」的关键**。
/// 配方里没写的项，其 `PresetUIValues` 会保持默认值；若不加区分地整块写入，
/// 就会把相机上用户原本的设置**覆盖成默认值**（例如配方没提颗粒，
/// 却把颗粒写成 Off）。因此写入计划只能包含这里有映射的寄存器。
const Map<String, List<int>> _labelToPropIds = {
  'Film Simulation': [0xD192],
  'Dynamic Range': [0xD190],
  'Highlight': [0xD19D],
  'Shadow': [0xD19E],
  'Color': [0xD19F],
  'Sharpening': [0xD1A0],
  'Sharpness': [0xD1A0],
  'Noise Reduction': [0xD1A1],
  'High ISO NR': [0xD1A1],
  'Clarity': [0xD1A2],
  'White Balance': [0xD199, 0xD19C, 0xD19A, 0xD19B],
  'Grain Effect': [0xD195],
  'Grain': [0xD195],
  'Color Chrome Effect': [0xD196],
  'Color Chrome Effect Blue': [0xD197],
  'Color Chrome FX Blue': [0xD197],
  'Smooth Skin Effect': [0xD198],
};

/// 取得某个参数名影响的寄存器；未登记则返回空。
List<int> propIdsForLabel(String label) => _labelToPropIds[label] ?? const [];

/// 一个字段的映射结果。
class MappedField {
  const MappedField(this.label, this.detail, {this.explicitPropIds});

  /// 配方里的参数名，如 `Film Simulation`。
  final String label;

  /// 映射说明，如 `Classic Chrome → 0x0B`。
  final String detail;

  /// 复合菜单项中原文明示的属性；缺省时沿用该参数的单项映射。
  /// 例如 WB 只写模式时，不把未指定的 R/B 漂移默认零写进机身。
  final List<int>? explicitPropIds;

  @override
  String toString() => '$label：$detail';
}

/// 无法完整映射的字段（附原因）。
///
/// 分两种性质，UI 必须区别对待：
/// - **未决项**（[isPendingChoice]）：信息不足但**可通过让用户选择来补齐**
///   这类应当在写入前弹给用户；颗粒缺尺寸已采用明确的补小政策。
/// - **不可映射**：本就不属于机身预设槽（如 `ISO`、`Exposure Compensation`），
///   或原文写法无法识别。这类应当如实告知，而不是静默丢弃。
class UnmappedField {
  const UnmappedField(
    this.label,
    this.rawValue,
    this.reason, {
    this.choices = const [],
  });

  final String label;
  final String rawValue;
  final String reason;

  /// 非空表示这是未决项：列出可选项，由用户选定后即可映射。
  final List<String> choices;

  bool get isPendingChoice => choices.isNotEmpty;

  /// 拍摄或外接器材设置单独提醒，不作为预设参数缺失。
  bool get isShootingSetting => const {
    'ISO',
    'Exposure Compensation',
    'Flash',
    'Filters',
  }.contains(label);

  @override
  String toString() => '$label = "$rawValue"（$reason）';
}

/// 映射结果。
class RecipeMappingResult {
  RecipeMappingResult({
    required this.values,
    required this.mapped,
    required this.unmapped,
  });

  /// 可直接交给 [translateUIToPresetProps] 的值。
  final PresetUIValues values;

  /// 成功映射的字段。
  final List<MappedField> mapped;

  /// 未能映射的字段（含原因），UI 应如实展示而不是静默丢弃。
  final List<UnmappedField> unmapped;

  /// 是否映射出了胶片模拟 —— 没有它这条配方基本没有写入意义。
  bool get hasFilmSimulation => mapped.any((m) => m.label == 'Film Simulation');

  /// 是否值得写入（至少要能定下胶片模拟）。
  bool get isUsable => hasFilmSimulation;

  /// 本次映射实际影响到的寄存器集合。
  ///
  /// 写入计划**只能**包含这些寄存器 —— 其余寄存器保持相机当前值不动。
  Set<int> get affectedPropIds => {
    for (final m in mapped) ...(m.explicitPropIds ?? propIdsForLabel(m.label)),
  };

  /// 配方语义识别与设备能力分开：连接后未公布的字段转为明确的手动项。
  RecipeMappingResult forSupportedProperties(
    Set<int> supported, {
    Map<String, Object?> rawParams = const {},
  }) {
    final raw = canonicalizeParams(rawParams);
    final allowed = <MappedField>[];
    final unsupported = <UnmappedField>[];
    for (final field in mapped) {
      final ids = field.explicitPropIds ?? propIdsForLabel(field.label);
      if (ids.every(supported.contains)) {
        allowed.add(field);
      } else {
        unsupported.add(
          UnmappedField(
            field.label,
            '${raw[field.label] ?? field.detail}',
            '机身未开放此参数的 USB 预设属性，请在机身菜单手动核对',
          ),
        );
      }
    }
    return RecipeMappingResult(
      values: values,
      mapped: allowed,
      unmapped: [...unmapped, ...unsupported],
    );
  }
}

// ── 文本归一化 ────────────────────────────────────────────────────────────

/// 去掉 Markdown 残留、全角符号与多余空白，便于匹配。
String normalizeParamText(String raw) {
  var s = raw
      .replaceAll(RegExp(r'[*_]{1,}'), '') // Fuji X Weekly 原文的加粗残留
      .replaceAll('\u2013', '-') // en dash
      .replaceAll('\u2014', '-') // em dash
      .replaceAll('\u2212', '-') // 减号 U+2212
      .replaceAll('\u00a0', ' ')
      .replaceAll('＋', '+')
      .replaceAll('－', '-')
      .replaceAll(RegExp(r'\s+\.'), '.')
      .replaceAll(RegExp(r'\s+'), ' ');
  return s.trim();
}

/// 解析单一数值；括号只允许不含条件或备选值的明确菜单标签。
///
/// `+2 (Hard)` → 2.0；`-1.5` → -1.5；`1` → 1.0；`-0` → 0.0
double? parseSignedNumber(String raw) {
  final s = normalizeParamText(raw);
  final m = RegExp(r'^([+-]?\d+(?:\.\d+)?)(?:\s*\(([^\d]*)\))?$').firstMatch(s);
  if (m == null) return null;
  if (m[2] != null &&
      !RegExp(
        r'^(hard|soft|medium|mid|medium-soft|medium-hard|medium-low|medium-high|high|low|std|standard|neutral|off|normal|weak|strong|标准|柔和|强|弱)$',
        caseSensitive: false,
      ).hasMatch(m[2]!.trim().replaceAll(RegExp(r'\s*-\s*'), '-'))) {
    return null;
  }
  final v = double.tryParse(m[1]!);
  if (v == null) return null;
  // -0 归一为 0
  return v == 0 ? 0 : v;
}

// ── 各字段解析 ────────────────────────────────────────────────────────────

/// 胶片模拟名 → 枚举。
///
/// 用归一化后的小写做匹配，覆盖配方库里实际出现过的 18 种写法。
const Map<String, int> _filmSimNames = {
  'provia': FilmSim.provia,
  'provia/std': FilmSim.provia,
  'provia/standard': FilmSim.provia,
  'std': FilmSim.provia,
  'velvia': FilmSim.velvia,
  'astia': FilmSim.astia,
  'pro neg. hi': FilmSim.proNegHi,
  'pro neg hi': FilmSim.proNegHi,
  'pro neg. std': FilmSim.proNegStd,
  'pro neg std': FilmSim.proNegStd,
  'monochrome': FilmSim.monochrome,
  'b&w': FilmSim.monochrome,
  'sepia': FilmSim.sepia,
  'classic chrome': FilmSim.classicChrome,
  'acros': FilmSim.acros,
  'eterna': FilmSim.eterna,
  'eterna bleach bypass': FilmSim.eternaBleach,
  'nostalgic neg.': FilmSim.nostalgicNeg,
  'nostalgic neg': FilmSim.nostalgicNeg,
  'reala ace': FilmSim.realaAce,
  'classic neg.': FilmSim.classicNeg,
  'classic neg': FilmSim.classicNeg,
  'classic negative': FilmSim.classicNeg,

  // ── 以下为「配方收录」实际出现过的写法（用户手工填写，非官方名）──
  // 依据：小程序 curated-pool.js 的 FILM_SIM_TAG 归一表 + 收录数据实测。
  // 注：'cc' 小程序自己**漏了**（表里没有），但收录里出现 2 次
  //     （「CC直闪人像」「CC 模仿理光」），语义无歧义，故本项目补上。
  'cc': FilmSim.classicChrome,
  'nostalgic': FilmSim.nostalgicNeg,
  'nc': FilmSim.classicNeg,
  'reala': FilmSim.realaAce,
};

/// 解析唯一明确的胶片模拟。保留旧返回形状；不再自动采用模糊变体。
(int, bool)? parseFilmSimulation(String raw) {
  final s = normalizeParamText(raw);
  final lower = s.toLowerCase().replaceAll(RegExp(r'\s*\+\s*'), '+');

  // 先处理带滤镜后缀的：Acros+G / Acros + R / Monochrome + Ye
  final plus = RegExp(
    r'^(acros|monochrome)\+(ye|r|g)$',
    caseSensitive: false,
  ).firstMatch(lower);
  if (plus != null) {
    final base = plus[1]!;
    final suffix = plus[2]!.toUpperCase();
    final table = base == 'acros'
        ? {'YE': FilmSim.acrosYe, 'R': FilmSim.acrosR, 'G': FilmSim.acrosG}
        : {
            'YE': FilmSim.monochromeYe,
            'R': FilmSim.monochromeR,
            'G': FilmSim.monochromeG,
          };
    return (table[suffix]!, false);
  }

  // 不删除括号或选项后缀；多滤镜/多模拟必须由用户显式决定。
  final hit = _filmSimNames[lower];
  return hit == null ? null : (hit, false);
}

/// 动态范围 → UI 枚举。
int? parseDynamicRange(String raw) {
  // 去空格：收录里有 `DR 200` 这种写法
  final s = normalizeParamText(raw).toUpperCase().replaceAll(' ', '');
  // DR-P / 范围优先走的是另一个寄存器（dRangePriority，数值未经真机确认），
  // 这里**不**强行映射成 DR 枚举。
  if (s.contains('DR-P') || s.contains('DRP') || s.contains('范围优先')) {
    return null;
  }
  final match = RegExp(r'^(?:DR)?(100|200|400)%?$').firstMatch(s);
  return switch (match?[1]) {
    '100' => DynRange.dr100,
    '200' => DynRange.dr200,
    '400' => DynRange.dr400,
    _ => null,
  };
}

/// 白平衡解析结果。
class WbParsed {
  const WbParsed({
    required this.mode,
    required this.shiftR,
    required this.shiftB,
    this.colorTemp,
    this.hasShiftR = false,
    this.hasShiftB = false,
  });

  final int mode;
  final int shiftR;
  final int shiftB;
  final int? colorTemp;
  final bool hasShiftR;
  final bool hasShiftB;
}

/// 白平衡精确菜单别名。优先模式保留各自协议值；条件旁注不自动猜测。
const Map<String, int> _wbModeNames = {
  'auto': WbMode.auto,
  'awb': WbMode.auto,
  '自动': WbMode.auto,
  'white priority': WbMode.whitePriority,
  'auto white priority': WbMode.whitePriority,
  'auto (white priority)': WbMode.whitePriority,
  '白色优先': WbMode.whitePriority,
  'auto 白色优先': WbMode.whitePriority,
  '自动白色优先': WbMode.whitePriority,
  '自动 白色优先': WbMode.whitePriority,
  '自动(白色优先)': WbMode.whitePriority,
  'ambience priority': WbMode.ambiencePriority,
  'ambiance priority': WbMode.ambiencePriority,
  'auto ambience priority': WbMode.ambiencePriority,
  'auto ambiance priority': WbMode.ambiencePriority,
  'auto (ambience priority)': WbMode.ambiencePriority,
  'auto (ambiance priority)': WbMode.ambiencePriority,
  '氛围优先': WbMode.ambiencePriority,
  '环境优先': WbMode.ambiencePriority,
  'auto 氛围优先': WbMode.ambiencePriority,
  'auto 环境优先': WbMode.ambiencePriority,
  '自动氛围优先': WbMode.ambiencePriority,
  '自动环境优先': WbMode.ambiencePriority,
  '自动 氛围优先': WbMode.ambiencePriority,
  '自动 环境优先': WbMode.ambiencePriority,
  'daylight': WbMode.daylight,
  'daylight/fine': WbMode.daylight,
  'daylight (fine)': WbMode.daylight,
  // 真实配方中的菜单名称解释，无机型分支或取值条件。
  'daylight (fujifilm calls it fine for some reason)': WbMode.daylight,
  '日光': WbMode.daylight,
  '晴天': WbMode.daylight,
  'shade': WbMode.shade,
  'cloudy/shade': WbMode.shade,
  '阴天': WbMode.shade,
  '阴影': WbMode.shade,
  'incandescent': WbMode.incandescent,
  '白炽灯': WbMode.incandescent,
  'underwater': WbMode.underwater,
  '水下': WbMode.underwater,
  'fluorescent 1': WbMode.fluorescent1,
  '荧光灯': WbMode.fluorescent1,
  '荧光灯1': WbMode.fluorescent1,
  '荧光灯2': WbMode.fluorescent2,
  '荧光灯3': WbMode.fluorescent3,
  'fluorescent 2': WbMode.fluorescent2,
  'fluorescent 3': WbMode.fluorescent3,
  'daylight fluorescent (1)': WbMode.fluorescent1,
  'warm-white fluorescent (2)': WbMode.fluorescent2,
  'fluorescent 1 (daylight fluorescent)': WbMode.fluorescent1,
  'fluorescent 2 (warm white fluorescent)': WbMode.fluorescent2,
  'fluorescent 2 (warm-white fluorescent)': WbMode.fluorescent2,
  'fluorescent 3 (cool white fluorescent)': WbMode.fluorescent3,
};

/// 中英模式与整数偏移；消费全部原文，不取色温区间端点或四舍五入分数。
WbParsed? parseWhiteBalance(String raw) {
  var text = normalizeParamText(raw)
      .replaceAll('，', ',')
      .replaceAll('；', ',')
      .replaceAll('：', ':')
      .replaceAll('（', '(')
      .replaceAll('）', ')')
      .replaceAll(RegExp(r'\(R/CY\)|\(B/Ye\)', caseSensitive: false), '')
      .trim();
  final wrapped = RegExp(
    r'^([^()]+)\(\s*([RB]\s*:?[^()]*)\)$',
    caseSensitive: false,
  ).firstMatch(text);
  if (wrapped != null) text = '${wrapped[1]!.trim()}, ${wrapped[2]}';
  if (RegExp(r'\d\s*[-~～]\s*\d|[+-]?\d+\s*/\s*\d+').hasMatch(text)) return null;
  final parts = text.split(',');
  final head = parts.first.trim();
  final modeKey = head
      .toLowerCase()
      .replaceAll(RegExp('["“”]'), '')
      .replaceFirst(RegExp(r'^wb\s+'), '');
  int? mode = _wbModeNames[modeKey];
  int? colorTemp;
  final kelvin =
      RegExp(r'^(\d{4,5})\s*K$', caseSensitive: false).firstMatch(head) ??
      RegExp(
        r'^(?:K\s*值?|色温)\s*:?\s*(\d{4,5})(?:\s*K)?$',
        caseSensitive: false,
      ).firstMatch(head);
  if (kelvin != null) {
    colorTemp = int.tryParse(kelvin[1]!);
    if (colorTemp == null || colorTemp < 2500 || colorTemp > 10000) return null;
    mode = WbMode.colorTemp;
  }
  if (mode == null) return null;
  final shifts = _parseWbShifts(parts.skip(1).join(','));
  if (shifts == null) return null;
  return WbParsed(
    mode: mode,
    shiftR: shifts.r,
    shiftB: shifts.b,
    colorTemp: colorTemp,
    hasShiftR: shifts.hasR,
    hasShiftB: shifts.hasB,
  );
}

({int r, int b, bool hasR, bool hasB})? _parseWbShifts(String raw) {
  var remaining = raw;
  var invalid = false;
  final values = <String, int>{};
  final patterns = [
    (
      RegExp(r'([+-]?\d+(?:\.\d+)?)\s*(red|blue)\b', caseSensitive: false),
      false,
    ),
    (
      RegExp(r'\b([rb])\s*:?\s*([+-]?\d+(?:\.\d+)?)', caseSensitive: false),
      true,
    ),
    (RegExp(r'([+-]?\d+(?:\.\d+)?)\s*([rb])\b', caseSensitive: false), false),
  ];
  for (final (pattern, letterFirst) in patterns) {
    remaining = remaining.replaceAllMapped(pattern, (match) {
      final axis = match[letterFirst ? 1 : 2]!.toLowerCase()[0];
      final amount = double.tryParse(match[letterFirst ? 2 : 1]!);
      if (values.containsKey(axis) ||
          amount == null ||
          !amount.isFinite ||
          amount != amount.truncateToDouble() ||
          amount < -9 ||
          amount > 9) {
        invalid = true;
      } else {
        values[axis] = amount.toInt();
      }
      return ' ';
    });
  }
  if (invalid || remaining.replaceAll(RegExp(r'[\s,&和及]+'), '').isNotEmpty) {
    return null;
  }
  return (
    r: values['r'] ?? 0,
    b: values['b'] ?? 0,
    hasR: values.containsKey('r'),
    hasB: values.containsKey('b'),
  );
}

/// 颗粒解析结果。
///
/// 配方原文常见两种写法：
/// - 完整：`Weak Large` → 直接给出组合值
/// - **只给强度**：`Strong` / `Weak` → 大小未定，必须让用户选，不能替用户猜
class GrainParse {
  const GrainParse({this.combined, this.strengthOnly});

  /// 强度与大小都确定时的 [GrainEffect] 组合值。
  final int? combined;

  /// 只给了强度时的档位描述（`强` / `弱`）。
  final String? strengthOnly;
}

/// 解析颗粒效果。
GrainParse? parseGrainDetailed(String raw) {
  final setting = parseGrainMenu(raw);
  if (setting == null) return null;
  final combined = _grainCombination(setting);
  return combined != null
      ? GrainParse(combined: combined)
      : GrainParse(strengthOnly: setting.strengthZh);
}

/// UI 组合值交给 preset_translate 编成 D195；这里不直接生成协议值。
int? _grainCombination(GrainMenuSetting setting) =>
    switch ((setting.strength, setting.size)) {
      (GrainStrength.off, _) => GrainEffect.off,
      (GrainStrength.weak, GrainSize.small) => GrainEffect.weakSmall,
      (GrainStrength.weak, GrainSize.large) => GrainEffect.weakLarge,
      (GrainStrength.strong, GrainSize.small) => GrainEffect.strongSmall,
      (GrainStrength.strong, GrainSize.large) => GrainEffect.strongLarge,
      (_, null) => null,
    };

/// 颗粒效果：完整描述 → [GrainEffect] 组合值；只给强度时返回 null。
int? parseGrain(String raw) => parseGrainDetailed(raw)?.combined;

/// 三态效果：`Off` / `Weak` / `Strong` → 0 / 1 / 2。
int? parseTriState(String raw) {
  final s = normalizeParamText(raw).toLowerCase();
  return switch (s) {
    'off' || '关' || '关闭' => 0,
    'weak' || '弱' => 1,
    'strong' || '强' => 2,
    _ => null,
  };
}

double? _singleMenuNumber(String raw, double min, double max, double step) {
  final value = parseSignedNumber(raw);
  if (value == null ||
      !value.isFinite ||
      value < min ||
      value > max ||
      value / step != (value / step).truncateToDouble()) {
    return null;
  }
  return value;
}

bool _isRangePriorityText(String raw) => RegExp(
  r'DR\s*-?P|D\s*-?Range\s*Priority|范围优先',
  caseSensitive: false,
).hasMatch(raw);

// ── 主入口 ────────────────────────────────────────────────────────────────

/// 把配方库的 `params`（展示风格 key）映射成机身预设值。
///
/// 不认识的键一律记入 [RecipeMappingResult.unmapped]，不做静默丢弃。
RecipeMappingResult mapRecipeParamsToPreset(Map<String, Object?> rawParams) {
  final v = presetDefaults();
  final mapped = <MappedField>[];
  final unmapped = <UnmappedField>[];

  // 入口先做一次键名归一：静态库是英文键，配方收录是中文键（且写法不统一）。
  // 不归一的话，27 条收录配方**一条都映射不出来**（实测 0/27）。
  // 归一后下游的分支全部沿用静态库的英文规范名，无需改动。
  final rawGrains = [
    for (final entry in rawParams.entries)
      if (canonicalParamKey(entry.key) == 'Grain Effect')
        parseGrainMenu('${entry.value ?? ''}'),
  ];
  final grainAliasConflict =
      rawGrains.length > 1 &&
      (rawGrains.any((grain) => grain == null) ||
          rawGrains
                  .whereType<GrainMenuSetting>()
                  .map((g) => g.canonicalValue)
                  .toSet()
                  .length >
              1);
  final params = canonicalizeParams(rawParams);
  final priorityRaw = params['D Range Priority']?.toString();
  final priorityConflict =
      priorityRaw != null && parseTriState(priorityRaw) != 0 ||
      _isRangePriorityText('${params['Dynamic Range'] ?? ''}');
  final declaredSim = parseFilmSimulation('${params['Film Simulation'] ?? ''}');

  void ok(String label, String detail, {List<int>? explicitPropIds}) =>
      mapped.add(MappedField(label, detail, explicitPropIds: explicitPropIds));
  void no(
    String label,
    String raw,
    String reason, {
    List<String> choices = const [],
  }) => unmapped.add(UnmappedField(label, raw, reason, choices: choices));

  for (final e in params.entries) {
    final key = e.key;
    final raw = e.value == null ? '' : '${e.value}';
    if (priorityConflict &&
        const {'Dynamic Range', 'Highlight', 'Shadow'}.contains(key)) {
      no(key, raw, '范围优先与手动DR/曲线不能同时自动采用，请先确定原文条件');
      continue;
    }

    switch (key) {
      case 'Film Simulation':
        final r = parseFilmSimulation(raw);
        if (r == null) {
          no(key, raw, '胶片模拟未确定：未知名称或多个变体，请显式选择并保留原文');
        } else {
          v.filmSimulation = r.$1;
          ok(
            key,
            '$raw → 0x${r.$1.toRadixString(16).toUpperCase()}'
            '${r.$2 ? "（原文列举了多个变体，落到基础型）" : ""}',
          );
        }

      case 'Dynamic Range':
        final dr = parseDynamicRange(raw);
        if (dr == null) {
          no(
            key,
            raw,
            raw.contains('自动') ||
                    raw.toUpperCase().contains('AUTO') ||
                    raw.toUpperCase().contains('PRIORITY') ||
                    raw.toUpperCase().contains('DR-P') ||
                    raw.contains('范围优先')
                ? 'APP 暂未接入动态范围自动，请在机身菜单手动设置；不自动替换为固定 DR 档位'
                : '无法识别的动态范围',
          );
        } else {
          v.dynamicRange = dr;
          ok(key, '$raw → $dr');
        }

      case 'Highlight':
      case 'Shadow':
        final n = _singleMenuNumber(raw, -2, 4, 0.5);
        if (n == null) {
          no(key, raw, '需要 -2…+4、半步的单一数值，请先确定机身档位与原文条件');
        } else {
          if (key == 'Highlight') {
            v.highlightTone = n;
          } else {
            v.shadowTone = n;
          }
          ok(key, '$raw → $n');
        }

      case 'Color':
        if (declaredSim != null && monochromeSims.contains(declaredSim.$1)) {
          no(key, raw, '单色系胶片模拟不适用色彩参数，请核对原文');
          continue;
        }
        final n = _singleMenuNumber(raw, -4, 4, 1);
        if (n == null) {
          no(key, raw, '需要 -4…+4 的整数单一数值，请先确定机身档位');
        } else {
          v.color = n;
          ok(key, '$raw → $n');
        }

      case 'Sharpening':
      case 'Sharpness':
        final n = _singleMenuNumber(raw, -4, 4, 1);
        if (n == null) {
          no(key, raw, '需要 -4…+4 的整数单一数值，请先确定机身档位');
        } else {
          v.sharpness = n;
          ok(key, '$raw → $n');
        }

      case 'Noise Reduction':
      case 'High ISO NR':
        final n = _singleMenuNumber(raw, -4, 4, 1);
        if (n == null) {
          no(key, raw, '需要 -4…+4 的整数单一数值，降噪编码不可取整或回退');
        } else {
          v.noiseReduction = n;
          ok(key, '$raw → $n');
        }

      case 'Clarity':
        final n = _singleMenuNumber(raw, -5, 5, 1);
        if (n == null) {
          no(key, raw, '需要 -5…+5 的整数单一数值，请先确定机身档位');
        } else {
          v.clarity = n;
          ok(key, '$raw → $n');
        }

      case 'White Balance':
        final wb = parseWhiteBalance(raw);
        if (wb == null) {
          no(key, raw, '白平衡模式/偏移未确定，或包含自定义测量、区间、分数或机型条件，请先确定原文设置');
        } else {
          v.whiteBalance = wb.mode;
          v.wbShiftR = wb.shiftR;
          v.wbShiftB = wb.shiftB;
          if (wb.colorTemp != null) v.wbColorTemp = wb.colorTemp!;
          ok(
            key,
            '$raw → 模式 0x${wb.mode.toRadixString(16).toUpperCase()}'
            '${wb.colorTemp != null ? " (${wb.colorTemp}K)" : ""}'
            '${wb.hasShiftR ? " 漂移 R${wb.shiftR >= 0 ? "+" : ""}${wb.shiftR}" : ""}'
            '${wb.hasShiftB ? " B${wb.shiftB >= 0 ? "+" : ""}${wb.shiftB}" : ""}'
            '${!wb.hasShiftR && !wb.hasShiftB ? "（漂移未指定，保持机身设置）" : ""}',
            explicitPropIds: [
              0xD199,
              if (wb.colorTemp != null) 0xD19C,
              if (wb.hasShiftR) 0xD19A,
              if (wb.hasShiftB) 0xD19B,
            ],
          );
        }

      case 'Grain Effect':
      case 'Grain':
        if (grainAliasConflict) {
          no(key, raw, '多个颗粒参数的强度或尺寸存在冲突，保留原文待核对');
          continue;
        }
        if (params.containsKey('Grain Size')) {
          no(key, raw, '颗粒存在尚未合并或冲突的尺寸，请先核对粗糙度与尺寸');
          continue;
        }
        // 用户已确认的库统一政策：仅补缺失尺寸为小，始终保留原强弱。
        final setting = parseGrainMenu(raw, defaultMissingSize: true);
        final combined = setting == null ? null : _grainCombination(setting);
        if (setting == null || combined == null) {
          no(key, raw, '无法识别或存在歧义的颗粒描述，保留原文待确认');
        } else {
          v.grainEffect = combined;
          ok(key, '$raw → ${setting.menuText}');
        }

      case 'Grain Size':
        no(key, raw, '颗粒尺寸缺失、无效或与其他尺寸冲突，需与粗糙度共同核对');

      case 'Color Chrome Effect':
      case 'Color Chrome Effect Blue':
      case 'Color Chrome FX Blue':
      case 'Smooth Skin Effect':
        final t = parseTriState(raw);
        if (t == null) {
          no(key, raw, '无法识别的档位（应为 Off/Weak/Strong）');
        } else if (key == 'Color Chrome Effect') {
          v.colorChrome = t;
          ok(key, '$raw → $t');
        } else if (key == 'Smooth Skin Effect') {
          v.smoothSkin = t;
          ok(key, '$raw → $t');
        } else {
          v.colorChromeFxBlue = t;
          ok(key, '$raw → $t');
        }

      // ── 明确不属于机身预设参数的字段 ──
      case 'ISO':
      case 'Exposure Compensation':
        no(key, raw, '拍摄参数，机身预设槽不含此项');
      case 'Interframe NR':
      case 'Flash':
      case 'Toning':
      case 'Monochromatic Color':
        no(key, raw, '本版未映射的预设字段');
      case 'D Range Priority':
        no(key, raw, 'APP 暂未接入动态范围优先，请在机身菜单手动设置；不自动替换为 DR400');
      case 'Filters':
        no(key, raw, '滤镜不属于机身预设槽参数');

      default:
        no(key, raw, '未知参数键，未映射');
    }
  }

  return RecipeMappingResult(values: v, mapped: mapped, unmapped: unmapped);
}
