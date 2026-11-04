import 'dart:typed_data';

import 'package:film_recipe_advisor/core/ptp/fuji_session.dart';
import 'package:film_recipe_advisor/core/ptp/ptp_constants.dart';
import 'package:film_recipe_advisor/core/ptp/ptp_transport.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoUsb implements UsbTransport {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Commands extends PtpTransport {
  _Commands(this.readCommand) : super(_NoUsb());
  final Future<PtpResult> Function(int opcode, List<int> params) readCommand;
  final reads = <int>[];
  final selections = <int>[];

  @override
  Future<PtpResult> sendCommand(
    int opcode, [
    List<int> params = const [],
    int timeoutMs = 5000,
  ]) {
    if (params.isNotEmpty) reads.add(params.first);
    return readCommand(opcode, params);
  }

  @override
  Future<PtpResult> sendDataCommand(
    int opcode,
    List<int> params,
    Uint8List data, {
    int timeoutMs = 5000,
  }) async {
    if (params.first == 0xD18C) selections.add(data[0]);
    return _response(PtpResp.ok);
  }
}

PtpResult _response(int code, [List<int> data = const []]) =>
    PtpResult(code: code, params: const [], data: Uint8List.fromList(data));

void main() {
  test('传输断线不能降级成属性不支持', () async {
    final error = StateError('USB detached');
    final session = FujiSession(_Commands((_, _) async => throw error));
    await expectLater(session.readProp(0xD192), throwsA(same(error)));
    await expectLater(session.getPropDesc(0xD18C), throwsA(same(error)));
  });

  test('仅明确不支持的响应返回null，会话或协议错误必须传播', () async {
    final unsupported = FujiSession(
      _Commands((_, _) async => _response(PtpResp.devicePropNotSupported)),
    );
    expect(await unsupported.readProp(0xD192), isNull);
    expect(await unsupported.getPropDesc(0xD18C), isNull);
    final disconnectedSession = FujiSession(
      _Commands((_, _) async => _response(PtpResp.sessionNotOpen)),
    );
    await expectLater(
      disconnectedSession.readProp(0xD192),
      throwsA(isA<PtpException>()),
    );
  });

  test('富士私有属性描述返回GeneralError时仍允许后续读取实际属性', () async {
    final logs = <String>[];
    final transport = _Commands((opcode, params) async {
      if (opcode == PtpOp.getDevicePropDesc) {
        return _response(PtpResp.generalError);
      }
      return _response(PtpResp.ok, [3, 0]);
    });
    final session = FujiSession(transport, log: logs.add);
    for (final property in [0xD18C, 0xD199]) {
      expect(await session.getPropDesc(property), isNull);
    }
    expect((await session.readProp(0xD18C))!.value, 3);
    expect(logs, hasLength(2));
    expect(logs.first, contains('0xd18c'));
    expect(logs.first, contains('0x2002'));
  });

  test('属性描述OK但没有数据时视为元数据不可用', () async {
    final session = FujiSession(
      _Commands((_, _) async => _response(PtpResp.ok)),
    );
    expect(await session.getPropDesc(0xD18C), isNull);
  });

  test('实际属性的GeneralError或空数据不能被描述符兼容规则吞掉', () async {
    for (final code in [PtpResp.generalError, PtpResp.ok]) {
      final session = FujiSession(_Commands((_, _) async => _response(code)));
      await expectLater(
        session.readProp(0xD18C),
        throwsA(isA<PtpException>().having((e) => e.responseCode, '响应码', code)),
      );
    }
  });

  test('属性描述的会话失效和未完成传输仍然终止', () async {
    for (final code in [
      PtpResp.sessionNotOpen,
      PtpResp.invalidTransactionId,
      PtpResp.incompleteTransfer,
    ]) {
      final session = FujiSession(_Commands((_, _) async => _response(code)));
      await expectLater(
        session.getPropDesc(0xD18C),
        throwsA(isA<PtpException>().having((e) => e.responseCode, '响应码', code)),
      );
    }
  });

  test('标准属性描述的GeneralError不会被富士私有属性兼容规则吞掉', () async {
    final session = FujiSession(
      _Commands((_, _) async => _response(PtpResp.generalError)),
    );
    await expectLater(
      session.getPropDesc(0x5001),
      throwsA(isA<PtpException>()),
    );
  });

  test('选槽回读不一致时不再读取该槽参数', () async {
    final transport = _Commands(
      (_, params) async => _response(PtpResp.ok, [2, 0]),
    );
    final slots = await FujiSession(transport).scanPresets(slotCount: 1);
    expect(slots.single.slotSelectEffective, isFalse);
    expect(slots.single.settings, isEmpty);
    expect(transport.reads, [0xD18C, 0xD18C]);
    expect(transport.selections, [1, 2]);
  });

  test('扫描中断线立即停止，不继续扫描或尝试恢复选择器', () async {
    final error = StateError('USB detached');
    var calls = 0;
    final transport = _Commands((_, params) async {
      if (++calls == 1) return _response(PtpResp.ok, [1, 0]);
      throw error;
    });
    await expectLater(
      FujiSession(transport).scanPresets(),
      throwsA(same(error)),
    );
    expect(calls, 2);
    expect(transport.selections, [1]);
  });
}
