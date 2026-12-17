/// 取景分析页。
///
/// 迁移自小程序 `subpackages/capture/pages/index`：拍一张现场照片 →
/// **本地**统计画面特征 → 从配方库匹配胶片模拟与参数 → 点结果进配方详情。
///
/// 与源实现的两点差异（都写在这里以免日后误判为缺陷）：
///
/// 1. **取景方式**：源实现是页内 `<camera>` 实时预览 + `cameraContext.takePhoto`
///    抽帧；Flutter 侧改为调用系统相机/相册（`image_picker`）。
///    少了一个重量级相机插件与实时预览的生命周期管理，功能等价：
///    都是"取一帧本地分析、不保存进相册"（源实现的产品边界：顾问不出片）。
///
/// 2. **分析节流**：源实现有 5 秒冷却 + 请求代次号防串场。这里保留节流
///    （连点会被拒并给出反馈），代次号在单页同名流程下没有并发场景，故省略。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/recipe_matcher.dart';
import '../../core/recipe_repository.dart';
import '../../core/scene_analyzer.dart';
import '../../core/scene_service.dart';
import '../detail/recipe_detail_page.dart';
import '../app_motion.dart';
import '../app_widgets.dart';

/// 与源实现一致的分析冷却（毫秒）。
const int analyzeCooldownMs = 5000;

class CapturePage extends StatefulWidget {
  const CapturePage({super.key, required this.repository, this.picker});

  final RecipeRepository repository;

  /// 图片选择器。测试可注入，避免真实拉起系统相机。
  final ImagePicker? picker;

  @override
  State<CapturePage> createState() => _CapturePageState();
}

class _CapturePageState extends State<CapturePage> {
  late final ImagePicker _picker = widget.picker ?? ImagePicker();

  SceneAnalysis? _result;
  Uint8List? _preview;
  bool _busy = false;
  String? _error;
  int _lastAnalyzeAt = 0;
  int _cooldownSeconds = 0;
  Timer? _cooldownTimer;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    _lastAnalyzeAt = DateTime.now().millisecondsSinceEpoch;
    _cooldownSeconds = (analyzeCooldownMs / 1000).ceil();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final leftMs =
          analyzeCooldownMs -
          (DateTime.now().millisecondsSinceEpoch - _lastAnalyzeAt);
      if (leftMs <= 0) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds = (leftMs / 1000).ceil());
      }
    });
  }

  Future<void> _pick(ImageSource source) async {
    if (_busy) {
      _toast('正在分析，请稍候');
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastAnalyzeAt < analyzeCooldownMs) {
      final wait = ((analyzeCooldownMs - (now - _lastAnalyzeAt)) / 1000).ceil();
      _toast('刚刚分析过，请稍候 $wait 秒');
      return;
    }

    HapticFeedback.selectionClick();
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final picked = await _picker.pickImage(
        source: source,
        imageQuality: 70, // 只为降低本地解码开销；失败不阻断（源实现同口径）
      );
      if (picked == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final bytes = await picked.readAsBytes();

      final analysis = await analyzeImageBytes(
        bytes,
        widget.repository.recipes,
      );
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() {
        _preview = bytes;
        _result = analysis;
      });
      _startCooldown();
    } on PlatformException catch (e) {
      if (mounted) {
        final msg = e.code.toLowerCase().contains('denied') ||
                e.code.toLowerCase().contains('permission')
            ? '未获得相机或相册权限，请在系统设置中允许后重试'
            : '暂时无法打开相机或相册，请稍后再试';
        setState(() => _error = msg);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = '这张照片暂时无法识别，请换一张清晰照片再试');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(m), duration: const Duration(seconds: 2)),
      );
  }

  /// 系统自动把光线与色调数值翻译成一句人话结论，省去用户自己啃小数指标。
  String _describeScene(SceneFeatures f) {
    final light = f.brightnessMean < 0.35
        ? '光线偏暗'
        : f.brightnessMean > 0.68
        ? '光线明亮'
        : '光线适中';
    final tone = f.warmRatio > 0.08
        ? '偏暖色调'
        : f.warmRatio < -0.06
        ? '偏冷色调'
        : '色彩中性';
    final contrast = f.contrastStd > 0.24
        ? '明暗对比强'
        : f.contrastStd < 0.14
        ? '过渡柔和'
        : '层次自然';
    final portrait = f.skinRatio >= 0.14 ? ' · 含人像肤色' : '';
    return '$light · $tone · $contrast$portrait';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final r = _result;

    return Scaffold(
      appBar: AppBar(title: const Text('取景分析')),
      body: ContentArrival(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            const PageLead(
              title: '从光线里，找配方',
              description: '拍一张现场照片，识别光线与色调，找到适合眼前画面的胶片模拟与参数。',
            ),
            AnimatedReveal(
              visible: r == null && !_busy,
              child: const Padding(
                padding: EdgeInsets.only(bottom: 20),
                child: PhotoWorkspace(
                  icon: Icons.center_focus_strong_rounded,
                  title: '先取一个画面',
                  description: '对准正在拍摄的场景，或选择一张相册照片。',
                ),
              ),
            ),
            AdaptiveActions(
              primary: FilledButton.icon(
                onPressed: _busy || _cooldownSeconds > 0
                    ? null
                    : () => _pick(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined),
                label: AnimatedCountText(
                  _cooldownSeconds > 0
                      ? '重新拍照（${_cooldownSeconds}s）'
                      : '拍照分析',
                  alignment: Alignment.center,
                ),
              ),
              secondary: OutlinedButton.icon(
                onPressed: _busy || _cooldownSeconds > 0
                    ? null
                    : () => _pick(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: AnimatedCountText(
                  _cooldownSeconds > 0
                      ? '从相册选择（${_cooldownSeconds}s）'
                      : '从相册选择',
                  alignment: Alignment.center,
                ),
              ),
            ),
            AnimatedReveal(
              visible: _busy,
              child: Padding(
                padding: const EdgeInsets.only(top: 20),
                child: Column(
                  children: [
                    const Center(child: CircularProgressIndicator()),
                    const SizedBox(height: 8),
                    Center(
                      child: Text('正在识别光线与色调…', style: t.textTheme.bodySmall),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedReveal(
              visible: _error != null,
              child: Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Card(
                  color: t.colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      '分析失败：${_error ?? ''}',
                      style: TextStyle(color: t.colorScheme.onErrorContainer),
                    ),
                  ),
                ),
              ),
            ),
            SmoothStateSwitcher(
              child: r == null
                  ? const SizedBox.shrink(key: ValueKey('capture-empty'))
                  : Column(
                      key: ValueKey(r.features.sampleCount ^ r.matches.length),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_preview != null) ...[
                          const SizedBox(height: 16),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(24),
                            child: Image.memory(
                              _preview!,
                              height: 200,
                              width: double.infinity,
                              fit: BoxFit.cover,
                              // 解码失败不该让整页崩掉
                              errorBuilder: (_, _, _) =>
                                  const SizedBox(height: 0),
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        _featuresCard(t, r.features),
                        const SizedBox(height: 12),
                        _matchesCard(t, r),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _featuresCard(ThemeData t, SceneFeatures f) => Card(
    child: ExpansionTile(
      title: const Text(
        '光线与色调判断',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        _describeScene(f),
        style: const TextStyle(fontSize: 12),
      ),
      tilePadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      shape: const Border(),
      collapsedShape: const Border(),
      children: [
        _kv(t, '亮度均值', f.brightnessMean.toStringAsFixed(2)),
        _kv(t, '对比度', f.contrastStd.toStringAsFixed(2)),
        _kv(t, '暖冷比', f.warmRatio.toStringAsFixed(3)),
        _kv(t, '平均饱和度', f.satMean.toStringAsFixed(3)),
        _kv(t, '暗部占比', _pct(f.darkRatio)),
        _kv(t, '亮部占比', _pct(f.brightRatio)),
        _kv(t, '肤色占比', _pct(f.skinRatio)),
        _kv(
          t,
          '色相分布',
          '暖 ${_pct(f.hueShare.warm)} · 绿 ${_pct(f.hueShare.green)} · 蓝 ${_pct(f.hueShare.blue)} · 中性 ${_pct(f.hueShare.neutral)}',
        ),
        _kv(t, '采样像素', '${f.sampleCount}'),
      ],
    ),
  );

  Widget _matchesCard(ThemeData t, SceneAnalysis r) {
    if (r.matches.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text('没有匹配到合适的配方。', style: t.textTheme.bodyMedium),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.recommend_outlined, size: 18),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    '推荐配方',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                if (r.fallback)
                  Text(
                    '（通用推荐）',
                    style: t.textTheme.labelSmall?.copyWith(color: t.hintColor),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            for (final m in r.matches) _matchTile(t, m),
          ],
        ),
      ),
    );
  }

  Widget _matchTile(ThemeData t, RecipeMatch m) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(m.titleZh),
    subtitle: Text(
      '${m.film}'
      '${m.matchedTags.isEmpty ? "" : " · 命中 ${m.matchedTags.join("、")}"}',
      style: t.textTheme.bodySmall,
    ),
    trailing: const Icon(Icons.chevron_right, size: 20),
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            RecipeDetailPage(repository: widget.repository, recipeId: m.id),
      ),
    ),
  );

  Widget _kv(ThemeData t, String k, String v) => Padding(
    padding: const EdgeInsets.only(bottom: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 76,
          child: Text(
            k,
            style: t.textTheme.bodySmall?.copyWith(color: t.hintColor),
          ),
        ),
        Expanded(child: Text(v, style: t.textTheme.bodySmall)),
      ],
    ),
  );

  static String _pct(double v) => '${(v * 100).toStringAsFixed(1)}%';
}
