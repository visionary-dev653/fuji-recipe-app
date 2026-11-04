# 样片持久缓存核心验证

日期：2026-10-20。使用真实可写临时目录、JSON 元数据仓库、可控 FileService 和 Flutter 图片解码器；没有操作真机或请求外网。

## 实现与接口

新增 `lib/platform/sample_image_cache.dart`：

```dart
SampleImageCache.instance // CacheManager，全 App 唯一
SampleImageCache.namespace // recipe_samples_v1
SampleImageCache.create({Config? config}) // CacheManager，仅测试独立实例
```

生产配置使用 Baseflow `flutter_cache_manager 3.4.5`，JSON 元数据、30 天未使用保留期、最多 400 个缓存对象。原始 URL 是标准缓存键；解码尺寸由外层图片组件处理，不生成尺寸相关磁盘缓存。

没有实现自定义 HTTP 客户端、超时或重试协议。私有 CacheManager 子类仅在标准 `getFileStream` 返回 FileInfo 时打印来源，保持原有缓存优先、后台刷新和并发去重语义：

```text
[SAMPLE_CACHE] source=online host=sample.example
[SAMPLE_CACHE] source=cache host=sample.example
```

日志只含来源和主机，不含路径或查询参数。生产页面不要创建或 dispose 单例。测试使用 create 注入独立 Config（真实目录 + JsonCacheInfoRepository + FileService），等待返回文件或流结束后 `await manager.dispose()`，再删除测试目录。

## 测试证据

`core-red.log`：实现文件不存在时新增测试无法加载，明确缺少共享缓存入口。

`core-green.log`：最终 **7 项全部通过**：

1. 单例、JSON 元数据及配置验证，并实际写文件和 JSON。
2. 首次下载实际落盘，后续同 URL 从 Cache 返回；同时验证诊断日志不含路径或查询参数。
3. dispose 后全新管理器和 JSON 仓库重载；下载器主动抛断网异常，仍读取原文件，网络调用计数为 0。
4. 过期文件跨实例重载后先返回 Cache；后台网络的 Completer 尚未完成，缓存仍已可读。后台刷新失败后本地文件保留。
5. 真实 CachedNetworkImageProvider 配合 ResizeImage，8×8 与 16×16 两种解码尺寸并发解析；下载计数为 1，JSON 仓库只有原始 URL 的一条记录。
6. HTTP 503 不登记有效缓存，随后新实例可以重新下载。
7. 内容流中断不登记有效缓存，新实例不会把半张图片当作缓存。

`core-analyze.log`：两个新增文件静态检查 No issues found。

```sh
source dev-env.sh
flutter test test/sample_image_cache_test.dart --reporter expanded
dart analyze lib/platform/sample_image_cache.dart test/sample_image_cache_test.dart
```

此验证证明本地文件与索引跨管理器实例持续可用；实际 App 冷启动是否命中，由新进程的 source=cache 日志和页面图片共同验收。
