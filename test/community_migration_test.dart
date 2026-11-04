import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/community/recipe_definition.dart';

void main() {
  test('全库387条旁路转换保留所有原文，不给111条缺尺寸记录默认补小', () {
    var total = 0, missingSize = 0, unresolvedFilm = 0;
    final ids = <String>{};
    for (final name in ['recipes', 'curated-recipes']) {
      final file = File('assets/data/$name.json');
      final before = file.readAsStringSync();
      for (final r in (jsonDecode(before) as Map)['recipes'] as List) {
        total++;
        expect(ids.add(r['id'] as String), isTrue);
        final raw = Map<String, String>.from(r['params'] as Map);
        final d = RecipeDefinition.fromLegacy(raw);
        expect(d.rawParams, raw);
        expect(RecipeDefinition.fromJson(d.toJson()).rawParams, raw);
        final grain = raw['Grain Effect'] ?? raw['Grain'] ?? raw['颗粒效果'];
        if ({'Weak', 'Strong', '弱'}.contains(grain)) {
          missingSize++;
          expect(d.fields['grainSize']!.state, ParameterState.unknown);
        }
        if (d.value('filmSimulation') == null) unresolvedFilm++;
      }
      expect(file.readAsStringSync(), before);
    }
    expect(total, 387);
    expect(missingSize, 111);
    expect(unresolvedFilm, 25);
  });
}
