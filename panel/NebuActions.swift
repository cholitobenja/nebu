import AppKit
import QuartzCore

// MARK: - Panel de emotes y acciones de Nebu

/// Tecla visual de una acción/emote: fondo translúcido sobre el vidrio, emoji grande y etiqueta.
final class NebuActionTile: NSView {
    private let onTap: () -> Void
    private let emojiLabel: NSTextField
    private let titleLabel: NSTextField
    private var hovering = false
    private var pressing = false
    private var tracking: NSTrackingArea?

    init(emoji: String, title: String, onClick: @escaping () -> Void) {
        self.onTap = onClick
        let e = NSTextField(labelWithString: emoji)
        e.font = NSFont.systemFont(ofSize: 22)
        e.alignment = .center
        e.textColor = .white
        self.emojiLabel = e
        let t = NSTextField(labelWithString: title)
        t.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        t.alignment = .center
        t.textColor = .white
        t.shadow = textShadow(alpha: 0.82, blur: 2.6)
        t.lineBreakMode = .byTruncatingTail
        self.titleLabel = t
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.borderWidth = 1
        layer?.borderColor = NSColor(calibratedWhite: 1.0, alpha: 0.18).cgColor
        layer?.backgroundColor = NSColor(calibratedWhite: 1.0, alpha: 0.06).cgColor
        layer?.masksToBounds = true
        addSubview(emojiLabel)
        addSubview(titleLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        emojiLabel.frame = NSRect(x: 4, y: bounds.height - 31, width: max(0, bounds.width - 8), height: 27)
        titleLabel.frame = NSRect(x: 3, y: 5, width: max(0, bounds.width - 6), height: 14)
    }

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // `point` llega en coordenadas del superview: delegamos en super para respetar el frame y
    // devolvemos la tecla completa (así los clics sobre las etiquetas también activan la acción).
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tr = tracking { removeTrackingArea(tr) }
        let tr = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(tr)
        tracking = tr
    }

    private func updateFill() {
        let alpha: CGFloat = pressing ? 0.20 : (hovering ? 0.13 : 0.06)
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.10)
        layer?.backgroundColor = NSColor(calibratedWhite: 1.0, alpha: alpha).cgColor
        CATransaction.commit()
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; updateFill() }
    override func mouseExited(with event: NSEvent) { hovering = false; pressing = false; updateFill() }
    override func mouseDown(with event: NSEvent) { pressing = true; updateFill() }
    override func mouseUp(with event: NSEvent) {
        let wasPressing = pressing
        pressing = false
        updateFill()
        guard wasPressing else { return }
        let p = convert(event.locationInWindow, from: nil)
        if bounds.contains(p) { onTap() }
    }
}

extension PanelController {
    static let nebuActionItems: [(emoji: String, title: String, kind: String)] = [
        ("🕺", "Bailar", "command_baila"),
        ("🏃", "Correr", "command_corre"),
        ("🚀", "Volar", "command_vuela"),
        ("👑", "Rey", "command_rey"),
        ("🍔", "Hambre", "hambre"),
        ("☕", "Café", "cafe"),
        ("😴", "Dormir", "dormir"),
        ("🎉", "Fiesta", "party"),
        ("📦", "Atrapar", "download"),
        ("🕵️", "Detective", "detective_emote"),
        ("🤸", "Salto mortal", "mortal"),
        ("💨", "Atrapame", "atrapame"),
    ]

    @objc func toggleActionsPanel() {
        if actionsPanel?.isVisible == true { hideActionsPanel() } else { showActionsPanel() }
    }

    @objc func closeActionsPanel() { hideActionsPanel() }

    func showActionsPanel() {
        hideActionsPanel()
        let W: CGFloat = 308, H: CGFloat = 296
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: W, height: H),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovable = false
        p.isReleasedWhenClosed = false
        p.title = "Acciones de Nebu"

        let root = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))
        root.wantsLayer = true
        p.contentView = root
        let glass = makeClearGlass(corner: 24)
        glass.frame = root.bounds
        glass.autoresizingMask = [.width, .height]
        root.addSubview(glass)

        let title = NSTextField(labelWithString: "Acciones de Nebu")
        title.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        title.textColor = .white
        title.shadow = textShadow(alpha: 0.85, blur: 3.0)
        title.frame = NSRect(x: 16, y: H - 33, width: W - 60, height: 18)
        root.addSubview(title)

        let close = makeIconButton("xmark", "Cerrar", #selector(closeActionsPanel))
        close.contentTintColor = NSColor.white.withAlphaComponent(0.86)
        close.frame = NSRect(x: W - 36, y: H - 36, width: 26, height: 26)
        root.addSubview(close)

        let pad: CGFloat = 14, gap: CGFloat = 8, tileW: CGFloat = (W - 28 - 16) / 3, tileH: CGFloat = 52
        let gridTop = H - 48
        let items = PanelController.nebuActionItems
        for (i, item) in items.enumerated() {
            let col = i % 3, row = i / 3
            let x = pad + CGFloat(col) * (tileW + gap)
            let y = gridTop - CGFloat(row + 1) * tileH - CGFloat(row) * gap
            let tile = NebuActionTile(emoji: item.emoji, title: item.title) { [weak self] in
                self?.handleNebuActionTileTapped(item.kind)
            }
            tile.frame = NSRect(x: x, y: y, width: tileW, height: tileH)
            root.addSubview(tile)
        }

        // Colocar al lado de Nebu sin taparlo (preferencia: izquierda; si no cabe, derecha; si no, encima).
        let vf = (window?.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let mf = window?.frame ?? NSRect(x: vf.midX, y: vf.midY, width: 157, height: 149)
        var x: CGFloat
        if mf.minX - W - 12 >= vf.minX + 8 {
            x = mf.minX - W - 12
        } else if mf.maxX + 12 + W <= vf.maxX - 8 {
            x = mf.maxX + 12
        } else {
            x = min(max(mf.midX - W / 2, vf.minX + 8), vf.maxX - W - 8)
        }
        var y = mf.maxY - H
        if y + H > vf.maxY - 8 { y = vf.maxY - H - 8 }
        if y < vf.minY + 8 { y = vf.minY + 8 }
        p.setFrameOrigin(NSPoint(x: x, y: y))
        p.orderFrontRegardless()
        actionsPanel = p

        // Clic fuera del panel (o en otra app) lo cierra; clic en el botón que lo abre lo deja alternar.
        actionsGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.hideActionsPanel()
        }
        actionsLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] ev in
            guard let self = self, let ap = self.actionsPanel, ap.isVisible else { return ev }
            let loc = NSEvent.mouseLocation
            if ap.frame.contains(loc) || self.nebuActionsTogglePoint(loc) { return ev }
            self.hideActionsPanel()
            return ev
        }
    }

    private func nebuActionsTogglePoint(_ loc: NSPoint) -> Bool {
        guard let win = window else { return false }
        for b in [actionsButton, headerActionsButton] {
            guard let b = b, !b.isHidden, b.window === win else { continue }
            let rWin = b.convert(b.bounds, to: nil)
            let rScreen = win.convertToScreen(rWin)
            if rScreen.insetBy(dx: -2, dy: -2).contains(loc) { return true }
        }
        return false
    }

    func hideActionsPanel() {
        if let m = actionsGlobalMonitor { NSEvent.removeMonitor(m); actionsGlobalMonitor = nil }
        if let m = actionsLocalMonitor { NSEvent.removeMonitor(m); actionsLocalMonitor = nil }
        actionsPanel?.orderOut(nil)
        actionsPanel = nil
    }

    func handleNebuActionTileTapped(_ kind: String) {
        hideActionsPanel()
        if isExpanded { setExpanded(false) }
        handleReactionEvent(kind)
    }
}
