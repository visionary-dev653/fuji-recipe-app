#!/bin/sh
# ============================================================
# 胶片配方顾问 APP · 外置盘开发环境接线
#
# 用法：  source dev-env.sh
#
# 设计约束：所有大体积组件放外置盘，不占内置盘（内置仅剩 ~42Gi）。
# 磁盘布局见 docs/环境搭建记录.md
# ============================================================

# ---- 外置盘根（注意：含中文名，必须加引号）----
export FR_EXT="/Volumes/mac外置尿袋"

# 外置盘未挂载时立即报错，避免静默回退到内置盘的旧 SDK
if [ ! -d "$FR_EXT" ]; then
  echo "❌ 外置盘未挂载：$FR_EXT" >&2
  echo "   请插入硬盘后再 source 本文件。" >&2
  return 1 2>/dev/null || exit 1
fi

# ---- Xcode（外置）----
# 用 DEVELOPER_DIR 而非 xcode-select -s：无需 sudo，且不污染全局状态
export DEVELOPER_DIR="$FR_EXT/Xcode.app/Contents/Developer"

# ---- Android SDK（外置）----
export ANDROID_HOME="$FR_EXT/dev-cache/android-sdk"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
# 模拟器 AVD 也放外置盘（单个 AVD 8~16GB）
export ANDROID_AVD_HOME="$FR_EXT/dev-cache/avd"

# ⚠️ 绕开死锁的 root adb server。
#    本机 5037 端口上有一个 **root 权限**的 adb server（pid 可变，父进程 launchd，
#    自 2026-10-04 起一直挂着），任何 `adb` 命令连上它都会永久卡住，
#    而我们以普通用户身份 kill 不掉（Operation not permitted）。
#    改用 5038 端口另起一个属于当前用户的 server，adb / flutter 都会跟随此变量。
#    彻底修复：`sudo kill -9 <那个 adb 进程>`，然后删掉本行即可回到默认 5037。
export ANDROID_ADB_SERVER_PORT=5038

# ---- JDK ----
# ⚠️ brew 的 openjdk@17 是 keg-only，不在 PATH 上，直接跑 gradlew 会报
#    "Unable to locate a Java Runtime"。必须显式导出 JAVA_HOME。
# 注：这个 JDK 在内置盘（304M）。brew 管理的包不便搬迁，体积可接受，暂留。
export JAVA_HOME="/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home"

# ---- 各类缓存重定向到外置盘 ----
export PUB_CACHE="$FR_EXT/dev-cache/pub-cache"
export GRADLE_USER_HOME="$FR_EXT/dev-cache/gradle-home"
# CocoaPods 的缓存/specs 目录（CDN 缓存可达数百 MB）。
# ⚠️ 变量名必须是 CP_HOME_DIR —— COCOAPODS_HOME 不是 CocoaPods 识别的变量，设了也没用。
export CP_HOME_DIR="$FR_EXT/dev-cache/cocoapods"

# ---- PATH ----
export PATH="$JAVA_HOME/bin:$FR_EXT/flutter/bin:$DEVELOPER_DIR/usr/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"

echo "✅ 外置盘开发环境已接线"
echo "   Flutter      : $(command -v flutter || echo '未找到')"
echo "   DEVELOPER_DIR: $DEVELOPER_DIR"
echo "   ANDROID_HOME : $ANDROID_HOME"
echo "   JAVA_HOME    : $JAVA_HOME"
echo "   PUB_CACHE    : $PUB_CACHE"

# ---- build/ 重定向到外置盘 ----
# Flutter 没有 --build-dir 参数，工程在内置盘时 build/ 一次构建就占 1~2G。
# 这里把它做成指向外置盘的符号链接。
# ⚠️ `flutter clean` 会删掉这个链接本身，之后构建会在内置盘重建真实目录，
#    所以 clean 之后要再跑一次 repair_build_link。
# 注意：本函数要求在**工程根目录**执行（sourced 脚本里 $0 是 shell 而非脚本路径，不可用）。
repair_build_link() {
  if [ ! -f "pubspec.yaml" ]; then
    echo "⚠️  请在工程根目录执行 repair_build_link（当前目录：$PWD）" >&2
    return 1
  fi
  _root="$PWD"
  _target="$FR_EXT/dev-cache/build/$(basename "$_root")"
  if [ -L "$_root/build" ]; then
    echo "✅ build/ 已是符号链接 → $(readlink "$_root/build")"
    return 0
  fi
  if [ -d "$_root/build" ]; then
    echo "⚠️  build/ 是真实目录（正在占内置盘），改用符号链接…"
    rm -rf "$_root/build"
  fi
  mkdir -p "$_target"
  ln -s "$_target" "$_root/build"
  echo "✅ build/ 已重定向 → $_target"
}

# 若当前就在工程根目录且 build/ 是被 clean 掉后重建的真实目录，自动修一次
if [ -f "pubspec.yaml" ] && [ -d "build" ] && [ ! -L "build" ]; then
  repair_build_link
fi
