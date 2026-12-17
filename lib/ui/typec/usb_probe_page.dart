/// USB 通路诊断页 —— 真机验证「Type-C 直连富士相机」的探针。
///
/// 目的：在投入移植完整 PTP 层（约 1900 行）之前，先用最小闭环证明
/// 「手机 → 相机」这条 USB 链路真的能跑通：
///   枚举设备 → 申请授权 → 打开并 claim 接口 → OpenSession → GetDeviceInfo
///
/// 一旦这里能读出机型名，后续的寄存器读写就只是体力活；
/// 反之若卡在 claim / bulkTransfer，则整条路线都要重新评估 —— 所以先验它。
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/ptp/fuji_enums.dart';
import '../../core/ptp/fuji_session.dart';
import '../../core/ptp/preset_translate.dart';
import '../../core/ptp/ptp_transport.dart';
import '../../platform/fuji_usb_android.dart';
import '../app_theme.dart';
import '../app_widgets.dart';

class UsbProbePage extends StatefulWidget {
  const UsbProbePage({super.key});

  @override
  State<UsbProbePage> createState() => _UsbProbePageState();
}

class _UsbProbePageState extends State<UsbProbePage> {
  final List<String> _log = [];
  List<FujiUsbDevice> _devices = const [];
  List<PresetSlot> _slots = const [];
  bool _busy = false;
  String? _result;

  void _say(String message) {
    // 同时写 logcat（Android 上 print 会进 logcat，便于 adb 取证）
    debugPrint('[USB-PROBE] $message');
    if (!mounted) return;
    setState(() => _log.add(message));
  }

  Future<void> _run(String label, Future<void> Function() body) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _result = null;
    });
    _say('── $label ──');
    try {
      await body();
    } on FujiUsbException catch (e) {
      _say('❌ ${e.code}: ${e.message}');
      if (e.isClaimFailure) {
        _say(
          '提示：接口被占用。可尝试 ①拔插相机 ②确认相机 CONNECTION MODE '
          '= USB RAW CONV./BACKUP RESTORE ③在系统「USB 设备选择应用」里选本 App',
        );
      }
      setState(() => _result = '失败：${e.code}');
    } on PtpException catch (e) {
      _say(
        '❌ PTP 错误[${e.responseCode == null ? '-' : e.responseCode!.toRadixString(16)}]: '
        '${e.message}',
      );
      setState(() => _result = '失败：${e.message}');
    } catch (e) {
      _say('❌ 未预期错误：$e');
      setState(() => _result = '失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() => _run('扫描富士 USB 设备', () async {
    final list = await AndroidUsbTransport.listDevices();
    if (mounted) setState(() => _devices = list);
    if (list.isEmpty) {
      _say(
        '未发现富士设备（vid=0x04CB）。请确认相机已用 C-C 线连上手机、'
        '且相机已开机。',
      );
    } else {
      for (final d in list) {
        _say('发现：$d');
      }
      _say('共 ${list.length} 台');
    }
  });

  Future<void> _handshake() => _run('连接 + PTP 握手', () async {
    var list = _devices;
    if (list.isEmpty) {
      list = await AndroidUsbTransport.listDevices();
      if (mounted) setState(() => _devices = list);
    }
    if (list.isEmpty) {
      _say('没有可连接的设备，先扫描。');
      return;
    }

    final device = list.first;
    _say('目标：$device');

    _say('① 申请 USB 权限…');
    final transport = await AndroidUsbTransport.connect(device);
    _say('② 已打开并 claim 接口（OUT=#${transport.epOut}, IN=#${transport.epIn}）');

    final ptp = PtpTransport(transport, log: _say);
    final session = FujiSession(ptp, log: _say);

    try {
      _say('③ OpenSession…');
      await session.openSession();
      _say('④ GetDeviceInfo…');
      final info = await session.getDeviceInfo();
      _say('✅ 握手成功：$info');

      // ★ 关键判据：相机声明支持哪些富士私有属性。
      //   预设寄存器若不在其中，说明当前机型/USB 模式下该寄存器块不可用，
      //   读出来的值没有意义。
      final fuji = info.fujiProperties;
      _say(
        '相机声明的富士私有属性（${fuji.length} 个）：'
        '${fuji.map((p) => '0x${p.toRadixString(16).toUpperCase()}').join(' ')}',
      );
      for (final reg in const [0xD18C, 0xD18D, 0xD18E, 0xD1A5]) {
        final ok = info.properties.contains(reg);
        _say(
          '  ${ok ? "✅" : "❌"} 0x${reg.toRadixString(16).toUpperCase()} '
          '${ok ? "在支持列表中" : "**不在**支持列表中"}',
        );
      }

      _say(
        '支持的操作码：'
        '${info.operations.map((p) => '0x${p.toRadixString(16).toUpperCase()}').join(' ')}',
      );

      if (mounted) setState(() => _result = '成功：${info.model}');
      await session.closeSession();
    } finally {
      await transport.close();
      _say('⑤ 已关闭连接');
    }
  });

  /// 只读扫描机身预设槽，并按寄存器表解码 —— 验证寄存器表在 X-T30 III 上是否成立。
  Future<void> _scanSlots() => _run('扫描预设槽（只读）', () async {
    var list = _devices;
    if (list.isEmpty) {
      list = await AndroidUsbTransport.listDevices();
      if (mounted) setState(() => _devices = list);
    }
    if (list.isEmpty) {
      _say('没有可连接的设备，先扫描。');
      return;
    }

    _say('目标：${list.first}');
    final transport = await AndroidUsbTransport.connect(list.first);
    _say('已打开并 claim 接口（OUT=#${transport.epOut}, IN=#${transport.epIn}）');
    final ptp = PtpTransport(transport, log: _say);
    final session = FujiSession(ptp, log: _say);
    try {
      await session.openSession();
      _say(
        '开始扫描槽位。注意：需临时写 0xD18C 切换读取的槽（结束会还原），'
        '不修改任何已保存的槽内参数。',
      );
      final slots = await session.scanPresets();
      if (mounted) setState(() => _slots = slots);
      _decodeSlots(slots);
      await session.closeSession();
    } finally {
      await transport.close();
      _say('已关闭连接');
    }
  });

  /// 用寄存器表把每个槽的原始字节解码成可读参数。
  ///
  /// 这是**寄存器表是否适用于本机型的判据**：表若成立，解出的胶片模拟、白平衡、
  /// 影调等应当是合理的已知值；若不成立，会立刻出现越界数值或未知枚举。
  ///
  /// 同时把**原始字节**打出来 —— 只有原始字节能区分「表不适用」与
  /// 「相机根本没返回该槽的数据（例如槽位选择没生效）」。
  void _decodeSlots(List<PresetSlot> slots) {
    for (final s in slots) {
      if (s.settings.isEmpty) continue;

      // 原始字节（这是判断"槽位是否真的切换了"的唯一依据）
      final raw = s.settings
          .map(
            (p) =>
                '${p.id.toRadixString(16).toUpperCase()}=${_hexBytes(p.bytes)}',
          )
          .join(' ');
      _say('C${s.slot} 原始 ${s.settings.length} 项：$raw');

      final v = translatePresetToUI(s.settings);
      final sim =
          filmSimLabels[v.filmSimulation] ??
          '?(0x${v.filmSimulation.toRadixString(16)})';
      final wb =
          wbModeLabels[v.whiteBalance] ??
          '0x${v.whiteBalance.toRadixString(16)}';
      _say(
        'C${s.slot} 解码 → $sim | DR${v.dynamicRange} | '
        '颗粒=0x${v.grainEffect.toRadixString(16)} | WB=$wb | '
        '高光=${v.highlightTone} 阴影=${v.shadowTone} | 色彩=${v.color} | '
        '锐度=${v.sharpness} | 降噪=${v.noiseReduction} | 清晰=${v.clarity} | '
        'R=${v.wbShiftR} B=${v.wbShiftB}',
      );
    }
  }

  static String _hexBytes(Uint8List b) =>
      b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

  /// 读取关键属性的**描述符**（相机自己声明的类型/可写性/取值范围）。
  ///
  /// 价值：胶片模拟、白平衡、高ISO降噪等枚举由**相机**给出，
  /// 是验证寄存器表（X100VI 逆向所得）是否适用于本机型的独立依据。
  Future<void> _readDescriptors() => _run('读取属性描述符', () async {
    var list = _devices;
    if (list.isEmpty) {
      list = await AndroidUsbTransport.listDevices();
      if (mounted) setState(() => _devices = list);
    }
    if (list.isEmpty) {
      _say('没有可连接的设备，先扫描。');
      return;
    }

    final transport = await AndroidUsbTransport.connect(list.first);
    final ptp = PtpTransport(transport, log: _say);
    final session = FujiSession(ptp, log: _say);
    try {
      await session.openSession();

      const targets = <int, String>{
        0xD18C: '槽位选择',
        0xD18D: '预设名称',
        0xD192: '胶片模拟',
        0xD199: '白平衡',
        0xD195: '颗粒效果',
        0xD1A1: '高ISO降噪',
      };

      for (final e in targets.entries) {
        final d = await session.getPropDesc(e.key);
        if (d == null) {
          _say('0x${e.key.toRadixString(16).toUpperCase()}（${e.value}）：读取失败');
          continue;
        }
        _say('0x${d.code.toRadixString(16).toUpperCase()}（${e.value}）：$d');
        if (d.isEnumeration) {
          // 枚举值转成可读名（能认出来的部分）
          final named = d.enumValues!
              .map((v) {
                final n = v is int ? v : null;
                if (n == null) return '$v';
                if (d.code == 0xD192) return '$n=${filmSimLabels[n] ?? "?"}';
                if (d.code == 0xD199) return '$n=${wbModeLabels[n] ?? "?"}';
                return '$n';
              })
              .join(', ');
          _say('  ↳ $named');
        }
      }

      await session.closeSession();
    } finally {
      await transport.close();
      _say('已关闭连接');
    }
  });

  Future<void> _confirmWriteTest() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('在 C7 槽执行写入与回滚测试？'),
        content: const Text(
          '测试会先逐字节备份相机 C7 预设槽，写入一条测试名称与胶片模拟，随后自动按原备份还原并校验。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('开始测试'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _writeTest();
    }
  }

  /// 首次写入测试 —— **空槽 C7，带完整备份与回滚**。
  ///
  /// 流程（每一步都打日志，失败即停止并回滚）：
  /// 1. 选槽 C7，把它的名称与 24 个参数**逐字节备份**
  /// 2. 写测试名称到 `0xD18D` → 立刻回读校验
  /// 3. 写单个参数 `0xD192`（胶片模拟 = Reala Ace）→ 回读校验
  /// 4. **按备份把 C7 完整写回**
  /// 5. 再次逐字节回读，确认回滚成功
  ///
  /// 选 C7 的理由：扫描显示它是空槽，测试不会损坏任何已有配方；
  /// 且无论如何都会按备份还原。
  Future<void> _writeTest() => _run('写入测试（空槽 C7 · 含备份与回滚）', () async {
    var list = _devices;
    if (list.isEmpty) {
      list = await AndroidUsbTransport.listDevices();
      if (mounted) setState(() => _devices = list);
    }
    if (list.isEmpty) {
      _say('没有可连接的设备，先扫描。');
      return;
    }

    const slot = 7;
    const testName = 'FLMAPP';

    final transport = await AndroidUsbTransport.connect(list.first);
    final ptp = PtpTransport(transport, log: _say);
    final session = FujiSession(ptp, log: _say);
    var sessionOpen = false;

    try {
      await session.openSession();
      sessionOpen = true;

      // ── 1. 选槽 + 备份 ──
      _say('── 步骤 1/5：选槽 C$slot 并读取原始内容 ──');
      final selOk = await session.writePropU16(0xD18C, slot);
      if (!selOk) {
        _say('❌ 选槽失败，中止（未做任何修改）');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));

      final backup = <int, Uint8List>{};
      final nameProp = await session.readProp(0xD18D);
      backup[0xD18D] = nameProp?.bytes ?? Uint8List(0);
      for (var pid = 0xD18E; pid <= 0xD1A5; pid++) {
        final p = await session.readProp(pid);
        if (p != null) backup[pid] = p.bytes;
      }
      _say(
        '已备份 C$slot 共 ${backup.length} 项：'
        '${backup.entries.map((e) => "0x${e.key.toRadixString(16).toUpperCase()}=${_hexBytes(e.value)}").join(' ')}',
      );

      // ── 2. 写名称 ──
      _say('── 步骤 2/5：写名称 0xD18D = 「$testName」 ──');
      final nameOk = await session.writePropString(0xD18D, testName);
      _say('写入返回：${nameOk ? "OK" : "被拒"}');
      final nameBack = await session.readProp(0xD18D);
      _say(
        '回读 0xD18D 原始 ${_hexBytes(nameBack?.bytes ?? Uint8List(0))} '
        '解码「${nameBack?.value}」',
      );

      // ── 3. 写单个参数 ──
      _say('── 步骤 3/5：写参数 0xD192（胶片模拟）= 0x13 (Reala Ace) ──');
      final paramOk = await session.writePropU16(0xD192, 0x13);
      _say('写入返回：${paramOk ? "OK" : "被拒"}');
      final paramBack = await session.readProp(0xD192);
      _say('回读 0xD192 原始 ${_hexBytes(paramBack?.bytes ?? Uint8List(0))}');

      // ── 4. 回滚 ──
      _say('── 步骤 4/5：按备份把 C$slot 完整写回 ──');
      var restored = 0;
      for (final e in backup.entries) {
        if (e.value.isEmpty) continue;
        final ok = await session.writePropRaw(e.key, e.value);
        if (ok) {
          restored++;
        } else {
          _say('⚠️ 0x${e.key.toRadixString(16).toUpperCase()} 回写被拒');
        }
      }
      _say('已回写 $restored/${backup.length} 项');

      // ── 5. 校验回滚 ──
      _say('── 步骤 5/5：逐字节校验回滚结果 ──');
      final bad = <String>[];
      for (final e in backup.entries) {
        final p = await session.readProp(e.key);
        final now = p?.bytes ?? Uint8List(0);
        if (!_sameBytes(e.value, now)) {
          bad.add(
            '0x${e.key.toRadixString(16).toUpperCase()}: '
            '备份 ${_hexBytes(e.value)} → 现在 ${_hexBytes(now)}',
          );
        }
      }
      if (bad.isEmpty) {
        _say('✅ 回滚校验通过：C$slot 已逐字节还原');
        if (mounted) setState(() => _result = '写入测试通过，C$slot 已还原');
      } else {
        _say('❌ 回滚后有 ${bad.length} 项不一致：\n${bad.join('\n')}');
        if (mounted) setState(() => _result = '⚠️ 回滚不完整，见日志');
      }
    } finally {
      if (sessionOpen) {
        try {
          await session.closeSession();
        } catch (_) {}
      }
      await transport.close();
      _say('已关闭连接');
    }
  });

  static bool _sameBytes(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// 寄存器写入探测：对同一个寄存器逐个试值，判断被拒的原因是「值域」还是别的。
  ///
  /// 用途：查清写入测试里 0xD190（动态范围）为何写 400 被拒。
  /// 在**空槽 C7** 上进行，结束会还原原值。
  Future<void> _probeRegisterWrite() => _run('寄存器写入探测（0xD190 动态范围）', () async {
    var list = _devices;
    if (list.isEmpty) {
      list = await AndroidUsbTransport.listDevices();
      if (mounted) setState(() => _devices = list);
    }
    if (list.isEmpty) {
      _say('没有可连接的设备，先扫描。');
      return;
    }

    const slot = 7;
    const reg = 0xD190;
    // 依次尝试：先 400（此前被拒），再降档，最后再试一次 400 看是否与顺序有关
    const candidates = [400, 200, 100, 300, 400];

    final transport = await AndroidUsbTransport.connect(list.first);
    final ptp = PtpTransport(transport, log: _say);
    final session = FujiSession(ptp, log: _say);
    try {
      await session.openSession();
      final selOk = await session.writePropU16(0xD18C, slot);
      if (!selOk) {
        _say('❌ 选槽失败');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));

      final orig = await session.readProp(reg);
      final origBytes = orig?.bytes ?? Uint8List(0);
      _say('C$slot 的 0xD190 原值：${_hexBytes(origBytes)}');

      for (final v in candidates) {
        final ok = await session.writePropRaw(reg, packU16(v));
        await Future<void>.delayed(const Duration(milliseconds: 80));
        final back = await session.readProp(reg);
        final backVal = back == null
            ? null
            : (back.bytes.length >= 2
                  ? back.bytes[0] | (back.bytes[1] << 8)
                  : null);
        _say(
          '写 0xD190 = $v → ${ok ? "接受" : "**被拒**"}；'
          '回读 = $backVal（${_hexBytes(back?.bytes ?? Uint8List(0))}）',
        );
      }

      // 还原
      if (origBytes.isNotEmpty) {
        await session.writePropRaw(reg, origBytes);
        _say('已还原 0xD190 = ${_hexBytes(origBytes)}');
      }
      await session.closeSession();
    } finally {
      await transport.close();
      _say('已关闭连接');
    }
  });

  /// 读取相机声明的全部富士私有属性并打印原始值与解码值。
  ///
  /// 用途：识别相机的**实时拍摄状态**（ISO / 快门 / 光圈等），
  /// 例如验证「DR400 被拒是否因为 ISO 未达 640」。
  Future<void> _dumpAllProps() => _run('读取全部富士属性', () async {
    var list = _devices;
    if (list.isEmpty) {
      list = await AndroidUsbTransport.listDevices();
      if (mounted) setState(() => _devices = list);
    }
    if (list.isEmpty) {
      _say('没有可连接的设备，先扫描。');
      return;
    }

    final transport = await AndroidUsbTransport.connect(list.first);
    final ptp = PtpTransport(transport, log: _say);
    final session = FujiSession(ptp, log: _say);
    try {
      await session.openSession();
      final info = await session.getDeviceInfo();
      final fuji = info.fujiProperties;
      _say('相机声明 ${fuji.length} 个富士私有属性，逐个读取：');

      for (final id in fuji) {
        final p = await session.readProp(id);
        if (p == null) {
          _say('  0x${id.toRadixString(16).toUpperCase()}：读不到');
          continue;
        }
        final hex = _hexBytes(p.bytes);
        _say('  0x${id.toRadixString(16).toUpperCase()}：$hex → ${p.value}');
      }
      await session.closeSession();
    } finally {
      await transport.close();
      _say('已关闭连接');
    }
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('USB 通路诊断'),
        actions: [
          IconButton(
            onPressed: _log.isEmpty ? null : () => setState(() => _log.clear()),
            icon: const Icon(Icons.clear_all),
            tooltip: '清空日志',
          ),
        ],
      ),
      body: ContentArrival(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            const PageLead(
              title: '连接你的富士相机',
              description:
                  '用双 C 口线连接手机与相机，将相机连接模式设为 USB RAW CONV./BACKUP RESTORE。',
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionHeading('连接与读取'),
                    AdaptiveActions(
                      primary: FilledButton.icon(
                        onPressed: _busy ? null : _scan,
                        icon: const Icon(Icons.usb),
                        label: const Text('扫描设备'),
                      ),
                      secondary: OutlinedButton.icon(
                        onPressed: _busy ? null : _handshake,
                        icon: const Icon(Icons.link),
                        label: const Text('连接并握手'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    AdaptiveActions(
                      primary: OutlinedButton.icon(
                        onPressed: _busy ? null : _scanSlots,
                        icon: const Icon(Icons.grid_view),
                        label: const Text('扫描预设槽'),
                      ),
                      secondary: OutlinedButton.icon(
                        onPressed: _busy ? null : _readDescriptors,
                        icon: const Icon(Icons.description_outlined),
                        label: const Text('读取属性描述'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: ExpansionTile(
                title: const Text(
                  '高级诊断',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  '属性探测与写入验证',
                  style: TextStyle(fontSize: 12),
                ),
                tilePadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 6,
                ),
                childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                shape: const Border(),
                collapsedShape: const Border(),
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: t.colorScheme.errorContainer,
                        foregroundColor: t.colorScheme.onErrorContainer,
                      ),
                      onPressed: _busy ? null : _confirmWriteTest,
                      icon: const Icon(Icons.edit_note),
                      label: const Text('写入测试（C7 · 含备份回滚）'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  AdaptiveActions(
                    primary: OutlinedButton.icon(
                      onPressed: _busy ? null : _probeRegisterWrite,
                      icon: const Icon(Icons.science_outlined),
                      label: const Text('探测 0xD190 可写值'),
                    ),
                    secondary: OutlinedButton.icon(
                      onPressed: _busy ? null : _dumpAllProps,
                      icon: const Icon(Icons.list_alt),
                      label: const Text('读全部富士属性'),
                    ),
                  ),
                ],
              ),
            ),
            if (_slots.isNotEmpty) ...[
              const SizedBox(height: 24),
              const SectionHeading('机身预设槽'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in _slots)
                    Chip(
                      label: Text(
                        'C${s.slot} ${s.name.isEmpty ? '(无名)' : s.name} · ${s.settings.length}项',
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 24),
            SectionHeading('连接记录', caption: _busy ? '处理中' : null),
            if (_busy) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 16),
            ],
            if (_result != null) ...[
              InfoNote(
                _result!,
                icon: _result!.startsWith('成功')
                    ? Icons.check_circle_outline
                    : Icons.info_outline,
              ),
            ],
            if (_log.isEmpty)
              const PhotoWorkspace(
                icon: Icons.usb_rounded,
                title: '等待相机连接',
                description: '连接好设备后，先扫描设备，再连接并握手。',
              )
            else
              Card(
                color: AppColors.ink,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final line in _log)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: SelectableText(
                            line,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontFamily: 'monospace',
                              fontSize: 11,
                              height: 1.65,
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
}
