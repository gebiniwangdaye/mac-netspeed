import Cocoa
import Darwin

// NetSpeed — 极简 macOS 菜单栏实时网速显示
// 无第三方依赖，纯 AppKit + getifaddrs 系统调用

final class NetSpeedApp: NSObject, NSApplicationDelegate {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var timer: Timer?
    var lastIn: UInt64 = 0
    var lastOut: UInt64 = 0
    var lastTime: CFTimeInterval = 0
    var primed = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 菜单：显示总量 + 退出
        let menu = NSMenu()
        let title = NSMenuItem(title: "NetSpeed", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "退出", action: #selector(quit), keyEquivalent: "q"))
        statusItem.menu = menu

        if let button = statusItem.button {
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            button.title = "… 测速中"
        }

        // 每秒刷新
        let t = Timer(timeInterval: 1.0, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    @objc func quit() { NSApp.terminate(nil) }

    // 读取所有物理网卡累计收发字节（排除 lo0 回环、utun/awdl 等虚拟口保留网卡流量）
    func readBytes() -> (inB: UInt64, outB: UInt64) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return (0, 0) }
        defer { freeifaddrs(ifaddr) }

        var totalIn: UInt64 = 0
        var totalOut: UInt64 = 0
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            let ifa = cur.pointee
            let name = String(cString: ifa.ifa_name)
            let family = ifa.ifa_addr?.pointee.sa_family
            if family == UInt8(AF_LINK), name != "lo0" {
                if let data = ifa.ifa_data?.assumingMemoryBound(to: if_data.self) {
                    totalIn += UInt64(data.pointee.ifi_ibytes)
                    totalOut += UInt64(data.pointee.ifi_obytes)
                }
            }
            ptr = ifa.ifa_next
        }
        return (totalIn, totalOut)
    }

    @objc func tick() {
        let now = CACurrentMediaTime()
        let (inB, outB) = readBytes()

        if !primed {
            lastIn = inB; lastOut = outB; lastTime = now; primed = true
            return
        }

        let dt = max(now - lastTime, 0.001)
        // 处理计数器回绕/重置
        let dIn = inB >= lastIn ? Double(inB - lastIn) : 0
        let dOut = outB >= lastOut ? Double(outB - lastOut) : 0
        let downRate = dIn / dt   // bytes/s
        let upRate = dOut / dt

        lastIn = inB; lastOut = outB; lastTime = now

        let text = "↓\(fmt(downRate))  ↑\(fmt(upRate))"
        DispatchQueue.main.async {
            self.statusItem.button?.title = text
        }
    }

    // 人类可读速率：B/s → KB/s → MB/s
    func fmt(_ bps: Double) -> String {
        if bps >= 1024 * 1024 {
            return String(format: "%.1fM", bps / (1024 * 1024))
        } else if bps >= 1024 {
            return String(format: "%.0fK", bps / 1024)
        } else {
            return String(format: "%.0fB", bps)
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory) // 无 Dock 图标，仅菜单栏
let delegate = NetSpeedApp()
app.delegate = delegate
app.run()
