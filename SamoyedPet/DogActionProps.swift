import AppKit

/// Small desk props drawn at the pet's point size so they remain legible on a Retina desktop.
final class DogActionProps {
    enum Scene {
        case monitor, reading, writing, search, thinking, waiting, celebration
    }

    private let screen = CALayer()
    private let scanLine = CALayer()
    private let cursor = CALayer()
    private let portraitLight = CALayer()
    private let book = CALayer()
    private let turningPage = CALayer()
    private let notes = CALayer()
    private let pencil = CALayer()
    private let ink = CAShapeLayer()
    private let search = CALayer()
    private let magnifier = CALayer()
    private let thoughts = CALayer()
    private let hourglass = CALayer()
    private let celebration = CALayer()
    private var sparks: [CALayer] = []

    init(in root: CALayer) {
        buildMonitor()
        buildBook()
        buildNotes()
        buildSearch()
        buildSymbols()
        for layer in [screen, portraitLight, book, notes, search, thoughts, hourglass, celebration] {
            layer.isHidden = true
            root.addSublayer(layer)
        }
    }

    func show(_ scene: Scene?, usingComputerPortrait: Bool) {
        screen.isHidden = scene != .monitor || usingComputerPortrait
        portraitLight.isHidden = scene != .monitor || !usingComputerPortrait
        book.isHidden = scene != .reading
        notes.isHidden = scene != .writing
        search.isHidden = scene != .search
        thoughts.isHidden = scene != .thinking
        hourglass.isHidden = scene != .waiting
        celebration.isHidden = scene != .celebration
        for layer in [scanLine, cursor, portraitLight, turningPage, pencil, ink, magnifier, thoughts, hourglass] + sparks {
            layer.removeAllAnimations()
        }

        switch scene {
        case .monitor:
            if usingComputerPortrait {
                portraitLight.add(repeatAnimation("opacity", values: [0.45, 1, 0.45], duration: 2.2),
                                  forKey: "computerLight")
            } else {
                scanLine.add(repeatAnimation("position.y", values: [22, 5, 22], duration: 3.6), forKey: "sweep")
                cursor.add(repeatAnimation("position.x", values: [9, 19, 12, 9], duration: 3.6), forKey: "track")
            }
        case .reading:
            let turn = repeatAnimation("transform.scale.x", values: [1, 1, 0.05, -0.85, -0.85], duration: 3.7)
            turn.keyTimes = [0, 0.72, 0.81, 0.93, 1]
            turningPage.add(turn, forKey: "turn")
        case .writing:
            let strokes = repeatAnimation("position.x", values: [23, 29, 35, 41, 46, 52, 53], duration: 2.1)
            pencil.add(strokes, forKey: "write")
            let draw = repeatAnimation("strokeEnd", values: [0.15, 1, 1], duration: 2.1)
            draw.keyTimes = [0, 0.8, 1]
            ink.add(draw, forKey: "ink")
        case .search:
            magnifier.add(repeatAnimation("position.x", values: [46, 53, 60, 51, 46], duration: 3.4), forKey: "inspect")
            magnifier.add(repeatAnimation("position.y", values: [19, 23, 19, 16, 19], duration: 3.4), forKey: "lift")
        case .thinking:
            thoughts.add(repeatAnimation("opacity", values: [0.4, 1, 1, 0.4], duration: 2.7), forKey: "ponder")
        case .waiting:
            let turn = repeatAnimation("transform.rotation.z", values: [0, 0, .pi, .pi], duration: 4.2)
            turn.keyTimes = [0, 0.70, 0.84, 1]
            hourglass.add(turn, forKey: "turn")
        case .celebration, nil:
            break
        }
    }

    func cheer() {
        for (index, spark) in sparks.enumerated() {
            let rise = CAKeyframeAnimation(keyPath: "transform.translation.y")
            rise.values = [0, 8 + index, 13 + index]
            rise.duration = 0.85
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0.9, 1, 0]
            fade.duration = 0.85
            spark.add(rise, forKey: "rise")
            spark.add(fade, forKey: "fade")
        }
    }

    private func buildMonitor() {
        portraitLight.frame = CGRect(x: 61, y: 30, width: 5, height: 5)
        portraitLight.backgroundColor = NSColor(hex: 0x9ADAFB).cgColor
        portraitLight.cornerRadius = 2.5
        portraitLight.shadowColor = NSColor(hex: 0x56BCF0).cgColor
        portraitLight.shadowRadius = 2
        portraitLight.shadowOpacity = 0.85
        portraitLight.shadowOffset = .zero

        screen.frame = CGRect(x: 36, y: 13, width: 38, height: 34)
        screen.addSublayer(box(CGRect(x: 13, y: 0, width: 15, height: 3), color: 0x527493, radius: 1.4))
        screen.addSublayer(box(CGRect(x: 17, y: 2, width: 7, height: 6), color: 0x527493, radius: 1))
        screen.addSublayer(box(CGRect(x: 0, y: 6, width: 38, height: 28), color: 0x294A69, radius: 4))
        let glass = box(CGRect(x: 2, y: 8, width: 34, height: 24), color: 0xCEEAF7, radius: 2.5)
        screen.addSublayer(glass)
        glass.addSublayer(line([(5, 6), (29, 6)], color: 0x92BBD9))
        glass.addSublayer(line([(5, 12), (29, 12)], color: 0x92BBD9))
        glass.addSublayer(line([(12, 4), (12, 20)], color: 0xA7CDE3))
        glass.addSublayer(line([(22, 4), (22, 20)], color: 0xA7CDE3))
        scanLine.bounds = CGRect(x: 0, y: 0, width: 30, height: 2)
        scanLine.position = CGPoint(x: 17, y: 16)
        scanLine.backgroundColor = NSColor(hex: 0x438EDB).cgColor
        scanLine.cornerRadius = 1
        glass.addSublayer(scanLine)
        cursor.bounds = CGRect(x: 0, y: 0, width: 5, height: 5)
        cursor.position = CGPoint(x: 14, y: 9)
        cursor.cornerRadius = 2.5
        cursor.backgroundColor = NSColor(hex: 0x295B89).cgColor
        glass.addSublayer(cursor)
    }

    private func buildBook() {
        book.addSublayer(polygon([(10, 8), (15, 24), (35, 23), (38, 18), (41, 23), (61, 24), (66, 8),
                                  (41, 5), (35, 5)], color: 0x655082))
        book.addSublayer(polygon([(13, 10), (18, 26), (30, 25), (38, 20), (38, 8), (30, 12)], color: 0xFFF5DB))
        book.addSublayer(polygon([(38, 8), (38, 20), (46, 25), (58, 26), (63, 10), (46, 12)], color: 0xF6E8FA))
        for y in [16.0, 19.0, 22.0] {
            book.addSublayer(line([(20, y), (28, y), (34, y - 2)], color: 0xB3877A))
            book.addSublayer(line([(42, y - 2), (49, y), (56, y)], color: 0xA48CC0))
        }
        turningPage.bounds = CGRect(x: 0, y: 0, width: 22, height: 22)
        turningPage.anchorPoint = CGPoint(x: 0, y: 0)
        turningPage.position = CGPoint(x: 38, y: 8)
        turningPage.addSublayer(polygon([(0, 0), (0, 13), (6, 19), (17, 22), (22, 5), (9, 5)], color: 0xFFFDF3))
        for y in [8.0, 11.0, 14.0] {
            turningPage.addSublayer(line([(4, y), (10, y + 2), (17, y + 3)], color: 0xBEA7CE))
        }
        book.addSublayer(turningPage)
    }

    private func buildNotes() {
        notes.addSublayer(box(CGRect(x: 14, y: 4, width: 46, height: 17), color: 0xA96938, radius: 4))
        notes.addSublayer(box(CGRect(x: 16, y: 6, width: 42, height: 17), color: 0xFFF3D1, radius: 3))
        notes.addSublayer(line([(20, 10), (53, 10)], color: 0xD8B78E))
        notes.addSublayer(line([(20, 15), (53, 15)], color: 0xD8B78E))
        let scribbles = line([(22, 15), (25, 18), (27, 15), (30, 18), (33, 15), (36, 17), (38, 15), (45, 16),
                              (48, 15), (53, 17)], color: 0x895636, width: 1.3)
        ink.path = scribbles.path
        ink.fillColor = nil
        ink.strokeColor = scribbles.strokeColor
        ink.lineWidth = scribbles.lineWidth
        ink.lineJoin = .round
        ink.lineCap = .round
        notes.addSublayer(ink)
        pencil.bounds = CGRect(x: 0, y: 0, width: 6, height: 25)
        pencil.anchorPoint = CGPoint(x: 0.5, y: 0)
        pencil.position = CGPoint(x: 42, y: 15)
        pencil.transform = CATransform3DMakeRotation(-0.63, 0, 0, 1)
        pencil.addSublayer(polygon([(0, 6), (3, 0), (6, 6)], color: 0xC28C62))
        pencil.addSublayer(polygon([(1.7, 2.5), (3, 0), (4.3, 2.5)], color: 0x584031))
        pencil.addSublayer(box(CGRect(x: 0, y: 6, width: 6, height: 14), color: 0xF0AB42, radius: 1))
        pencil.addSublayer(box(CGRect(x: 0, y: 19, width: 6, height: 2), color: 0xEEE1CD, radius: 0))
        pencil.addSublayer(box(CGRect(x: 0, y: 21, width: 6, height: 4), color: 0xD78281, radius: 1.8))
        notes.addSublayer(pencil)
    }

    private func buildSearch() {
        search.addSublayer(box(CGRect(x: 34, y: 5, width: 36, height: 24), color: 0x79AEAB, radius: 3))
        search.addSublayer(box(CGRect(x: 36, y: 7, width: 32, height: 24), color: 0xEAF7EC, radius: 3))
        for y in [11.0, 16.0, 21.0, 26.0] {
            search.addSublayer(line([(40, y), (61, y)], color: 0x8DBCB0))
        }
        magnifier.bounds = CGRect(x: 0, y: 0, width: 22, height: 26)
        magnifier.position = CGPoint(x: 46, y: 19)
        let handle = line([(12, 8), (19, 2)], color: 0x295E65, width: 4)
        magnifier.addSublayer(handle)
        let rim = box(CGRect(x: 1, y: 7, width: 20, height: 20), color: 0xB7E4DF, radius: 10)
        rim.borderWidth = 2.6
        rim.borderColor = NSColor(hex: 0x295E65).cgColor
        magnifier.addSublayer(rim)
        magnifier.addSublayer(line([(6, 18), (8, 21), (12, 22)], color: 0xF3FFFE, width: 1.6))
        search.addSublayer(magnifier)
    }

    private func buildSymbols() {
        thoughts.addSublayer(box(CGRect(x: 46, y: 34, width: 4, height: 4), color: 0x9DB3D5, radius: 2))
        thoughts.addSublayer(box(CGRect(x: 50, y: 40, width: 6, height: 6), color: 0x9DB3D5, radius: 3))
        thoughts.addSublayer(box(CGRect(x: 53, y: 48, width: 21, height: 11), color: 0xD8E8FD, radius: 5.5))
        for x in [57.0, 62.0, 67.0] {
            thoughts.addSublayer(box(CGRect(x: x, y: 52.5, width: 2.5, height: 2.5), color: 0x567198, radius: 1.25))
        }

        hourglass.bounds = CGRect(x: 0, y: 0, width: 22, height: 28)
        hourglass.position = CGPoint(x: 59, y: 22)
        hourglass.addSublayer(polygon([(3, 25), (19, 25), (16, 18), (11, 14), (16, 10), (19, 3), (3, 3),
                                       (6, 10), (11, 14), (6, 18)], color: 0xFFF1CC))
        hourglass.addSublayer(polygon([(6, 22), (16, 22), (11, 15)], color: 0xCC8841))
        hourglass.addSublayer(polygon([(6, 6), (16, 6), (11, 11)], color: 0xCC8841))
        hourglass.addSublayer(box(CGRect(x: 2, y: 24, width: 18, height: 4), color: 0x946037, radius: 2))
        hourglass.addSublayer(box(CGRect(x: 2, y: 0, width: 18, height: 4), color: 0x946037, radius: 2))

        celebration.addSublayer(box(CGRect(x: 51, y: 9, width: 22, height: 22), color: 0x3F865F, radius: 11))
        celebration.addSublayer(line([(56, 20), (60, 16), (68, 24)], color: 0xFFFFFF, width: 2.6))
        let colors: [(CGFloat, CGFloat, UInt32)] = [(10, 37, 0xEAA94A), (13, 54, 0x649F80),
                                                    (57, 45, 0xEAA94A), (68, 35, 0x78B29A)]
        for (x, y, color) in colors {
            let sparkle = polygon([(x, y + 4), (x + 1, y + 1), (x + 4, y), (x + 1, y - 1),
                                   (x, y - 4), (x - 1, y - 1), (x - 4, y), (x - 1, y + 1)], color: color)
            sparkle.opacity = 0.35
            celebration.addSublayer(sparkle)
            sparks.append(sparkle)
        }
    }

    private func repeatAnimation(_ key: String, values: [Double], duration: CFTimeInterval) -> CAKeyframeAnimation {
        let motion = CAKeyframeAnimation(keyPath: key)
        motion.values = values
        motion.duration = duration
        motion.repeatCount = .infinity
        motion.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: values.count - 1)
        return motion
    }

    private func box(_ frame: CGRect, color: UInt32, radius: CGFloat) -> CALayer {
        let layer = CALayer()
        layer.frame = frame
        layer.backgroundColor = NSColor(hex: color).cgColor
        layer.cornerRadius = radius
        return layer
    }

    private func polygon(_ points: [(CGFloat, CGFloat)], color: UInt32) -> CAShapeLayer {
        let layer = line(points, color: color)
        let shape = layer.path?.mutableCopy()
        shape?.closeSubpath()
        layer.path = shape
        layer.fillColor = NSColor(hex: color).cgColor
        layer.strokeColor = nil
        return layer
    }

    private func line(_ points: [(CGFloat, CGFloat)], color: UInt32, width: CGFloat = 1) -> CAShapeLayer {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        let layer = CAShapeLayer()
        layer.path = path
        layer.fillColor = nil
        layer.strokeColor = NSColor(hex: color).cgColor
        layer.lineWidth = width
        layer.lineCap = .round
        layer.lineJoin = .round
        return layer
    }
}
