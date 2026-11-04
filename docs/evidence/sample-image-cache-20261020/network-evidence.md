# 样片加载网络只读核验

用户澄清：冷启动先加载一会后能够显示，不是图片一直失败。

## Mac HTTPS GET

从静态及收录各选真实封面和两张详情，全部 HTTP 200、image/jpeg、JPEG文件头有效。未保存图片文件。

| 来源 | 角色 | 状态 | 下载字节 | 首数据秒 | 总秒 |
|---|---|---:|---:|---:|---:|
| recipes.json | cover | 200 | 67265 | 0.2859 | 0.3072 |
| recipes.json | detail1 | 200 | 58855 | 0.6688 | 0.6801 |
| recipes.json | detail2 | 200 | 50735 | 0.8595 | 0.9003 |
| curated-recipes.json | cover | 200 | 764723 | 0.2493 | 0.4295 |
| curated-recipes.json | detail1 | 200 | 500591 | 0.2389 | 0.3604 |
| curated-recipes.json | detail2 | 200 | 532017 | 0.322 | 0.445 |

两张封面绕过Mac代理再做直连，仍为HTTP 200：静态0.3312秒，收录0.7300秒。

## Android只读状态

- adb设备在线，应用进程存在，应用UID10484。
- Wi-Fi处于已验证联网状态。
- 应用近期图像、HTTP、Socket、TLS错误筛选无命中。
- 未操作界面、解锁、切换网络、安装软件或更改代理；手机图片HTTP未直接测量。

结论：选取的图片URL及Mac下载通路有效，当前证据不支持持续HTTP失败；冷启动重复等待应结合应用缓存生命周期和加载状态实现判断。

完整URL、HTTP头部摘要与耗时见 `mac-image-http.json`，脱敏手机状态见 `android-network-summary.json`。
