import AppKit
import QuartzCore

// MARK: - Confeti y flash de detective (overlays ligeros, sin interacción de ratón)

/// Ventana transparente a pantalla completa para confeti (CAEmitterLayer, GPU, se oculta sola).
final class ConfettiOverlay {
    static let shared = ConfettiOverlay()
    private var panel: NSPanel?
    private var emitter: CAEmitterLayer?
    private var hideWork: DispatchWorkItem?

    private init() {}

    private func screenUnion() -> NSRect {
        let screens = NSScreen.screens
        guard let first = screens.first else { return NSRect(x: 0, y: 0, width: 1280, height: 800) }
        return screens.dropFirst().reduce(first.frame) { $0.union($1.frame) }
    }

    private func particleImage(_ color: NSColor, round: Bool, w: Int = 10, h: Int = 14) -> CGImage? {
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: cs, bitmapInfo: info) else { return nil }
        ctx.setFillColor(color.cgColor)
        if round {
            ctx.fillEllipse(in: CGRect(x: 0, y: 0, width: w, height: h))
        } else {
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.35).cgColor)
            ctx.fill(CGRect(x: 1, y: h / 2, width: w - 2, height: 2))
        }
        return ctx.makeImage()
    }

    /// Lanza una ráfaga de confeti en un punto de pantalla (coordenadas Cocoa, origen abajo-izquierda).
    func burst(at screenPoint: NSPoint, count: Int = 110, duration: TimeInterval = 2.4) {
        let union = screenUnion()
        let w = max(1, union.width), h = max(1, union.height)
        if panel == nil {
            let p = NSPanel(contentRect: NSRect(origin: union.origin, size: union.size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            p.isReleasedWhenClosed = false
            p.title = "Nebu confeti"
            let root = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))
            root.wantsLayer = true
            root.layer?.backgroundColor = NSColor.clear.cgColor
            p.contentView = root
            panel = p
        }
        guard let p = panel, let root = p.contentView else { return }
        hideWork?.cancel(); hideWork = nil
        p.setFrame(union, display: false)
        root.frame = NSRect(origin: .zero, size: NSSize(width: w, height: h))
        emitter?.removeFromSuperlayer()

        let em = CAEmitterLayer()
        em.frame = root.bounds
        em.emitterShape = .point
        em.emitterMode = .outline
        em.renderMode = .unordered
        em.emitterPosition = CGPoint(x: screenPoint.x - union.minX, y: screenPoint.y - union.minY)
        em.emitterSize = CGSize(width: 34, height: 14)
        em.birthRate = 1
        em.beginTime = CACurrentMediaTime()

        let colors: [NSColor] = [
            .systemPink, .systemTeal, .systemYellow, .systemGreen, .systemOrange,
            .systemPurple, .systemRed, .systemBlue, NSColor(calibratedRed: 0.65, green: 0.85, blue: 1, alpha: 1),
        ]
        var cells: [CAEmitterCell] = []
        for (i, col) in colors.enumerated() {
            guard let image = particleImage(col, round: i % 3 == 2) else { continue }
            let cell = CAEmitterCell()
            cell.contents = image
            cell.birthRate = max(2, Float(count) / 18.0)
            cell.lifetime = 2.0
            cell.lifetimeRange = 0.8
            cell.velocity = 330
            cell.velocityRange = 260
            cell.emissionRange = .pi * 2
            cell.yAcceleration = -420
            cell.xAcceleration = i % 2 == 0 ? 24 : -24
            cell.spin = 5
            cell.spinRange = 9
            cell.scale = 0.52
            cell.scaleRange = 0.30
            cell.alphaSpeed = -0.42
            cells.append(cell)
        }
        em.emitterCells = cells
        root.layer?.addSublayer(em)
        emitter = em

        p.alphaValue = 1
        p.orderFrontRegardless()

        // detener la emisión a los ~0.45 s y ocultar la ventana al terminar
        let stop = DispatchWorkItem { [weak em] in em?.birthRate = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: stop)
        let hide = DispatchWorkItem { [weak self, weak p] in
            guard let self = self else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.35
                p?.animator().alphaValue = 0
            }, completionHandler: {
                p?.orderOut(nil)
                self.emitter?.removeFromSuperlayer()
                self.emitter = nil
            })
        }
        hideWork = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.8, duration), execute: hide)
    }

    func hideNow() {
        hideWork?.cancel(); hideWork = nil
        emitter?.removeFromSuperlayer(); emitter = nil
        panel?.orderOut(nil)
    }
}
