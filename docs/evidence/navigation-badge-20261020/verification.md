# 底部我的配方数量角标移除 · 2026-10-20

- 仅将 RecipeNavigationDock 的 Badge 包装改为普通 Icon。收藏数据、页面内数量、导航点击及无障碍名称保留；未清除数据。
- 现有 navigation_dock/widget 18 项测试通过，修改文件 dart analyze No issues found，git diff --check 通过。此为可逆低影响 UI 调整，未新增镜像实现测试。
- Release 构建成功，覆盖安装到 PKB110 返回 Success；已安装 base.apk SHA-256 与交付副本一致。摘要见 verification.json。
- am start 返回 Status: ok，应用进程存在；手机当前 showing=true 锁屏，本轮未将进程启动等同于已看到导航实机画面，未尝试解锁。
- 交付副本：build/app/outputs/flutter-apk/胶片配方顾问-导航简化-20261020.apk。
