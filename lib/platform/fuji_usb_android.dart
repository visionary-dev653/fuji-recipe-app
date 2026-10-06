/// Android USB Host 通道 —— [UsbTransport] 的 Android 实现。
///
/// 原生侧见 `android/app/src/main/kotlin/.../usb/FujiUsbPlugin.kt`。
/// 本文件只做「方法通道调用 + 错误翻译」，不含任何 PTP 协议逻辑。
library;

import 'package:flutter/services.dart';

import '../core/ptp/ptp_transport.dart';

/// 方法通道名，必须与原生侧 `FujiUsbPlugin.CHANNEL` 一致。
const String fujiUsbChannelName = 'app.filmrecipe/fuji_usb';

/// 一个已发现的 USB 设备。
class FujiUsbDevice {
  const FujiUsbDevice({
    required this.deviceId,
    required this.vendorId,
    required this.productId,
    required this.productName,
    required this.manufacturerName,
    required this.hasPermission,
    required this.interfaceCount,
  });

  final int deviceId;
  final int vendorId;
  final int productId;
  final String productName;
  final String manufacturerName;
  final bool hasPermission;
  final int interfaceCount;

  factory FujiUsbDevice.fromMap(Map<Object?, Object?> m) => FujiUsbDevice(
        deviceId: (m['deviceId'] as num?)?.toInt() ?? -1,
        vendorId: (m['vendorId'] as num?)?.toInt() ?? 0,
        productId: (m['productId'] as num?)?.toInt() ?? 0,
        productName: m['productName'] as String? ?? '',
        manufacturerName: m['manufacturerName'] as String? ?? '',
        hasPermission: m['hasPermission'] as bool? ?? false,
        interfaceCount: (m['interfaceCount'] as num?)?.toInt() ?? 0,
      );

  @override
  String toString() =>
      '$productName (vid=0x${vendorId.toRadixString(16)}, pid=0x${productId.toRadixString(16)}, '
      'dev=$deviceId, ifaces=$interfaceCount)';
}

/// USB 层错误，携带原生侧给出的错误码，便于 UI 分支与日志检索。
class FujiUsbException implements Exception {
  FujiUsbException(this.code, this.message);

  /// 原生错误码：CLAIM_FAILED / NO_PERMISSION / TRANSFER_FAILED / NOT_OPEN / IO_ERROR …
  final String code;
  final String message;

  /// 接口被占用（最可能是内核或其它 App 仍持有 PTP 接口）。
  bool get isClaimFailure => code == 'CLAIM_FAILED';

  @override
  String toString() => 'FujiUsbException[$code]: $message';
}

/// Android USB 通道。
class AndroidUsbTransport implements UsbTransport {
  AndroidUsbTransport._(this.device, this.epOut, this.epIn);

  static const MethodChannel _channel = MethodChannel(fujiUsbChannelName);

  final FujiUsbDevice device;

  /// OUT 端点号（bulkTransferOut 用）。
  final int epOut;

  /// IN 端点号（bulkTransferIn 用）。
  final int epIn;

  bool _closed = false;

  /// 枚举所有富士（vid 0x04CB）USB 设备。
  static Future<List<FujiUsbDevice>> listDevices() async {
    try {
      final raw = await _channel.invokeMethod<List<Object?>>('listDevices');
      return (raw ?? const [])
          .whereType<Map<Object?, Object?>>()
          .map(FujiUsbDevice.fromMap)
          .toList(growable: false);
    } on PlatformException catch (e) {
      throw FujiUsbException(e.code, e.message ?? '枚举设备失败');
    } on MissingPluginException {
      throw FujiUsbException('NO_PLUGIN', '原生 USB 插件未注册（仅在 Android 上可用）');
    }
  }

  /// 申请权限 → 打开设备 → 拿到 bulk 端点。
  ///
  /// 「未授权」与「用户拒绝」都会抛出 —— 调用方需区分 [FujiUsbException] 的 code。
  static Future<AndroidUsbTransport> connect(FujiUsbDevice device) async {
    try {
      final granted = await _channel.invokeMethod<bool>(
        'requestPermission',
        {'deviceId': device.deviceId},
      );
      if (granted != true) {
        throw FujiUsbException('NO_PERMISSION', '未获得 USB 访问授权');
      }

      final opened =
          await _channel.invokeMethod<Map<Object?, Object?>>('open', {
        'deviceId': device.deviceId,
      });
      if (opened == null) {
        throw FujiUsbException('IO_ERROR', '打开设备未返回结果');
      }
      return AndroidUsbTransport._(
        device,
        (opened['epOut'] as num).toInt(),
        (opened['epIn'] as num).toInt(),
      );
    } on PlatformException catch (e) {
      throw FujiUsbException(e.code, e.message ?? '打开设备失败');
    }
  }

  /// 设备是否仍插着（用于拔线检测）。
  static Future<bool> isCameraStillAttached() async {
    try {
      return await _channel.invokeMethod<bool>('isCameraStillAttached') ?? false;
    } catch (_) {
      return true; // 查询失败时不做误判
    }
  }

  @override
  Future<void> open() async {
    // 设备已在 connect() 中打开；此处保留接口语义。
    _closed = false;
  }

  @override
  Future<void> write(Uint8List data, {int timeoutMs = ptpDefaultTimeoutMs}) async {
    if (_closed) throw FujiUsbException('NOT_OPEN', '连接已关闭');
    try {
      await _channel.invokeMethod<Map<Object?, Object?>>('bulkTransferOut', {
        'endpoint': epOut,
        'data': data,
        'timeoutMs': timeoutMs,
      });
    } on PlatformException catch (e) {
      throw FujiUsbException(e.code, e.message ?? 'USB 写入失败');
    }
  }

  @override
  Future<Uint8List> read(int maxLen, {int timeoutMs = ptpDefaultTimeoutMs}) async {
    if (_closed) throw FujiUsbException('NOT_OPEN', '连接已关闭');
    try {
      final res = await _channel.invokeMethod<Map<Object?, Object?>>(
        'bulkTransferIn',
        {'endpoint': epIn, 'maxLen': maxLen, 'timeoutMs': timeoutMs},
      );
      final data = res?['data'];
      return data is Uint8List ? data : Uint8List(0);
    } on PlatformException catch (e) {
      throw FujiUsbException(e.code, e.message ?? 'USB 读取失败');
    }
  }

  @override
  Future<void> resetConnection() async {
    // 原生 open() 内部会先 release + close + 等待内核释放（250ms）再重新 claim，
    // 并检查 claimInterface 的返回值 —— 这正是 stale-session 恢复能成功的关键。
    try {
      final opened =
          await _channel.invokeMethod<Map<Object?, Object?>>('open', {
        'deviceId': device.deviceId,
      });
      if (opened == null) {
        throw FujiUsbException('IO_ERROR', '重置时打开设备未返回结果');
      }
    } on PlatformException catch (e) {
      throw FujiUsbException(e.code, e.message ?? 'USB 连接重置失败');
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
    try {
      await _channel.invokeMethod<void>('close');
    } catch (_) {
      // 设备可能已拔出，忽略
    }
  }
}
