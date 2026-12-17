/// 「导入到机身预设槽」页面 —— Type-C 功能的正式入口。
///
/// 流程：
/// ```
/// 进入后自动连接 → 选槽（后台备份）→ 导入（校验）→ 完成
/// ```
///
/// 三条写入规则（离线回归覆盖，真实相机仍需逐机验收）：
/// 1. **只写配方明确指定的寄存器** —— 配方没写的项保持相机原值，
///    否则会把用户原有设置覆盖成默认值。
/// 2. **写入前必须备份** —— 备份走原始字节，连 UI 表达不了的值也能还原。
/// 3. **如实告知** —— 未决项让用户选、"机身写不进"的项（如 ISO）明确列出，
///    不做静默丢弃。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/models.dart';
import '../../core/grain_menu.dart';
import '../../core/library_view.dart' show paramLabelsCn;
import '../../core/ptp/fuji_enums.dart';
import '../../core/ptp/fuji_session.dart';
import '../../core/ptp/param_keys.dart';
import '../../core/ptp/prop_desc.dart';
import '../../core/ptp/preset_translate.dart';
import '../../core/ptp/ptp_transport.dart';
import '../../core/ptp/recipe_to_preset.dart';
import '../../core/ptp/recipe_name.dart';
import '../../core/typec/preset_writer.dart';
import '../../core/typec/preset_preview.dart';
import '../../core/typec/preset_capabilities.dart';
import '../../core/typec/preset_recovery.dart';
import '../../platform/fuji_usb_android.dart';
import '../../platform/preset_recovery_store.dart';
import '../app_motion.dart';
import '../app_theme.dart';
import '../app_widgets.dart';

class ImportPage extends StatefulWidget {
  const ImportPage({
    super.key,
    required this.recipe,
    this.sessionFactory,
    this.attachmentProbe,
    this.recoveryStore,
  });

  final Recipe recipe;
  final Future<FujiSession> Function()? sessionFactory;
  final Future<bool> Function()? attachmentProbe;
  final PresetRecoveryStore? recoveryStore;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  // 相机连接
  UsbTransport? _transport;
  FujiSession? _session;
  PresetWriter? _writer;
  FujiDeviceInfo? _deviceInfo;
  PropDesc? _whiteBalanceDesc;
  String? _planCapabilityIssue;
  Timer? _connectionMonitor;
  bool _probingAttachment = false;
  bool _wasDisconnected = false;
  int _connectionEpoch = 0;
  PresetRecoveryStore? _store;
  PresetRecoveryCoordinator? _recovery;
  PresetRecoveryRecord? _record;
  List<PresetRecoveryRecord> _recoveries = const [];

  // 槽位
  List<PresetSlot> _slots = const [];
  int? _targetSlot;

  // 映射与计划
  RecipeMappingResult? _mapping;
  PresetWritePlan? _plan;
  PresetWriteResult? _writeResult;

  /// 用户对未决项的选择：参数名 → 选定值。
  final Map<String, String> _pendingChoice = {};

  /// 原文缺失、列举多个变体或暂未识别时，由用户显式选择的胶片模拟。
  /// 不从标题或标签猜值；也可明确选择保持机身当前设置。
  int? _filmSimChoice;

  /// 用户已明确选择「保持机身当前胶片模拟」。
  bool _keepCameraFilmSim = false;

  bool _busy = false;
  bool _operationError = false;
  String? _stage;
  bool _showDetails = false;
  bool _partialWriteAccepted = false;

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _canUseUsb) unawaited(_connect());
    });
  }

  @override
  void dispose() {
    _connectionEpoch++;
    _connectionMonitor?.cancel();
    // 不与尚未结束的写入并发发送 CloseSession；先阻止后续 USB 请求。
    unawaited(_transport?.close() ?? Future<void>.value());
    super.dispose();
  }

  bool get _canUseUsb =>
      widget.sessionFactory != null ||
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  bool _current(int epoch) => mounted && epoch == _connectionEpoch;

  void _dropConnection(String reason) {
    _connectionEpoch++;
    _connectionMonitor?.cancel();
    final transport = _transport;
    _transport = null;
    _session = null;
    _writer = null;
    _recovery = null;
    _record = null;
    _deviceInfo = null;
    _whiteBalanceDesc = null;
    _planCapabilityIssue = null;
    _slots = const [];
    _plan = null;
    _targetSlot = null;
    _writeResult = null;
    _wasDisconnected = true;
    unawaited(transport?.close() ?? Future<void>.value());
    if (mounted) {
      setState(() => _stage = '相机已断开，备份会保留');
      _say(reason);
    }
  }

  void _monitorConnection(int epoch) {
    _connectionMonitor?.cancel();
    _connectionMonitor = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (!_current(epoch) || _probingAttachment) return;
      _probingAttachment = true;
      try {
        final attached =
            await (widget.attachmentProbe ??
                AndroidUsbTransport.isCameraStillAttached)();
        if (_current(epoch) && !attached) {
          _dropConnection('相机已断开。请重新连接同一台相机，再检查已保存的恢复备份。');
        }
      } catch (e) {
        _trace('无法检查 USB 插接状态：$e');
      } finally {
        _probingAttachment = false;
      }
    });
  }

  Future<void> _guard(Future<void> Function() body) async {
    if (_busy) return;
    setState(() => _busy = true);
    var failed = false;
    try {
      await body();
    } on FujiUsbException catch (e) {
      failed = true;
      _say('❌ USB 错误 [${e.code}]：${e.message}');
      _dropConnection('USB 连接不可继续使用，已停止当前任务；本地备份会保留。');
    } on PresetWritePreconditionException catch (e) {
      failed = true;
      _say('❌ 写入尚未开始：${e.message}');
      if (e.cause is FujiUsbException || e.cause is PtpException) {
        _dropConnection('写前通信失败，尚未写入参数；请重新连接后检查保存的计划。');
      }
    } on PresetIoException catch (e) {
      failed = true;
      _say('❌ ${e.message}');
    } on PtpException catch (e) {
      failed = true;
      _say('❌ PTP 错误：${e.message}');
      _dropConnection('相机通信未完成，已停止当前任务；请重新连接后检查恢复备份。');
    } catch (e) {
      failed = true;
      _say('❌ 未预期错误：$e');
    } finally {
      if (failed && mounted) await _refreshAfterFailure();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshAfterFailure() async {
    final epoch = _connectionEpoch;
    final id = _record?.id;
    try {
      final records =
          await (_store ?? widget.recoveryStore)?.loadAll() ??
          const <PresetRecoveryRecord>[];
      if (!_current(epoch)) return;
      final current = records.where((r) => r.id == id).firstOrNull;
      setState(() {
        _operationError = true;
        _recoveries = records;
        _record = _session == null ? null : current;
        if (_record == null) {
          _plan = null;
          _targetSlot = null;
          _writeResult = null;
        }
        if (_session == null) {
          _stage = '相机已断开，备份会保留';
        } else if (current?.phase == PresetRecoveryPhase.prepared) {
          _stage = '写入尚未开始，请放弃计划后重新备份';
        } else {
          _stage = records.isEmpty ? '操作未完成，请检查过程日志后重试' : '操作未完成，原始备份已保留';
        }
      });
    } catch (error) {
      if (!_current(epoch)) return;
      setState(() {
        _operationError = true;
        _stage = '读取本地恢复备份失败，暂不能继续写入';
      });
      _say('无法读取本地恢复记录：$error');
    }
  }

  Iterable<PresetRecoveryRecord> get _visibleRecoveries {
    // 历史只显示各槽最近一份，避免误选旧版本覆盖较新的导入。
    final latest = <String, PresetRecoveryRecord>{};
    for (final record in _recoveries) {
      final key =
          '${record.camera.model}/${record.camera.firmware}/${record.camera.serialNumber}/${record.backup.slot}';
      final previous = latest[key];
      if (previous == null ||
          !record.backup.takenAt.isBefore(previous.backup.takenAt)) {
        latest[key] = record;
      }
    }
    return latest.values;
  }

  PresetRecoveryRecord? get _unfinishedRecovery => _recoveries
      .where(
        (r) =>
            r.camera.model == _camera?.model &&
            r.camera.serialNumber == _camera?.serialNumber &&
            const {
              PresetRecoveryPhase.writing,
              PresetRecoveryPhase.failed,
              PresetRecoveryPhase.restoring,
            }.contains(r.phase),
      )
      .firstOrNull;

  CameraIdentity? get _camera {
    final info = _deviceInfo;
    return info == null
        ? null
        : CameraIdentity(
            model: info.model,
            firmware: info.deviceVersion,
            serialNumber: info.serialNumber,
          );
  }

  Future<PresetRecoveryCoordinator> _ensureRecovery() async {
    final existing = _recovery;
    if (existing != null) return existing;
    final writer = _writer;
    if (writer == null) throw PresetIoException('相机已断开，请重新连接');
    final epoch = _connectionEpoch;
    var store = _store ?? widget.recoveryStore;
    if (store == null) {
      final directory = await getApplicationSupportDirectory();
      store = FilePresetRecoveryStore(
        Directory('${directory.path}/typec-backups'),
      );
    }
    if (!_current(epoch) || !identical(writer, _writer)) {
      throw PresetIoException('连接已变化，请重新连接相机');
    }
    _store = store;
    return _recovery = PresetRecoveryCoordinator(writer: writer, store: store);
  }

  /// 连接相机并读取全部槽位。
  Future<void> _connect() => _guard(() async {
    if (!_canUseUsb) return;
    final epoch = _connectionEpoch;
    setState(() => _stage = '正在连接相机…');
    FujiSession session;
    if (widget.sessionFactory case final factory?) {
      session = await factory();
    } else {
      final devices = await AndroidUsbTransport.listDevices();
      if (!_current(epoch)) return;
      if (devices.isEmpty) {
        _say(
          '未发现富士相机。请使用支持数据传输的 Type-C 线，打开相机，'
          '将连接模式设为 USB RAW 转换／备份恢复。',
        );
        setState(() => _stage = '连接相机并读取槽位');
        return;
      }
      final usb = await AndroidUsbTransport.connect(devices.first);
      session = FujiSession(PtpTransport(usb, log: _trace), log: _trace);
    }
    if (!_current(epoch)) {
      await session.transport.usb.close();
      return;
    }
    _transport = session.transport.usb;
    await session.openSession();
    if (!_current(epoch)) return;
    final info = await session.getDeviceInfo();
    if (!_current(epoch)) return;
    final properties = info.properties.toSet();
    if (!properties.contains(0xD18C) ||
        !properties.contains(0xD18D) ||
        !properties.any((p) => p >= 0xD18E && p <= 0xD1A5)) {
      throw PtpException('当前相机或 USB 模式未开放预设槽。请检查「USB RAW 转换／备份恢复」模式。');
    }
    _session = session;
    _deviceInfo = info;
    _writer = PresetWriter(FujiSessionPresetIo(session));
    _monitorConnection(epoch);
    _say('已识别：${info.model} · 固件 ${info.deviceVersion}');
    final recovery = await _ensureRecovery();
    var recoveries = await recovery.pending();
    for (final previous in recoveries.where(
      (r) =>
          r.camera.model == info.model &&
          r.camera.serialNumber == info.serialNumber &&
          r.phase == PresetRecoveryPhase.prepared,
    )) {
      await recovery.discardPrepared(previous);
      if (!_current(epoch)) return;
    }
    recoveries = await recovery.pending();
    if (!_current(epoch)) return;
    setState(() {
      _recoveries = recoveries;
      _operationError = false;
      _stage = '已连接';
    });
    // 恢复只依赖已识别的相机和目标槽，不能被无关槽位扫描阻断。
    if (_hasCameraRecoveries) {
      setState(() => _stage = '上次导入未完成，请先恢复原设置');
      return;
    }
    await _loadSlots();
  });

  bool get _hasCameraRecoveries => _unfinishedRecovery != null;

  Future<void> _loadSlots() async {
    final session = _session;
    final info = _deviceInfo;
    if (session == null || info == null || _hasCameraRecoveries) return;
    final epoch = _connectionEpoch;
    final properties = info.properties.toSet();
    setState(() => _stage = '正在读取槽位列表…');
    final selector = await session.getPropDesc(0xD18C);
    if (!_current(epoch)) return;
    if (selector != null && !selector.writable) {
      throw PresetIoException('相机声明预设槽选择器只读，已停止导入。请检查相机模式。');
    }
    final wbDesc = properties.contains(0xD199)
        ? await session.getPropDesc(0xD199)
        : null;
    if (!_current(epoch)) return;
    _whiteBalanceDesc = wbDesc;
    final maximum = selector?.range?.max;
    final enumSlots = selector?.enumValues
        ?.whereType<num>()
        .map((v) => v.toInt())
        .where((v) => v >= 1 && v <= 7)
        .toList();
    final slotCount = maximum is num
        ? maximum.toInt().clamp(1, 7)
        : (enumSlots != null && enumSlots.isNotEmpty
              ? enumSlots.reduce((a, b) => a > b ? a : b)
              : 7);
    final slots = await session.scanPresetSummaries(
      slotCount: slotCount,
      supportedProperties: properties,
      onProgress: (done, total) {
        if (_current(epoch)) setState(() => _stage = '正在读取槽位列表（$done/$total）…');
      },
    );
    if (!_current(epoch)) return;
    final readable = slots
        .where(
          (s) =>
              s.slotSelectEffective && (s.isSummary || s.settings.isNotEmpty),
        )
        .length;
    _say('已读取 $readable/${slots.length} 个预设槽');
    setState(() {
      _slots = slots;
      _stage = '已连接';
      _operationError = false;
    });
  }

  /// 选中目标槽并做备份 + 生成写入计划。
  Future<void> _selectSlot(int slot) => _guard(() async {
    final camera = _camera;
    if (_writer == null || camera == null) return;
    if (!_slots.any(
      (s) =>
          s.slot == slot &&
          s.slotSelectEffective &&
          (s.isSummary || s.settings.isNotEmpty),
    )) {
      return;
    }
    final epoch = _connectionEpoch;
    final recovery = await _ensureRecovery();
    final existing = await recovery.pending();
    if (!_current(epoch)) return;
    for (final record in existing.where(
      (r) =>
          r.camera.model == camera.model &&
          r.camera.serialNumber == camera.serialNumber,
    )) {
      if (record.phase == PresetRecoveryPhase.prepared) {
        await recovery.discardPrepared(record);
      } else if (record.phase != PresetRecoveryPhase.written) {
        _say('该相机有未完成的写入，请先重新核验当前状态或恢复原始备份。');
        return;
      }
    }
    if (!_current(epoch)) return;
    // 用「并入用户选定项之后」的映射，未决项选定后才会进入写入计划
    final mapping = _effectiveMapping();

    setState(() {
      _targetSlot = slot;
      _writeResult = null;
      _stage = '正在读取 C$slot 并备份…';
    });

    final record = await recovery.prepare(
      camera: camera,
      slot: slot,
      name: _presetName(),
      values: mapping.values,
      onlyProps: mapping.affectedPropIds,
    );
    if (!_current(epoch)) return;
    final issue = await _checkPlanCapabilities(record.plan);
    if (!_current(epoch)) return;
    final records = await recovery.pending();
    if (!_current(epoch)) return;
    setState(() {
      _planCapabilityIssue = issue;
      _record = record;
      _recoveries = records;
      _plan = record.plan;
      _slots = [
        for (final slotInfo in _slots)
          if (slotInfo.slot != slot)
            slotInfo
          else
            PresetSlot(
              slot: slot,
              name: slotInfo.name,
              slotSelectEffective: true,
              settings: [
                for (final e in record.backup.props.entries)
                  RawProp(id: e.key, bytes: e.value),
              ],
            ),
      ];
      _stage = '已保存 C$slot 原始备份（${record.backup.fieldCount} 项）';
      _operationError = false;
    });
  });

  /// 中文仅用于展示；首次写入就使用相机专用短名称。
  String _presetName() => cameraPresetName(widget.recipe);

  /// 把用户的未决项选择并入映射值。
  ///
  /// 选定后该项从「未决」转为「已映射」，其影响的寄存器也会进入
  /// [RecipeMappingResult.affectedPropIds]，从而进入写入计划。
  RecipeMappingResult _effectiveMapping() {
    final base = _mapping!;
    final filmSim = _filmSimChoice;
    final needsInject = !base.hasFilmSimulation && filmSim != null;
    if (_pendingChoice.isEmpty && !needsInject) return _withDeviceSupport(base);

    final values = base.values.clone();
    final newlyMapped = <MappedField>[];

    // 原文未确定唯一胶片模拟、而用户已显式选择：并入映射，保留原值说明。
    // 一旦并入，0xD192 就会进入 affectedPropIds，从而进入写入计划。
    if (needsInject) {
      values.filmSimulation = filmSim;
      final rawFilm = _unresolvedFilm?.rawValue;
      newlyMapped.add(
        MappedField(
          'Film Simulation',
          '${rawFilm == null || rawFilm.isEmpty ? "原文参数未提供胶片模拟" : "原文「$rawFilm」未确定"}'
              ' + 用户选定「${filmSimLabels[filmSim] ?? filmSim}」→ '
              '0x${filmSim.toRadixString(16).toUpperCase()}',
        ),
      );
    }

    for (final e in _pendingChoice.entries) {
      if (!e.key.startsWith('Grain')) continue;
      final pending = base.unmapped.firstWhere((u) => u.label == e.key);
      final grain = parseGrainMenu(pending.rawValue);
      if (grain == null || grain.strength == GrainStrength.off) continue;
      final strong = grain.strength == GrainStrength.strong;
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

    return _withDeviceSupport(
      RecipeMappingResult(
        values: values,
        mapped: [...base.mapped, ...newlyMapped],
        unmapped: base.unmapped
            .where(
              (u) =>
                  !_pendingChoice.containsKey(u.label) &&
                  !(needsInject && u.label == 'Film Simulation'),
            )
            .toList(growable: false),
      ),
    );
  }

  RecipeMappingResult _withDeviceSupport(RecipeMappingResult mapping) {
    final info = _deviceInfo;
    return info == null
        ? mapping
        : mapping.forSupportedProperties(
            info.properties.toSet(),
            rawParams: widget.recipe.params,
          );
  }

  /// 用户改动了会进入写入计划的选项后，用**已有备份**重建计划。
  ///
  /// 不重新读一遍槽位：备份已经在手，重建是纯计算。这样用户在页面上
  /// 改胶片模拟时不会被迫重新选一次槽位。
  Future<void> _replanFromBackup() async {
    setState(() => _partialWriteAccepted = false);
    final record = _record;
    if (record == null || _recovery == null) {
      setState(() {
        _plan = null;
        _writeResult = null;
      });
      return;
    }
    await _guard(() async {
      final epoch = _connectionEpoch;
      final mapping = _effectiveMapping();
      final updated = await _recovery!.replan(
        record,
        name: _presetName(),
        values: mapping.values,
        onlyProps: mapping.affectedPropIds,
      );
      if (!_current(epoch)) return;
      final issue = await _checkPlanCapabilities(updated.plan);
      if (!_current(epoch)) return;
      setState(() {
        _planCapabilityIssue = issue;
        _record = updated;
        _plan = updated.plan;
        _writeResult = null;
      });
    });
  }

  bool get _canChangePlan =>
      !_busy &&
      (_record == null ||
          (!_operationError && _record!.phase == PresetRecoveryPhase.prepared));

  UnmappedField? get _unresolvedFilm =>
      _mapping?.unmapped.where((u) => u.label == 'Film Simulation').firstOrNull;

  /// 配方未确定唯一胶片模拟、且用户尚未决定 → 阻塞写入。
  bool get _needsFilmSimDecision =>
      _mapping != null &&
      !_mapping!.hasFilmSimulation &&
      _filmSimChoice == null &&
      !_keepCameraFilmSim;

  List<UnmappedField> get _remainingSettings => _effectiveMapping().unmapped
      .where((u) => !u.isShootingSetting && u.label != 'Film Simulation')
      .toList(growable: false);

  bool get _needsPartialAcceptance => _remainingSettings.isNotEmpty;

  String _fieldDescription(UnmappedField field) =>
      '${paramLabelsCn[field.label] ?? field.label}：${field.rawValue}';

  Future<String?> _checkPlanCapabilities(PresetWritePlan plan) async {
    final session = _session;
    final info = _deviceInfo;
    if (session == null || info == null) throw PresetIoException('相机已断开，请重新连接');
    final epoch = _connectionEpoch;
    final descriptors = <int, PropDesc?>{};
    for (final id in plan.changes.map((change) => change.propId).toSet()) {
      if (!info.properties.contains(id)) continue;
      descriptors[id] = await session.getPropDesc(id);
      if (!_current(epoch)) throw PresetIoException('连接已变化，请重新连接相机');
    }
    return presetCapabilityIssue(plan, info.properties.toSet(), descriptors);
  }

  String? get _capabilityIssue {
    // 已有计划时只检查实际拟修改项；已一致的只读字段只回读，不会重写。
    if (_plan != null) return _planCapabilityIssue;
    final mapping = _effectiveMapping();
    final info = _deviceInfo;
    if (info == null || !mapping.affectedPropIds.contains(0xD199)) return null;
    if (!info.properties.contains(0xD199)) {
      return '当前相机或 USB 模式未开放白平衡写入，请检查相机连接模式。';
    }
    final descriptor = _whiteBalanceDesc;
    if (descriptor == null) return null;
    if (!descriptor.writable) return '相机声明白平衡为只读，请检查机身状态后重连。';
    if (descriptor.isEnumeration &&
        !descriptor.enumValues!.whereType<num>().any(
          (v) => (v.toInt() & 0xFFFF) == mapping.values.whiteBalance,
        )) {
      return '相机当前不支持配方指定的白平衡模式；已停止写入，请检查机型、固件与连接模式。';
    }
    return null;
  }

  Future<void> _write() => _guard(() async {
    final recovery = _recovery;
    final record = _record;
    final camera = _camera;
    final plan = _plan;
    if (recovery == null ||
        record == null ||
        camera == null ||
        plan == null ||
        _capabilityIssue != null ||
        _needsFilmSimDecision ||
        (_needsPartialAcceptance && !_partialWriteAccepted)) {
      return;
    }
    final epoch = _connectionEpoch;

    setState(() => _stage = '正在写入 C${plan.slot}…');
    final result = await recovery.write(record, currentCamera: camera);
    if (!_current(epoch)) return;
    final records = await recovery.pending();
    if (!_current(epoch)) return;
    setState(() {
      _writeResult = result;
      _recoveries = records;
      _record = records.where((r) => r.id == record.id).firstOrNull;
      _stage = _resultTitle(result);
    });
    _say('写入结果：$result');
    for (final r in result.rejected) {
      _say('  · ${r.label} 写入失败：相机拒绝，配方未完整保存');
    }
    for (final m in result.verifyMismatches) {
      _say('  ⚠️ 校验不一致：$m');
    }
  });

  bool _canReverify(PresetRecoveryRecord record) =>
      record.phase == PresetRecoveryPhase.failed ||
      record.phase == PresetRecoveryPhase.writing;

  Future<void> _reverifyRecord(PresetRecoveryRecord record) => _guard(() async {
    final recovery = _recovery;
    final camera = _camera;
    if (recovery == null || camera == null || !record.camera.matches(camera)) {
      return;
    }
    final epoch = _connectionEpoch;
    setState(() => _stage = '正在重新核验 C${record.backup.slot}…');
    final failures = await recovery.reverify(record, currentCamera: camera);
    if (!_current(epoch)) return;
    final records = await recovery.pending();
    if (!_current(epoch)) return;
    setState(() {
      _recoveries = records;
      _operationError = failures.isNotEmpty;
      if (failures.isEmpty) {
        _record = null;
        _plan = null;
        _targetSlot = null;
        _writeResult = null;
      }
      _stage = failures.isEmpty ? '原计划目标已核验，原始备份仍保留' : '仍有差异，原始备份已保留';
    });
    _say(
      failures.isEmpty
          ? '已重新核验全部目标和名称，未重写配方参数。'
          : '重新核验不一致：${failures.join("；")}',
    );
    if (failures.isEmpty) await _loadSlots();
  });

  Future<void> _restoreRecord(PresetRecoveryRecord record) => _guard(() async {
    final recovery = _recovery;
    final camera = _camera;
    if (recovery == null || camera == null || !record.camera.matches(camera)) {
      return;
    }
    final epoch = _connectionEpoch;
    setState(() {
      _stage = '正在恢复 C${record.backup.slot}…';
      _writeResult = null;
    });
    final mismatches = await recovery.restore(record, currentCamera: camera);
    if (!_current(epoch)) return;
    final records = await recovery.pending();
    if (!_current(epoch)) return;
    setState(() {
      _recoveries = records;
      if (_record?.id == record.id) {
        _record = records.where((r) => r.id == record.id).firstOrNull;
      }
      _operationError = mismatches.isNotEmpty;
    });
    if (mismatches.isEmpty) {
      _say('✅ 已按备份逐字节还原 C${record.backup.slot}，回读一致');
      setState(() {
        _stage = '已恢复原始备份';
        _operationError = false;
        _record = null;
        _plan = null;
        _targetSlot = null;
        _writeResult = null;
      });
      // 原设置已经恢复并删除事务，再读取列表回到选槽流程。
      await _loadSlots();
    } else {
      _say('⚠️ 回滚后有 ${mismatches.length} 项不一致：${mismatches.join("；")}');
      setState(() => _stage = '回滚不完整');
    }
  });

  Future<bool> _confirmDiscard(PresetRecoveryRecord record) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('保留当前配方并移除旧备份？'),
          content: Text(
            '移除后，将无法恢复 C${record.backup.slot} 到这次导入前的内容。当前相机设置不会改变。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('继续保留备份'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('保留配方，移除旧备份'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _discardRecord(PresetRecoveryRecord record) => _guard(() async {
    final recovery = _recovery;
    if (recovery == null) return;
    final epoch = _connectionEpoch;
    if (record.phase == PresetRecoveryPhase.prepared) {
      await recovery.discardPrepared(record);
    } else if (record.phase == PresetRecoveryPhase.written) {
      if (!await _confirmDiscard(record) || !_current(epoch)) return;
      await recovery.discardCompleted(record);
    } else {
      return;
    }
    final records = await recovery.pending();
    if (!_current(epoch)) return;
    setState(() {
      _recoveries = records;
      if (_record?.id == record.id) {
        _record = null;
        _plan = null;
        _targetSlot = null;
        _writeResult = null;
      }
      _operationError = false;
      _stage = '已移除旧计划，可重新选择槽位备份';
    });
  });

  String _resultTitle(PresetWriteResult result) => result.ok
      ? _needsPartialAcceptance
            ? '已写入支持项，配方仍需手动补全'
            : '全部写入并回读一致'
      : result.written.isEmpty && !result.nameWritten
      ? '写入失败，原始备份已保留'
      : '部分写入，配方未完整保存';

  @override
  Widget build(BuildContext context) {
    final mapping = _effectiveMapping();
    final theme = Theme.of(context);
    final unfinished = _unfinishedRecovery;
    final needsAttention =
        _needsFilmSimDecision ||
        _needsPartialAcceptance ||
        _capabilityIssue != null;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('导入到机身预设槽'),
          actions: [
            IconButton(
              tooltip: '更多操作',
              icon: AnimatedIconSwap(
                child: Icon(
                  _showDetails
                      ? Icons.close_rounded
                      : Icons.more_horiz_rounded,
                  key: ValueKey(_showDetails),
                ),
              ),
              onPressed: () => setState(() => _showDetails = !_showDetails),
            ),
          ],
        ),
        bottomNavigationBar: _importBar(theme),
        body: ContentArrival(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: [
              _recipeCard(theme),
              const SizedBox(height: 16),
              SmoothStateSwitcher(
                child: _session == null
                    ? KeyedSubtree(
                        key: const ValueKey('typec-connect-card'),
                        child: _connectCard(theme),
                      )
                    : KeyedSubtree(
                        key: const ValueKey('typec-slot-card'),
                        child: _slotCard(theme),
                      ),
              ),
              AnimatedReveal(
                visible: _busy,
                child: const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: LinearProgressIndicator(),
                ),
              ),
              if (unfinished != null && !_showDetails) ...[
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('上次导入未通过校验，可重新核验当前状态或恢复原设置。'),
                        const SizedBox(height: 12),
                        if (_canReverify(unfinished))
                          OutlinedButton.icon(
                            onPressed:
                                _busy || !unfinished.camera.matches(_camera!)
                                ? null
                                : () => _reverifyRecord(unfinished),
                            icon: const Icon(Icons.fact_check_outlined),
                            label: const Text('重新核验当前状态'),
                          ),
                        OutlinedButton.icon(
                          onPressed:
                              _busy || !unfinished.camera.matches(_camera!)
                              ? null
                              : () => _restoreRecord(unfinished),
                          icon: const Icon(Icons.restore),
                          label: const Text('恢复原设置'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (needsAttention && !_showDetails && _writeResult == null) ...[
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _needsFilmSimDecision
                              ? '这条配方需要先确定胶片模拟。'
                              : _capabilityIssue != null
                              ? '相机当前不支持这条配方的部分设置。'
                              : _partialWriteAccepted
                              ? '将导入支持项，其余 ${_remainingSettings.length} 项需手动设置。'
                              : '这条配方有 ${_remainingSettings.length} 项需要手动设置。',
                        ),
                        TextButton(
                          onPressed: () => setState(() => _showDetails = true),
                          child: const Text('查看并处理'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (_operationError &&
                  _session != null &&
                  _writeResult == null &&
                  unfinished == null) ...[
                const SizedBox(height: 12),
                const Text('操作未完成，请重新读取槽位后重试。'),
                if (_targetSlot != null)
                  TextButton(
                    onPressed: _busy ? null : () => _selectSlot(_targetSlot!),
                    child: const Text('重新读取'),
                  ),
              ],
              if (_writeResult case final result?) ...[
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(
                          result.ok
                              ? Icons.check_circle_rounded
                              : Icons.info_outline_rounded,
                          size: 36,
                          color: result.ok
                              ? theme.colorScheme.primary
                              : theme.colorScheme.error,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          result.ok
                              ? (_needsPartialAcceptance
                                    ? '已导入支持的设置'
                                    : '已导入 C${result.slot}')
                              : '导入未完成',
                          style: theme.textTheme.titleLarge,
                        ),
                        if (!result.ok)
                          TextButton(
                            onPressed: () =>
                                setState(() => _showDetails = true),
                            child: const Text('查看原因与恢复'),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
              if (_showDetails) ...[
                const SizedBox(height: 24),
                const SectionHeading('参数与记录'),
                Text('机身名称：${_presetName()}', style: theme.textTheme.bodySmall),
                if (!mapping.hasFilmSimulation) ...[
                  _filmSimCard(theme),
                  const SizedBox(height: 12),
                ],
                _mappingCard(theme, mapping),
                if (_needsPartialAcceptance && !_partialWriteAccepted) ...[
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: _canChangePlan
                        ? () => setState(() {
                            _partialWriteAccepted = true;
                            _showDetails = false;
                          })
                        : null,
                    child: const Text('仅导入支持项'),
                  ),
                ],
                if (_plan != null) ...[
                  const SizedBox(height: 12),
                  _planCard(theme),
                ],
                if (_record?.phase == PresetRecoveryPhase.prepared) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _busy ? null : () => _discardRecord(_record!),
                    child: const Text('取消本次计划'),
                  ),
                ],
                if (_visibleRecoveries.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _recoveryCard(theme),
                ],
                if (_writeResult != null) ...[
                  const SizedBox(height: 12),
                  _resultCard(theme),
                ],
                if (_log.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _logCard(theme),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _importBar(ThemeData theme) {
    final success = _writeResult?.ok == true;
    final connected = _session != null;
    final enabled =
        !_busy &&
        _canUseUsb &&
        (success ||
            !connected ||
            (_plan != null &&
                !_operationError &&
                _capabilityIssue == null &&
                !_needsFilmSimDecision &&
                (!_needsPartialAcceptance || _partialWriteAccepted)));
    final label = _busy
        ? (_stage?.startsWith('正在写入') == true
              ? '正在导入…'
              : _stage?.startsWith('正在恢复') == true
              ? '正在恢复…'
              : _targetSlot != null
              ? '正在准备…'
              : '正在连接…')
        : success
        ? '完成'
        : !connected
        ? '重新连接'
        : '导入';
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: !enabled
              ? null
              : success
              ? () => Navigator.maybePop(context)
              : !connected
              ? _connect
              : _write,
          icon: AnimatedIconSwap(
            child: Icon(
              success
                  ? Icons.check_rounded
                  : connected
                  ? Icons.download_rounded
                  : Icons.usb_rounded,
              key: ValueKey('$success-$connected'),
            ),
          ),
          label: AnimatedCountText(
            label,
            alignment: Alignment.center,
          ),
        ),
      ),
    );
  }

  Widget _recipeCard(ThemeData t) => Card(
    color: AppColors.ink,
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.recipe.titleZh,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            '选择一个相机预设槽，即可导入。',
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
        ],
      ),
    ),
  );

  /// 胶片模拟缺失或待确定卡片。
  ///
  /// 这不是"可选优化"，而是**这条配方能不能被复现**的前提：
  /// 胶片模拟决定色调/对比/色相基调，其余参数都是围着它微调。
  /// 缺了它照写其余参数，得到的预设复现不出这条配方。
  Widget _filmSimCard(ThemeData t) {
    final decided = _filmSimChoice != null || _keepCameraFilmSim;
    final accent = decided ? t.colorScheme.primary : t.colorScheme.error;
    final rawFilm = _unresolvedFilm?.rawValue;
    final hasOriginal = rawFilm != null && rawFilm.isNotEmpty;

    return Card(
      color: accent.withValues(alpha: 0.06),
      shape: RoundedRectangleBorder(
        side: BorderSide(color: accent.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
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
                    hasOriginal ? '请确定这条配方的胶片模拟' : '这条配方未标注胶片模拟',
                    style: t.textTheme.titleSmall?.copyWith(color: accent),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${hasOriginal ? "原文：$rawFilm\n\n原文包含多个候选或尚未识别，不能自动替你确定。" : "原文参数未明确提供胶片模拟。"}'
              '胶片模拟决定色调、对比与色相基调；请显式选择一个，或确认保持机身当前设置。',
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
                    onSelected: !_canChangePlan
                        ? null
                        : (_) {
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
              onChanged: !_canChangePlan
                  ? null
                  : (v) {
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
    final remaining = _remainingSettings;
    final shooting = m.unmapped.where((u) => u.isShootingSetting).toList();
    final sourceParams = canonicalizeParams(widget.recipe.params);
    final defaultedGrain =
        !sourceParams.containsKey(ParamKeys.grainSize) &&
        m.mapped.any(
          (field) => field.label == 'Grain Effect' || field.label == 'Grain',
        ) &&
        parseGrainMenu(
              '${sourceParams[ParamKeys.grainEffect] ?? ''}',
              defaultMissingSize: true,
            )?.sizeWasDefaulted ==
            true;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeading('参数检查'),
                Text(
                  pending.isEmpty
                      ? '已识别 ${m.mapped.length} 项参数，连接后会检查机身支持情况。'
                      : '有 ${pending.length} 项需要你选定，完成后才能准确复现。',
                  style: t.textTheme.bodySmall,
                ),
                if (pending.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  for (final u in pending) _pendingRow(t, u),
                ],
                if (defaultedGrain)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '颗粒效果：原文未指定尺寸，已按小补全，保留原粗糙度。',
                      style: t.textTheme.bodySmall,
                    ),
                  ),
                if (remaining.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    '以下 ${remaining.length} 项不会自动传输，需手动补全：',
                    style: t.textTheme.titleSmall,
                  ),
                  for (final field in remaining)
                    Text(
                      '${_fieldDescription(field)}（${field.reason}）',
                      style: t.textTheme.bodySmall,
                    ),
                ],
                if (shooting.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    '拍摄时手动设置：${shooting.map(_fieldDescription).join('；')}',
                    style: t.textTheme.bodySmall,
                  ),
                ],
                if (_capabilityIssue case final issue?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      issue,
                      style: t.textTheme.bodySmall?.copyWith(
                        color: t.colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          ExpansionTile(
            title: const Text(
              '查看参数映射',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            tilePadding: const EdgeInsets.symmetric(horizontal: 20),
            childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            shape: const Border(),
            collapsedShape: const Border(),
            children: [
              for (final x in m.mapped)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.check_rounded, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${paramLabelsCn[x.label] ?? x.label}：${x.detail}',
                          style: t.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pendingRow(ThemeData t, UnmappedField u) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${paramLabelsCn[u.label] ?? u.label}：${u.rawValue} → ${u.reason}',
          style: t.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final c in u.choices)
              ChoiceChip(
                label: Text(c),
                selected: _pendingChoice[u.label] == c,
                onSelected: !_canChangePlan
                    ? null
                    : (v) => setState(() {
                        if (v) {
                          _pendingChoice[u.label] = c;
                        } else {
                          _pendingChoice.remove(u.label);
                        }
                        _reselect();
                      }),
              ),
          ],
        ),
      ],
    ),
  );

  /// 未决项变化后重算计划。
  void _reselect() {
    unawaited(_replanFromBackup());
  }

  Widget _recoveryCard(ThemeData t) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('已保存的原始备份', style: t.textTheme.titleSmall),
          const SizedBox(height: 8),
          Text(
            '断线、关闭页面或重启应用后，原始字节仍保存在本机。恢复会核对型号、固件和序列号，只有回读一致才移除记录。',
            style: t.textTheme.bodySmall,
          ),
          for (final record in _visibleRecoveries) ...[
            const SizedBox(height: 12),
            Text(
              '${record.camera.model} · 固件 ${record.camera.firmware} · C${record.backup.slot}',
              style: t.textTheme.labelLarge,
            ),
            Text(
              '备份时间：${record.backup.takenAt.toLocal().toString().split(".").first}\n'
              '${record.phase == PresetRecoveryPhase.written
                  ? "上次写入已完整回读，可恢复或保留当前配方。"
                  : record.phase == PresetRecoveryPhase.prepared
                  ? "上次计划尚未开始写入，可放弃此计划。"
                  : "上次操作未通过校验，请重新核验写入结果或恢复原始内容。"}',
              style: t.textTheme.bodySmall,
            ),
            if (_camera == null || !record.camera.matches(_camera!))
              Text(
                '请连接备份所属的同一台相机，并保持相同固件版本。',
                style: t.textTheme.bodySmall?.copyWith(
                  color: t.colorScheme.error,
                ),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (_canReverify(record))
                  OutlinedButton.icon(
                    onPressed:
                        _busy ||
                            _recovery == null ||
                            _camera == null ||
                            !record.camera.matches(_camera!)
                        ? null
                        : () => _reverifyRecord(record),
                    icon: const Icon(Icons.fact_check_outlined),
                    label: const Text('重新核验当前状态'),
                  ),
                OutlinedButton.icon(
                  onPressed:
                      _busy ||
                          _recovery == null ||
                          _camera == null ||
                          !record.camera.matches(_camera!)
                      ? null
                      : () => _restoreRecord(record),
                  icon: const Icon(Icons.restore),
                  label: Text('恢复 C${record.backup.slot} 原始备份'),
                ),
                if (record.phase == PresetRecoveryPhase.prepared ||
                    record.phase == PresetRecoveryPhase.written)
                  TextButton(
                    onPressed:
                        _busy ||
                            _recovery == null ||
                            _camera == null ||
                            !record.camera.matches(_camera!)
                        ? null
                        : () => _discardRecord(record),
                    child: Text(
                      record.phase == PresetRecoveryPhase.prepared
                          ? '放弃未写入计划'
                          : '保留当前配方，移除旧备份',
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    ),
  );

  Widget _connectCard(ThemeData t) => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Icon(Icons.usb_rounded, size: 32, color: t.hintColor),
          const SizedBox(height: 12),
          Text(
            !_canUseUsb
                ? '相机导入暂仅支持 Android'
                : _busy
                ? '正在连接相机…'
                : _wasDisconnected
                ? '相机已断开'
                : '请连接相机',
            style: t.textTheme.titleMedium,
          ),
          if (!_busy && _canUseUsb) ...[
            const SizedBox(height: 8),
            Text(
              '请用数据线连接相机，并将相机设置为 USB RAW 转换／备份恢复模式。',
              textAlign: TextAlign.center,
              style: t.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    ),
  );

  Widget _slotCard(ThemeData t) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading('选择预设槽'),
          if (_deviceInfo case final info?)
            Text(
              '${info.model} · 已连接',
              style: t.textTheme.bodySmall?.copyWith(color: t.hintColor),
            ),
          const SizedBox(height: 14),
          if (_slots.isEmpty && !_hasCameraRecoveries && !_busy)
            OutlinedButton(
              onPressed: () => _guard(_loadSlots),
              child: const Text('读取槽位列表'),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final slot in _slots)
                ChoiceChip(
                  label: Text(_slotLabel(slot)),
                  selected: _targetSlot == slot.slot,
                  onSelected:
                      _busy ||
                          _camera?.isComplete != true ||
                          !slot.slotSelectEffective ||
                          (!slot.isSummary && slot.settings.isEmpty)
                      ? null
                      : (_) => _selectSlot(slot.slot),
                ),
            ],
          ),
          if (_slots.any((slot) => !slot.slotSelectEffective)) ...[
            const SizedBox(height: 12),
            Text(
              '部分槽位未通过回读确认，已禁止选择。请检查相机连接模式后重连。',
              style: t.textTheme.bodySmall,
            ),
          ],
          if (_targetSlot != null) ...[
            const SizedBox(height: 16),
            Text(
              '将「${widget.recipe.titleZh}」导入 C$_targetSlot',
              style: t.textTheme.bodyMedium,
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
    final film = s.byId[0xD192];
    return film == null ? null : presetValueLabel(film.id, film.bytes);
  }

  Widget _planCard(ThemeData t) {
    final plan = _plan!;
    return Card(
      color: t.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.preview, size: 18),
                const SizedBox(width: 6),
                Text(
                  '将改动 ${plan.changes.length} 项参数',
                  style: t.textTheme.titleSmall,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '配方：${widget.recipe.titleZh} · 机身名称：${plan.name}',
              style: t.textTheme.bodySmall,
            ),
            if (plan.changes.isEmpty)
              Text(
                plan.nameNeedsWrite ? '参数已一致，仅需更新名称。' : '参数和名称均已一致，无需改动。',
                style: t.textTheme.bodySmall,
              ),
            ...plan.changes.map(
              (c) => Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '${c.label}：${presetValueLabel(c.propId, c.before)} → ${presetValueLabel(c.propId, c.after)}',
                  style: t.textTheme.bodySmall,
                ),
              ),
            ),
            if (plan.nameNeedsWrite)
              Text(
                '预设名称：${presetValueLabel(0xD18D, plan.sourceBackup!.props[0xD18D]!)} → ${plan.name}',
                style: t.textTheme.bodySmall,
              ),
            if (plan.changes.isNotEmpty)
              ExpansionTile(
                title: const Text('查看原始字节'),
                tilePadding: EdgeInsets.zero,
                children: [
                  for (final change in plan.changes)
                    Text(
                      '${change.label}：${presetBytesLabel(change.before)} → ${presetBytesLabel(change.after)}',
                      style: t.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                      ),
                    ),
                ],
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

  Widget _resultCard(ThemeData t) {
    final r = _writeResult!;
    final color = r.ok ? Colors.green : t.colorScheme.error;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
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
                Expanded(
                  child: Text(_resultTitle(r), style: t.textTheme.titleSmall),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '已写入 ${r.written.length} 项'
              '${r.rejected.isEmpty ? "" : "，被拒 ${r.rejected.length} 项"}'
              '；预设名称${r.nameWritten ? (r.nameChanged ? "已写入" : "已一致") : "未写入"}',
              style: t.textTheme.bodySmall,
            ),
            if (_remainingSettings.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('仍需手动补全：', style: t.textTheme.titleSmall),
              for (final field in _remainingSettings)
                Text(_fieldDescription(field), style: t.textTheme.bodySmall),
            ],
            if (_keepCameraFilmSim)
              Text('胶片模拟保持机身当前设置。', style: t.textTheme.bodySmall),
            if (!r.nameWritten)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '名称未能写入相机，请检查机身状态后重试；参数结果见上方统计。',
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
      padding: const EdgeInsets.all(20),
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
}
