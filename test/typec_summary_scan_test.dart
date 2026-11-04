import 'dart:typed_data';

import 'package:film_recipe_advisor/core/models.dart';
import 'package:film_recipe_advisor/core/ptp/fuji_session.dart';
import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';
import 'package:film_recipe_advisor/core/ptp/prop_codec.dart';
import 'package:film_recipe_advisor/core/ptp/prop_desc.dart';
import 'package:film_recipe_advisor/core/ptp/ptp_transport.dart';
import 'package:film_recipe_advisor/core/typec/preset_recovery.dart';
import 'package:film_recipe_advisor/ui/typec/import_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'preset_recovery_test.dart' show MemoryRecoveryStore;

class _Usb implements UsbTransport {
  @override
  Future<void> close() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 只替代相机 I/O；槽位扫描、完整备份、计划和页面均使用生产实现。
class _Camera extends FujiSession {
  _Camera() : super(PtpTransport(_Usb()));
  int selected = 3;
  bool failRestore = false;
  final reads = <int>[];
  final selectors = <int>[];
  final writes = <int>[];
  final props = <int, Uint8List>{
    0xD18D: packPTPString('OLD'),
    for (var pid = 0xD18E; pid <= 0xD1A5; pid++) pid: packU16(0),
    0xD192: packU16(1),
    0xD199: packU16(2),
    0xD19C: packU16(6500),
  };
  @override
  Future<void> openSession({int timeoutMs = 5000}) async {}
  @override
  Future<FujiDeviceInfo> getDeviceInfo({int timeoutMs = 5000}) async =>
      FujiDeviceInfo(
        manufacturer: 'Fujifilm',
        model: 'TEST',
        deviceVersion: '1.0',
        serialNumber: 'COUNT-1',
        operationCount: 3,
        propertyCount: 26,
        properties: [for (var pid = 0xD18C; pid <= 0xD1A5; pid++) pid],
      );
  @override
  Future<PropDesc?> getPropDesc(int propId, {int timeoutMs = 5000}) async =>
      null;
  @override
  Future<RawProp?> readProp(int propId, {int timeoutMs = 5000}) async {
    reads.add(propId);
    final bytes = propId == 0xD18C ? packU16(selected) : props[propId];
    return bytes == null
        ? null
        : RawProp(id: propId, bytes: bytes, value: decodePropValue(bytes));
  }

  @override
  Future<bool> writePropU16(int propId, int value) async {
    expect(propId, 0xD18C);
    selectors.add(value);
    if (failRestore && selectors.length == 8) return false;
    selected = value;
    return true;
  }

  @override
  Future<bool> writePropRaw(
    int propId,
    Uint8List bytes, {
    int timeoutMs = 5000,
  }) async {
    writes.add(propId);
    props[propId] = Uint8List.fromList(bytes);
    return true;
  }
}

void main() {
  testWidgets('七槽列表至多35次属性操作，选中后仍完整读取并持久备份', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final camera = _Camera();
    final store = MemoryRecoveryStore();
    await tester.pumpWidget(
      MaterialApp(
        home: ImportPage(
          recipe: const Recipe(
            id: 'summary',
            title: 'Summary',
            titleZh: '快速连接',
            category: '',
            date: '',
            url: '',
            models: [],
            tags: [],
            images: [],
            params: {'Film Simulation': 'Classic Chrome'},
          ),
          sessionFactory: () async => camera,
          attachmentProbe: () async => true,
          recoveryStore: store,
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (
      var tick = 0;
      tick < 20 && find.text('C7 OLD').evaluate().isEmpty;
      tick++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(find.text('C7 OLD'), findsOneWidget);
    expect(camera.reads.length + camera.selectors.length, 31);
    debugPrint(
      '七槽列表属性操作：读 ${camera.reads.length} + 写 ${camera.selectors.length} = 31',
    );
    expect(camera.reads.toSet(), {0xD18C, 0xD18D, 0xD192});
    expect(camera.selected, 3, reason: '列表读取应恢复并确认原选择器');
    expect(store.records, isEmpty);
    expect(camera.writes, isEmpty);
    camera.reads.clear();
    final slot = find.widgetWithText(ChoiceChip, 'C1 OLD');
    await tester.ensureVisible(slot);
    await tester.tap(slot);
    await tester.pumpAndSettle();
    expect(
      camera.reads.toSet(),
      containsAll([0xD18D, for (var p = 0xD18E; p <= 0xD1A5; p++) p]),
    );
    final record = store.records.values.single;
    expect(record.phase, PresetRecoveryPhase.prepared);
    expect(record.backup.fieldCount, 25);
    expect(camera.writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
  test('摘要扫描未恢复原选择器时不能声称扫描完成', () async {
    final camera = _Camera()..failRestore = true;
    await expectLater(
      camera.scanPresetSummaries(),
      throwsA(isA<PtpException>()),
    );
    expect(camera.writes, isEmpty);
  });
}
