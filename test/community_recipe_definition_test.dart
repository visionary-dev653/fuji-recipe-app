import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/community/recipe_definition.dart';

void main() {
  test('未知值往返保持未知，不变成零；原始备选值保留', () {
    final d = RecipeDefinition.fromLegacy({
      'White Balance': '5000K/6500K',
      'Grain Effect': 'Weak',
    });
    expect(d.fields['wbMode']!.state, ParameterState.unresolved);
    expect(d.fields['grainSize']!.state, ParameterState.unknown);
    expect(d.fields['grainStrength']!.value, 'weak');
    final restored = RecipeDefinition.fromJson(d.toJson());
    expect(restored.rawParams['White Balance'], '5000K/6500K');
    expect(restored.fields['grainSize']!.value, isNull);
  });
  test('新旧机型的尺寸与曲线步长不同，清晰度只在支持机型显示', () {
    final old = CameraProfile.byId('X-T3')!;
    final modern = CameraProfile.byId('X100VI')!;
    expect(old.supports('grainSize'), isFalse);
    expect(old.supports('clarity'), isFalse);
    expect(modern.supports('grainSize'), isTrue);
    expect(old.spec('highlight')!.accepts(-1.5), isFalse);
    expect(modern.spec('highlight')!.accepts(-1.5), isTrue);
  });
  test('切换机型保留不支持的原值并报告，DR优先联动保留手填值', () {
    final d = RecipeDefinition(
      cameraModel: 'X-T3',
      fields: {
        'grainSize': const ParameterValue.known('large'),
        'highlight': const ParameterValue.known(-1.5),
      },
    );
    expect(d.validate().errors.keys, containsAll(['grainSize', 'highlight']));
    expect(d.fields['grainSize']!.value, 'large');
    final p = RecipeDefinition(
      cameraModel: 'X100VI',
      fields: {
        'drPriority': const ParameterValue.known('weak'),
        'highlight': const ParameterValue.known(-1.5),
      },
    );
    expect(
      p.inactiveFields,
      containsAll(['highlight', 'shadow', 'dynamicRange']),
    );
    expect(p.fields['highlight']!.value, -1.5);
  });
  test('白平衡分列解析、高光半档和重复别名冲突均不丢失', () {
    final d = RecipeDefinition.fromLegacy({
      '白平衡': '自动',
      '白平衡偏移': 'R+2 B-3',
      '色调曲线': '高光-1.5，阴影+1',
      'Sharpness': '+2',
      '锐度': '-1',
    });
    expect(d.fields['wbR']!.value, 2);
    expect(d.fields['wbB']!.value, -3);
    expect(d.fields['highlight']!.value, -1.5);
    expect(d.fields['sharpness']!.state, ParameterState.conflict);
    expect(d.rawParams.length, 5);
  });
  test('缺失不能获得参数完整标记，未知机型不能发布', () {
    expect(
      RecipeDefinition(cameraModel: 'X100VI').validate().complete,
      isFalse,
    );
    expect(
      RecipeDefinition(cameraModel: 'X-T999').validate().errors,
      contains('cameraModel'),
    );
  });
  test('重复白平衡和模拟不采用第一项，分列颗粒与DR自动可结构化', () {
    final conflict = RecipeDefinition.fromLegacy({
      'Film Simulation': 'Classic Chrome',
      '胶片模拟': 'Velvia',
      'White Balance': 'Auto',
      '白平衡': 'Daylight',
    });
    expect(conflict.fields['filmSimulation']!.state, ParameterState.conflict);
    expect(conflict.fields['wbMode']!.state, ParameterState.conflict);
    final split = RecipeDefinition.fromLegacy({
      'Grain Effect': 'Weak',
      'Grain Size': 'Large',
      'Dynamic Range': 'Auto',
    });
    expect(split.value('grainSize'), 'large');
    expect(split.value('dynamicRange'), 'auto');
  });
}
