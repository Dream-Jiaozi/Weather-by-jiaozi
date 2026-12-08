# 晴屿天气 · iOS

原生 SwiftUI 版，最低 iOS 17。使用 Xcode 26 或更新版本构建后，iOS 26 及以上使用系统 Liquid Glass 导航控件与刷新按钮；旧系统使用普通材质。默认西宁，支持城市搜索、天气实况、体感、湿度、风速和逐日预报。不申请定位权限。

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

此版本未在 macOS/Xcode 或 iPhone 上编译、运行或签名验证。
