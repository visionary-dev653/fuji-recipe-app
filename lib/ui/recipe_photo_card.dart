import 'package:flutter/material.dart';

import '../core/cloud_images.dart';
import '../core/models.dart';
import 'app_motion.dart';
import 'app_theme.dart';
import 'sample_image.dart';

class RecipePhotoCard extends StatelessWidget {
  const RecipePhotoCard({
    super.key,
    required this.recipe,
    required this.onTap,
    this.onRemove,
  });
  final RecipeLite recipe;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    return RepaintBoundary(
      child: Semantics(
        button: true,
        label: '${recipe.titleZh}，${recipe.modelLabel}，查看配方',
        onTap: onTap,
        explicitChildNodes: true,
        child: TactilePress(
          child: Material(
            color: p.photoPlaceholder,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        excludeFromSemantics: true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final url = cloudImageUrl(recipe.coverRel);
                if (url.isEmpty) return const _PhotoFallback();
                return SampleImage(
                  url: url,
                  fit: BoxFit.cover,
                  cacheWidth:
                      (constraints.maxWidth *
                              MediaQuery.devicePixelRatioOf(context))
                          .round(),
                  placeholderBuilder: (_) =>
                      const _PhotoFallback(loading: true),
                  errorBuilder: (_, _, retry) => _PhotoFallback(onRetry: retry),
                );
              },
            ),
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment(0, 0.15),
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xD9101515)],
                  ),
                ),
              ),
            ),
            if (onRemove != null)
              Positioned(
                top: 0,
                right: 0,
                child: IconButton(
                  tooltip: '取消收藏',
                  onPressed: onRemove,
                  icon: const Icon(
                    Icons.bookmark_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0x33000000),
                  ),
                ),
              ),
            Positioned(
              left: 13,
              right: 13,
              bottom: 14,
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recipe.titleZh,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      recipe.modelLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
    ),
    ),
    );
  }
}

class _PhotoFallback extends StatelessWidget {
  const _PhotoFallback({this.loading = false, this.onRetry});
  final bool loading;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Icon(Icons.image_outlined, color: p.muted, size: 25),
          ),
          const SizedBox(height: 6),
          ExcludeSemantics(
            child: Text(
              loading ? '样片载入中' : '样片暂不可用',
              style: TextStyle(color: p.muted, fontSize: 10),
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('重试图片', style: TextStyle(fontSize: 10)),
            ),
        ],
      ),
    );
  }
}
