# 本轮验证摘要

- `dart analyze`：退出码 0，No issues found。
- `flutter test --no-pub --reporter expanded`：退出码 0，777 项通过。
- 旧跨端 oracle 的 4394 项共享属性保持不变，另固定验证 12 条白平衡扩展的 36 项字节属性。
- 白平衡从真实收录数据到页面映射、字节编码、写入计划、读回已有离线回归；没有将普通 Auto 替代优先模式。
- 核心和文件恢复 41 项、传输/会话/容器 25 项、Type-C UI 等 15 项专项通过，均包含在全套计数中。
- 活动 lib/Android/iOS/tool 源码已无蓝牙实现或入口引用；历史研究记录不作当前功能说明。
- `git diff --check`：通过。
- 既有仓库治理结构检查仍缺 AGENTS.md、docs/README.md 等模板文件。本轮沿用现有 README/docs，不扩展治理迁移，此项未作为软件通过声明。

- release APK 构建成功，大小 63,142,965 字节。SHA-256：`fcc48b55075ea3fcfc94867ec665ca8a655ba6c6a3977ac49967e5fce35eac61`。
- 最终 APK 有 INTERNET，无蓝牙或扫描定位权限。DEX 无 FujiBle/旧研究探针，AOT 无旧蓝牙通道。见 `apk-permissions.txt`、`apk-verification.json`。
- 覆盖安装成功、冷启动成功。已安装包哈希与此构建及交付副本一致。见 `install.log`、`launch.log`、`installed-apk-sha256.txt`。
- 手机样片正常显示；“大理的秋天”显示8项参数及白色优先0x8020、R-2、B+1，无无法写入参数。见本目录01-04截图及04的XML。

相机 USB 当前未连接，本轮没有真实相机写入、拔线保持或机身菜单核对；硬件验收仍待进行。系统 Activity 启动耗时不当作 Flutter 首屏或帧率指标。
