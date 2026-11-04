/// 样片共用持久文件缓存；各页面仅控制本地解码尺寸与占位外观。
library;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../platform/sample_image_cache.dart';

typedef SampleImageErrorBuilder = Widget Function(
  BuildContext context,
  Object error,
  VoidCallback retry,
);

class SampleImage extends StatefulWidget {
  const SampleImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.cacheWidth,
    this.width,
    this.height,
    this.placeholderBuilder,
    this.errorBuilder,
    this.cacheManager,
  });

  final String url;
  final BoxFit fit;
  final int? cacheWidth;
  final double? width;
  final double? height;
  final WidgetBuilder? placeholderBuilder;
  final SampleImageErrorBuilder? errorBuilder;
  final BaseCacheManager? cacheManager;

  @override
  State<SampleImage> createState() => _SampleImageState();
}

class _SampleImageState extends State<SampleImage> {
  int _attempt = 0;
  bool _retrying = false;

  BaseCacheManager get _manager =>
      widget.cacheManager ?? SampleImageCache.instance;

  Future<void> _retry() async {
    if (_retrying || widget.url.isEmpty) return;
    final url = widget.url;
    final manager = _manager;
    _retrying = true;
    try {
      await manager.removeFile(url);
      await ResizeImage.resizeIfNeeded(
        widget.cacheWidth,
        null,
        CachedNetworkImageProvider(url, cacheManager: manager, cacheKey: url),
      ).evict();
    } catch (error) {
      debugPrint('[SAMPLE] 清理失败图片缓存：$error');
    } finally {
      _retrying = false;
      if (mounted && widget.url == url && identical(_manager, manager)) {
        setState(() => _attempt++);
      }
    }
  }

  Widget _loading(BuildContext context) =>
      widget.placeholderBuilder?.call(context) ??
      const Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.image_outlined, size: 24),
              SizedBox(height: 6),
              Text('样片载入中', style: TextStyle(fontSize: 10)),
            ],
          ),
        ),
      );

  Widget _error(BuildContext context, Object error) =>
      widget.errorBuilder?.call(context, error, _retry) ??
      Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.broken_image_outlined, size: 20),
              const SizedBox(height: 2),
              const Text('样片暂不可用', style: TextStyle(fontSize: 10)),
              TextButton(
                onPressed: widget.url.isEmpty ? null : _retry,
                style: TextButton.styleFrom(
                  minimumSize: Size.zero,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('重试图片', style: TextStyle(fontSize: 11)),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (widget.url.isEmpty) return _error(context, StateError('未提供样片地址'));
    return CachedNetworkImage(
      key: ValueKey((widget.url, _attempt)),
      imageUrl: widget.url,
      cacheKey: widget.url,
      cacheManager: _manager,
      memCacheWidth: widget.cacheWidth,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      placeholderFadeInDuration: Duration.zero,
      placeholder: (context, _) => _loading(context),
      errorWidget: (context, _, error) => _error(context, error),
    );
  }
}
