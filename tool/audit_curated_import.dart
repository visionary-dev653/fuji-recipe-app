/// 生成真实收录数据的 PTP 转换清单；仅写本地报告，不连接或写入相机。
library;

import 'dart:convert';
import 'dart:io';

import 'package:film_recipe_advisor/core/models.dart';
import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';
import 'package:film_recipe_advisor/core/ptp/prop_codec.dart';
import 'package:film_recipe_advisor/core/ptp/recipe_name.dart';
import 'package:film_recipe_advisor/core/ptp/recipe_to_preset.dart';

void main(List<String> args) {
  final source = jsonDecode(
    File('assets/data/curated-recipes.json').readAsStringSync(),
  ) as Map;
  final rows = <Map<String, Object?>>[];
  for (final raw in source['recipes'] as List) {
    final recipe = Recipe.fromJson(Map<String, dynamic>.from(raw as Map));
    final mapping = mapRecipeParamsToPreset(recipe.params);
    final name = cameraPresetName(recipe);
    rows.add({
      'id': recipe.id,
      'titleZh': recipe.titleZh,
      'cameraName': name,
      'namePtpHex': _hex(packPTPString(name)),
      'hasFilmSimulation': mapping.hasFilmSimulation,
      'presetProps': {
        for (final p in translateUIToPresetProps(mapping.values))
          if (mapping.affectedPropIds.contains(p.id))
            '0x${p.id.toRadixString(16).toUpperCase()}': _hex(p.bytes),
      },
      'mapped': [
        for (final m in mapping.mapped) {'label': m.label, 'detail': m.detail},
      ],
      'unmapped': [
        for (final u in mapping.unmapped)
          {
            'label': u.label,
            'rawValue': u.rawValue,
            'reason': u.reason,
            'choices': u.choices,
          },
      ],
    });
  }
  final output = args.isEmpty
      ? 'docs/evidence/收录相机转换-20261018.json'
      : args.single;
  File(output).writeAsStringSync(
    '${const JsonEncoder.withIndent(' ').convert({'source': source['meta']['source'], 'count': rows.length, 'note': 'PTP 寄存器候选值，非可直接载入的预设文件；实际传输依机身备份取差异，仅写明确参数。未映射项不写入。离线转换不代表真机验证。', 'recipes': rows})}\n',
  );
  stdout.writeln(
    '已生成 $output：${rows.length} 条，${rows.where((r) => r['hasFilmSimulation'] == true).length} 条识别到胶片模拟',
  );
}

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
