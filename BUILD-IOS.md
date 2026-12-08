# 晴屿天气 · iOS

原生 SwiftUI 版，最低 iOS 17。使用 Xcode 26 或更新版本构建后，iOS 26 及以上使用系统 Liquid Glass 导航控件与刷新按钮；旧系统使用普通材质。支持当前位置和手动搜城市、天气实况、体感、湿度、风速和逐日预报。仅申请使用 App 期间的定位权限。

## 天气数据

- 主 App 常规天气默认中国天气（华风爱科），可随时切换免 Key 的 Open-Meteo。Open-Meteo 免费端点用于个人非商业用途；地点搜索数据来自 GeoNames。
- 「数据源 → 华风爱科」填写标准能力 OpenAPI Key，当天实况和五日预报。无需 Secret。只向 `https://openapi.weathercn.com` 发送 Key，并保存在 iOS 本机钥匙串。不要把 Key 写入源码、仓库、Actions 或聊天。
- 和风天气负责 AQI CN 和气象预警。配置控制台 API Host 与 Key，按城市分别缓存 60 分钟与 5 分钟；预警保留发布机构、原文与归属。日出日落、月相由本机估算。
- [和风天气预警文档](https://dev.qweather.com/en/docs/api/warning/weather-alert/) · [华风爱科文档](https://platform.weathercn.com/doc/api/) · [Open-Meteo 文档](https://open-meteo.com/en/docs)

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


## iOS 1.3.2 小组件手动设置
1. 保留并签名安装包内的 `QingyuWidget.appex`。组件独立配置，不要求主 App 和小组件共享钥匙串，也不会默认选择城市。升级后如旧组件不显示新设置，移除后重新添加。
2. 主屏或锁屏编辑模式下，点开小组件的设置，搜索并选择地区、数据源。Open-Meteo 不需要密钥。搜不到时也可在地区搜索中输入「名称 纬度,经度」，坐标用 WGS84。
3. 选华风爱科后，点小组件上的提示，在 App 内确认配对号，复制加密的组件授权码。再编辑小组件，把授权码粘贴到「华风爱科授权码（选填）」。不要粘贴原始 API Key。
4. 授权码由设备本机生成，只能由这个安装的小组件解开；iOS 配置存的是密文，App 的原始 Key 仍在私有钥匙串内。换证书或重装后如果授权码无法解开，重新从小组件授权即可。

## 通知与预警
在首页「更多 → 通知与预警」可开启本地预警，并发送测试通知。测试默认延迟 5 秒，页面显示倒计时；不用 APNs 签名。和风天气转发的橙色和红色预警仅在打开或刷新 App 取得数据后生成本地提醒，并做去重；App 关闭后不保证后台查询。既有自建远程 APNs 服务是旧版独立渠道，不会自动续订，可在设置中退订。
