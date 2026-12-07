import AppKit
import ApplicationServices
import OSLog

struct MuseActivity: Equatable {
    enum Kind: Equatable {
        case working, screen, read, write, search, thinking, updated, waiting

        var symbol: String {
            switch self {
            case .working: return "keyboard"
            case .screen: return "viewfinder"
            case .read: return "doc.text.magnifyingglass"
            case .write: return "square.and.pencil"
            case .search: return "magnifyingglass"
            case .thinking: return "ellipsis.bubble"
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
            case .search: return NSColor(hex: 0x286B65)
            case .thinking: return NSColor(hex: 0x4D648A)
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
        } else if includes(["屏幕", "截图", "浏览器视图", "查看窗口", "已点击", "控制电脑", "操作电脑",
                            "screen", "window preview", "clicked", "computer control"]) {
            (state, kind) = (.running, .screen)
        } else if includes(["搜索", "检索", "查找", "查资料", "search", "look up", "lookup"]) {
            (state, kind) = (.running, .search)
        } else if includes(["思考", "推理", "分析", "thinking", "reasoning", "analyzing"]) {
            (state, kind) = (.running, .thinking)
        } else if includes(["文件", "read file", "reading", "opened file"]) {
            (state, kind) = (.running, .read)
        } else {
            (state, kind) = (.running, .working)
        }
        return (state, MuseActivity(label: label, kind: kind))
    }
}

struct MuseTasks: Equatable {
    var chatLabel: String?
    var isActivityVisible = false
    var titles: [String] = []
    var unnamedCount = 0
}

struct MuseComputerPreview {
    static let label = "查看电脑屏幕"
    var action: String?
}

/// Reads the avatar status and floating computer preview from Muse's accessibility tree.
struct MuseStatus {
    static let preference = "followMuseStatus"
    private static let avatars: Set<String> = ["Muse虚拟形象", "Muse avatar"]
    private static let avatarOptions: Set<String> = ["虚拟形象选项", "Avatar options"]
    private static let messageRegions: Set<String> = ["聊天消息", "Chat messages"]

    private static let logger = Logger(subsystem: "com.muse.samoyedpet", category: "MuseStatus")
    private var lastStatus: PetStatus?
    private var lastAvailability: String?

    mutating func poll(includeTasks: Bool = false) -> PetStatus? {
        guard UserDefaults.standard.bool(forKey: Self.preference) else {
            return unavailable("disabled")
        }
        guard AXIsProcessTrusted() else { return unavailable("permission required") }
        guard let muse = NSRunningApplication.runningApplications(withBundleIdentifier: "com.meta.endo").first else {
            return unavailable("Muse closed")
        }
        let app = AXUIElementCreateApplication(muse.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)
        let windows: [AXUIElement] = Self.attribute(app, kAXWindowsAttribute) ?? []
        let preview = windows.lazy.compactMap(Self.computerPreview).first
        for window in windows {
            guard let detail = Self.sidebarStatus(in: window),
                  var status = status(for: detail, preview: preview) else { continue }
            if includeTasks { status.museTasks = Self.tasks(in: window) }
            return status
        }
        if let preview { return status(for: nil, preview: preview) }
        return unavailable("sidebar status unavailable")
    }

    mutating func status(for sidebar: String?, preview: MuseComputerPreview? = nil, at time: Date = Date()) -> PetStatus? {
        let detail: String
        let result: (state: PetState, activity: MuseActivity?)
        if let preview {
            detail = preview.action ?? MuseComputerPreview.label
            result = (.running, MuseActivity(label: MuseComputerPreview.label, kind: .screen))
        } else {
            guard let sidebar, let parsed = MuseActivity.parse(sidebar) else { return nil }
            detail = sidebar
            result = parsed
        }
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

    private static func computerPreview(in window: AXUIElement) -> MuseComputerPreview? {
        guard attribute(window, kAXIdentifierAttribute) as String? == "cc-pip-panel",
              attribute(window, kAXMinimizedAttribute) as Bool? != true else { return nil }

        var remaining = [window]
        for _ in 0..<24 {
            guard let element = remaining.popLast() else { break }
            if attribute(element, kAXIdentifierAttribute) as String? == "cc-pip-action-label",
               let value: String = attribute(element, kAXValueAttribute) {
                let action = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if ["已停止", "停止", "stopped"].contains(action.lowercased()) { return nil }
                return MuseComputerPreview(action: action.isEmpty ? nil : action)
            }
            let children: [AXUIElement] = attribute(element, kAXChildrenAttribute) ?? []
            remaining.append(contentsOf: children.reversed())
        }
        return MuseComputerPreview()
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

    private static func tasks(in window: AXUIElement) -> MuseTasks {
        var tasks = MuseTasks()
        var remaining = [(window, false)]
        var navigationChat: String?
        var isSideChat = false
        var hasChatComposer = false
        let deadline = ProcessInfo.processInfo.systemUptime + 0.45

        for _ in 0..<450 {
            guard ProcessInfo.processInfo.systemUptime < deadline,
                  let (element, parentInChatNavigation) = remaining.popLast() else { break }
            let role: String = attribute(element, kAXRoleAttribute) ?? ""
            let title: String = attribute(element, kAXTitleAttribute) ?? ""
            let description: String = attribute(element, kAXDescriptionAttribute) ?? ""
            if messageRegions.contains(title) || messageRegions.contains(description) { continue }
            let inChatNavigation = parentInChatNavigation || [title, description].contains("旁聊") ||
                [title, description].contains("Side chats")

            if role == kAXCheckBoxRole, ["动态", "Activity"].contains(title) {
                let selected: NSNumber? = attribute(element, kAXValueAttribute)
                tasks.isActivityVisible = selected?.boolValue == true
            } else if role == kAXButtonRole {
                if ["返回主要聊天", "Back to main chat"].contains(title) {
                    isSideChat = true
                } else if let sideTitle = sideChatTitle(from: title) {
                    tasks.chatLabel = "旁聊 · " + sideTitle
                } else if isMainChatComposer(title) {
                    hasChatComposer = true
                } else if tasks.isActivityVisible, ["停止任务", "Stop task"].contains(title),
                          attribute(element, kAXEnabledAttribute) as Bool? != false {
                    if let task = activeTaskTitle(before: element) { tasks.titles.append(task) }
                    else { tasks.unnamedCount += 1 }
                } else if inChatNavigation, let classes: [String] = attribute(element, "AXDOMClassList"),
                          classes.contains("group/nav-row"), classes.contains("bg-fill-secondary-elevated/50"),
                          !title.isEmpty {
                    navigationChat = ["主聊天", "Main chat"].contains(title) ? "主聊" : "旁聊 · " + title
                }
            }
            let children: [AXUIElement] = attribute(element, kAXChildrenAttribute) ?? []
            remaining.append(contentsOf: children.reversed().map { ($0, inChatNavigation) })
        }

        if tasks.chatLabel == nil {
            if let navigationChat { tasks.chatLabel = navigationChat }
            else if isSideChat { tasks.chatLabel = "旁聊" }
            else if hasChatComposer { tasks.chatLabel = "主聊" }
        }
        return tasks
    }

    static func sideChatTitle(from title: String) -> String? {
        let prefixes = ["Message in ", "Encrypted message in "]
        let indicators = [" 附加文件", " Attach files", " Attach file"]
        for prefix in prefixes where title.hasPrefix(prefix) {
            let suffix = title.dropFirst(prefix.count)
            if let separator = indicators.compactMap({ suffix.range(of: $0) }).first {
                let name = suffix[..<separator.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { return name }
            }
        }
        return nil
    }

    private static func isMainChatComposer(_ title: String) -> Bool {
        ["消息 附加文件", "加密消息 附加文件", "Message 附加文件", "Encrypted message 附加文件",
         "Message Attach file", "Encrypted message Attach file"]
            .contains(where: title.hasPrefix)
    }

    private static func activeTaskTitle(before stop: AXUIElement) -> String? {
        guard let controls: AXUIElement = attribute(stop, kAXParentAttribute),
              let container: AXUIElement = attribute(controls, kAXParentAttribute),
              let siblings: [AXUIElement] = attribute(container, kAXChildrenAttribute),
              let index = siblings.firstIndex(where: { CFEqual($0, controls) }), index > 0 else { return nil }
        let row = siblings[index - 1]
        guard attribute(row, kAXRoleAttribute) as String? == kAXButtonRole else { return nil }
        if let range = parameterizedAttribute(row, "AXTextMarkerRangeForUIElement", row),
           let lines = parameterizedAttribute(row, "AXStringForTextMarkerRange", range) as? String,
           let title = taskTitle(from: lines) {
            return title
        }
        return nil
    }

    static func taskTitle(from lines: String) -> String? {
        for line in lines.components(separatedBy: .newlines) {
            let title = line.replacingOccurrences(of: "\u{FFFC}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty { return title }
        }
        return nil
    }

    private static func parameterizedAttribute(_ element: AXUIElement, _ key: String, _ parameter: CFTypeRef) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, key as CFString, parameter, &value) == .success else {
            return nil
        }
        return value
    }

    private static func attribute<T>(_ element: AXUIElement, _ key: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else {
            return nil
        }
        return value as? T
    }
}
