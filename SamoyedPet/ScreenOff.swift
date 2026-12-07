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
