import 'package:film_recipe_advisor/core/ptp/param_keys.dart';
import 'package:film_recipe_advisor/core/ptp/recipe_to_preset.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('颗粒粗糙度和尺寸分列时按语义合并，不受字段顺序影响', () {
    for (final input in [
      {'颗粒强度': '强', '颗粒大小': '大'},
      {'颗粒尺寸': '大', '颗粒粗糙度': '强'},
      {'Grain Size': 'Large', 'Grain Effect': 'Strong'},
    ]) {
      expect(canonicalizeParams(input), {'Grain Effect': 'Strong, Large'});
    }
  });

  test('颗粒尺寸键不会再被当成强度而吞掉', () {
    expect(canonicalParamKey('颗粒尺寸'), 'Grain Size');
    expect(canonicalParamKey('Grain Size'), 'Grain Size');
    expect(canonicalizeParams({'颗粒尺寸': '小'}), {'Grain Size': '小'});
  });

  test('多个不同颗粒粗糙度保留原字段供核对，不选第一项写入', () {
    const input = {'颗粒效果': '弱', 'Grain Strength': 'Strong'};
    expect(canonicalizeParams(input), input);
    expect(
      mapRecipeParamsToPreset(input).affectedPropIds,
      isNot(contains(0xD195)),
    );
  });

  test('单独、非法或矛盾尺寸保留待核对，不得补小后写入颗粒', () {
    for (final input in [
      {'Grain Size': 'Small'},
      {'Grain Effect': 'Weak', 'Grain Size': 'Medium'},
      {'Grain Effect': 'Strong, Large', 'Grain Size': 'Small'},
    ]) {
      final normalized = canonicalizeParams(input);
      expect(normalized, contains('Grain Size'));
      final mapped = mapRecipeParamsToPreset(input);
      expect(mapped.affectedPropIds, isNot(contains(0xD195)), reason: '$input');
      expect(mapped.unmapped, isNotEmpty);
    }
  });

  test('明确一致的分列尺寸可合并，关闭颗粒不启用尺寸', () {
    expect(
      canonicalizeParams({
        'Grain Effect': 'Weak, Large',
        'Grain Size': 'Large',
      }),
      {'Grain Effect': 'Weak, Large'},
    );
    final mapped = mapRecipeParamsToPreset({
      'Grain Effect': 'Off',
      'Grain Size': 'Small',
    });
    expect(mapped.values.grainEffect, 0);
    expect(mapped.affectedPropIds, contains(0xD195));
  });

  test('动态范围字段中的明确DR-P归为D范围优先级，保留原值', () {
    for (final value in [
      'D-Range Priority Auto',
      'D-Range Priority Strong',
      'DR-P Strong',
      'D-Range Priority (DR-P) Auto',
      'DR-P 强',
    ]) {
      expect(canonicalizeParams({'动态范围': value}), {'D Range Priority': value});
      final mapped = mapRecipeParamsToPreset({'Dynamic Range': value});
      expect(mapped.affectedPropIds, isNot(contains(0xD190)));
    }
    expect(canonicalizeParams({'Dynamic Range': 'DR400'}), {
      'Dynamic Range': 'DR400',
    });
  });

  test('原文与空白字段不被归一过程改写', () {
    final input = {
      'Grain Effect': 'Weak',
      'White Balance': 'Shade, R+2, B-1',
      '备注': '保留原文',
    };
    final snapshot = Map.of(input);
    canonicalizeParams(input);
    expect(input, snapshot);
    expect(canonicalizeParams({'颗粒效果': ''}), {'Grain Effect': ''});
  });
}
