// 宠物包：把“哪只动物”从代码里拆出来。
//
// 内置宠物 = 包内的萨摩耶；自定义宠物 = ~/Library/Application Support/SamoyedPet/Pets/<id>/
//     front.png       必需。正面站/坐的全身照抠图，已规范到 512×512 画布（见 PhotoCutout.normalize）
//     seated.png / lying.png / computer.png   可选；没有就退回 front.png
//     pet.json        {"name":"Mochi","fur":[x,y],"eyes":{"front":[[x,y,w,h],[x,y,w,h]]}}  坐标是 512 画布像素，原点左上
//
// 因为所有自定义照片都规范到同一个画布布局（脚在 y≈495，身体高约 475，水平居中），
// 现有的笔记本、爪子、道具位置对任何动物都大致适用，只有眼睛位置需要每只宠物单独给。

import AppKit
import Vision
import CoreImage

struct PetPack {
    let id: String
    let name: String
    let dir: URL?                       // nil = 内置
    private let eyeTable: [String: [[CGFloat]]]
    let fur: (x: Int, y: Int)

    static let builtinID = "samoyed"

    static let builtin = PetPack(
        id: builtinID, name: "萨摩耶", dir: nil,
        eyeTable: [
            "front": [[208, 152, 52, 46], [297, 147, 52, 46]],
            "seated": [[67, 85, 26, 28], [131, 89, 29, 28]],
            "computer": [[171, 130, 29, 29], [231, 129, 21, 25]],
            "lying": [],
        ],
        fur: (250, 96))

    func eyes(_ key: String) -> [[CGFloat]] { eyeTable[key] ?? [] }

    func image(_ key: String) -> CGImage? {
        let url: URL?
        if let dir = dir {
            url = dir.appendingPathComponent("\(key).png")
        } else {
            let file = key == "front" ? "samoyed" : "samoyed-\(key == "computer" ? "at-computer" : key)"
            url = Bundle.main.url(forResource: file, withExtension: "png")
        }
        guard let u = url, let src = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    static func load(from dir: URL) -> PetPack? {
        guard FileManager.default.fileExists(atPath: dir.appendingPathComponent("front.png").path),
              let data = try? Data(contentsOf: dir.appendingPathComponent("pet.json")),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var table: [String: [[CGFloat]]] = [:]
        for (k, v) in (obj["eyes"] as? [String: Any]) ?? [:] {
            table[k] = (v as? [[Double]])?.map { $0.map { CGFloat($0) } } ?? []
        }
        let f = (obj["fur"] as? [Int]) ?? [256, 100]
        return PetPack(id: dir.lastPathComponent, name: obj["name"] as? String ?? dir.lastPathComponent,
                       dir: dir, eyeTable: table, fur: (f.first ?? 256, f.count > 1 ? f[1] : 100))
    }
}

enum PetLibrary {
    static let activeKey = "activePetID"

    static var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SamoyedPet/Pets")
    }

    static func all() -> [PetPack] {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let custom = dirs.compactMap { PetPack.load(from: $0) }.sorted { $0.name < $1.name }
        return [PetPack.builtin] + custom
    }

    static func active() -> PetPack {
        let id = ProcessInfo.processInfo.environment["SAMOYED_PET_ID"] ?? UserDefaults.standard.string(forKey: activeKey) ?? PetPack.builtinID
        return all().first { $0.id == id } ?? .builtin
    }

    static func setActive(_ pack: PetPack) { UserDefaults.standard.set(pack.id, forKey: activeKey) }

    static func delete(_ pack: PetPack) {
        guard let dir = pack.dir else { return }
        try? FileManager.default.removeItem(at: dir)
        if UserDefaults.standard.string(forKey: activeKey) == pack.id {
            UserDefaults.standard.removeObject(forKey: activeKey)
        }
    }

    /// 保存一个新宠物；eyes 是 512 画布里的左右眼中心。
    static func save(name: String, cutout: CGImage, leftEye: CGPoint, rightEye: CGPoint) throws -> PetPack {
        let base = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var id = base.lowercased().filter { $0.isLetter || $0.isNumber }
        if id.isEmpty || id == PetPack.builtinID { id = "pet" }
        var unique = id, n = 2
        while FileManager.default.fileExists(atPath: root.appendingPathComponent(unique).path) { unique = "\(id)\(n)"; n += 1 }
        let dir = root.appendingPathComponent(unique)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let rep = NSBitmapImageRep(cgImage: cutout)
        guard let png = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: dir.appendingPathComponent("front.png"))

        let dist = hypot(rightEye.x - leftEye.x, rightEye.y - leftEye.y)
        let w = round(dist * 0.58), h = round(dist * 0.52)
        let json: [String: Any] = [
            "name": base.isEmpty ? "我的宠物" : base,
            "fur": [Int(leftEye.x), Int(max(0, leftEye.y - h * 1.1))],
            "eyes": ["front": [[Double(leftEye.x), Double(leftEye.y), Double(w), Double(h)],
                               [Double(rightEye.x), Double(rightEye.y), Double(w), Double(h)]]],
        ]
        try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted])
            .write(to: dir.appendingPathComponent("pet.json"))
        guard let pack = PetPack.load(from: dir) else { throw CocoaError(.fileReadCorruptFile) }
        return pack
    }
}

// MARK: - 照片 → 透明抠图 → 规范画布

enum PhotoCutout {
    /// 返回 512×512 的透明抠图：动物水平居中、脚底在 y≈495、总高约 475（和内置萨摩耶同一布局）。
    static func make(from url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let raw = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailWithTransform: true,   // 按 EXIF 摆正方向
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 1600,
              ] as CFDictionary) else { return nil }
        let masked = visionCutout(raw) ?? floodCutout(raw)
        return masked.flatMap(normalize)
    }

    /// macOS 14+：系统自带的前景分割（对猫狗很准，完全本地）。
    private static func visionCutout(_ image: CGImage) -> CGImage? {
        guard #available(macOS 14.0, *) else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
            guard let result = request.results?.first, !result.allInstances.isEmpty else { return nil }
            let buffer = try result.generateMaskedImage(ofInstances: result.allInstances,
                                                        from: handler, croppedToInstancesExtent: false)
            let ci = CIImage(cvPixelBuffer: buffer)
            return CIContext().createCGImage(ci, from: ci.extent)
        } catch {
            NSLog("SamoyedPet: Vision cutout failed: \(error)")
            return nil
        }
    }

    /// 旧系统退路：从四周把接近纯白/纯色的背景洪水填充掉（只适合干净背景）。
    private static func floodCutout(_ image: CGImage) -> CGImage? {
        let w = image.width, h = image.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let bgR = Int(buf[0]), bgG = Int(buf[1]), bgB = Int(buf[2])
        func isBG(_ i: Int) -> Bool {
            abs(Int(buf[i * 4]) - bgR) < 14 && abs(Int(buf[i * 4 + 1]) - bgG) < 14 && abs(Int(buf[i * 4 + 2]) - bgB) < 14
        }
        var bg = [Bool](repeating: false, count: w * h)
        var stack = [Int]()
        func push(_ x: Int, _ y: Int) {
            guard x >= 0, y >= 0, x < w, y < h else { return }
            let i = y * w + x
            if !bg[i] && isBG(i) { bg[i] = true; stack.append(i) }
        }
        for x in 0..<w { push(x, 0); push(x, h - 1) }
        for y in 0..<h { push(0, y); push(w - 1, y) }
        while let i = stack.popLast() { let x = i % w, y = i / w; push(x + 1, y); push(x - 1, y); push(x, y + 1); push(x, y - 1) }
        for i in 0..<(w * h) where bg[i] { buf[i * 4] = 0; buf[i * 4 + 1] = 0; buf[i * 4 + 2] = 0; buf[i * 4 + 3] = 0 }
        guard let out = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        return out.makeImage()
    }

    /// 裁到不透明内容的包围盒，等比缩放进 (315×475) 的框，脚底对齐 y=495，水平居中到 x=257。
    static func normalize(_ image: CGImage) -> CGImage? {
        let w = image.width, h = image.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var minX = w, maxX = -1, minY = h, maxY = -1
        for y in 0..<h { for x in 0..<w where buf[(y * w + x) * 4 + 3] > 24 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        guard maxX > minX, maxY > minY else { return nil }
        // buf 的行 0 是图像顶部（CGContext 默认原点在左下，但 draw 后按位图行序存放：行 0 = 顶部）
        let box = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        guard let cropped = ctx.makeImage()?.cropping(to: box) else { return nil }

        let maxW: CGFloat = 330, maxH: CGFloat = 475
        let s = min(maxW / box.width, maxH / box.height)
        let dw = box.width * s, dh = box.height * s
        let canvas = CGContext(data: nil, width: 512, height: 512, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        canvas.interpolationQuality = .high
        // CGContext 原点在左下：脚底在“从上数 495”= 从下数 17
        canvas.draw(cropped, in: CGRect(x: 257 - dw / 2, y: 17, width: dw, height: dh))
        return canvas.makeImage()
    }
}

// MARK: - “用照片创建新宠物”窗口：选照片 → 看抠图 → 点两只眼睛 → 保存

final class PetCreator: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let imageView = EyePickerView()
    private let status = NSTextField(wrappingLabelWithString: "")
    private let nameField = NSTextField(string: "")
    private let saveButton = NSButton(title: "保存并换上", target: nil, action: nil)
    private var cutout: CGImage?
    private let onDone: (PetPack) -> Void
    private static var current: PetCreator?

    static func run(onDone: @escaping (PetPack) -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "选一张宠物照片（正面、全身最好）"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let cut = PhotoCutout.make(from: url) else {
            let a = NSAlert(); a.messageText = "没能从这张照片里抠出宠物"
            a.informativeText = "换一张背景简单、宠物完整出现在画面里的照片试试。"; a.runModal(); return
        }
        let c = PetCreator(cutout: cut, suggestedName: url.deletingPathExtension().lastPathComponent, onDone: onDone)
        current = c
        c.window.makeKeyAndOrderFront(nil)
    }

    private init(cutout: CGImage, suggestedName: String, onDone: @escaping (PetPack) -> Void) {
        self.cutout = cutout
        self.onDone = onDone
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 620),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "创建我的桌面宠物"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        let content = window.contentView!
        imageView.frame = NSRect(x: 20, y: 150, width: 400, height: 400)
        imageView.image = cutout
        imageView.onChange = { [weak self] in self?.refresh() }
        content.addSubview(imageView)

        status.frame = NSRect(x: 20, y: 560, width: 400, height: 44)
        status.font = .systemFont(ofSize: 13)
        content.addSubview(status)

        let nameLabel = NSTextField(labelWithString: "名字")
        nameLabel.frame = NSRect(x: 20, y: 108, width: 40, height: 22)
        content.addSubview(nameLabel)
        nameField.frame = NSRect(x: 64, y: 106, width: 230, height: 24)
        nameField.stringValue = suggestedName
        content.addSubview(nameField)

        let reset = NSButton(title: "重新点眼睛", target: self, action: #selector(resetEyes))
        reset.frame = NSRect(x: 304, y: 104, width: 116, height: 28)
        content.addSubview(reset)

        saveButton.target = self
        saveButton.action = #selector(save)
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"
        saveButton.frame = NSRect(x: 290, y: 24, width: 130, height: 32)
        content.addSubview(saveButton)

        let hint = NSTextField(wrappingLabelWithString: "提示：正面、全身、背景简单的照片效果最好。其他姿势（侧身、趴着）暂时会用这张正面图代替。")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.frame = NSRect(x: 20, y: 14, width: 260, height: 52)
        content.addSubview(hint)
        refresh()
    }

    private func refresh() {
        switch imageView.points.count {
        case 0: status.stringValue = "第 1 步：在图上点一下它的左眼（画面左边那只）。"
        case 1: status.stringValue = "第 2 步：再点一下右眼。"
        default: status.stringValue = "眼睛标好了。可以改名字，然后点“保存并换上”。"
        }
        saveButton.isEnabled = imageView.points.count == 2
    }

    @objc private func resetEyes() { imageView.points = []; refresh() }

    @objc private func save() {
        guard let cutout = cutout, imageView.points.count == 2 else { return }
        let pts = imageView.points.sorted { $0.x < $1.x }
        do {
            let pack = try PetLibrary.save(name: nameField.stringValue, cutout: cutout, leftEye: pts[0], rightEye: pts[1])
            window.close()
            onDone(pack)
        } catch {
            let a = NSAlert(); a.messageText = "保存失败"; a.informativeText = "\(error)"; a.runModal()
        }
    }

    func windowWillClose(_ notification: Notification) { PetCreator.current = nil }
}

/// 显示 512×512 抠图（浅色棋盘底），点击记录眼睛位置（512 画布坐标，原点左上）。
final class EyePickerView: NSView {
    var image: CGImage? { didSet { needsDisplay = true } }
    var points: [CGPoint] = [] { didSet { needsDisplay = true } }
    var onChange: (() -> Void)?
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(hex: 0xE4E7EE).setFill(); bounds.fill()
        NSColor(hex: 0xD3D7E0).setFill()
        let t: CGFloat = 20
        for r in 0..<Int(bounds.height / t) + 1 { for c in 0..<Int(bounds.width / t) + 1 where (r + c) % 2 == 0 {
            NSRect(x: CGFloat(c) * t, y: CGFloat(r) * t, width: t, height: t).fill()
        } }
        guard let image = image, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.translateBy(x: 0, y: bounds.height); ctx.scaleBy(x: 1, y: -1)   // isFlipped 下正向绘制 CGImage
        ctx.draw(image, in: bounds)
        ctx.restoreGState()
        let k = bounds.width / 512
        for (i, p) in points.enumerated() {
            let c = NSPoint(x: p.x * k, y: p.y * k)
            NSColor.systemRed.setStroke()
            let ring = NSBezierPath(ovalIn: NSRect(x: c.x - 9, y: c.y - 9, width: 18, height: 18))
            ring.lineWidth = 2; ring.stroke()
            let label = (i == 0 ? "1" : "2") as NSString
            label.draw(at: NSPoint(x: c.x + 11, y: c.y - 8), withAttributes: [
                .font: NSFont.boldSystemFont(ofSize: 12), .foregroundColor: NSColor.systemRed])
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard points.count < 2 else { return }
        let p = convert(event.locationInWindow, from: nil)
        let k = 512 / bounds.width
        points.append(CGPoint(x: p.x * k, y: p.y * k))
        onChange?()
    }
}
