import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';
import 'package:film_recipe_advisor/core/ptp/recipe_to_preset.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('光滑皮肤中英文三档在连接任何机型之前即可识别', () {
    for (final key in ['光滑皮肤效果', 'Smooth Skin Effect']) {
      for (final entry in {'关': 0, '弱': 1, '强': 2, 'Off': 0}.entries) {
        final mapping = mapRecipeParamsToPreset({key: entry.key});
        expect(mapping.unmapped, isEmpty, reason: '$key ${entry.key}');
        expect(mapping.affectedPropIds, {0xD198});
        expect(mapping.values.smoothSkin, entry.value);
        final target = translateUIToPresetProps(mapping.values)
            .singleWhere((p) => p.id == 0xD198);
        expect(target.bytes, [entry.value + 1, 0]);
      }
    }
  });

  test('未确定的光滑皮肤档位保持未映射且不产生写入目标', () {
    final mapping = mapRecipeParamsToPreset({'光滑皮肤效果': 'Off or Weak'});
    expect(mapping.affectedPropIds, isEmpty);
    expect(mapping.unmapped.single.reason, contains('Off/Weak/Strong'));
  });

  test('动态范围自动与范围优先分别说明，不能猜测机身不支持', () {
    final mapping = mapRecipeParamsToPreset({'动态范围': '自动'});
    expect(mapping.affectedPropIds, isEmpty);
    expect(mapping.unmapped.single.reason, contains('APP 暂未接入'));
    expect(mapping.unmapped.single.reason, isNot(contains('另一个寄存器')));
    expect(mapping.unmapped.single.reason, isNot(contains('范围优先')));
  });

  test('连接后按机身公布属性排除不支持项，不阻止其余字段导入', () {
    final mapping = mapRecipeParamsToPreset({
      '胶片模拟': 'Classic Chrome',
      '光滑皮肤效果': '关',
    });
    final compatible = mapping.forSupportedProperties(
      <int>{0xD192},
      rawParams: <String, Object?>{'光滑皮肤效果': '关'},
    );
    expect(compatible.affectedPropIds, {0xD192});
    expect(compatible.unmapped.single.rawValue, '关');
    expect(compatible.unmapped.single.reason, contains('机身未开放'));
    expect(mapping.affectedPropIds, contains(0xD198));
  });
}
