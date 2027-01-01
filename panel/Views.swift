import AppKit
import QuartzCore

// MARK: - Vistas auxiliares

final class PassthroughLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class ClickButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
final class ActionButton: NSButton {
    var onAction: (() -> Void)?
    convenience init(title: String, fontSize: CGFloat = 11.5, fg: NSColor = .white, bg: NSColor = NSColor(white: 1, alpha: 0.12), onClick: @escaping () -> Void) {
        self.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        layer?.backgroundColor = bg.cgColor
        layer?.cornerRadius = 8
        let attr = NSAttributedString(string: title, attributes: [.foregroundColor: fg, .font: NSFont.systemFont(ofSize: fontSize, weight: .medium)])
        attributedTitle = attr
        alignment = .center
        onAction = onClick
        target = self
        action = #selector(fire)
    }
    @objc func fire() { onAction?() }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Píldora de Nebu con reacciones tipo Liquid Glass de Apple: se eleva suavemente al pasar el
/// puntero, se comprime al instante en mouseDown, rebota con un resorte al soltar (efecto
/// "interactive glass") y conserva las funciones de clic (abrir panel), arrastre y hover.
final class InteractivePillView: NSView {
    var onClick: (() -> Void)?
    var onHover: (() -> Void)?
    var onDragStart: (() -> Void)?
    var onDragMoved: ((CGFloat, CGFloat) -> Void)?
    var onDragEnd: (() -> Void)?
    private var tracking: NSTrackingArea?
    private var downPoint = NSPoint.zero
    private var down = false
    private var moved = false
    private var hovering = false
    private let dragThreshold: CGFloat = 3
    private let hoverScale: CGFloat = 1.045
    private let pressScale: CGFloat = 0.955

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    // Los botones internos (micrófono, acciones, pausa/detener) reciben su clic; cualquier otro
    // punto de la píldora lo maneja esta vista (así el primer clic sostenido también arrastra,
    // aunque la app no esté activa, sin que el vidrio se coma el mouseDown).
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let sup = superview, frame.contains(point) else { return nil }
        let local = convert(point, from: sup)
        for sub in subviews {
            if let b = sub as? ClickButton, !b.isHidden, b.frame.contains(local) { return b }
        }
        return self
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        onHover?()
        if !down { animateScale(to: hoverScale, bounce: false) }
    }
    override func mouseMoved(with event: NSEvent) { onHover?() }
    override func mouseExited(with event: NSEvent) {
        hovering = false
        if !down { animateScale(to: 1.0, bounce: false) }
    }

    override func mouseDown(with event: NSEvent) {
        down = true
        moved = false
        downPoint = NSEvent.mouseLocation
        setScaleImmediate(pressScale)
        onDragStart?()
    }
    override func mouseDragged(with event: NSEvent) {
        guard down else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - downPoint.x, dy = now.y - downPoint.y
        if !moved && hypot(dx, dy) >= dragThreshold { moved = true }
        if moved { onDragMoved?(dx, dy) }
    }
    override func mouseUp(with event: NSEvent) {
        guard down else { return }
        down = false
        // onDragStart se llama desde mouseDown (para que el primer arrastre funcione aunque la app no esté activa),
        // así que onDragEnd debe cerrarse SIEMPRE en mouseUp, también en un clic simple (si no, draggingPanel queda pegado).
        onDragEnd?()
        if !moved { onClick?() }
        animateScale(to: hovering ? hoverScale : 1.0, bounce: true)
    }

    /// El botón ya se soltó pero el mouseUp no llegó (p. ej. se perdió fuera de la ventana):
    /// cierra el arrastre sin disparar el clic.
    var pointerDown: Bool { down }
    func cancelStuckDrag() {
        guard down else { return }
        down = false
        onDragEnd?()
        animateScale(to: hovering ? hoverScale : 1.0, bounce: false)
    }

    /// Pulso breve de atención (p. ej. al encender el micrófono con el gesto desde otra app).
    func playAttentionPulse() {
        guard let lay = layer else { return }
        let a = CAKeyframeAnimation(keyPath: "transform")
        a.values = [centeredTransform(1.0), centeredTransform(1.075), centeredTransform(0.985), centeredTransform(1.03), centeredTransform(1.0)]
        a.keyTimes = [0, 0.26, 0.52, 0.76, 1]
        a.duration = 0.5
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        lay.add(a, forKey: "nebuPillPulse")
    }

    /// Transformación de escala alrededor del centro de la píldora (así el vidrio y su contenido
    /// se mueven como una sola pieza sin desplazar el ancla).
    private func centeredTransform(_ scale: CGFloat) -> CATransform3D {
        let cx = bounds.midX, cy = bounds.midY
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, cx, cy, 0)
        t = CATransform3DScale(t, scale, scale, 1)
        t = CATransform3DTranslate(t, -cx, -cy, 0)
        return t
    }
    private func setScaleImmediate(_ scale: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.transform = centeredTransform(scale)
        CATransaction.commit()
    }
    private func animateScale(to scale: CGFloat, bounce: Bool) {
        guard let lay = layer else { return }
        let to = centeredTransform(scale)
        let from = (lay.presentation() as? CALayer)?.transform ?? lay.transform
        lay.transform = to
        let anim = CASpringAnimation(keyPath: "transform")
        anim.fromValue = NSValue(caTransform3D: from)
        anim.toValue = NSValue(caTransform3D: to)
        anim.mass = 1.0
        if bounce {
            // Rebote de resorte al soltar el clic (interactive glass de Apple)
            anim.stiffness = 360
            anim.damping = 22
            anim.initialVelocity = 0
        } else {
            anim.stiffness = 320
            anim.damping = 30
            anim.initialVelocity = 0
        }
        anim.duration = anim.settlingDuration
        anim.isRemovedOnCompletion = true
        lay.add(anim, forKey: "nebuPillReaction")
    }
}

/// Tarjeta de lo que dice Nebu: se puede arrastrar para moverla y un clic (sin arrastrar) la oculta.
final class SpeechCardView: NSView {
    var onTap: (() -> Void)?
    var onDragStart: (() -> Void)?
    var onDragMove: (() -> Void)?
    var onDragEnd: (() -> Void)?
    /// Rueda/trackpad dentro de la tarjeta: solo hace algo si el texto es tan largo que no cupo entero
    /// en la pantalla (la tarjeta entonces se desplaza por dentro en vez de recortar el contenido).
    var onScroll: ((CGFloat) -> Void)?
    private var downPoint = NSPoint.zero
    private var startOrigin = NSPoint.zero
    private var mouseDown = false
    private var moved = false
    private let dragThreshold: CGFloat = 3

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Todos los clics dentro de la tarjeta los captura esta vista raíz (aunque haya texto/efecto encima).
    override func hitTest(_ point: NSPoint) -> NSView? {
        return super.hitTest(point) == nil ? nil : self
    }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }
    override func mouseDown(with event: NSEvent) {
        guard let w = window else { return }
        mouseDown = true
        moved = false
        downPoint = NSEvent.mouseLocation
        startOrigin = w.frame.origin
        onDragStart?()
        NSCursor.closedHand.set()
    }
    override func mouseDragged(with event: NSEvent) {
        guard mouseDown, let w = window else { return }
        let p = NSEvent.mouseLocation
        let dx = p.x - downPoint.x, dy = p.y - downPoint.y
        if !moved && hypot(dx, dy) >= dragThreshold { moved = true }
        guard moved else { return }
        w.setFrameOrigin(NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy))
        onDragMove?()
    }
    override func mouseUp(with event: NSEvent) {
        guard mouseDown else { return }
        mouseDown = false
        NSCursor.openHand.set()
        window?.invalidateCursorRects(for: self)
        if moved { onDragEnd?() } else { onTap?() }
    }
    var pointerDown: Bool { mouseDown }
    /// Cierra un arrastre cuyo mouseUp se perdió (sin ocultar la tarjeta).
    func cancelStuckDrag() {
        guard mouseDown else { return }
        mouseDown = false
        NSCursor.openHand.set()
        window?.invalidateCursorRects(for: self)
        if moved { onDragEnd?() }
    }
    override func rightMouseDown(with event: NSEvent) { onTap?() }
    override func scrollWheel(with event: NSEvent) {
        guard let onScroll = onScroll else { return }
        let dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 12
        onScroll(dy)
    }
}


final class NebuPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class OverlayView: NSView {
    var onClick: (() -> Void)?
    private var downScreenPoint: NSPoint?
    private var moved = false
    private var petPress = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL, .png, .tiff])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Deja pasar los clics sobre la píldora para que su vidrio reciba hover/press/click/arrastre
    // (reacciones nativas tipo Liquid Glass); el resto de la ventana sigue usando este overlay.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let c = PanelController.shared
        if !c.isExpanded, let g = c.pillGroup, !g.isHidden, g.frame.contains(point) { return nil }
        return super.hitTest(point)
    }

    // Arrastrar archivos o imágenes encima de Nebu (colapsado o expandido) los adjunta al mensaje.
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            PanelController.shared.handleDroppedFiles(urls)
            return true
        }
        if let img = NSImage(pasteboard: pb), img.size.width > 0, img.size.height > 0 {
            PanelController.shared.handleDroppedImage(img)
            return true
        }
        return false
    }

    private var hoverTracking: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = hoverTracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(t)
        hoverTracking = t
    }
    override func mouseEntered(with event: NSEvent) {
        PanelController.shared.panelHovered()
    }
    override func mouseMoved(with event: NSEvent) {
        PanelController.shared.panelHovered()
    }

    override func mouseDown(with event: NSEvent) {
        // Mientras hay un agarre/arrastre activo (p. ej. Nebu sacado de su lugarcito), el panel no
        // debe iniciar otro: evita que un clic en la píldora vieja interfiera con el agarre en curso.
        if LugarcitoController.shared.isGrabBusy { return }
        let loc = convert(event.locationInWindow, from: nil)
        // Click sostenido sobre Nebu: agarre de mascota (no arrastre de ventana).
        if !PanelController.shared.isExpanded && PanelController.shared.petHitContains(loc) {
            petPress = true
            downScreenPoint = nil
            moved = false
            LugarcitoController.shared.pressBegan(at: NSEvent.mouseLocation, source: .panel)
            return
        }
        petPress = false
        PanelController.shared.draggingPanel = true
        PanelController.shared.restorePanelAlpha()
        PanelController.shared.beginPanelDrag()
        downScreenPoint = NSEvent.mouseLocation
        moved = false
    }

    override func mouseDragged(with event: NSEvent) {
        if petPress {
            LugarcitoController.shared.pressMoved(at: NSEvent.mouseLocation)
            return
        }
        guard let down = downScreenPoint else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - down.x
        let dy = now.y - down.y
        if !moved && abs(dx) + abs(dy) > 2 { moved = true }
        if moved {
            // Arrastre por ancla: la mascota puede tocar cualquier borde; la píldora se desliza dentro de la pantalla.
            PanelController.shared.dragPanel(by: NSPoint(x: dx, y: dy))
        }
    }

    var pointerDown: Bool { petPress || downScreenPoint != nil }
    /// Limpia las banderas locales si el mouseUp se perdió (el controlador cierra el arrastre).
    func cancelStuckDrag() {
        petPress = false
        downScreenPoint = nil
        moved = false
    }

    override func mouseUp(with event: NSEvent) {
        if petPress {
            petPress = false
            downScreenPoint = nil
            LugarcitoController.shared.pressEnded(at: NSEvent.mouseLocation)
            return
        }
        if moved {
            PanelController.shared.finishPanelDrag()
        } else {
            onClick?()
        }
        downScreenPoint = nil
        PanelController.shared.draggingPanel = false
        PanelController.shared.updateHitRegion()
    }
}


/// Mini grafo de relaciones de memoria: nodos (recuerdos/resúmenes) y aristas por similitud.
final class MemoryGraphView: NSView {
    var nodes: [[String: Any]] = []
    var edges: [[String: Any]] = []
    override var isFlipped: Bool { true }

    private func colorFor(_ cat: String) -> NSColor {
        switch cat {
        case "preferencia": return .systemBlue
        case "proyecto": return .systemPurple
        case "persona": return .systemOrange
        case "rutina": return .systemGreen
        case "instalado": return .systemTeal
        case "resumen": return .systemPink
        default: return .secondaryLabelColor
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        NSColor.labelColor.withAlphaComponent(0.035).setFill()
        NSBezierPath(roundedRect: b, xRadius: 10, yRadius: 10).fill()
        NSColor.separatorColor.withAlphaComponent(0.35).setStroke()
        let border = NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        border.lineWidth = 1; border.stroke()
        let list = Array(nodes.prefix(14))
        if list.isEmpty {
            let t = "Sin relaciones todavía" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor]
            let sz = t.size(withAttributes: attrs)
            t.draw(at: NSPoint(x: (b.width - sz.width) / 2, y: (b.height - sz.height) / 2), withAttributes: attrs)
            return
        }
        let padX: CGFloat = 58, padTop: CGFloat = 40, padBottom: CGFloat = 44
        let cx = b.midX, cy = b.midY + 4
        let rx = max(30, b.width / 2 - padX), ry = max(24, (b.height - padTop - padBottom) / 2)
        var pos: [String: CGPoint] = [:]
        for (i, n) in list.enumerated() {
            let ang = -CGFloat.pi / 2 + CGFloat(i) * (2 * CGFloat.pi / CGFloat(max(1, list.count)))
            pos[(n["id"] as? String) ?? "\(i)"] = CGPoint(x: cx + cos(ang) * rx, y: cy + sin(ang) * ry)
        }
        // aristas
        for e in edges {
            guard let s = e["source"] as? String, let t = e["target"] as? String, let p1 = pos[s], let p2 = pos[t] else { continue }
            let w = max(0.6, min(2.2, CGFloat((e["weight"] as? NSNumber)?.doubleValue ?? 0.3) * 3.0))
            let path = NSBezierPath()
            path.move(to: p1); path.line(to: p2)
            path.lineWidth = w
            NSColor.controlAccentColor.withAlphaComponent(0.22).setStroke()
            path.stroke()
        }
        // nodos
        let r: CGFloat = 15
        for (i, n) in list.enumerated() {
            guard let p = pos[(n["id"] as? String) ?? "\(i)"] else { continue }
            let cat = (n["category"] as? String) ?? "otro"
            let col = colorFor(cat)
            let circle = NSBezierPath(ovalIn: NSRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            col.withAlphaComponent(0.85).setFill()
            circle.fill()
            NSColor.white.withAlphaComponent(0.75).setStroke()
            circle.lineWidth = 1.4
            circle.stroke()
            let kind = (n["kind"] as? String) ?? "memory"
            let glyph = kind == "summary" ? "S" : String((((n["label"] as? String) ?? "?").first.map(String.init) ?? "?")).uppercased()
            let ga: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .bold), .foregroundColor: NSColor.white]
            let gs = (glyph as NSString).size(withAttributes: ga)
            (glyph as NSString).draw(at: NSPoint(x: p.x - gs.width / 2, y: p.y - gs.height / 2), withAttributes: ga)
            let rawLabel = String(describing: n["label"] ?? cat).replacingOccurrences(of: "Preferencia del usuario: ", with: "")
            let label = rawLabel.count > 18 ? String(rawLabel.prefix(17)) + "…" : rawLabel
            let la: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9, weight: .medium), .foregroundColor: NSColor.labelColor]
            let ls = (label as NSString).size(withAttributes: la)
            let lx = min(max(p.x - ls.width / 2, 6), b.width - ls.width - 6)
            (label as NSString).draw(at: NSPoint(x: lx, y: p.y + r + 4), withAttributes: la)
        }
        if nodes.count > list.count {
            let more = "+\(nodes.count - list.count) nodos más" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9.5), .foregroundColor: NSColor.secondaryLabelColor]
            more.draw(at: NSPoint(x: 10, y: b.height - 16), withAttributes: attrs)
        }
    }
}
