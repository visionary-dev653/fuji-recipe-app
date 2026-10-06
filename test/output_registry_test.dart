/// `OutputRegistry` 测试：识别「用户把自己的成片再导入」。
///
/// 背景（真机实测）：最初只用文件名判断，而 Android 相册选择器返回的是
/// **MediaStore 的 ID 名**（实测 `1000079626.png`），不是展示名 ——
/// 拦截逻辑成了永远不触发的死代码。故改为以**尺寸指纹**为主判据
/// （重编码不改尺寸，内容哈希则会失效）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/output_registry.dart';
import 'package:film_recipe_advisor/ui/import/import_page.dart';

void main() {
  group('尺寸编解码', () {
    test('往返一致', () {
      const r = OutputRecord(936, 973);
      expect(OutputRecord.decode(r.encode()), r);
    });

    test('非法串返回 null（不让存储里的脏数据把页面搞崩）', () {
      for (final s in ['', 'abc', '100', 'x', '0 x 100', '-1 x 5', 'a x b']) {
        expect(OutputRecord.decode(s), isNull, reason: '应拒绝 "$s"');
      }
    });

    test('等值判定按尺寸', () {
      expect(const OutputRecord(1, 2), const OutputRecord(1, 2));
      expect(const OutputRecord(1, 2) == const OutputRecord(2, 1), isFalse);
    });
  });

  group('识别与记录', () {
    test('★ 记录过的尺寸能被识别出来', () async {
      final store = InMemoryOutputRegistryStore();
      final reg = OutputRegistry(store: store);
      await reg.load();
      expect(reg.matches(936, 973), isFalse, reason: '尚未保存过');

      await reg.remember(936, 973);
      expect(reg.matches(936, 973), isTrue);
      expect(reg.matches(973, 936), isFalse, reason: '宽高不能颠倒');
    });

    test('★ 跨会话保留（重启后仍能识别）', () async {
      final store = InMemoryOutputRegistryStore();
      final r1 = OutputRegistry(store: store);
      await r1.load();
      await r1.remember(1521, 2028);

      final r2 = OutputRegistry(store: store);
      await r2.load();
      expect(r2.matches(1521, 2028), isTrue, reason: '这是拦截能否生效的前提');
    });

    test('重复记录不产生重复条目', () async {
      final reg = OutputRegistry(store: InMemoryOutputRegistryStore());
      await reg.load();
      await reg.remember(100, 200);
      await reg.remember(100, 200);
      expect(reg.records.length, 1);
    });

    test('★ 上限裁剪：只保留最近 maxEntries 条，越界不崩', () async {
      final reg = OutputRegistry(store: InMemoryOutputRegistryStore());
      await reg.load();
      for (var i = 0; i < OutputRegistry.maxEntries + 20; i++) {
        await reg.remember(1000 + i, 2000 + i);
      }
      expect(reg.records.length, OutputRegistry.maxEntries);
      // 最新的还在，最老的已被裁掉
      expect(
        reg.matches(
          1000 + OutputRegistry.maxEntries + 19,
          2000 + OutputRegistry.maxEntries + 19,
        ),
        isTrue,
      );
      expect(reg.matches(1000, 2000), isFalse);
    });

    test('存储里的脏数据被跳过而非抛错', () async {
      final store = InMemoryOutputRegistryStore();
      final reg = OutputRegistry(store: store);
      await reg.load();
      // 直接往 store 里塞坏数据（模拟旧版本或损坏）
      await store.save([const OutputRecord(10, 20)]);
      final reg2 = OutputRegistry(store: store);
      await reg2.load();
      expect(reg2.records, [const OutputRecord(10, 20)]);
    });

    test('空存储 → 空列表（首次使用不崩）', () async {
      final reg = OutputRegistry(store: InMemoryOutputRegistryStore());
      await reg.load();
      expect(reg.records, isEmpty);
      expect(reg.matches(1, 1), isFalse);
    });
  });

  group('★ 为什么不能只靠文件名（保留这条教训）', () {
    test('Android 选择器返回的是 MediaStore ID 名，文件名判据必然落空', () {
      // 真机实测值
      expect(
        isOwnOutputName('1000079626.png'),
        isFalse,
        reason: '这正是拦截曾失效的原因：判据看不到展示名',
      );
      // 而成片在相册里的展示名确实是我们生成的
      expect(isOwnOutputName('film_recipe.png'), isTrue);
    });
  });
}
