/// 「导入照片」页：选一张照片 → 加水印边框 → 预览 → 保存到本机。
///
/// 迁移自小程序 `subpackages/capture/pages/import`。
///
/// 版面与几何**全部**来自已差分测试的 `lib/core/watermark.dart`
/// （`buildWatermarkPlan` + `buildFooterLayout`），本页只负责交互与落盘。
///
/// 提供经典白边、社交卡与拍立得，款式缩略图直接复用原始素材。
/// 与源实现的范围差异：
/// - 分享码位置留空：小程序码属于微信生态，Flutter 侧没有对应物
///   （源实现里它也只是分享入口，不是成片内容）。
/// - 保存结果同时呈现本机文件与系统相册的实际写入状态。
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/frame_layouts.g.dart';
import '../../core/output_registry.dart';
import '../../core/photo_metadata.dart';
import '../../core/watermark.dart';
import '../app_motion.dart';
import '../app_theme.dart';
import '../app_widgets.dart';
import 'frame_painter.dart';
import 'photo_geometry.dart';
import 'watermark_painter.dart';

/// 成片的文件名前缀。
///
/// 保存时固定用它，**导入时也用它判断"这张是不是本应用的成片"** ——
/// 用户很容易把自己的成片再选进来，那样会套出两层水印。
const String outputBaseName = 'film_recipe';

/// 成片写入系统相册时的相册名。
const String outputAlbum = '胶片配方顾问';

/// 编辑器展示的三个风格分组。艺术边框仅保留底层素材兼容，不再提供入口。
const List<({String key, String label})> styleGroups = [
  (key: 'classic', label: '经典白边'),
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
  const ImportPage({
    super.key,
    this.picker,
    this.imageDecoder,
    this.outputRegistry,
    this.metadataReader,
  });

  /// 图片选择器。测试可注入，避免真实拉起系统相册。
  final ImagePicker? picker;

  /// 解码与持久化是异步 IO 边界，可注入以复现慢请求与失败。
  final Future<ui.Image> Function(Uint8List bytes, int? targetWidth)?
  imageDecoder;
  final OutputRegistry? outputRegistry;

  /// 读取所选文件的真实拍摄信息；测试可控制此异步边界。
  final Future<PhotoMetadata> Function(Uint8List bytes)? metadataReader;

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
  int _logoDecodeToken = 0;
  int? _logoPendingWidth;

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
  int? _photoPendingWidth;
  Uint8List? _photoPendingBytes;

  /// 成片尺寸记录（用于识别「把自己的成片再导入」）。
  late final OutputRegistry _outputs =
      widget.outputRegistry ?? OutputRegistry();
  late final Future<void> _outputsReady;
  bool _assetsInitialized = false;

  String _borderWidth = 'medium';
  final _categoryScroll = ScrollController(initialScrollOffset: 180);

  /// 边框内照片的拖动选位（-0.5 ~ 0.5，仅可拖动款生效）。
  double _panX = 0;
  double _panY = 0;
  bool _showParams = true;
  PhotoMetadata _metadata = PhotoMetadata.empty;

  /// 当前分组与选中款。
  String _styleGroup = defaultStyleGroup;
  late String _frameKey = defaultFrameKeyOf(defaultStyleGroup);

  /// 素材图（边框 sprite）与手写文字条。
  ui.Image? _sprite;
  ui.Image? _textImage;
  int _spriteToken = 0;
  bool _spriteLoading = false;
  String? _spriteError;
  String? _loadedSpriteKey;

  /// 经典白边的计划；非经典分组为 null。
  WatermarkPlan? _plan;

  /// 边框分组的计划（三个分组共用同一结构）。
  Map<String, Object?>? _framePlan;

  String? _savedPath;
  bool _savedInGallery = false;
  bool _dirtySinceSave = false;
  String? _galleryError;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _outputsReady = _outputs.load().catchError((Object error) {
      debugPrint('[IMPORT] 成片记录读取失败：$error');
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_assetsInitialized) return;
    _assetsInitialized = true;
    // 读取继承的 AssetBundle 必须等依赖可用；默认款无需用户切组即可就绪。
    _loadLogo();
    _loadSprite();
  }

  @override
  void dispose() {
    ++_decodeToken;
    ++_logoDecodeToken;
    ++_spriteToken;
    _categoryScroll.dispose();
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
      if (!mounted) return;
      _logoBytes = data.buffer.asUint8List();
      // 先按一个够用的尺寸解码；真正常用的是 _ensureLogoFor（按绘制尺寸）
      await _ensureLogoFor(_plan?.brandLogoWidth ?? 512);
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
  Future<ui.Image> _decodeAt(Uint8List bytes, int? targetWidth) async {
    final decoder = widget.imageDecoder;
    if (decoder != null) return decoder(bytes, targetWidth);
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: targetWidth,
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  /// 确保 logo 的解码尺寸匹配当前绘制尺寸。
  Future<void> _ensureLogoFor(double drawnWidth) async {
    final bytes = _logoBytes;
    if (bytes == null || drawnWidth <= 0) return;
    final want = drawnWidth.ceil();
    if (_logoPendingWidth == want) return;
    final token = ++_logoDecodeToken;
    _logoPendingWidth = null;
    if (_logoDecodedFor != null && (_logoDecodedFor! - want).abs() <= 24) {
      return;
    }
    _logoPendingWidth = want;
    try {
      final img = await _decodeAt(bytes, want);
      if (!mounted || token != _logoDecodeToken) {
        img.dispose();
        return;
      }
      _logo?.dispose();
      _logoDecodedFor = want;
      setState(() => _logo = img);
    } catch (_) {
      // 忽略：logo 缺失不影响成片主体
    } finally {
      if (token == _logoDecodeToken) _logoPendingWidth = null;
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
        _photoPendingWidth == want &&
        identical(_photoPendingBytes, bytes)) {
      return;
    }
    // 即使重用当前解码，也必须让上一尺寸的慢请求失效。
    final token = ++_decodeToken;
    _photoPendingWidth = null;
    _photoPendingBytes = null;
    if (!force &&
        _photoDecodedFor != null &&
        (_photoDecodedFor! - want).abs() <= (_photoDecodedFor! * 0.15)) {
      return;
    }
    _photoPendingWidth = want;
    _photoPendingBytes = bytes;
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
    } finally {
      if (token == _decodeToken) {
        _photoPendingWidth = null;
        _photoPendingBytes = null;
      }
    }
  }

  Future<void> _pick() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _savedPath = null;
      _savedInGallery = false;
      _dirtySinceSave = false;
    });
    try {
      final picked = await _picker.pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;

      // 选择器返回的 name 因平台而异（Android 实测给的是 MediaStore 的 ID 名，
      // 如 1000079626.png，**不是**展示名）—— 所以文件名只当作辅助判据。
      debugPrint('[IMPORT] 选择器返回 name="${picked.name}" path="${picked.path}"');

      final bytes = await picked.readAsBytes();
      await _outputsReady;
      if (!mounted) return;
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
        if (!mounted || go != true) {
          img.dispose();
          return;
        }
      }

      // 读取用户本次选择的原文件。解析放在后台，不对成片或缩略图猜测参数。
      PhotoMetadata metadata;
      try {
        metadata =
            await (widget.metadataReader?.call(bytes) ??
                readPhotoMetadata(bytes));
      } catch (_) {
        // EXIF 缺失或损坏不影响照片导入，必须清空而不是沿用上一张。
        metadata = PhotoMetadata.empty;
      }
      if (!mounted) {
        img.dispose();
        return;
      }

      _photoBytes = bytes;
      ++_decodeToken;
      _photoPendingWidth = null;
      _photoPendingBytes = null;
      _photoDecodedFor = null;
      _photo?.dispose();
      setState(() {
        _photo = img;
        _metadata = metadata;
        _sourceWidth = img.width;
        _sourceHeight = img.height;
        _panX = 0;
        _panY = 0;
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
    if (_busy || group == _styleGroup) return;
    setState(() {
      _styleGroup = group;
      _frameKey = defaultFrameKeyOf(group);
      _panX = 0;
      _panY = 0;
      _error = null;
    });
    _loadSprite();
    _rebuildPlan();
  }

  /// 选择某一款。
  void _selectFrame(String key) {
    if (_busy || key == _frameKey) return;
    setState(() {
      _frameKey = key;
      _panX = 0;
      _panY = 0;
      _error = null;
    });
    _loadSprite();
    _rebuildPlan();
  }

  /// 加载当前款的素材图（以及手写文字条）。
  ///
  /// 源实现在云存储按需下载 + 本地缓存；APP 侧素材内置，直接读 asset。
  Future<void> _loadSprite() async {
    final token = ++_spriteToken;
    final group = _styleGroup;
    final frameKey = _frameKey;
    final path = spriteAssetOf(group, frameKey);
    final textPath = textAssetOf(frameKey);
    final bundle = DefaultAssetBundle.of(context);
    final previousSprite = _sprite;
    final previousText = _textImage;
    setState(() {
      _sprite = null;
      _textImage = null;
      _loadedSpriteKey = null;
      _spriteError = null;
      _spriteLoading = group != 'classic';
    });
    previousSprite?.dispose();
    previousText?.dispose();
    if (group == 'classic') return;
    ui.Image? img;
    ui.Image? text;
    try {
      if (path == null) throw StateError('没有对应的边框素材');
      final data = await bundle.load(path);
      if (!mounted || token != _spriteToken) return;
      img = await _decodeAt(data.buffer.asUint8List(), null);
      if (!mounted || token != _spriteToken) return;
      if (textPath != null) {
        final tb = await bundle.load(textPath);
        if (!mounted || token != _spriteToken) return;
        text = await _decodeAt(tb.buffer.asUint8List(), null);
      }
      if (!mounted || token != _spriteToken) return;
      setState(() {
        _sprite = img;
        _textImage = text;
        _loadedSpriteKey = '$group/$frameKey';
        _spriteLoading = false;
      });
      // 所有权转交给页面，finally 只释放未提交或过期的临时图像。
      img = null;
      text = null;
    } catch (e) {
      if (mounted && token == _spriteToken) {
        debugPrint('[IMPORT] 边框素材加载失败：$e');
        setState(() {
          _spriteLoading = false;
          _spriteError = '边框素材加载失败，请重试。';
        });
      }
    } finally {
      img?.dispose();
      text?.dispose();
    }
  }

  void _rebuildPlan() {
    if (_photo == null || _sourceWidth <= 0 || _sourceHeight <= 0) return;

    // ⚠️ 一律用**原始**尺寸构建计划，绝不能用 _photo 的当前尺寸（它是绘制尺寸）
    final imgW = _sourceWidth;
    final imgH = _sourceHeight;

    if (_styleGroup == 'classic') {
      final plan = buildWatermarkPlan({
        'footerStyle': 'editorial',
        'borderWidth': _borderWidth,
        'sourceWidth': imgW,
        'sourceHeight': imgH,
        'authorName': _metadata.author,
        'cameraModel': _metadata.cameraModel,
        'lensModel': _metadata.lensModel,
        'paramsText': _metadata.paramsText,
        'showTime': false,
        'showParams': _showParams,
        'sourceType': 'jpg',
        'sourceOrientation': 'up',
      });
      setState(() {
        _plan = plan;
        _framePlan = null;
        if (_savedPath != null) _dirtySinceSave = true;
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
        if (_savedPath != null) _dirtySinceSave = true;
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

  bool get _frameReady =>
      _styleGroup == 'classic' ||
      (!_spriteLoading &&
          _spriteError == null &&
          _sprite != null &&
          _loadedSpriteKey == '$_styleGroup/$_frameKey');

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
      return WatermarkPainter.fujifilm(
        plan: classic,
        photo: _photo,
        brandLogo: _logo,
        lensModel: _metadata.lensModel,
      );
    }
    return FramePainter(
      plan: frame!,
      photo: _photo,
      sprite: _sprite,
      textImage: _textImage,
    );
  }

  Future<void> _save() async {
    if (_busy || !_frameReady) return;
    final classic = _plan;
    final frame = _framePlan;
    if (classic == null && frame == null) return;
    final w = _canvasWidth.round();
    final h = _canvasHeight.round();
    if (w <= 0 || h <= 0) return;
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
      final recorder = ui.PictureRecorder();
      _painterFor(
        classic,
        frame,
      ).paint(Canvas(recorder), Size(w.toDouble(), h.toDouble()));
      final picture = recorder.endRecording();
      ui.Image? out;
      ByteData? data;
      try {
        out = await picture.toImage(w, h);
        data = await out.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        out?.dispose();
        picture.dispose();
      }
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
      await _outputsReady;
      await _outputs.remember(w, h);

      if (mounted) {
        HapticFeedback.mediumImpact();
        setState(() {
          _savedPath = file.path;
          _savedInGallery = inGallery;
          _dirtySinceSave = false;
          _galleryError = galleryError;
        });
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                inGallery
                    ? '已保存到相册「$outputAlbum」'
                    : '已保存到本机（${galleryError ?? "未写入系统相册"}）',
              ),
              duration: const Duration(seconds: 3),
            ),
          );
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // 输入仅在自行避让键盘的设置弹层中，底页预览不随键盘缩小。
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        titleSpacing: 4,
        title: const Text(
          '照片边框',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        actions: [
          if (_hasPlan) ...[
            IconButton(
              tooltip: '换一张',
              onPressed: _busy ? null : _pick,
              icon: const Icon(Icons.photo_library_outlined),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: IconButton.filled(
                tooltip: '保存成片',
                style: IconButton.styleFrom(
                  foregroundColor: AppColors.of(context).isDark
                      ? const Color(0xFF121312)
                      : Colors.white,
                  disabledForegroundColor: AppColors.of(context).muted,
                ),
                onPressed: _busy || !_frameReady ? null : _save,
                icon: AnimatedIconSwap(
                  child: _busy
                      ? const SizedBox.square(
                          key: ValueKey('import-save-busy'),
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : _savedPath != null && _savedInGallery && !_dirtySinceSave
                      ? const Icon(
                          Icons.check_rounded,
                          key: ValueKey('import-save-done'),
                        )
                      : const Icon(
                          Icons.save_alt_rounded,
                          key: ValueKey('import-save-idle'),
                        ),
                ),
              ),
            ),
          ],
        ],
      ),
      body: SafeArea(
        top: false,
        child: ContentArrival(
          child: !_hasPlan
              ? _emptyEditor()
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final scale =
                        MediaQuery.textScalerOf(context).scale(12) / 12;
                    // 优先留给照片稳定的空间。小屏或大字仅在编辑面板内滚动。
                    final panelHeight = math.min(
                      220 + (scale - 1).clamp(0, 1.5) * 44,
                      constraints.maxHeight * 0.52,
                    );
                    return Column(
                      children: [
                        Expanded(child: _photoPreview()),
                        _previewTools(),
                        SizedBox(
                          height: panelHeight.toDouble(),
                          child: _editorPanel(),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }

  Widget _emptyEditor() => LayoutBuilder(
    builder: (context, constraints) {
      final p = AppColors.of(context);
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 88,
                  height: 104,
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(6),
                    border: p.isDark
                        ? Border.all(color: p.line, width: 0.8)
                        : null,
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x0D20201E),
                        blurRadius: 24,
                        offset: Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.add_photo_alternate_outlined,
                    size: 32,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  '为喜欢的照片，留一圈白',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: p.ink,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '经典白边、社交卡或拍立得',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _busy ? null : _pick,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('从相册选择照片'),
                ),
                if (_busy) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _photoPreview() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
    child: LayoutBuilder(
      builder: (context, constraints) {
        // 缩放只影响屏幕预览，导出继续使用原计划尺寸。
        final ratio = _canvasWidth / _canvasHeight;
        final width = math.min(
          math.min(constraints.maxWidth, 540.0),
          constraints.maxHeight * ratio,
        );
        final size = Size(width, width / ratio);
        return Center(
          child: DecoratedBox(
            decoration: const BoxDecoration(
              boxShadow: [
                BoxShadow(
                  color: Color(0x1220201E),
                  blurRadius: 24,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: SizedBox.fromSize(
              size: size,
              child: GestureDetector(
                onPanUpdate: _panEnabled && !_busy && _frameReady
                    ? (d) {
                        if (_busy || !_frameReady) return;
                        final pan = framePanAfterDrag(
                          plan: _framePlan!,
                          previewSize: size,
                          currentPan: Offset(_panX, _panY),
                          delta: d.delta,
                        );
                        setState(() {
                          _panX = pan.dx;
                          _panY = pan.dy;
                        });
                        _rebuildPlan();
                      }
                    : null,
                child: CustomPaint(
                  key: const ValueKey('import-photo-preview'),
                  painter: _painterFor(_plan, _framePlan),
                  size: size,
                ),
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _previewTools() {
    final p = AppColors.of(context);
    final message = _busy
        ? '正在处理照片…'
        : _spriteLoading
        ? '正在加载边框'
        : _spriteError != null
        ? '边框加载失败'
        : _error != null
        ? '处理失败，查看详情'
        : _savedPath != null
        ? (_dirtySinceSave
              ? '已保存过一版 · 调整后可再次保存'
              : _savedInGallery
              ? '已保存到系统相册'
              : '已保存到本机（未写入相册）')
        : _panEnabled
        ? '拖动调整画面'
        : '成片预览';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          IconButton(
            tooltip: '照片信息',
            onPressed: _showPhotoInfo,
            icon: AnimatedIconSwap(
              child: Icon(
                _savedPath != null && _savedInGallery
                    ? Icons.check_circle_outline_rounded
                    : Icons.info_outline_rounded,
                key: ValueKey(_savedPath != null && _savedInGallery),
                size: 19,
                color: _savedPath != null && _savedInGallery ? p.accent : null,
              ),
            ),
          ),
          Expanded(
            child: AnimatedCountText(
              message,
              textAlign: TextAlign.center,
              alignment: Alignment.center,
              style: TextStyle(color: p.muted, fontSize: 12),
            ),
          ),
          if (_spriteError != null)
            TextButton(
              onPressed: _busy ? null : _loadSprite,
              child: const Text('重试边框'),
            )
          else
            AnimatedIconSwap(
              child: _panEnabled && (_panX != 0 || _panY != 0)
                  ? IconButton(
                      key: const ValueKey('import-reset-pan'),
                      tooltip: '重置构图',
                      onPressed: _busy || !_frameReady
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              _panX = _panY = 0;
                              _rebuildPlan();
                            },
                      icon: const Icon(Icons.restart_alt_rounded, size: 21),
                    )
                  : const SizedBox(
                      key: ValueKey('import-reset-pan-placeholder'),
                      width: 48,
                    ),
            ),
        ],
      ),
    );
  }

  Widget _editorPanel() {
    final p = AppColors.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.line, width: 0.6)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                controller: _categoryScroll,
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: constraints.maxWidth),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final g in styleGroups)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: ChoiceChip(
                            showCheckmark: false,
                            label: Text(
                              g.label,
                              style: const TextStyle(fontSize: 13),
                            ),
                            selected: _styleGroup == g.key,
                            onSelected: _busy
                                ? null
                                : (_) {
                                    HapticFeedback.selectionClick();
                                    _selectGroup(g.key);
                                  },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: _styleGroup == 'classic'
                  ? _classicControls()
                  : _frameStrip(126 + (scale - 1).clamp(0, 1.5) * 30),
            ),
          ),
        ],
      ),
    );
  }

  Widget _frameStrip(double height) => SizedBox(
    height: height,
    child: ListView.separated(
      key: ValueKey('import-frames-$_styleGroup'),
      scrollDirection: Axis.horizontal,
      itemCount: framesOf(_styleGroup).length,
      separatorBuilder: (_, _) => const SizedBox(width: 10),
      itemBuilder: (context, i) {
        final f = framesOf(_styleGroup)[i];
        final selected = f.key == _frameKey;
        final p = AppColors.of(context);
        return Semantics(
          selected: selected,
          button: true,
          child: TactilePress(
            scale: AppMotion.compactPressScale,
            enabled: !_busy,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: _busy
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      _selectFrame(f.key);
                    },
              child: SizedBox(
                width: 88,
                child: Column(
                  children: [
                    Expanded(
                      child: AnimatedContainer(
                        duration: AppMotion.duration(context, AppMotion.quick),
                        curve: AppMotion.easeOut,
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: p.surface.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            width: selected ? 1.6 : 0.8,
                            color: selected ? p.ink : p.line,
                          ),
                        ),
                        child: SizedBox.expand(
                          child: Image.asset(
                            spriteAssetOf(_styleGroup, f.key)!,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.crop_original_rounded),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      f.label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: selected ? p.ink : p.muted,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _classicControls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final e in borderWidths.entries)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  showCheckmark: false,
                  label: Text(e.value.label),
                  selected: _borderWidth == e.key,
                  onSelected: _busy
                      ? null
                      : (_) {
                          _borderWidth = e.key;
                          _rebuildPlan();
                        },
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: Tooltip(
          message: '成片设置',
          child: TextButton.icon(
            onPressed: _busy ? null : _showClassicSettings,
            icon: const Icon(Icons.tune_rounded, size: 18),
            label: const Text('成片设置'),
          ),
        ),
      ),
    ],
  );

  Future<void> _showClassicSettings() async {
    if (_busy) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, refresh) {
          void update(VoidCallback change) {
            if (_busy) return;
            change();
            _rebuildPlan();
            refresh(() {});
          }

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.72,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '成片设置',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '完成设置',
                          onPressed: () => Navigator.pop(sheetContext),
                          icon: const Icon(Icons.check_rounded),
                        ),
                      ],
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _showParams && _metadata.paramsText.isNotEmpty,
                      title: const Text('显示参数'),
                      onChanged: _metadata.paramsText.isEmpty
                          ? null
                          : (v) => update(() => _showParams = v),
                    ),
                    if (_metadata.cameraModel.isNotEmpty)
                      _metadataRow('机型', _metadata.cameraModel),
                    if (_metadata.lensModel.isNotEmpty)
                      _metadataRow('镜头型号', _metadata.lensModel),
                    if (_metadata.paramsText.isNotEmpty)
                      _metadataRow('参数', _metadata.paramsText),
                    if (_metadata.author.isNotEmpty)
                      _metadataRow('作者署名', _metadata.author),
                    const SizedBox(height: 12),
                    Text(
                      _metadata.cameraModel.isEmpty &&
                              _metadata.lensModel.isEmpty &&
                              _metadata.paramsText.isEmpty &&
                              _metadata.author.isEmpty
                          ? '这张照片未包含可读取的拍摄信息'
                          : '读取自当前照片，未包含的信息不会显示。',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showPhotoInfo() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            '照片信息',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          Text(
            '${_canvasWidth.round()} × ${_canvasHeight.round()} px${_outputScale < 1 ? '（已等比缩小）' : ''}',
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              '出错：$_error',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (_savedPath != null) ...[
            const SizedBox(height: 16),
            Text(_savedInGallery ? '已保存到系统相册' : '已保存到本机（未写入相册）'),
            if (_galleryError != null) ...[
              const SizedBox(height: 8),
              Text('$_galleryError。可在系统设置里开启相册权限后重试。'),
            ],
            const SizedBox(height: 12),
            const Text('文件位置'),
            const SizedBox(height: 6),
            SelectableText(_savedPath!, style: const TextStyle(fontSize: 12)),
          ],
        ],
      ),
    ),
  );

  Widget _metadataRow(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: AppColors.muted, fontSize: 12),
        ),
        const SizedBox(height: 4),
        Text(value, style: const TextStyle(fontSize: 15, height: 1.45)),
      ],
    ),
  );
}
