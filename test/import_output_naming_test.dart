/// 「导入照片」输出命名的守卫测试。
///
/// 起因（真实场景）：用户会把自己的成片再次选进来，结果套出两层水印。
/// 文件名是可靠判据 —— 成片由本应用固定命名，因此按名字就能提示。
/// 这个判据一旦被改坏（例如保存与识别用了不同前缀），提示就会静默失效。
///
/// ⚠️ 为什么只测纯函数、不测弹窗本身：
/// 弹窗那一步是 `if (isOwnOutputName(picked.name)) showDialog(...)`，
/// 判据已在此覆盖。而跑通它会进入 `ImportPage` 的真实异步链路
/// （`instantiateImageCodec` / `DefaultAssetBundle.load`），在 `testWidgets`
/// 的 fake-async 时钟下这些**永不完成** —— 实测连 `tester.runAsync` 也救不回来，
/// 两次尝试各挂满 10 分钟。相关 widget 测试因此未保留；
/// 弹窗分支由本判据 + 代码走查保证。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/ui/import/import_page.dart';

void main() {
  group('isOwnOutputName', () {
    test('本应用成片的各种命名都能识别', () {
      expect(isOwnOutputName('film_recipe.png'), isTrue);
      expect(isOwnOutputName('film_recipe_1791303179447.png'), isTrue);
      expect(
        isOwnOutputName('film_recipe (1).png'),
        isTrue,
        reason: '相册重名时会加 " (1)"，后台仍是同一前缀',
      );
      expect(isOwnOutputName('FILM_RECIPE.PNG'), isTrue, reason: '扩展名大小写不敏感');
    });

    test('★ 相机照片 / 截图 / 其他应用产出不误判', () {
      for (final n in [
        'IMG_20261006_2334.jpg',
        'Screenshot_2026-10-06-17-28-20-54.jpg',
        'warm_test.png',
        'wmtest_latest.png',
        'PXL_20261006_153000123.jpg',
        'my_film_recipe.png', // 前缀必须从头匹配
        'film_recipe.jpg', // 不是本应用产出的 png
        '',
      ]) {
        expect(isOwnOutputName(n), isFalse, reason: '不应把 "$n" 判成成片');
      }
    });

    test('保存用的前缀与识别用的前缀必须是同一个常量', () {
      // 这两处若各写各的字面量，改动时极易失配
      expect(outputBaseName, 'film_recipe');
      expect(isOwnOutputName('${outputBaseName}_123.png'), isTrue);
    });

    test('相册名非空（落到独立相册，便于与相机照片区分）', () {
      expect(outputAlbum.trim(), isNotEmpty);
    });
  });
}
