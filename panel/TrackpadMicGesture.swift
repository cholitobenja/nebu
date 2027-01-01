import AppKit
import QuartzCore

/// Gesto de trackpad para activar/desactivar el micrófono de Nebu:
/// deslizar dos dedos de derecha a izquierda (tocar y deslizar sobre el trackpad, sin apretar).
///
/// Alcance **global** (v0.47): si el gesto está activado, funciona en cualquier momento y con
/// cualquier app al frente (Nebu en primer plano o en segundo plano, panel abierto o colapsado).
///
/// Cómo funciona y por qué es seguro:
///  · Solo OBSERVA eventos de scroll: `CGEventTap` en `.cgSessionEventTap` con opción `.listenOnly`
///    (y, si el tap no estuviera permitido, monitores de `NSEvent` global + local). No consume, no bloquea,
///    no reenvía ni modifica eventos: el scroll y las apps de fondo siguen exactamente igual.
///  · Solo mira deltas precisos de trackpad / Magic Mouse, con fases de gesto (`began` → `changed` → `ended`).
///    Ignora ruedas de ratón clásicas, la inercia (`momentumPhase`) y gestos que no sean un deslizamiento
///    horizontal dominante hacia la izquierda (recorrido mínimo, duración máxima, mínimo de eventos y enfriamiento).
///  · Si el sistema ya reclamó el gesto (p. ej. «Deslizar entre apps a pantalla completa» con dos dedos,
///    o «Centro de notificaciones» desde el borde derecho), el gesto lo hace el sistema y aquí no llega nada:
///    no hay doble efecto. Para que los dos dedos sean de Nebu hay que liberarlos en
///    Ajustes → Trackpad → Más gestos.
final class TrackpadMicGesture {
    static let shared = TrackpadMicGesture()

    // Reconocedor (en puntos de scroll; un deslizamiento normal del trackpad acumula ~80–250 pt)
    static let minHorizontal: CGFloat = 55       // recorrido horizontal mínimo hacia la izquierda
    static let maxVerticalRatio: CGFloat = 0.70  // |vertical| <= 0.70 × |horizontal| (casi horizontal)
    static let maxDuration: CFTimeInterval = 0.65
    static let minEvents: Int = 3
    static let cooldown: CFTimeInterval = 0.9

    static let enabledKey = "swipeMicEnabled"
    /// v0.46: existía un modo «solo con Nebu activo». Desde v0.47 el gesto es siempre global.
    static let legacyGlobalKey = "swipeMicGlobal"

    /// Se llama cuando se reconoce un deslizamiento de dos dedos hacia la izquierda.
    var onSwipeLeft: (() -> Void)?

    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var cgTap: CFMachPort?
    private var cgTapSource: CFRunLoopSource?
    private var tapWatchdog: Timer?
    private(set) var monitoring = false
    private(set) var cgTapOK = false
    private(set) var cgTapEvents = 0
    private(set) var tapReenables = 0
    private(set) var tapDisabledEvents = 0
    private(set) var lastTapDisabledRaw = -1
    private(set) var tapLastReenableOK = false
    private(set) var tapEnabledAtCreate = false

    // Gesto en curso
    private var active = false
    private var sumX: CGFloat = 0
    private var sumY: CGFloat = 0
    private var eventCount = 0
    private var startTime: CFTimeInterval = 0
    private var lastTriggerTime: CFTimeInterval = 0

    // Diagnóstico (para /mic/gesture, /state y pruebas)
    private(set) var detections = 0
    private(set) var lastGesture: [String: Any] = [:]
    private(set) var rxEvents = 0
    private(set) var rxPrecise = 0
    private(set) var rxAccumulated = 0
    private(set) var lastPhaseRaw = 0
    private(set) var lastDuration: CFTimeInterval = 0

    private init() {}

    /// Activo por defecto. Si está activado, el gesto actúa siempre (alcance global).
    var isEnabled: Bool {
        if UserDefaults.standard.object(forKey: TrackpadMicGesture.enabledKey) == nil { return true }
        return UserDefaults.standard.bool(forKey: TrackpadMicGesture.enabledKey)
    }
    /// Desde v0.47 el alcance es siempre global (se conserva la propiedad por compatibilidad de /state).
    var isGlobal: Bool { true }

    /// Instala la observación del gesto. Orden:
    ///  1) `CGEventTap` en `.cgSessionEventTap` con `.listenOnly` — solo si el proceso tiene permiso de
    ///     **Monitorización de entrada** (`CGPreflightListenEventAccess()`) y el tap queda habilitado de verdad.
    ///     Ve todos los scroll, incluso sobre las ventanas propias (donde un NSScrollView consume los eventos).
    ///  2) Si el tap no está permitido o no queda habilitado, monitores de `NSEvent`: global (otras apps)
    ///     + local (ventanas propias). No requieren permisos y cubren el uso global normal.
    /// En ningún caso se consume, bloquea ni modifica ningún evento.
    func start() {
        stop()
        if CGPreflightListenEventAccess() {
            let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
            if let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                           eventsOfInterest: mask, callback: TrackpadMicGesture.tapCallback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) {
                cgTap = tap
                if let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) {
                    cgTapSource = src
                    CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
                }
                CGEvent.tapEnable(tap: tap, enable: true)
                tapEnabledAtCreate = CGEvent.tapIsEnabled(tap: tap)
                if tapEnabledAtCreate {
                    cgTapOK = true
                    monitoring = true
                    // macOS puede desactivar un tap si el proceso tarda en atenderlo; un vigilante liviano lo reactiva.
                    let wt = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in self?.ensureTapEnabled() }
                    RunLoop.main.add(wt, forMode: .common)
                    tapWatchdog = wt
                    return
                }
                // El tap existe pero no se pudo habilitar (sin permiso efectivo): se descarta y se usan monitores.
                CGEvent.tapEnable(tap: tap, enable: false)
                if let src = cgTapSource {
                    CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
                    cgTapSource = nil
                }
                cgTap = nil
            }
        }
        cgTapOK = false
        tapEnabledAtCreate = false
        let emask: NSEvent.EventTypeMask = [.scrollWheel]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: emask) { [weak self] ev in
            self?.handle(ev)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: emask) { [weak self] ev in
            self?.handle(ev)
            return ev // jamás se consume ni se modifica
        }
        monitoring = (globalMonitor != nil || localMonitor != nil)
    }

    func stop() {
        tapWatchdog?.invalidate(); tapWatchdog = nil
        if let g = globalMonitor { NSEvent.removeMonitor(g); globalMonitor = nil }
        if let l = localMonitor { NSEvent.removeMonitor(l); localMonitor = nil }
        if let src = cgTapSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
            cgTapSource = nil
        }
        if let tap = cgTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            cgTap = nil
        }
        cgTapOK = false
        monitoring = false
        active = false
    }

    private static let tapCallback: CGEventTapCallBack = { _, type, event, refcon in
        if let refcon = refcon {
            let g = Unmanaged<TrackpadMicGesture>.fromOpaque(refcon).takeUnretainedValue()
            g.handleTap(type: type, event: event)
        }
        return Unmanaged.passUnretained(event) // solo escucha: el evento sigue su curso intacto
    }

    private func ensureTapEnabled() {
        guard let tap = cgTap else { return }
        if !CGEvent.tapIsEnabled(tap: tap) {
            CGEvent.tapEnable(tap: tap, enable: true)
            tapReenables += 1
            tapLastReenableOK = CGEvent.tapIsEnabled(tap: tap)
        }
    }

    private func handleTap(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            tapDisabledEvents += 1
            lastTapDisabledRaw = Int(type.rawValue)
            if let tap = cgTap {
                CGEvent.tapEnable(tap: tap, enable: true)
                tapReenables += 1
                tapLastReenableOK = CGEvent.tapIsEnabled(tap: tap)
            }
            return
        }
        guard type == .scrollWheel else { return }
        cgTapEvents += 1
        if let ne = NSEvent(cgEvent: event) { handle(ne) }
    }

    /// Movimiento físico de los dedos: hacia la izquierda = negativo.
    /// Con «desplazamiento natural» los deltas siguen a los dedos; sin él van al revés.
    private func physicalDeltas(_ e: NSEvent) -> (CGFloat, CGFloat) {
        let inv = e.isDirectionInvertedFromDevice
        return (inv ? e.scrollingDeltaX : -e.scrollingDeltaX, inv ? e.scrollingDeltaY : -e.scrollingDeltaY)
    }

    private func handle(_ event: NSEvent) {
        rxEvents += 1
        lastPhaseRaw = Int(event.phase.rawValue)
        // Si un gesto anterior se quedó a medias (p. ej. el sistema se comió su final), no arrastrarlo:
        if active && CACurrentMediaTime() - startTime > 1.5 { active = false }
        guard isEnabled else { return }
        // Solo trackpad / Magic Mouse (scroll continuo y preciso). Las ruedas clásicas no traen fases.
        guard event.hasPreciseScrollingDeltas else { return }
        rxPrecise += 1
        // La inercia posterior a levantar los dedos no cuenta como gesto.
        if !event.momentumPhase.isEmpty {
            if event.phase.isEmpty { active = false }
            return
        }
        let phase = event.phase
        let (dx, dy) = physicalDeltas(event)
        if phase.contains(.began) || phase.contains(.mayBegin) {
            active = true
            sumX = 0; sumY = 0; eventCount = 0
            startTime = CACurrentMediaTime()
        }
        guard active else { return }
        if phase.contains(.changed) || phase.contains(.began) {
            sumX += dx; sumY += dy; eventCount += 1; rxAccumulated += 1
        } else if phase.contains(.ended) {
            sumX += dx; sumY += dy; eventCount += 1; rxAccumulated += 1
            active = false
            let dur = CACurrentMediaTime() - startTime
            lastDuration = dur
            evaluate(dx: sumX, dy: sumY, duration: dur, count: eventCount)
        } else if phase.contains(.cancelled) {
            active = false
        }
    }

    private func evaluate(dx: CGFloat, dy: CGFloat, duration: CFTimeInterval, count: Int) {
        let horizontal = abs(dx)
        let vertical = abs(dy)
        let ok = dx <= -TrackpadMicGesture.minHorizontal
            && vertical <= horizontal * TrackpadMicGesture.maxVerticalRatio
            && duration <= TrackpadMicGesture.maxDuration
            && count >= TrackpadMicGesture.minEvents
        let now = CACurrentMediaTime()
        lastGesture = [
            "dx": Double(dx), "dy": Double(dy), "duration": duration, "events": count,
            "recognized": ok, "at": Date().timeIntervalSince1970,
        ]
        guard ok else { return }
        guard now - lastTriggerTime >= TrackpadMicGesture.cooldown else {
            lastGesture["debounced"] = true
            return
        }
        lastTriggerTime = now
        detections += 1
        lastGesture["fired"] = true
        DispatchQueue.main.async { [weak self] in self?.onSwipeLeft?() }
    }

    /// Registra la decisión del panel tras un gesto (para diagnóstico y pruebas).
    func noteDecision(_ decision: String) {
        lastGesture["decision"] = decision
    }

    /// Simula un deslizamiento completo por la misma máquina de estados (pruebas/HTTP; no mueve el mouse).
    /// `dx` usa la convención física: izquierda = negativo.
    @discardableResult
    func simulateSwipe(dx: CGFloat, dy: CGFloat = 0, duration: CFTimeInterval = 0.18) -> [String: Any] {
        guard isEnabled else { return ["ok": false, "reason": "deshabilitado"] }
        active = true
        sumX = dx; sumY = dy; eventCount = 8
        startTime = CACurrentMediaTime() - duration
        active = false
        evaluate(dx: dx, dy: dy, duration: duration, count: 8)
        var r = lastGesture
        r["simulated"] = true
        return r
    }

    /// Lectura (solo informativa) de los gestos del sistema que podrían quedarse con el deslizamiento.
    static func systemGestureInfo() -> [String: Any] {
        let tp = UserDefaults(suiteName: "com.apple.AppleMultitouchTrackpad")
        let three = tp?.integer(forKey: "TrackpadThreeFingerHorizSwipeGesture") ?? 0
        let four = tp?.integer(forKey: "TrackpadFourFingerHorizSwipeGesture") ?? 0
        let spaces = (three == 2 || four == 2) ? 3 : 0
        let nc = (tp?.integer(forKey: "TrackpadTwoFingerFromRightEdgeSwipeGesture") ?? 0) != 0
        let pagesObj = UserDefaults(suiteName: "NSGlobalDomain")?.object(forKey: "AppleEnableSwipeNavigateWithScrolls")
        let pages = (pagesObj as? Bool) ?? true
        return [
            "spaces_swipe_enabled": spaces != 0,
            "notification_center_right_edge": nc,
            "swipe_between_pages_two_fingers": pages,
            "note": "Nebu escucha en global el deslizamiento de dos dedos hacia la izquierda. Para que el sistema no se lo quede: Ajustes → Trackpad → Más gestos → desactivar «Centro de notificaciones» (borde derecho) y «Deslizar entre apps a pantalla completa» (o pasarlo a 4 dedos); opcional: «Deslizar entre páginas» en 3 dedos.",
        ]
    }

    func statusDict() -> [String: Any] {
        [
            "ok": true,
            "enabled": isEnabled,
            "global": true,
            "scope": "global",
            "monitoring": monitoring,
            "monitoring_kind": cgTapOK ? "cg_tap" : (monitoring ? "nsevent_monitors" : "none"),
            "input_monitoring_permission": CGPreflightListenEventAccess(),
            "cg_tap": cgTapOK,
            "cg_tap_enabled": cgTap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false,
            "cg_tap_events": cgTapEvents,
            "cg_tap_reenables": tapReenables,
            "cg_tap_disabled_events": tapDisabledEvents,
            "cg_tap_last_disabled_raw": lastTapDisabledRaw,
            "cg_tap_last_reenable_ok": tapLastReenableOK,
            "cg_tap_enabled_at_create": tapEnabledAtCreate,
            "preflight_listen": CGPreflightListenEventAccess(),
            "preflight_post": CGPreflightPostEventAccess(),
            "ax_trusted": AXIsProcessTrusted(),
            "global_monitor": globalMonitor != nil,
            "local_monitor": localMonitor != nil,
            "min_horizontal": Double(TrackpadMicGesture.minHorizontal),
            "max_vertical_ratio": Double(TrackpadMicGesture.maxVerticalRatio),
            "max_duration": TrackpadMicGesture.maxDuration,
            "cooldown": TrackpadMicGesture.cooldown,
            "detections": detections,
            "last": lastGesture,
            "rx_events": rxEvents,
            "rx_precise": rxPrecise,
            "rx_accumulated": rxAccumulated,
            "last_phase_raw": lastPhaseRaw,
            "last_duration": lastDuration,
            "system": TrackpadMicGesture.systemGestureInfo(),
        ]
    }
}

// MARK: - Integración con el panel (se instala una vez en applicationDidFinishLaunching)

extension PanelController {
    func setupSwipeMicGesture() {
        // legado v0.46: el gesto ya no tiene modo «solo con Nebu activo»
        UserDefaults.standard.removeObject(forKey: TrackpadMicGesture.legacyGlobalKey)
        TrackpadMicGesture.shared.onSwipeLeft = { [weak self] in self?.handleSwipeMicGesture() }
        TrackpadMicGesture.shared.start()
    }

    /// Desde v0.47 el gesto es **global**: si está activado, actúa siempre, sin importar qué app
    /// esté al frente ni dónde esté el cursor (Nebu en segundo plano incluido).
    func swipeMicGestureCanAct() -> Bool {
        TrackpadMicGesture.shared.isEnabled
    }

    /// Deja visible el estado de grabación cuando el gesto enciende el micrófono desde otra app:
    /// trae la píldora al frente sin robar el foco, la ilumina (sin atenuar) y le da un pulso.
    /// Si Nebu estaba oculto (⌥N), lo vuelve a mostrar.
    func presentGestureRecordingFeedback() {
        guard let win = window else { return }
        if !win.isVisible && !panelHiddenForShot {
            win.orderFrontRegardless()
            LugarcitoController.shared.setHiddenByUser(false)
        }
        win.orderFrontRegardless()
        restorePanelAlpha()
        if !isExpanded { pillGroup?.playAttentionPulse() }
    }

    /// Un deslizamiento ← reconocido: hace lo mismo que pulsar el botón del micrófono
    /// (si no está grabando, escucha; si está grabando, cierra y envía; en manos libres, lo apaga).
    func handleSwipeMicGesture() {
        let g = TrackpadMicGesture.shared
        guard g.isEnabled else { return }
        g.noteDecision("mic")
        // Si el gesto enciende el micrófono, que el panel no se colapse solo mientras hablas
        // (al colapsar se descarta la grabación en curso, igual que con el botón del micrófono)
        // y que se vea el estado de grabación aunque Nebu esté en segundo plano.
        if !VoiceManager.shared.isRecording {
            collapseTimer?.invalidate(); collapseTimer = nil
            presentGestureRecordingFeedback()
        }
        talkButtonTapped()
    }

    @objc func menuToggleSwipeMic() {
        let ud = UserDefaults.standard
        let newVal = !TrackpadMicGesture.shared.isEnabled
        ud.set(newVal, forKey: TrackpadMicGesture.enabledKey)
        flashStatus(newVal ? "🎤 Micrófono por gesto: desliza ← con dos dedos (global)" : "Micrófono por gesto desactivado", seconds: 3.0)
        refreshUI()
    }
}
