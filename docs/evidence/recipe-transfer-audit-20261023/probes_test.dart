// 审查复现探针：复用既有测试的 fake 辅助类型；通过表示问题已复现，不代表问题已修复。
import 'dart:async';
import 'dart:typed_data';

import 'package:film_recipe_advisor/core/models.dart';
import 'package:film_recipe_advisor/core/ptp/fuji_session.dart';
import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';
import 'package:film_recipe_advisor/core/ptp/prop_codec.dart';
import 'package:film_recipe_advisor/core/ptp/prop_desc.dart';
import 'package:film_recipe_advisor/core/ptp/ptp_constants.dart';
import 'package:film_recipe_advisor/core/ptp/ptp_transport.dart';
import 'package:film_recipe_advisor/core/typec/preset_recovery.dart';
import 'package:film_recipe_advisor/core/typec/preset_writer.dart';
import 'package:film_recipe_advisor/ui/typec/import_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Usb implements UsbTransport {
  bool closed = false;
  @override
  Future<void> close() async => closed = true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session extends FujiSession {
  _Session() : super(PtpTransport(_Usb()));
  bool invalidSlot = true;
  String serialNumber = '1234';
  int selectedSlot = 1;
  final props = <int, Uint8List>{
    0xD18D: packPTPString('Old'),
    0xD192: packU16(11),
  };
  final writes = <int>[];
  int? rejectedProperty;
  int? throwOnProperty;
  PropDesc? whiteBalanceDesc;
  Completer<List<PresetSlot>>? pendingScan;
  @override
  Future<void> openSession({int timeoutMs = 5000}) async {
    (transport.usb as _Usb).closed = false;
  }

  @override
  Future<void> closeSession({int timeoutMs = 5000}) async {}
  @override
  Future<FujiDeviceInfo> getDeviceInfo({int timeoutMs = 5000}) async =>
      FujiDeviceInfo(
        manufacturer: 'Fujifilm',
        model: 'X100VI',
        deviceVersion: '1.2',
        serialNumber: serialNumber,
        operationCount: 3,
        propertyCount: 4,
        properties: [0xD18C, 0xD18D, 0xD192, 0xD199],
      );
  @override
  Future<PropDesc?> getPropDesc(int propId, {int timeoutMs = 5000}) async =>
      propId == 0xD199 ? whiteBalanceDesc : null;
  @override
  Future<RawProp?> readProp(int propId, {int timeoutMs = 5000}) async {
    final bytes = propId == 0xD18C ? packU16(selectedSlot) : props[propId];
    return bytes == null
        ? null
        : RawProp(
            id: propId,
            bytes: bytes,
            value: propId == 0xD18C ? selectedSlot : null,
          );
  }

  @override
  Future<bool> writePropU16(int propId, int value) async {
    selectedSlot = value;
    return true;
  }

  @override
  Future<bool> writePropRaw(
    int propId,
    Uint8List bytes, {
    int timeoutMs = 5000,
  }) async {
    writes.add(propId);
    if (propId == throwOnProperty) throw StateError('模拟单项传输异常');
    if (propId == rejectedProperty) return false;
    props[propId] = bytes;
    return true;
  }

  @override
  Future<List<PresetSlot>> scanPresets({
    int slotCount = 7,
    int timeoutMs = 5000,
    Set<int>? supportedProperties,
  }) async =>
      pendingScan?.future ??
      [
        PresetSlot(
          slot: 1,
          name: '原预设',
          settings: invalidSlot
              ? const []
              : [
                  for (final entry in props.entries)
                    RawProp(id: entry.key, bytes: entry.value),
                ],
          slotSelectEffective: !invalidSlot,
        ),
      ];
}

class _Store implements PresetRecoveryStore {
  final records = <String, PresetRecoveryRecord>{};
  @override
  Future<List<PresetRecoveryRecord>> loadAll() async => records.values.toList();
  @override
  Future<void> save(PresetRecoveryRecord record) async {
    records[record.id] = record;
  }

  @override
  Future<void> delete(String id) async {
    records.remove(id);
  }
}

PresetRecoveryRecord _pendingRecord() {
  final original = packU16(1);
  final target = packU16(11);
  final backup = SlotBackup(
    slot: 1,
    props: {0xD18D: packPTPString('Old'), 0xD192: original},
    takenAt: DateTime(2026, 10, 20),
  );
  return PresetRecoveryRecord(
    id: 'pending',
    camera: const CameraIdentity(
      model: 'X100VI',
      firmware: '1.2',
      serialNumber: '1234',
    ),
    backup: backup,
    plan: PresetWritePlan(
      slot: 1,
      name: '',
      changes: [
        PresetChange(
          propId: 0xD192,
          label: '胶片模拟',
          before: original,
          after: target,
        ),
      ],
      sourceBackup: backup,
      targets: {0xD192: target},
    ),
    phase: PresetRecoveryPhase.failed,
  );
}

const _recipe = Recipe(
  id: 'safe',
  title: 'Safe',
  titleZh: '安全导入',
  category: '',
  date: '',
  url: '',
  models: [],
  tags: [],
  images: [],
  params: {'Film Simulation': 'Classic Chrome'},
);

class _PreflightFailureSession extends _Session {
  bool failReads = false;
  @override
  Future<RawProp?> readProp(int propId, {int timeoutMs = 5000}) {
    if (failReads) {
      throw PtpException('模拟写前会话失效', responseCode: PtpResp.sessionNotOpen);
    }
    return super.readProp(propId, timeoutMs: timeoutMs);
  }
}

class _ScanFailureSession extends _Session {
  @override
  Future<List<PresetSlot>> scanPresets({
    int slotCount = 7,
    int timeoutMs = 5000,
    Set<int>? supportedProperties,
  }) async {
    throw PtpException('模拟无关槽位的参数读取失败', responseCode: PtpResp.generalError);
  }
}

class _CountingScanSession extends FujiSession {
  _CountingScanSession() : super(PtpTransport(_Usb()));
  int selected = 1;
  int reads = 0;
  int writes = 0;
  @override
  Future<RawProp?> readProp(int propId, {int timeoutMs = 5000}) async {
    reads++;
    return RawProp(
      id: propId,
      bytes: propId == 0xD18D
          ? packPTPString('Old')
          : packU16(propId == 0xD18C ? selected : 0),
      value: propId == 0xD18C ? selected : 0,
    );
  }

  @override
  Future<bool> writePropU16(int propId, int value) async {
    writes++;
    selected = value;
    return true;
  }
}

void main() {
  Future<void> openPage(
    WidgetTester tester,
    _Session session,
    _Store store, {
    Recipe recipe = _recipe,
  }) async {
    tester.view.physicalSize = const Size(900, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ImportPage(
          recipe: recipe,
          sessionFactory: () async => session,
          attachmentProbe: () async => true,
          recoveryStore: store,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('连接相机并读取槽位'));
    await tester.pumpAndSettle();
  }

  Future<void> prepareAndAccept(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(ChoiceChip, 'C1 原预设'));
    await tester.pumpAndSettle();
    final agreement = find.text('我已了解第三方写入的风险');
    await tester.ensureVisible(agreement);
    await tester.tap(agreement);
    await tester.pump();
  }

  Future<void> pressWrite(WidgetTester tester) async {
    final write = find.text('写入 C1（1 项）');
    await tester.ensureVisible(write);
    await tester.tap(write);
    await tester.pumpAndSettle();
  }

  testWidgets('复现A：白平衡未映射仍提示全部写入，且事务标为written', (tester) async {
    const recipe = Recipe(
      id: 'ambiguous-wb',
      title: 'WB',
      titleZh: '白平衡未确定',
      category: '',
      date: '',
      url: '',
      models: [],
      tags: [],
      images: [],
      params: {
        'Film Simulation': 'Classic Chrome',
        'White Balance': '5000K/6500K',
      },
    );
    final session = _Session()..invalidSlot = false;
    session.props[0xD192] = packU16(1);
    final store = _Store();
    await openPage(tester, session, store, recipe: recipe);
    await prepareAndAccept(tester);
    await pressWrite(tester);
    expect(session.writes, contains(0xD192));
    expect(session.writes, isNot(contains(0xD199)));
    expect(find.text('全部写入并回读一致'), findsWidgets);
    expect(store.records.values.single.phase, PresetRecoveryPhase.written);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('复现B：预检会话失效后连接未关闭，页面没有重连入口', (tester) async {
    final session = _PreflightFailureSession()..invalidSlot = false;
    session.props[0xD192] = packU16(1);
    final store = _Store();
    await openPage(tester, session, store);
    await prepareAndAccept(tester);
    session.failReads = true;
    await pressWrite(tester);
    expect(session.writes, isEmpty);
    expect(store.records.values.single.phase, PresetRecoveryPhase.prepared);
    expect((session.transport.usb as _Usb).closed, isFalse);
    expect(find.text('重新连接并检查恢复备份'), findsNothing);
    expect(find.textContaining('写入尚未开始'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('复现C：全槽扫描失败挡住已有备份的恢复按钮', (tester) async {
    final session = _ScanFailureSession()..invalidSlot = false;
    final store = _Store();
    final record = _pendingRecord();
    store.records[record.id] = record;
    await openPage(tester, session, store);
    expect(find.text('恢复 C1 原始备份'), findsOneWidget);
    final restore = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '恢复 C1 原始备份'),
    );
    expect(restore.onPressed, isNull);
    expect(store.records, contains(record.id));
    expect(session.writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
  test('计数D：支持完整字段时七槽扫描需要191次属性读写', () async {
    final session = _CountingScanSession();
    final slots = await session.scanPresets();
    expect(slots, hasLength(7));
    expect(session.reads, 183);
    expect(session.writes, 8);
    expect(session.reads + session.writes, 191);
    expect(session.selected, 1);
  });
}
