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
library;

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
};

/// 取得某个参数名影响的寄存器；未登记则返回空。
List<int> propIdsForLabel(String label) => _labelToPropIds[label] ?? const [];

/// 一个字段的映射结果。
class MappedField {
  const MappedField(this.label, this.detail);

  /// 配方里的参数名，如 `Film Simulation`。
  final String label;

  /// 映射说明，如 `Classic Chrome → 0x0B`。
  final String detail;

  @override
  String toString() => '$label：$detail';
}

/// 无法完整映射的字段（附原因）。
///
/// 分两种性质，UI 必须区别对待：
/// - **未决项**（[isPendingChoice]）：信息不足但**可通过让用户选择来补齐**
///   （如颗粒只写了强度 `Strong`，大小需用户选）。这类应当在写入前弹给用户。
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
    for (final m in mapped) ...propIdsForLabel(m.label),
  };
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
      .replaceAll(RegExp(r'\s+'), ' ');
  return s.trim();
}

/// 解析「带符号数值」，忽略后面的括号说明。
///
/// `+2 (Hard)` → 2.0；`-1.5` → -1.5；`1` → 1.0；`-0` → 0.0
double? parseSignedNumber(String raw) {
  final s = normalizeParamText(raw);
  final m = RegExp(r'^([+-]?\d+(?:\.\d+)?)').firstMatch(s);
  if (m == null) return null;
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
  'neo classic': FilmSim.classicChrome,
  'nostalgic': FilmSim.nostalgicNeg,
  'nc': FilmSim.classicNeg,
  'reala': FilmSim.realaAce,
};

/// 解析胶片模拟。返回 (枚举值, 是否属于模糊匹配)。
(int, bool)? parseFilmSimulation(String raw) {
  final s = normalizeParamText(raw);
  final lower = s.toLowerCase();

  // 先处理带滤镜后缀的：Acros+G / Acros + R / Monochrome + Ye
  final plus = RegExp(
    r'^(acros|monochrome)\s*\+\s*(ye|r|g)\b',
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

  // 括号里列举了多个变体（如 "Acros (including +Ye, +R, or +G)"）
  final ambiguous = lower.contains('including') || lower.contains('see below');
  final base = lower.split(RegExp(r'[(\[]')).first.trim();

  final hit = _filmSimNames[base];
  // ⚠️ 这里必须把 ambiguous 一起传出去。曾经写成 (hit, false)，
  //    导致 "Acros (including +Ye/+R/+G)" 的模糊标记被丢掉。
  if (hit != null) return (hit, ambiguous);

  // 兜底：**只有**明确是「某个基础型的变体列举」时才落到基础型。
  // "Any (See Below)" 这类**没有任何确定胶片模拟**的必须返回 null —— 猜成
  // Acros 会把完全错误的参数写进用户相机。
  if (ambiguous) {
    if (base.startsWith('acros')) return (FilmSim.acros, true);
    if (base.startsWith('monochrome')) return (FilmSim.monochrome, true);
  }

  return null;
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
  // 收录里还有纯数字写法：`400` / `400%` / `200` / `200%`
  if (s.contains('DR400') || s.contains('400%') || s == '400') {
    return DynRange.dr400;
  }
  if (s.contains('DR200') || s.contains('200%') || s == '200') {
    return DynRange.dr200;
  }
  if (s.contains('DR100') || s.contains('100%') || s == '100') {
    return DynRange.dr100;
  }
  return null;
}

/// 白平衡解析结果。
class WbParsed {
  const WbParsed({
    required this.mode,
    required this.shiftR,
    required this.shiftB,
    this.colorTemp,
  });

  final int mode;
  final int shiftR;
  final int shiftB;
  final int? colorTemp;
}

/// 白平衡模式名的识别表（中英双语）。
///
/// 收录配方是**手工填写**的，模式名用中文（`自动` / `荧光灯` / `白色优先`…），
/// 静态库则用英文（`Auto` / `Daylight`…）。两张表都要认。
///
/// ⚠️ `白色优先`（White Priority）**故意不映射** —— 富士的白平衡模式寄存器里
/// 没有经过真机确认的对应值，猜一个写进相机比不写更糟。
const Map<String, int?> _wbModeNames = {
  'auto': WbMode.auto,
  '自动': WbMode.auto,
  'daylight': WbMode.daylight,
  '日光': WbMode.daylight,
  '晴天': WbMode.daylight,
  'shade': WbMode.shade,
  '阴天': WbMode.shade,
  '阴影': WbMode.shade,
  'incandescent': WbMode.incandescent,
  '白炽灯': WbMode.incandescent,
  'underwater': WbMode.underwater,
  '水下': WbMode.underwater,
  '荧光灯': WbMode.fluorescent1,
  '白色优先': null, // 未经真机确认，不猜
};

/// 解析白平衡字符串。**格式来源有两套**，都要认：
///
/// 静态库（英文，来自 Fuji X Weekly）：
/// - `Auto, +1 Red & -2 Blue`
/// - `Daylight, +4 Red & -5 Blue`
/// - `3200K, +8 Red & -8 Blue`
/// - `Auto`
///
/// 配方收录（中文，用户手写，格式很松散 —— 全部为实测值）：
/// - `自动` / `自动，R+1，B-2` / `自动（R：-2，B：2）`
/// - `白色优先, R-2, B+1`
/// - `荧光灯，-2R，-4B`（偏移写在数字后面，顺序与前者相反）
/// - `R0，B-2`（**只写了偏移，没写模式**）
/// - `5100-5300，R-2/3，B+2/3`（色温是区间、偏移是分数）
WbParsed? parseWhiteBalance(String raw) {
  // 全角标点统一：收录里混用「，」「：」「（）」
  final s = normalizeParamText(raw)
      .replaceAll('，', ',')
      .replaceAll('；', ',')
      .replaceAll('：', ':')
      // 括号当**分隔符**处理：`自动（R：-2，B：2）` 里括号内含逗号，
      // 若只把括号换成半角，逗号会把「自动(R:-2」整体当成模式段，
      // 偏移就全丢了（实测踩到）。
      .replaceAll('（', ',')
      .replaceAll('）', ',')
      .replaceAll('(', ',')
      .replaceAll(')', ',')
      .replaceAll(RegExp(r',{2,}'), ',');
  if (s.isEmpty) return null;

  final parts = s.split(',');
  final head = parts.first.trim();
  final tail = parts.length > 1 ? parts.sublist(1).join(',') : '';

  int? mode;
  int? colorTemp;

  // 色温：`5180K`；或区间 `5100-5300`（取区间下界，并在详情里如实显示原值）；
  // 或收录里的 `K 值 5900` / `色温 5900`（**数字写在 K 后面**，实测有这种写法）
  final kMatch = RegExp(
    r'(\d{3,5})\s*K\b',
    caseSensitive: false,
  ).firstMatch(head);
  final kValueMatch = RegExp(
    r'(?:K\s*值?|色温)\s*[:：]?\s*(\d{3,5})',
    caseSensitive: false,
  ).firstMatch(head);
  final rangeMatch = RegExp(r'(\d{4})\s*[-~－]\s*(\d{4})').firstMatch(head);
  if (kMatch != null) {
    mode = WbMode.colorTemp;
    colorTemp = int.tryParse(kMatch[1]!);
  } else if (kValueMatch != null) {
    mode = WbMode.colorTemp;
    colorTemp = int.tryParse(kValueMatch[1]!);
  } else if (rangeMatch != null) {
    mode = WbMode.colorTemp;
    colorTemp = int.tryParse(rangeMatch[1]!); // 下界
  } else {
    final h = head.toLowerCase().trim();
    if (h.contains('ambience') || h.contains('氛围')) {
      mode = WbMode.ambiencePriority;
    } else if (h.startsWith('fluorescent') || h.contains('荧光')) {
      final n = RegExp(r'(\d)').firstMatch(h)?.group(1);
      mode = switch (n) {
        '2' => WbMode.fluorescent2,
        '3' => WbMode.fluorescent3,
        _ => WbMode.fluorescent1,
      };
    } else if (h.startsWith('custom') || h.contains('自定义')) {
      mode = WbMode.asShot; // 自定义 WB 无法从文本判定具体色温
    } else {
      // 中英模式名：取最先命中的那个（长名优先，避免「自动」吃掉「自动氛围优先」）
      final keys = _wbModeNames.keys.toList()
        ..sort((a, b) => b.length.compareTo(a.length));
      for (final k in keys) {
        if (h.contains(k)) {
          mode = _wbModeNames[k];
          break;
        }
      }
    }
  }

  // 只写了偏移、没写模式：**不猜**。
  // 实测收录里有 `R0，B-2` 这种写法 —— 模式缺失时写进去等于把机身白平衡
  // 改成一个未知档位，比不写危险。
  if (mode == null) return null;

  final shiftR = _parseWbShift(tail, 'R', 'Red');
  final shiftB = _parseWbShift(tail, 'B', 'Blue');

  return WbParsed(
    mode: mode,
    shiftR: shiftR,
    shiftB: shiftB,
    colorTemp: colorTemp,
  );
}

/// 解析白平衡偏移。支持收录里的四种写法（全部实测）：
/// `R+1` / `-2R`（数字在前或在后）、`R：-2`（冒号）、`R-2/3`（分数）。
///
/// 偏移寄存器是整数，故分数按四舍五入取整（`-2/3` → `-1`），
/// 原值仍会在映射详情里显示给用户。
int _parseWbShift(String tail, String letter, String word) {
  // 数字在字母后：R+1 / R：-2 / Red +1
  final after = RegExp(
    '$letter\\s*:?\\s*([+-]?\\d+(?:\\s*/\\s*\\d+)?)',
    caseSensitive: false,
  ).firstMatch(tail);
  // 数字在字母前：-2R
  final before = RegExp(
    '([+-]?\\d+(?:\\s*/\\s*\\d+)?)\\s*$letter',
    caseSensitive: false,
  ).firstMatch(tail);
  // 英文全称
  final full = RegExp(
    '([+-]?\\d+(?:\\s*/\\s*\\d+)?)\\s*$word',
    caseSensitive: false,
  ).firstMatch(tail);

  final raw = full?[1] ?? after?[1] ?? before?[1];
  if (raw == null) return 0;
  return _roundShift(raw);
}

/// `-2/3` 这类分数 → 四舍五入到整数；整数原样返回。
int _roundShift(String raw) {
  final t = raw.replaceAll(' ', '');
  if (t.contains('/')) {
    final p = t.split('/');
    final a = double.tryParse(p[0]);
    final b = p.length > 1 ? double.tryParse(p[1]) : null;
    if (a == null || b == null || b == 0) return 0;
    final v = a / b;
    // 四舍五入（远离 0），避免 -0.67 变成 0
    return v >= 0 ? (v + 0.5).floor() : (v - 0.5).ceil();
  }
  return int.tryParse(t) ?? 0;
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
  final s = normalizeParamText(raw).toLowerCase();
  if (s.isEmpty) return null;
  if (s.contains('off') || s == '关') {
    return const GrainParse(combined: GrainEffect.off);
  }

  final strong = s.contains('strong') || s.contains('强');
  final weak = s.contains('weak') || s.contains('弱');
  final large = s.contains('large') || s.contains('大');
  final small = s.contains('small') || s.contains('小');

  if (!strong && !weak) return null;

  // 只给了强度 —— 大小由用户决定（这正是「未决项」）
  if (!large && !small) {
    return GrainParse(strengthOnly: strong ? '强' : '弱');
  }

  if (strong) {
    return GrainParse(
      combined: large ? GrainEffect.strongLarge : GrainEffect.strongSmall,
    );
  }
  return GrainParse(
    combined: large ? GrainEffect.weakLarge : GrainEffect.weakSmall,
  );
}

/// 颗粒效果：完整描述 → [GrainEffect] 组合值；只给强度时返回 null。
int? parseGrain(String raw) => parseGrainDetailed(raw)?.combined;

/// 三态效果：`Off` / `Weak` / `Strong` → 0 / 1 / 2。
int? parseTriState(String raw) {
  final s = normalizeParamText(raw).toLowerCase();
  if (s.isEmpty) return null;
  if (s.contains('off') || s == '关') return 0;
  if (s.contains('weak') || s.contains('弱')) return 1;
  if (s.contains('strong') || s.contains('强')) return 2;
  if (s.contains('n/a')) return null;
  return null;
}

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
  final params = canonicalizeParams(rawParams);

  void ok(String label, String detail) =>
      mapped.add(MappedField(label, detail));
  void no(
    String label,
    String raw,
    String reason, {
    List<String> choices = const [],
  }) => unmapped.add(UnmappedField(label, raw, reason, choices: choices));

  for (final e in params.entries) {
    final key = e.key;
    final raw = e.value == null ? '' : '${e.value}';

    switch (key) {
      case 'Film Simulation':
        final r = parseFilmSimulation(raw);
        if (r == null) {
          no(key, raw, '无法识别的胶片模拟名');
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
                ? 'DR-Auto / 范围优先 走另一个寄存器，本版不映射'
                : '无法识别的动态范围',
          );
        } else {
          v.dynamicRange = dr;
          ok(key, '$raw → $dr');
        }

      case 'Highlight':
      case 'Shadow':
        final n = parseSignedNumber(raw);
        if (n == null) {
          no(key, raw, '不是数值');
        } else {
          if (key == 'Highlight') {
            v.highlightTone = n;
          } else {
            v.shadowTone = n;
          }
          ok(key, '$raw → $n');
        }

      case 'Color':
        final n = parseSignedNumber(raw);
        if (n == null) {
          no(key, raw, '不是数值');
        } else {
          v.color = n;
          ok(key, '$raw → $n');
        }

      case 'Sharpening':
      case 'Sharpness':
        final n = parseSignedNumber(raw);
        if (n == null) {
          no(key, raw, '不是数值');
        } else {
          v.sharpness = n;
          ok(key, '$raw → $n');
        }

      case 'Noise Reduction':
      case 'High ISO NR':
        final n = parseSignedNumber(raw);
        if (n == null) {
          no(key, raw, '不是数值');
        } else if (n < -4 || n > 4) {
          no(key, raw, '超出机身档位范围 -4…+4');
        } else {
          v.noiseReduction = n;
          ok(key, '$raw → $n');
        }

      case 'Clarity':
        final n = parseSignedNumber(raw);
        if (n == null) {
          no(key, raw, '不是数值');
        } else {
          v.clarity = n;
          ok(key, '$raw → $n');
        }

      case 'White Balance':
        final wb = parseWhiteBalance(raw);
        if (wb == null) {
          no(key, raw, '无法识别的白平衡写法');
        } else {
          v.whiteBalance = wb.mode;
          v.wbShiftR = wb.shiftR;
          v.wbShiftB = wb.shiftB;
          if (wb.colorTemp != null) v.wbColorTemp = wb.colorTemp!;
          ok(
            key,
            '$raw → 模式 0x${wb.mode.toRadixString(16).toUpperCase()}'
            '${wb.colorTemp != null ? " (${wb.colorTemp}K)" : ""}'
            ' 漂移 R${wb.shiftR >= 0 ? "+" : ""}${wb.shiftR}'
            ' B${wb.shiftB >= 0 ? "+" : ""}${wb.shiftB}',
          );
        }

      case 'Grain Effect':
      case 'Grain':
        final g = parseGrainDetailed(raw);
        if (g == null) {
          no(key, raw, '无法识别的颗粒描述');
        } else if (g.combined != null) {
          v.grainEffect = g.combined!;
          ok(key, '$raw → 0x${g.combined!.toRadixString(16).toUpperCase()}');
        } else {
          // 只给强度、没给大小 —— 属于「未决项」，让用户选而不是替用户猜
          no(
            key,
            raw,
            '原文只写了强度「${g.strengthOnly}」，未指定颗粒大小',
            choices: const ['小', '大'],
          );
        }

      case 'Color Chrome Effect':
      case 'Color Chrome Effect Blue':
      case 'Color Chrome FX Blue':
        final t = parseTriState(raw);
        if (t == null) {
          no(key, raw, '无法识别的档位（应为 Off/Weak/Strong）');
        } else if (key == 'Color Chrome Effect') {
          v.colorChrome = t;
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
      case 'Filters':
        no(key, raw, '滤镜不属于机身预设槽参数');

      default:
        no(key, raw, '未知参数键，未映射');
    }
  }

  return RecipeMappingResult(values: v, mapped: mapped, unmapped: unmapped);
}
