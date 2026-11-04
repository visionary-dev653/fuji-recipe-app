/// PTP 事务层：在抽象 USB 通道之上实现 «COMMAND → [DATA] → RESPONSE» 三段式事务。
///
/// 移植自 FilmKit（MIT, Copyright (c) 2026 eggricesoy）`src/ptp/transport.ts`。
/// 本层**不依赖任何平台 API** —— Android / iOS 只需实现 [UsbTransport] 接口。
library;

import 'dart:typed_data';

import 'ptp_constants.dart';
import 'ptp_container.dart';

/// USB 通道抽象。平台层（Android USB Host / iOS ImageCaptureCore）负责实现。
abstract class UsbTransport {
  /// 打开设备并 claim 接口。
  Future<void> open();

  /// 写出一段字节。
  Future<void> write(Uint8List data, {int timeoutMs});

  /// 读入一段字节，返回实际读到的内容（可能为空）。
  Future<Uint8List> read(int maxLen, {int timeoutMs});

  /// 0x201E stale-session 恢复用：释放并重新打开连接。
  ///
  /// 语义对齐 FilmKit：release interface → close → reopen → reclaim。
  /// 在 Android 上这一步容易踩坑（内核释放滞后导致 claim 失败），
  /// 平台实现必须**检查 claim 结果并重试**，不能静默忽略。
  Future<void> resetConnection();

  /// 关闭连接。
  Future<void> close();
}

/// PTP 事务层异常，携带响应码便于上层分支。
class PtpException implements Exception {
  PtpException(this.message, {this.responseCode});

  final String message;
  final int? responseCode;

  @override
  String toString() => responseCode == null
      ? 'PtpException: $message'
      : 'PtpException(${PtpResp.name(responseCode!)}): $message';
}

/// 一次命令调用的结果。
class PtpResult {
  const PtpResult({
    required this.code,
    required this.params,
    required this.data,
  });

  final int code;
  final List<int> params;
  final Uint8List data;

  bool get isOk => code == PtpResp.ok;
}

/// 读缓冲大小。
///
/// ⚠️ **必须 ≤ 16384 字节** —— 这是 Linux `usbfs` 的 `MAX_USBFS_BUFFER_SIZE`。
/// 超过它的 bulk 请求会被内核以 `-EINVAL` 直接拒绝，表现为 `bulkTransfer` **立即**
/// 返回 -1（耗时 0ms，而非等到超时），且清端点 halt 无效。
///
/// 踩坑记录：最初照抄 FilmKit（WebUSB）的 512KB / 64KB，在 Android 上 100% 失败。
/// WebUSB 能接受大缓冲，Android 的 usbfs 不行 —— 这是纯平台差异，不是协议问题。
/// 容器超过 16KB 时由 [PtpTransport.recv] 循环续读。
const int ptpReadChunkSize = 16384;

/// 写分块大小。理由同上，不得超过 16384。
const int ptpWriteChunkSize = 16384;

/// 默认超时。
const int ptpDefaultTimeoutMs = 5000;

/// PTP 事务层。
class PtpTransport {
  PtpTransport(this.usb, {this.log});

  final UsbTransport usb;
  final void Function(String message)? log;

  int _transactionId = 0;

  int _nextTransactionId() => ++_transactionId;

  /// 事务号归零（0x201E 恢复路径要求，与 FilmKit 一致）。
  void resetTransactionId() => _transactionId = 0;

  void _log(String m) => log?.call(m);

  void _requireTransaction(PtpContainer container, int transactionId) {
    if (container.transactionId != transactionId) {
      throw PtpException(
        '${ContainerType.name(container.type)} 事务号不一致：'
        '期望 $transactionId，实际 ${container.transactionId}，请重新连接相机',
      );
    }
  }

  /// 发送一个容器（必要时分块）。
  Future<void> send(PtpContainer container) async {
    final bytes = packContainer(container);
    _log(
      '→ ${ContainerType.name(container.type)} '
      'code=0x${container.code.toRadixString(16)} '
      'txn=${container.transactionId} params=${container.params} '
      '${bytes.length}B',
    );
    var offset = 0;
    while (offset < bytes.length) {
      final end = (offset + ptpWriteChunkSize).clamp(0, bytes.length);
      final chunk = Uint8List.sublistView(bytes, offset, end);
      await usb.write(chunk);
      offset = end;
    }
  }

  /// 0x201E stale-session 恢复：让平台层释放并重新打开连接，并把事务号归零。
  ///
  /// 必须在「只发 CloseSession」之外额外做这一步 —— 否则传输层事务号与相机
  /// 内部状态会对不齐（FilmKit 原注释记录的现象）。
  Future<void> resetConnection() async {
    await usb.resetConnection();
    resetTransactionId();
  }

  /// 接收一个完整容器（处理多包响应）。
  ///
  /// 先读到容器头，从其前 4 字节得知总长度，再持续读到收齐为止。
  Future<PtpContainer> recv({int timeoutMs = ptpDefaultTimeoutMs}) async {
    var data = await usb.read(ptpReadChunkSize, timeoutMs: timeoutMs);
    if (data.isEmpty) {
      throw PtpException('USB 读取返回空');
    }

    final totalLength = containerLength(data);
    if (totalLength < ptpHeaderSize) {
      throw PtpException('容器长度非法：$totalLength（收到 ${data.length} 字节）');
    }

    while (data.length < totalLength) {
      final more = await usb.read(ptpReadChunkSize, timeoutMs: timeoutMs);
      if (more.isEmpty) {
        throw PtpException('USB 续读返回空（已有 ${data.length}/$totalLength 字节）');
      }
      final combined = Uint8List(data.length + more.length)
        ..setRange(0, data.length, data)
        ..setRange(data.length, data.length + more.length, more);
      data = combined;

      if (data.length > 100 * 1024 * 1024) {
        throw PtpException('响应过大：${data.length} 字节');
      }
    }

    return parseContainer(data);
  }

  /// 发命令并收响应，自动吞掉可选的 DATA 段。
  Future<PtpResult> sendCommand(
    int opcode, [
    List<int> params = const <int>[],
    int timeoutMs = ptpDefaultTimeoutMs,
  ]) async {
    final transactionId = _nextTransactionId();
    await send(
      PtpContainer(
        type: ContainerType.command,
        code: opcode,
        transactionId: transactionId,
        params: params,
      ),
    );

    var resp = await recv(timeoutMs: timeoutMs);
    var data = Uint8List(0);

    if (resp.type == ContainerType.data) {
      _requireTransaction(resp, transactionId);
      if (resp.code != opcode) {
        throw PtpException(
          'DATA 操作码不一致：期望 0x${opcode.toRadixString(16)}，'
          '实际 0x${resp.code.toRadixString(16)}，请重新连接相机',
        );
      }
      data = Uint8List.fromList(resp.data);
      resp = await recv(timeoutMs: timeoutMs);
    }

    if (resp.type != ContainerType.response) {
      throw PtpException('期望 RESPONSE，实际收到 ${ContainerType.name(resp.type)}');
    }
    _requireTransaction(resp, transactionId);

    _log(
      '← ${PtpResp.name(resp.code)} txn=${resp.transactionId} '
      'params=${resp.params} data=${data.length}B',
    );
    return PtpResult(code: resp.code, params: resp.params, data: data);
  }

  /// 发带数据载荷的命令（两段式：COMMAND 然后 DATA），再收响应。
  ///
  /// 用于 SetDevicePropValue / SendObjectInfo / SendObject 等。
  Future<PtpResult> sendDataCommand(
    int opcode,
    List<int> params,
    Uint8List data, {
    int timeoutMs = ptpDefaultTimeoutMs,
  }) async {
    final transactionId = _nextTransactionId();
    await send(
      PtpContainer(
        type: ContainerType.command,
        code: opcode,
        transactionId: transactionId,
        params: params,
      ),
    );
    await send(
      PtpContainer(
        type: ContainerType.data,
        code: opcode,
        transactionId: transactionId,
        data: data,
      ),
    );

    final resp = await recv(timeoutMs: timeoutMs);
    if (resp.type != ContainerType.response) {
      throw PtpException('期望 RESPONSE，实际收到 ${ContainerType.name(resp.type)}');
    }
    _requireTransaction(resp, transactionId);
    return PtpResult(code: resp.code, params: resp.params, data: Uint8List(0));
  }
}
