import AppKit
import ApplicationServices
import OSLog

struct MuseActivity: Equatable {
    enum Kind: Equatable {
        case working, screen, read, write, updated, waiting

        var symbol: String {
            switch self {
            case .working: return "keyboard"
            case .screen: return "viewfinder"
            case .read: return "doc.text.magnifyingglass"
            case .write: return "square.and.pencil"
            case .updated: return "checkmark.circle.fill"
            case .waiting: return "pause.circle"
            }
        }

        var color: NSColor {
            switch self {
            case .working: return Pal.brown
            case .screen: return NSColor(hex: 0x2D6094)
            case .read: return NSColor(hex: 0x61538F)
            case .write: return NSColor(hex: 0xA15C24)
            case .updated: return NSColor(hex: 0x346D55)
            case .waiting: return Pal.brown
            }
        }
    }

    let label: String
    let kind: Kind

    static func parse(_ summary: String) -> (state: PetState, activity: MuseActivity?)? {
        let summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !summary.isEmpty else { return nil }
        let label = summary.lowercased().hasPrefix("muse ") ? String(summary.dropFirst(5)) : summary
        let text = label.lowercased()
        switch text {
        case "已连接", "connected", "is connected", "空闲", "待机", "idle":
            return (.idle, nil)
        case "离线", "未连接", "已断开连接", "offline", "disconnected", "not connected":
            return nil
        default:
            break
        }

        func includes(_ terms: [String]) -> Bool { terms.contains(where: text.contains) }
        let kind: Kind
        let state: PetState
        if includes(["等待确认", "等待批准", "waiting for approval", "waiting for confirmation"]) {
            (state, kind) = (.waiting, .waiting)
        } else if includes(["已更新", "已写入", "已保存", "updated", "files saved"]) {
            (state, kind) = (.running, .updated)
        } else if includes(["写入", "写文件", "更新文件", "编辑文件", "保存文件", "write file", "writing", "editing file"]) {
            (state, kind) = (.running, .write)
        } else if includes(["屏幕", "截图", "已点击", "控制电脑", "操作电脑", "screen", "clicked", "computer control"]) {
            (state, kind) = (.running, .screen)
        } else if includes(["文件", "read file", "reading", "opened file"]) {
            (state, kind) = (.running, .read)
        } else {
            (state, kind) = (.running, .working)
        }
        return (state, MuseActivity(label: label, kind: kind))
    }
}

/// Reads the status beside the Muse avatar in the Mac app's accessibility tree.
struct MuseStatus {
    static let preference = "followMuseStatus"
    private static let avatars: Set<String> = ["Muse虚拟形象", "Muse avatar"]
    private static let avatarOptions: Set<String> = ["虚拟形象选项", "Avatar options"]
    private static let messageRegions: Set<String> = ["聊天消息", "Chat messages"]

    private static let logger = Logger(subsystem: "com.muse.samoyedpet", category: "MuseStatus")
    private var lastStatus: PetStatus?
    private var lastAvailability: String?

    mutating func poll() -> PetStatus? {
        guard UserDefaults.standard.bool(forKey: Self.preference) else {
            return unavailable("disabled")
        }
        guard AXIsProcessTrusted() else { return unavailable("permission required") }
        guard let muse = NSRunningApplication.runningApplications(withBundleIdentifier: "com.meta.endo").first else {
            return unavailable("Muse closed")
        }
        guard let detail = Self.sidebarStatus(in: muse.processIdentifier),
              let status = status(for: detail) else {
            return unavailable("sidebar status unavailable")
        }
        return status
    }

    mutating func status(for detail: String, at time: Date = Date()) -> PetStatus? {
        guard let result = MuseActivity.parse(detail) else { return nil }
        reportAvailability(result.state.rawValue)

        var activity = result.activity
        if result.state == .idle, let previous = lastStatus, previous.activity?.kind == .updated {
            // Leave a file update visible for a moment when Muse returns to idle.
            let idleSince = previous.state == .idle ? (previous.lastActivity ?? time) : time
            if time.timeIntervalSince(idleSince) < 4 { activity = previous.activity }
        }
        if let lastStatus, lastStatus.state == result.state, lastStatus.detail == detail,
           lastStatus.activity == activity {
            return lastStatus
        }
        let status = PetStatus(task: "Muse", state: result.state, detail: detail,
                               lastActivity: time, isSample: false, activity: activity)
        lastStatus = status
        return status
    }

    private mutating func unavailable(_ reason: String) -> PetStatus? {
        reportAvailability(reason)
        lastStatus = nil
        return nil
    }

    private mutating func reportAvailability(_ availability: String) {
        guard availability != lastAvailability else { return }
        lastAvailability = availability
        Self.logger.notice("Follow Muse: \(availability, privacy: .public)")
    }

    private static func sidebarStatus(in pid: pid_t) -> String? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        let windows: [AXUIElement] = attribute(app, kAXWindowsAttribute) ?? []
        for window in windows {
            if let status = sidebarStatus(in: window) { return status }
        }
        return nil
    }

    private static func sidebarStatus(in window: AXUIElement) -> String? {
        var remaining = [window]
        var foundAvatar = false
        var foundOptions = false
        var foundLiveRegion = false
        var elementsAfterAvatar = 0
        var statusParts: [String] = []
        let deadline = ProcessInfo.processInfo.systemUptime + 0.45
        for _ in 0..<400 {
            guard ProcessInfo.processInfo.systemUptime < deadline,
                  let element = remaining.popLast() else { break }
            let role: String? = attribute(element, kAXRoleAttribute)
            let name: String = attribute(element, kAXDescriptionAttribute) ?? ""
            let title: String = attribute(element, kAXTitleAttribute) ?? ""
            if messageRegions.contains(name) || messageRegions.contains(title) { continue }

            if role == kAXImageRole, avatars.contains(name) || avatars.contains(title) {
                foundAvatar = true
                foundOptions = false
                if !statusParts.isEmpty { break }
                foundLiveRegion = false
                elementsAfterAvatar = 0
            } else if foundAvatar {
                elementsAfterAvatar += 1
                if elementsAfterAvatar > 24 || role == kAXCheckBoxRole {
                    if !statusParts.isEmpty { break }
                    foundAvatar = false
                } else if avatarOptions.contains(name) || avatarOptions.contains(title) {
                    foundOptions = true
                } else if foundOptions {
                    if let live: String = attribute(element, "AXARIALive"), live == "polite" {
                        foundLiveRegion = true
                    }
                    // WebKit exposes the name and status as separate text nodes
                    // near the live region, though VoiceOver reads one sentence.
                    if foundLiveRegion, role == kAXStaticTextRole,
                       let value: String = attribute(element, kAXValueAttribute),
                       !value.isEmpty, value.caseInsensitiveCompare("Muse") != .orderedSame {
                        statusParts.append(value)
                    }
                }
            }
            let children: [AXUIElement] = attribute(element, kAXChildrenAttribute) ?? []
            remaining.append(contentsOf: children.reversed())
        }
        guard !statusParts.isEmpty else { return nil }
        return statusParts.joined(separator: statusParts.contains { $0.range(of: #"\p{Han}"#, options: .regularExpression) != nil } ? "" : " ")
    }

    private static func attribute<T>(_ element: AXUIElement, _ key: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else {
            return nil
        }
        return value as? T
    }
}
