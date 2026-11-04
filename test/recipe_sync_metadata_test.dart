import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/models.dart';
import 'package:film_recipe_advisor/core/library_view.dart';

void main() {
  test('新同步元信息与来源/兼容依据在模型中完整保留', () {
    final meta = RecipesMeta.fromJson({
      'source': 'Fuji X Weekly',
      'snapshot': '2026-10-18',
      'count': 360,
      'schemaVersion': 2,
      'scope': 'unmodified-still-photo-X-T-and-GFX',
      'sourceManifest': 'scripts/fxw_sources/2026-10-18.json',
      'futureMetadata': {'keep': true},
    });
    expect(meta.schemaVersion, 2, reason: '新schema不能在解析时丢弃');
    expect(meta.scope, 'unmodified-still-photo-X-T-and-GFX');
    expect(meta.sourceManifest, 'scripts/fxw_sources/2026-10-18.json');
    expect(meta.raw['futureMetadata'], {'keep': true});
    final raw = <String, dynamic>{
      'id': 'test--variant-2',
      'params': {'Shadow': '-0.5'},
      'sourceFacts': {
        'canonicalUrl': 'https://fujixweekly.com/test/',
        'variant': 2,
        'variantCount': 4,
      },
      'cameraCompatibility': {
        'models': ['X-T4'],
        'requiresReview': true,
        'basis': [
          {'generation': 'IV', 'section': 'X-T4 / X-T30 II'},
        ],
      },
    };
    final recipe = Recipe.fromJson(raw);
    expect(recipe.sourceFacts, raw['sourceFacts']);
    expect(recipe.cameraCompatibility, raw['cameraCompatibility']);
    expect(recipe.params['Shadow'], '-0.5');
  });

  test('保留来源和参数排序，显示当前官方菜单术语', () {
    expect(paramLabelsCn['D-Range Priority'], 'D范围优先级');
    expect(paramLabelsCn['D Range Priority'], 'D范围优先级');
    expect(paramLabelsCn['Dynamic Range Priority'], 'D范围优先级');
    expect(paramLabelsCn['Image Quality'], '图像质量');
    expect(paramLabelsCn['Aspect Ratio'], '纵横比');
    expect(paramLabelsCn['Color'], '色彩');
    final view = toLibraryView(
      id: 't',
      rawParams: {
        'Aspect Ratio': '1:1',
        'Image Quality': 'Normal',
        'Highlight': '+0.5',
        'D-Range Priority': 'DR-P Auto',
        'Film Simulation': 'Acros/Acros+R/Acros+G',
      },
    );
    expect(view.paramList.map((p) => p.key), [
      'Film Simulation',
      'D-Range Priority',
      'Highlight',
      'Image Quality',
      'Aspect Ratio',
    ]);
    expect(formatParamValue('D-Range Priority', 'DR-P Auto'), '自动');
    expect(
      view.paramList.singleWhere((p) => p.key == 'D-Range Priority').value,
      '自动',
    );
    expect(formatParamValue('Image Quality', 'Normal'), '标准');
    expect(
      formatParamValue('Film Simulation', 'Acros/Acros+R/Acros+G'),
      'Acros/Acros+R/Acros+G',
    );
  });

  test('展示结构的完整HTTPS图片地址不被加cloud前缀或丢弃', () {
    const url =
        'https://i0.wp.com/fujixweekly.com/wp-content/uploads/photo.jpg';
    expect(buildImageUrl(url), url);
    expect(toLibraryView(id: 't', images: [url]).images, [url]);
  });
}
