/// 社区配方的事实层。未知、条件原文与冲突不参与相机默认值补全。
library;

import '../grain_menu.dart';
import '../ptp/fuji_enums.dart';
import '../ptp/param_keys.dart';
import '../ptp/recipe_to_preset.dart';

enum ParameterState { known, unknown, notApplicable, unresolved, conflict }

class ParameterValue {
  const ParameterValue.known(this.value, {this.source = 'author'})
    : state = ParameterState.known;
  const ParameterValue.unknown()
    : state = ParameterState.unknown,
      value = null,
      source = 'unspecified';
  const ParameterValue(this.state, this.value, {this.source = 'original'});
  final ParameterState state;
  final Object? value;
  final String source;
  Map<String, dynamic> toJson() => {
    'state': state.name,
    'value': value,
    'source': source,
  };
  factory ParameterValue.fromJson(Map<String, dynamic> j) => ParameterValue(
    ParameterState.values.byName(j['state'] as String),
    j['value'],
    source: j['source'] as String? ?? 'original',
  );
}

class ParameterSpec {
  const ParameterSpec(
    this.id,
    this.label,
    this.group, {
    this.options = const {},
    this.min,
    this.max,
    this.step = 1,
    this.core = true,
  });
  final String id, label, group;
  final Map<String, String> options;
  final num? min, max;
  final num step;
  final bool core;
  bool accepts(Object? v) {
    if (options.isNotEmpty) return v is String && options.containsKey(v);
    return v is num &&
        v.isFinite &&
        min != null &&
        max != null &&
        v >= min! &&
        v <= max! &&
        (((v - min!) / step) - ((v - min!) / step).round()).abs() < 0.000001;
  }

  List<Object> get values => options.isNotEmpty
      ? options.keys.toList()
      : List.generate(
          ((max! - min!) / step).round() + 1,
          (i) => min! + i * step,
        );
  String display(Object? v) =>
      options[v] ??
      (v is num && v == v.roundToDouble() ? v.toInt().toString() : '$v');
}

const triState = {'off': '关', 'weak': '弱', 'strong': '强'};
const filmOptions = {
  'provia': 'PROVIA / 标准',
  'velvia': 'Velvia / 鲜艳',
  'astia': 'ASTIA / 柔和',
  'classicChrome': 'CLASSIC CHROME',
  'proNegHi': 'PRO Neg. Hi',
  'proNegStd': 'PRO Neg. Std',
  'eterna': 'ETERNA / 影院',
  'classicNeg': 'CLASSIC Neg.',
  'eternaBleach': 'ETERNA BLEACH BYPASS',
  'nostalgicNeg': 'NOSTALGIC Neg.',
  'realaAce': 'REALA ACE',
  'acros': 'ACROS',
  'acrosYe': 'ACROS + Ye',
  'acrosR': 'ACROS + R',
  'acrosG': 'ACROS + G',
  'monochrome': '黑白',
  'monochromeYe': '黑白 + Ye',
  'monochromeR': '黑白 + R',
  'monochromeG': '黑白 + G',
  'sepia': '棕褐色',
};
const filmIds = {
  FilmSim.provia: 'provia',
  FilmSim.velvia: 'velvia',
  FilmSim.astia: 'astia',
  FilmSim.classicChrome: 'classicChrome',
  FilmSim.proNegHi: 'proNegHi',
  FilmSim.proNegStd: 'proNegStd',
  FilmSim.eterna: 'eterna',
  FilmSim.classicNeg: 'classicNeg',
  FilmSim.eternaBleach: 'eternaBleach',
  FilmSim.nostalgicNeg: 'nostalgicNeg',
  FilmSim.realaAce: 'realaAce',
  FilmSim.acros: 'acros',
  FilmSim.acrosYe: 'acrosYe',
  FilmSim.acrosR: 'acrosR',
  FilmSim.acrosG: 'acrosG',
  FilmSim.monochrome: 'monochrome',
  FilmSim.monochromeYe: 'monochromeYe',
  FilmSim.monochromeR: 'monochromeR',
  FilmSim.monochromeG: 'monochromeG',
  FilmSim.sepia: 'sepia',
};
const wbOptions = {
  'auto': '自动',
  'whitePriority': '自动 · 白色优先',
  'ambiencePriority': '自动 · 氛围优先',
  'daylight': '日光',
  'shade': '阴天',
  'fluorescent1': '荧光灯 1',
  'fluorescent2': '荧光灯 2',
  'fluorescent3': '荧光灯 3',
  'incandescent': '白炽灯',
  'underwater': '水下',
  'kelvin': '色温',
  'custom': '自定义测量（需说明）',
};
const wbIds = {
  WbMode.auto: 'auto',
  WbMode.whitePriority: 'whitePriority',
  WbMode.ambiencePriority: 'ambiencePriority',
  WbMode.daylight: 'daylight',
  WbMode.shade: 'shade',
  WbMode.fluorescent1: 'fluorescent1',
  WbMode.fluorescent2: 'fluorescent2',
  WbMode.fluorescent3: 'fluorescent3',
  WbMode.incandescent: 'incandescent',
  WbMode.underwater: 'underwater',
  WbMode.colorTemp: 'kelvin',
};

class CameraProfile {
  const CameraProfile(this.id, {required this.modern, required this.sourceUrl});
  final String id, sourceUrl;
  final bool modern;
  // 仅开放已经核对的菜单；没有按传感器代际批量推断其他机型。
  static const all = [
    CameraProfile(
      'X100VI',
      modern: true,
      sourceUrl: 'https://fujifilm-dsc.com/en-int/manual/x100vi/menu_shooting/image_quality_setting/',
    ),
    CameraProfile(
      'X-T3',
      modern: false,
      sourceUrl: 'https://fujifilm-dsc.com/en-int/manual/x-t3/menu_shooting/image_quality_setting/index.html',
    ),
  ];
  static CameraProfile? byId(String id) =>
      all.where((p) => p.id == id).firstOrNull;
  bool supports(String id) => specs.any((s) => s.id == id);
  ParameterSpec? spec(String id) => specs.where((s) => s.id == id).firstOrNull;
  List<ParameterSpec> get specs => [
    ParameterSpec(
      'filmSimulation',
      '胶片模拟',
      '基础色彩',
      options: {
        for (final e in filmOptions.entries)
          if (modern ||
              !{
                'classicNeg',
                'eternaBleach',
                'nostalgicNeg',
                'realaAce',
              }.contains(e.key))
            e.key: e.value,
      },
    ),
    ParameterSpec(
      'wbMode',
      '白平衡模式',
      '基础色彩',
      options: {
        for (final e in wbOptions.entries)
          if (modern || !{'whitePriority', 'ambiencePriority'}.contains(e.key))
            e.key: e.value,
      },
    ),
    const ParameterSpec(
      'kelvin',
      '色温 K',
      '基础色彩',
      min: 2500,
      max: 10000,
      step: 10,
    ),
    const ParameterSpec('wbR', '白平衡 R 偏移', '基础色彩', min: -9, max: 9),
    const ParameterSpec('wbB', '白平衡 B 偏移', '基础色彩', min: -9, max: 9),
    const ParameterSpec(
      'dynamicRange',
      '动态范围',
      '明暗',
      options: {'auto': '自动', '100': 'DR100', '200': 'DR200', '400': 'DR400'},
    ),
    const ParameterSpec(
      'drPriority',
      'D 范围优先级',
      '明暗',
      options: {'off': '关', 'auto': '自动', 'weak': '弱', 'strong': '强'},
    ),
    ParameterSpec(
      'highlight',
      '高光',
      '明暗',
      min: -2,
      max: 4,
      step: modern ? 0.5 : 1,
    ),
    ParameterSpec(
      'shadow',
      '阴影',
      '明暗',
      min: -2,
      max: 4,
      step: modern ? 0.5 : 1,
    ),
    const ParameterSpec('color', '色彩', '基础色彩', min: -4, max: 4),
    const ParameterSpec('sharpness', '锐度', '质感', min: -4, max: 4),
    const ParameterSpec('noiseReduction', '高 ISO 降噪', '质感', min: -4, max: 4),
    if (modern) const ParameterSpec('clarity', '清晰度', '质感', min: -5, max: 5),
    const ParameterSpec('grainStrength', '颗粒强度', '质感', options: triState),
    if (modern)
      const ParameterSpec(
        'grainSize',
        '颗粒尺寸',
        '质感',
        options: {'small': '小', 'large': '大'},
      ),
    const ParameterSpec('colorChrome', '彩色效果', '基础色彩', options: triState),
    if (modern)
      const ParameterSpec(
        'colorChromeBlue',
        '彩色 FX 蓝色',
        '基础色彩',
        options: triState,
      ),
    if (!modern)
      const ParameterSpec(
        'monoWarm',
        '黑白暖冷',
        '其他',
        min: -9,
        max: 9,
        core: false,
      ),
    if (modern)
      const ParameterSpec(
        'smoothSkin',
        '光滑皮肤效果',
        '其他',
        options: triState,
        core: false,
      ),
    const ParameterSpec(
      'longExposureNr',
      '长曝光降噪',
      '其他',
      options: {'off': '关', 'on': '开'},
      core: false,
    ),
    const ParameterSpec(
      'colorSpace',
      '色彩空间',
      '其他',
      options: {'srgb': 'sRGB', 'adobeRgb': 'Adobe RGB'},
      core: false,
    ),
    if (modern)
      const ParameterSpec(
        'format',
        '照片格式',
        '其他',
        options: {'jpeg': 'JPEG', 'heif': 'HEIF'},
        core: false,
      ),
  ];
}

class RecipeValidation {
  const RecipeValidation(this.errors, this.missing, this.warnings);
  final Map<String, String> errors;
  final List<String> missing, warnings;
  bool get complete => errors.isEmpty && missing.isEmpty;
}

class RecipeDefinition {
  RecipeDefinition({
    this.cameraModel = '',
    this.firmware = '',
    Map<String, ParameterValue>? fields,
    Map<String, String>? rawParams,
  }) : fields = Map.of(fields ?? {}),
       rawParams = Map.unmodifiable(rawParams ?? {});
  String cameraModel, firmware;
  final Map<String, ParameterValue> fields;
  final Map<String, String> rawParams;
  Object? value(String key) =>
      fields[key]?.state == ParameterState.known ? fields[key]!.value : null;
  Set<String> get inactiveFields => {
    if (value('grainStrength') == 'off') 'grainSize',
    if (value('wbMode') != 'kelvin') 'kelvin',
    if (value('drPriority') != null && value('drPriority') != 'off') ...[
      'dynamicRange',
      'highlight',
      'shadow',
    ],
    if ('${value('filmSimulation')}'.startsWith('acros') ||
        '${value('filmSimulation')}'.startsWith('monochrome') ||
        value('filmSimulation') == 'sepia')
      'color'
    else ...[
      'monoWarm',
      'monoGreen',
    ],
    if (value('format') == 'heif') ...['clarity', 'colorSpace'],
  };
  RecipeValidation validate() {
    final p = CameraProfile.byId(cameraModel);
    final errors = <String, String>{};
    final missing = <String>[];
    final warnings = <String>[];
    if (p == null) errors['cameraModel'] = '此机型的菜单尚待核对，请先保存草稿';
    if (p != null) {
      for (final e in fields.entries) {
        if (e.value.state == ParameterState.unresolved ||
            e.value.state == ParameterState.conflict) {
          errors[e.key] =
              '${p.spec(e.key)?.label ?? e.key}原文有备选值或冲突，请重新选择或明确留空';
          continue;
        }
        if (e.value.state != ParameterState.known ||
            inactiveFields.contains(e.key)) {
          continue;
        }
        final spec = p.spec(e.key);
        if (spec == null) {
          errors[e.key] = '当前机型不支持此项，原值已保留，请确认清除或切回机型';
        } else if (!spec.accepts(e.value.value)) {
          errors[e.key] = '${spec.label}超出当前机型允许值或步长';
        }
      }
      for (final s in p.specs.where(
        (s) => s.core && !inactiveFields.contains(s.id),
      )) {
        if (fields[s.id]?.state != ParameterState.known) missing.add(s.id);
      }
    }
    if (value('wbMode') == 'custom') warnings.add('自定义白平衡依赖机身实测，请在说明中填写测量条件');
    if (value('drPriority') != null && value('drPriority') != 'off') {
      warnings.add('D 范围优先级已开启，动态范围与高光/阴影由相机自动控制');
    }
    return RecipeValidation(errors, missing, warnings);
  }

  Map<String, dynamic> toJson() => {
    'schemaVersion': 1,
    'cameraModel': cameraModel,
    'firmware': firmware,
    'fields': fields.map((k, v) => MapEntry(k, v.toJson())),
    'rawParams': rawParams,
  };
  factory RecipeDefinition.fromJson(Map<String, dynamic> j) => RecipeDefinition(
    cameraModel: j['cameraModel'] as String? ?? '',
    firmware: j['firmware'] as String? ?? '',
    fields: (j['fields'] as Map? ?? {}).map(
      (k, v) => MapEntry(
        '$k',
        ParameterValue.fromJson(Map<String, dynamic>.from(v as Map)),
      ),
    ),
    rawParams: Map<String, String>.from(j['rawParams'] as Map? ?? {}),
  );

  factory RecipeDefinition.fromLegacy(
    Map<String, String> raw, {
    String cameraModel = '',
  }) {
    final f = <String, ParameterValue>{};
    void known(String k, Object? v) {
      if (v != null) f[k] = ParameterValue.known(v, source: 'original');
    }

    final params = canonicalizeParams(raw);
    final conflictKeys = <String>{};
    final seen = <String, String>{};
    for (final e in raw.entries) {
      final key = canonicalParamKey(e.key);
      if (key == null ||
          e.key.contains('偏移') ||
          compositeCurveKeys.contains(e.key)) {
        continue;
      }
      if (seen.containsKey(key) && seen[key] != e.value) conflictKeys.add(key);
      seen[key] = e.value;
    }
    const numeric = {
      'Highlight': 'highlight',
      'Shadow': 'shadow',
      'Color': 'color',
      'Sharpness': 'sharpness',
      'Noise Reduction': 'noiseReduction',
      'High ISO NR': 'noiseReduction',
      'Clarity': 'clarity',
    };
    const tri = {
      'Color Chrome Effect': 'colorChrome',
      'Color Chrome Effect Blue': 'colorChromeBlue',
      'Smooth Skin Effect': 'smoothSkin',
      'D Range Priority': 'drPriority',
    };
    for (final e in params.entries) {
      final text = '${e.value ?? ''}';
      if (e.key == ParamKeys.filmSimulation) {
        known('filmSimulation', filmIds[parseFilmSimulation(text)?.$1]);
        f.putIfAbsent(
          'filmSimulation',
          () => ParameterValue(ParameterState.unresolved, text),
        );
      } else if (e.key == ParamKeys.whiteBalance) {
        final wb = parseWhiteBalance(text);
        if (wb == null) {
          f['wbMode'] = ParameterValue(ParameterState.unresolved, text);
        } else {
          known('wbMode', wbIds[wb.mode]);
          if (wb.hasShiftR) known('wbR', wb.shiftR);
          if (wb.hasShiftB) known('wbB', wb.shiftB);
          known('kelvin', wb.colorTemp);
        }
      } else if (e.key == ParamKeys.grainEffect) {
        final g = parseGrainMenu(text);
        if (g == null) {
          f['grainStrength'] = ParameterValue(ParameterState.unresolved, text);
        } else {
          known('grainStrength', g.strength.name);
          known('grainSize', g.size?.name);
        }
      } else if (numeric.containsKey(e.key)) {
        final k = numeric[e.key]!;
        if (conflictKeys.contains(e.key) ||
            (f.containsKey(k) && f[k]!.value != parseSignedNumber(text))) {
          f[k] = ParameterValue(ParameterState.conflict, text);
        } else {
          final n = parseSignedNumber(text);
          f[k] = n == null
              ? ParameterValue(ParameterState.unresolved, text)
              : ParameterValue.known(n, source: 'original');
        }
      } else if (e.key == ParamKeys.dynamicRange) {
        final dr = parseDynamicRange(text);
        known(
          'dynamicRange',
          {'auto', '自动'}.contains(text.trim().toLowerCase())
              ? 'auto'
              : dr == null
              ? null
              : switch (dr) {
                  0 => 'auto',
                  1 => '100',
                  2 => '200',
                  3 => '400',
                  _ => null,
                },
        );
        f.putIfAbsent(
          'dynamicRange',
          () => ParameterValue(ParameterState.unresolved, text),
        );
      } else if (tri.containsKey(e.key)) {
        final t = parseTriState(text);
        known(
          tri[e.key]!,
          t == null
              ? null
              : switch (t) {
                  0 => 'off',
                  1 => 'weak',
                  2 => 'strong',
                  _ => null,
                },
        );
        f.putIfAbsent(
          tri[e.key]!,
          () => ParameterValue(ParameterState.unresolved, text),
        );
      }
    }
    const targets = {
      'Film Simulation': ['filmSimulation'],
      'White Balance': ['wbMode', 'wbR', 'wbB', 'kelvin'],
      'Grain Effect': ['grainStrength', 'grainSize'],
      'Color Chrome Effect': ['colorChrome'],
      'Color Chrome Effect Blue': ['colorChromeBlue'],
      'D Range Priority': ['drPriority'],
      'Dynamic Range': ['dynamicRange'],
    };
    for (final key in conflictKeys) {
      for (final target in targets[key] ?? <String>[]) {
        f[target] = ParameterValue(
          ParameterState.conflict,
          raw.entries
              .where((e) => canonicalParamKey(e.key) == key)
              .map((e) => e.value)
              .toList(),
        );
      }
    }
    for (final key in ['wbMode', 'wbR', 'wbB', 'grainStrength', 'grainSize']) {
      f.putIfAbsent(key, () => const ParameterValue.unknown());
    }
    return RecipeDefinition(
      cameraModel: cameraModel,
      fields: f,
      rawParams: raw,
    );
  }
}
