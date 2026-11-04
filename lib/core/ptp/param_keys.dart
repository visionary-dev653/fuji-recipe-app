/// 参数键归一：**中英键名**、**同一项的不同写法**、**复合键拆分**。
///
/// ## 为什么需要这一层
///
/// 配方数据有两个来源，键名体系完全不同：
/// - **静态库**（358 条，来源 Fuji X Weekly）：英文键
///   `"Film Simulation": "Classic Chrome"`
/// - **配方收录**（用户自己上传）：中文键
///   `"胶片模拟": "Classic Chrome"`
///
/// 而且收录数据是**手工填写**的，同一项存在多种写法（实测）：
/// ```
/// 彩色 FX 蓝色 ×20   彩色 FX蓝色 ×1   彩色FX蓝色 ×1
/// 高 ISO 降噪  ×11   高 iso 降噪  ×1
/// 色调曲线    ×21   色彩曲线     ×2
/// 高光 / 高光色调      阴影 / 阴影色调
/// ```
/// 不做归一，这些参数会被**静默丢弃** —— 实测：27 条收录配方一条都映射不出来。
///
/// ## 设计
///
/// 规范名统一用**静态库的英文键**，这样下游（`recipe_to_preset` / 详情页 /
/// 水印）全都不用改，只在入口做一次归一。
///
/// 别名表**有序**：越具体越靠前。例如 `色彩效果`（Color Chrome Effect）必须
/// 排在 `色彩`（Color）之前，否则会被后者的子串匹配抢走。
library;

import '../grain_menu.dart';

/// 规范参数名（沿用静态库的英文键，全项目一致）。
abstract final class ParamKeys {
  static const filmSimulation = 'Film Simulation';
  static const dynamicRange = 'Dynamic Range';
  static const dRangePriority = 'D Range Priority';
  static const highlight = 'Highlight';
  static const shadow = 'Shadow';
  static const color = 'Color';
  static const sharpness = 'Sharpness';
  static const noiseReduction = 'Noise Reduction';
  static const highIsoNr = 'High ISO NR';
  static const clarity = 'Clarity';
  static const grainEffect = 'Grain Effect';
  static const grainSize = 'Grain Size';
  static const colorChromeEffect = 'Color Chrome Effect';
  static const colorChromeBlue = 'Color Chrome Effect Blue';
  static const whiteBalance = 'White Balance';
  static const iso = 'ISO';
  static const exposureCompensation = 'Exposure Compensation';
  static const toning = 'Toning';
  static const monochromaticColor = 'Monochromatic Color';
  static const smoothSkinEffect = 'Smooth Skin Effect';
  static const lens = 'Lens';
  static const flash = 'Flash';
}

/// 别名 → 规范名。**顺序即优先级，第一命中者胜。**
///
/// 写这条表的依据是**实测的取值**，不是猜：例如 `色彩曲线` 的值是
/// `H-1，S0`（H=高光 S=阴影），与 `色调曲线` 的 `高光-1.5，阴影+1` 同义，
/// 故两者都走复合拆分。
const List<(String, String)> paramAliases = [
  // ── 必须先于「色彩」「彩色」判定 ──
  ('彩色 fx 蓝色', ParamKeys.colorChromeBlue),
  ('彩色 fx蓝色', ParamKeys.colorChromeBlue),
  ('彩色fx蓝色', ParamKeys.colorChromeBlue),
  ('彩色 fx蓝', ParamKeys.colorChromeBlue),
  ('色彩效果蓝', ParamKeys.colorChromeBlue),
  ('color chrome effect blue', ParamKeys.colorChromeBlue),
  ('color chrome fx blue', ParamKeys.colorChromeBlue),
  ('color chrome blue', ParamKeys.colorChromeBlue),
  // ── 必须先于「色彩」「彩色」判定 ──
  ('色彩效果', ParamKeys.colorChromeEffect),
  ('彩色效果', ParamKeys.colorChromeEffect),
  ('color chrome effect', ParamKeys.colorChromeEffect),
  ('color chrome', ParamKeys.colorChromeEffect),
  // ── 其余 ──
  ('胶片', ParamKeys.filmSimulation),
  ('film', ParamKeys.filmSimulation),
  ('动态范围优先级', ParamKeys.dRangePriority),
  ('动态范围优先', ParamKeys.dRangePriority),
  ('dynamic range priority', ParamKeys.dRangePriority),
  ('d-range priority', ParamKeys.dRangePriority),
  ('d范围优先级', ParamKeys.dRangePriority),
  ('d range priority', ParamKeys.dRangePriority),
  ('动态范围', ParamKeys.dynamicRange),
  ('dynamic range', ParamKeys.dynamicRange),
  // 尺寸必须先匹配，不能被宽泛的颗粒/Grain别名吞成粗糙度。
  ('颗粒尺寸', ParamKeys.grainSize),
  ('颗粒大小', ParamKeys.grainSize),
  ('grain size', ParamKeys.grainSize),
  ('粗糙度', ParamKeys.grainEffect),
  ('roughness', ParamKeys.grainEffect),
  ('颗粒', ParamKeys.grainEffect),
  ('grain', ParamKeys.grainEffect),
  ('光滑皮肤', ParamKeys.smoothSkinEffect),
  ('smooth skin', ParamKeys.smoothSkinEffect),
  ('清晰度', ParamKeys.clarity),
  ('clarity', ParamKeys.clarity),
  ('锐度', ParamKeys.sharpness),
  ('锐化', ParamKeys.sharpness),
  ('sharp', ParamKeys.sharpness),
  ('高 iso 降噪', ParamKeys.highIsoNr),
  ('高iso降噪', ParamKeys.highIsoNr),
  ('高 iso降噪', ParamKeys.highIsoNr),
  ('高iso 降噪', ParamKeys.highIsoNr),
  ('high iso nr', ParamKeys.highIsoNr),
  ('high iso', ParamKeys.highIsoNr),
  ('降噪', ParamKeys.noiseReduction),
  ('noise reduction', ParamKeys.noiseReduction),
  ('白平衡偏移', ParamKeys.whiteBalance),
  ('白平衡', ParamKeys.whiteBalance),
  ('white balance', ParamKeys.whiteBalance),
  ('色彩偏移', ParamKeys.whiteBalance),
  ('色调曲线', ParamKeys.highlight), // 复合键，由 canonicalizeParams 拆分
  ('色彩曲线', ParamKeys.highlight), // 同上
  ('高光色调', ParamKeys.highlight),
  ('高光', ParamKeys.highlight),
  ('highlight', ParamKeys.highlight),
  ('阴影色调', ParamKeys.shadow),
  ('阴影', ParamKeys.shadow),
  ('shadow', ParamKeys.shadow),
  ('曝光补偿', ParamKeys.exposureCompensation),
  ('曝光', ParamKeys.exposureCompensation),
  ('exposure compensation', ParamKeys.exposureCompensation),
  ('调色', ParamKeys.toning),
  ('toning', ParamKeys.toning),
  ('单色', ParamKeys.monochromaticColor),
  ('monochromatic', ParamKeys.monochromaticColor),
  ('镜头', ParamKeys.lens),
  ('lens', ParamKeys.lens),
  ('闪光灯', ParamKeys.flash),
  ('滤镜', ParamKeys.flash),
  ('flash', ParamKeys.flash),
  ('iso', ParamKeys.iso),
  ('感光度', ParamKeys.iso),
  // ⚠️ 「色彩」「彩色」（Color）必须排在最后：它是很多键的子串
  ('色彩', ParamKeys.color),
  ('颜色', ParamKeys.color),
  ('color', ParamKeys.color),
];

/// 复合键：一个键里同时写了高光与阴影，需要拆成两项。
///
/// 实测两种写法：
/// - `色调曲线`：`高光-1.5，阴影+1` / `高光-2，阴影-2`
/// - `色彩曲线`：`H-1，S0` / `H-1 S-2`
const List<String> compositeCurveKeys = ['色调曲线', '色彩曲线'];

/// 把记录里的参数键归一成规范名；认不出返回 null。
String? canonicalParamKey(String raw) {
  final k = raw.trim().toLowerCase();
  if (k.isEmpty) return null;
  for (final (alias, canonical) in paramAliases) {
    if (k.contains(alias)) return canonical;
  }
  return null;
}

/// 只识别明确的范围优先级选项；不把普通DR或条件原文改成另一个值。
String? dRangePriorityOption(Object? raw) {
  if (raw is! String) return null;
  final text = raw.trim();
  final match = RegExp(
    r'^(?:D-?\s*Range\s+Priority(?:\s*\(DR-P\))?|DR-P)\s+(Auto|Weak|Strong|自动|弱|强)$',
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) return null;
  return switch (match[1]!.toLowerCase()) {
    'auto' || '自动' => 'Auto',
    'weak' || '弱' => 'Weak',
    'strong' || '强' => 'Strong',
    _ => null,
  };
}

/// 复合键拆分：`高光-1.5，阴影+1` → `{Highlight: '-1.5', Shadow: '+1'}`。
///
/// 认不出高光/阴影任一侧时返回 null（**不猜**：宁可整条不映射，
/// 也不要把「阴影」的值错填到「高光」上）。
Map<String, Object?>? splitCompositeCurve(String value) {
  final v = value.trim();
  if (v.isEmpty) return null;

  // 中文写法：高光-1.5 / 阴影+1（分隔符可能是 ，,、 或空格）
  String? byLabel(String label) {
    final m = RegExp('$label\\s*([+-]?\\d+(?:\\.\\d+)?(?:\\s*/\\s*\\d+)?)')
        .firstMatch(v);
    return m?[1];
  }

  // 英文缩写写法：H-1 / S0
  String? byAbbrev(String letter) {
    final m = RegExp(
      '(?:^|[\\s,，、])$letter\\s*([+-]?\\d+(?:\\.\\d+)?(?:\\s*/\\s*\\d+)?)',
      caseSensitive: false,
    ).firstMatch(v);
    return m?[1];
  }

  final hi = byLabel('高光') ?? byAbbrev('H');
  final sh = byLabel('阴影') ?? byAbbrev('S');
  if (hi == null || sh == null) return null;

  return {ParamKeys.highlight: hi, ParamKeys.shadow: sh};
}

/// 把一条记录的参数表归一成「规范名 → 原值」。
///
/// 复合键会被拆成两项；认不出的键保留原样（交给下游报「未能映射」，
/// 而不是在这里静默丢掉 —— 用户有权知道哪个参数没被采纳）。
Map<String, Object?> canonicalizeParams(Map<String, Object?> raw) {
  final out = <String, Object?>{};
  final grains = raw.entries
      .where((e) => canonicalParamKey(e.key) == ParamKeys.grainEffect)
      .toList();
  final sizes = raw.entries
      .where((e) => canonicalParamKey(e.key) == ParamKeys.grainSize)
      .toList();
  final conflictingGrains =
      grains.length > 1 && grains.map((e) => '${e.value}').toSet().length > 1;
  String? combinedGrain;
  if (grains.length == 1 && sizes.length == 1) {
    final grain = parseGrainMenu('${grains.single.value ?? ''}');
    final size = switch ('${sizes.single.value ?? ''}'.trim().toLowerCase()) {
      'small' || '小' => GrainSize.small,
      'large' || '大' => GrainSize.large,
      _ => null,
    };
    if (grain != null && size != null) {
      if (grain.strength == GrainStrength.off) {
        combinedGrain = 'Off';
      } else if (grain.size == null || grain.size == size) {
        combinedGrain = GrainMenuSetting(
          strength: grain.strength,
          size: size,
        ).canonicalValue;
      }
    }
  }
  bool isWbShiftKey(String key) =>
      key.contains('白平衡偏移') || key.contains('色彩偏移');
  final wbModes = raw.entries.where(
    (e) =>
        !isWbShiftKey(e.key) &&
        canonicalParamKey(e.key) == ParamKeys.whiteBalance,
  );
  final wbShifts = raw.entries.where((e) => isWbShiftKey(e.key));
  final wbMode = wbModes.firstOrNull;
  final wbShift = wbShifts.firstOrNull;
  // 云端有「白平衡：自动」与「色彩偏移：R-2，B+3」分开的真实记录。
  // 先合并再归一，避免两个键归成 White Balance 后后者被 putIfAbsent 吞掉。
  final canMergeWb =
      wbMode != null &&
      wbShift != null &&
      wbShifts.length == 1 &&
      !RegExp(
        r'(?:[RB]\s*[:：]?\s*[+-]?\d|[+-]?\d\s*[RB]\b|Red|Blue)',
        caseSensitive: false,
      ).hasMatch('${wbMode.value}');
  for (final e in raw.entries) {
    final key = e.key;
    final grainKey = canonicalParamKey(key);
    if (conflictingGrains && grainKey == ParamKeys.grainEffect) {
      out[key] = e.value;
      continue;
    }
    if (combinedGrain != null) {
      if (grainKey == ParamKeys.grainSize) continue;
      if (grainKey == ParamKeys.grainEffect) {
        out[ParamKeys.grainEffect] = combinedGrain;
        continue;
      }
    }
    if (isWbShiftKey(key) && wbMode != null) {
      if (!canMergeWb) out.putIfAbsent(key, () => e.value);
      continue;
    }
    if (canMergeWb && key == wbMode.key) {
      out[ParamKeys.whiteBalance] = '${e.value}，${wbShift.value}';
      continue;
    }
    final isComposite = compositeCurveKeys.any((c) => key.contains(c));
    if (isComposite && e.value is String) {
      final split = splitCompositeCurve(e.value! as String);
      if (split != null) {
        // 后写的不要覆盖先写的（防御重复键）
        for (final s in split.entries) {
          out.putIfAbsent(s.key, () => s.value);
        }
        continue;
      }
    }
    final canonical =
        grainKey == ParamKeys.dynamicRange &&
            dRangePriorityOption(e.value) != null
        ? ParamKeys.dRangePriority
        : grainKey;
    if (canonical == null) {
      out.putIfAbsent(key, () => e.value); // 保留原名，下游会报未映射
    } else {
      out.putIfAbsent(canonical, () => e.value);
    }
  }
  return out;
}

/// 取参数值：按片段在键名里找（源实现 `pickParam` 的同名同义做法）。
///
/// 小程序 `curated-pool.js` 用 `pickParam(params, ['胶片','film'])` ——
/// 中英键名都可命中，本函数保留这个语义。
String pickParam(Map<String, Object?> params, List<String> tokens) {
  for (final key in params.keys) {
    final norm = key.toLowerCase();
    for (final t in tokens) {
      if (norm.contains(t.toLowerCase())) {
        return '${params[key] ?? ''}'.trim();
      }
    }
  }
  return '';
}
