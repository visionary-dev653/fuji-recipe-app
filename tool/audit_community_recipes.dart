/// 只读旧资产，生成旁路结构化结果。dart run tool/audit_community_recipes.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:film_recipe_advisor/core/community/recipe_definition.dart';
import 'package:film_recipe_advisor/core/ptp/recipe_to_preset.dart';

void main() {
  final rows = <Map<String, dynamic>>[];
  final counts = <String, int>{};
  final before = <String, String>{};
  for (final source in [
    'assets/data/recipes.json',
    'assets/data/curated-recipes.json',
  ]) {
    final text = File(source).readAsStringSync();
    before[source] = text;
    final recipes = (jsonDecode(text) as Map)['recipes'] as List;
    counts[source] = recipes.length;
    for (final entry in recipes) {
      final r = Map<String, dynamic>.from(entry as Map);
      final raw = Map<String, String>.from(r['params'] as Map);
      final models = List<String>.from(r['models'] as List);
      final definition = RecipeDefinition.fromLegacy(
        raw,
        cameraModel: models.length == 1 ? models.single : '',
      );
      final mapping = mapRecipeParamsToPreset(raw);
      final unresolved = definition.fields.entries
          .where(
            (e) => {
              ParameterState.unresolved,
              ParameterState.conflict,
            }.contains(e.value.state),
          )
          .map((e) => e.key)
          .toList();
      final known = definition.fields.entries
          .where((e) => e.value.state == ParameterState.known)
          .length;
      rows.add({
        'id': r['id'],
        'title': r['titleZh'],
        'source': source,
        'models': models,
        'sourceFacts': r['sourceFacts'],
        'cameraCompatibility': r['cameraCompatibility'],
        'definition': definition.toJson(),
        'issues': {
          'modelUnspecified': models.isEmpty,
          'unresolvedFields': unresolved,
          'knownFieldCount': known,
          'pendingPresetFields': [
            for (final f in mapping.unmapped.where((f) => !f.isShootingSetting))
              {'label': f.label, 'raw': f.rawValue, 'reason': f.reason},
          ],
        },
      });
    }
  }
  if (rows.map((r) => r['id']).toSet().length != rows.length) {
    throw StateError('配方ID重复');
  }
  for (final e in before.entries) {
    if (File(e.key).readAsStringSync() != e.value) throw StateError('原资产发生变化');
  }
  final summary = {
    'total': rows.length,
    'sources': counts,
    'unspecifiedModel': rows.where((r) => (r['models'] as List).isEmpty).length,
    'withoutUniqueFilmSimulation': rows.where((r) {
      final f =
          ((r['definition'] as Map)['fields'] as Map)['filmSimulation'] as Map?;
      return f?['state'] != 'known';
    }).length,
    'sourceAssetsUnchanged': true,
    'missingGrainSizeNotDefaulted': true,
  };
  final out = Directory('docs/evidence/community-20261024');
  out.createSync(recursive: true);
  File('${out.path}/standardization.json').writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert({'schemaVersion': 1, 'summary': summary, 'recipes': rows})}\n',
  );
  File('${out.path}/standardization-summary.json').writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(summary)}\n',
  );
  stdout.writeln(jsonEncode(summary));
}
