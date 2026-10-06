pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            // ⚠️ 必须显式用 UTF-8 读取。
            //    java.util.Properties.load(InputStream) 按 API 规范使用 ISO-8859-1 解码，
            //    而本机 Flutter SDK 在外置盘 `/Volumes/mac外置尿袋/flutter`（中文路径），
            //    用官方的 inputStream() 读出来是乱码 `macå¤ç½®å°¿è¢`，
            //    导致 includeBuild 找不到目录。详见 docs/环境搭建记录.md。
            file("local.properties").reader(Charsets.UTF_8).use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    // ⚠️ 把路径填进 extraProperties，使 FlutterAppPluginLoaderPlugin 跳过它内部
    //    同样按 ISO-8859-1 读取 local.properties 的代码
    //    （该插件在 flutterSdkPath 已有值时不读取，见其 apply() 首个 if）。
    extra["flutterSdkPath"] = flutterSdkPath

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        // ⚠️ 国内网络下 maven.google.com 不可达（实测超时），必须走镜像，见 docs/环境搭建记录.md
        // 镜像优先、官方兜底：镜像缺件时才回落到官方源
        maven { url = uri("https://maven.aliyun.com/repository/gradle-plugin") }
        maven { url = uri("https://maven.aliyun.com/repository/google") }
        maven { url = uri("https://maven.aliyun.com/repository/public") }
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.1.0" apply false
    id("org.jetbrains.kotlin.android") version "2.4.0" apply false
}

include(":app")
