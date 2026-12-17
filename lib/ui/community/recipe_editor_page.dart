library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/community/community_controller.dart';
import '../../core/community/recipe_definition.dart';
import '../../core/community/draft_media_store.dart';
import '../app_motion.dart';
import '../app_theme.dart';
import 'wechat_login_sheet.dart';

class RecipeEditorPage extends StatefulWidget {
  const RecipeEditorPage({
    super.key,
    required this.controller,
    required this.draft,
  });
  final CommunityController controller;
  final RecipeDraft draft;
  @override
  State<RecipeEditorPage> createState() => _RecipeEditorPageState();
}

class _RecipeEditorPageState extends State<RecipeEditorPage>
    with WidgetsBindingObserver {
  RecipeDraft get d => widget.draft;
  Timer? _timer;
  String? _error;
  String _saveStatus = '';
  bool _busy = false, _canPop = false;
  late bool _isOtherCamera =
      d.recipe.cameraModel.isNotEmpty &&
      CameraProfile.byId(d.recipe.cameraModel) == null;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _timer?.cancel();
      unawaited(_save());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _changed() {
    setState(() => _saveStatus = '正在保存…');
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 450), () => unawaited(_save()));
  }

  Future<bool> _save() async {
    try {
      await widget.controller.save(d);
      if (mounted) {
        setState(() {
          _saveStatus = '草稿已保存到本机';
          _error = null;
        });
      }
      return true;
    } catch (_) {
      if (mounted) {
        setState(() {
          _saveStatus = '保存失败';
          _error = '草稿未能保存，请重试后再退出';
        });
      }
      return false;
    }
  }

  Future<void> _exit() async {
    if (_busy) return;
    _timer?.cancel();
    if (await _save()) {
      if (!mounted) return;
      setState(() => _canPop = true);
      Navigator.of(context).pop();
      return;
    }
    if (!mounted) return;
    final discard = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('草稿暂时无法保存'),
        content: const Text('你可以留在页面稍后重试，或放弃未保存的改动直接退出。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('继续编辑'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(c).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('放弃并退出'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) {
      setState(() => _canPop = true);
      Navigator.of(context).pop();
    }
  }

  Future<void> _pickPhotos() async {
    setState(() => _busy = true);
    try {
      final picks = await ImagePicker().pickMultiImage();
      if (picks.isEmpty) return;
      if (picks.length + d.photos.length > 9) throw StateError('每篇最多选择 9 张照片');
      final media = DraftMediaStore();
      for (final p in picks) {
        if (await p.length() > 30 * 1024 * 1024) {
          throw StateError('单张照片请控制在 30 MB 以内');
        }
        final photo = await media.import(d.id, await p.readAsBytes());
        d.photos.add(photo);
        if (d.recipe.cameraModel.isEmpty) {
          for (final profile in CameraProfile.all) {
            if (photo.cameraModel.toUpperCase().contains(
              profile.id.toUpperCase(),
            )) {
              d.recipe.cameraModel = profile.id;
              break;
            }
          }
        }
        await widget.controller.save(d);
      }
      if (mounted) setState(() => _saveStatus = '照片和草稿已保存');
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is StateError
              ? e.message.toString()
              : '照片导入失败，请重试；已导入的照片仍在草稿中',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _next() async {
    if (d.step == 0 && (d.photos.isEmpty || d.recipe.cameraModel.isEmpty)) {
      setState(() => _error = '请先添加照片并选择已核对的拍摄机型');
      return;
    }
    if (d.step == 1 && d.recipe.validate().errors.isNotEmpty) {
      setState(() => _error = '请处理下方参数问题；也可以保存草稿后继续填写');
      return;
    }
    setState(() {
      d.step = (d.step + 1).clamp(0, 2);
      _error = null;
    });
    await _save();
  }

  Future<void> _publish() async {
    final auth = widget.controller.auth;
    if (auth.configured && auth.session == null) {
      if (!await showWechatLogin(context, auth)) return;
      if (!mounted) return;
    }
    final validation = d.recipe.validate();
    if (d.recipe.value('wbMode') == 'custom' && d.description.trim().isEmpty) {
      setState(() => _error = '请在说明中补充自定义白平衡的测量条件');
      return;
    }
    if (d.title.trim().isEmpty ||
        d.photos.isEmpty ||
        d.recipe.value('filmSimulation') == null ||
        validation.errors.isNotEmpty) {
      setState(() => _error = '请补齐照片、名称、机型和胶片模拟，并处理参数问题');
      return;
    }
    setState(() => _busy = true);
    _timer?.cancel();
    try {
      await widget.controller.publish(d);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is CommunityUnavailable
              ? e.toString()
              : '保存或提交失败，请先重试保存草稿',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final validation = d.recipe.validate();
    final p = AppColors.of(context);
    return PopScope(
      canPop: _canPop,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_exit());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: _busy ? null : _exit,
            icon: const Icon(Icons.arrow_back),
            tooltip: '保存并返回',
          ),
          title: const Text('发布我的配方'),
          actions: [
            TextButton(
              onPressed: _busy
                  ? null
                  : () async {
                      HapticFeedback.selectionClick();
                      _timer?.cancel();
                      await _save();
                    },
              child: const Text('保存草稿'),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Row(
                children: [
                  for (var i = 0; i < 3; i++)
                    Expanded(
                      child: Column(
                        children: [
                          AnimatedContainer(
                            duration: AppMotion.duration(
                              context,
                              AppMotion.quick,
                            ),
                            curve: AppMotion.easeOut,
                            width: 26,
                            height: 26,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i <= d.step ? p.accent : p.soft,
                            ),
                            child: AnimatedIconSwap(
                              child: Text(
                                i < d.step ? '✓' : '${i + 1}',
                                key: ValueKey('step-$i-${i < d.step}'),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: i <= d.step ? p.onAccent : p.muted,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          AnimatedDefaultTextStyle(
                            duration: AppMotion.duration(
                              context,
                              AppMotion.quick,
                            ),
                            curve: AppMotion.easeOut,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: i == d.step
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: i == d.step ? p.accent : p.muted,
                            ),
                            child: Text(
                              ['照片与机型', '配方参数', '预览发布'][i],
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: SmoothStateSwitcher(
                child: SingleChildScrollView(
                  key: ValueKey('editor-step-${d.step}'),
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (d.step == 0) ..._photoStep(),
                      if (d.step == 1) ..._parameterStep(),
                      if (d.step == 2) ..._previewStep(validation),
                      if (_saveStatus.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        AnimatedCountText(
                          _saveStatus,
                          style: TextStyle(fontSize: 12, color: p.muted),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            AnimatedReveal(
              visible: _error != null,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
                color: Theme.of(context).colorScheme.errorContainer,
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _error ?? '',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                child: Row(
                  children: [
                    if (d.step > 0) ...[
                      OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  d.step--;
                                  _error = null;
                                });
                                _changed();
                              },
                        child: const Text('上一步'),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy
                            ? null
                            : d.step < 2
                            ? _next
                            : _publish,
                        child: Text(
                          _busy
                              ? '正在处理…'
                              : d.step < 2
                              ? (d.step == 0 ? '下一步' : '预览配方')
                              : '发布到精选配方',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _photoStep() => [
    const Text(
      '用一组照片，分享你的色彩',
      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
    ),
    const SizedBox(height: 8),
    Text(
      '每篇 1–9 张，使用同一套配方。第一张为封面，可通过照片菜单调整顺序。',
      style: TextStyle(color: AppColors.of(context).muted),
    ),
    const SizedBox(height: 16),
    LayoutBuilder(
      builder: (context, constraints) => Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final e in d.photos.asMap().entries)
            SizedBox(
              width: (constraints.maxWidth - 24) / 3,
              height: 156,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.file(
                      File(e.value.path),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => ColoredBox(
                        color: AppColors.of(context).soft,
                        child: const Icon(Icons.broken_image_outlined),
                      ),
                    ),
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        color: const Color(0x80000000),
                        child: Text(
                          e.key == 0 ? '封面' : '照片 ${e.key + 1}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 0,
                      right: 0,
                      child: IconTheme(
                        data: const IconThemeData(color: Colors.white),
                        child: PopupMenuButton<String>(
                          tooltip: '照片操作',
                          enabled: !_busy,
                          onSelected: (action) {
                            if (action == 'remove') {
                              final removedIndex = e.key;
                              final removedPhoto = d.photos[removedIndex];
                              HapticFeedback.lightImpact();
                              setState(() => d.photos.removeAt(removedIndex));
                              _changed();
                              ScaffoldMessenger.of(context)
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: const Text('已移除照片'),
                                    duration: const Duration(seconds: 3),
                                    action: SnackBarAction(
                                      label: '撤销',
                                      onPressed: () {
                                        if (!mounted) return;
                                        setState(() {
                                          final insertAt = removedIndex.clamp(
                                            0,
                                            d.photos.length,
                                          );
                                          d.photos.insert(
                                            insertAt,
                                            removedPhoto,
                                          );
                                        });
                                        _changed();
                                      },
                                    ),
                                  ),
                                );
                              return;
                            }
                            setState(() {
                              final target = action == 'cover'
                                  ? 0
                                  : action == 'up'
                                  ? e.key - 1
                                  : e.key + 1;
                              final photo = d.photos.removeAt(e.key);
                              d.photos.insert(target, photo);
                            });
                            _changed();
                          },
                          itemBuilder: (_) => [
                            if (e.key > 0)
                              const PopupMenuItem(
                                value: 'cover',
                                child: Text('设为封面'),
                              ),
                            if (e.key > 0)
                              const PopupMenuItem(
                                value: 'up',
                                child: Text('向前移动'),
                              ),
                            if (e.key < d.photos.length - 1)
                              const PopupMenuItem(
                                value: 'down',
                                child: Text('向后移动'),
                              ),
                            const PopupMenuItem(
                              value: 'remove',
                              child: Text('移除照片'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
    const SizedBox(height: 12),
    OutlinedButton.icon(
      onPressed: _busy || d.photos.length >= 9 ? null : _pickPhotos,
      icon: const Icon(Icons.add_photo_alternate_outlined),
      label: const Text('从相册选择照片'),
    ),
    const SizedBox(height: 20),
    DropdownButtonFormField<String>(
      key: ValueKey('camera-${d.recipe.cameraModel}-$_isOtherCamera'),
      initialValue:
          CameraProfile.byId(d.recipe.cameraModel)?.id ??
          (_isOtherCamera ? '__other' : null),
      isExpanded: true,
      decoration: const InputDecoration(labelText: '拍摄机型'),
      items: [
        for (final p in CameraProfile.all)
          DropdownMenuItem(value: p.id, child: Text(p.id)),
        const DropdownMenuItem(value: '__other', child: Text('其他机型（菜单待核对）')),
      ],
      onChanged: (v) {
        setState(() {
          if (v == '__other') {
            _isOtherCamera = true;
            if (CameraProfile.byId(d.recipe.cameraModel) != null) {
              d.recipe.cameraModel = '';
            }
          } else {
            _isOtherCamera = false;
            d.recipe.cameraModel = v ?? '';
          }
        });
        _changed();
      },
    ),
    if (_isOtherCamera)
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextFormField(
          key: const ValueKey('other-camera'),
          initialValue: d.recipe.cameraModel,
          decoration: const InputDecoration(labelText: '其他拍摄机型'),
          onChanged: (v) {
            d.recipe.cameraModel = v.trim();
            _changed();
          },
        ),
      ),
    const SizedBox(height: 8),
    Text(
      '首批核对 X100VI 与 X-T3。其他机型可保留在草稿中，菜单规则将逐步补充。',
      style: TextStyle(fontSize: 12, color: AppColors.of(context).muted),
    ),
    const SizedBox(height: 16),
    TextFormField(
      initialValue: d.recipe.firmware,
      decoration: const InputDecoration(labelText: '固件版本（可选）'),
      onChanged: (v) {
        d.recipe.firmware = v;
        _changed();
      },
    ),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('有后期调整'),
      subtitle: const Text('关闭表示机内直出；有后期时请在说明里写明'),
      value: d.edited,
      onChanged: (v) {
        setState(() => d.edited = v);
        _changed();
      },
    ),
  ];
  List<Widget> _parameterStep() {
    final p = CameraProfile.byId(d.recipe.cameraModel);
    if (p == null) return [const Text('请先选择已核对菜单的机型')];
    final v = d.recipe.validate();
    return [
      Text(
        '${p.id} · 配方参数',
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      Text(
        '按相机菜单填写。不知道的项目可以留空，作品会显示“参数待补全”。',
        style: TextStyle(color: AppColors.of(context).muted),
      ),
      const SizedBox(height: 18),
      for (final group in ['基础色彩', '明暗', '质感', '其他']) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            group,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ),
        for (final spec in p.specs.where((s) => s.group == group))
          _field(spec, v),
      ],
      for (final e in v.errors.entries)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                e.value,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              TextButton(
                onPressed: () {
                  setState(() => d.recipe.fields.remove(e.key));
                  _changed();
                },
                child: const Text('清除原值'),
              ),
            ],
          ),
        ),
      if (d.recipe.rawParams.isNotEmpty)
        ExpansionTile(
          title: const Text('原配方参数与来源事实'),
          children: [
            for (final e in d.recipe.rawParams.entries)
              ListTile(
                dense: true,
                title: Text(e.key),
                subtitle: Text(e.value),
              ),
          ],
        ),
      for (final text in v.warnings)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Text(text),
        ),
    ];
  }

  Widget _field(ParameterSpec spec, RecipeValidation validation) {
    final inactive = d.recipe.inactiveFields.contains(spec.id);
    final value = d.recipe.value(spec.id);
    final valid = spec.accepts(value);
    final decoration = InputDecoration(
      labelText: spec.label,
      helperText: inactive ? '此项当前不生效，原值保留' : null,
      errorText: validation.errors[spec.id],
    );
    if (spec.id == 'kelvin') {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextFormField(
          key: ValueKey('param-${spec.id}'),
          initialValue: value?.toString() ?? '',
          enabled: !inactive,
          keyboardType: TextInputType.number,
          decoration: decoration.copyWith(hintText: '2500–10000 K，按 10 K 步进'),
          onChanged: (v) {
            d.recipe.fields[spec.id] = v.isEmpty
                ? const ParameterValue.unknown()
                : ParameterValue.known(int.tryParse(v) ?? v);
            _changed();
          },
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DropdownButtonFormField<Object>(
        key: ValueKey('param-${spec.id}'),
        initialValue: valid ? value : null,
        isExpanded: true,
        decoration: decoration,
        hint: const Text('未填写 / 不知道'),
        items: [
          const DropdownMenuItem<Object>(
            value: '__unknown',
            child: Text('不知道 / 清除填写'),
          ),
          for (final val in spec.values)
            DropdownMenuItem(value: val, child: Text(spec.display(val))),
        ],
        onChanged: inactive
            ? null
            : (v) {
                setState(
                  () => d.recipe.fields[spec.id] = v == '__unknown'
                      ? const ParameterValue.unknown()
                      : ParameterValue.known(v),
                );
                _changed();
              },
      ),
    );
  }

  List<Widget> _previewStep(RecipeValidation v) => [
    if (d.photos.isNotEmpty) ...[
      ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Image.file(
          File(d.photos.first.path),
          height: 224,
          width: double.infinity,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const SizedBox(
            height: 120,
            child: Center(child: Icon(Icons.broken_image_outlined)),
          ),
        ),
      ),
      const SizedBox(height: 20),
    ],
    Text(
      '发布位置：精选配方',
      style: TextStyle(
        color: AppColors.of(context).accent,
        fontWeight: FontWeight.w700,
      ),
    ),
    const SizedBox(height: 14),
    TextFormField(
      key: const ValueKey('recipe-title'),
      initialValue: d.title,
      maxLength: 40,
      decoration: const InputDecoration(labelText: '配方名称'),
      onChanged: (v) {
        d.title = v;
        _changed();
      },
    ),
    const SizedBox(height: 14),
    TextFormField(
      initialValue: d.description,
      maxLength: 1000,
      minLines: 3,
      maxLines: 6,
      decoration: const InputDecoration(
        labelText: '拍摄说明',
        helperText: '可补充自定义白平衡测量条件或后期调整',
      ),
      onChanged: (v) {
        d.description = v;
        _changed();
      },
    ),
    const SizedBox(height: 14),
    TextFormField(
      initialValue: d.tags,
      maxLength: 100,
      decoration: const InputDecoration(
        labelText: '场景标签（用逗号分隔）',
        hintText: '街拍，日落，人像',
      ),
      onChanged: (v) {
        d.tags = v;
        _changed();
      },
    ),
    const SizedBox(height: 14),
    TextFormField(
      initialValue: d.shootingNotes,
      maxLength: 500,
      minLines: 2,
      maxLines: 4,
      decoration: const InputDecoration(
        labelText: '拍摄参考（可选）',
        hintText: '建议曝光、ISO、镜头、柔光镜等',
      ),
      onChanged: (v) {
        d.shootingNotes = v;
        _changed();
      },
    ),
    const SizedBox(height: 20),
    Text(
      '${d.recipe.cameraModel} · ${d.edited ? '有后期调整' : '机内直出'} · ${v.complete ? '常用参数齐全' : '参数待补全（${v.missing.length} 项）'}',
      style: const TextStyle(fontWeight: FontWeight.w700),
    ),
    const SizedBox(height: 12),
    for (final p
        in CameraProfile.byId(d.recipe.cameraModel)?.specs ?? <ParameterSpec>[])
      if (d.recipe.value(p.id) != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            '${p.label}：${p.display(d.recipe.value(p.id))}${d.recipe.inactiveFields.contains(p.id) ? '（当前不生效）' : ''}',
          ),
        ),
    if (d.sourceId.isNotEmpty) ...[
      const SizedBox(height: 12),
      Text('改编自：${d.sourceId}'),
    ],
    const SizedBox(height: 20),
    Text(
      '确认发布后，照片与参数会加入精选配方。投稿暂不可用时，已填写的内容仍保留在本机草稿中。',
      style: TextStyle(fontSize: 12, color: AppColors.of(context).muted),
    ),
  ];
}
