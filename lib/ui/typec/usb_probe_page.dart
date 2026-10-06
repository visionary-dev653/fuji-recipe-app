/// USB 通路诊断页 —— 真机验证「Type-C 直连富士相机」的探针。
///
/// 目的：在投入移植完整 PTP 层（约 1900 行）之前，先用最小闭环证明
/// 「手机 → 相机」这条 USB 链路真的能跑通：
///   枚举设备 → 申请授权 → 打开并 claim 接口 → OpenSession → GetDeviceInfo
///
/// 一旦这里能读出机型名，后续的寄存器读写就只是体力活；
/// 反之若卡在 claim / bulkTransfer，则整条路线都要重新评估 —— 所以先验它。
library;

import 'package:flutter/material.dart';

import '../../core/ptp/fuji_session.dart';
import '../../core/ptp/ptp_transport.dart';
import '../../platform/fuji_usb_android.dart';

class UsbProbePage extends StatefulWidget {
  const UsbProbePage({super.key});

  @override
  State<UsbProbePage> createState() => _UsbProbePageState();
}

class _UsbProbePageState extends State<UsbProbePage> {
  final List<String> _log = [];
  List<FujiUsbDevice> _devices = const [];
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
        _say('提示：接口被占用。可尝试 ①拔插相机 ②确认相机 CONNECTION MODE '
            '= USB RAW CONV./BACKUP RESTORE ③在系统「USB 设备选择应用」里选本 App');
      }
      setState(() => _result = '失败：${e.code}');
    } on PtpException catch (e) {
      _say('❌ PTP 错误[${e.responseCode == null ? '-' : e.responseCode!.toRadixString(16)}]: '
          '${e.message}');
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
          _say('未发现富士设备（vid=0x04CB）。请确认相机已用 C-C 线连上手机、'
              '且相机已开机。');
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
          if (mounted) setState(() => _result = '成功：${info.model}');
          await session.closeSession();
        } finally {
          await transport.close();
          _say('⑤ 已关闭连接');
        }
      });

  @override
  Widget build(BuildContext context) {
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
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _scan,
                    icon: const Icon(Icons.usb),
                    label: const Text('扫描设备'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _handshake,
                    icon: const Icon(Icons.link),
                    label: const Text('连接并握手'),
                  ),
                ),
              ],
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_result != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(
                    _result!.startsWith('成功') ? Icons.check_circle : Icons.error,
                    color: _result!.startsWith('成功') ? Colors.green : Colors.red,
                    size: 18,
                  ),
                  const SizedBox(width: 6),
                  Expanded(child: Text(_result!)),
                ],
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: _log.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        '把相机用双 C 口线连到手机，相机设为\n'
                        'CONNECTION MODE = USB RAW CONV./BACKUP RESTORE，\n'
                        '然后点「扫描设备」→「连接并握手」。',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: _log.length,
                    itemBuilder: (context, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: SelectableText(
                        _log[i],
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
