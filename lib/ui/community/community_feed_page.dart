import 'package:flutter/material.dart';

import '../app_scope.dart';
import 'wechat_login_sheet.dart';

/// 云端尚未接通时明确展示状态，不将本机草稿当作公开作品。
class CommunityFeedPage extends StatelessWidget {
  const CommunityFeedPage({super.key});
  @override
  Widget build(BuildContext context) {
    final auth = AppScope.maybeOf(context)?.community?.auth;
    return Scaffold(
      appBar: AppBar(title: const Text('配方社区')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.photo_library_outlined, size: 48),
              const SizedBox(height: 20),
              const Text(
                '用照片交流你的色彩',
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              const Text(
                '社区服务尚未接通。\n你可以先在「我的配方」创建并保存草稿。',
                textAlign: TextAlign.center,
              ),
              if (auth != null) ...[
                const SizedBox(height: 12),
                WechatAccountButton(auth: auth),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
