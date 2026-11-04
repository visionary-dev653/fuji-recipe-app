import 'dart:collection';
import 'dart:typed_data';

import 'package:film_recipe_advisor/core/ptp/ptp_constants.dart';
import 'package:film_recipe_advisor/core/ptp/ptp_container.dart';
import 'package:film_recipe_advisor/core/ptp/ptp_transport.dart';
import 'package:flutter_test/flutter_test.dart';

class _Usb implements UsbTransport {
  final incoming = ListQueue<Uint8List>();
  final outgoing = <Uint8List>[];

  void enqueue(PtpContainer container) =>
      incoming.add(packContainer(container));

  @override
  Future<void> open() async {}
  @override
  Future<void> close() async {}
  @override
  Future<void> resetConnection() async {}
  @override
  Future<void> write(Uint8List data, {int timeoutMs = 5000}) async {
    outgoing.add(Uint8List.fromList(data));
  }

  @override
  Future<Uint8List> read(int maxLen, {int timeoutMs = 5000}) async =>
      incoming.isEmpty ? Uint8List(0) : incoming.removeFirst();
}

PtpContainer _response(int transactionId, {int code = PtpResp.ok}) =>
    PtpContainer(
      type: ContainerType.response,
      code: code,
      transactionId: transactionId,
      params: [7],
    );

PtpContainer _data(
  int transactionId, {
  int opcode = PtpOp.getDevicePropValue,
}) => PtpContainer(
  type: ContainerType.data,
  code: opcode,
  transactionId: transactionId,
  data: [2, 0],
);

void main() {
  test('读命令拒绝其他事务的 DATA，不消费随后响应', () async {
    final usb = _Usb()
      ..enqueue(_data(99))
      ..enqueue(_response(1));
    await expectLater(
      PtpTransport(usb).sendCommand(PtpOp.getDevicePropValue, [0xD199]),
      throwsA(isA<PtpException>()),
    );
    expect(usb.incoming, hasLength(1));
  });

  test('读命令拒绝相同事务但操作码不同的 DATA', () async {
    final usb = _Usb()
      ..enqueue(_data(1, opcode: PtpOp.getDeviceInfo))
      ..enqueue(_response(1));
    await expectLater(
      PtpTransport(usb).sendCommand(PtpOp.getDevicePropValue, [0xD199]),
      throwsA(isA<PtpException>()),
    );
    expect(usb.incoming, hasLength(1));
  });

  test('读命令拒绝其他事务的直接 RESPONSE', () async {
    final usb = _Usb()..enqueue(_response(99));
    await expectLater(
      PtpTransport(usb).sendCommand(PtpOp.closeSession),
      throwsA(isA<PtpException>()),
    );
  });

  test('DATA 正确时仍拒绝其他事务的最终 RESPONSE', () async {
    final usb = _Usb()
      ..enqueue(_data(1))
      ..enqueue(_response(99));
    await expectLater(
      PtpTransport(usb).sendCommand(PtpOp.getDevicePropValue, [0xD199]),
      throwsA(isA<PtpException>()),
    );
  });

  test('写命令拒绝其他事务的成功响应，不能误判参数已写入', () async {
    final usb = _Usb()..enqueue(_response(99));
    await expectLater(
      PtpTransport(usb).sendDataCommand(PtpOp.setDevicePropValue, [
        0xD199,
      ], Uint8List.fromList([2, 0])),
      throwsA(isA<PtpException>()),
    );
  });

  test('读取超时后的旧成功响应不能配给下一次命令', () async {
    final usb = _Usb();
    final transport = PtpTransport(usb);
    await expectLater(
      transport.sendCommand(PtpOp.getDevicePropValue, [0xD199]),
      throwsA(isA<PtpException>()),
    );
    usb.enqueue(_response(1));
    await expectLater(
      transport.sendCommand(PtpOp.getDevicePropValue, [0xD19A]),
      throwsA(isA<PtpException>()),
    );
    expect(usb.outgoing.map((bytes) => parseContainer(bytes).transactionId), [
      1,
      2,
    ]);
  });

  test('正确 DATA 和 RESPONSE 保留读值及响应参数', () async {
    final usb = _Usb()
      ..enqueue(_data(1))
      ..enqueue(_response(1));
    final result = await PtpTransport(usb)
        .sendCommand(PtpOp.getDevicePropValue, [0xD199]);
    expect(result.isOk, isTrue);
    expect(result.data, [2, 0]);
    expect(result.params, [7]);
  });

  test('正确写入命令和 DATA 使用相同事务号，接受对应响应', () async {
    final usb = _Usb()..enqueue(_response(1));
    final payload = Uint8List.fromList([2, 0]);
    final result = await PtpTransport(usb)
        .sendDataCommand(PtpOp.setDevicePropValue, [0xD199], payload);
    final sent = usb.outgoing.map(parseContainer).toList();
    expect(sent.map((c) => c.type), [
      ContainerType.command,
      ContainerType.data,
    ]);
    expect(sent.map((c) => c.transactionId), [1, 1]);
    expect(sent.map((c) => c.code), [
      PtpOp.setDevicePropValue,
      PtpOp.setDevicePropValue,
    ]);
    expect(sent.last.data, payload);
    expect(result.isOk, isTrue);
  });

  test('正确事务的相机拒绝响应继续交由会话层处理', () async {
    final usb = _Usb()
      ..enqueue(_response(1, code: PtpResp.devicePropNotSupported));
    final result = await PtpTransport(usb)
        .sendCommand(PtpOp.getDevicePropValue, [0xD199]);
    expect(result.code, PtpResp.devicePropNotSupported);
    expect(result.isOk, isFalse);
  });
}
