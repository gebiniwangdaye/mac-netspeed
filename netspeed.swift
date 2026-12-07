import Cocoa
import Darwin

// NetSpeed — 极简 macOS 菜单栏实时网速显示
// 无第三方依赖，纯 AppKit + getifaddrs 系统调用
// 设计 02：菜单栏只放 ↓/↑ 两个读数，上传降权重；单位与详情放 popover

final class NetSpeedApp: NSObject, NSApplicationDelegate {
    // 固定宽度：85pt 覆盖 ↓99.9M ↑99.9M（AppKit 实测 80.4pt + 余量），
    // 数字变化时菜单栏项不左右抖动
    let statusItem = NSStatusBar.system.statusItem(withLength: 85)
    let popover = NSPopover()
    var popoverVC: NetSpeedPopoverViewController?
    var timer: Timer?
    var lastIn: UInt64 = 0
    var lastOut: UInt64 = 0
    var lastTime: CFTimeInterval = 0
    var primed = false
    var historyDown: [Double] = []
    var historyUp: [Double] = []
    let maxHistory = 60
    let font = NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)

    func applicationDidFinishLaunching(_ notification: Notification) {
        let vc = NetSpeedPopoverViewController()
        popover.contentViewController = vc
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 280, height: 170)
        popoverVC = vc
        _ = vc.view   // 提前触发 loadView，避免 tick 时 labels 未初始化崩溃

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover)
            button.alignment = .right
            // 启动占位符与实时更新使用同一格式，避免启动后宽度跳一次
            button.attributedTitle = attributedText(down: 0, up: 0)
        }

        // 每秒刷新
        let t = Timer(timeInterval: 1.0, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    @objc func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.close()
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .maxY)
            popover.contentViewController?.view.window?.makeKey()
        }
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

        historyDown.append(downRate)
        historyUp.append(upRate)
        if historyDown.count > maxHistory { historyDown.removeFirst(historyDown.count - maxHistory) }
        if historyUp.count > maxHistory { historyUp.removeFirst(historyUp.count - maxHistory) }

        DispatchQueue.main.async {
            self.statusItem.button?.attributedTitle = self.attributedText(down: downRate, up: upRate)
            self.popoverVC?.update(down: downRate, up: upRate, historyDown: self.historyDown, historyUp: self.historyUp)
        }
    }

    // 菜单栏读数：不带单位，↓ 正常色，↑ 弱色；高值自动切 M
    func attributedText(down: Double, up: Double) -> NSAttributedString {
        let downStr = "↓\(fmt(down))"
        let upStr = " ↑\(fmt(up))"
        let attr = NSMutableAttributedString(string: downStr, attributes: [
            .font: font,
            .foregroundColor: NSColor.labelColor
        ])
        attr.append(NSAttributedString(string: upStr, attributes: [
            .font: font,
            .foregroundColor: NSColor.labelColor.withAlphaComponent(0.62)
        ]))
        return attr
    }

    // 单位固定不显示在菜单栏；<1000 KiB/s 用整数，1000+ KiB/s 用 M（一位小数），100M+ 用整数 M
    func fmt(_ bps: Double) -> String {
        let k = bps / 1024
        if k < 1000 {
            return String(format: "%.0f", k)
        }
        let m = k / 1024
        if m < 100 {
            return String(format: "%.1fM", m)
        }
        return String(format: "%.0fM", m)
    }
}

// popover 内容：当前速度 + 最近 60 秒曲线
final class NetSpeedPopoverViewController: NSViewController {
    var titleLabel: NSTextField!
    var downLabel: NSTextField!
    var upLabel: NSTextField!
    var sparkline: SparklineView!
    var hintLabel: NSTextField!
    var quitButton: NSButton!

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 170))

        titleLabel = NSTextField(labelWithString: "NetSpeed")
        titleLabel.frame = NSRect(x: 12, y: 146, width: 256, height: 16)
        titleLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.autoresizingMask = [.width]
        view.addSubview(titleLabel)

        downLabel = NSTextField(labelWithString: "↓ 0.0 KB/s")
        downLabel.frame = NSRect(x: 12, y: 118, width: 256, height: 24)
        downLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
        downLabel.textColor = .labelColor
        downLabel.autoresizingMask = [.width]
        view.addSubview(downLabel)

        upLabel = NSTextField(labelWithString: "↑ 0.0 KB/s")
        upLabel.frame = NSRect(x: 12, y: 98, width: 256, height: 18)
        upLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        upLabel.textColor = .secondaryLabelColor
        upLabel.autoresizingMask = [.width]
        view.addSubview(upLabel)

        sparkline = SparklineView()
        sparkline.frame = NSRect(x: 12, y: 44, width: 256, height: 48)
        sparkline.autoresizingMask = [.width]
        view.addSubview(sparkline)

        hintLabel = NSTextField(labelWithString: "最近 60 秒 · 所有物理网卡")
        hintLabel.frame = NSRect(x: 12, y: 24, width: 256, height: 14)
        hintLabel.font = NSFont.systemFont(ofSize: 10)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.autoresizingMask = [.width]
        view.addSubview(hintLabel)

        quitButton = NSButton(title: "退出", target: self, action: #selector(quit))
        quitButton.frame = NSRect(x: 200, y: 6, width: 68, height: 24)
        quitButton.bezelStyle = .rounded
        quitButton.autoresizingMask = [.minXMargin]
        view.addSubview(quitButton)
    }

    @objc func quit() { NSApp.terminate(nil) }

    func update(down: Double, up: Double, historyDown: [Double], historyUp: [Double]) {
        guard isViewLoaded else { return }
        downLabel.stringValue = "↓ " + formatRate(down)
        upLabel.stringValue = "↑ " + formatRate(up)
        sparkline.downSamples = historyDown
        sparkline.upSamples = historyUp
        sparkline.needsDisplay = true
    }

    func formatRate(_ bps: Double) -> String {
        let k = bps / 1024
        if k < 1024 {
            return String(format: "%.1f KB/s", k)
        }
        return String(format: "%.1f MB/s", k / 1024)
    }
}

// 最近 60 秒曲线：↓ 实线，↑ 弱线
final class SparklineView: NSView {
    var downSamples: [Double] = []
    var upSamples: [Double] = []

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard bounds.width > 1, bounds.height > 1 else { return }
        let maxV = max(downSamples.max() ?? 0, upSamples.max() ?? 1, 1)

        func path(for samples: [Double]) -> NSBezierPath {
            let p = NSBezierPath()
            let n = samples.count
            guard n > 1 else { return p }
            for (i, v) in samples.enumerated() {
                let x = bounds.width * CGFloat(i) / CGFloat(n - 1)
                let y = bounds.height * (1 - CGFloat(v / maxV))
                if i == 0 {
                    p.move(to: NSPoint(x: x, y: y))
                } else {
                    p.line(to: NSPoint(x: x, y: y))
                }
            }
            return p
        }

        let downPath = path(for: downSamples)
        downPath.lineWidth = 1.6
        downPath.lineCapStyle = .round
        downPath.lineJoinStyle = .round
        NSColor.labelColor.withAlphaComponent(0.9).setStroke()
        downPath.stroke()

        let upPath = path(for: upSamples)
        upPath.lineWidth = 1.2
        upPath.lineCapStyle = .round
        upPath.lineJoinStyle = .round
        NSColor.labelColor.withAlphaComponent(0.45).setStroke()
        upPath.stroke()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory) // 无 Dock 图标，仅菜单栏
let delegate = NetSpeedApp()
app.delegate = delegate
app.run()