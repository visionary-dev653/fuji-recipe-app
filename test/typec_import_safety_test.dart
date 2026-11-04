import 'dart:async';
import 'dart:typed_data';

import 'package:film_recipe_advisor/core/models.dart';
import 'package:film_recipe_advisor/core/library_view.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/core/ptp/fuji_session.dart';
import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';
import 'package:film_recipe_advisor/core/ptp/prop_codec.dart';
import 'package:film_recipe_advisor/core/ptp/prop_desc.dart';
import 'package:film_recipe_advisor/core/ptp/ptp_constants.dart';
import 'package:film_recipe_advisor/core/ptp/ptp_transport.dart';
import 'package:film_recipe_advisor/core/typec/preset_recovery.dart';
import 'package:film_recipe_advisor/core/typec/preset_writer.dart';
import 'package:film_recipe_advisor/ui/typec/import_page.dart';
import 'package:film_recipe_advisor/platform/fuji_usb_android.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/usb_without_camera.dart';

class _Usb implements UsbTransport {
  bool closed = false;
  @override
  Future<void> close() async => closed = true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TestCameraSession extends FujiSession {
  TestCameraSession() : super(PtpTransport(_Usb()));
  bool invalidSlot = true;
  int opens = 0;
  String serialNumber = '1234';
  int selectedSlot = 1;
  final props = <int, Uint8List>{
    0xD18D: packPTPString('Old'),
    0xD192: packU16(11),
  };
  final writes = <int>[];
  int? rejectedProperty;
  int? throwOnProperty;
  Object? readFailure;
  PropDesc? whiteBalanceDesc;
  final propertyDescriptors = <int, PropDesc>{};
  Completer<List<PresetSlot>>? pendingScan;
  @override
  Future<void> openSession({int timeoutMs = 5000}) async {
    opens++;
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
        properties: {0xD18C, 0xD18D, 0xD192, 0xD199, ...props.keys}.toList(),
      );
  @override
  Future<PropDesc?> getPropDesc(int propId, {int timeoutMs = 5000}) async =>
      propertyDescriptors[propId] ??
      (propId == 0xD199 ? whiteBalanceDesc : null);
  @override
  Future<RawProp?> readProp(int propId, {int timeoutMs = 5000}) async {
    if (readFailure case final failure?) throw failure;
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
  Future<List<PresetSlot>> scanPresetSummaries({
    int slotCount = 7,
    Set<int>? supportedProperties,
    void Function(int completed, int total)? onProgress,
  }) => scanPresets(
    slotCount: slotCount,
    supportedProperties: supportedProperties,
  );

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

/// 只脚本化协议响应；描述符的判断继续走正式 FujiSession 实现。
class _DescriptorTransport extends PtpTransport {
  _DescriptorTransport() : super(_Usb());

  final queriedProperties = <int>[];

  @override
  Future<PtpResult> sendCommand(
    int opcode, [
    List<int> params = const [],
    int timeoutMs = 5000,
  ]) async {
    expect(opcode, PtpOp.getDevicePropDesc);
    queriedProperties.add(params.single);
    return PtpResult(
      code: PtpResp.generalError,
      params: const [],
      data: Uint8List(0),
    );
  }
}

class _VendorDescriptorSession extends TestCameraSession {
  _VendorDescriptorSession() {
    invalidSlot = false;
  }

  final descriptorTransport = _DescriptorTransport();
  int scans = 0;

  @override
  Future<PropDesc?> getPropDesc(int propId, {int timeoutMs = 5000}) =>
      FujiSession(descriptorTransport)
          .getPropDesc(propId, timeoutMs: timeoutMs);

  @override
  Future<List<PresetSlot>> scanPresets({
    int slotCount = 7,
    int timeoutMs = 5000,
    Set<int>? supportedProperties,
  }) {
    scans++;
    return super.scanPresets(
      slotCount: slotCount,
      timeoutMs: timeoutMs,
      supportedProperties: supportedProperties,
    );
  }
}

class _UnavailableSession extends TestCameraSession {
  @override
  Future<void> openSession({int timeoutMs = 5000}) async =>
      throw PtpException('相机会话不可用', responseCode: PtpResp.sessionNotOpen);
}

class _ScanFailureSession extends TestCameraSession {
  int scanAttempts = 0;
  @override
  Future<List<PresetSlot>> scanPresets({
    int slotCount = 7,
    int timeoutMs = 5000,
    Set<int>? supportedProperties,
  }) async {
    scanAttempts++;
    throw PtpException('C7 参数不可读', responseCode: PtpResp.generalError);
  }
}

class TestRecoveryStore implements PresetRecoveryStore {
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

PresetRecoveryRecord pendingTestRecord() {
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

const testRecipe = Recipe(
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

void main() {
  Future<void> open(
    WidgetTester tester,
    TestCameraSession session, {
    Future<bool> Function()? attached,
    TestRecoveryStore? store,
    Recipe recipe = testRecipe,
    bool waitForConnection = true,
  }) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ImportPage(
          recipe: recipe,
          sessionFactory: () async => session,
          attachmentProbe: attached ?? () async => true,
          recoveryStore: store ?? TestRecoveryStore(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    if (waitForConnection) await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多操作'));
    if (waitForConnection) await tester.pumpAndSettle();
  }

  testWidgets('选槽未生效的槽位禁止选择，不创建写入计划', (tester) async {
    await open(tester, TestCameraSession());
    await tester.pumpAndSettle();
    final slot = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'C1 原预设'),
    );
    expect(slot.onSelected, isNull);
    expect(find.textContaining('槽位未通过回读'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('空闲时拔线也清连接状态并提供重新连接', (tester) async {
    var attached = true;
    final session = TestCameraSession();
    await open(tester, session, attached: () async => attached);
    await tester.pumpAndSettle();
    attached = false;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.textContaining('相机已断开'), findsWidgets);
    expect(find.text('重新连接'), findsOneWidget);
    expect((session.transport.usb as _Usb).closed, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('扫描未结束时离开页面不会触发销毁后的setState', (tester) async {
    final session = TestCameraSession()
      ..pendingScan = Completer<List<PresetSlot>>();
    await open(tester, session, waitForConnection: false);
    await tester.pumpWidget(const SizedBox());
    session.pendingScan!.complete([]);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect((session.transport.usb as _Usb).closed, isTrue);
  });

  testWidgets('断线重连保留待恢复备份，用户点击后才恢复并删除记录', (tester) async {
    var attached = true;
    final store = TestRecoveryStore()..records['pending'] = pendingTestRecord();
    final session = TestCameraSession()..invalidSlot = false;
    await open(tester, session, store: store, attached: () async => attached);
    await tester.pumpAndSettle();
    expect(find.text('恢复 C1 原始备份'), findsOneWidget);
    expect(session.writes, isEmpty);
    attached = false;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(store.records, hasLength(1));
    attached = true;
    await tester.tap(find.text('重新连接'));
    await tester.pumpAndSettle();
    expect(store.records, hasLength(1));
    expect(session.writes, isEmpty);
    await tester.tap(find.text('恢复 C1 原始备份'));
    await tester.pumpAndSettle();
    expect(session.props[0xD192], orderedEquals(packU16(1)));
    expect(store.records, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('重连另一台同型号相机时禁止恢复旧备份', (tester) async {
    final store = TestRecoveryStore()..records['pending'] = pendingTestRecord();
    final session = TestCameraSession()
      ..serialNumber = 'DIFFERENT'
      ..invalidSlot = false;
    await open(tester, session, store: store);
    await tester.pumpAndSettle();
    final restore = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '恢复 C1 原始备份'),
    );
    expect(restore.onPressed, isNull);
    expect(session.writes, isEmpty);
    expect(store.records, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('单项被拒时显示部分写入，保留失败恢复记录', (tester) async {
    final store = TestRecoveryStore();
    final session = TestCameraSession()
      ..invalidSlot = false
      ..rejectedProperty = 0xD192;
    session.props[0xD192] = packU16(1);
    await open(tester, session, store: store);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'C1 原预设'));
    await tester.pumpAndSettle();
    expect(store.records.values.single.phase, PresetRecoveryPhase.prepared);
    final write = find.text('导入');
    await tester.ensureVisible(write);
    await tester.tap(write);
    await tester.pumpAndSettle();
    expect(store.records.values.single.phase, PresetRecoveryPhase.failed);
    expect(find.text('全部写入并回读一致'), findsNothing);
    expect(find.text('部分写入，配方未完整保存'), findsWidgets);
    expect(find.textContaining('属正常'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('白平衡有符号描述符可识别高位白色优先模式', (tester) async {
    final session = TestCameraSession()
      ..whiteBalanceDesc = const PropDesc(
        code: 0xD199,
        dataType: PtpDataType.int16,
        writable: true,
        factoryDefault: 0,
        current: -32736,
        formFlag: PropFormFlag.enumeration,
        enumValues: [-32736],
      );
    const recipe = Recipe(
      id: 'wb',
      title: 'WB',
      titleZh: '白色优先',
      category: '',
      date: '',
      url: '',
      models: [],
      tags: [],
      images: [],
      params: {
        'Film Simulation': 'Classic Chrome',
        'White Balance': '白色优先, R-2, B+1',
      },
    );
    await open(tester, session, recipe: recipe);
    await tester.pumpAndSettle();
    expect(find.textContaining('不支持配方指定的白平衡'), findsNothing);
    expect(find.textContaining('未开放白平衡'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  Future<void> selectSlot(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(ChoiceChip, 'C1 原预设'));
    await tester.pumpAndSettle();
  }

  testWidgets('写前原值变化时明确未开始，取消计划后清除旧预览并允许重备份', (tester) async {
    final store = TestRecoveryStore();
    final session = TestCameraSession()..invalidSlot = false;
    session.props[0xD192] = packU16(1);
    await open(tester, session, store: store);
    await tester.pumpAndSettle();
    await selectSlot(tester);
    session.props[0xD192] = packU16(2);
    final write = find.text('导入');
    await tester.ensureVisible(write);
    await tester.tap(write);
    await tester.pumpAndSettle();
    expect(session.writes, isEmpty);
    expect(store.records.values.single.phase, PresetRecoveryPhase.prepared);
    expect(find.textContaining('写入尚未开始'), findsWidgets);
    final cancel = find.text('取消本次计划');
    await tester.ensureVisible(cancel);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(store.records, isEmpty);
    expect(find.text('将改动 1 项'), findsNothing);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'C1 原预设'))
          .selected,
      isFalse,
    );
    expect(session.props[0xD192], orderedEquals(packU16(2)));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('部分写入后抛异常时同步磁盘失败状态，当前连接即可恢复', (tester) async {
    final store = TestRecoveryStore();
    final session = TestCameraSession()
      ..invalidSlot = false
      ..throwOnProperty = 0xD192;
    session.props[0xD192] = packU16(1);
    await open(tester, session, store: store);
    await tester.pumpAndSettle();
    await selectSlot(tester);
    final write = find.text('导入');
    await tester.ensureVisible(write);
    await tester.tap(write);
    await tester.pumpAndSettle();
    expect(store.records.values.single.phase, PresetRecoveryPhase.failed);
    final restore = find.text('恢复 C1 原始备份');
    expect(restore, findsOneWidget);
    session.throwOnProperty = null;
    await tester.ensureVisible(restore);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(store.records, isEmpty);
    expect(parsePTPStringRaw(session.props[0xD18D]!), 'Old');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('私有属性描述返回GeneralError仍完成连接并扫描槽位', (tester) async {
    final session = _VendorDescriptorSession();
    final store = TestRecoveryStore();
    await open(tester, session, store: store);
    await tester.pumpAndSettle();

    expect(session.descriptorTransport.queriedProperties, [0xD18C, 0xD199]);
    expect(session.scans, 1);
    final slot = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'C1 原预设'),
    );
    expect(slot.onSelected, isNotNull);
    expect(find.text('X100VI · 已连接'), findsOneWidget);
    expect(find.textContaining('相机已断开'), findsNothing);
    expect(store.records, isEmpty, reason: '读取连接信息不应创建写入事务');
    expect(session.writes, isEmpty, reason: '描述符缺失不能绕过选槽、备份和写入确认');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('颗粒缺尺寸自动按小补全并保留中文强弱，不再显示大小待选', (tester) async {
    final session = TestCameraSession()..props[0xD195] = packU16(6);
    const recipe = Recipe(
      id: 'grain-default',
      title: 'Grain',
      titleZh: '颗粒补全',
      category: '',
      date: '',
      url: '',
      models: [],
      tags: [],
      images: [],
      params: {'Film Simulation': 'Classic Chrome', 'Grain Effect': '强'},
    );
    await open(tester, session, recipe: recipe);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, '小'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, '大'), findsNothing);
    final mapping = find.text('查看参数映射');
    await tester.ensureVisible(mapping);
    await tester.tap(mapping);
    await tester.pumpAndSettle();
    expect(find.textContaining('粗糙度：强；尺寸：小（尺寸按小补全）'), findsOneWidget);
    expect(find.textContaining('颗粒效果：'), findsWidgets);
    expect(session.writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('无写入计划时连接失败仍可本地决定胶片模拟，颗粒默认小且不能写入相机', (tester) async {
    final session = _UnavailableSession();
    final store = TestRecoveryStore();
    const recipe = Recipe(
      id: 'grain-offline',
      title: 'Grain',
      titleZh: '本地颗粒选择',
      category: '',
      date: '',
      url: '',
      models: [],
      tags: [],
      images: [],
      params: {
        'Film Simulation': 'Acros (including +Ye, +R, or +G)',
        'Grain Effect': 'Weak',
      },
    );
    await open(tester, session, store: store, recipe: recipe);
    await tester.pumpAndSettle();

    final simulation = find.widgetWithText(ChoiceChip, 'Classic Chrome');
    expect(tester.widget<ChoiceChip>(simulation).onSelected, isNotNull);
    await tester.ensureVisible(simulation);
    await tester.tap(simulation);
    await tester.pumpAndSettle();
    final mapping = find.text('查看参数映射');
    await tester.ensureVisible(mapping);
    await tester.tap(mapping);
    await tester.pumpAndSettle();
    expect(find.textContaining('用户选定「Classic Chrome」'), findsOneWidget);
    expect(find.textContaining('粗糙度：弱；尺寸：小（尺寸按小补全）'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '小'), findsNothing);
    expect(find.textContaining('写入 C1（'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'C1 原预设'), findsNothing);
    expect(store.records, isEmpty);
    expect(session.writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('已有备份计划预检失败后禁止改本地决定，取消计划后恢复可改', (tester) async {
    final session = TestCameraSession()..invalidSlot = false;
    session.props[0xD19F] = packU16(0);
    final store = TestRecoveryStore();
    const recipe = Recipe(
      id: 'prepared-local-lock',
      title: 'Prepared',
      titleZh: '已有备份保护',
      category: '',
      date: '',
      url: '',
      models: [],
      tags: [],
      images: [],
      params: {'Film Simulation': 'Unknown Film', 'Color': '+2'},
    );
    await open(tester, session, recipe: recipe, store: store);
    await tester.pumpAndSettle();
    final keepSimulation = find.widgetWithText(
      CheckboxListTile,
      '保持机身当前胶片模拟（不写入此项）',
    );
    await tester.ensureVisible(keepSimulation);
    await tester.tap(keepSimulation);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'C1 原预设'));
    await selectSlot(tester);
    session.props[0xD19F] = packU16(10);
    final write = find.text('导入');
    await tester.ensureVisible(write);
    await tester.tap(write);
    await tester.pumpAndSettle();
    expect(store.records.values.single.phase, PresetRecoveryPhase.prepared);
    expect(tester.widget<CheckboxListTile>(keepSimulation).onChanged, isNull);
    final cancel = find.text('取消本次计划');
    await tester.ensureVisible(cancel);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(store.records, isEmpty);
    expect(
      tester.widget<CheckboxListTile>(keepSimulation).onChanged,
      isNotNull,
    );
    expect(session.writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('美式西部牧场实际仓库到详情和导入页都提示保留弱并按小补全', (tester) async {
    mockUsbWithoutCamera();
    final recipe = await tester.runAsync(() async {
      final repository = await RecipeRepository.load();
      return repository.findFullById('cur-1790722151932-kpl7p');
    });
    expect(recipe, isNotNull);
    final view = toLibraryView(id: recipe!.id, rawParams: recipe.params);
    final grain = view.paramList.singleWhere(
      (entry) => entry.key == 'Grain Effect',
    );
    expect(grain.label, '颗粒效果');
    expect(grain.value, '粗糙度：弱；尺寸：小（尺寸按小补全）');

    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: ImportPage(recipe: recipe)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('颗粒效果：原文未指定尺寸，已按小补全，保留原粗糙度。'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '小'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, '大'), findsNothing);
    final mapping = find.text('查看参数映射');
    await tester.ensureVisible(mapping);
    await tester.tap(mapping);
    await tester.pumpAndSettle();
    expect(find.textContaining('粗糙度：弱；尺寸：小（尺寸按小补全）'), findsOneWidget);
    expect(find.textContaining('写入 C1（'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('关键参数未映射时须明确同意部分导入且结果列出缺项', (tester) async {
    const incomplete = Recipe(
      id: 'partial',
      title: 'Partial',
      titleZh: '白平衡待手动设置',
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
    final session = TestCameraSession()..invalidSlot = false;
    session.props[0xD192] = packU16(1);
    final store = TestRecoveryStore();
    await open(tester, session, store: store, recipe: incomplete);
    await tester.pumpAndSettle();
    expect(find.textContaining('白平衡：5000K/6500K'), findsOneWidget);
    await selectSlot(tester);
    var write = find.widgetWithText(FilledButton, '导入');
    expect(tester.widget<FilledButton>(write).onPressed, isNull);
    final partial = find.text('仅导入支持项');
    await tester.ensureVisible(partial);
    await tester.tap(partial);
    await tester.pump();
    write = find.widgetWithText(FilledButton, '导入');
    await tester.ensureVisible(write);
    await tester.tap(write);
    await tester.pumpAndSettle();
    expect(session.writes, isNot(contains(0xD199)));
    expect(find.text('全部写入并回读一致'), findsNothing);
    expect(find.text('已导入支持的设置'), findsOneWidget);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('已写入支持项，配方仍需手动补全'), findsWidgets);
    expect(find.textContaining('白平衡：5000K/6500K'), findsWidgets);
    expect(store.records.values.single.phase, PresetRecoveryPhase.written);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('ISO和曝光补偿作为拍摄提醒，不阻止支持项写入', (tester) async {
    const shooting = Recipe(
      id: 'shooting',
      title: 'Shooting',
      titleZh: '拍摄参数提醒',
      category: '',
      date: '',
      url: '',
      models: [],
      tags: [],
      images: [],
      params: {
        'Film Simulation': 'Classic Chrome',
        'ISO': 'Auto up to 6400',
        'Exposure Compensation': '+1/3',
      },
    );
    final session = TestCameraSession()..invalidSlot = false;
    session.props[0xD192] = packU16(1);
    await open(tester, session, recipe: shooting);
    await tester.pumpAndSettle();
    await selectSlot(tester);
    expect(find.text('仅导入支持项'), findsNothing);
    expect(find.textContaining('拍摄时手动设置'), findsOneWidget);
    final write = find.widgetWithText(FilledButton, '导入');
    expect(tester.widget<FilledButton>(write).onPressed, isNotNull);
    await tester.pumpWidget(const SizedBox());
  });
  for (final error in [
    PtpException('会话失效', responseCode: PtpResp.sessionNotOpen),
    PtpException('事务号错位', responseCode: PtpResp.invalidTransactionId),
    FujiUsbException('TRANSFER_TIMEOUT', '读取超时'),
  ]) {
    testWidgets('预检通信异常保留未写计划并提供重连：$error', (tester) async {
      final session = TestCameraSession()..invalidSlot = false;
      session.props[0xD192] = packU16(1);
      final store = TestRecoveryStore();
      await open(tester, session, store: store);
      await tester.pumpAndSettle();
      await selectSlot(tester);
      session.readFailure = error;
      final write = find.text('导入');
      await tester.ensureVisible(write);
      await tester.tap(write);
      await tester.pumpAndSettle();
      expect(session.writes, isEmpty);
      expect(store.records.values.single.phase, PresetRecoveryPhase.prepared);
      expect((session.transport.usb as _Usb).closed, isTrue);
      expect(find.text('重新连接'), findsOneWidget);
      session.readFailure = null;
      final reconnect = find.text('重新连接');
      await tester.ensureVisible(reconnect);
      await tester.tap(reconnect);
      await tester.pumpAndSettle();
      expect((session.transport.usb as _Usb).closed, isFalse);
      expect(store.records, isEmpty, reason: '未写入的旧计划在重新进入时可安全重新准备');
      expect(find.widgetWithText(ChoiceChip, 'C1 原预设'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('先完成目标槽恢复，再尝试列表读取；列表失败不影响已完成恢复', (tester) async {
    final session = _ScanFailureSession()..invalidSlot = false;
    final store = TestRecoveryStore()..records['pending'] = pendingTestRecord();
    await open(tester, session, store: store);
    await tester.pumpAndSettle();
    expect(session.scanAttempts, 0);
    final restore = find.widgetWithText(OutlinedButton, '恢复 C1 原始备份');
    expect(tester.widget<OutlinedButton>(restore).onPressed, isNotNull);
    expect(session.writes, isEmpty);
    await tester.ensureVisible(restore);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(store.records, isEmpty);
    expect(session.props[0xD192], orderedEquals(packU16(1)));
    expect(session.scanAttempts, 1);
    expect(find.text('重新连接'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('参数预览用菜单值展示名称和白平衡漂移', (tester) async {
    final session = TestCameraSession()..invalidSlot = false;
    session.props.addAll({
      0xD192: packU16(1),
      0xD199: packU16(2),
      0xD19A: packI16(0),
      0xD19B: packI16(0),
    });
    const recipe = Recipe(
      id: 'menu',
      title: 'Menu',
      titleZh: '菜单预览',
      category: '',
      date: '',
      url: '',
      models: [],
      tags: [],
      images: [],
      params: {
        'Film Simulation': 'Classic Chrome',
        'White Balance': '白色优先, R-2, B+1',
      },
    );
    await open(tester, session, recipe: recipe);
    await tester.pumpAndSettle();
    await selectSlot(tester);
    expect(
      find.textContaining('胶片模拟：Provia (Standard) → Classic Chrome'),
      findsOneWidget,
    );
    expect(find.textContaining('白平衡：自动 → 白色优先'), findsOneWidget);
    expect(find.textContaining('白平衡漂移 R：0 → -2'), findsOneWidget);
    expect(find.textContaining('白平衡漂移 B：0 → +1'), findsOneWidget);
    expect(find.textContaining('预设名称：Old → MENU'), findsOneWidget);
    expect(find.text('查看原始字节'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('仅名称不同的计划不显示无需改动', (tester) async {
    final session = TestCameraSession()..invalidSlot = false;
    await open(tester, session);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'C1 原预设'));
    await tester.pumpAndSettle();
    expect(find.text('参数已一致，仅需更新名称。'), findsOneWidget);
    expect(find.textContaining('预设名称：Old → SAFE'), findsOneWidget);
    expect(find.text('该槽当前内容已与配方一致，无需改动。'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('目标槽预览检查胶片模拟枚举并阻止不支持的目标', (tester) async {
    final session = TestCameraSession()..invalidSlot = false;
    session.props[0xD192] = packU16(1);
    session.propertyDescriptors[0xD192] = const PropDesc(
      code: 0xD192,
      dataType: PtpDataType.uint16,
      writable: true,
      factoryDefault: 1,
      current: 1,
      formFlag: PropFormFlag.enumeration,
      enumValues: [1, 2, 3],
    );
    await open(tester, session);
    await tester.pumpAndSettle();
    await selectSlot(tester);
    expect(find.textContaining('胶片模拟：相机当前不支持目标值'), findsOneWidget);
    final write = find.widgetWithText(FilledButton, '导入');
    expect(tester.widget<FilledButton>(write).onPressed, isNull);
    expect(session.writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('白平衡目标已一致时不被只读描述符阻止其他参数写入', (tester) async {
    final session = TestCameraSession()..invalidSlot = false;
    session.props.addAll({0xD192: packU16(1), 0xD199: packU16(2)});
    session.whiteBalanceDesc = const PropDesc(
      code: 0xD199,
      dataType: PtpDataType.uint16,
      writable: false,
      factoryDefault: 2,
      current: 2,
      formFlag: PropFormFlag.enumeration,
      enumValues: [2],
    );
    const recipe = Recipe(
      id: 'same-wb',
      title: 'Same WB',
      titleZh: '保留相同白平衡',
      category: '',
      date: '',
      url: '',
      models: [],
      tags: [],
      images: [],
      params: {'Film Simulation': 'Classic Chrome', 'White Balance': 'Auto'},
    );
    await open(tester, session, recipe: recipe);
    await tester.pumpAndSettle();
    await selectSlot(tester);
    final write = find.widgetWithText(FilledButton, '导入');
    expect(tester.widget<FilledButton>(write).onPressed, isNotNull);
    await tester.ensureVisible(write);
    await tester.tap(write);
    await tester.pumpAndSettle();
    expect(session.writes, contains(0xD192));
    expect(session.writes, isNot(contains(0xD199)));
    await tester.pumpWidget(const SizedBox());
  });
}
