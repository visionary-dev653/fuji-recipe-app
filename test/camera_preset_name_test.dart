import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/models.dart';
import 'package:film_recipe_advisor/core/ptp/recipe_name.dart';

Recipe recipe(String id, String title, {String cameraName = ''}) =>
    Recipe.fromJson({
      'id': id,
      'title': title,
      'titleZh': '中文展示名',
      'cameraName': cameraName,
    });

void main() {
  test('优先使用独立的相机名，不更改中文名', () {
    final r = recipe('one', 'CC直闪人像', cameraName: 'CC FLASH');
    expect(cameraPresetName(r), 'CC FLASH');
    expect(r.titleZh, '中文展示名');
  });
  test('英文标题清理符号并限制长度', () {
    final name = cameraPresetName(recipe('two', 'Kodak Portra 400 — v2'));
    expect(name, 'KODAK PORTRA 4');
    expect(name, matches(RegExp(r'^[A-Z0-9 ]{1,14}$')));
  });
  test('纯中文和混合中文标题得到稳定且不同的安全名', () {
    final a = recipe('cur-111-abcde', 'CC街拍');
    final b = recipe('cur-222-fghij', 'CC人像');
    expect(cameraPresetName(a), cameraPresetName(a));
    expect(cameraPresetName(a), isNot(cameraPresetName(b)));
    expect(cameraPresetName(a), matches(RegExp(r'^[A-Z0-9]{1,14}$')));
  });
  test('非法相机名不直接进入协议', () {
    final name = cameraPresetName(recipe('three', '中文', cameraName: '中文😀'));
    expect(name, matches(RegExp(r'^[A-Z0-9 ]{1,14}$')));
  });
}
