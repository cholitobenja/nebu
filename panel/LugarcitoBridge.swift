import AppKit

// MARK: - Puente entre el panel principal y el lugarcito (Rinconera Rincón)

extension PanelController {

    /// Centro en pantalla de la caja canónica de Nebu (cuando está colapsado y visible).
    func petOrbCenterScreen() -> NSPoint? {
        guard let win = window, let orb = orbContainer else { return nil }
        let r = win.convertToScreen(orb.frame)
        return NSPoint(x: r.midX, y: r.midY)
    }

    /// Oculta a Nebu del panel mientras está en la mano (el overlay de agarre lo dibuja).
    func hidePetForGrab() {
        orbHiddenForGrab = true
        orbContainer?.isHidden = true
    }

    /// El usuario soltó a Nebu fuera de la zona viniendo del panel: reaparece suavemente donde estaba.
    func returnPetAfterGrabFailed() {
        orbHiddenForGrab = false
        if !isDockedAtHome && !isExpanded { orbContainer?.isHidden = false }
        updateHitRegion()
        restorePanelAlpha()
    }

    /// Click corto sobre la mascota del panel: conserva el comportamiento de siempre
    /// (cicla el nivel de esfuerzo; triple clic = fiesta).
    func handlePetClickFromOverlay() {
        nebuHandlePetClick()
    }

    /// Terminó cualquier gesto de agarre (sin importar el resultado).
    func petGrabDidEnd() {
        updateHitRegion()
        restorePanelAlpha()
    }

    /// Nebu se acomodó en el lugarcito: el panel queda solo con su píldora (sin mascota).
    func dockToLugarcito(_ box: LugarcitoBox) {
        guard !LugarcitoController.shared.isGrabBusy else { return }
        LugarcitoController.shared.unstoreIfNeeded()
        pillCenterBeforeZoom = nil
        if isExpanded { setExpanded(false) }
        if !isDockedAtHome {
            // la píldora se queda donde estaba, ahora como ventana suelta
            if window != nil, collapsedPillFrame.width > 0 {
                let ps = window.convertToScreen(collapsedPillFrame)
                dockedPillCenter = NSPoint(x: ps.midX, y: ps.midY)
            }
        }
        isDockedAtHome = true
        orbHiddenForGrab = false
        pendingExpandedFrame = nil
        pendingPillCenterAfterCollapse = nil
        layoutViews()
        updateHitRegion()
        savePosition()
        LugarcitoController.shared.showPetInBox(box, landing: true)
    }

    /// Ya estaba anidado y lo soltaron en otra cajita (u otra vez en la misma).
    func switchDockedBox(to box: LugarcitoBox) {
        guard isDockedAtHome else { dockToLugarcito(box); return }
        pendingExpandedFrame = nil
        pendingPillCenterAfterCollapse = nil
        LugarcitoController.shared.showPetInBox(box, landing: true)
        savePosition()
        updateHitRegion()
    }

    /// La pantalla donde vivía el lugarcito desapareció y Nebu se mudó a otra.
    func dockDisplayDidChange(to id: CGDirectDisplayID) {
        _ = id
        savePosition()
    }

    /// Lo sacaron del lugarcito y lo soltaron en el escritorio: vuelve a ser mascota flotante
    /// (con su píldora) centrada en `center`, siempre dentro de la pantalla.
    func undockAtPetCenter(_ center: NSPoint) {
        LugarcitoController.shared.clearDockedState()
        pillCenterBeforeZoom = nil
        isDockedAtHome = false
        orbHiddenForGrab = false
        pendingExpandedFrame = nil
        pendingPillCenterAfterCollapse = nil
        let orbCenterOffsetY = CANONICAL_PET_SIZE.height / 2 - CANONICAL_BELOW
        collapsedPetCX = center.x
        collapsedGroundY = center.y - orbCenterOffsetY
        if window != nil && !window.isVisible && !panelHiddenForShot { window.orderFrontRegardless() }
        layoutViews()
        if !isDockedAtHome {
            canonicalizeCollapsedAnchors()
            layoutViews()
        }
        updateHitRegion()
        savePosition()
        restorePanelAlpha()
    }

    /// Llamar a Nebu desde el menú o HTTP: se desancla y vuelve a su última posición flotante.
    func callNebuHome() {
        guard isDockedAtHome, !LugarcitoController.shared.isGrabBusy else { return }
        if isExpanded { setExpanded(false) }
        let orbCenterOffsetY = CANONICAL_PET_SIZE.height / 2 - CANONICAL_BELOW
        let center = NSPoint(x: collapsedPetCX, y: collapsedGroundY + orbCenterOffsetY)
        undockAtPetCenter(center)
    }

    /// Enviar a Nebu a su lugarcito sin arrastrar (menú / HTTP).
    func sendNebuHome() {
        guard !LugarcitoController.shared.isGrabBusy else { return }
        if isDockedAtHome { return }
        if LugarcitoController.shared.storing || LugarcitoController.shared.stored {
            LugarcitoController.shared.unstoreIfNeeded()
        }
        if isExpanded { setExpanded(false) }
        let center = petOrbCenterScreen() ?? NSPoint(x: effectivePetCX, y: effectiveGroundY)
        guard let box = LugarcitoController.shared.box(containing: center) ?? LugarcitoController.shared.primaryBox else { return }
        dockToLugarcito(box)
    }

    @objc func menuToggleLugarcito() {
        if isDockedAtHome { callNebuHome() } else { sendNebuHome() }
    }

    /// Click corto en Nebu anidado: saluda y abre/enfoca el panel justo encima de su rincón.
    func openFromLugarcito(_ box: LugarcitoBox) {
        if isExpanded {
            focusInputField()
            scheduleCollapse(seconds: 9)
            return
        }
        let vis = box.screen.visibleFrame
        let size = EXPANDED_SIZE
        let x = min(max(box.cardFrameScreen.midX - size.width / 2, vis.minX), max(vis.minX, vis.maxX - size.width))
        let y = min(max(box.cardFrameScreen.maxY + 10, vis.minY), max(vis.minY, vis.maxY - size.height))
        pendingExpandedFrame = NSRect(x: x, y: y, width: size.width, height: size.height)
        // Al colapsar, la píldora queda justo arriba del lugarcito.
        let pillW = collapsedPillWidth(screenWidth: vis.width)
        let pcx = min(max(box.cardFrameScreen.midX, vis.minX + pillW / 2), max(vis.minX + pillW / 2, vis.maxX - pillW / 2))
        let pcy = box.cardFrameScreen.maxY + 6 + 21
        pendingPillCenterAfterCollapse = NSPoint(x: pcx, y: pcy)
        setExpanded(true, focusInput: true)
    }

    /// Al arrancar la app: si Nebu quedó anidado en la sesión anterior, se restaura su rincón.
    func restoreLugarcitoIfDocked() {
        let ud = UserDefaults.standard
        pillCenterBeforeZoom = nil
        if LugarcitoController.shared.stored || ud.bool(forKey: "lugarcitoStored") {
            isDockedAtHome = false
            layoutViews()
            updateHitRegion()
            return
        }
        isDockedAtHome = true
        orbHiddenForGrab = false
        let defaultVis = targetScreenForAnchor(NSPoint(x: collapsedPetCX, y: collapsedGroundY))?.visibleFrame ?? (NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800))
        if ud.object(forKey: "lugarcitoPillX") != nil, ud.object(forKey: "lugarcitoPillY") != nil {
            dockedPillCenter = NSPoint(x: ud.double(forKey: "lugarcitoPillX"), y: ud.double(forKey: "lugarcitoPillY"))
        } else {
            dockedPillCenter = NSPoint(x: defaultVis.midX, y: defaultVis.maxY - 130)
        }
        let savedDisplay: CGDirectDisplayID? = ud.object(forKey: "lugarcitoDisplayID") != nil ? CGDirectDisplayID(ud.integer(forKey: "lugarcitoDisplayID")) : nil
        if let box = LugarcitoController.shared.boxForRestore(displayID: savedDisplay) {
            LugarcitoController.shared.showPetInBox(box, landing: false)
            layoutViews()
            updateHitRegion()
            savePosition()
            plog("lugarcito: restaurado en pantalla \(box.displayID)")
        } else {
            isDockedAtHome = false
            layoutViews()
            updateHitRegion()
        }
    }

    // MARK: - «Guarda tu pieza» y comandos locales

    /// Terminó la animación de guardar la pieza: la pieza ya desapareció y Nebu vuelve a su panel flotante.
    func finishStorePiece() {
        callNebuHome()
        UserDefaults.standard.set(false, forKey: "lugarcitoDocked")
        flashStatus("✨ Pieza guardada", seconds: 2.4)
        refreshUI()
    }

    @objc func menuStorePiece() {
        _ = LugarcitoController.shared.storePiece()
    }

    /// Comandos locales relacionados con el lugarcito. Devuelve la etiqueta para la píldora si lo manejó.
    func handleLugarcitoTextCommand(_ text: String) -> String? {
        let norm = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_CL")).lowercased()
        // Solo con posesivo «tu»: «tu pieza / tu lugarcito / tu habitación / tu rincón / tu cuarto / tu casita».
        // «guarda la pieza» o «abre el archivo» NO son del lugarcito: son el último archivo creado (los maneja el agente).
        let room = "(?:pieza|lugar|lugarcito|rincon|rinconera|habitacion|habitacioncita|cuarto|cuartito|casita|room|rinconcito)"
        let guarda = "\\bguarda(?:me|r)?\\s+tu\\s+\(room)\\b"
        if norm.range(of: guarda, options: .regularExpression) != nil {
            let lc = LugarcitoController.shared
            lugarcitoPendingStore?.cancel(); lugarcitoPendingStore = nil
            if lc.stored { return "✨ La pieza ya está guardada" }
            if lc.storing { return "✨ Guardando tu pieza…" }
            if lc.isDocked, lc.storePiece() { return "✨ Guardando tu pieza…" }
            // Si Nebu anda dando vueltas, primero lo llevamos a su rincón y a los pocos instantes guardamos la pieza.
            sendNebuHome()
            guard lc.isDocked else { return "Nebu no está en su pieza" }
            let work = DispatchWorkItem { [weak self] in
                self?.lugarcitoPendingStore = nil
                let lc2 = LugarcitoController.shared
                guard lc2.isDocked, !lc2.stored, !lc2.storing else { return }
                _ = lc2.storePiece()
                self?.refreshUI()
            }
            lugarcitoPendingStore = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: work)
            return "✨ Guardando tu pieza…"
        }
        let abre = "\\b(?:abre(?:me)?|abrir|muestra(?:me)?|mostrar)\\s+tu\\s+\(room)\\b"
        if norm.range(of: abre, options: .regularExpression) != nil {
            lugarcitoPendingStore?.cancel(); lugarcitoPendingStore = nil
            LugarcitoController.shared.unstoreIfNeeded()
            sendNebuHome()
            return "🏠 ¡Abriendo tu lugarcito!"
        }
        return nil
    }

    // MARK: - Agrandar la pieza (esquina superior izquierda)

    /// La pieza pasó a tamaño agrandado (o volvió al normal): mientras está agrandada, la píldora
    /// se aparta justo arriba de la habitación grande y al achicar vuelve a su sitio.
    func lugarcitoZoomDidChange(_ zoomedNow: Bool, box: LugarcitoBox?) {
        guard isDockedAtHome, let b = box ?? LugarcitoController.shared.zoomBox else { return }
        if zoomedNow {
            guard !isExpanded, pillCenterBeforeZoom == nil else { return }
            let c = b.visualCardFrameScreen
            let vis = b.screen.visibleFrame
            let pillW = collapsedPillWidth(screenWidth: vis.width)
            // Solo se aparta si la píldora quedaba encima de la pieza grande; si está lejos, se queda donde está.
            let pillFrame = NSRect(x: dockedPillCenter.x - pillW / 2, y: dockedPillCenter.y - 21, width: pillW, height: 42)
            guard pillFrame.insetBy(dx: -6, dy: -6).intersects(c) else { return }
            pillCenterBeforeZoom = dockedPillCenter
            let cx = min(max(c.midX, vis.minX + pillW / 2), max(vis.minX + pillW / 2, vis.maxX - pillW / 2))
            let cy = min(max(c.maxY + 6 + 21, vis.minY + 21), vis.maxY - 21)
            dockedPillCenter = NSPoint(x: cx, y: cy)
            pendingPillCenterAfterCollapse = nil
            layoutViews()
            updateHitRegion()
        } else {
            guard let prev = pillCenterBeforeZoom else { return }
            pillCenterBeforeZoom = nil
            dockedPillCenter = prev
            if !isExpanded {
                layoutViews()
                updateHitRegion()
            }
        }
    }
}
