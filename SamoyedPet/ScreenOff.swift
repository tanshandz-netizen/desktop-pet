// 关屏继续跑：把所有显示器（内置 + 外接）关成黑屏，但不让 Mac 睡着，
// 所以后台的任务/编译/脚本照常进行。动一下鼠标或按任意键就亮屏，亮屏后自动恢复正常的休眠策略。

import AppKit
import IOKit.pwr_mgt

final class ScreenOffMode {
    static let shared = ScreenOffMode()
    private var assertion: IOPMAssertionID = 0
    private var holding = false
    private var wakeObserver: NSObjectProtocol?
    private var safetyTimer: Timer?

    var isActive: Bool { holding }

    /// 先拿“别让系统睡”的断言，再让显示器进入睡眠。
    func start() {
        guard !holding else { sleepDisplays(); return }
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "SamoyedPet：屏幕已关闭，任务继续运行" as CFString,
            &assertion)
        guard result == kIOReturnSuccess else { NSLog("SamoyedPet: 无法保持系统唤醒 (\(result))"); return }
        holding = true

        // 屏幕被叫醒（动鼠标/按键）→ 结束这次“关屏模式”
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.stop()
        }
        // 兜底：最多保持 12 小时，避免意外一直不睡
        safetyTimer = Timer.scheduledTimer(withTimeInterval: 12 * 3600, repeats: false) { [weak self] _ in self?.stop() }
        // 给自己一点时间再关屏，避免“点击”这一下立刻把屏幕叫醒
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.sleepDisplays() }
    }

    func stop() {
        guard holding else { return }
        IOPMAssertionRelease(assertion)
        holding = false
        safetyTimer?.invalidate(); safetyTimer = nil
        if let o = wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(o); wakeObserver = nil }
    }

    private func sleepDisplays() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["displaysleepnow"]
        do { try p.run() } catch { NSLog("SamoyedPet: pmset 失败 \(error)"); stop() }
    }
}

// MARK: - 假黑屏：不让显示器真睡，所以不会锁屏

/// 在每块显示器上盖一层全黑窗口（鼠标点击能穿透），同时不让显示器/系统睡眠。
/// 因为显示器没有真的休眠，Mac 不会锁定，靠“操作屏幕”的程序（如 Muse 操控 T3）还能继续工作。
final class BlackoutMode {
    static let shared = BlackoutMode()
    static let overlayLevel = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue)
    static let aboveOverlayLevel = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)

    private var windows: [NSWindow] = []
    private var assertions: [IOPMAssertionID] = []
    private var screenObserver: NSObjectProtocol?
    private var safetyTimer: Timer?
    var onChange: ((Bool) -> Void)?

    var isActive: Bool { !windows.isEmpty }

    func start() {
        guard !isActive else { return }
        for type in [kIOPMAssertionTypePreventUserIdleDisplaySleep, kIOPMAssertionTypePreventUserIdleSystemSleep] {
            var id: IOPMAssertionID = 0
            if IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                           "SamoyedPet：黑屏模式，任务继续运行" as CFString, &id) == kIOReturnSuccess {
                assertions.append(id)
            }
        }
        buildWindows()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.buildWindows()
        }
        safetyTimer = Timer.scheduledTimer(withTimeInterval: 12 * 3600, repeats: false) { [weak self] _ in self?.stop() }
        onChange?(true)
    }

    func stop() {
        guard isActive else { return }
        let old = windows
        windows = []
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            old.forEach { $0.animator().alphaValue = 0 }
        }, completionHandler: { old.forEach { $0.orderOut(nil) } })
        assertions.forEach { IOPMAssertionRelease($0) }
        assertions = []
        safetyTimer?.invalidate(); safetyTimer = nil
        if let o = screenObserver { NotificationCenter.default.removeObserver(o); screenObserver = nil }
        onChange?(false)
    }

    private func buildWindows() {
        windows.forEach { $0.orderOut(nil) }
        windows = NSScreen.screens.map { screen in
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false, screen: screen)
            w.isReleasedWhenClosed = false
            w.backgroundColor = .black
            w.isOpaque = true
            w.hasShadow = false
            w.level = Self.overlayLevel
            w.ignoresMouseEvents = true                 // 点击穿透：Muse 的鼠标操作照样能点到下面的窗口
            w.sharingType = .none                       // 尽量不出现在截图/共享里（系统是否遵守需实测）
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            w.setFrame(screen.frame, display: true)
            w.alphaValue = 0
            w.orderFrontRegardless()
            w.animator().alphaValue = 1
            return w
        }
    }
}
