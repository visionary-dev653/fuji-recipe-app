import 'package:film_recipe_advisor/core/library_view.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('菜单标签统一颗粒效果、色彩效果与高ISO降噪', () {
    final view = toLibraryView(
      id: 'menu',
      rawParams: const {
        'Grain Effect': 'Weak',
        'Color Chrome Effect': 'Strong',
        'Noise Reduction': '-4',
        'High ISO NR': '-2',
        'Sharpness': '+1',
      },
    );
    final entries = {for (final entry in view.paramList) entry.key: entry};
    expect(entries['Grain Effect']!.label, '颗粒效果');
    expect(entries['Color Chrome Effect']!.label, '色彩效果');
    expect(entries['Noise Reduction']!.label, '高ISO降噪');
    expect(entries['High ISO NR']!.label, '高ISO降噪');
    expect(entries['Sharpness']!.label, '锐度');
  });

  test('颗粒缺尺寸默认小并明确告知，保留原文强弱', () {
    expect(formatParamValue('Grain Effect', 'Weak'), '粗糙度：弱；尺寸：小（尺寸按小补全）');
    expect(formatParamValue('Grain', '强'), '粗糙度：强；尺寸：小（尺寸按小补全）');
    expect(formatParamValue('Grain Effect', '弱'), '粗糙度：弱；尺寸：小（尺寸按小补全）');
  });

  test('明确颗粒尺寸不出现补全提示，无法解析的原文保留', () {
    expect(formatParamValue('Grain Effect', 'Strong Large'), '粗糙度：强；尺寸：大');
    expect(formatParamValue('Grain', '弱，小'), '粗糙度：弱；尺寸：小');
    expect(
      formatParamValue('Grain Effect', 'Medium (special)'),
      'Medium (special)',
    );
  });

  test('缺少颗粒字段不为配方补新增默认项', () {
    final view = toLibraryView(
      id: 'absent',
      rawParams: const {'Film Simulation': 'Classic Chrome', 'Color': '+2'},
    );
    expect(view.paramList.map((entry) => entry.key), [
      'Film Simulation',
      'Color',
    ]);
    expect(view.paramList.any((entry) => entry.label == '颗粒效果'), isFalse);
  });

  test('日光和阴天沿用原菜单名，不改成其他模式', () {
    expect(formatParamValue('White Balance', 'Daylight'), '日光');
    expect(formatParamValue('White Balance', 'Shade'), '阴天');
  });

  test('颗粒粗糙度与尺寸分列只合并明确值，不吞掉非法尺寸', () {
    final complete = toLibraryView(
      id: 'split',
      rawParams: const {'颗粒效果粗糙度': '强', '颗粒尺寸': '大', 'Unlisted': '保留原文'},
    );
    expect(complete.paramList.map((entry) => entry.key), [
      'Grain Effect',
      'Unlisted',
    ]);
    expect(complete.paramList.first.label, '颗粒效果');
    expect(complete.paramList.first.value, '粗糙度：强；尺寸：大');
    expect(complete.paramList.last.value, '保留原文');

    final invalid = toLibraryView(
      id: 'invalid',
      rawParams: const {'Grain Effect': 'Weak', 'Grain Size': 'Uncertain'},
    );
    expect(invalid.paramList.map((entry) => entry.key), [
      'Grain Effect',
      'Grain Size',
    ]);
    expect(invalid.paramList.first.value, '粗糙度：弱；尺寸：未指定');
    expect(invalid.paramList.last.value, 'Uncertain');
    expect(
      invalid.paramList.any((entry) => entry.value.contains('按小补全')),
      isFalse,
    );
  });

  test('明确DR-P归到D范围优先级，普通DR和未知字段保持原意', () {
    final priority = toLibraryView(
      id: 'priority',
      rawParams: const {
        'Dynamic Range': 'DR-P Strong',
        'ISO': 'Auto, up to ISO 3200',
      },
    );
    expect(priority.paramList.first.key, 'D Range Priority');
    expect(priority.paramList.first.label, 'D范围优先级');
    expect(priority.paramList.first.value, '强');

    final normal = toLibraryView(
      id: 'normal',
      rawParams: const {'Dynamic Range': 'DR400', 'Zzz': '第一项', 'Aaa': '第二项'},
    );
    expect(normal.paramList.map((entry) => entry.key), [
      'Dynamic Range',
      'Zzz',
      'Aaa',
    ]);
    expect(normal.paramList.first.value, 'DR400');
  });
}
