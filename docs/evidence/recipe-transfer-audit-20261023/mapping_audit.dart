// 离线统计当前资产经生产映射器转换后的缺口；不是相机兼容性结论。
import 'dart:convert';
import 'dart:io';

import 'package:film_recipe_advisor/core/ptp/recipe_to_preset.dart';

void main() {
  const core = {
    'Dynamic Range',
    'Highlight',
    'Shadow',
    'Color',
    'Sharpening',
    'Sharpness',
    'Noise Reduction',
    'High ISO NR',
    'Clarity',
    'White Balance',
    'Grain Effect',
    'Grain',
    'Grain Size',
    'Color Chrome Effect',
    'Color Chrome Effect Blue',
    'Color Chrome FX Blue',
    'D Range Priority',
    'Toning',
    'Monochromatic Color',
  };
  final examples = <Map<String, Object?>>[];
  final labelCounts = <String, int>{};
  var total = 0;
  var missingFilm = 0;
  var unresolvedWithFilm = 0;
  for (final name in ['recipes.json', 'curated-recipes.json']) {
    final decoded =
        jsonDecode(File('assets/data/$name').readAsStringSync()) as Map;
    for (final raw in decoded['recipes'] as List) {
      final recipe = raw as Map;
      final mapping = mapRecipeParamsToPreset(
        Map<String, Object?>.from(recipe['params'] as Map),
      );
      total++;
      if (!mapping.hasFilmSimulation) missingFilm++;
      final gaps = mapping.unmapped
          .where((f) => core.contains(f.label))
          .toList();
      for (final field in gaps) {
        labelCounts.update(field.label, (v) => v + 1, ifAbsent: () => 1);
      }
      if (mapping.hasFilmSimulation && gaps.isNotEmpty) {
        unresolvedWithFilm++;
        examples.add({
          'id': recipe['id'],
          'titleZh': recipe['titleZh'],
          'gaps': [
            for (final f in gaps)
              {'label': f.label, 'raw': f.rawValue, 'reason': f.reason},
          ],
        });
      }
    }
  }
  stdout.writeln(
    const JsonEncoder.withIndent('  ').convert({
      'total': total,
      'withoutUniqueFilmSimulation': missingFilm,
      'hasFilmSimulationButUnresolvedCoreParameters': unresolvedWithFilm,
      'unresolvedFieldCountsAllRecipes': labelCounts,
      'affectedRecipes': examples,
    }),
  );
}
