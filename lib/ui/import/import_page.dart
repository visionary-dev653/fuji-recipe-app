/// 「导入照片」页：选一张照片 → 加水印边框 → 预览 → 保存到本机。
///
/// 迁移自小程序 `subpackages/capture/pages/import`。
///
/// 版面与几何**全部**来自已差分测试的 `lib/core/watermark.dart`
/// （`buildWatermarkPlan` + `buildFooterLayout`），本页只负责交互与落盘。
///
/// 与源实现的范围差异（写在这里避免误判为缺陷）：
/// - **只做经典白边**（源实现的 `styleGroup='classic'`）。艺术边框 / 社交卡 /
///   拍立得（共 33 款素材贴图）尚未迁移 —— 它们依赖 `artFrameLayouts` /
///   `socialFrameLayouts` 几何表与素材图，是独立的一块。
/// - 分享码位置留空：小程序码属于微信生态，Flutter 侧没有对应物
///   （源实现里它也只是分享入口，不是成片内容）。
/// - 保存落到 App 文档目录；写系统相册需要额外插件权限，尚未接入。
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/watermark.dart';
import 'watermark_painter.dart';

/// 成片的文件名前缀。
///
/// 保存时固定用它，**导入时也用它判断"这张是不是本应用的成片"** ——
/// 用户很容易把自己的成片再选进来，那样会套出两层水印。
const String outputBaseName = 'film_recipe';

/// 成片写入系统相册时的相册名。
const String outputAlbum = '胶片配方顾问';

/// 该文件名是否像本应用的成片。
bool isOwnOutputName(String name) {
  final lower = name.toLowerCase();
  return lower.startsWith(outputBaseName) && lower.endsWith('.png');
}

class ImportPage extends StatefulWidget {
  const ImportPage({super.key, this.picker});

  /// 图片选择器。测试可注入，避免真实拉起系统相册。
  final ImagePicker? picker;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  late final ImagePicker _picker = widget.picker ?? ImagePicker();

  ui.Image? _photo;
  ui.Image? _logo;

  /// logo 源字节（用于按绘制尺寸重新解码）与当前解码目标宽度。
  Uint8List? _logoBytes;
  int? _logoDecodedFor;

  /// 照片源字节与当前解码目标宽度。
  Uint8List? _photoBytes;
  int? _photoDecodedFor;

  /// 解码竞态令牌：慢的那次解码回来时若已过期就丢弃。
  int _decodeToken = 0;

  String _borderWidth = 'medium';
  bool _showTime = true;
  bool _showParams = true;
  String _author = '';
  String _cameraModel = '';
  String _paramsText = '';

  WatermarkPlan? _plan;
  String? _savedPath;
  bool _savedInGallery = false;
  String? _galleryError;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadLogo();
  }

  @override
  void dispose() {
    _photo?.dispose();
    _logo?.dispose();
    super.dispose();
  }

  Future<void> _loadLogo() async {
    try {
      final data = await DefaultAssetBundle.of(context)
          .load('assets/brand/fujifilm-logo.png');
      _logoBytes = data.buffer.asUint8List();
      // 先按一个够用的尺寸解码；真正常用的是 _ensureLogoFor（按绘制尺寸）
      await _ensureLogoFor(512);
    } catch (_) {
      // logo 缺失不影响成片主体，静默留白
    }
  }

  /// 按**目标尺寸**解码图片。
  ///
  /// ⚠️ 这一步不是优化，是**画质的关键**：Flutter 的 `drawImageRect` 不做
  /// mipmap 多级降采样，把 1504px 的 logo 一次性画到 317px 只会采样少量源像素，
  /// 细节全丢（实测商标糊成一团）。而解码器的 `targetWidth` 走的是带正确滤波的
  /// 缩放通路，先解到接近目标尺寸，绘制时就只剩很小的缩放。
  static Future<ui.Image> _decodeAt(Uint8List bytes, int? targetWidth) async {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: targetWidth,
    );
    final frame = await codec.getNextFrame();
    final image = frame.image;
    codec.dispose();
    return image;
  }

  /// 确保 logo 的解码尺寸匹配当前绘制尺寸。
  Future<void> _ensureLogoFor(double drawnWidth) async {
    final bytes = _logoBytes;
    if (bytes == null || drawnWidth <= 0) return;
    final want = drawnWidth.ceil();
    if (_logoDecodedFor != null && (_logoDecodedFor! - want).abs() <= 24) {
      return;
    }
    try {
      final img = await _decodeAt(bytes, want);
      if (!mounted) {
        img.dispose();
        return;
      }
      _logo?.dispose();
      _logoDecodedFor = want;
      setState(() => _logo = img);
    } catch (_) {
      // 忽略：logo 缺失不影响成片主体
    }
  }

  /// 确保照片的解码尺寸与窗口尺寸匹配（同一个画质问题）。
  Future<void> _ensurePhotoFor(double drawnWidth, {bool force = false}) async {
    final bytes = _photoBytes;
    if (bytes == null || drawnWidth <= 0) return;
    final want = drawnWidth.ceil();
    if (!force &&
        _photoDecodedFor != null &&
        (_photoDecodedFor! - want).abs() <= (_photoDecodedFor! * 0.15)) {
      return;
    }
    final token = ++_decodeToken;
    try {
      final img = await _decodeAt(bytes, want);
      if (!mounted || token != _decodeToken) {
        img.dispose();
        return;
      }
      _photo?.dispose();
      _photoDecodedFor = want;
      setState(() => _photo = img);
    } catch (_) {
      // 忽略：保留上一张
    }
  }

  Future<void> _pick() async {
    setState(() {
      _busy = true;
      _error = null;
      _savedPath = null;
    });
    try {
      final picked = await _picker.pickImage(source: ImageSource.gallery);
      if (picked == null) return;

      // ⚠️ 用户很容易把**本应用的成片**再选进来，那样会套出两层水印。
      //    成片的文件名由本应用固定生成（见 _save 的 outputBaseName），
      //    所以文件名是可靠的判据 —— 命中就明确问一句，而不是默默叠上去。
      if (isOwnOutputName(picked.name)) {
        final go = await _confirmRewatermark();
        if (go != true) return;
      }

      final bytes = await picked.readAsBytes();
      _photoBytes = bytes;
      _photoDecodedFor = null;

      // 先按原尺寸解一张，才能算出计划；随后 _rebuildPlan 会按窗口尺寸重解
      final img = await _decodeAt(bytes, null);
      _photo?.dispose();
      if (!mounted) {
        img.dispose();
        return;
      }
      setState(() => _photo = img);
      _rebuildPlan();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 成片导入前的二次确认。
  Future<bool?> _confirmRewatermark() => showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('这张已经是成片了'),
      content: const Text(
        '它在文件名上与「导入照片」的成片一致，里面可能已经带了一层水印边框。'
        '再加一层会出现两条水印。\n\n确定仍要继续吗？',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('换一张'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('继续加边框'),
        ),
      ],
    ),
  );

  void _rebuildPlan() {
    final img = _photo;
    if (img == null) return;
    final plan = buildWatermarkPlan({
      'borderWidth': _borderWidth,
      'sourceWidth': img.width,
      'sourceHeight': img.height,
      'authorName': _author,
      'cameraModel': _cameraModel,
      'paramsText': _paramsText,
      'showTime': _showTime,
      'showParams': _showParams,
      'sourceType': 'jpg',
      'sourceOrientation': 'up',
    });
    setState(() => _plan = plan);

    // 解析度对齐：按计划里的实际绘制尺寸重新解码，
    // 避免 drawImageRect 做大幅降采样而糊掉（见 _decodeAt 注释）。
    _ensureLogoFor(plan.brandLogoWidth);
    _ensurePhotoFor(plan.photoWidth);
  }

  Future<void> _save() async {
    final plan = _plan;
    if (plan == null) return;
    setState(() {
      _busy = true;
      _error = null;
      // 清掉上一次的结果，避免把旧状态当成本次结果
      _savedPath = null;
      _savedInGallery = false;
      _galleryError = null;
    });
    try {
      // **离屏按精确画布尺寸渲染**，而不是截取预览控件：
      // 预览是按容器宽度缩放显示的，用 `RepaintBoundary.toImage(pixelRatio:)`
      // 反推会引入 ±1px 的取整误差（实测 860×764 的计划出成 860×765）。
      // 两者的版面都来自同一个 plan + painter，内容一致。
      final w = plan.canvasWidth.round();
      final h = plan.canvasHeight.round();
      final recorder = ui.PictureRecorder();
      WatermarkPainter(
        plan: plan,
        photo: _photo,
        brandLogo: _logo,
      ).paint(Canvas(recorder), Size(w.toDouble(), h.toDouble()));
      final picture = recorder.endRecording();
      final out = await picture.toImage(w, h);
      picture.dispose();
      final data = await out.toByteData(format: ui.ImageByteFormat.png);
      out.dispose();
      if (data == null) throw StateError('编码失败');

      final bytes = data.buffer.asUint8List();

      // 1) 落一份到 App 文档目录：作为**不依赖权限**的兜底，
      //    即便相册写入被拒，成片也不会凭空消失。
      final dir = await getApplicationDocumentsDirectory();
      final file = File(
        '${dir.path}/${outputBaseName}_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(bytes, flush: true);

      // 2) 写系统相册，用户才真正拿得到。
      //    失败不当作致命错误：给明确的下一步（去设置里开权限），
      //    同时把兜底路径也告诉用户。
      var inGallery = false;
      String? galleryError;
      try {
        final granted = await Gal.hasAccess(toAlbum: true);
        if (!granted) await Gal.requestAccess(toAlbum: true);
        // 落到独立相册：既方便用户区分自己的照片，也降低"把成片再选进来"
        // 的概率（相册分组后一眼能看出这是应用产出）
        await Gal.putImageBytes(
          bytes,
          name: outputBaseName,
          album: outputAlbum,
        );
        inGallery = true;
      } on GalException catch (e) {
        galleryError = switch (e.type) {
          GalExceptionType.accessDenied => '没有相册写入权限',
          GalExceptionType.notEnoughSpace => '设备存储空间不足',
          GalExceptionType.notSupportedFormat => '该格式相册不支持',
          _ => '相册写入失败',
        };
      } catch (_) {
        galleryError = '相册写入失败';
      }

      if (mounted) {
        setState(() {
          _savedPath = file.path;
          _savedInGallery = inGallery;
          _galleryError = galleryError;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final plan = _plan;

    return Scaffold(
      appBar: AppBar(title: const Text('导入照片')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            '选一张照片，加上胶片水印边框。全程在本机绘制，不上传。',
            style: t.textTheme.bodyMedium?.copyWith(color: t.hintColor),
          ),
          const SizedBox(height: 14),

          if (plan == null)
            FilledButton.icon(
              onPressed: _busy ? null : _pick,
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('从相册选择照片'),
            )
          else ...[
            // ── 预览 ──
            Center(
              child: RepaintBoundary(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: AspectRatio(
                    aspectRatio: plan.canvasWidth / plan.canvasHeight,
                    child: CustomPaint(
                      painter: WatermarkPainter(
                        plan: plan,
                        photo: _photo,
                        brandLogo: _logo,
                      ),
                      size: Size(plan.canvasWidth, plan.canvasHeight),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                '${plan.canvasWidth.round()} × ${plan.canvasHeight.round()} px'
                '${plan.outputScale < 1 ? "（已按画布上限等比缩小）" : ""}',
                style: t.textTheme.bodySmall?.copyWith(color: t.hintColor),
              ),
            ),
            const SizedBox(height: 16),

            // ── 选项 ──
            Text('边框', style: t.textTheme.titleSmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: borderWidths.entries
                  .map(
                    (e) => ChoiceChip(
                      label: Text(e.value.label),
                      selected: _borderWidth == e.key,
                      onSelected: (_) {
                        _borderWidth = e.key;
                        _rebuildPlan();
                      },
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),

            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _showTime,
              onChanged: (v) {
                _showTime = v;
                _rebuildPlan();
              },
              title: const Text('显示拍摄时间'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _showParams,
              onChanged: (v) {
                _showParams = v;
                _rebuildPlan();
              },
              title: const Text('显示参数'),
            ),

            _field(t, '机型', _cameraModel, (v) {
              _cameraModel = v;
              _rebuildPlan();
            }),
            _field(t, '参数', _paramsText, (v) {
              _paramsText = v;
              _rebuildPlan();
            }),
            _field(t, '作者署名', _author, (v) {
              _author = v;
              _rebuildPlan();
            }),

            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _save,
                    icon: const Icon(Icons.save_alt),
                    label: const Text('保存成片'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _pick,
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('换一张'),
                  ),
                ),
              ],
            ),
          ],

          if (_busy) ...[
            const SizedBox(height: 18),
            const Center(child: CircularProgressIndicator()),
          ],

          if (_error != null) ...[
            const SizedBox(height: 14),
            Card(
              color: t.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '出错：$_error',
                  style: TextStyle(color: t.colorScheme.onErrorContainer),
                ),
              ),
            ),
          ],

          if (_savedPath != null) ...[
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _savedInGallery
                              ? Icons.check_circle
                              : Icons.info_outline,
                          size: 18,
                          color: _savedInGallery
                              ? Colors.green
                              : t.colorScheme.tertiary,
                        ),
                        const SizedBox(width: 6),
                        Text(_savedInGallery ? '已保存到系统相册' : '已保存到本机（未写入相册）'),
                      ],
                    ),
                    if (_galleryError != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        '$_galleryError。可在系统设置里为本应用开启相册权限后重试。',
                        style: t.textTheme.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text('文件位置', style: t.textTheme.labelSmall),
                    SelectableText(
                      _savedPath!,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _field(
    ThemeData t,
    String label,
    String value,
    ValueChanged<String> onChanged,
  ) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: TextFormField(
      initialValue: value,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
      onChanged: onChanged,
    ),
  );
}
