import AppKit
import QuartzCore
import CoreAudio
import IOKit.ps

// MARK: - Reacciones, palabras clave, vigilantes y modo fiesta / atrapame

extension PanelController {

    // Duraciones de las animaciones extra (coinciden con scripts/extract-nebu-extras.py)
    static let nebuReactionDurations: [String: TimeInterval] = [
        "nebu_copia_feliz": 1.4, "nebu_copia_larga": 4.8, "nebu_atrapa": 2.4,
        "nebu_detective": 2.2, "nebu_hambre": 2.0, "nebu_fiesta": 1.6,
        "nebu_dormir": 2.8, "nebu_cafe": 1.8, "nebu_baila": 2.64,
        "nebu_pijama": 2.4, "nebu_bateria_baja": 2.8,
        "nebu_corre": 1.2, "nebu_vuela": 1.6, "nebu_rey": 2.2, "nebu_mortal": 0.96,
    ]

    // MARK: Configuración inicial

    func setupNebuReactions() {
        nebuClipboardChangeCount = NSPasteboard.general.changeCount
        nebuDownloadsSeen = [:]
        nebuDesktopSeen = []
        nebuWatchBusy = false
        nebuWatchInitialized = false
        nebuDesktopInitialized = false
        nebuLastActivity = Date()
        nebuWorkStart = Date()
        nebuLastBatteryPoll = 0
        nebuLastPomodoro = nil

        let ct = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in self?.nebuCheckClipboard() }
        RunLoop.main.add(ct, forMode: .common)
        nebuClipTimer = ct

        let wt = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in self?.nebuWatchTick() }
        RunLoop.main.add(wt, forMode: .common)
        nebuWatchTimer = wt

        let st = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in self?.nebuSlowTick() }
        RunLoop.main.add(st, forMode: .common)
        nebuSlowTimer = st

        // actividad del usuario para Pomodoro / pausas
        let actMask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel, .leftMouseDragged, .keyDown, .flagsChanged]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: actMask, handler: { [weak self] _ in self?.nebuMarkActivity() }) {
            nebuReactionMonitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: actMask, handler: { [weak self] ev in self?.nebuMarkActivity(); return ev }) {
            nebuReactionMonitors.append(l)
        }
        // movimientos rápidos del cursor sobre Nebu (modo atrapame)
        let swipeMask: NSEvent.EventTypeMask = [.mouseMoved]
        if let g2 = NSEvent.addGlobalMonitorForEvents(matching: swipeMask, handler: { [weak self] _ in self?.nebuCursorMoved(NSEvent.mouseLocation) }) {
            nebuReactionMonitors.append(g2)
        }
        if let l2 = NSEvent.addLocalMonitorForEvents(matching: swipeMask, handler: { [weak self] ev in self?.nebuCursorMoved(NSEvent.mouseLocation); return ev }) {
            nebuReactionMonitors.append(l2)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.nebuPollBattery(force: true)
            self?.nebuPollMusic()
        }
    }

    // MARK: Reacciones de animación (prioridad temporal sobre el bucle normal)

    func playNebuReaction(_ key: String, duration: TimeInterval? = nil, loop: Bool = true, tag: String = "reaction", pop: Bool = true) {
        guard nebuLayer != nil else { return }
        if isDockedAtHome {
            if tag == "music" || tag == "party" {
                // En su lugarcito Nebu está haciendo lo suyo: la música/fiesta ambiental no lo hace reaccionar.
                return
            }
            // Las reacciones manuales (emotes, palabras clave, comandos) se ven en su rincón.
            let d = duration ?? (loop ? 4.0 : (PanelController.nebuReactionDurations[key] ?? 3.0))
            LugarcitoController.shared.playExternalReaction(key: key, duration: d)
        }
        nebuReactionToken &+= 1
        let token = nebuReactionToken
        nebuReactionTimer?.cancel(); nebuReactionTimer = nil
        nebuReactionKey = key
        nebuReactionTag = tag
        nebuEvolving = false
        let dur = duration ?? (loop ? nil : PanelController.nebuReactionDurations[key])
        if loop {
            playNebuAnim(key, loop: true, pop: pop)
        } else {
            playNebuAnim(key, loop: false, pop: pop) { [weak self] in
                DispatchQueue.main.async {
                    guard let self = self, self.nebuReactionToken == token else { return }
                    self.finishNebuReaction(token)
                }
            }
        }
        if let d = dur {
            let work = DispatchWorkItem { [weak self] in
                guard let self = self, self.nebuReactionToken == token else { return }
                self.finishNebuReaction(token)
            }
            nebuReactionTimer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + d, execute: work)
        }
    }

    func finishNebuReaction(_ token: Int) {
        guard token == nebuReactionToken, nebuReactionKey != nil else { return }
        nebuReactionTimer?.cancel(); nebuReactionTimer = nil
        nebuReactionKey = nil
        nebuReactionTag = nil
        guard !nebuEvolving else { return }
        resumeNebuAfterReaction()
    }

    /// Invalida la reacción actual sin reanudar (el llamador decide qué reproducir después).
    func clearNebuReaction() {
        nebuReactionToken &+= 1
        nebuReactionTimer?.cancel(); nebuReactionTimer = nil
        nebuReactionKey = nil
        nebuReactionTag = nil
    }

    func resumeNebuAfterReaction() {
        guard nebuLayer != nil else { return }
        let desired = computeDesiredNebuMode()
        nebuMode = desired
        if desired == "idle" {
            if nebuPartyMode {
                playNebuReaction("nebu_fiesta", duration: nil, loop: true, tag: "party")
                return
            }
            if nebuMusicPlaying {
                playNebuReaction("nebu_baila", duration: nil, loop: true, tag: "music")
                return
            }
        }
        let key = nebuLoopKey(for: desired)
        if nebuLooping && nebuCurrentAnim == key { return }
        playNebuAnim(key, loop: true, pop: true)
    }

    // MARK: Entrada única de reacciones (HTTP /react, vigilantes y comandos)

    func handleReactionEvent(_ rawKind: String, payload: [String: Any] = [:]) {
        let kind = rawKind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch kind {
        case "copy_short", "copy", "copia":
            playNebuReaction("nebu_copia_feliz", duration: 1.4, loop: true, tag: "copy")
            nebuConfettiNearPanel(count: 42)
        case "copy_long", "copia_larga":
            playNebuReaction("nebu_copia_larga", duration: 4.8, loop: true, tag: "copy")
        case "download", "descarga":
            playNebuReaction("nebu_atrapa", duration: 2.4, loop: true, tag: "download")
            nebuConfettiNearPanel(count: 120)
        case "detective_emote", "emote_detective":
            playNebuReaction("nebu_detective", duration: 2.2, loop: true, tag: "emote")
        case "hambre":
            playNebuReaction("nebu_hambre", duration: 2.0, loop: true, tag: "keyword")
        case "fiesta":
            playNebuReaction("nebu_fiesta", duration: 2.4, loop: true, tag: "keyword")
            nebuConfettiNearPanel(count: 70)
        case "dormir":
            playNebuReaction("nebu_dormir", duration: 2.8, loop: true, tag: "keyword")
        case "cafe":
            playNebuReaction("nebu_cafe", duration: 1.8, loop: true, tag: "keyword")
        case "command_baila", "baila":
            playNebuReaction("nebu_baila", duration: 10.0, loop: true, tag: "command")
        case "command_corre", "corre":
            playNebuReaction("nebu_corre", duration: 10.0, loop: true, tag: "command")
        case "command_vuela", "vuela":
            playNebuReaction("nebu_vuela", duration: 10.0, loop: true, tag: "command")
        case "command_rey", "rey":
            playNebuReaction("nebu_rey", duration: 10.0, loop: true, tag: "command")
        case "pomodoro", "pijama":
            nebuTriggerPomodoro()
        case "battery", "bateria":
            let lvl = (payload["level"] as? NSNumber)?.intValue ?? nebuBatteryLevel
            nebuTriggerLowBattery(level: lvl)
        case "mortal":
            playNebuReaction("nebu_mortal", duration: 0.96, loop: false, tag: "drag")
        case "atrapame", "flee":
            nebuStartFlee()
        case "party", "fiesta_mode":
            nebuTogglePartyMode()
        case "music_on":
            // Control manual (pruebas/integraciones): el sondeo automático no lo pisa hasta music_off.
            nebuMusicManual = true
            nebuSetMusicPlaying(true)
        case "music_off":
            nebuMusicManual = false
            nebuSetMusicPlaying(false)
        case "text", "user_text":
            if let t = payload["text"] as? String { _ = nebuHandleUserText(t) }
        default:
            break
        }
    }

    // MARK: Palabras clave y comandos escritos por el usuario

    /// Procesa texto del usuario. Devuelve el verbo si es un comando local de Nebu
    /// (`nebu baila|corre|vuela|rey`) que NO debe enviarse al agente; nil en cualquier otro caso.
    @discardableResult
    func nebuHandleUserText(_ text: String) -> String? {
        let norm = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_CL")).lowercased()
        for verb in ["baila", "corre", "vuela", "rey"] {
            if norm.range(of: "\\bnebu[\\s,;:!¡.\\-]+\(verb)\\b", options: .regularExpression) != nil {
                handleReactionEvent("command_\(verb)")
                return verb
            }
        }
        var earliest: (Int, String)?
        for word in ["hambre", "fiesta", "dormir", "cafe"] {
            if let r = norm.range(of: "\\b\(word)\\b", options: .regularExpression) {
                let pos = norm.distance(from: norm.startIndex, to: r.lowerBound)
                if earliest == nil || pos < earliest!.0 { earliest = (pos, word) }
            }
        }
        if let hit = earliest { handleReactionEvent(hit.1) }
        return nil
    }

    // MARK: Confeti / fiesta / Pomodoro / batería

    func nebuConfettiNearPanel(count: Int = 90) {
        let f = window?.frame ?? NSRect(x: 500, y: 600, width: 157, height: 149)
        let p = NSPoint(x: f.midX, y: f.maxY - 26)
        ConfettiOverlay.shared.burst(at: p, count: count)
    }

    func nebuTogglePartyMode() {
        if nebuPartyMode {
            nebuStopPartyMode()
            return
        }
        nebuPartyMode = true
        playNebuReaction("nebu_fiesta", duration: nil, loop: true, tag: "party")
        nebuConfettiNearPanel(count: 120)
        nebuPartyTimer?.invalidate()
        let t = Timer(timeInterval: 1.7, repeats: true) { [weak self] _ in self?.nebuConfettiNearPanel(count: 70) }
        RunLoop.main.add(t, forMode: .common)
        nebuPartyTimer = t
        nebuPartyAutoEnd?.cancel()
        let end = DispatchWorkItem { [weak self] in self?.nebuStopPartyMode() }
        nebuPartyAutoEnd = end
        DispatchQueue.main.asyncAfter(deadline: .now() + 30.0, execute: end)
    }

    func nebuStopPartyMode() {
        guard nebuPartyMode else { return }
        nebuPartyMode = false
        nebuPartyAutoEnd?.cancel(); nebuPartyAutoEnd = nil
        nebuPartyTimer?.invalidate(); nebuPartyTimer = nil
        if nebuReactionTag == "party" {
            clearNebuReaction()
            resumeNebuAfterReaction()
        }
    }

    func nebuTriggerPomodoro() {
        playNebuReaction("nebu_pijama", duration: 8.0, loop: true, tag: "pomodoro")
        let msg = "Llevas mucho rato trabajando sin parar. ¿Qué tal una pausa Pomodoro de 5 minutos? Te espero aquí."
        if isExpanded {
            messages.append((msg, "info"))
            if messages.count > 80 { messages.removeFirst(messages.count - 80) }
            refreshUI()
        } else {
            showSpeech(msg)
        }
        flashStatus("🍅 ¿Pausa de 5 min?", seconds: 5.0)
    }

    func nebuTriggerLowBattery(level: Int) {
        nebuLastBatteryReaction = CFAbsoluteTimeGetCurrent()
        playNebuReaction("nebu_bateria_baja", duration: 8.0, loop: true, tag: "battery")
        let pct = level >= 0 ? " (\(level)%)" : ""
        let msg = "Batería baja\(pct). Estoy flojito… ¿me ayudas a encontrar el cable de carga?"
        if isExpanded {
            messages.append((msg, "info"))
            if messages.count > 80 { messages.removeFirst(messages.count - 80) }
            refreshUI()
        } else {
            showSpeech(msg)
        }
        flashStatus("🪫 Batería baja\(pct) · busca el cable", seconds: 5.0)
    }

    // MARK: Clics en la mascota (triple clic = fiesta; clic normal = esfuerzo)

    func nebuHandlePetClick() {
        let now = CACurrentMediaTime()
        if now - nebuLastPetClickAt > 0.34 { nebuPetClickCount = 0 }
        nebuLastPetClickAt = now
        nebuPetClickCount += 1
        if nebuPetClickCount >= 3 {
            nebuPetClickCount = 0
            nebuPetClickWork?.cancel(); nebuPetClickWork = nil
            nebuTogglePartyMode()
            return
        }
        nebuPetClickWork?.cancel()
        let count = nebuPetClickCount
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.nebuPetClickCount = 0
            self.nebuPetClickWork = nil
            for _ in 0..<count { _ = self.handleNebuClicked() }
        }
        nebuPetClickWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: work)
    }

    // MARK: Atrapame: tres pasadas rápidas del cursor sobre Nebu

    func nebuCursorMoved(_ loc: NSPoint) {
        let now = CACurrentMediaTime()
        defer {
            nebuLastMovePoint = loc
            nebuLastMoveTime = now
        }
        guard !isExpanded, !draggingPanel, !nebuFleeing, !isDockedAtHome, !LugarcitoController.shared.isGrabBusy, window.isVisible, let win = window else {
            nebuSwipeTimes.removeAll()
            return
        }
        let root = win.convertPoint(fromScreen: loc)
        let area = orbContainer.frame.insetBy(dx: -6, dy: -6)
        let inside = area.contains(root)
        let prevRoot = win.convertPoint(fromScreen: nebuLastMovePoint)
        let prevInside = nebuLastMoveTime > 0 && area.contains(prevRoot)
        let dt = now - nebuLastMoveTime
        guard inside, prevInside, dt > 0.003, dt < 0.16 else { return }
        let dist = hypot(loc.x - nebuLastMovePoint.x, loc.y - nebuLastMovePoint.y)
        let speed = dist / dt
        // Un gesto rápido real cruza la caja (~120 pt) en ~0.1-0.2 s; 450 pt/s detecta el gesto
        // sin confundir el paso normal del cursor. Se cuenta como máximo una pasada cada 0.12 s.
        guard dist > 4, speed > 450, now - nebuLastSwipeCountAt > 0.12 else { return }
        nebuLastSwipeCountAt = now
        nebuSwipeTimes.append(now)
        nebuSwipeTimes = nebuSwipeTimes.filter { now - $0 < 1.8 }
        if nebuSwipeTimes.count >= 3, now - nebuLastFleeAt > 2.5 {
            nebuSwipeTimes.removeAll()
            nebuLastFleeAt = now
            DispatchQueue.main.async { [weak self] in self?.nebuStartFlee() }
        }
    }

    func nebuStartFlee() {
        guard !nebuFleeing, !isExpanded, !isDockedAtHome, !LugarcitoController.shared.isGrabBusy, let win = window else { return }
        nebuFleeing = true
        draggingPanel = true
        playNebuReaction("nebu_corre", duration: 1.8, loop: true, tag: "flee")
        let vis = targetScreenForAnchor(NSPoint(x: effectivePetCX, y: effectiveGroundY))?.visibleFrame
            ?? (win.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let startX = effectivePetCX
        let startY = effectiveGroundY
        let dirX: CGFloat = startX < vis.midX ? 1 : -1
        let marginX: CGFloat = 150
        let targetX = dirX > 0 ? max(vis.minX + marginX, vis.maxX - marginX) : min(vis.maxX - marginX, vis.minX + marginX)
        // Componente vertical en diagonal: alterna arriba/abajo entre huidas, eligiendo siempre
        // el extremo con sitio suficiente (si Nebu está pegado al techo, huye hacia abajo).
        let minG = vis.minY + COLLAPSED_BAND_HEIGHT
        let maxG = vis.maxY - (CANONICAL_PET_SIZE.height - CANONICAL_BELOW)
        let halfSpan = max(0, (maxG - minG) / 2)
        let edgeY = min(80, halfSpan)
        let loY = minG + edgeY
        let hiY = maxG - edgeY
        var wantUp = nebuFleeNextUp
        nebuFleeNextUp.toggle()
        if wantUp && hiY - startY < 60 { wantUp = false }
        else if !wantUp && startY - loY < 60 { wantUp = true }
        let targetY = wantUp ? max(startY, hiY) : min(startY, loY)
        dragStartAnchor = (startX, startY)
        dragVisFrame = vis
        dragPillW = collapsedPillWidth(screenWidth: vis.width)
        let t0 = CACurrentMediaTime()
        let dur: CFTimeInterval = 0.55
        nebuFleeTimer?.cancel(); nebuFleeTimer = nil
        nebuFleeStartAt = t0
        // DispatchSourceTimer en la cola principal: la huida no depende de un RunLoop Timer creado
        // dentro de un callback de ratón (que podía dejar de dispararse y congelar draggingPanel).
        let timer = DispatchSource.makeTimerSource(flags: [], queue: .main)
        timer.schedule(deadline: .now() + .milliseconds(1), repeating: .milliseconds(16), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            let k = min(1.0, (CACurrentMediaTime() - t0) / dur)
            let e = k * k * (3 - 2 * k)
            self.dragPanel(by: NSPoint(x: (targetX - startX) * CGFloat(e), y: (targetY - startY) * CGFloat(e)))
            if k >= 1.0 {
                timer.setEventHandler {}
                timer.cancel()
                self.nebuFleeTimer = nil
                self.nebuFleeStartAt = 0
                self.finishPanelDrag()
                self.draggingPanel = false
                self.nebuFleeing = false
                self.updateHitRegion()
            }
        }
        timer.resume()
        nebuFleeTimer = timer
    }

    // MARK: Vigilante de portapapeles y descargas

    func nebuMarkActivity() {
        nebuLastActivity = Date()
        if nebuWorkStart == nil { nebuWorkStart = Date() }
    }

    func nebuCheckClipboard() {
        let pb = NSPasteboard.general
        let cc = pb.changeCount
        guard cc != nebuClipboardChangeCount else { return }
        nebuClipboardChangeCount = cc
        if let s = pb.string(forType: .string), !s.isEmpty {
            if s.count > 1200 {
                handleReactionEvent("copy_long")
            } else {
                handleReactionEvent("copy_short")
            }
        } else if pb.availableType(from: [.png, .tiff]) != nil {
            handleReactionEvent("copy_short")
        }
    }

    func nebuDesktopURL() -> URL {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Desktop")
    }

    func nebuDownloadsURL() -> URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Downloads")
    }

    func nebuIsPartialDownload(_ name: String) -> Bool {
        let lower = name.lowercased()
        if name.hasPrefix(".") { return true }
        for ext in [".crdownload", ".part", ".download", ".tmp", ".opdownload", ".partial"] {
            if lower.hasSuffix(ext) { return true }
        }
        return false
    }

    func nebuSnapshotDownloads(initial: Bool) -> [String: (size: Int64, mtime: TimeInterval, stable: Int)] {
        var out: [String: (size: Int64, mtime: TimeInterval, stable: Int)] = [:]
        let dir = nebuDownloadsURL()
        guard let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey], options: []) else { return out }
        for u in items {
            let name = u.lastPathComponent
            if nebuIsPartialDownload(name) { continue }
            let vals = try? u.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey])
            if vals?.isRegularFile != true { continue }
            let size = Int64(vals?.fileSize ?? 0)
            let mtime = vals?.contentModificationDate?.timeIntervalSince1970 ?? 0
            out[name] = (size, mtime, initial ? 99 : 0)
        }
        return out
    }

    func nebuSnapshotDesktop() -> Set<String> {
        var out = Set<String>()
        let dir = nebuDesktopURL()
        if let items = try? FileManager.default.contentsOfDirectory(atPath: dir.path) {
            for n in items where !n.hasPrefix(".") { out.insert(n) }
        }
        return out
    }

    func nebuWatchTick() {
        // Los directorios vigilados (Descargas, Escritorio) pueden estar protegidos por TCC:
        // se leen SIEMPRE en segundo plano para que la interfaz nunca se congele si hay un diálogo de permiso.
        guard !nebuWatchBusy else { return }
        let now = CFAbsoluteTimeGetCurrent()
        if now < nebuFileDeniedUntil { return }
        nebuWatchBusy = true
        let downloadsURL = nebuDownloadsURL()
        let skipPartial: (String) -> Bool = { name in
            let lower = name.lowercased()
            if name.hasPrefix(".") { return true }
            for ext in [".crdownload", ".part", ".download", ".tmp", ".opdownload", ".partial"] {
                if lower.hasSuffix(ext) { return true }
            }
            return false
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var denied = false
            var downloads: [(String, Int64, TimeInterval)] = []
            do {
                let items = try FileManager.default.contentsOfDirectory(at: downloadsURL, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey], options: [])
                for u in items {
                    let name = u.lastPathComponent
                    if skipPartial(name) { continue }
                    let vals = try? u.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey])
                    if vals?.isRegularFile != true { continue }
                    downloads.append((name, Int64(vals?.fileSize ?? 0), vals?.contentModificationDate?.timeIntervalSince1970 ?? 0))
                }
            } catch {
                let code = (error as NSError).code
                if code == 257 || code == 513 || code == 1 { denied = true }
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.nebuWatchBusy = false
                if denied {
                    if !self.nebuLoggedFileDenied {
                        self.nebuLoggedFileDenied = true
                        plog("watcher: sin permiso para leer Descargas/Escritorio (TCC); reintento cada 30 s")
                    }
                    self.nebuFileDeniedUntil = CFAbsoluteTimeGetCurrent() + 30
                    return
                }
                self.nebuApplyFileScan(downloads: downloads)
            }
        }
    }

    func nebuApplyFileScan(downloads: [(String, Int64, TimeInterval)]) {
        // 1) Descargas: primera lectura = línea base; luego se detectan archivos nuevos estables
        if !nebuWatchInitialized {
            for (name, size, mtime) in downloads { nebuDownloadsSeen[name] = (size, mtime, 99) }
            nebuWatchInitialized = true
        } else {
            var cur: [String: (size: Int64, mtime: TimeInterval, stable: Int)] = [:]
            for (name, size, mtime) in downloads {
                if let prev = nebuDownloadsSeen[name] {
                    if prev.stable >= 99 { cur[name] = (size, mtime, 99); continue }
                    if prev.size == size && prev.mtime == mtime {
                        let st = min(99, prev.stable + 1)
                        cur[name] = (size, mtime, st)
                        if st >= 2 {
                            // Arreglo 2026-12-28: ya NO se mueven las descargas al Escritorio.
                            // El archivo se queda en ~/Downloads; solo se celebra la descarga.
                            cur[name] = (size, mtime, 99)
                            handleReactionEvent("download", payload: ["name": name])
                        }
                    } else {
                        cur[name] = (size, mtime, 0)
                    }
                } else {
                    cur[name] = (size, mtime, 0)
                }
            }
            nebuDownloadsSeen = cur
        }

    }

    /// Mueve un archivo recién descargado a ~/Desktop con nombre único. Devuelve el nombre final o nil.
    func nebuMoveDownloadToDesktop(name: String) -> String? {
        let src = nebuDownloadsURL().appendingPathComponent(name)
        let desk = nebuDesktopURL()
        var target = desk.appendingPathComponent(name)
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var n = 1
        while FileManager.default.fileExists(atPath: target.path) {
            let newName = ext.isEmpty ? "\(base) \(n + 1)" : "\(base) \(n + 1).\(ext)"
            target = desk.appendingPathComponent(newName)
            n += 1
            if n > 500 { return nil }
        }
        do {
            try FileManager.default.moveItem(at: src, to: target)
            return target.lastPathComponent
        } catch {
            plog("no pude mover descarga \(name) al Escritorio: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: Tareas lentas: batería, música, Pomodoro

    func nebuSlowTick() {
        nebuPollBattery()
        nebuPollMusic()
        nebuCheckPomodoro()
    }

    func nebuPollBattery(force: Bool = false) {
        let now = CFAbsoluteTimeGetCurrent()
        if !force, now - nebuLastBatteryPoll < 10 { return }
        nebuLastBatteryPoll = now
        guard let info = nebuReadBattery() else {
            nebuBatteryLevel = -1
            nebuLowBattery = false
            return
        }
        nebuBatteryLevel = info.level
        nebuBatteryCharging = info.charging
        let cfg = NebuConfig.load()
        let threshold = max(1, min(100, (cfg["battery_low_percent"] as? NSNumber)?.intValue ?? 15))
        let low = info.level <= threshold && !info.charging
        if low {
            if !nebuLowBattery || now - nebuLastBatteryReaction > 300 {
                nebuLowBattery = true
                nebuTriggerLowBattery(level: info.level)
            }
        } else {
            nebuLowBattery = false
        }
    }

    func nebuReadBattery() -> (level: Int, charging: Bool)? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] else { continue }
            if let type = desc[kIOPSTypeKey as String] as? String, type != (kIOPSInternalBatteryType as String) { continue }
            let cur = (desc[kIOPSCurrentCapacityKey as String] as? NSNumber)?.intValue ?? 0
            let max = (desc[kIOPSMaxCapacityKey as String] as? NSNumber)?.intValue ?? 100
            let charging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
            let onAC = (desc[kIOPSPowerSourceStateKey as String] as? String) == (kIOPSACPowerValue as String)
            let pct = max > 0 ? Int((Double(cur) / Double(max) * 100.0).rounded()) : cur
            return (pct, charging || onAC)
        }
        return nil
    }

    /// Devuelve los bundle id de apps que están emitiendo audio ahora mismo (CoreAudio, por proceso).
    /// Detecta cualquier app, incluidos navegadores con SoundCloud/YouTube en una pestaña
    /// (el proceso auxiliar del navegador aparece con kAudioProcessPropertyIsRunningOutput = 1),
    /// Música, Spotify, etc. Sin permisos de Automatización ni AppleScript.
    func nebuAudioOutputBundles() -> [String] {
        var listAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &listAddr, 0, nil, &size) == noErr, size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &listAddr, 0, nil, &size, &ids) == noErr else { return [] }

        let myPid = ProcessInfo.processInfo.processIdentifier
        let myBundle = Bundle.main.bundleIdentifier ?? "local.dive.panel"
        // Demonios del sistema que pueden figurar como "output" sin que el usuario escuche música
        // (p. ej. CoreSpeech está siempre activo) y procesos de Nebu.
        let ignored: Set<String> = [
            "com.apple.CoreSpeech", "com.apple.Siri", "com.apple.assistantd", "com.apple.avconferenced",
            "com.apple.mediaremoted", "com.apple.controlcenter", "com.apple.controlstrip",
            "com.apple.accessibility.heard", "com.apple.PowerChime", "com.apple.TelephonyUtilities",
            "com.apple.universalaccessd", "com.apple.cmio.ContinuityCaptureAgent",
            "com.apple.audio.coreaudiod", "com.apple.audio.AudioComponentRegistrar",
            "com.apple.Terminal", "com.apple.ScreenCaptureUI", "com.apple.screencaptureui",
            "local.dive.panel",
        ]
        let ignoredPrefixes = ["com.apple.speech", "com.apple.SpeechSynthesis", "com.apple.audio."]
        var playing: [String] = []

        for id in ids {
            var pidAddr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyPID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var pid: pid_t = 0
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            guard AudioObjectGetPropertyData(id, &pidAddr, 0, nil, &pidSize, &pid) == noErr else { continue }
            if pid == myPid { continue }

            var bundleAddr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var cf: Unmanaged<CFString>? = nil
            var bundleSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &bundleAddr, 0, nil, &bundleSize, &cf) == noErr, let cfv = cf else { continue }
            let bundle = cfv.takeRetainedValue() as String
            // Procesos de consola sin bundle (afplay, say…) no cuentan; los navegadores y apps sí.
            if bundle.isEmpty || bundle == myBundle || bundle.hasPrefix("local.dive.panel") { continue }
            if ignored.contains(bundle) || ignoredPrefixes.contains(where: { bundle.hasPrefix($0) }) { continue }

            var outAddr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningOutput, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var out: UInt32 = 0
            var outSize = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(id, &outAddr, 0, nil, &outSize, &out) == noErr else { continue }
            if out != 0 { playing.append(bundle) }
        }
        return playing
    }

    func nebuPollMusic() {
        guard !nebuMusicManual else { return }
        let playing = !nebuAudioOutputBundles().isEmpty
        nebuSetMusicPlaying(playing)
    }

    func nebuSetMusicPlaying(_ playing: Bool) {
        guard playing != nebuMusicPlaying else {
            // Si la música ya estaba sonando pero no hay reacción activa y estamos en reposo, arrancar el baile.
            if playing && nebuReactionKey == nil && !nebuEvolving && computeDesiredNebuMode() == "idle" {
                playNebuReaction("nebu_baila", duration: nil, loop: true, tag: "music")
            }
            return
        }
        nebuMusicPlaying = playing
        if playing {
            if nebuReactionKey == nil && !nebuEvolving && computeDesiredNebuMode() == "idle" {
                playNebuReaction("nebu_baila", duration: nil, loop: true, tag: "music")
            }
        } else if nebuReactionTag == "music" {
            clearNebuReaction()
            resumeNebuAfterReaction()
        }
    }

    func nebuCheckPomodoro() {
        let now = Date()
        let idle = now.timeIntervalSince(nebuLastActivity)
        let cfg = NebuConfig.load()
        let mins = (cfg["pomodoro_minutes"] as? NSNumber)?.doubleValue ?? 45.0
        if mins <= 0 { return }
        // Mínimo 1 s (solo para configuraciones de prueba); el valor normal es pomodoro_minutes=45.
        let threshold = max(1.0, mins * 60.0)
        if idle > 300 {
            nebuWorkStart = now
            nebuLastPomodoro = nil
            return
        }
        if nebuWorkStart == nil { nebuWorkStart = now }
        let active = now.timeIntervalSince(nebuWorkStart ?? now)
        if active >= threshold && (nebuLastPomodoro == nil || now.timeIntervalSince(nebuLastPomodoro ?? now) >= threshold) {
            nebuLastPomodoro = now
            nebuTriggerPomodoro()
        }
    }
}
