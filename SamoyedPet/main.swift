// SamoyedPet v2 — Muse 的桌面宠物（纯 AppKit + Core Animation，从头重写）
//
// 设计原则（吸取前五轮的教训）：
//  * 使用同一只萨摩耶的正面、侧坐、趴卧和看电脑的图像。
//    姿势和道具都用 Core Animation 播放，拖动时无需重载。
//  * 拖动 = 自己处理 mouseDown/Dragged/Up（用 NSEvent.mouseLocation 算位移），
//    位移 < 5px 才算点击，不会再出现“拖动误触开卡”或“点击没反应”。
//  * 小狗窗口和详情卡是两个独立小窗口（卡片是小狗的子窗口，自动跟着走），
//    没有一大块透明区域挡住下面的点击。
//  * status.json 每 2 秒在后台线程读一次，内容变了才通知界面。

import AppKit
import ApplicationServices
import ServiceManagement

// MARK: - 配色

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

enum Pal {
    static let cream = NSColor(hex: 0xFFFDF5)
    static let border = NSColor(hex: 0xF1E4C8)
    static let caramel = NSColor(hex: 0xC8873A)     // 标题
    static let brown = NSColor(hex: 0x6B4A2F)       // 正文
    static let softBrown = NSColor(hex: 0xA68A6D)   // 次要文字
    static let chip = NSColor(hex: 0xF8ECD2)
    static let green = NSColor(hex: 0x4CC26B)
    static let amber = NSColor(hex: 0xF2A93B)
    static let done = NSColor(hex: 0x6FBF9A)
    static let idle = NSColor(hex: 0xC9B8A3)
}

// MARK: - 状态模型

enum PetState: String {
    case running, waiting, done, idle

    var label: String {
        switch self {
        case .running: return "工作中"
        case .waiting: return "等待中"
        case .done: return "已完成"
        case .idle: return "待机"
        }
    }
    var color: NSColor {
        switch self {
        case .running: return Pal.green
        case .waiting: return Pal.amber
        case .done: return Pal.done
        case .idle: return Pal.idle
        }
    }
}

struct PetStatus: Equatable {
    var task: String
    var state: PetState
    var detail: String
    var lastActivity: Date?
    var isSample: Bool
    var activity: MuseActivity? = nil
    var museTasks: MuseTasks? = nil

    static let empty = PetStatus(task: "暂无任务", state: .idle,
                                 detail: "还没有收到 Muse 的状态文件", lastActivity: nil, isSample: true)
}

enum StatusLoader {
    static var liveURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SamoyedPet/status.json")
    }

    static func parseDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }

    static func decode(_ data: Data, sample: Bool) -> PetStatus? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let state = PetState(rawValue: (obj["status"] as? String ?? "idle").lowercased()) ?? .idle
        let task = (obj["current_task"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "暂无任务"
        let detail = obj["detail"] as? String ?? ""
        let date = (obj["last_activity"] as? String).flatMap(parseDate)
        return PetStatus(task: task, state: state, detail: detail, lastActivity: date, isSample: sample)
    }

    static func load() -> PetStatus {
        if let data = try? Data(contentsOf: liveURL), let s = decode(data, sample: false) { return s }
        if let url = Bundle.main.url(forResource: "status", withExtension: "json"),
           let data = try? Data(contentsOf: url), var s = decode(data, sample: true) {
            s.detail = "示例数据（未接通）· " + s.detail
            return s
        }
        return .empty
    }
}

/// 在后台读状态；内容没变就不通知界面。
final class StatusStore {
    private(set) var current = PetStatus.empty
    var onChange: ((PetStatus) -> Void)?
    private let queue = DispatchQueue(label: "samoyedpet.status", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var museStatus = MuseStatus()
    private var tracksTasks = false

    func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.setEventHandler { [weak self] in self?.poll() }
        timer = t
        schedule(t, startingAt: .now())
        t.resume()
    }

    func refreshNow() {
        queue.async { [weak self] in
            guard let self else { return }
            if let timer { schedule(timer, startingAt: .now() + 0.8) }
            poll()
        }
    }

    private func schedule(_ timer: DispatchSourceTimer, startingAt deadline: DispatchTime) {
        let followsMuse = UserDefaults.standard.bool(forKey: MuseStatus.preference)
        timer.schedule(deadline: deadline, repeating: followsMuse ? 0.8 : 2,
                       leeway: .milliseconds(followsMuse ? 100 : 300))
    }

    func trackTasks(_ enabled: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            tracksTasks = enabled
            if enabled { poll() }
        }
    }

    private func poll() {
        let s = museStatus.poll(includeTasks: tracksTasks) ?? StatusLoader.load()
        DispatchQueue.main.async { [weak self] in
            guard let self = self, s != self.current else { return }
            self.current = s
            self.onChange?(s)
        }
    }
}

// MARK: - 小狗（同一张 PNG + Core Animation）

/// 取原图某点的毛色，用来做眨眼的“眼皮”，保证颜色和这只狗完全一致。
private func sampleColor(_ img: CGImage, x: Int, y: Int) -> NSColor {
    var px = [UInt8](repeating: 0, count: 4)
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .white }
    ctx.draw(img, in: CGRect(x: -x, y: -(img.height - 1 - y), width: img.width, height: img.height))
    return NSColor(srgbRed: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
}

final class EyelidLayer: CALayer {
    private let fur = CAShapeLayer()
    private let arc = CAShapeLayer()

    init(color: NSColor) {
        super.init()
        fur.fillColor = color.cgColor
        arc.fillColor = nil
        arc.strokeColor = NSColor(hex: 0x3B2A22).cgColor
        arc.lineCap = .round
        addSublayer(fur)
        addSublayer(arc)
        opacity = 0
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSublayers() {
        super.layoutSublayers()
        let b = bounds
        fur.frame = b
        fur.path = CGPath(ellipseIn: b, transform: nil)
        arc.frame = b
        let p = CGMutablePath()
        p.move(to: CGPoint(x: b.width * 0.12, y: b.height * 0.62))
        p.addQuadCurve(to: CGPoint(x: b.width * 0.88, y: b.height * 0.62),
                       control: CGPoint(x: b.width * 0.5, y: b.height * 0.05))
        arc.path = p
        arc.lineWidth = max(0.8, b.width * 0.12)
    }
}

final class DogView: NSView {
    static let size = NSSize(width: 76, height: 72)
    private let W = DogView.size.width
    private let H = DogView.size.height

    private enum Mode: Equatable {
        case typing, monitor, reading, writing, search, thinking, waiting, celebration, resting

        var scene: DogActionProps.Scene? {
            switch self {
            case .typing, .resting: return nil
            case .monitor: return .monitor
            case .reading: return .reading
            case .writing: return .writing
            case .search: return .search
            case .thinking: return .thinking
            case .waiting: return .waiting
            case .celebration: return .celebration
            }
        }

        static func active(_ state: PetState, _ activity: MuseActivity?) -> Mode {
            if state == .done || activity?.kind == .updated { return .celebration }
            if state == .waiting { return .waiting }
            guard state == .running else { return .resting }
            switch activity?.kind {
            case .screen: return .monitor
            case .read: return .reading
            case .write: return .writing
            case .search: return .search
            case .thinking: return .thinking
            default: return .typing
            }
        }
    }

    private enum Portrait: String, CaseIterable {
        case front, seated, lying, computer
    }

    private let portraits: [Portrait: CGImage]
    private var portrait = Portrait.front
    private let ground = CALayer()
    private let container = CALayer()      // 狗本体（会呼吸/歪头/点头）
    private let dogLayer = CALayer()
    private let lidL: EyelidLayer
    private let lidR: EyelidLayer
    private let laptop = CALayer()         // 笔记本（只在工作时出现）
    private let screenGlow = CALayer()
    private let pawL = CALayer()
    private let pawR = CALayer()
    private let badge = CALayer()
    private var props: DogActionProps?

    private var mode: Mode?
    private var state: PetState?
    private var lastActivity: MuseActivity?

    var onClick: (() -> Void)?
    var onDragEnd: (() -> Void)?
    var onContextMenu: ((NSEvent) -> Void)?

    private let pack: PetPack

    init(frame frameRect: NSRect, pack: PetPack = .builtin) {
        self.pack = pack
        portraits = Dictionary(uniqueKeysWithValues: Portrait.allCases.compactMap { portrait in
            pack.image(portrait.rawValue).map { (portrait, $0) }
        })
        let fur = portraits[.front].map { sampleColor($0, x: pack.fur.x, y: pack.fur.y) } ?? .white
        lidL = EyelidLayer(color: fur)
        lidR = EyelidLayer(color: fur)
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        buildLayers()
    }
    required init?(coder: NSCoder) { fatalError() }
    override init(frame frameRect: NSRect) { fatalError("use init(frame:pack:)") }

    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: 搭层

    private func buildLayers() {
        guard let root = layer else { return }
        let scale = NSScreen.main?.backingScaleFactor ?? 2

        ground.backgroundColor = NSColor(white: 0, alpha: 0.10).cgColor
        ground.cornerRadius = 2.5
        root.addSublayer(ground)

        container.bounds = CGRect(x: 0, y: 0, width: W, height: H)
        container.anchorPoint = CGPoint(x: 0.5, y: 0)
        container.position = CGPoint(x: W / 2, y: 0)
        root.addSublayer(container)

        dogLayer.contentsScale = scale
        dogLayer.minificationFilter = .trilinear
        dogLayer.magnificationFilter = .linear
        container.addSublayer(dogLayer)
        container.addSublayer(lidL)
        container.addSublayer(lidR)

        // 笔记本：背面朝向我们（银色盖子 + 发光 logo），狗坐在后面
        let lid = CAGradientLayer()
        lid.colors = [NSColor(hex: 0xEEF0F5).cgColor, NSColor(hex: 0xC9CDD8).cgColor]
        lid.startPoint = CGPoint(x: 0.5, y: 1); lid.endPoint = CGPoint(x: 0.5, y: 0)
        lid.frame = CGRect(x: 7, y: 3, width: 62, height: 23)
        lid.cornerRadius = 5
        lid.borderWidth = 0.6
        lid.borderColor = NSColor(hex: 0xA9AEBB).cgColor
        let base = CALayer()
        base.frame = CGRect(x: 3, y: 0, width: 70, height: 3.5)
        base.cornerRadius = 1.75
        base.backgroundColor = NSColor(hex: 0xB3B8C5).cgColor
        screenGlow.bounds = CGRect(x: 0, y: 0, width: 6, height: 6)
        screenGlow.position = CGPoint(x: 31, y: 11.5)
        screenGlow.cornerRadius = 3
        screenGlow.backgroundColor = NSColor.white.cgColor
        screenGlow.shadowColor = NSColor(hex: 0x7FD1FF).cgColor
        screenGlow.shadowOpacity = 0.9
        screenGlow.shadowRadius = 3
        screenGlow.shadowOffset = .zero
        lid.addSublayer(screenGlow)
        laptop.addSublayer(base)
        laptop.addSublayer(lid)
        laptop.frame = CGRect(x: 0, y: 0, width: W, height: H)
        root.addSublayer(laptop)
        props = DogActionProps(in: root)

        // 爪子：从原图里把真爪子裁出来
        if let dog = portraits[.front] {
            for (layer, rect) in [(pawL, CGRect(x: 146, y: 424, width: 96, height: 76)),
                                  (pawR, CGRect(x: 272, y: 424, width: 104, height: 76))] {
                layer.contents = dog.cropping(to: rect)
                layer.contentsScale = scale
                layer.minificationFilter = .trilinear
                layer.bounds = CGRect(x: 0, y: 0, width: rect.width * 0.135, height: rect.height * 0.135)
                let fade = CAGradientLayer()           // 爪子上沿渐隐，和狗的胸毛融在一起
                fade.frame = layer.bounds
                fade.colors = [NSColor.clear.cgColor, NSColor.white.cgColor]
                fade.startPoint = CGPoint(x: 0.5, y: 1); fade.endPoint = CGPoint(x: 0.5, y: 0)
                fade.locations = [0.0, 0.45]
                layer.mask = fade
                root.addSublayer(layer)
            }
            pawL.position = CGPoint(x: 27, y: 25)
            pawR.position = CGPoint(x: 49.5, y: 25)
        }

        badge.bounds = CGRect(x: 0, y: 0, width: 10, height: 10)
        badge.position = CGPoint(x: W - 9, y: H - 9)
        badge.cornerRadius = 5
        badge.borderWidth = 1.5
        badge.borderColor = NSColor.white.cgColor
        badge.shadowOpacity = 0.25
        badge.shadowRadius = 1
        badge.shadowOffset = CGSize(width: 0, height: -0.5)
        root.addSublayer(badge)
    }

    private func layoutDog(_ mode: Mode) {
        let pose: (portrait: Portrait, width: CGFloat, center: CGFloat, y: CGFloat, mirrored: Bool)
        switch mode {
        case .typing: pose = (.front, 77, 38, -5, false)
        case .reading: pose = (.seated, 55, 38, 4, false)
        case .writing: pose = (.seated, 55, 37, 4, true)
        case .monitor: pose = (.computer, 71, 38, 5, false)
        case .search: pose = (.seated, 49, 27, 4, true)
        case .thinking: pose = (.seated, 51, 30, 3, false)
        case .waiting: pose = (.lying, 53, 27, 3, true)
        case .celebration: pose = (.front, 59, 34, 2, false)
        case .resting: pose = (.front, 60, 38, 2, false)
        }

        portrait = portraits[pose.portrait] == nil ? .front : pose.portrait
        let image = portraits[portrait]
        let isMirrored = portrait != .front && pose.mirrored
        let width = portrait == pose.portrait ? pose.width : 60
        let ratio = image.map { CGFloat($0.height) / CGFloat($0.width) } ?? 1
        let center = mode == .monitor && portrait == .front ? 22 : pose.center
        let frame = CGRect(x: center - width / 2, y: pose.y, width: width, height: width * ratio)
        dogLayer.contents = image
        dogLayer.setAffineTransform(.identity)
        dogLayer.frame = frame
        if isMirrored { dogLayer.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1)) }
        placeLids(in: frame, sourceWidth: CGFloat(image?.width ?? 512), mirrored: isMirrored)

        ground.frame = CGRect(x: center - 19, y: 0.5, width: 38, height: 5)
        ground.isHidden = mode == .typing || portrait == .computer
        laptop.isHidden = mode != .typing
        pawL.isHidden = mode != .typing && mode != .writing && mode != .reading
        pawR.isHidden = pawL.isHidden
        pawL.position = CGPoint(x: 27, y: mode == .typing ? 25 : 21)
        pawR.position = CGPoint(x: 49.5, y: mode == .typing ? 25 : 22)
    }

    private func placeLids(in frame: CGRect, sourceWidth: CGFloat, mirrored: Bool) {
        // Eye centers and sizes are measured on each transparent cutout.
        let eyes = pack.eyes(portrait.rawValue).filter { $0.count == 4 }.map { ($0[0], $0[1], $0[2], $0[3]) }
        lidL.isHidden = eyes.isEmpty
        lidR.isHidden = eyes.isEmpty
        let scale = frame.width / sourceWidth
        for (lid, eye) in zip([lidL, lidR], eyes) {
            let x = mirrored ? sourceWidth - eye.0 : eye.0
            lid.bounds = CGRect(x: 0, y: 0, width: eye.2 * scale, height: eye.3 * scale)
            lid.position = CGPoint(x: frame.minX + x * scale, y: frame.maxY - eye.1 * scale)
        }
    }

    func apply(_ newState: PetState, activity: MuseActivity? = nil) {
        let newMode = Mode.active(newState, activity)
        let modeChanged = newMode != mode
        let celebrate = mode != nil && newMode == .celebration && (modeChanged || lastActivity != activity)
        let refreshBadge = newState != state || activity?.kind != lastActivity?.kind
        mode = newMode
        state = newState
        lastActivity = activity

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if modeChanged {
            layoutDog(newMode)
            restartAnimations(newMode)
        }
        if refreshBadge {
            badge.backgroundColor = (activity?.kind.color ?? newState.color).cgColor
            badge.removeAnimation(forKey: "pulse")
            if newState == .running {
                let pulse = CABasicAnimation(keyPath: "transform.scale")
                pulse.fromValue = 1.0
                pulse.toValue = 1.22
                pulse.duration = 0.8
                pulse.autoreverses = true
                pulse.repeatCount = .infinity
                pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                badge.add(pulse, forKey: "pulse")
            }
        }
        if celebrate {
            hop()
            props?.cheer()
        }
        CATransaction.commit()
    }

    private func blink(_ layer: CALayer, period: CFTimeInterval, offset: CFTimeInterval) {
        let a = CAKeyframeAnimation(keyPath: "opacity")
        a.values = [0, 0, 1, 1, 0, 0]
        a.keyTimes = [0, 0.90, 0.915, 0.945, 0.96, 1]
        a.duration = period
        a.repeatCount = .infinity
        a.timeOffset = offset
        layer.add(a, forKey: "blink")
    }

    private func restartAnimations(_ mode: Mode) {
        for layer in [container, lidL, lidR, pawL, pawR, screenGlow] { layer.removeAllAnimations() }
        blink(lidL, period: 4.6, offset: 0)
        blink(lidR, period: 4.6, offset: 0)
        props?.show(mode.scene, usingComputerPortrait: portrait == .computer)

        switch mode {
        case .typing:
            animateTyping()
        case .monitor:
            let sway = portrait == .computer ? [0, -0.012, 0.016, 0] : [0, -0.045, 0.07, 0.07, 0]
            loop("transform.rotation.z", on: container, values: sway, duration: 3.6, name: "followScreen")
        case .reading:
            loop("transform.rotation.z", on: container, values: [0, -0.05, 0.04, -0.035, 0],
                 duration: 3.7, name: "readAcross")
            loop("transform.translation.y", on: pawR, values: [0, 0, 0, 3.5, 0],
                 duration: 3.7, name: "turnPage")
        case .writing:
            loop("transform.translation.x", on: pawR, values: [-14, -8, -2, 4, 9, 14, 15],
                 duration: 2.1, name: "write")
            loop("transform.rotation.z", on: container, values: [0.02, 0.045, 0.02],
                 duration: 2.1, name: "leanOverNotes")
        case .search:
            loop("transform.translation.x", on: container, values: [0, 1.5, 2, 0.5, 0],
                 duration: 3.4, name: "inspect")
            loop("transform.rotation.z", on: container, values: [0, 0.07, 0.035, 0],
                 duration: 3.4, name: "peek")
        case .thinking:
            loop("transform.rotation.z", on: container, values: [0, -0.09, -0.09, 0.03, 0],
                 duration: 4, name: "ponder")
        case .waiting:
            loop("transform.scale.y", on: container, values: [1, 1.035, 1],
                 duration: 3.2, name: "wait")
        case .celebration:
            break
        case .resting:
            loop("transform.scale.y", on: container, values: [1, 1.03, 1, 0.96, 1.065, 1, 1.02, 1],
                 duration: 9.2, name: "stretch")
            loop("transform.rotation.z", on: container, values: [0, 0.06, 0, 0, -0.045, 0],
                 duration: 9.2, name: "tilt")
        }
    }

    private func animateTyping() {
        loop("transform.translation.y", on: container, values: [0, -0.9, 0],
             duration: 0.6, name: "bob")
        for (paw, phase) in [(pawL, 0.0), (pawR, 0.15)] {
            let tap = CABasicAnimation(keyPath: "transform.translation.y")
            tap.fromValue = 0
            tap.toValue = 3.2
            tap.duration = 0.15
            tap.autoreverses = true
            tap.repeatCount = .infinity
            tap.timeOffset = phase
            tap.timingFunction = CAMediaTimingFunction(name: .easeOut)
            paw.add(tap, forKey: "tap")
        }
        loop("opacity", on: screenGlow, values: [1, 0.5, 1],
             duration: 1.8, name: "glow")
    }

    private func loop(_ keyPath: String, on layer: CALayer, values: [Double],
                      duration: CFTimeInterval, name: String) {
        let motion = CAKeyframeAnimation(keyPath: keyPath)
        motion.values = values
        motion.duration = duration
        motion.repeatCount = .infinity
        motion.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: values.count - 1)
        layer.add(motion, forKey: name)
    }

    /// 任务完成时开心地蹦两下
    private func hop() {
        let a = CAKeyframeAnimation(keyPath: "position.y")
        a.values = [0, 7, 0, 4, 0]
        a.keyTimes = [0, 0.25, 0.5, 0.75, 1]
        a.duration = 0.7
        a.isAdditive = true
        container.add(a, forKey: "hop")
    }

    // MARK: 鼠标：拖动 vs 点击

    private var downMouse = NSPoint.zero
    private var downOrigin = NSPoint.zero
    private var moved: CGFloat = 0

    override func mouseDown(with event: NSEvent) {
        downMouse = NSEvent.mouseLocation
        downOrigin = window?.frame.origin ?? .zero
        moved = 0
    }

    override func mouseDragged(with event: NSEvent) {
        let now = NSEvent.mouseLocation
        let dx = now.x - downMouse.x, dy = now.y - downMouse.y
        moved = max(moved, hypot(dx, dy))
        guard moved >= 5 || window?.frame.origin != downOrigin else { return }
        window?.setFrameOrigin(NSPoint(x: downOrigin.x + dx, y: downOrigin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        if moved < 5 {
            window?.setFrameOrigin(downOrigin)
            onClick?()
        } else {
            onDragEnd?()
        }
    }

    override func rightMouseDown(with event: NSEvent) { onContextMenu?(event) }
}

// MARK: - 详情卡

final class PillButton: NSButton {
    init(title: String, color: NSColor, target: AnyObject?, action: Selector) {
        super.init(frame: .zero)
        self.target = target
        self.action = action
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.backgroundColor = Pal.chip.cgColor
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
            .foregroundColor: color,
        ])
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 22).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize {
        let s = super.intrinsicContentSize
        return NSSize(width: s.width + 18, height: 22)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class MuseTaskSection: NSStackView {
    private let conversation = NSTextField(wrappingLabelWithString: "")
    private let heading = NSTextField(wrappingLabelWithString: "")
    private let list = NSTextView()
    private let scroll = NSScrollView()
    private var scrollHeight: NSLayoutConstraint!
    private var current: MuseTasks?

    init(width: CGFloat) {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 5
        isHidden = true

        conversation.font = .systemFont(ofSize: 11)
        conversation.textColor = Pal.softBrown
        conversation.maximumNumberOfLines = 2
        heading.font = .systemFont(ofSize: 11, weight: .semibold)
        heading.textColor = Pal.brown

        list.font = .systemFont(ofSize: 12)
        list.textColor = Pal.brown
        list.isEditable = false
        list.drawsBackground = false
        list.isVerticallyResizable = true
        list.autoresizingMask = [.width]
        list.textContainerInset = .zero
        list.textContainer?.lineFragmentPadding = 0
        list.textContainer?.widthTracksTextView = true
        list.frame = NSRect(x: 0, y: 0, width: width - 8, height: 0)
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.documentView = list
        scroll.isHidden = true
        for view in [conversation, heading, scroll] {
            addArrangedSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        conversation.preferredMaxLayoutWidth = width
        heading.preferredMaxLayoutWidth = width
        scrollHeight = scroll.heightAnchor.constraint(equalToConstant: 0)
        scrollHeight.isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(_ tasks: MuseTasks?) {
        guard current != tasks else { return }
        current = tasks
        isHidden = tasks == nil
        guard let tasks else { return }
        conversation.stringValue = tasks.chatLabel.map { "当前会话　" + $0 } ?? ""
        conversation.isHidden = tasks.chatLabel == nil

        let count = tasks.titles.count + tasks.unnamedCount
        if !tasks.isActivityVisible {
            heading.stringValue = "打开 Muse 的「动态」查看运行中的任务"
        } else if count == 0 {
            heading.stringValue = "未读到运行中的任务"
        } else {
            heading.stringValue = "运行中的任务（\(count)）"
        }

        var rows = tasks.titles.map { "•  " + $0 }
        if tasks.unnamedCount > 0 { rows.append("另有 \(tasks.unnamedCount) 项名称未显示") }
        let contents = rows.joined(separator: "\n")
        scroll.isHidden = contents.isEmpty
        guard !contents.isEmpty else { return }

        if list.string != contents { list.string = contents }
        if let container = list.textContainer, let layout = list.layoutManager {
            layout.ensureLayout(for: container)
            let height = ceil(layout.usedRect(for: container).height) + 2
            list.setFrameSize(NSSize(width: list.frame.width, height: height))
            scroll.hasVerticalScroller = height > 130
            scrollHeight.constant = min(130, height)
        }
    }
}

final class CardView: NSView {
    static let width: CGFloat = 228
    private let pad: CGFloat = 14
    private let tailH: CGFloat = 7

    var tailX: CGFloat = 114 { didSet { needsDisplay = true } }
    var tailAtBottom = true { didSet { updatePadding(); needsDisplay = true } }

    private let title = NSTextField(wrappingLabelWithString: "")
    private let dot = NSView()
    private let stateLabel = NSTextField(labelWithString: "")
    private let timeLabel = NSTextField(labelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let tasks = MuseTaskSection(width: CardView.width - 28)
    private let loginBox = NSButton(checkboxWithTitle: "开机启动", target: nil, action: nil)
    private let stack = NSStackView()
    private var topC: NSLayoutConstraint!
    private var bottomC: NSLayoutConstraint!

    var onRefresh: (() -> Void)?
    var onQuit: (() -> Void)?
    var onScreenOff: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        build()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func build() {
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textColor = Pal.caramel
        title.maximumNumberOfLines = 2
        title.lineBreakMode = .byTruncatingTail

        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.widthAnchor.constraint(equalToConstant: 8).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 8).isActive = true

        stateLabel.font = .systemFont(ofSize: 12, weight: .medium)
        stateLabel.textColor = Pal.brown
        timeLabel.font = .systemFont(ofSize: 11)
        timeLabel.textColor = Pal.softBrown
        timeLabel.alignment = .right
        timeLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let spacerA = NSView()
        spacerA.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let stateRow = NSStackView(views: [dot, stateLabel, spacerA, timeLabel])
        stateRow.orientation = .horizontal
        stateRow.alignment = .centerY
        stateRow.spacing = 6

        detail.font = .systemFont(ofSize: 12.5)
        detail.textColor = Pal.brown
        detail.maximumNumberOfLines = 5
        detail.lineBreakMode = .byTruncatingTail

        let refresh = PillButton(title: "刷新", color: Pal.brown, target: self, action: #selector(tapRefresh))
        let screenOff = PillButton(title: "黑屏", color: Pal.brown, target: self, action: #selector(tapScreenOff))
        screenOff.toolTip = "所有屏幕（含外接显示器）变全黑，不锁屏，任务继续运行；点小狗即可恢复"
        let quit = PillButton(title: "退出", color: NSColor(hex: 0xB5603F), target: self, action: #selector(tapQuit))
        loginBox.controlSize = .small
        loginBox.font = .systemFont(ofSize: 11)
        loginBox.attributedTitle = NSAttributedString(string: "开机启动", attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: Pal.softBrown])
        loginBox.target = self
        loginBox.action = #selector(toggleLogin)
        loginBox.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        let spacerB = NSView()
        spacerB.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [refresh, screenOff, quit, spacerB])
        buttons.orientation = .horizontal
        buttons.alignment = .centerY
        buttons.spacing = 6

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        let loginRow = NSStackView(views: [loginBox])
        for v in [title, stateRow, detail, tasks, buttons, loginRow] { stack.addArrangedSubview(v) }
        stack.setCustomSpacing(10, after: detail)
        addSubview(stack)

        let inner = CardView.width - pad * 2
        for v in [title, stateRow, detail, tasks, buttons, loginRow] {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalToConstant: inner).isActive = true
        }
        title.preferredMaxLayoutWidth = inner
        detail.preferredMaxLayoutWidth = inner

        topC = stack.topAnchor.constraint(equalTo: topAnchor, constant: pad)
        bottomC = bottomAnchor.constraint(equalTo: stack.bottomAnchor, constant: pad + tailH)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: pad), topC, bottomC,
        ])
    }

    private func updatePadding() {
        topC.constant = tailAtBottom ? pad : pad + tailH
        bottomC.constant = tailAtBottom ? pad + tailH : pad
    }

    func update(_ s: PetStatus) {
        func set(_ f: NSTextField, _ v: String) { if f.stringValue != v { f.stringValue = v } }
        set(title, s.task)
        set(stateLabel, s.state.label)
        dot.layer?.backgroundColor = s.state.color.cgColor
        set(detail, s.detail.isEmpty ? "（没有更多细节）" : s.detail)
        tasks.update(s.museTasks)
        var t = CardView.relative(s.lastActivity)
        if s.state == .running, let d = s.lastActivity, Date().timeIntervalSince(d) > 30 * 60 { t += " · 可能已过期" }
        set(timeLabel, t)
    }

    static func relative(_ d: Date?) -> String {
        guard let d = d else { return "—" }
        let sec = max(0, Date().timeIntervalSince(d))
        switch sec {
        case ..<60: return "刚刚"
        case ..<3600: return "\(Int(sec / 60)) 分钟前"
        case ..<86400: return "\(Int(sec / 3600)) 小时前"
        default: return "\(Int(sec / 86400)) 天前"
        }
    }

    func preferredSize() -> NSSize {
        layoutSubtreeIfNeeded()
        let h = stack.fittingSize.height + pad * 2 + tailH
        return NSSize(width: CardView.width, height: ceil(h))
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds
        let body = tailAtBottom
            ? NSRect(x: 0, y: tailH, width: r.width, height: r.height - tailH)
            : NSRect(x: 0, y: 0, width: r.width, height: r.height - tailH)
        let path = NSBezierPath(roundedRect: body.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14)
        let x = min(max(tailX, 24), r.width - 24)
        let tail = NSBezierPath()
        if tailAtBottom {
            tail.move(to: NSPoint(x: x - 7, y: tailH))
            tail.line(to: NSPoint(x: x, y: 0.5))
            tail.line(to: NSPoint(x: x + 7, y: tailH))
        } else {
            tail.move(to: NSPoint(x: x - 7, y: r.height - tailH))
            tail.line(to: NSPoint(x: x, y: r.height - 0.5))
            tail.line(to: NSPoint(x: x + 7, y: r.height - tailH))
        }
        tail.close()
        path.append(tail)
        Pal.cream.setFill(); path.fill()
        Pal.border.setStroke(); path.lineWidth = 1; path.stroke()
        // 盖住尾巴根部的描边，让它和卡片连成一体
        Pal.cream.setFill()
        let y0 = tailAtBottom ? tailH - 1 : r.height - tailH - 1
        NSRect(x: x - 6.2, y: y0, width: 12.4, height: 2).fill()
    }

    @objc private func tapRefresh() { onRefresh?() }
    @objc private func tapQuit() { onQuit?() }
    @objc private func tapScreenOff() { onScreenOff?() }
    @objc private func toggleLogin() {
        do {
            if loginBox.state == .on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("SamoyedPet: login item change failed: \(error)")
            loginBox.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        }
    }
}

// MARK: - 窗口 & 应用

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        level = .floating
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    }
}

final class ActivityBadge: NSView {
    static let height: CGFloat = 24
    static let gap: CGFloat = 5
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = Pal.cream.cgColor
        layer?.cornerRadius = 12
        layer?.borderWidth = 1
        layer?.borderColor = Pal.border.cgColor
        icon.imageScaling = .scaleProportionallyDown
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.lineBreakMode = .byTruncatingTail
        label.usesSingleLineMode = true
        addSubview(icon)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ activity: MuseActivity) -> NSSize {
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        icon.image = NSImage(systemSymbolName: activity.kind.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        icon.contentTintColor = activity.kind.color
        label.textColor = activity.kind.color
        label.stringValue = activity.label
        let attributes: [NSAttributedString.Key: Any] = [.font: label.font ?? .systemFont(ofSize: 12)]
        let textWidth = (activity.label as NSString).size(withAttributes: attributes).width
        let width = min(260, ceil(textWidth) + 46)
        frame.size = NSSize(width: width, height: Self.height)
        icon.frame = NSRect(x: 8, y: 5, width: 14, height: 14)
        label.frame = NSRect(x: 27, y: 3, width: width - 35, height: 18)
        return frame.size
    }

    static func placement(under pet: NSRect, size: NSSize, in visible: NSRect) -> (pet: NSPoint, badge: NSPoint) {
        let edgeMargin: CGFloat = 4
        let petY = max(pet.minY, visible.minY + edgeMargin + size.height + gap)
        let badgeX = min(visible.maxX - size.width - edgeMargin,
                         max(visible.minX + edgeMargin, pet.midX - size.width / 2))
        return (NSPoint(x: pet.minX, y: petY),
                NSPoint(x: badgeX, y: petY - size.height - gap))
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = StatusStore()
    private var petPanel: FloatingPanel!
    private var cardPanel: FloatingPanel!
    private var activityPanel: FloatingPanel!
    private var activityBadge: ActivityBadge!
    private var dogView: DogView!
    private var card: CardView!
    private var clickMonitors: [Any] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        dogView = DogView(frame: NSRect(origin: .zero, size: DogView.size), pack: PetLibrary.active())
        petPanel = FloatingPanel(size: DogView.size)
        petPanel.hasShadow = false
        petPanel.contentView = dogView
        petPanel.setFrameOrigin(initialOrigin())
        activityBadge = ActivityBadge(frame: .zero)
        activityPanel = FloatingPanel(size: NSSize(width: 100, height: ActivityBadge.height))
        activityPanel.contentView = activityBadge
        activityPanel.ignoresMouseEvents = true

        card = CardView(frame: NSRect(x: 0, y: 0, width: CardView.width, height: 140))
        card.onRefresh = { [weak self] in self?.store.refreshNow() }
        card.onQuit = { NSApp.terminate(nil) }
        card.onScreenOff = { [weak self] in self?.hideCard(); BlackoutMode.shared.start() }
        BlackoutMode.shared.onChange = { [weak self] on in self?.blackoutChanged(on) }
        cardPanel = FloatingPanel(size: card.frame.size)
        cardPanel.hasShadow = true
        cardPanel.contentView = card

        wireDog()
        dogView.apply(store.current.state, activity: store.current.activity)

        store.onChange = { [weak self] s in self?.statusChanged(s) }
        store.start()

        petPanel.orderFrontRegardless()

        // 点屏幕上其他任何地方（别的 App、桌面）都收起卡片
        let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            self?.hideCard()
        }
        if let g = global { clickMonitors.append(g) }
        // 点在本 App 的其他窗口上（不是小狗、不是卡片）也收起
        let local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in
            if let self = self, e.window !== self.petPanel, e.window !== self.cardPanel { self.hideCard() }
            return e
        }
        if let l = local { clickMonitors.append(l) }

        // 显示器变化后确保小狗还在屏幕里
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.clampPet() }

        // 卡片开着时让“x 分钟前”走字（每 15 秒，纯文字刷新，开销可忽略）
        Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            guard let self = self, self.cardPanel.isVisible else { return }
            self.card.update(self.store.current)
        }
    }

    private func wireDog() {
        dogView.onClick = { [weak self] in self?.toggleCard() }
        dogView.onDragEnd = { [weak self] in self?.dragEnded() }
        dogView.onContextMenu = { [weak self] e in self?.showMenu(e) }
    }

    /// 换宠物：新建一个 DogView 换进同一个窗口，位置/卡片/状态都不动。
    private func switchPet(_ pack: PetPack) {
        PetLibrary.setActive(pack)
        dogView = DogView(frame: NSRect(origin: .zero, size: DogView.size), pack: pack)
        petPanel.contentView = dogView
        wireDog()
        dogView.apply(store.current.state, activity: store.current.activity)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: 位置

    private func initialOrigin() -> NSPoint {
        let d = UserDefaults.standard
        if let s = d.string(forKey: "petOrigin") {
            let p = NSPointFromString(s)
            let r = NSRect(origin: p, size: DogView.size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(r) }) { return p }
        }
        let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        return NSPoint(x: vf.maxX - DogView.size.width - 24, y: vf.minY + 16)
    }

    private func clampPet() {
        let r = petPanel.frame
        if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(r) }) {
            petPanel.setFrameOrigin(initialOrigin())
        }
        if activityPanel.parent != nil { positionActivity() }
        if cardPanel.isVisible { positionCard() }
    }

    private func dragEnded() {
        if activityPanel.parent != nil { positionActivity() }
        UserDefaults.standard.set(NSStringFromPoint(petPanel.frame.origin), forKey: "petOrigin")
        if cardPanel.isVisible { positionCard() }
    }

    // MARK: 状态

    private func statusChanged(_ s: PetStatus) {
        dogView.apply(s.state, activity: s.activity)
        if let activity = s.activity {
            activityPanel.setContentSize(activityBadge.show(activity))
            positionActivity()
            if activityPanel.parent == nil {
                petPanel.addChildWindow(activityPanel, ordered: .above)
                activityPanel.orderFrontRegardless()
            }
        } else if activityPanel.parent != nil {
            petPanel.removeChildWindow(activityPanel)
            activityPanel.orderOut(nil)
        }
        if cardPanel.isVisible {
            card.update(s)
            positionCard()
        }
    }

    private func positionActivity() {
        let dog = petPanel.frame
        let visible = (petPanel.screen ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let placement = ActivityBadge.placement(under: dog, size: activityPanel.frame.size, in: visible)
        if placement.pet != dog.origin { petPanel.setFrameOrigin(placement.pet) }
        activityPanel.setFrameOrigin(placement.badge)
    }

    // MARK: 卡片

    private func toggleCard() {
        if BlackoutMode.shared.isActive { BlackoutMode.shared.stop(); return }   // 黑屏时点小狗 = 恢复
        cardPanel.isVisible ? hideCard() : showCard()
    }

    /// 黑屏期间小狗/卡片要浮在黑色遮罩之上
    private func blackoutChanged(_ on: Bool) {
        let level: NSWindow.Level = on ? BlackoutMode.aboveOverlayLevel : .floating
        for p in [petPanel, cardPanel, activityPanel] { p?.level = level }
        if on { hideCard(); petPanel.orderFrontRegardless() }
    }

    private func showCard() {
        store.trackTasks(true)
        card.update(store.current)
        positionCard()
        cardPanel.alphaValue = 0
        petPanel.addChildWindow(cardPanel, ordered: .above)
        cardPanel.orderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            cardPanel.animator().alphaValue = 1
        }
    }

    private func hideCard() {
        guard cardPanel.isVisible else { return }
        store.trackTasks(false)
        petPanel.removeChildWindow(cardPanel)
        cardPanel.orderOut(nil)
    }

    private func positionCard() {
        let dog = petPanel.frame
        let vf = (petPanel.screen ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        // 先按“卡片在上”估高度，放不下再翻到下面
        card.tailAtBottom = true
        var size = card.preferredSize()
        let above = dog.maxY - 8 + size.height <= vf.maxY
        if !above {
            card.tailAtBottom = false
            size = card.preferredSize()
        }
        let x = min(max(dog.midX - size.width / 2, vf.minX + 6), vf.maxX - size.width - 6)
        let belowPet = activityPanel.parent == nil ? dog.minY + 8 : activityPanel.frame.minY - ActivityBadge.gap
        let y = above ? dog.maxY - 8 : belowPet - size.height
        card.tailX = dog.midX - x
        cardPanel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    private func showMenu(_ event: NSEvent) {
        let menu = NSMenu()
        let refresh = menu.addItem(withTitle: "刷新状态", action: #selector(menuRefresh), keyEquivalent: "")
        refresh.target = self
        let black = menu.addItem(withTitle: BlackoutMode.shared.isActive ? "恢复屏幕" : "黑屏（不锁屏，任务继续跑）",
                                 action: #selector(menuBlackout), keyEquivalent: "")
        black.target = self
        let off = menu.addItem(withTitle: "关闭显示器（会锁屏）", action: #selector(menuScreenOff), keyEquivalent: "")
        off.target = self
        let followMuse = menu.addItem(withTitle: "跟随 Muse 工作状态", action: #selector(toggleMuseStatus), keyEquivalent: "")
        followMuse.target = self
        followMuse.state = UserDefaults.standard.bool(forKey: MuseStatus.preference) ? .on : .off
        menu.addItem(.separator())
        let petsItem = NSMenuItem(title: "更换宠物", action: nil, keyEquivalent: "")
        let petsMenu = NSMenu()
        let activeID = PetLibrary.active().id
        for pack in PetLibrary.all() {
            let item = petsMenu.addItem(withTitle: pack.name, action: #selector(menuPickPet(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = pack.id
            item.state = pack.id == activeID ? .on : .off
        }
        petsMenu.addItem(.separator())
        petsMenu.addItem(withTitle: "用照片创建新宠物…", action: #selector(menuCreatePet), keyEquivalent: "").target = self
        let custom = PetLibrary.all().filter { $0.dir != nil }
        if !custom.isEmpty {
            // 不管现在换的是哪只，都能给任意一只自定义宠物改名 / 删除
            for (title, action) in [("重命名…", #selector(menuRenamePet(_:))), ("删除…", #selector(menuDeletePet(_:)))] {
                let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                let sub = NSMenu()
                for pack in custom {
                    let item = sub.addItem(withTitle: pack.name, action: action, keyEquivalent: "")
                    item.target = self
                    item.representedObject = pack.id
                }
                parent.submenu = sub
                petsMenu.addItem(.separator())
                petsMenu.addItem(parent)
            }
        }
        petsItem.submenu = petsMenu
        menu.addItem(petsItem)
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "退出", action: #selector(menuQuit), keyEquivalent: "")
        quit.target = self
        NSMenu.popUpContextMenu(menu, with: event, for: dogView)
    }
    @objc private func menuRefresh() { store.refreshNow() }

    @objc private func menuPickPet(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let pack = PetLibrary.all().first(where: { $0.id == id }) else { return }
        switchPet(pack)
    }

    @objc private func menuCreatePet() {
        DispatchQueue.main.async { [weak self] in
            PetCreator.run { pack in self?.switchPet(pack) }
        }
    }

    @objc private func menuRenamePet(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let target = PetLibrary.all().first(where: { $0.id == id && $0.dir != nil }) else { return }
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "给「\(target.name)」改个名字"
            alert.addButton(withTitle: "保存")
            alert.addButton(withTitle: "取消")
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
            field.stringValue = target.name
            alert.accessoryView = field
            alert.window.initialFirstResponder = field
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            if PetLibrary.rename(target, to: field.stringValue) == nil {
                let a = NSAlert(); a.messageText = "名字不能为空"; a.runModal()
            }
        }
    }

    @objc private func menuDeletePet(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let target = PetLibrary.all().first(where: { $0.id == id && $0.dir != nil }) else { return }
        DispatchQueue.main.async { [weak self] in
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "删除「\(target.name)」？"
            alert.informativeText = "这只宠物的图片会被删除，不能恢复。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "删除")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            let wasActive = PetLibrary.active().id == target.id
            PetLibrary.delete(target)
            if wasActive { self?.switchPet(.builtin) }
        }
    }

    @objc private func toggleMuseStatus() {
        let defaults = UserDefaults.standard
        let enabled = !defaults.bool(forKey: MuseStatus.preference)
        defaults.set(enabled, forKey: MuseStatus.preference)
        if enabled {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        store.refreshNow()
    }
    @objc private func menuScreenOff() { ScreenOffMode.shared.start() }
    @objc private func menuBlackout() {
        if BlackoutMode.shared.isActive { BlackoutMode.shared.stop() } else { BlackoutMode.shared.start() }
    }
    @objc private func menuQuit() { NSApp.terminate(nil) }
}


// MARK: - 调试：--snapshot <目录> 把各状态渲染成 PNG（不显示窗口）

func renderSnapshots(to dir: String) {
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    func png(_ rep: NSBitmapImageRep, _ name: String) {
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + name))
    }
    for st in [PetState.running, .idle, .waiting, .done] {
        let v = DogView(frame: NSRect(origin: .zero, size: DogView.size), pack: PetLibrary.active())
        v.apply(st)
        let scale = 6
        let w = Int(DogView.size.width) * scale, h = Int(DogView.size.height) * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = ctx
        // 浅灰底，方便看白狗
        NSColor(hex: 0xD8DCE6).setFill(); NSRect(x: 0, y: 0, width: w, height: h).fill()
        ctx.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        v.layer?.render(in: ctx.cgContext)
        png(rep, "dog-\(st.rawValue).png")
    }
    let c = CardView(frame: NSRect(x: 0, y: 0, width: CardView.width, height: 140))
    c.update(StatusLoader.load())
    let size = c.preferredSize()
    c.frame = NSRect(origin: .zero, size: size)
    c.layoutSubtreeIfNeeded()
    let rep = c.bitmapImageRepForCachingDisplay(in: c.bounds)!
    c.cacheDisplay(in: c.bounds, to: rep)
    png(rep, "card.png")
}

// MARK: - 入口

@main
enum Main {
    static func main() {
        let app = NSApplication.shared
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            renderSnapshots(to: CommandLine.arguments[i + 1]); return
        }
        if let i = CommandLine.arguments.firstIndex(of: "--cutout"), i + 2 < CommandLine.arguments.count {
            guard let img = PhotoCutout.make(from: URL(fileURLWithPath: CommandLine.arguments[i + 1])) else { print("cutout failed"); exit(1) }
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: CommandLine.arguments[i + 2]))
            return
        }
        if CommandLine.arguments.contains("--blackout-test") {   // 自测：黑 2 秒，打印遮罩窗口信息后退出
            app.setActivationPolicy(.accessory)
            BlackoutMode.shared.start()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                let info = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [])
                    .filter { ($0[kCGWindowOwnerName as String] as? String) == "SamoyedPet" }
                for w in info {
                    print("layer", w[kCGWindowLayer as String] ?? "?", "bounds", w[kCGWindowBounds as String] ?? "?",
                          "sharing", w[kCGWindowSharingState as String] ?? "?", "alpha", w[kCGWindowAlpha as String] ?? "?")
                }
                print("screens", NSScreen.screens.count, "active", BlackoutMode.shared.isActive)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { BlackoutMode.shared.stop(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { exit(0) } }
            app.run(); return
        }
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
