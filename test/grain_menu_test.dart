import 'package:film_recipe_advisor/core/grain_menu.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('官方粗糙度与尺寸分别解析，中英文组合保留独立维度', () {
    const cases = {
      'Weak, Small': (GrainStrength.weak, GrainSize.small, 'Weak, Small'),
      'Strong Large': (GrainStrength.strong, GrainSize.large, 'Strong, Large'),
      '弱大': (GrainStrength.weak, GrainSize.large, 'Weak, Large'),
      '粗糙度：强，尺寸：小': (GrainStrength.strong, GrainSize.small, 'Strong, Small'),
      'Roughness: Weak; Size: Large': (
        GrainStrength.weak,
        GrainSize.large,
        'Weak, Large',
      ),
    };
    for (final e in cases.entries) {
      final setting = parseGrainMenu(e.key)!;
      expect(setting.strength, e.value.$1, reason: e.key);
      expect(setting.size, e.value.$2, reason: e.key);
      expect(setting.canonicalValue, e.value.$3, reason: e.key);
      expect(setting.sizeWasDefaulted, isFalse);
    }
  });

  test('严格解析只给强弱时不猜尺寸，显式策略才补小且保留强弱', () {
    for (final raw in ['Weak', '弱', 'Strong', '强', '粗糙度：弱']) {
      final strict = parseGrainMenu(raw)!;
      expect(strict.size, isNull, reason: raw);
      expect(strict.sizeZh, isNull);
      expect(strict.sizeWasDefaulted, isFalse);
      final completed = parseGrainMenu(raw, defaultMissingSize: true)!;
      expect(completed.strength, strict.strength, reason: raw);
      expect(completed.size, GrainSize.small);
      expect(completed.sizeZh, '小');
      expect(completed.sizeWasDefaulted, isTrue);
      expect(completed.menuText, '粗糙度：${strict.strengthZh}；尺寸：小（尺寸按小补全）');
    }
  });

  test('明确的大尺寸绝不被默认策略改写', () {
    final setting = parseGrainMenu('Weak, Large', defaultMissingSize: true)!;
    expect(setting.strengthZh, '弱');
    expect(setting.sizeZh, '大');
    expect(setting.sizeWasDefaulted, isFalse);
    expect(setting.menuText, '粗糙度：弱；尺寸：大');
  });

  test('关闭不补尺寸，保留官方菜单语义', () {
    for (final raw in ['Off', '关', '关闭', '粗糙度：关']) {
      final setting = parseGrainMenu(raw, defaultMissingSize: true)!;
      expect(setting.strength, GrainStrength.off);
      expect(setting.size, isNull);
      expect(setting.sizeWasDefaulted, isFalse);
      expect(setting.canonicalValue, 'Off');
      expect(setting.menuText, '粗糙度：关');
    }
  });

  test('只接受两条已核实的旧机型兼容说明，不泛剥离条件文字', () {
    for (final raw in [
      'Strong, Small ( Strong for those cameras without Grain Size)',
      'Weak, Small — Weak for X-T3/X-T30',
    ]) {
      final setting = parseGrainMenu(raw)!;
      expect(setting.size, GrainSize.small);
      expect(setting.sizeWasDefaulted, isFalse);
    }
    for (final raw in [
      'Strong, Small (Strong for cameras without Grain Size)',
      'Weak, Small — Strong for X-T3/X-T30',
      'Strong, Small (Weak at night)',
      'Weak, Small (Large for portraits)',
    ]) {
      expect(
        parseGrainMenu(raw, defaultMissingSize: true),
        isNull,
        reason: raw,
      );
    }
  });

  test('显式菜单字段不能交换粗糙度和尺寸的值', () {
    for (final raw in [
      '粗糙度：小，尺寸：弱',
      '粗糙度：大，尺寸：强',
      'Size: Weak',
      'Roughness: Small',
    ]) {
      expect(parseGrainMenu(raw), isNull, reason: raw);
      expect(
        parseGrainMenu(raw, defaultMissingSize: true),
        isNull,
        reason: raw,
      );
    }
  });

  test('强弱歧义、关与弱并列、双尺寸或缺强度均不猜', () {
    for (final raw in [
      '',
      'Weak/Strong',
      '弱/关',
      'Off or Weak',
      'Weak, Large, Small',
      'Small',
      '小',
      '尺寸：小',
      'Off/NA',
      'Weak whenever possible',
    ]) {
      expect(parseGrainMenu(raw), isNull, reason: raw);
      expect(
        parseGrainMenu(raw, defaultMissingSize: true),
        isNull,
        reason: raw,
      );
    }
  });
}
