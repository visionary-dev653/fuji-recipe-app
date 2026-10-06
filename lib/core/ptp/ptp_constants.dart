/// PTP / ISO 15740 常量表。
///
/// 移植自 FilmKit（MIT, Copyright (c) 2026 eggricesoy）的 `src/ptp/constants.ts`，
/// 并对照 `FilmKit-PTP-移植拆解.md`。仅收录当前阶段用到的部分。
library;

/// PTP 标准操作码（ISO 15740）。
abstract final class PtpOp {
  static const int getDeviceInfo = 0x1001;
  static const int openSession = 0x1002;
  static const int closeSession = 0x1003;
  static const int getStorageIDs = 0x1004;
  static const int getStorageInfo = 0x1005;
  static const int getNumObjects = 0x1006;
  static const int getObjectHandles = 0x1007;
  static const int getObjectInfo = 0x1008;
  static const int getObject = 0x1009;
  static const int deleteObject = 0x100B;
  static const int sendObjectInfo = 0x100C;
  static const int sendObject = 0x100D;
  static const int getDevicePropDesc = 0x1014;
  static const int getDevicePropValue = 0x1015;
  static const int setDevicePropValue = 0x1016;
}

/// 富士私有操作码。
abstract final class FujiOp {
  static const int sendObjectInfo = 0x900C;
  static const int sendObject2 = 0x900D;
}

/// PTP 响应码。
abstract final class PtpResp {
  static const int ok = 0x2001;
  static const int generalError = 0x2002;
  static const int sessionNotOpen = 0x2003;
  static const int invalidTransactionId = 0x2004;
  static const int operationNotSupported = 0x2005;
  static const int parameterNotSupported = 0x2006;
  static const int incompleteTransfer = 0x2007;
  static const int invalidStorageId = 0x2008;
  static const int invalidObjectHandle = 0x2009;
  static const int devicePropNotSupported = 0x200A;

  /// 相机已存在一个打开着的会话（通常是上一次运行异常退出留下的 stale session）。
  /// 恢复流程见 `ptp_transport.dart` 的 openSession：CloseSession → 重置 USB → 重试。
  static const int sessionAlreadyOpen = 0x201E;

  /// 响应码 → 可读名，便于日志与错误文案。
  static String name(int code) {
    switch (code) {
      case ok:
        return 'OK';
      case generalError:
        return 'GeneralError';
      case sessionNotOpen:
        return 'SessionNotOpen';
      case invalidTransactionId:
        return 'InvalidTransactionID';
      case operationNotSupported:
        return 'OperationNotSupported';
      case parameterNotSupported:
        return 'ParameterNotSupported';
      case incompleteTransfer:
        return 'IncompleteTransfer';
      case invalidStorageId:
        return 'InvalidStorageID';
      case invalidObjectHandle:
        return 'InvalidObjectHandle';
      case devicePropNotSupported:
        return 'DevicePropNotSupported';
      case sessionAlreadyOpen:
        return 'SessionAlreadyOpen';
      default:
        return '0x${code.toRadixString(16).padLeft(4, '0')}';
    }
  }
}

/// PTP 容器类型。
abstract final class ContainerType {
  static const int command = 0x0001;
  static const int data = 0x0002;
  static const int response = 0x0003;
  static const int event = 0x0004;

  static String name(int type) {
    switch (type) {
      case command:
        return 'COMMAND';
      case data:
        return 'DATA';
      case response:
        return 'RESPONSE';
      case event:
        return 'EVENT';
      default:
        return '0x${type.toRadixString(16).padLeft(4, '0')}';
    }
  }
}

/// 富士相机预设参数的设备属性寄存器地址。
///
/// 全表见 `FilmKit-PTP-移植拆解.md` §3；此处收录会话建立与设备识别所需的部分，
/// 预设读写寄存器在后续阶段补齐。
abstract final class FujiProp {
  /// 制造商（PTP 标准属性）。
  static const int manufacturer = 0x5001;

  /// 机型名。
  static const int model = 0x5002;

  /// 设备版本 / 固件。
  static const int deviceVersion = 0x5003;

  /// 序列号。
  static const int serialNumber = 0x5004;

  /// 固件版本（富士扩展）。
  static const int firmwareVersion = 0xD186;
  static const int firmwareVersion2 = 0xD187;

  /// 预设槽位选择：uint16，写 1–7（X-S20 只有 1–4）。
  static const int presetSlot = 0xD18C;

  /// 预设名称：PTP 字符串（长度字节 + UTF-16LE + null）。
  static const int presetName = 0xD18D;

  /// 参数区起点，到 0xD1A5 结束。
  static const int presetParamStart = 0xD18E;
  static const int presetParamEnd = 0xD1A5;
}

/// 富士（Fujifilm）USB 厂商 ID。
const int fujiVendorId = 0x04CB;
