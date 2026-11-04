# 社区微信登录服务

这是 Android 移动应用微信登录的服务端代码。用户明确尚无移动应用 AppID，本轮只完成代码与离线验证，尚未部署或进行真实微信换码。

## 身份链路

1. APP `POST /auth/wechat/start` 获取公开 AppID、一次性 state（5 分钟）。
2. Android 官方 SDK 发起 `snsapi_userinfo` 授权，回调由 `WXEntryActivity` 接收。
3. 原生与 Dart 均核对 state，APP `POST /auth/wechat/login` 提交 code/state。
4. 服务端原子消费 state、拒绝重复 code，然后向微信官方 HTTPS 接口换取 openid。
5. 服务端以「移动 AppID＋openid」派生应用用户 ID；不采用客户端提交的 openid、昵称或作者 ID。
6. 返回应用自己的随机会话（7 天），数据库只保存会话哈希。微信令牌与 AppSecret 不返回 APP。
7. APP 用 Android Keystore AES-GCM 加密保存应用会话；重开后必须经 `/auth/me` 验证。退出时清本机密文并请求服务端撤销。

本轮不获取微信昵称/头像。`微信用户` 是明确的通用显示名，不冒充已读取用户资料。未实现跨 AppID、跨小程序的 UnionID 账号合并。

## 路由

| 方法 | 路径 | 请求 | 返回 |
|---|---|---|---|
| GET | `/health` | 无 | `configured`，不返回密钥 |
| POST | `/auth/wechat/start` | `{}` | `appId/state/expiresAt` |
| POST | `/auth/wechat/login` | `{state,code}` | `token/expiresAt/user` |
| GET | `/auth/me` | `Authorization: Bearer ...` | 当前用户与会话到期时间，不回传 token |
| POST | `/auth/logout` | `{}` 与 Bearer | 撤销当前会话 |

所有 POST 使用 JSON。错误格式 `{error:{code}}`；限 16 KiB 请求体。无认证、过期会话返回 401；缺微信配置返回 503。内部异常和服务商原始错误不返回客户端。

## CloudBase 接通条件

- HTTP 云函数监听 `9000`，使用 `scf_bootstrap` 启动 Node.js 20 运行时。
- 依赖固定为 `@cloudbase/js-sdk@3.10.3`，有 `package-lock.json`。使用当前官方 v3 SDK 避开旧 Node SDK 引入的已知漏洞依赖；本轮 `npm audit` 为 0。
- HTTP 函数需要显式配置服务端 CloudBase 凭据，不能假定有事件云函数的隐式凭据。
- 配置 `.env.example` 中四个环境变量。API Key 必须为仅在服务端使用、具备对应集合权限的凭据，不能打包进 APP。
- 建立 `community_auth_attempts`、`community_auth_codes`、`community_auth_sessions`。这些集合禁止普通客户端直接读写；APP 仅访问此受控服务。
- 数据库适配使用 CloudBase `runTransaction` 原子消费 state 和锁定 code；返回错误码时按失败处理。此适配已做错误分支测试，但真实云集合与权限、事务还未联调。
- 网关配置 HTTPS、合适的实例资源和入口限流。本代码的内存限流只作用于单实例/连接来源，不能代替网关分布式限流。
- 配置过期记录清理；应用每次仍严格检查到期时间，不依赖后台删除是否及时。
- 将服务发布路径配置为本服务根路由；如有网关前缀，转发时应剥离前缀。
- 最后将 APP 的 `COMMUNITY_API_BASE_URL` 设置为实际 HTTPS 根地址；APP 严格拒绝 HTTP、带用户名密码或带查询参数的基础地址。

部署、集合创建、凭据配置本轮均未执行；本地 HTTP 测试使用注入的假微信响应和内存存储，不能替代云端或真实微信授权验收。

## 本轮验证命令

从本目录执行 `npm test`。包括真实本地 HTTP 请求测试，以及独立的状态、会话、存储错误分支测试。

发布前的依赖安装方式为 `npm ci --ignore-scripts`；HTTP 云函数需携带运行依赖。本目录 `.gitignore` 排除 node_modules 和真实密钥配置，打包时应单独确认运行依赖存在。

## 资料

- 微信移动应用授权：https://developers.weixin.qq.com/doc/oplatform/Mobile_App/WeChat_Login/Development_Guide.html
- 微信 Android 接入：https://developers.weixin.qq.com/doc/oplatform/Mobile_App/Access_Guide/Android.html
- 官方 SDK Maven 元数据：https://repo.maven.apache.org/maven2/com/tencent/mm/opensdk/wechat-sdk-android/maven-metadata.xml
- CloudBase v3 初始化：https://docs.cloudbase.net/api-reference/webv3/initialization
- HTTP 云函数凭据：https://docs.cloudbase.net/cloud-function/resource-integration/cloudbase
