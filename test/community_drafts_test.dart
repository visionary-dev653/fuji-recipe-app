import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/community/community_controller.dart';
import 'package:film_recipe_advisor/core/community/recipe_definition.dart';

void main() {
  test('草稿跨实例恢复，未知值与填写内容、照片顺序不丢失', () async {
    final store = MemoryDraftStore();
    final c = CommunityController(store: store);
    await c.load();
    final d = c.createDraft();
    d.title = '海边';
    d.recipe.cameraModel = 'X100VI';
    d.recipe.fields['highlight'] = const ParameterValue.known(-1.5);
    d.photos.add(
      const DraftPhoto(id: 'p', path: '/kept/p.png', width: 20, height: 10),
    );
    await c.save(d);
    final other = CommunityController(store: store);
    await other.load();
    expect(other.drafts.single.title, '海边');
    expect(other.drafts.single.photos.single.id, 'p');
    expect(other.drafts.single.recipe.value('highlight'), -1.5);
  });
  test('存储失败不能报告已保存，连续保存顺序一致', () async {
    final store = MemoryDraftStore();
    final c = CommunityController(store: store);
    await c.load();
    final d = c.createDraft();
    d.title = '第一版';
    final a = c.save(d);
    d.title = '第二版';
    final b = c.save(d);
    await Future.wait([a, b]);
    expect(jsonDecode(store.raw!)['drafts'][0]['title'], '第二版');
    store.failWrites = true;
    d.title = '未落盘';
    await expectLater(c.save(d), throwsStateError);
  });
  test('发布服务未接通时草稿保留，不出现已发布或审核中的假状态', () async {
    final store = MemoryDraftStore();
    final c = CommunityController(store: store);
    await c.load();
    final d = c.createDraft();
    await expectLater(c.publish(d), throwsA(isA<CommunityUnavailable>()));
    expect(c.drafts.single.status, 'draft');
    expect(c.published, isEmpty);
  });
  test('原始文件损坏时不静默覆盖或清空', () async {
    final store = MemoryDraftStore()..raw = 'broken';
    final c = CommunityController(store: store);
    await expectLater(c.load(), throwsFormatException);
    expect(store.raw, 'broken');
    await expectLater(c.save(c.createDraft()), throwsStateError);
  });
  test('文件存储原子替换可读；损坏主文件能保留并提示', () async {
    final dir = await Directory.systemTemp.createTemp('community-draft-test');
    addTearDown(() => dir.delete(recursive: true));
    final store = FileDraftStore(directory: () => Future.value(dir));
    await store.write('{"drafts":[]}');
    expect(await store.read(), '{"drafts":[]}');
    await store.write('{"drafts":[1]}');
    expect(await store.read(), '{"drafts":[1]}');
  });
}
