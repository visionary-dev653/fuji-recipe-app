import 'dart:async';
import 'dart:convert';

import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 仅替换资产 I/O 边界，读取和解析的都是仓库真实数据。
class TrackingAssetBundle extends CachingAssetBundle {
  final reads = <String, int>{};
  final gates = <String, Completer<void>>{};
  final errors = <String, Object>{};
  final overrides = <String, String>{};

  @override
  Future<ByteData> load(String key) => rootBundle.load(key);

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    reads.update(key, (count) => count + 1, ifAbsent: () => 1);
    await gates[key]?.future;
    final error = errors.remove(key);
    if (error != null) throw error;
    return overrides[key] ?? await rootBundle.loadString(key, cache: cache);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecipeRepository preloaded;
  late String preloadedId;
  Object? preloadedRecipe;
  setUpAll(() async {
    preloaded = await RecipeRepository.load();
    preloadedId = preloaded.staticRecipes.first.id;
    preloadedRecipe = await preloaded.findFullById(preloadedId);
  });

  testWidgets('真实异步预热的成功缓存可在控件异步区域中立即消费', (tester) async {
    Object? result;
    preloaded.findFullById(preloadedId).then((recipe) => result = recipe);
    await tester.pump();
    expect(result, same(preloadedRecipe));
  });

  for (final curated in [false, true]) {
    test('${curated ? '收录' : '静态'}详情并发首次加载共享解析结果，后续读取复用同一对象', () async {
      final repo = await RecipeRepository.load();
      final id = (curated ? repo.curatedRecipes : repo.staticRecipes).first.id;
      rootBundle.evict(
        curated
            ? RecipeRepository.curatedFullAssetPath
            : RecipeRepository.fullAssetPath,
      );

      final results = await Future.wait(
        List.generate(8, (_) => repo.findFullById(id)),
      );

      expect(results.first, isNotNull);
      expect(results.every((recipe) => recipe?.id == id), isTrue);
      expect(
        results.every((recipe) => identical(recipe, results.first)),
        isTrue,
        reason: '同一全量资产只解析一次，所有并发调用应取得同一模型实例',
      );
      expect(await repo.findFullById(id), same(results.first));
    });
  }

  test('轻量启动不读全量；静态与收录各共享一次在途读取，互不阻塞', () async {
    final bundle = TrackingAssetBundle();
    final repo = await RecipeRepository.load(bundle: bundle);
    final staticId = repo.staticRecipes.first.id;
    final curatedId = repo.curatedRecipes.first.id;
    final staticPath = RecipeRepository.fullAssetPath;
    final curatedPath = RecipeRepository.curatedFullAssetPath;
    expect(bundle.reads[staticPath], isNull);
    expect(bundle.reads[curatedPath], isNull);
    bundle.gates[staticPath] = Completer<void>();
    bundle.gates[curatedPath] = Completer<void>();

    final staticLoads = List.generate(8, (_) => repo.findFullById(staticId));
    final curatedLoads = List.generate(8, (_) => repo.findFullById(curatedId));
    expect(bundle.reads[staticPath], 1);
    expect(bundle.reads[curatedPath], 1);

    bundle.gates[curatedPath]!.complete();
    final curated = await Future.wait(curatedLoads);
    expect(curated.every((recipe) => identical(recipe, curated.first)), isTrue);
    expect(curated.first!.params, isNotEmpty);
    // 收录完成不需要等待静态库，静态的任务尚未释放。
    expect(bundle.gates[staticPath]!.isCompleted, isFalse);
    bundle.gates[staticPath]!.complete();
    final standard = await Future.wait(staticLoads);
    expect(
      standard.every((recipe) => identical(recipe, standard.first)),
      isTrue,
    );
    expect(standard.first!.params, isNotEmpty);
    expect(await repo.findFullById('missing-static-id'), isNull);
    expect(await repo.findFullById('cur-missing-id'), isNull);
    expect(bundle.reads[staticPath], 1);
    expect(bundle.reads[curatedPath], 1);
  });

  for (final curated in [false, true]) {
    test('${curated ? '收录' : '静态'}并发读取失败后释放任务，可重试成功', () async {
      final bundle = TrackingAssetBundle();
      final repo = await RecipeRepository.load(bundle: bundle);
      final id = (curated ? repo.curatedRecipes : repo.staticRecipes).first.id;
      final path = curated
          ? RecipeRepository.curatedFullAssetPath
          : RecipeRepository.fullAssetPath;
      bundle.gates[path] = Completer<void>();
      bundle.errors[path] = StateError('temporary asset failure');
      final attempts = List.generate(
        8,
        (_) => expectLater(repo.findFullById(id), throwsStateError),
      );
      expect(bundle.reads[path], 1);
      bundle.gates[path]!.complete();
      await Future.wait(attempts);

      final retry = await repo.findFullById(id);
      expect(retry?.id, id);
      expect(bundle.reads[path], 2);
      expect(await repo.findFullById(id), same(retry));
      expect(bundle.reads[path], 2);
    });
  }

  test('全量 JSON 解析失败不会缓存失败结果，修复资产后可重试', () async {
    final bundle = TrackingAssetBundle();
    final repo = await RecipeRepository.load(bundle: bundle);
    final id = repo.staticRecipes.first.id;
    bundle.overrides[RecipeRepository.fullAssetPath] = 'invalid JSON';
    await expectLater(repo.findFullById(id), throwsFormatException);

    bundle.overrides.clear();
    final result = await repo.findFullById(id);
    expect(result?.id, id);
    expect(bundle.reads[RecipeRepository.fullAssetPath], 2);
    expect(await repo.findFullById(id), same(result));
  });

  test('收录参数归一复制保留来源事实及机型兼容依据', () async {
    final path = RecipeRepository.curatedFullAssetPath;
    final json =
        jsonDecode(await rootBundle.loadString(path)) as Map<String, dynamic>;
    final entry = (json['recipes'] as List).first as Map<String, dynamic>;
    final sourceFacts = {'kind': 'curated', 'originalModel': 'X-T5'};
    final compatibility = {
      'requiresReview': true,
      'basis': {'url': 'https://example.com/source'},
    };
    entry['sourceFacts'] = sourceFacts;
    entry['cameraCompatibility'] = compatibility;
    final bundle = TrackingAssetBundle()..overrides[path] = jsonEncode(json);
    final repo = await RecipeRepository.load(bundle: bundle);

    final recipe = await repo.findFullById(entry['id'] as String);
    expect(recipe!.sourceFacts, sourceFacts);
    expect(recipe.cameraCompatibility, compatibility);
    expect(recipe.params, isNotEmpty);
  });
}
