# mac-netspeed

> ⚠️ **macOS only** — 依赖 AppKit 与 Darwin `getifaddrs`，不支持 Windows / Linux。

极简 macOS 菜单栏实时网速显示工具。纯 Swift + 系统 API，**零第三方依赖**，编译产物仅 ~80KB。

菜单栏效果：`↓14 ↑8`（每秒刷新，↓ 正常色 / ↑ 弱色，10pt 等宽字体，固定 85pt 占位不抖动；高值自动切 M，单位与详情放 popover）

## 特性

- 实时显示上下行网速（↓ 正常色 / ↑ 弱色，固定 85pt 占位，菜单栏不抖动；点击打开详情 popover）
- 无 Dock 图标（`LSUIElement`），只安静待在菜单栏
- 点击菜单栏图标打开详情（当前速度 + 最近 60 秒曲线），可退出
- 开机自启（LaunchAgent，KeepAlive 崩溃自动拉起）
- 极致轻量：CPU 均摊 ≈0%，内存约 15–35MB（几乎全是 AppKit/Swift 运行时固定开销）

## 安全性

从二进制层面可验证（`nm -u` / `otool -L`）：

- 未定义系统调用符号仅 `getifaddrs` / `freeifaddrs` —— 只读网卡累计字节计数器
- 无 `socket` / `connect` —— 不具备联网能力，不上报任何数据
- 无 `open` / `write` —— 不读写任何文件
- 依赖仅系统框架（AppKit / Foundation / CoreFoundation / QuartzCore），零第三方库

数据源与系统自带 `netstat -ib` 完全相同，不抓包、不监听流量内容。

## 安装

```bash
git clone https://github.com/gebiniwangdaye/mac-netspeed.git
cd mac-netspeed
bash scripts/install.sh
```

需要 Xcode Command Line Tools（提供 `swiftc`）：`xcode-select --install`

## 卸载

```bash
bash scripts/uninstall.sh
```

## 原理

每秒调用一次 `getifaddrs()` 遍历所有 `AF_LINK` 物理接口（排除 `lo0` 回环），
累加 `ifi_ibytes` / `ifi_obytes`，与上一秒差值即为实时速率。微秒级开销。

## License

MIT
