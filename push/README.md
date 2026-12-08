# 晴屿天气 · 自建预警推送
iPhone 1.2 首页使用 Core Location，仅申请「使用 App 期间」权限。允许后使用约 1 公里粒度坐标查询天气；拒绝、定位超时或失败时，可查看手动城市。当前位置不会写进本地偏好，也不会发给下面的推送服务。WidgetKit 继续使用各组件中单独选定的城市。切换到华风爱科后，首页会显示接口返回的有效预警。
## 安装与配置 APNs
1. 需要拥有 Push Notifications 能力的 Apple 开发者团队和显式 App ID。在 Apple Developer Portal 给主 App 的 Bundle ID 启用 Push Notifications，创建对该 topic 有效的 APNs .p8 Key，并重新生成含 `aps-environment` 的 provisioning profile。Widget 不需要推送 entitlement，仍须随主 App 签名。
2. 用 Xcode 签名时可为主 App 添加 Push Notifications capability，或设置主 target 的 `QINGYU_PUSH_ENTITLEMENTS=Qingyu/APNs.entitlements` 和 `QINGYU_APNS_ENVIRONMENT=development`（开发）或 `production`（发布）。必须和签名配置中的 entitlement 一致。仓库 CI 产物是未签名 IPA，单纯侧载不保证 APNs 可用。
3. 在自己控制的主机上运行 Node.js 24 LTS，配置以下环境变量。密钥通过主机的专用秘密存储或权限 0600 的环境文件注入，不应提交到 Git，也不要放进 iOS 工程。
   - `WEATHERCN_API_KEY`：有预警 API 权限的服务端密钥。
   - `APNS_P8_PATH`、`APNS_TEAM_ID`、`APNS_KEY_ID`：密钥文件绝对路径、团队 ID、密钥 ID。
   - `APNS_TOPIC`：主 App 实际签名的 Bundle ID（默认项目是 `com.dreamjiaozi.qingyu`）。`APNS_ENV` 是 `sandbox`（开发）或 `production`（发布）。
   - `DATABASE_PATH`：私有存储目录中的 SQLite 文件绝对路径；不要公开或同步该文件。
   - `ENROLLMENT_KEYS_JSON`：每台设备一个独立口令，例如 `{"iphone":"<openssl rand -hex 32 的输出>"}`。
4. 使用普通非 root 用户和私有存储启动 `node push/server.mjs`。默认只监听回环地址 `127.0.0.1:8787`，通过 Caddy 或等效反代终止 TLS，仅暴露 `/v1/subscription`，限制请求频率；勿记录鉴权头或请求体。请只运行一个实例，避免重复轮询。
5. 在 App 中切到华风爱科，打开要订阅的城市天气，进入「设置 → 预警推送」，填自己的 HTTPS 服务地址和这台设备的订阅口令。待界面显示服务器已确认，再用已签名的真机包验证 APNs。想换订阅地区，先在 App 里退订再选新地区。
## 范围
服务端只保存 APNs 设备令牌、华风爱科地区代码及发送去重记录，不接收 GPS。它针对订阅地区每 15 分钟检查橙色／红色气象预警；最多四个地区，每天最多约 384 次服务端预警查询（App 的查询另计）。支持订阅和退订；离线、额度耗尽或推送配置异常时可能延迟或漏报，不替代当地官方预警。30 天未打开 App 续订后，服务器自动清除旧订阅。
## 文档
[华风爱科天气预警接口](https://platform.weathercn.com/doc/api/weather-alert.html) · [Apple 配置 APNs 服务端](https://developer.apple.com/documentation/usernotifications/setting-up-a-remote-notification-server) · [Apple 注册 APNs 令牌](https://developer.apple.com/documentation/usernotifications/registering-your-app-with-apns)
