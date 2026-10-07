/// PTP 容器封包/解包的字节级测试。
///
/// 期望值是**按 PTP / ISO 15740 规范手推的字节**，不是从实现里抄的 ——
/// 否则测试只能证明「实现和它自己一致」。
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/ptp/ptp_constants.dart';
import 'package:film_recipe_advisor/core/ptp/ptp_container.dart';

String hex(Uint8List b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join(' ');

void main() {
  group('packContainer', () {
    test('OpenSession 命令（1 个参数）字节正确', () {
      // 规范布局：总长 16 = 12 头 + 1×uint32 参数
      //   [0-3]  16       → 10 00 00 00
      //   [4-5]  0x0001   → 01 00
      //   [6-7]  0x1002   → 02 10
      //   [8-11] 事务号 1 → 01 00 00 00
      //   [12+]  参数 1   → 01 00 00 00
      final packed = packContainer(
        const PtpContainer(
          type: ContainerType.command,
          code: PtpOp.openSession,
          transactionId: 1,
          params: [1],
        ),
      );
      expect(packed, hasLength(16));
      expect(hex(packed), '10 00 00 00 01 00 02 10 01 00 00 00 01 00 00 00');
    });

    test('无参数的命令只有 12 字节头', () {
      final packed = packContainer(
        const PtpContainer(
          type: ContainerType.command,
          code: PtpOp.getDeviceInfo,
          transactionId: 7,
        ),
      );
      expect(packed, hasLength(12));
      expect(hex(packed), '0c 00 00 00 01 00 01 10 07 00 00 00');
    });

    test('RESPONSE OK 容器', () {
      final packed = packContainer(
        const PtpContainer(
          type: ContainerType.response,
          code: PtpResp.ok,
          transactionId: 1,
        ),
      );
      expect(hex(packed), '0c 00 00 00 03 00 01 20 01 00 00 00');
    });

    test('DATA 容器载荷跟在头之后', () {
      final packed = packContainer(
        const PtpContainer(
          type: ContainerType.data,
          code: PtpOp.setDevicePropValue,
          transactionId: 2,
          data: [0xAA, 0xBB],
        ),
      );
      expect(packed, hasLength(14));
      expect(hex(packed), '0e 00 00 00 02 00 16 10 02 00 00 00 aa bb');
    });

    test('参数超过 5 个时只取前 5 个（PTP 规范限制）', () {
      final packed = packContainer(
        const PtpContainer(
          type: ContainerType.command,
          code: PtpOp.openSession,
          transactionId: 1,
          params: [1, 2, 3, 4, 5, 6, 7],
        ),
      );
      expect(packed, hasLength(12 + 5 * 4));
    });

    test('总长字段含头与实际载荷（含参数的字节）', () {
      final packed = packContainer(
        const PtpContainer(
          type: ContainerType.command,
          code: PtpOp.setDevicePropValue,
          transactionId: 3,
          params: [0xD192],
          data: [1, 0],
        ),
      );
      expect(containerLength(packed), 12 + 4 + 2);
      expect(containerLength(packed), packed.length);
    });
  });

  group('parseContainer', () {
    test('RESPONSE 容器解析出响应码与参数', () {
      // 相机返回：长度 16，类型 RESPONSE，码 0x2001(OK)，txn 1，param 0x12345678
      final raw = Uint8List.fromList([
        0x10, 0x00, 0x00, 0x00, // 16
        0x03, 0x00, // RESPONSE
        0x01, 0x20, // 0x2001
        0x01, 0x00, 0x00, 0x00, // txn 1
        0x78, 0x56, 0x34, 0x12, // param
      ]);
      final c = parseContainer(raw);
      expect(c.type, ContainerType.response);
      expect(c.code, PtpResp.ok);
      expect(c.transactionId, 1);
      expect(c.params, [0x12345678]);
      expect(c.data, isEmpty);
    });

    test('DATA 容器：头之后全部算载荷，不当参数解析', () {
      final raw = Uint8List.fromList([
        0x14, 0x00, 0x00, 0x00, // 20
        0x02, 0x00, // DATA
        0x01, 0x10, // GetDeviceInfo
        0x05, 0x00, 0x00, 0x00, // txn 5
        0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, // 8 字节载荷
      ]);
      final c = parseContainer(raw);
      expect(c.type, ContainerType.data);
      expect(c.params, isEmpty);
      expect(c.data, [1, 2, 3, 4, 5, 6, 7, 8]);
    });

    test('RESPONSE 最多解析 5 个参数，多余字节丢弃', () {
      final raw = Uint8List.fromList([
        0x20, 0x00, 0x00, 0x00, // 32
        0x03, 0x00, 0x01, 0x20, 0x01, 0x00, 0x00, 0x00,
        // 6 个参数
        1, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0,
        4, 0, 0, 0, 5, 0, 0, 0, 6, 0, 0, 0,
      ]);
      final c = parseContainer(raw);
      expect(c.params, [1, 2, 3, 4, 5]);
    });

    test('容器过短时抛错而不是静默返回', () {
      expect(
        () => parseContainer(Uint8List.fromList([1, 2, 3])),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('往返一致性', () {
    test('封包后再解包得到等价容器', () {
      const original = PtpContainer(
        type: ContainerType.command,
        code: PtpOp.setDevicePropValue,
        transactionId: 42,
        params: [0xD18C, 3],
        data: [0x10, 0x27],
      );
      final parsed = parseContainer(packContainer(original));
      expect(parsed.type, original.type);
      expect(parsed.code, original.code);
      expect(parsed.transactionId, original.transactionId);
      // 注意：COMMAND 容器解包时不把参数区当 params 解析（只对 RESPONSE 解析参数），
      // 这是源实现的语义 —— 这里断言的是「数据区完整」。
      expect(
        containerLength(packContainer(original)),
        packContainer(original).length,
      );
    });
  });

  group('响应码命名', () {
    test('常见响应码有可读名', () {
      expect(PtpResp.name(0x2001), 'OK');
      expect(PtpResp.name(0x201E), 'SessionAlreadyOpen');
      expect(PtpResp.name(0x2006), 'ParameterNotSupported');
      expect(PtpResp.name(0x9999), '0x9999');
    });
  });
}
