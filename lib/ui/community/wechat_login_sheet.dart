import 'package:flutter/material.dart';

import '../../core/community/auth/wechat_auth.dart';

Future<bool> showWechatLogin(
  BuildContext context,
  CommunityAuthController auth,
) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _WechatLoginSheet(auth: auth),
    ) ??
    false;

class WechatAccountButton extends StatelessWidget {
  const WechatAccountButton({super.key, required this.auth});
  final CommunityAuthController auth;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: auth,
    builder: (context, _) => TextButton.icon(
      icon: Icon(
        auth.session == null ? Icons.login : Icons.account_circle_outlined,
        size: 18,
      ),
      label: Text(
        auth.session == null ? '微信登录' : '${auth.session!.displayName} · 退出登录',
      ),
      onPressed: auth.busy
          ? null
          : () async {
              if (auth.session == null) {
                await showWechatLogin(context, auth);
              } else {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('退出当前微信账号？'),
                    content: const Text('退出后不影响本机已保存的草稿与收藏。'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c, false),
                        child: const Text('保留登录'),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: Theme.of(c).colorScheme.error,
                        ),
                        onPressed: () => Navigator.pop(c, true),
                        child: const Text('退出登录'),
                      ),
                    ],
                  ),
                );
                if (confirmed != true) return;
                try {
                  await auth.logout();
                } on AuthFailure catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(SnackBar(content: Text(e.message)));
                  }
                }
              }
            },
    ),
  );
}

class _WechatLoginSheet extends StatefulWidget {
  const _WechatLoginSheet({required this.auth});
  final CommunityAuthController auth;
  @override
  State<_WechatLoginSheet> createState() => _WechatLoginSheetState();
}

class _WechatLoginSheetState extends State<_WechatLoginSheet> {
  Future<void> _login() async {
    try {
      await widget.auth.login();
      if (mounted) Navigator.pop(context, true);
    } on AuthFailure {
      /* 控制器保留面向用户的错误，允许重试或关闭。 */
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.auth,
    builder: (context, _) => SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          4,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '使用微信登录',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            const Text('使用微信身份发布到精选配方。照片仅在你点击「发布到精选配方」后提交；草稿保存在本机。'),
            const SizedBox(height: 20),
            if (!widget.auth.configured)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Text('微信登录尚未完成应用配置，请稍后再试；草稿可以继续保存'),
              ),
            if (widget.auth.message != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  widget.auth.message!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            FilledButton.icon(
              onPressed: widget.auth.busy || !widget.auth.configured
                  ? null
                  : _login,
              icon: const Icon(Icons.login),
              label: Text(widget.auth.busy ? '正在等待微信授权…' : '继续微信登录'),
            ),
          ],
        ),
      ),
    ),
  );
}
