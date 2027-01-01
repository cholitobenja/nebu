import Foundation
import AppKit
import ImageIO
import QuartzCore

// MARK: - Overlay del cursor del agente (efectos visuales)

final class FXOverlay {
    static let shared = FXOverlay()

    private var window: NSPanel!
    private var rootLayer: CALayer!
    private var cursorLayer: CALayer!
    private var cursorVisible = false
    private var chipLayer: CALayer?
    private var chipWork: DispatchWorkItem?
    private var annotationLayers: [CALayer] = []
    // Multipantalla: una sola ventana overlay que cubre la unión de TODAS las pantallas.
    private var virtualFrame: NSRect = NSRect(x: 0, y: 0, width: 1280, height: 800)
    private var primaryHeight: CGFloat = 800
    private var currentPos = CGPoint(x: 640, y: 400) // coords locales del overlay (origen abajo-izquierda): punta del cursor

    // Actividad: el cursor del agente solo se muestra mientras el agente está haciendo algo.
    private(set) var active = false
    private var idleWork: DispatchWorkItem?
    private var systemCursorHidden = false
    private var savedSystemPoint: CGPoint?
    private var hideTick: Timer?
    private var sysHideCalls = 0
    private var mouseDetached = false
    private let artSize: CGFloat = 92
    private static let easeOut = CAMediaTimingFunction(controlPoints: 0.22, 0.80, 0.36, 1.0)

    /// Cursor pixelado gris de Nebu: mismo dardo apuntando arriba-izquierda, con los laterales más anchos.
    /// Canvas de 92×92 puntos a 2x; rejilla de 22×20 celdas de 2 pt con la punta (hotspot) en el centro (46, 46).
    private static func makeCursorImage() -> CGImage? {
        let W = 92, H = 92, S = 2
        let mask: [String] = [
            "#.....................",
            ".###..................",
            ".#####................",
            "..######..............",
            "..#########...........",
            "...##########.........",
            "...#############......",
            "....##############....",
            "....################..",
            ".....######...........",
            ".....######...........",
            "......#####...........",
            ".......####...........",
            ".......####...........",
            "........###...........",
            "........###...........",
            ".........##...........",
            ".........##...........",
            "..........#...........",
            "......................",
        ]
        let rows = mask.count, cols = mask.map { $0.count }.max() ?? 0
        func filled(_ r: Int, _ c: Int) -> Bool {
            guard r >= 0, r < rows, c >= 0, c < cols else { return false }
            let line = Array(mask[r])
            return c < line.count && line[c] == "#"
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: W * S, height: H * S, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: CGFloat(S), y: CGFloat(S))
        ctx.translateBy(x: 0, y: CGFloat(H))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setShouldAntialias(false)
        let outline = CGColor(colorSpace: cs, components: [0.180, 0.188, 0.220, 1])!
        let highlight = CGColor(colorSpace: cs, components: [0.776, 0.792, 0.831, 1])!
        let mid = CGColor(colorSpace: cs, components: [0.596, 0.616, 0.667, 1])!
        let shadow = CGColor(colorSpace: cs, components: [0.439, 0.459, 0.510, 1])!
        let cell: CGFloat = 2
        let originX: CGFloat = 46, originY: CGFloat = 46
        for r in 0..<rows {
            for c in 0..<cols where filled(r, c) {
                let edge = !filled(r - 1, c) || !filled(r + 1, c) || !filled(r, c - 1) || !filled(r, c + 1)
                let col: CGColor
                if edge { col = outline }
                else if r < 5 && c < 14 { col = highlight }
                else if r < 11 { col = mid }
                else { col = shadow }
                ctx.setFillColor(col)
                ctx.fill(CGRect(x: originX + CGFloat(c) * cell, y: originY + CGFloat(r) * cell, width: cell, height: cell))
            }
        }
        return ctx.makeImage()
    }

    func setup() {
        let screens = NSScreen.screens
        primaryHeight = screens.first?.frame.height ?? 800
        var un = screens.first?.frame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        for sc in screens.dropFirst() { un = un.union(sc.frame) }
        virtualFrame = un
        let w = un.width, h = un.height
        currentPos = CGPoint(x: w / 2, y: h / 2)
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.title = "Nebu FX"

        let view = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = view
        rootLayer = view.layer!
        rootLayer.isGeometryFlipped = false

        cursorLayer = CALayer()
        cursorLayer.bounds = CGRect(x: 0, y: 0, width: artSize, height: artSize)
        cursorLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5) // la punta está en el centro del arte
        cursorLayer.position = currentPos
        cursorLayer.opacity = 0
        cursorLayer.contentsScale = 2
        cursorLayer.shadowColor = NSColor.black.cgColor
        cursorLayer.shadowOpacity = 0.35
        cursorLayer.shadowRadius = 4
        cursorLayer.shadowOffset = CGSize(width: 0, height: -1)
        if let img = FXOverlay.makeCursorImage() { cursorLayer.contents = img }
        rootLayer.addSublayer(cursorLayer)

        window = panel
        panel.setFrame(un, display: true)
        panel.orderFrontRegardless()
        // Nebu NUNCA toma el cursor del usuario. Si una versión anterior lo dejó oculto o desacoplado, lo reparamos al arrancar.
        CGAssociateMouseAndMouseCursorPosition(1)
        for _ in 0..<8 { CGDisplayShowCursor(CGMainDisplayID()) }
    }

    // MARK: actividad (visible solo mientras trabaja)

    /// El agente empezó a trabajar: aparece SOLO el cursor overlay de Nebu.
    /// El cursor del usuario no se oculta, no se desacopla y no se mueve nunca (él puede seguir usándolo).
    func beginActivity() {
        scheduleIdleEnd()
        if active { return }
        active = true
        showNow()
    }

    /// Compatibilidad con el MCP: antes reforzaba el ocultamiento del cursor del sistema; ahora no hace nada.
    func reinforceSystemCursorHidden() {}

    /// El agente terminó (o se detuvo): se oculta el cursor overlay de Nebu. El cursor del usuario queda intacto.
    func endActivity() {
        idleWork?.cancel(); idleWork = nil
        guard active else { return }
        active = false
        hideNow()
    }

    private func scheduleIdleEnd() {
        idleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.active else { return }
            self.endActivity()
        }
        idleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 25.0, execute: work)
    }

    private func overlayPoint(x: Double, y: Double) -> CGPoint {
        // (x,y) en puntos de pantalla globales con origen ARRIBA-IZQUIERDA → coords locales del overlay (todas las pantallas).
        return CGPoint(x: CGFloat(x) - virtualFrame.minX, y: primaryHeight - CGFloat(y) - virtualFrame.minY)
    }

    private func showNow() {
        if !cursorVisible {
            cursorVisible = true
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.14)
            cursorLayer.opacity = 1
            CATransaction.commit()
        }
    }

    func hideNow() {
        if cursorVisible {
            cursorVisible = false
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.16)
            cursorLayer.opacity = 0
            CATransaction.commit()
        }
        removeChip()
    }

    // MARK: animaciones

    private func moveCursor(x: Double, y: Double, durationMs: Double?) -> Double {
        beginActivity()
        let pt = overlayPoint(x: x, y: y)
        let old = cursorLayer.position
        let dist = Double(hypot(pt.x - old.x, pt.y - old.y))
        if dist < 1.5 {
            cursorLayer.removeAnimation(forKey: "agentMove")
            cursorLayer.position = pt
            currentPos = pt
            return 0.03
        }
        if let ms = durationMs {
            // duración explícita (pruebas)
            let dur = max(0.02, min(1.2, ms / 1000.0))
            let anim = CABasicAnimation(keyPath: "position")
            anim.fromValue = NSValue(point: old)
            anim.toValue = NSValue(point: pt)
            anim.duration = dur
            anim.timingFunction = FXOverlay.easeOut
            cursorLayer.position = pt
            cursorLayer.add(anim, forKey: "agentMove")
            currentPos = pt
            return dur + 0.02
        }
        // Movimiento ágil y directo: ease-out corto según distancia (60–240 ms), sin cola larga de resorte.
        // El clic real ocurre en paralelo; el pulso visual se dibuja cuando ambos terminan.
        let dur = min(0.24, max(0.07, 0.05 + dist / 2200.0))
        let anim = CABasicAnimation(keyPath: "position")
        anim.fromValue = NSValue(point: old)
        anim.toValue = NSValue(point: pt)
        anim.duration = dur
        anim.timingFunction = FXOverlay.easeOut
        cursorLayer.position = pt
        cursorLayer.add(anim, forKey: "agentMove")
        currentPos = pt
        return dur + 0.01
    }

    private func ringPulse(at pt: CGPoint, color: NSColor) {
        let radius: CGFloat = 16
        let ring = CAShapeLayer()
        ring.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
        ring.position = pt
        ring.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2), transform: nil)
        ring.fillColor = NSColor.clear.cgColor
        ring.strokeColor = color.cgColor
        ring.lineWidth = 3.2
        ring.opacity = 0
        rootLayer.addSublayer(ring)

        let dr: CGFloat = 5
        let dot = CAShapeLayer()
        dot.bounds = CGRect(x: 0, y: 0, width: dr * 2, height: dr * 2)
        dot.position = pt
        dot.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: dr * 2, height: dr * 2), transform: nil)
        dot.fillColor = color.cgColor
        dot.opacity = 0.95
        rootLayer.addSublayer(dot)

        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.35; scale.toValue = 1.9
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1.0; fade.toValue = 0.0
        let group = CAAnimationGroup()
        group.animations = [scale, fade]
        group.duration = 0.5
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ring.add(group, forKey: "pulse")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { ring.removeFromSuperlayer() }

        let shrink = CABasicAnimation(keyPath: "transform.scale")
        shrink.fromValue = 1.0; shrink.toValue = 0.4
        let dotFade = CABasicAnimation(keyPath: "opacity")
        dotFade.fromValue = 0.95; dotFade.toValue = 0.0
        let g2 = CAAnimationGroup()
        g2.animations = [shrink, dotFade]
        g2.duration = 0.42
        g2.timingFunction = CAMediaTimingFunction(name: .easeOut)
        dot.add(g2, forKey: "dotpulse")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { dot.removeFromSuperlayer() }
    }

    private func pulse(x: Double, y: Double, button: String, count: Int, delay: Double = 0) {
        beginActivity()
        let pt = overlayPoint(x: x, y: y)
        let color: NSColor
        switch button.lowercased() {
        case "right", "derecho": color = NSColor.systemOrange
        case "middle", "central", "medio": color = NSColor.systemTeal
        default: color = NSColor(calibratedRed: 0.24, green: 0.53, blue: 1.0, alpha: 1.0)
        }
        let n = max(1, min(3, count))
        for i in 0..<n {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + Double(i) * 0.14) { [weak self] in
                self?.ringPulse(at: pt, color: color)
            }
        }
    }

    private func removeChip() {
        chipWork?.cancel(); chipWork = nil
        chipLayer?.removeFromSuperlayer()
        chipLayer = nil
    }

    private func chip(_ text: String, duration: TimeInterval) {
        beginActivity()
        removeChip()
        let display = text.count > 64 ? String(text.prefix(64)) + "…" : text
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let tsize = (display as NSString).size(withAttributes: attrs)
        let padX: CGFloat = 9, padY: CGFloat = 5
        let w = min(300, ceil(tsize.width) + padX * 2)
        let h = ceil(tsize.height) + padY * 2

        let bubble = CALayer()
        bubble.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        var cx = currentPos.x + 18 + w / 2
        var cy = currentPos.y - 22 - h / 2
        let rb = rootLayer.bounds
        cx = min(max(cx, w / 2 + 6), rb.width - w / 2 - 6)
        cy = min(max(cy, h / 2 + 6), rb.height - h / 2 - 6)
        bubble.position = CGPoint(x: cx, y: cy)
        bubble.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 0.9).cgColor
        bubble.cornerRadius = 8
        bubble.borderWidth = 1
        bubble.borderColor = NSColor(calibratedWhite: 1, alpha: 0.18).cgColor
        bubble.shadowColor = NSColor.black.cgColor
        bubble.shadowOpacity = 0.3
        bubble.shadowRadius = 5
        bubble.shadowOffset = CGSize(width: 0, height: -2)
        bubble.opacity = 0

        let tl = CATextLayer()
        tl.string = display
        tl.font = font
        tl.fontSize = 12
        tl.contentsScale = 2
        tl.alignmentMode = .left
        tl.truncationMode = .end
        tl.isWrapped = false
        tl.foregroundColor = NSColor.white.cgColor
        tl.frame = CGRect(x: padX, y: padY - 0.5, width: w - padX * 2, height: h - padY * 2)
        bubble.addSublayer(tl)
        rootLayer.addSublayer(bubble)
        chipLayer = bubble
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.12)
        bubble.opacity = 1
        CATransaction.commit()

        let work = DispatchWorkItem { [weak self, weak bubble] in
            guard let self = self, let b = bubble else { return }
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.25)
            b.opacity = 0
            CATransaction.commit()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                b.removeFromSuperlayer()
                if self.chipLayer === b { self.chipLayer = nil }
            }
        }
        chipWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    private func formatKey(_ key: String, _ mods: [String]) -> String {
        var parts: [String] = []
        for m in mods.map({ $0.lowercased() }) {
            switch m {
            case "cmd", "command", "meta": parts.append("⌘")
            case "shift": parts.append("⇧")
            case "alt", "option", "opt": parts.append("⌥")
            case "ctrl", "control": parts.append("⌃")
            default: break
            }
        }
        let k = key.lowercased()
        let map: [String: String] = [
            "return": "↩", "enter": "↩", "tab": "⇥", "escape": "⎋", "esc": "⎋", "space": "␣",
            "delete": "⌫", "backspace": "⌫", "forward_delete": "⌦", "delete_forward": "⌦",
            "left": "←", "right": "→", "up": "↑", "down": "↓", "pageup": "⇞", "pagedown": "⇟",
            "home": "↖", "end": "↘",
        ]
        let sym = map[k] ?? (key.count == 1 ? key.uppercased() : key.capitalized)
        parts.append(sym)
        return "⌨ " + parts.joined()
    }

    private func dragLine(fromX: Double, fromY: Double, toX: Double, toY: Double, durationMs: Double) -> Double {
        beginActivity()
        let a = overlayPoint(x: fromX, y: fromY)
        let b = overlayPoint(x: toX, y: toY)
        let dur = max(0.08, min(10.0, durationMs / 1000.0))
        cursorLayer.removeAnimation(forKey: "agentMove")
        cursorLayer.position = a
        currentPos = a

        let line = CAShapeLayer()
        let path = CGMutablePath()
        path.move(to: a)
        path.addLine(to: b)
        line.path = path
        line.strokeColor = NSColor(calibratedRed: 0.24, green: 0.53, blue: 1.0, alpha: 0.85).cgColor
        line.fillColor = NSColor.clear.cgColor
        line.lineWidth = 3
        line.lineCap = .round
        line.opacity = 0.9
        rootLayer.insertSublayer(line, below: cursorLayer)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.9
        fade.toValue = 0.0
        fade.beginTime = CACurrentMediaTime() + dur
        fade.duration = 0.45
        fade.isRemovedOnCompletion = false
        fade.fillMode = .forwards
        line.add(fade, forKey: "fade")
        DispatchQueue.main.asyncAfter(deadline: .now() + dur + 0.5) { line.removeFromSuperlayer() }

        let anim = CASpringAnimation(keyPath: "position")
        anim.fromValue = NSValue(point: a)
        anim.toValue = NSValue(point: b)
        anim.mass = 1
        anim.stiffness = 160
        anim.damping = 2.0 * 0.9 * sqrt(160)
        anim.duration = min(dur, anim.settlingDuration)
        cursorLayer.position = b
        cursorLayer.add(anim, forKey: "agentMove")
        currentPos = b
        return dur + 0.02
    }

    // MARK: anotaciones (círculos, cajas, flechas, etiquetas) que se desvanecen solas

    // Paleta serena (sin neones): pensada para leerse igual sobre ventanas claras y oscuras.
    private func noteColor(_ name: String?) -> NSColor {
        switch (name ?? "red").lowercased() {
        case "blue": return NSColor(srgbRed: 0.23, green: 0.51, blue: 0.96, alpha: 1)
        case "green": return NSColor(srgbRed: 0.06, green: 0.72, blue: 0.50, alpha: 1)
        case "yellow": return NSColor(srgbRed: 1.00, green: 0.69, blue: 0.13, alpha: 1)
        case "purple": return NSColor(srgbRed: 0.55, green: 0.36, blue: 0.96, alpha: 1)
        case "white": return .white
        case "black": return NSColor(srgbRed: 0.10, green: 0.10, blue: 0.12, alpha: 1)
        default: return NSColor(srgbRed: 1.00, green: 0.35, blue: 0.37, alpha: 1)
        }
    }

    // ease-out fuerte (emil-design-eng): entra rápido y se asienta sin rebote.
    private static let enterEase = CAMediaTimingFunction(controlPoints: 0.23, 1.0, 0.32, 1.0)

    /// Trazo nítido con sombra neutra sutil (nada de glow de color) y dibujado progresivo.
    private func strokeLayer(path: CGPath, bounds: CGRect, color: NSColor, width: CGFloat) -> CAShapeLayer {
        let s = CAShapeLayer()
        s.frame = bounds
        s.path = path
        s.fillColor = NSColor.clear.cgColor
        s.strokeColor = color.cgColor
        s.lineWidth = width
        s.lineCap = .round
        s.lineJoin = .round
        s.shadowColor = NSColor.black.cgColor
        s.shadowOpacity = 0.24
        s.shadowRadius = 3.5
        s.shadowOffset = CGSize(width: 0, height: -1)
        let draw = CABasicAnimation(keyPath: "strokeEnd")
        draw.fromValue = 0; draw.toValue = 1
        draw.duration = 0.28
        draw.timingFunction = Self.enterEase
        s.add(draw, forKey: "nebuDraw")
        return s
    }

    private func translucentFill(path: CGPath, bounds: CGRect, color: NSColor, alpha: CGFloat = 0.10) -> CAShapeLayer {
        let f = CAShapeLayer()
        f.frame = bounds
        f.path = path
        f.fillColor = color.withAlphaComponent(alpha).cgColor
        f.strokeColor = NSColor.clear.cgColor
        return f
    }

    private func registerAnnotation(_ layer: CALayer, duration: TimeInterval, popIn: Bool = true, scaleFrom: CGFloat = 0.985) {
        layer.opacity = 1
        rootLayer.insertSublayer(layer, below: cursorLayer)
        annotationLayers.append(layer)

        let fadeIn = CABasicAnimation(keyPath: "opacity")
        fadeIn.fromValue = 0; fadeIn.toValue = 1
        fadeIn.duration = 0.16
        fadeIn.timingFunction = Self.enterEase
        layer.add(fadeIn, forKey: "nebuIn")
        if popIn {
            let settle = CABasicAnimation(keyPath: "transform.scale")
            settle.fromValue = scaleFrom; settle.toValue = 1.0
            settle.duration = 0.20
            settle.timingFunction = Self.enterEase
            layer.add(settle, forKey: "nebuSettle")
        }

        let work = DispatchWorkItem { [weak self, weak layer] in
            guard let self = self, let l = layer else { return }
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.20)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
            l.opacity = 0
            CATransaction.commit()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) { [weak self, weak l] in
                guard let self = self, let l = l else { return }
                l.removeFromSuperlayer()
                self.annotationLayers.removeAll { $0 === l }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + max(1.5, duration), execute: work)
    }

    func clearAnnotations() {
        for l in annotationLayers { l.removeFromSuperlayer() }
        annotationLayers.removeAll()
    }

    /// Insignia circular numerada (1, 2, 3…) para explicaciones paso a paso.
    private func makeStepBadge(_ n: Int, color: NSColor) -> CALayer {
        let d: CGFloat = 22
        let b = CALayer()
        b.bounds = CGRect(x: 0, y: 0, width: d, height: d)
        b.backgroundColor = color.cgColor
        b.cornerRadius = d / 2
        b.borderWidth = 1.5
        b.borderColor = NSColor.white.withAlphaComponent(0.92).cgColor
        b.shadowColor = NSColor.black.cgColor
        b.shadowOpacity = 0.32
        b.shadowRadius = 4
        b.shadowOffset = CGSize(width: 0, height: -1)
        let rgb = color.usingColorSpace(.sRGB) ?? color
        let lum = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
        let fg = lum > 0.62 ? NSColor(calibratedWhite: 0.10, alpha: 1) : NSColor.white
        let tl = CATextLayer()
        tl.string = "\(n)"
        tl.font = NSFont.systemFont(ofSize: 12, weight: .bold)
        tl.fontSize = 12
        tl.contentsScale = 2
        tl.alignmentMode = .center
        tl.foregroundColor = fg.cgColor
        tl.frame = CGRect(x: 0, y: (d - 15) / 2 - 0.5, width: d, height: 15)
        b.addSublayer(tl)
        return b
    }

    private func annotate(_ body: [String: Any]) {
        func num(_ k: String) -> Double? {
            if let n = body[k] as? NSNumber { return n.doubleValue }
            if let s = body[k] as? String { return Double(s) }
            return nil
        }
        let type = (body["type"] as? String ?? "").lowercased()
        let color = noteColor(body["color"] as? String)
        let dur = max(1.5, min(30.0, (num("duration_ms") ?? 12000) / 1000.0))
        let stepNum = Int(num("_step") ?? 0)
        beginActivity()
        switch type {
        case "circle":
            guard let x = num("x"), let y = num("y") else { return }
            let r = max(14, min(600, num("radius") ?? 40))
            let pt = overlayPoint(x: x, y: y)
            let b = CGRect(x: 0, y: 0, width: r * 2, height: r * 2)
            let container = CALayer()
            container.bounds = b
            container.position = pt
            let ellipse = CGPath(ellipseIn: b.insetBy(dx: 1.5, dy: 1.5), transform: nil)
            container.addSublayer(translucentFill(path: ellipse, bounds: b, color: color, alpha: 0.09))
            container.addSublayer(strokeLayer(path: ellipse, bounds: b, color: color, width: 2.25))
            let inner = CAShapeLayer()
            inner.frame = b
            inner.path = CGPath(ellipseIn: b.insetBy(dx: 3.4, dy: 3.4), transform: nil)
            inner.fillColor = NSColor.clear.cgColor
            inner.strokeColor = NSColor.white.withAlphaComponent(0.28).cgColor
            inner.lineWidth = 0.8
            container.addSublayer(inner)
            if stepNum > 0 {
                let badge = makeStepBadge(stepNum, color: color)
                badge.position = CGPoint(x: r - r * 0.71, y: r + r * 0.71)
                container.addSublayer(badge)
            }
            registerAnnotation(container, duration: dur)
        case "box":
            guard let x = num("x"), let y = num("y") else { return }
            let rb = rootLayer.bounds
            let w = max(24, min(rb.width, num("width") ?? 120))
            let h = max(24, min(rb.height, num("height") ?? 60))
            let center = overlayPoint(x: x + w / 2, y: y + h / 2)
            let b = CGRect(x: 0, y: 0, width: w, height: h)
            let container = CALayer()
            container.bounds = b
            container.position = center
            let corner = min(12, min(w, h) * 0.22)
            let rect = b.insetBy(dx: 1.5, dy: 1.5)
            let path = CGPath(roundedRect: rect, cornerWidth: min(corner, rect.width / 2), cornerHeight: min(corner, rect.height / 2), transform: nil)
            container.addSublayer(translucentFill(path: path, bounds: b, color: color, alpha: 0.10))
            container.addSublayer(strokeLayer(path: path, bounds: b, color: color, width: 2.25))
            let inner = CAShapeLayer()
            inner.frame = b
            let rect2 = b.insetBy(dx: 3.0, dy: 3.0)
            inner.path = CGPath(roundedRect: rect2, cornerWidth: min(max(1, corner - 1.2), rect2.width / 2), cornerHeight: min(max(1, corner - 1.2), rect2.height / 2), transform: nil)
            inner.fillColor = NSColor.clear.cgColor
            inner.strokeColor = NSColor.white.withAlphaComponent(0.26).cgColor
            inner.lineWidth = 0.8
            container.addSublayer(inner)
            if stepNum > 0 {
                let badge = makeStepBadge(stepNum, color: color)
                badge.position = CGPoint(x: 0, y: h)
                container.addSublayer(badge)
            }
            registerAnnotation(container, duration: dur)
        case "arrow":
            guard let x1 = num("x"), let y1 = num("y"), let x2 = num("to_x"), let y2 = num("to_y") else { return }
            let a = overlayPoint(x: x1, y: y1), bpt = overlayPoint(x: x2, y: y2)
            let container = CALayer()
            container.frame = rootLayer.bounds
            let dx = bpt.x - a.x, dy = bpt.y - a.y
            let len = max(1, hypot(dx, dy))
            let ux = dx / len, uy = dy / len
            let headLen: CGFloat = min(18, max(12, len * 0.26))
            let headHalf: CGFloat = min(9, max(6, headLen * 0.5))
            let linePath = CGMutablePath()
            linePath.move(to: a)
            linePath.addLine(to: CGPoint(x: bpt.x - ux * (headLen - 1.5), y: bpt.y - uy * (headLen - 1.5)))
            container.addSublayer(strokeLayer(path: linePath, bounds: rootLayer.bounds, color: color, width: 2.4))
            // Punto de origen pequeño
            let dotSize: CGFloat = 6.5
            let dot = CAShapeLayer()
            dot.frame = CGRect(x: a.x - dotSize / 2, y: a.y - dotSize / 2, width: dotSize, height: dotSize)
            dot.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: dotSize, height: dotSize), transform: nil)
            dot.fillColor = color.cgColor
            dot.strokeColor = NSColor.white.withAlphaComponent(0.8).cgColor
            dot.lineWidth = 1.0
            dot.shadowColor = NSColor.black.cgColor
            dot.shadowOpacity = 0.22
            dot.shadowRadius = 2.5
            dot.shadowOffset = CGSize(width: 0, height: -1)
            container.addSublayer(dot)
            // Cabeza de flecha limpia
            let head = CGMutablePath()
            head.move(to: bpt)
            head.addLine(to: CGPoint(x: bpt.x - ux * headLen - uy * headHalf, y: bpt.y - uy * headLen + ux * headHalf))
            head.addLine(to: CGPoint(x: bpt.x - ux * headLen * 0.76, y: bpt.y - uy * headLen * 0.76))
            head.addLine(to: CGPoint(x: bpt.x - ux * headLen + uy * headHalf, y: bpt.y - uy * headLen - ux * headHalf))
            head.closeSubpath()
            let headLayer = CAShapeLayer()
            headLayer.frame = rootLayer.bounds
            headLayer.path = head
            headLayer.fillColor = color.cgColor
            headLayer.strokeColor = color.cgColor
            headLayer.lineWidth = 1.6
            headLayer.lineJoin = .round
            headLayer.shadowColor = NSColor.black.cgColor
            headLayer.shadowOpacity = 0.24
            headLayer.shadowRadius = 3
            headLayer.shadowOffset = CGSize(width: 0, height: -1)
            let headIn = CABasicAnimation(keyPath: "opacity")
            headIn.fromValue = 0; headIn.toValue = 1
            headIn.duration = 0.14
            headIn.beginTime = CACurrentMediaTime() + 0.14
            headIn.fillMode = .backwards
            headIn.timingFunction = Self.enterEase
            headLayer.add(headIn, forKey: "nebuHeadIn")
            container.addSublayer(headLayer)
            if stepNum > 0 {
                let badge = makeStepBadge(stepNum, color: color)
                badge.position = CGPoint(x: a.x - 14, y: a.y + 14)
                container.addSublayer(badge)
            }
            registerAnnotation(container, duration: dur, popIn: false)
        case "label":
            guard let x = num("x"), let y = num("y") else { return }
            let rawText = (body["text"] as? String) ?? ""
            guard !rawText.isEmpty else { return }
            let text = stepNum > 0 ? "\(stepNum). \(rawText)" : rawText
            let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
            let tsize = (text as NSString).size(withAttributes: [.font: font])
            let dotSize: CGFloat = 6, gap: CGFloat = 7, padL: CGFloat = 11, padR: CGFloat = 12, padY: CGFloat = 7
            let w = min(360, ceil(tsize.width) + padL + dotSize + gap + padR)
            let h = ceil(tsize.height) + padY * 2
            let pt = overlayPoint(x: x, y: y)
            let container = CALayer()
            container.bounds = CGRect(x: 0, y: 0, width: w, height: h)
            var cx = pt.x, cy = pt.y + 16 + h / 2
            let rb = rootLayer.bounds
            cx = min(max(cx, w / 2 + 8), rb.width - w / 2 - 8)
            cy = min(max(cy, h / 2 + 8), rb.height - h / 2 - 8)
            container.position = CGPoint(x: cx, y: cy)
            container.backgroundColor = NSColor(srgbRed: 0.09, green: 0.09, blue: 0.10, alpha: 0.92).cgColor
            container.cornerRadius = 8
            container.borderWidth = 0.8
            container.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor
            container.shadowColor = NSColor.black.cgColor
            container.shadowOpacity = 0.30
            container.shadowRadius = 8
            container.shadowOffset = CGSize(width: 0, height: -2)
            let dotLayer = CAShapeLayer()
            dotLayer.frame = CGRect(x: padL, y: (h - dotSize) / 2, width: dotSize, height: dotSize)
            dotLayer.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: dotSize, height: dotSize), transform: nil)
            dotLayer.fillColor = color.cgColor
            container.addSublayer(dotLayer)
            let tl = CATextLayer()
            tl.string = text
            tl.font = font
            tl.fontSize = 13
            tl.contentsScale = 2
            tl.alignmentMode = .left
            tl.truncationMode = .end
            tl.isWrapped = false
            tl.foregroundColor = NSColor.white.cgColor
            let tx = padL + dotSize + gap
            tl.frame = CGRect(x: tx, y: (h - ceil(tsize.height)) / 2 - 0.5, width: w - tx - padR, height: ceil(tsize.height))
            container.addSublayer(tl)
            registerAnnotation(container, duration: dur, scaleFrom: 0.96)
        default:
            break
        }
    }

    /// Posición actual de la punta del cursor del agente en coordenadas de pantalla (origen arriba-izquierda).
    func pointerPosition() -> (x: Double, y: Double) {
        return (Double(currentPos.x + virtualFrame.minX), Double(primaryHeight - (currentPos.y + virtualFrame.minY)))
    }

    // MARK: router de endpoints /fx/*

    func handle(path: String, body: [String: Any], completion: @escaping ([String: Any]) -> Void) {
        func num(_ k: String) -> Double? {
            if let n = body[k] as? NSNumber { return n.doubleValue }
            if let s = body[k] as? String { return Double(s) }
            return nil
        }
        switch path {
        case "/fx/move":
            let pp = pointerPosition()
            let x = num("x") ?? pp.x
            let y = num("y") ?? pp.y
            let delay = moveCursor(x: x, y: y, durationMs: num("duration_ms"))
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { completion(["ok": true]) }
        case "/fx/show":
            if active { showNow() }
            completion(["ok": true, "active": active])
        case "/fx/click":
            let pp = pointerPosition()
            let x = num("x") ?? pp.x
            let y = num("y") ?? pp.y
            pulse(x: x, y: y, button: (body["button"] as? String) ?? "left", count: Int(num("count") ?? 1))
            completion(["ok": true])
        case "/fx/type":
            let text = (body["text"] as? String) ?? ""
            let flat = text.replacingOccurrences(of: "\n", with: " ⏎ ")
            let dur = max(1.8, min(4.0, 1.4 + Double(flat.count) * 0.05))
            chip("⌨ " + flat, duration: dur)
            completion(["ok": true])
        case "/fx/key":
            let key = (body["key"] as? String) ?? ""
            let mods = (body["modifiers"] as? [String]) ?? []
            chip(formatKey(key, mods), duration: 1.5)
            completion(["ok": true])
        case "/fx/scroll":
            let dy = num("dy") ?? 0
            let dx = num("dx") ?? 0
            var parts: [String] = []
            if dy != 0 { parts.append("\(dy > 0 ? "↑" : "↓") \(Int(abs(dy).rounded()))") }
            if dx != 0 { parts.append("\(dx > 0 ? "→" : "←") \(Int(abs(dx).rounded()))") }
            chip("Scroll " + parts.joined(separator: " "), duration: 1.2)
            completion(["ok": true])
        case "/fx/drag":
            let delay = dragLine(fromX: num("from_x") ?? 0, fromY: num("from_y") ?? 0,
                                 toX: num("to_x") ?? 0, toY: num("to_y") ?? 0,
                                 durationMs: num("duration_ms") ?? 400)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { completion(["ok": true]) }
        case "/fx/hide":
            hideNow()
            completion(["ok": true])
        case "/fx/stop":
            endActivity()
            completion(["ok": true])
        case "/fx/syshide":
            reinforceSystemCursorHidden()
            completion(["ok": true])
        case "/fx/label":
            let text = (body["text"] as? String) ?? ""
            let ms = num("duration_ms") ?? 1400
            if !text.isEmpty { chip(text, duration: max(0.9, min(6.0, ms / 1000.0))) }
            completion(["ok": true])
        case "/fx/annotate":
            annotate(body)
            completion(["ok": true])
        case "/fx/annotate_steps":
            let steps = (body["steps"] as? [[String: Any]]) ?? []
            if steps.isEmpty { completion(["ok": false, "error": "steps vacío"]); return }
            let gap = max(0.15, min(3.0, (num("gap_ms") ?? 750) / 1000.0))
            let dur = num("duration_ms") ?? 14000
            for (i, st) in steps.prefix(8).enumerated() {
                var b = st
                b["duration_ms"] = dur
                b["_step"] = i + 1
                DispatchQueue.main.asyncAfter(deadline: .now() + gap * Double(i)) { [weak self] in self?.annotate(b) }
            }
            completion(["ok": true, "steps": min(steps.count, 8)])
        case "/fx/clear_annotations":
            clearAnnotations()
            completion(["ok": true])
        default:
            completion(["ok": false, "error": "fx desconocido"])
        }
    }
}

