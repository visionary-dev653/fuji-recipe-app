/// 配方样片共用的磁盘缓存。原图按源 URL 保存，解码尺寸由图片组件决定。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

abstract final class SampleImageCache {
  static const namespace = 'recipe_samples_v1';

  /// 全 App 共用；页面和图片组件不单独创建或释放此实例。
  static final CacheManager instance = create();

  /// 测试可提供独立目录、JSON 仓库和 FileService；结束后 await dispose()。
  @visibleForTesting
  static CacheManager create({Config? config}) => _SampleCacheManager(
    config ??
        Config(
          namespace,
          stalePeriod: const Duration(days: 30),
          maxNrOfCacheObjects: 400,
          repo: JsonCacheInfoRepository(databaseName: namespace),
        ),
  );
}

class _SampleCacheManager extends CacheManager {
  _SampleCacheManager(super.config);

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => super
      .getFileStream(
        url,
        key: key,
        headers: headers,
        withProgress: withProgress,
      )
      .map((response) {
        if (response is FileInfo) {
          final source = response.source == FileSource.Cache
              ? 'cache'
              : 'online';
          final host = Uri.tryParse(url)?.host ?? '';
          debugPrint('[SAMPLE_CACHE] source=$source host=$host');
        }
        return response;
      });
}
