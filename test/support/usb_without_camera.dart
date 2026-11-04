import 'package:film_recipe_advisor/platform/fuji_usb_android.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 纯展示测试使用真实自动连接入口，但设备枚举明确返回未接相机。
void mockUsbWithoutCamera() {
  const channel = MethodChannel(fujiUsbChannelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'listDevices') return <Object?>[];
    throw MissingPluginException('未模拟的 USB 调用：${call.method}');
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}
