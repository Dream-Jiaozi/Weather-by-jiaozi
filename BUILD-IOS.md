# 晴屿天气 · iOS

原生 SwiftUI 版，最低 iOS 17。使用 Xcode 26 或更新版本构建后，iOS 26 及以上使用系统 Liquid Glass 导航控件与刷新按钮；旧系统使用普通材质。支持当前位置和手动搜城市、天气实况、体感、湿度、风速和逐日预报。仅申请使用 App 期间的定位权限。

## 天气数据

- 默认 Open-Meteo，免 Key，七日预报。免费端点用于个人非商业用途；地点搜索数据来自 GeoNames。
- 「数据源 → 华风爱科」填写标准能力 OpenAPI Key，当天实况和五日预报。无需 Secret。只向 `https://openapi.weathercn.com` 发送 Key，并保存在 iOS 本机钥匙串。不要把 Key 写入源码、仓库、Actions 或聊天。
- [华风爱科文档](https://platform.weathercn.com/doc/api/) · [Open-Meteo 文档](https://open-meteo.com/en/docs)

## 有 Mac：运行或打包

打开 `Qingyu.xcodeproj`。在 Signing & Capabilities 选自己的 Team，连接 iPhone 后选该设备并 Run。若 Bundle ID 冲突，在签名设置中换成自己的 ID。具备对应发行权限时，也可 Product → Archive 后按 Xcode 的发行流程导出已签名 IPA。

只想要未签名 IPA，运行：

```bash
bash tools/build-unsigned-ipa.sh
```

输出 `dist/Qingyu-unsigned.ipa`。未签名文件不能直接点开安装。

## 没有 Mac：用自己的 GitHub Actions 生成未签名 IPA

1. 把这个目录的内容放进自己的 GitHub 仓库根目录，可以用私有仓库。别漏掉隐藏的 `.github` 文件夹。
2. 打开 Actions → Build unsigned iPhone IPA → Run workflow。私有仓库的 macOS 构建可能计入账号额度，先检查自己的 Actions 配额。
3. 成功后下载 Artifacts → Qingyu-unsigned-ipa，解压得到 `Qingyu-unsigned.ipa`。按你自己的方式在本地签名安装；不需要向此项目提交 Apple 登录或证书。


## iOS 1.4 小组件同步
- 桌面和锁屏组件跟随 App 当前城市及数据源。打开 App、定位或选城市后会请求 WidgetKit 刷新；具体更新时间由 iOS 调度。没同步到选择时显示提示，不默认选择西宁。旧组件如果没有更新，删除后重新添加一次。
- App 和 `QingyuWidget.appex` 必须由同一个团队签名，并都包含钥匙串共享组 `<App ID Prefix>.com.dreamjiaozi.qingyu.widget-sync`。这个前缀以实际签名配置为准（通常是 Team ID），不要照抄别人的 ID。App 与组件都应保留自己的默认钥匙串组，并放在共享组前面，避免影响之前保存的配置。
- Xcode 的两个 target 已配置 `WidgetSync.entitlements`。使用自定义重签工具时，需要使用允许该共享组的签名和配置，不要删除扩展或剥掉 `keychain-access-groups`。不需要申请 App Groups。已有 APNs 能力的签名仍可使用 `Qingyu/APNs.entitlements`（同时包含共享组）。
- 城市和天气源只存于设备本机的共享钥匙串。华风爱科 Key 不会写入小组件时间线、普通文件或安装包，组件只在查询相应天气源时读取。
