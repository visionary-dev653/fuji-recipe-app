/// 配方示例图的云端地址。
///
/// ## 为什么可以直接 HTTP 取
///
/// 图片在微信云存储里。小程序用 `wx.cloud` 取临时 URL，APP 没有这套 SDK ——
/// 但实测**云存储桶对匿名 HTTPS 是公开可读的**：
///
/// ```
/// https://636c-cloud1-d1g3mj6q6bd253e50-1475692987.tcb.qcloud.la/<路径>
/// → HTTP 200 · 有效 JPEG
/// ```
///
/// 所以 APP 用 `Image.network` 直接取即可，**无需打包图片二进制**
/// （960 张共 52MB，进包体不划算），也不必配密钥。
///
/// 另一条路 `cloud://<envId>.<bucket>/<路径>` 是微信内部协议，Flutter 用不了 ——
/// `library_view.dart` 里的 `buildImageUrl()` 生成的就是那个，只适合小程序。
/// 本文件是它在 APP 侧的替代。
library;

/// 云存储桶（来自小程序 `config/env.js` 的 `CLOUD_BUCKET`）。
const String cloudBucket = '636c-cloud1-d1g3mj6q6bd253e50-1475692987';

/// 云存储 HTTP 网关主机。
///
/// ⚠️ 注意与 `cos.<region>.myqcloud.com` 区分：后者**返回 403**（实测），
/// 前者才是对匿名可读的网关。
const String cloudImageHost = '$cloudBucket.tcb.qcloud.la';

/// 相对路径 → 可直取的 HTTPS 地址。
///
/// 路径里可能含空格（分类名如 `Bayer Recipes`）与非 ASCII 字符，
/// 交给 [Uri] 编码，不要手工拼字符串。
String cloudImageUrl(String rel) {
  if (rel.isEmpty) return '';
  // 已经是完整 URL 就直接用（便于测试与将来换 CDN）
  if (rel.startsWith('http://') || rel.startsWith('https://')) return rel;
  return Uri.https(cloudImageHost, rel).toString();
}

/// 相对路径 → 微信小程序用的 `cloud://` 文件 ID。
///
/// 保留它是为了与源实现的 [buildImageUrl] 语义对照，**APP 侧不要用它取图**。
String wechatCloudFileId(String rel, {String? envId, String? bucket}) {
  if (rel.isEmpty) return '';
  return 'cloud://${envId ?? ''}.${bucket ?? cloudBucket}/$rel';
}
