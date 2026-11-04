/// 全库菜单/协议候选审计：只读资产，仅写本地 inventory.json / inventory.md。
/// 运行：flutter test tool/audit_camera_menu.dart --reporter expanded
library;

import 'dart:convert';
import 'dart:io';

import 'package:film_recipe_advisor/core/grain_menu.dart';
import 'package:film_recipe_advisor/core/library_view.dart';
import 'package:film_recipe_advisor/core/models.dart';
import 'package:film_recipe_advisor/core/ptp/param_keys.dart';
import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';
import 'package:film_recipe_advisor/core/ptp/recipe_to_preset.dart';
import 'package:flutter_test/flutter_test.dart';

const _sources = [
  'assets/data/recipes.json',
  'assets/data/curated-recipes.json',
];
const _output = 'docs/evidence/camera-menu-20261020';

void main() {
  test('从共享运行时生成全库菜单审计，并验证源资产未变', () {
    final originals = {
      for (final source in _sources) source: File(source).readAsStringSync(),
    };
    final rows = <Map<String, Object?>>[];
    final counts = <String, int>{};
    final ids = <String>{};
    for (final source in _sources) {
      final decoded = jsonDecode(originals[source]!) as Map<String, dynamic>;
      final recipes = decoded['recipes'] as List;
      expect(recipes.length, (decoded['meta'] as Map)['count']);
      counts[source] = recipes.length;
      for (final raw in recipes) {
        final recipe = Recipe.fromJson(Map<String, dynamic>.from(raw as Map));
        expect(ids.add(recipe.id), isTrue, reason: '配方 ID 必须唯一');
        rows.add(_auditRecipe(recipe, source));
      }
    }
    final summary = _summarize(rows, counts);
    for (final source in _sources) {
      expect(File(source).readAsStringSync(), originals[source]);
    }
    final report = {
      'schemaVersion': 1,
      'generatedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'note':
          '源参数保持原文；菜单与映射调用正式运行时。wireHex 是明确拟写字段的协议候选值，'
          '不代表已连接、已写入或已通过相机菜单验证。缺失尺寸按用户确认补小，保持原强弱。',
      'sources': counts,
      'sourceAssetsUnchanged': true,
      'summary': summary,
      'recipes': rows,
    };
    Directory(_output).createSync(recursive: true);
    File('$_output/inventory.json').writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(report)}\n',
    );
    File('$_output/inventory.md').writeAsStringSync(_markdown(summary, rows));
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(summary));
  });
}

Map<String, Object?> _auditRecipe(Recipe recipe, String source) {
  final raw = Map<String, Object?>.from(recipe.params);
  final grainEntries = raw.entries
      .where((e) => canonicalParamKey(e.key) == ParamKeys.grainEffect)
      .toList();
  // 当前全库颗粒均为单列；若将来出现分列，保留全部事实并明确报告。
  final grainRaw = grainEntries.length == 1
      ? '${grainEntries.single.value}'
      : null;
  final before = grainRaw == null ? null : parseGrainMenu(grainRaw);
  final after = grainRaw == null
      ? null
      : parseGrainMenu(grainRaw, defaultMissingSize: true);
  final mapping = mapRecipeParamsToPreset(raw);
  final view = toLibraryView(
    id: recipe.id,
    title: recipe.title,
    titleZh: recipe.titleZh,
    category: recipe.category,
    date: recipe.date,
    url: recipe.url,
    models: recipe.models,
    tags: recipe.tags,
    images: recipe.images,
    rawParams: raw,
  );
  final props = translateUIToPresetProps(mapping.values);
  final grainTarget = mapping.affectedPropIds.contains(0xD195)
      ? props.where((p) => p.id == 0xD195).firstOrNull
      : null;
  if (after?.sizeWasDefaulted == true) {
    expect(after!.size, GrainSize.small);
    expect(after.strength, before!.strength, reason: '默认大小不可改变原强弱');
    expect(grainTarget, isNotNull, reason: '菜单默认值必须进入真实拟写字段');
  }
  if (before?.size != null) {
    expect(after?.size, before!.size, reason: '已有明确尺寸必须保留');
    expect(after?.strength, before.strength);
  }
  if (grainEntries.isEmpty || before?.strength == GrainStrength.off) {
    expect(after?.sizeWasDefaulted ?? false, isFalse);
  }
  final misfiledPriority = raw.entries.where(
    (e) =>
        canonicalParamKey(e.key) == ParamKeys.dynamicRange &&
        RegExp(
          r'dr\s*-?\s*p|d[\s-]*range\s+priority|范围优先',
          caseSensitive: false,
        ).hasMatch('${e.value}'),
  );
  return {
    'id': recipe.id,
    'titleZh': recipe.titleZh,
    'source': source,
    'rawParams': raw,
    'menuParamList': [for (final p in view.paramList) p.toJson()],
    'grain': {
      'rawFields': {for (final e in grainEntries) e.key: e.value},
      'before': _grainJson(before),
      'after': _grainJson(after),
      'sizeWasDefaulted': after?.sizeWasDefaulted ?? false,
      'wireProp': grainTarget == null ? null : '0xD195',
      'wireHex': grainTarget == null ? null : _hex(grainTarget.bytes),
      'hasMultipleSourceFields': grainEntries.length > 1,
    },
    'sizeWasDefaulted': after?.sizeWasDefaulted ?? false,
    'drPriorityOriginallyMisfiled': [
      for (final e in misfiledPriority) {'key': e.key, 'value': e.value},
    ],
    'remainingUnmapped': [
      for (final u in mapping.unmapped)
        {
          'label': u.label,
          'rawValue': u.rawValue,
          'reason': u.reason,
          'choices': u.choices,
        },
    ],
  };
}

Map<String, Object?>? _grainJson(GrainMenuSetting? grain) => grain == null
    ? null
    : {
        'strength': grain.strength.name,
        'size': grain.size?.name,
        'canonicalValue': grain.canonicalValue,
        'menuText': grain.menuText,
        'sizeWasDefaulted': grain.sizeWasDefaulted,
      };

Map<String, Object?> _summarize(
  List<Map<String, Object?>> rows,
  Map<String, int> sources,
) {
  final grainCounts = <String, int>{
    'sourcePresent': 0,
    'sourceMissing': 0,
    'sizeDefaultedSmall': 0,
    'explicitSizePreserved': 0,
    'offUnchanged': 0,
    'ambiguousUnchanged': 0,
    'multipleSourceFields': 0,
  };
  final unmappedByLabel = <String, int>{};
  final ambiguousRawValues = <String, int>{};
  final defaultedWireHexCounts = <String, int>{};
  final defaultedBySource = {for (final source in sources.keys) source: 0};
  var explicitSizeWithoutWriteTarget = 0;
  var misfiledPriority = 0;
  var unmappedFields = 0;
  var recipesWithUnmapped = 0;
  for (final row in rows) {
    final grain = row['grain'] as Map<String, Object?>;
    final raw = grain['rawFields'] as Map;
    final before = grain['before'] as Map?;
    grainCounts[raw.isEmpty ? 'sourceMissing' : 'sourcePresent'] =
        grainCounts[raw.isEmpty ? 'sourceMissing' : 'sourcePresent']! + 1;
    if (row['sizeWasDefaulted'] == true) {
      grainCounts['sizeDefaultedSmall'] =
          grainCounts['sizeDefaultedSmall']! + 1;
      defaultedBySource[row['source'] as String] =
          defaultedBySource[row['source'] as String]! + 1;
      defaultedWireHexCounts.update(
        grain['wireHex'] as String,
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
    if (before?['size'] != null) {
      grainCounts['explicitSizePreserved'] =
          grainCounts['explicitSizePreserved']! + 1;
      if (grain['wireHex'] == null) explicitSizeWithoutWriteTarget++;
    }
    if (before?['strength'] == 'off') {
      grainCounts['offUnchanged'] = grainCounts['offUnchanged']! + 1;
    }
    if (raw.isNotEmpty && before == null) {
      grainCounts['ambiguousUnchanged'] =
          grainCounts['ambiguousUnchanged']! + 1;
      ambiguousRawValues.update(
        raw.values.join('；'),
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
    if (grain['hasMultipleSourceFields'] == true) {
      grainCounts['multipleSourceFields'] =
          grainCounts['multipleSourceFields']! + 1;
    }
    misfiledPriority += (row['drPriorityOriginallyMisfiled'] as List).length;
    final remaining = row['remainingUnmapped'] as List;
    if (remaining.isNotEmpty) recipesWithUnmapped++;
    unmappedFields += remaining.length;
    for (final u in remaining.cast<Map>()) {
      final label = u['label'] as String;
      unmappedByLabel.update(label, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  return {
    'recipeCount': rows.length,
    'sourceCounts': sources,
    'grain': grainCounts,
    'sizeDefaultedBySource': defaultedBySource,
    'sizeDefaultedWireHexCounts': defaultedWireHexCounts,
    'explicitSizeWithoutWriteTargetCount': explicitSizeWithoutWriteTarget,
    'ambiguousGrainRawValues': ambiguousRawValues,
    'drPriorityOriginallyMisfiledFieldCount': misfiledPriority,
    'remainingUnmappedRecipeCount': recipesWithUnmapped,
    'remainingUnmappedFieldCount': unmappedFields,
    'remainingUnmappedByLabel': unmappedByLabel,
  };
}

String _markdown(
  Map<String, Object?> summary,
  List<Map<String, Object?>> rows,
) {
  final out = StringBuffer()
    ..writeln('# 相机菜单全库本地审计')
    ..writeln()
    ..writeln('源资产只读。菜单与 PTP 候选调用正式运行时；未连接设备，未验证实际相机写入。')
    ..writeln('`remainingUnmapped` 含拍摄建议等不属于预设写入的字段，不能直接视为程序缺陷。')
    ..writeln()
    ..writeln('```json')
    ..writeln(const JsonEncoder.withIndent('  ').convert(summary))
    ..writeln('```')
    ..writeln()
    ..writeln('全部原参数、菜单参数、D195 候选及剩余未映射原因见同目录 inventory.json。')
    ..writeln()
    ..writeln('| 配方 ID / 中文标题 | 颗粒原文 | 规范菜单 | 补小 | D195 候选 | 未映射字段数 |')
    ..writeln('|---|---|---|---|---|---:|');
  for (final row in rows) {
    final grain = row['grain'] as Map;
    final raw = grain['rawFields'] as Map;
    final after = grain['after'] as Map?;
    out.writeln(
      '| ${_cell('${row['id']} / ${row['titleZh']}')} '
      '| ${_cell(raw.isEmpty ? '未提供' : raw.values.join('；'))} '
      '| ${_cell('${after?['menuText'] ?? (raw.isEmpty ? '未提供' : '待核验')}')} '
      '| ${row['sizeWasDefaulted'] == true ? '是' : '否'} '
      '| ${grain['wireHex'] ?? '不写入'} '
      '| ${(row['remainingUnmapped'] as List).length} |',
    );
  }
  return out.toString();
}

String _cell(String value) =>
    value.replaceAll('|', r'\|').replaceAll('\n', ' ');
String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
