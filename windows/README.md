# 晴屿天气 · Windows
Windows 10 2004 或更新版本、Windows 11，x64。完整解压 ZIP 后打开 `Qingyu.exe`，不要单独拖出 EXE；同目录含应用运行所需文件。此包未做 Authenticode 签名。
- 左上角搜索城市，右上角「更多」内有刷新和数据源。天气与城市保留 WinUI 3 页签。天气页触屏下拉可刷新；鼠标在页首按住天气卡片向下拖动松开，或按 F5。
- 默认无需密钥即可查询中国城市。支持 Open-Meteo 实况和七日预报，及华风爱科实况、五日预报和 App 内气象预警。华风爱科密钥加密保存到当前 Windows 账户。未启用后台预警推送。
- 在「城市」点击「使用当前位置」才请求 Windows 位置。只将四舍五入到小数点后两位的坐标发给选定的天气服务，不在后台定位。下次打开会优先尝试定位；手动选择城市可切回手动模式。无权限时可直接搜索城市。
- 构建：使用 .NET 8、Windows SDK 10.0.19041 或更新，运行 `dotnet publish windows/Qingyu.csproj -c Release -r win-x64 -p:Platform=x64 -o out`。
