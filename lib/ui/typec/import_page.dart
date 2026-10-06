/// 「导入到机身预设槽」页面 —— Type-C 功能的正式入口。
///
/// 流程：
/// ```
/// 连接相机 → 读取槽位 → 选目标槽 → 预览改动 → 保修确认 → 自动备份 → 写入 → 可回滚
/// ```
///
/// 三条不可妥协的规则（都有对应的真机验证与离线测试）：
/// 1. **只写配方明确指定的寄存器** —— 配方没写的项保持相机原值，
///    否则会把用户原有设置覆盖成默认值。
/// 2. **写入前必须备份** —— 备份走原始字节，连 UI 表达不了的值也能还原。
/// 3. **如实告知** —— 未决项让用户选、"机身写不进"的项（如 ISO）明确列出，
///    不做静默丢弃。
library;

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/ptp/fuji_enums.dart';
import '../../core/ptp/fuji_session.dart';
import '../../core/ptp/preset_translate.dart';
import '../../core/ptp/ptp_transport.dart';
import '../../core/ptp/recipe_to_preset.dart';
import '../../core/typec/preset_writer.dart';
import '../../platform/fuji_usb_android.dart';

class ImportPage extends StatefulWidget {
  const ImportPage({super.key, required this.recipe});

  final Recipe recipe;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  // 相机连接
  AndroidUsbTransport? _transport;
  FujiSession? _session;
  PresetWriter? _writer;

  // 槽位
  List<PresetSlot> _slots = const [];
  int? _targetSlot;
  SlotBackup? _backup;

  // 映射与计划
  RecipeMappingResult? _mapping;
  PresetWritePlan? _plan;
  PresetWriteResult? _writeResult;

  /// 用户对未决项的选择：参数名 → 选定值。
  final Map<String, String> _pendingChoice = {};

  /// 配方未标注胶片模拟时，用户补选的值（[FilmSim] 常量）。
  ///
  /// 实测：358 条配方里**只有 113 条（32%）**在 `params` 里写了 `Film Simulation`，
  /// 其余 245 条没有 —— 而胶片模拟是「整条配方的色彩地基」（小程序自己的
  /// `recipeExplain.js` 原话），定了它色调/对比/色相基调，其余参数都是围着它微调。
  ///
  /// 所以缺了它却照写其余参数，得到的预设**复现不出这条配方**，而用户会以为复现了。
  /// 这里强制用户在写入前显式决定：补选一个，或明确表示"保持机身当前设置"，
  /// 不允许静默通过（与「成片再导入」拦截同一原则：宁可多问，不可漏问）。
  int? _filmSimChoice;

  /// 用户已明确选择「保持机身当前胶片模拟」。
  bool _keepCameraFilmSim = false;

  bool _busy = false;
  String? _stage;
  bool _warrantyAccepted = false;

  /// 是否显示 PTP 事务级日志（排查用，默认关闭）。
  bool _verboseLog = false;

  final List<String> _log = [];

  void _say(String m) {
    debugPrint('[IMPORT] $m');
    if (mounted) setState(() => _log.add(m));
  }

  /// PTP 事务级日志：默认不显示。
  ///
  /// 一次导入会产生 200+ 条 `→ COMMAND / ← OK`，把里程碑信息淹没了。
  /// 普通用户只需要看「已连接 / 已备份 / 已写入」这类节点，
  /// 协议细节留给排查时手动打开。
  void _trace(String m) {
    if (_verboseLog) _say(m);
  }

  @override
  void initState() {
    super.initState();
    _mapping = mapRecipeParamsToPreset(widget.recipe.params);
  }

  @override
  void dispose() {
    // 页面退出时释放 USB，避免相机被占住
    _session?.closeSession();
    _transport?.close();
    super.dispose();
  }

  Future<void> _guard(Future<void> Function() body) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await body();
    } on FujiUsbException catch (e) {
      _say('❌ USB 错误 [${e.code}]：${e.message}');
    } on PresetIoException catch (e) {
      _say('❌ ${e.message}');
    } on PtpException catch (e) {
      _say('❌ PTP 错误：${e.message}');
    } catch (e) {
      _say('❌ 未预期错误：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 连接相机并读取全部槽位。
  Future<void> _connect() => _guard(() async {
    setState(() => _stage = '正在连接相机…');
    final devices = await AndroidUsbTransport.listDevices();
    if (devices.isEmpty) {
      _say(
        '未发现富士相机。请确认：① 相机已用 C-C 线连上 ② 相机已开机 '
        '③ CONNECTION MODE = USB RAW CONV./BACKUP RESTORE',
      );
      return;
    }
    final t = await AndroidUsbTransport.connect(devices.first);
    _transport = t;
    final session = FujiSession(PtpTransport(t, log: _trace), log: _trace);
    await session.openSession();
    _session = session;
    _writer = PresetWriter(FujiSessionPresetIo(session));

    _say('已连接：${devices.first.productName}');
    final slots = await session.scanPresets();
    final readable = slots.where((s) => s.settings.isNotEmpty).length;
    _say('已读取 $readable/${slots.length} 个预设槽');
    setState(() {
      _slots = slots;
      _stage = '已连接';
    });
  });

  /// 选中目标槽并做备份 + 生成写入计划。
  Future<void> _selectSlot(int slot) => _guard(() async {
    final writer = _writer;
    if (writer == null) return;
    // 用「并入用户选定项之后」的映射，未决项选定后才会进入写入计划
    final mapping = _effectiveMapping();

    setState(() {
      _targetSlot = slot;
      _writeResult = null;
      _stage = '正在读取 C$slot 并备份…';
    });

    final backup = await writer.backup(slot);
    final plan = writer.plan(
      slot: slot,
      name: _presetName(),
      values: mapping.values,
      backup: backup,
      onlyProps: mapping.affectedPropIds,
    );
    setState(() {
      _backup = backup;
      _plan = plan;
      _stage = '已备份 C$slot（${backup.fieldCount} 项）';
    });
  });

  /// 预设名称：取自配方中文标题，截断到 PTP 字符串可用长度。空白字符会被清洗。
  String _presetName() {
    final t = widget.recipe.titleZh.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty) return 'RECIPE';
    return t.length > 24 ? t.substring(0, 24) : t;
  }

  /// ASCII 安全名（原名的回退）。
  ///
  /// 富士机身输入预设名的键盘字符集有限，**含中文或符号的名字可能被相机拒绝**。
  /// 这里从英文原标题抽一个短标签作为回退 —— 名称失败不该让整次导入白做。
  String _asciiFallbackName() {
    final src = widget.recipe.title.isNotEmpty
        ? widget.recipe.title
        : widget.recipe.titleZh;
    final ascii = src.replaceAll(RegExp(r'[^A-Za-z0-9 ]'), ' ').trim();
    final slug = ascii
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(3)
        .join(' ')
        .toUpperCase();
    if (slug.isEmpty) return 'RECIPE';
    return slug.length > 14 ? slug.substring(0, 14).trim() : slug;
  }

  /// 把用户的未决项选择并入映射值。
  ///
  /// 选定后该项从「未决」转为「已映射」，其影响的寄存器也会进入
  /// [RecipeMappingResult.affectedPropIds]，从而进入写入计划。
  RecipeMappingResult _effectiveMapping() {
    final base = _mapping!;
    final filmSim = _filmSimChoice;
    final needsInject = !base.hasFilmSimulation && filmSim != null;
    if (_pendingChoice.isEmpty && !needsInject) return base;

    final values = base.values.clone();
    final newlyMapped = <MappedField>[];

    // 配方未标注胶片模拟、而用户补选了一个：并入映射。
    // 一旦并入，0xD192 就会进入 affectedPropIds，从而进入写入计划。
    if (needsInject) {
      values.filmSimulation = filmSim;
      newlyMapped.add(
        MappedField(
          'Film Simulation',
          '配方未标注胶片模拟 + 用户选定「${filmSimLabels[filmSim] ?? filmSim}」→ '
              '0x${filmSim.toRadixString(16).toUpperCase()}',
        ),
      );
    }

    for (final e in _pendingChoice.entries) {
      if (!e.key.startsWith('Grain')) continue;
      final pending = base.unmapped.firstWhere((u) => u.label == e.key);
      final strong = pending.rawValue.toLowerCase().contains('strong');
      final large = e.value == '大';
      values.grainEffect = strong
          ? (large ? GrainEffect.strongLarge : GrainEffect.strongSmall)
          : (large ? GrainEffect.weakLarge : GrainEffect.weakSmall);
      newlyMapped.add(
        MappedField(
          e.key,
          '原文「${pending.rawValue}」+ 用户选定「${e.value}」→ '
          '0x${values.grainEffect.toRadixString(16).toUpperCase()}',
        ),
      );
    }

    return RecipeMappingResult(
      values: values,
      mapped: [...base.mapped, ...newlyMapped],
      unmapped: base.unmapped
          .where((u) => !_pendingChoice.containsKey(u.label))
          .toList(growable: false),
    );
  }

  /// 用户改动了会进入写入计划的选项后，用**已有备份**重建计划。
  ///
  /// 不重新读一遍槽位：备份已经在手，重建是纯计算。这样用户在页面上
  /// 改胶片模拟时不会被迫重新选一次槽位。
  void _replanFromBackup() {
    final writer = _writer;
    final backup = _backup;
    final slot = _targetSlot;
    if (writer == null || backup == null || slot == null) {
      setState(() {
        _plan = null;
        _writeResult = null;
      });
      return;
    }
    final mapping = _effectiveMapping();
    final plan = writer.plan(
      slot: slot,
      name: _presetName(),
      values: mapping.values,
      backup: backup,
      onlyProps: mapping.affectedPropIds,
    );
    setState(() {
      _plan = plan;
      _writeResult = null;
    });
  }

  /// 配方未标注胶片模拟、且用户尚未决定 → 阻塞写入。
  bool get _needsFilmSimDecision =>
      _mapping != null &&
      !_mapping!.hasFilmSimulation &&
      _filmSimChoice == null &&
      !_keepCameraFilmSim;

  Future<void> _write() => _guard(() async {
    final writer = _writer;
    final backup = _backup;
    final plan = _plan;
    if (writer == null || plan == null || backup == null) return;

    setState(() => _stage = '正在写入 C${plan.slot}…');
    final result = await writer.write(plan, nameFallback: _asciiFallbackName());
    setState(() {
      _writeResult = result;
      _stage = result.ok ? '写入完成' : '写入完成（有需注意的项）';
    });
    _say('写入结果：$result');
    for (final r in result.rejected) {
      _say('  · ${r.label} 被相机拒绝（该条件下不可写，属正常）');
    }
    for (final m in result.verifyMismatches) {
      _say('  ⚠️ 校验不一致：$m');
    }
  });

  Future<void> _rollback() => _guard(() async {
    final writer = _writer;
    final backup = _backup;
    if (writer == null || backup == null) return;
    setState(() => _stage = '正在回滚 C${backup.slot}…');
    final mismatches = await writer.restore(backup);
    if (mismatches.isEmpty) {
      _say('✅ 已按备份逐字节还原 C${backup.slot}');
      setState(() => _stage = '已回滚');
    } else {
      _say('⚠️ 回滚后有 ${mismatches.length} 项不一致：${mismatches.join("；")}');
      setState(() => _stage = '回滚不完整');
    }
  });

  @override
  Widget build(BuildContext context) {
    // 用并入用户选定项之后的映射渲染，未决项选定后会转为已映射
    final mapping = _effectiveMapping();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('导入到机身预设槽')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _recipeCard(theme),
          const SizedBox(height: 12),
          if (!mapping.hasFilmSimulation) ...[
            _filmSimCard(theme),
            const SizedBox(height: 12),
          ],
          _mappingCard(theme, mapping),
          const SizedBox(height: 12),
          if (_session == null) _connectCard(theme) else _slotCard(theme),
          if (_plan != null) ...[const SizedBox(height: 12), _planCard(theme)],
          if (_plan != null && _session != null) ...[
            const SizedBox(height: 12),
            _actionCard(theme),
          ],
          if (_writeResult != null) ...[
            const SizedBox(height: 12),
            _resultCard(theme),
          ],
          if (_log.isNotEmpty) ...[const SizedBox(height: 12), _logCard(theme)],
        ],
      ),
    );
  }

  Widget _recipeCard(ThemeData t) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.recipe.titleZh,
            style: t.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${widget.recipe.category} · ${widget.recipe.modelLabel}',
            style: t.textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );

  /// 胶片模拟缺失卡片。
  ///
  /// 这不是"可选优化"，而是**这条配方能不能被复现**的前提：
  /// 胶片模拟决定色调/对比/色相基调，其余参数都是围着它微调。
  /// 缺了它照写其余参数，得到的预设复现不出这条配方。
  Widget _filmSimCard(ThemeData t) {
    final decided = _filmSimChoice != null || _keepCameraFilmSim;
    final accent = decided ? t.colorScheme.primary : t.colorScheme.error;

    return Card(
      color: accent.withValues(alpha: 0.06),
      shape: RoundedRectangleBorder(
        side: BorderSide(color: accent.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  decided ? Icons.check_circle_outline : Icons.error_outline,
                  size: 20,
                  color: accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '这条配方未标注胶片模拟',
                    style: t.textTheme.titleSmall?.copyWith(color: accent),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '胶片模拟是整条配方的色彩地基，决定色调、对比与色相基调 —— '
              '其余参数都围着它微调。缺了它直接把别的参数写进机身，'
              '得到的预设复现不出这条配方。\n\n'
              '（358 条配方里有 245 条属于这种情况：原始出处就没写。）',
              style: t.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Text('选择一个胶片模拟写进去：', style: t.textTheme.labelMedium),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in filmSimLabels.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _filmSimChoice == e.key,
                    onSelected: (_) {
                      setState(() {
                        _filmSimChoice = e.key;
                        _keepCameraFilmSim = false;
                      });
                      // 改胶片模拟会连带影响条件寄存器（黑白系要跳色彩、
                      // 单色微调等），所以已建好的计划必须重建。
                      _replanFromBackup();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _keepCameraFilmSim,
              onChanged: (v) {
                setState(() {
                  _keepCameraFilmSim = v ?? false;
                  if (_keepCameraFilmSim) _filmSimChoice = null;
                });
                _replanFromBackup();
              },
              title: Text('保持机身当前胶片模拟（不写入此项）', style: t.textTheme.bodyMedium),
              subtitle: Text(
                '其余参数照写。注意：这样得到的预设会依赖机身当时的设置，'
                '换一台相机或改了机身胶片模拟，效果就不同了。',
                style: t.textTheme.bodySmall,
              ),
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ],
        ),
      ),
    );
  }

  Widget _mappingCard(ThemeData t, RecipeMappingResult m) {
    final pending = m.unmapped.where((u) => u.isPendingChoice).toList();
    final notWritable = m.unmapped.where((u) => !u.isPendingChoice).toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.rule, size: 18),
                const SizedBox(width: 6),
                Text('参数映射', style: t.textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 8),
            ...m.mapped.map(
              (x) => Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '✅ ${x.label}：${x.detail}',
                  style: t.textTheme.bodySmall,
                ),
              ),
            ),
            if (pending.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '需要你选定（${pending.length} 项）',
                style: t.textTheme.labelLarge?.copyWith(
                  color: t.colorScheme.primary,
                ),
              ),
              ...pending.map((u) => _pendingRow(t, u)),
            ],
            if (notWritable.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '本项目机身预设槽写不进（${notWritable.length} 项）',
                style: t.textTheme.labelLarge?.copyWith(color: t.hintColor),
              ),
              ...notWritable.map(
                (u) => Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '— ${u.label}："${u.rawValue}"（${u.reason}）',
                    style: t.textTheme.bodySmall?.copyWith(color: t.hintColor),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _pendingRow(ThemeData t, UnmappedField u) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            '${u.label}："${u.rawValue}" → ${u.reason}',
            style: t.textTheme.bodySmall,
          ),
        ),
        ...u.choices.map((c) {
          final selected = _pendingChoice[u.label] == c;
          return Padding(
            padding: const EdgeInsets.only(left: 6),
            child: ChoiceChip(
              label: Text(c, style: const TextStyle(fontSize: 12)),
              selected: selected,
              visualDensity: VisualDensity.compact,
              onSelected: (v) => setState(() {
                if (v) {
                  _pendingChoice[u.label] = c;
                } else {
                  _pendingChoice.remove(u.label);
                }
                _reselect();
              }),
            ),
          );
        }),
      ],
    ),
  );

  /// 未决项变化后重算计划。
  void _reselect() {
    final slot = _targetSlot;
    if (slot != null) _selectSlot(slot);
  }

  Widget _connectCard(ThemeData t) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('连接相机', style: t.textTheme.titleSmall),
          const SizedBox(height: 6),
          Text(
            '用双 C 口线连接相机，并把相机的\n'
            'CONNECTION MODE 设为 USB RAW CONV./BACKUP RESTORE。',
            style: t.textTheme.bodySmall,
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _busy ? null : _connect,
            icon: const Icon(Icons.usb),
            label: Text(_stage ?? '连接相机并读取槽位'),
          ),
        ],
      ),
    ),
  );

  Widget _slotCard(ThemeData t) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('选择目标槽', style: t.textTheme.titleSmall),
          const SizedBox(height: 6),
          Text('选中后会先读取并备份该槽，再预览将要改动的内容。', style: t.textTheme.bodySmall),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _slots.map((s) {
              final selected = _targetSlot == s.slot;
              return ChoiceChip(
                label: Text(_slotLabel(s)),
                selected: selected,
                onSelected: (_) => _selectSlot(s.slot),
              );
            }).toList(),
          ),
          if (_targetSlot != null) ...[
            const SizedBox(height: 10),
            Text(
              _slotSummary(
                _slots.firstWhere(
                  (s) => s.slot == _targetSlot,
                  orElse: () => PresetSlot(
                    slot: _targetSlot!,
                    name: '',
                    settings: const [],
                  ),
                ),
              ),
              style: t.textTheme.bodySmall?.copyWith(color: t.hintColor),
            ),
            if (_slotLooksOccupied(
              _slots.firstWhere(
                (s) => s.slot == _targetSlot,
                orElse: () => PresetSlot(
                  slot: _targetSlot!,
                  name: '',
                  settings: const [],
                ),
              ),
            ))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '⚠️ 该槽已有内容，写入会覆盖它（已自动备份，可一键回滚）。',
                  style: t.textTheme.bodySmall?.copyWith(
                    color: t.colorScheme.error,
                  ),
                ),
              ),
          ],
        ],
      ),
    ),
  );

  /// 槽位标签：优先用机身里的名称；**无名称时用胶片模拟**。
  ///
  /// 直接显示「(空)」没有信息量 —— 用户给槽存了预设但没起名字时，
  /// 只看得到 "(空)"，根本分不清哪个槽里是什么。
  String _slotLabel(PresetSlot s) {
    final n = s.name;
    if (n.isNotEmpty && !n.startsWith('0x')) return 'C${s.slot} $n';
    final sim = _filmSimOf(s);
    return 'C${s.slot} ${sim ?? "空"}';
  }

  String? _filmSimOf(PresetSlot s) {
    if (s.settings.isEmpty) return null;
    final v = translatePresetToUI(s.settings);
    return filmSimLabels[v.filmSimulation];
  }

  /// 选中槽后的内容摘要 —— 让用户知道**将被覆盖的是什么**。
  String _slotSummary(PresetSlot s) {
    if (s.settings.isEmpty) return '该槽读不到内容。';
    final v = translatePresetToUI(s.settings);
    final sim = filmSimLabels[v.filmSimulation] ?? '未知';
    final wb =
        wbModeLabels[v.whiteBalance] ?? '0x${v.whiteBalance.toRadixString(16)}';
    return '当前内容：$sim · DR${v.dynamicRange} · $wb · '
        '高光${v.highlightTone} 阴影${v.shadowTone} 色彩${v.color} '
        '降噪${v.noiseReduction}';
  }

  /// 该槽是否「已有内容」。
  ///
  /// 判据：与**多数槽的字节模式**（即出厂默认状态）不同。
  /// 空槽在同一台相机上内容完全一致，因此取众数即可自校准，
  /// 不需要预先知道默认值长什么样。
  bool _slotLooksOccupied(PresetSlot s) {
    if (s.settings.isEmpty) return false;
    final mode = _majorityPattern();
    if (mode == null) return false;
    return _slotSignature(s) != mode;
  }

  String _slotSignature(PresetSlot s) =>
      s.settings.map((p) => '${p.id}:${_hex(p.bytes)}').join('|');

  String? _majorityPattern() {
    if (_slots.length < 2) return null;
    final counts = <String, int>{};
    for (final s in _slots) {
      if (s.settings.isEmpty) continue;
      final sig = _slotSignature(s);
      counts[sig] = (counts[sig] ?? 0) + 1;
    }
    if (counts.isEmpty) return null;
    return (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
        .first
        .key;
  }

  Widget _planCard(ThemeData t) {
    final plan = _plan!;
    return Card(
      color: t.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.preview, size: 18),
                const SizedBox(width: 6),
                Text(
                  '将改动 ${plan.changes.length} 项',
                  style: t.textTheme.titleSmall,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (plan.changes.isEmpty)
              Text('该槽当前内容已与配方一致，无需改动。', style: t.textTheme.bodySmall),
            ...plan.changes.map(
              (c) => Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '· ${c.label}：${_hex(c.before)} → ${_hex(c.after)}',
                  style: t.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ),
            // 写入前预警：动态范围与 ISO 绑定，不满足下限时该项会被拒
            if (plan.changes.any((c) => c.propId == 0xD190)) ...[
              const SizedBox(height: 8),
              Text(
                '⚠️ 动态范围与 ISO 绑定。若机身当前 ISO 不满足下限，'
                '该项会被拒绝（其余项仍会正常写入）。',
                style: t.textTheme.bodySmall?.copyWith(color: t.hintColor),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _actionCard(ThemeData t) {
    final plan = _plan!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _warrantyAccepted,
              onChanged: (v) => setState(() => _warrantyAccepted = v ?? false),
              title: Text('我已了解第三方写入的风险', style: t.textTheme.bodyMedium),
              subtitle: Text(
                '通过非官方方式写入相机可能影响保修；写入失败也可能改变该槽原有内容。'
                '本页会在写入前自动备份，可随时一键回滚。',
                style: t.textTheme.bodySmall,
              ),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed:
                        (!_warrantyAccepted ||
                            _busy ||
                            _writeResult != null ||
                            _needsFilmSimDecision)
                        ? null
                        : _write,
                    icon: const Icon(Icons.save_alt),
                    label: Text(
                      _needsFilmSimDecision
                          ? '请先决定胶片模拟'
                          : '写入 C${plan.slot}（${plan.changes.length} 项）',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _rollback,
                    icon: const Icon(Icons.undo),
                    label: const Text('回滚到备份'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _resultCard(ThemeData t) {
    final r = _writeResult!;
    final color = r.ok ? Colors.green : t.colorScheme.tertiary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  r.ok ? Icons.check_circle : Icons.info_outline,
                  color: color,
                ),
                const SizedBox(width: 6),
                Text(
                  r.ok ? '写入完成并校验通过' : '写入完成（有需注意的项）',
                  style: t.textTheme.titleSmall,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '已写入 ${r.written.length} 项'
              '${r.rejected.isEmpty ? "" : "，被拒 ${r.rejected.length} 项"}'
              '；预设名称${r.nameWritten ? "已写入" : "未写入"}',
              style: t.textTheme.bodySmall,
            ),
            if (!r.nameWritten)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '名称未能写入相机（参数已正常写入，不影响使用）。'
                  '该机型可能不接受含中文或符号的名称。',
                  style: t.textTheme.bodySmall?.copyWith(color: color),
                ),
              ),
            if (r.nameFallbackUsed)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '原名被相机拒绝，已退用英文名「${r.usedName}」。',
                  style: t.textTheme.bodySmall,
                ),
              ),
            ...r.rejected.map(
              (x) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '· ${x.label} 被相机拒绝（该条件下不可写）',
                    style: t.textTheme.bodySmall?.copyWith(color: t.hintColor),
                  ),
                  if (x.propId == 0xD190)
                    Text(
                      '   机身的动态范围与 ISO 绑定，DR200/DR400 各有 ISO 下限。'
                      '实测该机型可写 DR100/DR200，DR400 需更高 ISO。'
                      '请先把相机 ISO 调高再重新导入。',
                      style: t.textTheme.bodySmall?.copyWith(
                        color: t.hintColor,
                      ),
                    ),
                ],
              ),
            ),
            ...r.verifyMismatches.map(
              (m) => Text(
                '⚠️ $m',
                style: t.textTheme.bodySmall?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _logCard(ThemeData t) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('过程日志', style: t.textTheme.titleSmall),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: _verboseLog,
            onChanged: (v) => setState(() => _verboseLog = v),
            title: Text('显示 PTP 事务详情', style: t.textTheme.bodySmall),
            subtitle: Text('排查连接/写入问题时打开', style: t.textTheme.bodySmall),
          ),
          const SizedBox(height: 6),
          ..._log.map(
            (l) => Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: SelectableText(
                l,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  height: 1.35,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  static String _hex(dynamic bytes) => bytes == null
      ? '—'
      : (bytes as List)
            .map((b) => (b as int).toRadixString(16).padLeft(2, '0'))
            .join();
}
