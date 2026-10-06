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
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/frame_layouts.g.dart';
import '../../core/output_registry.dart';
import '../../core/watermark.dart';
import 'frame_painter.dart';
import 'watermark_painter.dart';

/// 成片的文件名前缀。
///
/// 保存时固定用它，**导入时也用它判断"这张是不是本应用的成片"** ——
/// 用户很容易把自己的成片再选进来，那样会套出两层水印。
const String outputBaseName = 'film_recipe';

/// 成片写入系统相册时的相册名。
const String outputAlbum = '胶片配方顾问';

/// 风格分组。与源实现 `import.js` 的 four 组一致：
/// classic 经典白边 / art 艺术边框 / social 社交卡（soc*）/ polaroid 拍立得（pol*）。
const List<({String key, String label})> styleGroups = [
  (key: 'classic', label: '经典白边'),
  (key: 'art', label: '艺术边框'),
  (key: 'social', label: '社交卡'),
  (key: 'polaroid', label: '拍立得'),
];

/// 分组 → 卡片清单。
///
/// 源实现在模块层按 key 前缀切分：`pol*` 归拍立得，其余归社交卡。
/// 进页默认选**拍立得**（2026-09-30 拍板），且默认款 = 该组第一张卡
/// （新增款一律排该组第一位，故新款自动成为默认款）。
List<({String key, String label})> framesOf(String group) {
  switch (group) {
    case 'art':
      return [for (final f in artFrames) (key: f.key, label: f.label)];
    case 'social':
      return [
        for (final f in socialFrames)
          if (!f.key.startsWith('pol')) (key: f.key, label: f.label),
      ];
    case 'polaroid':
      return [
        for (final f in socialFrames)
          if (f.key.startsWith('pol')) (key: f.key, label: f.label),
      ];
    default:
      return const [];
  }
}

/// 默认分组与默认款（与源实现一致）。
const String defaultStyleGroup = 'polaroid';

String defaultFrameKeyOf(String group) {
  final list = framesOf(group);
  return list.isEmpty ? '' : list.first.key;
}

/// 某款素材图的 asset 路径。
///
/// ⚠️ 手写拍立得（8 款）在 `SOCIAL_FRAMES` 里的 file 字段写的是 `pol-write-base.jpg`
/// （只是备注名，文件不存在），真正的底图由布局表的 `baseFile` 指定
/// （`pol-write-base-2.jpg`）。**以布局表为准**，否则这 8 款会加载失败。
String? spriteAssetOf(String group, String frameKey) {
  if (group == 'art') {
    final f = artFrames.where((x) => x.key == frameKey).firstOrNull;
    return f == null ? null : 'assets/frames/art/${f.file}';
  }
  final f = socialFrames.where((x) => x.key == frameKey).firstOrNull;
  if (f == null) return null;
  final layout = socialFrameLayouts[frameKey];
  final base = layout?['baseFile'];
  return 'assets/frames/social/${base is String && base.isNotEmpty ? base : f.file}';
}

/// 某款的手写文字条 asset 路径；无文字层返回 null。
String? textAssetOf(String frameKey) {
  final layout = socialFrameLayouts[frameKey];
  final tl = layout?['textLayer'];
  if (tl is! Map) return null;
  final file = tl['file'];
  return file is String && file.isNotEmpty
      ? 'assets/frames/social/$file'
      : null;
}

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

  /// **原始**照片尺寸。
  ///
  /// ⚠️ 必须与 `_photo` 分开保存。`_ensurePhotoFor` 会把 `_photo` 重解码成
  /// 「绘制尺寸」，若计划仍从 `_photo.width/height` 取源尺寸，就会形成反馈环：
  /// 每重建一次计划都把上一次的绘制尺寸当成新的源尺寸 → 照片越缩越小
  /// （实测多次切组/拖动后收敛到 100×88）。
  int _sourceWidth = 0;
  int _sourceHeight = 0;

  /// 解码竞态令牌：慢的那次解码回来时若已过期就丢弃。
  int _decodeToken = 0;

  /// 成片尺寸记录（用于识别「把自己的成片再导入」）。
  final OutputRegistry _outputs = OutputRegistry();

  String _borderWidth = 'medium';

  /// 边框内照片的拖动选位（-0.5 ~ 0.5，仅可拖动款生效）。
  double _panX = 0;
  double _panY = 0;
  bool _showTime = true;
  bool _showParams = true;
  String _author = '';
  String _cameraModel = '';
  String _paramsText = '';

  /// 当前分组与选中款。
  String _styleGroup = defaultStyleGroup;
  late String _frameKey = defaultFrameKeyOf(defaultStyleGroup);

  /// 素材图（边框 sprite）与手写文字条。
  ui.Image? _sprite;
  ui.Image? _textImage;
  int _spriteToken = 0;

  /// 经典白边的计划；非经典分组为 null。
  WatermarkPlan? _plan;

  /// 边框分组的计划（三个分组共用同一结构）。
  Map<String, Object?>? _framePlan;

  String? _savedPath;
  bool _savedInGallery = false;
  String? _galleryError;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadLogo();
    _outputs.load();
  }

  @override
  void dispose() {
    _photo?.dispose();
    _logo?.dispose();
    _sprite?.dispose();
    _textImage?.dispose();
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
    // 目标宽度上限 = 源宽：**绝不放大**，否则会虚构分辨率（源实现同理）
    final want = math.min(drawnWidth.ceil(), _sourceWidth);
    if (want <= 0) return;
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

      // 选择器返回的 name 因平台而异（Android 实测给的是 MediaStore 的 ID 名，
      // 如 1000079626.png，**不是**展示名）—— 所以文件名只当作辅助判据。
      debugPrint('[IMPORT] 选择器返回 name="${picked.name}" path="${picked.path}"');

      final bytes = await picked.readAsBytes();
      // 先按原尺寸解一张，才能算出计划与判断尺寸；随后会按窗口尺寸重解
      final img = await _decodeAt(bytes, null);
      if (!mounted) {
        img.dispose();
        return;
      }

      // ⚠️ 成片识别必须**在解码之后**做尺寸判据 —— 文件名在 Android 上不可靠。
      //    两条判据任一命中就问一句；误判代价只是多问一次，不会损坏任何东西。
      final byName = isOwnOutputName(picked.name);
      final bySize = _outputs.matches(img.width, img.height);
      debugPrint(
        '[IMPORT] 成片判据：文件名=$byName 尺寸=$bySize '
        '(${img.width}x${img.height})',
      );
      if (byName || bySize) {
        final go = await _confirmRewatermark();
        if (go != true) {
          img.dispose();
          return;
        }
      }

      _photoBytes = bytes;
      _photoDecodedFor = null;
      _photo?.dispose();
      setState(() {
        _photo = img;
        _sourceWidth = img.width;
        _sourceHeight = img.height;
      });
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
        '它看起来是本应用导出的成片（文件名或尺寸与本机记录一致），'
        '里面可能已经带了一层水印边框。再加一层会出现两条水印。\n\n'
        '确定仍要继续吗？',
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

  /// 切换风格分组。切组时选中该组第一张卡（源实现口径）。
  void _selectGroup(String group) {
    if (group == _styleGroup) return;
    setState(() {
      _styleGroup = group;
      _frameKey = defaultFrameKeyOf(group);
    });
    _loadSprite();
    _rebuildPlan();
  }

  /// 选择某一款。
  void _selectFrame(String key) {
    if (key == _frameKey) return;
    setState(() => _frameKey = key);
    _loadSprite();
    _rebuildPlan();
  }

  /// 加载当前款的素材图（以及手写文字条）。
  ///
  /// 源实现在云存储按需下载 + 本地缓存；APP 侧素材内置，直接读 asset。
  Future<void> _loadSprite() async {
    if (_styleGroup == 'classic') return;
    final path = spriteAssetOf(_styleGroup, _frameKey);
    if (path == null) return;
    final token = ++_spriteToken;
    try {
      final data = await DefaultAssetBundle.of(context).load(path);
      final img = await _decodeAt(data.buffer.asUint8List(), null);
      if (!mounted || token != _spriteToken) {
        img.dispose();
        return;
      }

      ui.Image? text;
      final textPath = textAssetOf(_frameKey);
      if (textPath != null) {
        try {
          final tb = await DefaultAssetBundle.of(context).load(textPath);
          text = await _decodeAt(tb.buffer.asUint8List(), null);
        } catch (_) {
          // 文字条缺失不该让整款不可用：源实现按"素材失败"处理并提示，
          // 这里退化为不画文字条（底图仍在），并在界面上标注。
        }
      }

      if (!mounted || token != _spriteToken) {
        img.dispose();
        text?.dispose();
        return;
      }
      setState(() {
        _sprite?.dispose();
        _sprite = img;
        _textImage?.dispose();
        _textImage = text;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '边框素材加载失败：$e');
    }
  }

  void _rebuildPlan() {
    if (_photo == null || _sourceWidth <= 0 || _sourceHeight <= 0) return;

    // ⚠️ 一律用**原始**尺寸构建计划，绝不能用 _photo 的当前尺寸（它是绘制尺寸）
    final imgW = _sourceWidth;
    final imgH = _sourceHeight;

    if (_styleGroup == 'classic') {
      final plan = buildWatermarkPlan({
        'borderWidth': _borderWidth,
        'sourceWidth': imgW,
        'sourceHeight': imgH,
        'authorName': _author,
        'cameraModel': _cameraModel,
        'paramsText': _paramsText,
        'showTime': _showTime,
        'showParams': _showParams,
        'sourceType': 'jpg',
        'sourceOrientation': 'up',
      });
      setState(() {
        _plan = plan;
        _framePlan = null;
      });
      // 解析度对齐：按计划里的实际绘制尺寸重新解码，
      // 避免 drawImageRect 做大幅降采样而糊掉（见 _decodeAt 注释）。
      _ensureLogoFor(plan.brandLogoWidth);
      _ensurePhotoFor(plan.photoWidth);
      return;
    }

    final layout = _styleGroup == 'art'
        ? artFrameLayouts[_frameKey]
        : socialFrameLayouts[_frameKey];
    if (layout == null) return;

    final opts = <String, Object?>{
      'frameKey': _frameKey,
      'frameLayout': layout,
      'sourceWidth': imgW,
      'sourceHeight': imgH,
      'sourceType': 'jpg',
      'sourceOrientation': 'up',
      'panX': _panX,
      'panY': _panY,
    };
    try {
      final plan = _styleGroup == 'art'
          ? buildArtFramePlan(opts).toJson()
          : buildSocialFramePlan(opts).toJson();
      setState(() {
        _plan = null;
        _framePlan = plan;
      });
      final pw = (plan['photoWidth'] as num).toDouble();
      _ensurePhotoFor(pw);
    } on FormatException catch (e) {
      setState(() => _error = '${e.message}（款式 $_frameKey）');
    }
  }

  /// 当前计划的画布尺寸（经典与边框两种来源）。
  double get _canvasWidth =>
      _plan?.canvasWidth ??
      ((_framePlan?['canvasWidth'] as num?)?.toDouble() ?? 0);
  double get _canvasHeight =>
      _plan?.canvasHeight ??
      ((_framePlan?['canvasHeight'] as num?)?.toDouble() ?? 0);

  bool get _hasPlan => _plan != null || _framePlan != null;

  /// 当前款是否允许拖动选位（计划里由布局的 draggablePhoto 决定）。
  bool get _panEnabled =>
      _framePlan != null && _framePlan!['panEnabled'] == true;

  double get _outputScale =>
      _plan?.outputScale ??
      ((_framePlan?['outputScale'] as num?)?.toDouble() ?? 1);

  /// 预览与导出**共用同一个画笔**，保证所见即所得。
  CustomPainter _painterFor(
    WatermarkPlan? classic,
    Map<String, Object?>? frame,
  ) {
    if (classic != null) {
      return WatermarkPainter(plan: classic, photo: _photo, brandLogo: _logo);
    }
    return FramePainter(
      plan: frame!,
      photo: _photo,
      sprite: _sprite,
      textImage: _textImage,
    );
  }

  Future<void> _save() async {
    final classic = _plan;
    final frame = _framePlan;
    if (classic == null && frame == null) return;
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
      final w = _canvasWidth.round();
      final h = _canvasHeight.round();
      final recorder = ui.PictureRecorder();
      _painterFor(
        classic,
        frame,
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

      // 记下这次成片的尺寸，供「再导入自己的成片」识别用
      await _outputs.remember(_canvasWidth.round(), _canvasHeight.round());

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

          if (!_hasPlan)
            FilledButton.icon(
              onPressed: _busy ? null : _pick,
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('从相册选择照片'),
            )
          else ...[
            // ── 预览 ──
            // 可拖动款（悬浮出框 / 带 draggablePhoto 的款）支持拖动选位：
            // 源实现口径是「方窗 + 非方图时有裁切余量，由用户选择保留哪一块」。
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: AspectRatio(
                  aspectRatio: _canvasWidth / _canvasHeight,
                  child: GestureDetector(
                    onPanUpdate: _panEnabled
                        ? (d) {
                            final size = context.size;
                            final w = size?.width ?? 1;
                            final h = size?.height ?? 1;
                            setState(() {
                              _panX = (_panX - d.delta.dx / w).clamp(-0.5, 0.5);
                              _panY = (_panY - d.delta.dy / h).clamp(-0.5, 0.5);
                            });
                            _rebuildPlan();
                          }
                        : null,
                    child: CustomPaint(
                      painter: _painterFor(_plan, _framePlan),
                      size: Size(_canvasWidth, _canvasHeight),
                    ),
                  ),
                ),
              ),
            ),
            if (_panEnabled)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Center(
                  child: Text(
                    '可拖动画面选择保留的位置',
                    style: t.textTheme.bodySmall?.copyWith(color: t.hintColor),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                '${_canvasWidth.round()} × ${_canvasHeight.round()} px'
                '${_outputScale < 1 ? "（已按画布上限等比缩小）" : ""}',
                style: t.textTheme.bodySmall?.copyWith(color: t.hintColor),
              ),
            ),
            const SizedBox(height: 16),

            // ── 风格分组 ──
            Text('风格', style: t.textTheme.titleSmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final g in styleGroups)
                  ChoiceChip(
                    label: Text(g.label),
                    selected: _styleGroup == g.key,
                    onSelected: (_) => _selectGroup(g.key),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            // ── 款式（仅边框分组）──
            if (_styleGroup != 'classic') ...[
              Text('款式', style: t.textTheme.titleSmall),
              const SizedBox(height: 6),
              SizedBox(
                height: 86,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: framesOf(_styleGroup).length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final f = framesOf(_styleGroup)[i];
                    final selected = f.key == _frameKey;
                    return InkWell(
                      onTap: () => _selectFrame(f.key),
                      child: Container(
                        width: 76,
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            width: selected ? 2 : 1,
                            color: selected
                                ? t.colorScheme.primary
                                : t.dividerColor,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Expanded(
                              child: Center(
                                child: Text(
                                  f.label,
                                  textAlign: TextAlign.center,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.textTheme.labelSmall,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],

            // ── 经典白边专属选项 ──
            if (_styleGroup == 'classic') ...[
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
            ],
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
