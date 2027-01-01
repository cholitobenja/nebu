import AppKit
import Network
import ImageIO
import AVFoundation
import Carbon.HIToolbox

// Nebu.app — panel flotante + chat + voz local + overlay de cursor del agente.
//
// HTTP local 127.0.0.1:47820:
//   GET  /health   → {ok, pid, app}
//   GET  /state    → estado actual del panel
//   GET  /prefs    → {ok}
//   POST /say      → {text, kind?: status|info|done|question|error}
//   POST /transcript → {text, session_id?}  (texto ya transcrito: chat o voz)
//   POST /ptt      → {down: bool}            (simula mantener/soltar ⌥T)
//   POST /fx/move  → {x, y, duration_ms}     (mueve el cursor visible del agente; responde al llegar)
//   POST /fx/click → {x, y, button, count}   (pulso de clic)
//   POST /fx/type  → {text}                  (burbuja de texto escrito)
//   POST /fx/key   → {key, modifiers}        (burbuja de teclas)
//   POST /fx/scroll→ {dy, dx}                (burbuja de scroll)
//   POST /fx/drag  → {from_x, from_y, to_x, to_y, duration_ms}
//   POST /fx/hide  → oculta cursor y burbujas
//
// Chat: el panel siempre envía los mensajes (texto o voz) al backend propio agent/server.mjs (127.0.0.1:47821).
//   - Sin API key → el backend usa un servidor OpenCode headless propio (sesión dedicada "Nebu", modelo free, $0). No requiere pestaña ni ventana de OpenCode.
//   - Con API key (config.json) → el backend llama directo a la API de OpenCode con bucle propio (no usa OpenCode en absoluto).

let PANEL_PORT: UInt16 = 47820
let COLLAPSED_WIDTH: CGFloat = 328
let SPEECH_READ_SECONDS: TimeInterval = 15.0   // tiempo de lectura de la tarjeta de Nebu tras mostrarse completa
// Transparencia visual: la tarjeta de texto queda un poco tenue (0,80); el panel grande
// desplegado se ve más sólido (~75 % opaco, antes 0,58) y la píldora colapsada en reposo usa 0,42.
let SPEECH_CARD_ALPHA: CGFloat = 0.80
let EXPANDED_PANEL_ALPHA: CGFloat = 0.75   // tarjeta grande desplegada: ~75 % (antes 0,58)
let DIM_PILL_ALPHA: CGFloat = 0.42
let COLLAPSED_BAND_HEIGHT: CGFloat = 42   // píldora 30 + margen inferior 4 + 8 pt bajo la línea de suelo
// Margen transparente a cada lado del vidrio de la píldora dentro de su vista/contenedor:
// deja espacio para que el hover (escala 1,045) y el rebote del clic pinten las puntas
// completas sin que las recorte el borde de la ventana.
let PILL_HOVER_PAD: CGFloat = 10
// Caja canónica fija de la mascota (celda lógica 36×36 a escala compacta: 120×120 pt).
// La usan todas las variantes, estados y evoluciones: el tamaño, el suelo, la píldora y la hitbox
// son idénticos siempre; solo cambia el dibujo dentro de la caja.
let CANONICAL_STAGE = PetStageBuilder.canonicalStage
let CANONICAL_ABOVE = PetStageBuilder.canonicalAnchorAbove
let CANONICAL_BELOW = PetStageBuilder.canonicalAnchorBelow
let CANONICAL_PET_SIZE = PetStageBuilder.canonicalSize
let DEFAULT_PET_STAGE = PetStageBuilder.canonicalSize
let LEGACY_COLLAPSED_HEIGHT: CGFloat = 152
let EXPANDED_SIZE = NSSize(width: 380, height: 430)
let SKYDIVE_DIR: String = {
    // 1) NEBU_HOME explícito (dev/instalaciones personalizadas). 2) carpeta que contiene Nebu.app si es un repo de Nebu. 3) ~/nebu.
    if let h = ProcessInfo.processInfo.environment["NEBU_HOME"]?.trimmingCharacters(in: .whitespacesAndNewlines), !h.isEmpty {
        return (h as NSString).expandingTildeInPath
    }
    let bundleRoot = Bundle.main.bundleURL.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().path
    if FileManager.default.fileExists(atPath: bundleRoot + "/agent/server.mjs") { return bundleRoot }
    return NSHomeDirectory() + "/nebu"
}()
let CONFIG_PATH = SKYDIVE_DIR + "/config.json"
let BACKEND_URL = "http://127.0.0.1:47821"
let AGENT_SERVER = SKYDIVE_DIR + "/agent/server.mjs"
let NODE_BIN: String = {
    // Busca Node en rutas habituales (oficial, Homebrew Apple Silicon/Intel, ~/.local) o NEBU_NODE_BIN.
    var candidates: [String] = []
    if let env = ProcessInfo.processInfo.environment["NEBU_NODE_BIN"]?.trimmingCharacters(in: .whitespacesAndNewlines), !env.isEmpty {
        candidates.append((env as NSString).expandingTildeInPath)
    }
    candidates += [NSHomeDirectory() + "/.local/bin/node", "/opt/homebrew/bin/node", "/usr/local/bin/node", "/usr/bin/node"]
    for c in candidates where FileManager.default.isExecutableFile(atPath: c) { return c }
    return "/usr/local/bin/node"
}()
let HOTKEY_LABEL = "⌥T"
let LOOK_HOTKEY_LABEL = "⌥S"
let WINDOW_HOTKEY_LABEL = "⌥W"
let ud = UserDefaults.standard

/// Crea un fondo de vidrio líquido nativo (NSGlassEffectView, macOS 26+).
/// - dark: vidrio oscuro con tinte para texto blanco (píldora, panel, avisos).
/// - light: vidrio claro para texto oscuro (tarjeta de lo que dice Nebu).
func makeGlassView(corner: CGFloat, dark: Bool, interactive: Bool = false, tintAlpha: CGFloat, style: NSGlassEffectView.Style = .regular) -> NSGlassEffectView {
    let g = NSGlassEffectView(frame: .zero)
    g.style = style
    g.cornerRadius = corner
    g.tintColor = dark ? NSColor(calibratedWhite: 0.03, alpha: tintAlpha) : NSColor(calibratedWhite: 1.0, alpha: tintAlpha)
    g.effectIsInteractive = interactive
    g.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    return g
}

/// Relleno translúcido sin vidrio para controles que viven DENTRO de una superficie de vidrio
/// (evita "vidrio sobre vidrio", como piden las guías de Apple y los skills mac-design /
/// liquid-glass-design). Mantiene un filo claro fino para leerse como control.
/// Vidrio claro nativo de Apple sin tinte añadido: los colores salen del fondo refractado.
func makeClearGlass(corner: CGFloat, interactive: Bool = false) -> NSGlassEffectView {
    let g = NSGlassEffectView(frame: .zero)
    g.style = .clear
    g.cornerRadius = corner
    g.tintColor = nil
    g.effectIsInteractive = interactive
    return g
}

func makeFillView(corner: CGFloat, alpha: CGFloat, borderAlpha: CGFloat, white: CGFloat = 0.0) -> NSView {
    let v = NSView()
    v.wantsLayer = true
    v.layer?.backgroundColor = NSColor(calibratedWhite: white, alpha: alpha).cgColor
    v.layer?.cornerRadius = corner
    v.layer?.borderWidth = 1
    v.layer?.borderColor = NSColor(calibratedWhite: 1.0, alpha: borderAlpha).cgColor
    v.layer?.masksToBounds = true
    return v
}

/// Sombra suave para texto e iconos sobre vidrio transparente (legibilidad sin velos grises).
func textShadow(alpha: CGFloat = 0.7, blur: CGFloat = 3.0, dy: CGFloat = -1.0) -> NSShadow {
    let sh = NSShadow()
    sh.shadowColor = NSColor(calibratedWhite: 0.0, alpha: alpha)
    sh.shadowBlurRadius = blur
    sh.shadowOffset = NSSize(width: 0, height: dy)
    return sh
}

func plog(_ s: String) {
    let line = "[panel] " + s + "\n"
    FileHandle.standardError.write(line.data(using: .utf8)!)
}

/// Signos para el estado (en vez de puntos de colores): ✅ listo, ❓ pregunta, ❗ error, ℹ️ aviso, ⏳ trabajando…
func symbolForKind(_ kind: String) -> String {
    switch kind {
    case "status": return "⏳"
    case "recording": return "🎤"
    case "transcribing": return "✍️"
    case "done": return "✅"
    case "question": return "❓"
    case "error": return "❗️"
    case "info": return "ℹ️"
    default: return "○"
    }
}

// MARK: - Panel

struct NebuAnim {
    let name: String
    let frames: [CGImage]
    let delays: [Double]
    let stage: NebuPetStage?
}

final class PanelController: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate, NSTextFieldDelegate {
    static let shared = PanelController()

    var window: NebuPanel!
    var http: PanelHTTP?
    var statusItem: NSStatusItem!
    var visual: NSGlassEffectView!
    var overlay: OverlayView!
    var dot: PassthroughLabel!
    var titleLabel: PassthroughLabel!
    var pillLabel: PassthroughLabel!
    var statusLabel: PassthroughLabel!
    var micButton: ClickButton!
    var headerMicButton: ClickButton!
    var actionsButton: ClickButton!
    var headerActionsButton: ClickButton!
    var actionsPanel: NSPanel?
    var actionsGlobalMonitor: Any?
    var actionsLocalMonitor: Any?
    var gearButton: ClickButton!
    var collapseButton: ClickButton!
    var separator: NSBox!
    var scrollView: NSScrollView!
    var textView: NSTextView!
    var chatScrollForceBottom = true
    var inputContainer: NSView!
    var inputFill: NSView!
    var talkFill: NSView!
    var sendFill: NSView!
    var inputField: NSTextField!
    var sendButton: ClickButton!
    var talkButton: ClickButton!

    // orbe + píldora de estado (modo minimizado estilo Skydive)
    var orbContainer: NSView!
    var orbLayer: CALayer!
    var nebuLayer: CALayer!
    var nebuMini: NSImageView!
    var nebuMode = ""
    var nebuEffort = "max"
    let nebuEffortStages = ["default", "minimal", "low", "medium", "high", "xhigh", "max"]
    var nebuDisplayedKey = ""
    var nebuReaction: String?
    var nebuLastReaction = ""
    var nebuPendingReactions = 0
    var nebuAnimCache: [String: NebuAnim] = [:]
    var nebuCurrentAnim = ""
    var nebuFrameIndex = 0
    var nebuLooping = false
    var nebuPlayToken = 0
    var nebuTimerWork: DispatchWorkItem?
    var nebuOnFinish: (() -> Void)?
    var doneIdleTimer: Timer?
    var pillGroup: InteractivePillView!
    var pillBack: NSGlassEffectView!
    var pillTaskStopButton: ClickButton!
    var pillPauseButton: ClickButton!
    var orbAnimMode = ""
    // MARK: Reacciones e interacciones
    var nebuReactionKey: String?
    var nebuReactionTag: String?
    var nebuReactionToken = 0
    var nebuReactionTimer: DispatchWorkItem?
    var nebuPartyMode = false
    var nebuPartyTimer: Timer?
    var nebuPartyAutoEnd: DispatchWorkItem?
    var nebuMusicPlaying = false
    var nebuMusicPollBusy = false
    var nebuMusicManual = false
    var nebuBatteryLevel = -1
    var nebuBatteryCharging = false
    var nebuLowBattery = false
    var nebuLastBatteryReaction: CFTimeInterval = -1000
    var nebuLastBatteryPoll: CFTimeInterval = -1000
    var nebuWorkStart: Date?
    var nebuLastPomodoro: Date?
    var nebuLastActivity = Date()
    var nebuClipboardChangeCount = -1
    var nebuDownloadsSeen: [String: (size: Int64, mtime: TimeInterval, stable: Int)] = [:]
    var nebuDesktopSeen: Set<String> = []
    var nebuDesktopPending: [String: Int] = [:]
    var nebuReactionMonitors: [Any] = []
    var nebuClipTimer: Timer?
    var nebuWatchTimer: Timer?
    var nebuSlowTimer: Timer?
    var nebuWatchBusy = false
    var nebuWatchInitialized = false
    var nebuDesktopInitialized = false
    var nebuFileDeniedUntil: CFTimeInterval = -1000
    var nebuLoggedFileDenied = false
    var nebuSwipeTimes: [CFTimeInterval] = []
    var nebuLastMoveTime: CFTimeInterval = -1000
    var nebuLastMovePoint: NSPoint = .zero
    var nebuLastSwipeCountAt: CFTimeInterval = -1000
    var nebuLastFleeAt: CFTimeInterval = -1000
    var nebuFleeing = false
    var nebuFleeTimer: DispatchSourceTimer?
    var nebuFleeStartAt: CFTimeInterval = 0
    var nebuFleeNextUp = true
    var nebuPetClickCount = 0
    var nebuLastPetClickAt: CFTimeInterval = -1000
    var nebuPetClickWork: DispatchWorkItem?

    // plan en vivo + pausa/reanudar
    var planSteps: [(title: String, status: String)] = []
    var planStatus = ""
    var planActiveIndex = 0
    var planPaused = false
    var planInterrupted = false
    var planFlash = false
    var pauseSleepTimer: Timer?

    // mira mi pantalla (⌥S) / hablar de esta ventana (⌥W)
    var lookPending = false
    var lookImagePath: String?
    var lookScreenInfo: [String: Any]?
    var windowPending = false
    var windowImagePath: String?
    var windowInfo: [String: Any]?
    var windowHotKeyRef: EventHotKeyRef?
    var windowHotKeyOK = false
    var windowHotKeyHandler: EventHandlerRef?
    var windowButton: ClickButton!
    // hitbox precisa (solo la mascota y la píldora capturan clics; el resto deja pasar al escritorio)
    var hitRegionTimer: Timer?
    var hoveringPanelRegion = false
    var draggingPanel = false
    var inputStuckSince: CFTimeInterval?
    var shotHideSafetyWork: DispatchWorkItem?
    // Caché ligera para arrastre colapsado (evita medir texto, buscar pantalla y re-maquetar en cada evento)
    var dragVisFrame: NSRect = .zero
    var dragPillW: CGFloat = 0
    var hitMonitors: [Any] = []
    var activePetStage: NebuPetStage?
    // Anclas deseadas del colapsado (coords Cocoa): centro X de la celda de la mascota y línea de suelo.
    var collapsedPetCX: CGFloat = 0
    var collapsedGroundY: CGFloat = 0
    // Posición efectiva tras limitar a la pantalla (la usan hitbox, arrastre y estado).
    var effectivePetCX: CGFloat = 0
    var effectiveGroundY: CGFloat = 0
    var collapsedOrbFrame: NSRect = .zero
    var collapsedPillFrame: NSRect = .zero
    var dragStartAnchor: (x: CGFloat, y: CGFloat) = (0, 0)
    var expandedDragged = false
    var preExpandAnchor: (petCX: CGFloat, groundY: CGFloat)?
    var nebuEvolving = false
    // Lugarcito (Rinconera Rincón): modo anidado, píldora suelta y agarre de mascota
    var isDockedAtHome = false
    var dockedPillCenter: NSPoint = .zero
    var orbHiddenForGrab = false
    var pendingExpandedFrame: NSRect?
    var pendingPillCenterAfterCollapse: NSPoint?
    /// Posición de la píldora antes de agrandar la pieza (se restaura al achicarla).
    var pillCenterBeforeZoom: NSPoint?
    var wasDockedAtLaunch = false
    // adjuntos arrastrados/pegados al panel
    var pendingAttachments: [[String: String]] = []
    // barra de menú / widget
    var todayCost: Double = 0
    var todayTasks: Int = 0
    var monthCost: Double = 0
    var menuStatsLoaded = false
    // grabador de rutinas
    var routineRecording = false
    var routinesRecordButton: ActionButton?
    var routinesHintLabel: NSTextField?
    // modo turbo / silencioso
    var turboEnabled = false
    var turboButton: ClickButton!
    var ccTurboSwitch: NSSwitch?
    // portapapeles inteligente
    var clipboardWindow: NSPanel?
    var clipboardList: NSView?
    var clipboardScroll: NSScrollView?
    var clipboardStatus: NSTextField?
    var lookHotKeyRef: EventHotKeyRef?
    var lookHotKeyOK = false
    var lookHotKeyHandler: EventHandlerRef?
    var toggleHotKeyRef: EventHotKeyRef?
    var pauseHotKeyRef: EventHotKeyRef?
    var toggleHotKeyOK = false
    var pauseHotKeyOK = false
    var pendingLookQuestion: String?
    var panelHiddenForShot = false
    var dimWork: DispatchWorkItem?
    var nebuHoverAnimating = false
    var hoverAnimTimer: Timer?
    var hoverStartAlpha: CGFloat = 1
    var hoverTargetAlpha: CGFloat = 1
    var hoverStartAt: CFTimeInterval = 0
    let hoverAnimDuration: CFTimeInterval = 0.7

    // ventanas extra
    var examplesView: NSView?
    var historyWindow: NSPanel?
    var historyText: NSTextView?
    var historySearch: NSSearchField?
    var historyStatus: NSTextField?
    var historyList: NSView?
    var historyScroll: NSScrollView?
    var historyConversations: [[String: Any]] = []
    var guideWindow: NSPanel?
    var journalWindow: NSPanel?
    var journalDoc: NSView?
    var journalScroll: NSScrollView?
    var journalStatus: NSTextField?
    var memoryWindow: NSPanel?
    var memoryList: NSView?
    var memoryScroll: NSScrollView?
    var memoryField: NSTextField?
    var memoryStatus: NSTextField?
    var memoryItemsCache: [[String: Any]] = []
    var memorySummariesCache: [[String: Any]] = []
    var memoryConflictsCache: [[String: Any]] = []
    var memoryGraphNodes: [[String: Any]] = []
    var memoryGraphEdges: [[String: Any]] = []
    // avisos accionables (notificaciones con botones)
    var noticePanel: NSPanel?
    var noticeHideWork: DispatchWorkItem?
    var noticeID: String = ""
    var routinesWindow: NSPanel?
    var routinesList: NSView?
    var routinesScroll: NSScrollView?
    var lookWork: DispatchWorkItem?

    // centro de control
    var ccWindow: NSPanel?
    var ccSpendLabel: NSTextField?
    var ccPermLabel: NSTextField?
    var ccAppsLabel: NSTextField?
    var ccModelLabel: NSTextField?
    var ccBudgetField: NSTextField?
    var ccReadSwitch: NSSwitch?
    var ccMessageLabel: NSTextField?
    var ccHealthLabel: NSTextField?

    // tarjeta de "lo que Nebu tiene que decir" (sin micrófono, volumen ni iconos; crece con el texto)
    var speechWindow: NSPanel!
    var speechView: SpeechCardView!
    var speechVisual: NSGlassEffectView!
    var speechLabel: NSTextField!
    var speechHideWork: DispatchWorkItem?
    var speechHideAt: Date?
    var speechTargetChars: [Character] = []
    var speechShownCount = 0
    var speechDisplayed = ""
    var speechTimer: Timer?
    var speechIsFinal = false
    var speechDragging = false
    // Posición elegida por el usuario (esquina superior izquierda, coords Cocoa). Si es nil, la tarjeta
    // se coloca sola junto al panel. Se recuerda durante la sesión para que los siguientes avisos no
    // vuelvan a tapar lo mismo; se puede restaurar con POST /speech/reset-position.
    var speechUserTopLeft: NSPoint?
    var speechAnimToken = 0
    // Tarjeta de texto: alto completo del texto (sin recortes), alto visible y desplazamiento interno
    // (solo si un texto extremadamente largo no cupiera entero en la pantalla).
    var speechClip: NSView!
    var speechMoreLabel: NSTextField!
    var speechFontSize: CGFloat = 14.5
    var speechTextH: CGFloat = 0
    var speechViewH: CGFloat = 0
    var speechOverflow = false
    var speechScrollY: CGFloat = 0
    var speechMaxScroll: CGFloat = 0
    var speechMeasureLabel: NSTextField!   // etiqueta fuera de pantalla para medir el alto real de NSTextField
    var speechChoiceText = ""
    var speechChoiceMaxW: CGFloat = 372
    var speechChoiceFont: CGFloat = 14.5
    var speechChoiceMaxTextH: CGFloat = 0

    // el agente está trabajando (para mostrar el botón de detener)
    var agentBusy = false

    // conversación por voz
    var recordingByToggle = false
    var recordingCapTimer: Timer?
    // Dictado largo: prefijo ya transcrito de una interrupción (se continúa al reanudar) y último texto dictado
    var dictationSavedText = ""
    var lastVoiceTranscript = ""
    /// Token de sesión de voz: invalida transcripciones en curso si el usuario cancela (doble Esc / abortVoice).
    var voiceSessionToken = 0
    var voiceTranscribingToken: Int? = nil
    var voiceTickTimer: Timer?
    var voiceRecoveredNoticeUntil: CFTimeInterval = 0
    var lugarcitoPendingStore: DispatchWorkItem?
    /// Solo pruebas: los dictados no se envían al agente; se registran en `lastVoiceTranscript`.
    var voiceTestMode = false

    // manos libres: escucha continua con detección de silencio (opt-in, se recuerda entre sesiones)
    var handsFreeEnabled = false
    var handsFreeTimer: Timer?
    var handsFreeState = "off"   // off | waiting | hearing | sending
    var handsFreeLastStartAt: CFTimeInterval = 0
    let hfSilence: CFTimeInterval = 2.2    // pausa más larga antes de enviar en manos libres (dictados con pausas naturales)
    let hfMinSpeech: CFTimeInterval = 0.25

    var messages: [(text: String, kind: String)] = []
    var lastLine = "Nebu · en espera"
    var transientStatus: String?
    var dotKind = "idle"
    var isExpanded = false
    var collapseTimer: Timer?
    var idleTimer: Timer?

    // voz
    var voiceOverlay: String?
    var voiceOverlayKind: String?
    var pttKeyDown = false
    var isTranscribing = false
    var hotKeyRef: EventHotKeyRef?
    var hotKeyHandler: EventHandlerRef?
    var hotKeyOK = false
    var testSessionOverride: String?
    var appBeforeFocus: NSRunningApplication?
    var lastNonStatusText = ""
    var lastNonStatusAt = Date.distantPast
    var liveText = ""

    // confirmación con cuenta atrás (píldora tipo Skydive)
    var confirmPanel: NSPanel!
    var confirmQuestionLabel: NSTextField!
    var confirmDetailsLabel: NSTextField!
    var confirmSubLabel: NSTextField!
    var confirmOKButton: ClickButton!
    var confirmCancelButton: ClickButton!
    var confirmTimer: Timer?
    var confirmCompletion: (([String: Any]) -> Void)?
    var confirmDeadline: Date = Date()
    var confirmSeconds = 6
    var confirmKeyMonitor: Any?

    // monitores de entrada física (doble Esc para detener / toma de control)
    var localKeyMonitor: Any?
    var globalInputMonitor: Any?
    var lastEscAt: CFTimeInterval = 0

    // MARK: - Ciclo de vida

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        FXOverlay.shared.setup()
        buildPanel()
        buildSpeechWindow()
        buildStatusItem()
        setupHotKey()
        setupInputMonitors()
        if let e = NebuConfig.load()["reasoning_effort"] as? String, nebuEffortStages.contains(e) { nebuEffort = e }
        if let t = NebuConfig.load()["turbo"] as? Bool { turboEnabled = t }
        if let initAnim = nebuAnim(nebuLoopKey(for: "idle")) { activePetStage = initAnim.stage }
        wasDockedAtLaunch = UserDefaults.standard.bool(forKey: "lugarcitoDocked")
        LugarcitoController.shared.setup()
        initialPosition()
        if wasDockedAtLaunch { restoreLugarcitoIfDocked() }
        window.orderFrontRegardless()
        preloadNebuAnimations()
        refreshVoiceIcons()
        refreshUI()
        http = PanelHTTP()
        http?.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { Task { await BackendClient.refreshPlanState() } }
        Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { _ in Task { await BackendClient.refreshPlanState() } }
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.updateNebuDimming(); self?.updateStatusItemUI() }
        let ht = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in self?.updateHitRegion() }
        RunLoop.main.add(ht, forMode: .common)
        hitRegionTimer = ht
        setupHitMonitors()
        setupNebuReactions()
        setupSwipeMicGesture()
        setupVoiceCallbacks()
        NotificationCenter.default.addObserver(self, selector: #selector(screenParametersChanged(_:)), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        refreshMenuStats()
        refreshRoutineRecordingState()
        Timer.scheduledTimer(withTimeInterval: 6.0, repeats: true) { [weak self] _ in
            self?.refreshMenuStats()
            self?.refreshRoutineRecordingState()
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(activeAppChanged(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        if UserDefaults.standard.bool(forKey: "handsFree") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.setHandsFree(true, announce: false) }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Clic en el icono del Dock: mostrar/desplegar el panel de Nebu.
        if !isExpanded {
            if isDockedAtHome, let b = LugarcitoController.shared.dockedBox {
                openFromLugarcito(b)
            } else {
                setExpanded(true, focusInput: true)
            }
        } else {
            NSApp.activate(ignoringOtherApps: true)
            window.orderFrontRegardless()
            window.makeKey()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        FXOverlay.shared.endActivity()
    }

    // MARK: - UI

    func makeLabel(_ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor) -> PassthroughLabel {
        let l = PassthroughLabel(frame: .zero)
        l.isEditable = false
        l.isSelectable = false
        l.isBezeled = false
        l.isBordered = false
        l.drawsBackground = false
        l.font = NSFont.systemFont(ofSize: size, weight: weight)
        l.textColor = color
        l.lineBreakMode = .byTruncatingTail
        l.maximumNumberOfLines = 1
        return l
    }

    func makeIconButton(_ symbol: String, _ tooltip: String, _ action: Selector) -> ClickButton {
        let b = ClickButton()
        b.isBordered = false
        b.imagePosition = .imageOnly
        b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .medium))
        b.target = self
        b.action = action
        b.toolTip = tooltip
        return b
    }

    func buildPanel() {
        let initialSize = NSSize(width: COLLAPSED_WIDTH, height: COLLAPSED_BAND_HEIGHT + DEFAULT_PET_STAGE.height)
        let panel = NebuPanel(contentRect: NSRect(origin: .zero, size: initialSize),
                                 styleMask: [.borderless],
                                 backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.ignoresMouseEvents = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.acceptsMouseMovedEvents = true
        panel.isReleasedWhenClosed = false
        panel.title = "Nebu"
        panel.delegate = self

        let root = NSView(frame: NSRect(origin: .zero, size: initialSize))
        root.wantsLayer = true
        panel.contentView = root

        // fondo de vidrio claro nativo (NSGlassEffectView .clear, sin tinte): el color sale del fondo
        let vg = makeClearGlass(corner: 28)
        vg.frame = root.bounds
        vg.autoresizingMask = [.width, .height]
        visual = vg
        root.addSubview(visual)

        // píldora interactiva: contenedor con reacciones propias (hover/press/rebote) + vidrio + contenido
        let pgrp = InteractivePillView(frame: .zero)
        pgrp.wantsLayer = true
        pillGroup = pgrp
        let pg = makeClearGlass(corner: 15, interactive: true)
        pg.frame = pgrp.bounds
        pg.autoresizingMask = []
        pillBack = pg
        pgrp.addSubview(pg)

        // Nebu: mascota de Nebu (modo minimizado). Reemplaza al orbe; cambia de expresión según el estado.
        orbContainer = NSView(frame: .zero)
        orbContainer.wantsLayer = true
        orbContainer.layer?.backgroundColor = NSColor.clear.cgColor
        nebuLayer = CALayer()
        nebuLayer.bounds = CGRect(x: 0, y: 0, width: DEFAULT_PET_STAGE.width, height: DEFAULT_PET_STAGE.height)
        nebuLayer.position = CGPoint(x: DEFAULT_PET_STAGE.width / 2, y: DEFAULT_PET_STAGE.height / 2)
        nebuLayer.contentsGravity = .resize
        nebuLayer.contentsScale = 2
        nebuLayer.minificationFilter = .linear
        nebuLayer.magnificationFilter = .linear
        orbContainer.layer?.addSublayer(nebuLayer)
        orbContainer.layer?.shadowColor = NSColor.black.cgColor
        orbContainer.layer?.shadowOpacity = 0.28
        orbContainer.layer?.shadowRadius = 7
        orbContainer.layer?.shadowOffset = CGSize(width: 0, height: -2)
        root.addSubview(orbContainer)
        // La píldora se dibuja por encima del orbe: su borde superior se solapa ~5 pt con la
        // franja inferior de la caja canónica (reservada a partículas bajo el suelo).
        root.addSubview(pillGroup, positioned: .above, relativeTo: orbContainer)
        // reacciones y funciones de la píldora (hover, press con rebote, clic para abrir, arrastre)
        pillGroup.onClick = { [weak self] in self?.setExpanded(true, focusInput: true) }
        pillGroup.onHover = { [weak self] in self?.panelHovered() }
        pillGroup.onDragStart = { [weak self] in
            guard let self = self else { return }
            self.draggingPanel = true
            self.restorePanelAlpha()
            self.beginPanelDrag()
        }
        pillGroup.onDragMoved = { [weak self] dx, dy in self?.dragPanel(by: NSPoint(x: dx, y: dy)) }
        pillGroup.onDragEnd = { [weak self] in
            guard let self = self else { return }
            self.finishPanelDrag()
            self.draggingPanel = false
            self.updateHitRegion()
        }

        overlay = OverlayView(frame: root.bounds)
        overlay.autoresizingMask = [.width, .height]
        overlay.onClick = { [weak self] in
            guard let self = self else { return }
            if !self.isExpanded {
                let loc = self.window.mouseLocationOutsideOfEventStream
                if self.petHitContains(loc) {
                    // Clic en Nebu: solo reacciona si está TRANQUILO. Triple clic = modo fiesta.
                    self.nebuHandlePetClick()
                    return
                }
                self.setExpanded(true, focusInput: true)
            }
        }
        root.addSubview(overlay)

        dot = makeLabel(12, .semibold, .white)
        dot.alignment = .center
        dot.stringValue = symbolForKind("idle")
        root.addSubview(dot)

        titleLabel = makeLabel(13, .semibold, .white)
        titleLabel.stringValue = "Nebu"
        titleLabel.shadow = textShadow(alpha: 0.82, blur: 3.0)
        root.addSubview(titleLabel)

        nebuMini = NSImageView(frame: .zero)
        nebuMini.imageScaling = .scaleProportionallyUpOrDown
        nebuMini.animates = false
        nebuMini.image = PanelController.loadNebuNSImage("1_nebu_original")
        nebuMini.isHidden = true
        root.addSubview(nebuMini)

        pillLabel = makeLabel(12.5, .semibold, .white)
        pillLabel.stringValue = lastLine
        pillLabel.shadow = textShadow(alpha: 0.85, blur: 3.5)
        pillGroup.addSubview(pillLabel)

        statusLabel = makeLabel(11, .regular, NSColor.white.withAlphaComponent(0.90))
        statusLabel.shadow = textShadow(alpha: 0.82, blur: 3.0)
        root.addSubview(statusLabel)

        micButton = makeIconButton("mic.fill", "Hablar: pulsa para escuchar; otra vez para enviar", #selector(talkButtonTapped))
        pillGroup.addSubview(micButton)
        headerMicButton = makeIconButton("mic.fill", "Hablar: pulsa para escuchar; otra vez para enviar", #selector(talkButtonTapped))
        headerMicButton.isHidden = true
        root.addSubview(headerMicButton)

        // Botón de emotes/acciones de Nebu (en la píldora colapsada y en la cabecera expandida)
        actionsButton = makeIconButton("face.smiling", "Emotes y acciones de Nebu", #selector(toggleActionsPanel))
        actionsButton.contentTintColor = NSColor.white.withAlphaComponent(0.95)
        pillGroup.addSubview(actionsButton)
        headerActionsButton = makeIconButton("face.smiling", "Emotes y acciones de Nebu", #selector(toggleActionsPanel))
        headerActionsButton.contentTintColor = NSColor.white.withAlphaComponent(0.9)
        headerActionsButton.isHidden = true
        root.addSubview(headerActionsButton)

        pillTaskStopButton = ClickButton()
        pillTaskStopButton.isBordered = false
        pillTaskStopButton.imagePosition = .imageOnly
        pillTaskStopButton.image = NSImage(systemSymbolName: "stop.fill", accessibilityDescription: "Detener tarea")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9, weight: .bold))
        pillTaskStopButton.contentTintColor = .black
        pillTaskStopButton.wantsLayer = true
        pillTaskStopButton.layer?.backgroundColor = NSColor.white.cgColor
        pillTaskStopButton.layer?.cornerRadius = 9
        pillTaskStopButton.target = self
        pillTaskStopButton.action = #selector(pillTaskStopTapped)
        pillTaskStopButton.toolTip = "Detener la tarea en curso"
        pillTaskStopButton.isHidden = true
        pillGroup.addSubview(pillTaskStopButton)

        pillPauseButton = ClickButton()
        pillPauseButton.isBordered = false
        pillPauseButton.imagePosition = .imageOnly
        pillPauseButton.image = NSImage(systemSymbolName: "pause.fill", accessibilityDescription: "Pausar tarea")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9, weight: .bold))
        pillPauseButton.contentTintColor = .black
        pillPauseButton.wantsLayer = true
        pillPauseButton.layer?.backgroundColor = NSColor.white.cgColor
        pillPauseButton.layer?.cornerRadius = 9
        pillPauseButton.target = self
        pillPauseButton.action = #selector(pillPauseTapped)
        pillPauseButton.toolTip = "Pausar la tarea (se puede reanudar)"
        pillPauseButton.isHidden = true
        pillGroup.addSubview(pillPauseButton)

        gearButton = makeIconButton("gearshape.fill", "Ajustes: API key y modelo", #selector(openSettings))
        root.addSubview(gearButton)

        windowButton = makeIconButton("macwindow", "Hablar de esta ventana (\(WINDOW_HOTKEY_LABEL))", #selector(menuWindowContext))
        root.addSubview(windowButton)

        turboButton = makeIconButton("bolt", "Modo turbo", #selector(toggleTurbo))
        turboButton.wantsLayer = true
        root.addSubview(turboButton)

        collapseButton = makeIconButton("chevron.up", "Colapsar", #selector(collapseTapped))
        collapseButton.image = NSImage(systemSymbolName: "chevron.up", accessibilityDescription: "Colapsar")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        collapseButton.contentTintColor = NSColor.white.withAlphaComponent(0.8)
        root.addSubview(collapseButton)

        separator = NSBox(frame: .zero)
        separator.boxType = .separator
        root.addSubview(separator)

        let sv = NSScrollView(frame: .zero)
        sv.drawsBackground = false
        sv.hasVerticalScroller = true
        sv.autohidesScrollers = true
        sv.borderType = .noBorder
        sv.verticalScrollElasticity = .allowed
        let tv = NSTextView(frame: .zero)
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.backgroundColor = .clear
        tv.textColor = .white
        tv.font = NSFont.systemFont(ofSize: 12.5)
        tv.textContainerInset = NSSize(width: 2, height: 4)
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainer?.widthTracksTextView = true
        sv.documentView = tv
        textView = tv
        scrollView = sv
        root.addSubview(sv)

        // Chips de ejemplos (solo visibles cuando el chat está vacío y el panel expandido)
        let ev = NSView(frame: .zero)
        ev.wantsLayer = true
        examplesView = ev
        let chipDefs: [(String, () -> Void)] = [
            ("📸  Resume mi pantalla", { [weak self] in self?.exampleScreen() }),
            ("📁  Ordena mi carpeta Descargas", { [weak self] in self?.exampleDownloads() }),
            ("🔎  Investiga y hazme un informe", { [weak self] in self?.exampleResearch() }),
        ]
        for (title, action) in chipDefs {
            // cada sugerencia es una cápsula de vidrio con su botón transparente encima
            let chip = NSView(frame: .zero)
            chip.wantsLayer = true
            let cg = makeFillView(corner: 15, alpha: 0.06, borderAlpha: 0.16, white: 1.0)
            cg.frame = chip.bounds
            cg.autoresizingMask = [.width, .height]
            chip.addSubview(cg)
            let b = ActionButton(title: title, fontSize: 12, fg: .white, bg: .clear, onClick: action)
            b.alignment = .left
            b.frame = chip.bounds
            b.autoresizingMask = [.width, .height]
            b.shadow = textShadow(alpha: 0.82, blur: 3.0)
            chip.addSubview(b)
            ev.addSubview(chip)
        }
        ev.isHidden = true
        root.addSubview(ev)

        // cápsula de vidrio del campo de escritura
        let ig = makeFillView(corner: 16, alpha: 0.07, borderAlpha: 0.22, white: 1.0)
        ig.isHidden = true
        inputFill = ig
        root.addSubview(inputFill)
        inputContainer = NSView(frame: .zero)
        inputContainer.wantsLayer = true
        inputContainer.layer?.backgroundColor = NSColor.clear.cgColor
        root.addSubview(inputContainer)

        inputField = NSTextField(frame: .zero)
        inputField.isBezeled = false
        inputField.isBordered = false
        inputField.drawsBackground = false
        inputField.focusRingType = .none
        inputField.textColor = .white
        inputField.font = NSFont.systemFont(ofSize: 13)
        inputField.placeholderAttributedString = NSAttributedString(
            string: "Escríbele a Nebu…",
            attributes: [.foregroundColor: NSColor.white.withAlphaComponent(0.72), .font: NSFont.systemFont(ofSize: 13.5, weight: .regular), .shadow: textShadow(alpha: 0.80, blur: 3.2)]
        )
        inputField.font = NSFont.systemFont(ofSize: 13.5)
        inputField.shadow = textShadow(alpha: 0.75, blur: 3.0)
        inputField.delegate = self
        inputField.usesSingleLineMode = true
        inputField.cell?.wraps = false
        inputField.cell?.isScrollable = true
        inputContainer.addSubview(inputField)

        let tg = makeFillView(corner: 14, alpha: 0.07, borderAlpha: 0.20, white: 1.0)
        tg.isHidden = true
        talkFill = tg
        root.addSubview(talkFill)
        let sg = makeFillView(corner: 14, alpha: 0.07, borderAlpha: 0.20, white: 1.0)
        sg.isHidden = true
        sendFill = sg
        root.addSubview(sendFill)
        talkButton = ClickButton()
        talkButton.isBordered = false
        talkButton.imagePosition = .imageOnly
        talkButton.image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "Hablar")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 17, weight: .medium))
        talkButton.contentTintColor = .white
        talkButton.target = self
        talkButton.action = #selector(talkButtonTapped)
        talkButton.toolTip = "Hablar: pulsa para escuchar; otra vez para enviar"
        root.addSubview(talkButton)

        sendButton = ClickButton()
        sendButton.isBordered = false
        sendButton.imagePosition = .imageOnly
        sendButton.image = NSImage(systemSymbolName: "arrow.up.circle.fill", accessibilityDescription: "Enviar")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 21, weight: .medium))
        sendButton.target = self
        sendButton.action = #selector(sendOrStopTapped)
        sendButton.toolTip = "Enviar (Enter)"
        root.addSubview(sendButton)

        window = panel
        layoutViews()
    }

    static func loadNebuImage(_ name: String) -> CGImage? {
        var paths: [String] = []
        if let r = Bundle.main.resourcePath { paths.append(r + "/nebu/" + name + ".png") }
        paths.append(SKYDIVE_DIR + "/nebu/" + name + ".png")
        for p in paths {
            if let img = NSImage(contentsOfFile: p), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) { return cg }
        }
        return nil
    }
    static func loadNebuNSImage(_ name: String) -> NSImage? {
        if let cg = loadNebuImage(name) { return NSImage(cgImage: cg, size: NSSize(width: 32, height: 32)) }
        return nil
    }
    static func nebuGIFPath(_ name: String) -> String? {
        var paths: [String] = []
        if let r = Bundle.main.resourcePath { paths.append(r + "/nebu/" + name + ".gif") }
        paths.append(SKYDIVE_DIR + "/nebu/" + name + ".gif")
        return paths.first { FileManager.default.fileExists(atPath: $0) }
    }
    /// Carga un GIF animado nuevo (NSImageView lo reproduce; instancia nueva = empieza desde el frame 0).
    static func loadNebuGIF(_ name: String) -> NSImage? {
        guard let p = nebuGIFPath(name) else { return nil }
        return NSImage(contentsOfFile: p)
    }
    /// Duración total del GIF en segundos (suma de delays de sus frames).
    static func nebuGIFDuration(_ name: String) -> Double? {
        guard let p = nebuGIFPath(name), let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil) else { return nil }
        let n = CGImageSourceGetCount(src)
        guard n > 0 else { return nil }
        var total = 0.0
        for i in 0..<n {
            if let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any],
               let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
                let d = (gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
                total += max(0.02, d)
            } else { total += 0.1 }
        }
        return total > 0 ? total : nil
    }

    /// Orbe azul estilo "blossom" de Skydive: blob con pétalos, degradado cian→azul y dardo interior.
    static func makeOrbImage(size: CGFloat) -> CGImage? {
        let S: CGFloat = 3
        let px = Int(size * S)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: S, y: S)
        ctx.translateBy(x: 0, y: size)
        ctx.scaleBy(x: 1, y: -1)
        ctx.setShouldAntialias(true)
        let c = CGPoint(x: size / 2, y: size / 2)
        let bloom = CGMutablePath()
        let pr: CGFloat = size * 0.195
        let ring: CGFloat = size * 0.205
        for i in 0..<7 {
            let ang = CGFloat(i) * (2 * .pi / 7) - .pi / 2
            let p = CGPoint(x: c.x + cos(ang) * ring, y: c.y + sin(ang) * ring)
            bloom.addEllipse(in: CGRect(x: p.x - pr, y: p.y - pr, width: pr * 2, height: pr * 2))
        }
        bloom.addEllipse(in: CGRect(x: c.x - size * 0.30, y: c.y - size * 0.30, width: size * 0.60, height: size * 0.60))
        ctx.saveGState()
        ctx.addPath(bloom)
        ctx.clip()
        let g = CGGradient(colorsSpace: cs, colors: [
            CGColor(colorSpace: cs, components: [0.63, 0.91, 1.0, 1])!,
            CGColor(colorSpace: cs, components: [0.25, 0.63, 1.0, 1])!,
            CGColor(colorSpace: cs, components: [0.09, 0.33, 0.90, 1])!,
        ] as CFArray, locations: [0.0, 0.5, 1.0])!
        ctx.drawLinearGradient(g, start: CGPoint(x: size * 0.18, y: size * 0.12), end: CGPoint(x: size * 0.85, y: size * 0.92),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        let gloss = CGGradient(colorsSpace: cs, colors: [
            CGColor(colorSpace: cs, components: [1, 1, 1, 0.55])!,
            CGColor(colorSpace: cs, components: [1, 1, 1, 0.0])!,
        ] as CFArray, locations: [0, 1])!
        ctx.saveGState()
        ctx.translateBy(x: size * 0.38, y: size * 0.30)
        ctx.scaleBy(x: 1.0, y: 0.55)
        ctx.drawRadialGradient(gloss, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: size * 0.34, options: [])
        ctx.restoreGState()
        let shade = CGGradient(colorsSpace: cs, colors: [
            CGColor(colorSpace: cs, components: [0.04, 0.18, 0.62, 0.35])!,
            CGColor(colorSpace: cs, components: [0.04, 0.18, 0.62, 0.0])!,
        ] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(shade, start: CGPoint(x: size * 0.6, y: size * 0.92), end: CGPoint(x: size * 0.45, y: size * 0.5),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
        // dardo interior (logo)
        let dart = CGMutablePath()
        let tx = size * 0.5, ty = size * 0.5
        dart.move(to: CGPoint(x: tx + size * 0.10, y: ty))
        dart.addLine(to: CGPoint(x: tx - size * 0.085, y: ty - size * 0.075))
        dart.addLine(to: CGPoint(x: tx - size * 0.045, y: ty))
        dart.addLine(to: CGPoint(x: tx - size * 0.085, y: ty + size * 0.075))
        dart.closeSubpath()
        let dark = CGColor(colorSpace: cs, components: [0.07, 0.24, 0.74, 0.92])!
        ctx.addPath(dart)
        ctx.setFillColor(dark)
        ctx.fillPath()
        ctx.addPath(dart)
        ctx.setStrokeColor(dark)
        ctx.setLineWidth(size * 0.035)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        return ctx.makeImage()
    }

    func planProgressShort() -> String {
        guard !planSteps.isEmpty else { return "" }
        let idx = min(max(planActiveIndex, 0), planSteps.count - 1)
        let t = planSteps[idx].title
        let short = t.count > 28 ? String(t.prefix(27)) + "…" : t
        return "\(idx + 1)/\(planSteps.count) · \(short)"
    }

    func pillDisplayText() -> String {
        if let ov = voiceOverlayText() { return ov }
        if VoiceManager.shared.isRecording && handsFreeEnabled {
            return handsFreeState == "hearing" ? "🔴 Te escucho…" : "🎙️ Manos libres"
        }
        if handsFreeEnabled && dotKind == "idle" && !planInterrupted && !planPaused { return "🎙️ Manos libres" }
        if !planSteps.isEmpty && planStatus != "cancelled" {
            if planPaused || (planInterrupted && agentBusy) { return "⏸ Pausado · \(planProgressShort())" }
            if planInterrupted && !agentBusy { return "⏸ Tarea interrumpida · pulsa ▶ para reanudar" }
            if agentBusy { return "📋 \(planProgressShort())" }
        }
        if dotKind == "idle" { return (turboEnabled && lastLine == "Nebu · en espera") ? "⚡ Turbo · en espera" : lastLine }
        return "\(symbolForKind(dotKind)) \(lastLine)"
    }

    func layoutViews() {
        guard let root = window.contentView else { return }
        // Mientras el usuario arrastra el panel (píldora/mascota/ventana) NO se recalcula la geometría
        // desde las anclas: `collapsedPetCX/collapsedGroundY` solo se actualizan al soltar, así que un
        // refreshUI() en pleno arrastre (estado, reacción, plan…) devolvía la ventana al punto de partida.
        if !isExpanded && !draggingPanel { _ = recomputeCollapsedGeometry() }
        let W = root.bounds.width
        let H = root.bounds.height
        let expanded = isExpanded
        visual.isHidden = !expanded
        orbContainer.isHidden = expanded || isDockedAtHome || orbHiddenForGrab
        pillGroup.isHidden = expanded
        headerMicButton.isHidden = !expanded
        headerActionsButton?.isHidden = !expanded
        titleLabel.isHidden = !expanded
        statusLabel.isHidden = !expanded
        separator.isHidden = !expanded
        scrollView.isHidden = !expanded
        collapseButton.isHidden = !expanded
        gearButton.isHidden = !expanded
        windowButton?.isHidden = !expanded
        turboButton?.isHidden = !expanded
        inputContainer.isHidden = !expanded
        inputFill.isHidden = !expanded
        talkFill.isHidden = !expanded
        sendFill.isHidden = !expanded
        talkButton.isHidden = !expanded
        sendButton.isHidden = !expanded
        pillLabel.isHidden = expanded
        micButton.isHidden = false
        dot.isHidden = true
        nebuMini?.isHidden = !expanded
        if let ev = examplesView {
            let showExamples = expanded && messages.isEmpty && planSteps.isEmpty && !lookPending
            ev.isHidden = !showExamples
            if showExamples {
                let ew = W - 48
                ev.frame = NSRect(x: 24, y: 150, width: ew, height: 114)
                for (i, sub) in ev.subviews.enumerated() {
                    sub.frame = NSRect(x: 0, y: CGFloat(2 - i) * 38 + 4, width: ew, height: 30)
                }
            }
        }
        if expanded {
            pillTaskStopButton.isHidden = true
            pillPauseButton.isHidden = true
            nebuMini?.frame = NSRect(x: 4, y: H - 33, width: 26, height: 26)
            titleLabel.frame = NSRect(x: 34, y: H - 29, width: 146, height: 20)
            collapseButton.frame = NSRect(x: W - 36, y: H - 33, width: 28, height: 28)
            headerMicButton.frame = NSRect(x: W - 68, y: H - 33, width: 28, height: 28)
            headerActionsButton?.frame = NSRect(x: W - 196, y: H - 33, width: 28, height: 28)
            gearButton.frame = NSRect(x: W - 100, y: H - 33, width: 28, height: 28)
            windowButton.frame = NSRect(x: W - 132, y: H - 33, width: 28, height: 28)
            turboButton.frame = NSRect(x: W - 164, y: H - 33, width: 28, height: 28)
            separator.frame = NSRect(x: 0, y: H - 41, width: W, height: 1)
            scrollView.frame = NSRect(x: 12, y: 76, width: W - 24, height: max(40, H - 76 - 42))
            let iw = W - 88
            inputContainer.frame = NSRect(x: 12, y: 35, width: iw, height: 34)
            inputFill.frame = inputContainer.frame
            inputField.frame = NSRect(x: 14, y: 7, width: iw - 28, height: 20)
            talkButton.frame = NSRect(x: W - 72, y: 38, width: 28, height: 28)
            sendButton.frame = NSRect(x: W - 40, y: 38, width: 28, height: 28)
            talkFill.frame = talkButton.frame
            sendFill.frame = sendButton.frame
            statusLabel.frame = NSRect(x: 14, y: 14, width: W - 28, height: 15)
            let cw = scrollView.contentSize.width
            if textView.frame.width != cw {
                textView.frame = NSRect(x: 0, y: 0, width: cw, height: max(10, textView.frame.height))
            }
        } else {
            positionCollapsedSubviews(root: root)
        }
    }

    /// Cuando Nebu está en su lugarcito, la ventana principal queda solo con la píldora
    /// (sin mascota), anclada donde estaba la píldora o donde el usuario la arrastre.
    func recomputeDockedPillGeometry() -> Bool {
        guard !isExpanded, let win = window else { return false }
        let probe = dockedPillCenter
        let vis = targetScreenForAnchor(probe)?.visibleFrame ?? (NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800))
        let pillW = collapsedPillWidth(screenWidth: vis.width)
        let h: CGFloat = 42
        var x = dockedPillCenter.x - pillW / 2
        var y = dockedPillCenter.y - h / 2
        x = min(max(x, vis.minX), max(vis.minX, vis.maxX - pillW))
        y = min(max(y, vis.minY), max(vis.minY, vis.maxY - h))
        let frame = NSRect(x: x, y: y, width: pillW, height: h)
        collapsedOrbFrame = .zero
        collapsedPillFrame = NSRect(x: 0, y: 6, width: pillW, height: 30)
        effectivePetCX = frame.midX
        effectiveGroundY = frame.minY
        let f = win.frame
        if abs(f.minX - frame.minX) > 0.01 || abs(f.minY - frame.minY) > 0.01 || abs(f.width - frame.width) > 0.01 || abs(f.height - frame.height) > 0.01 {
            win.setFrame(frame, display: true)
        }
        return true
    }

    /// Coloca mascota y píldora dentro de la ventana colapsada usando la geometría cacheada
    /// (la ventana es la unión exacta de ambas; la píldora se desliza si la mascota toca un lateral).
    func positionCollapsedSubviews(root: NSView) {
        let orbF = collapsedOrbFrame.width > 0 ? collapsedOrbFrame : NSRect(x: 0, y: COLLAPSED_BAND_HEIGHT - CANONICAL_BELOW, width: CANONICAL_PET_SIZE.width, height: CANONICAL_PET_SIZE.height)
        orbContainer.frame = orbF
        if let l = nebuLayer {
            // La caja visible (orbF) es siempre la celda canónica; dentro de ella cada animación
            // se coloca por su ancla (centro X y línea de suelo) para que la mascota no se desplace
            // ni cambie de escala entre variantes/estados/evoluciones.
            let st = activePetStage ?? CANONICAL_STAGE
            let r = PetStageBuilder.layerRect(for: st)
            l.bounds = CGRect(origin: .zero, size: st.size)
            l.position = CGPoint(x: r.midX, y: r.midY)
        }
        let text = pillDisplayText()
        let font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        let recording = VoiceManager.shared.isRecording
        let busy = agentBusy
        let pauseVisible = (busy || planPaused || (planInterrupted && !busy)) && !recording
        let pillH: CGFloat = 30
        let micSize: CGFloat = 24
        let actionSize: CGFloat = 24
        let stopSize: CGFloat = 18
        let pillF = collapsedPillFrame.width > 0 ? collapsedPillFrame : NSRect(x: 0, y: 4, width: 180, height: 30)
        let pad = PILL_HOVER_PAD
        let pillW = max(1, pillF.width - 2 * pad)
        pillGroup.frame = pillF
        pillBack.frame = NSRect(x: pad, y: 0, width: pillW, height: pillH)
        var bx = pillW - 6 - micSize
        micButton.frame = NSRect(x: pad + bx, y: (pillH - micSize) / 2, width: micSize, height: micSize)
        var nextX = bx - 4
        actionsButton.frame = NSRect(x: pad + nextX - actionSize, y: (pillH - actionSize) / 2, width: actionSize, height: actionSize)
        nextX -= (actionSize + 4)
        pillTaskStopButton.isHidden = true
        if busy {
            pillTaskStopButton.isHidden = false
            pillTaskStopButton.frame = NSRect(x: pad + nextX - stopSize, y: (pillH - stopSize) / 2, width: stopSize, height: stopSize)
            nextX -= (stopSize + 4)
        }
        pillPauseButton.isHidden = true
        if pauseVisible {
            pillPauseButton.isHidden = false
            pillPauseButton.frame = NSRect(x: pad + nextX - stopSize, y: (pillH - stopSize) / 2, width: stopSize, height: stopSize)
            nextX -= (stopSize + 4)
            let showPlay = planPaused || (planInterrupted && !busy)
            pillPauseButton.image = NSImage(systemSymbolName: showPlay ? "play.fill" : "pause.fill", accessibilityDescription: showPlay ? "Reanudar tarea" : "Pausar tarea")?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9, weight: .bold))
            pillPauseButton.toolTip = showPlay ? "Reanudar la tarea" : "Pausar la tarea (se puede reanudar)"
        }
        pillLabel.font = font
        pillLabel.frame = NSRect(x: pad + 14, y: (pillH - 18) / 2, width: max(24, nextX - 14 - 2), height: 18)
    }

    func nebuEffortKey(_ stage: String) -> String { return "nebu_esfuerzo_\(stage)" }

    func nebuThinkingKey(_ stage: String) -> String { return "nebu_pensando_\(stage)" }
    func nebuListoKey(_ stage: String) -> String { return "nebu_listo_\(stage)" }

    /// Animación de cada aspecto de Nebu según su estado y su nivel de esfuerzo actual.
    func nebuLoopKey(for mode: String) -> String {
        switch mode {
        case "thinking": return nebuThinkingKey(nebuEffort)
        case "done": return nebuListoKey(nebuEffort)
        case "error": return "reaccion_mareado"
        default: return nebuEffortKey(nebuEffort)
        }
    }

    /// Todas las animaciones de celda comparten exactamente la misma escala (sin topes por tipo):
    /// así la mascota mide igual en reposo, pensando, listo y evolución. La caja de la ventana es
    /// la celda canónica fija de 120×120 pt, independiente de la animación.
    static func nebuStageCap(_ name: String) -> CGFloat { return 0 }

    /// Decodifica un GIF y construye su escenario (recorte + hitbox + anclas). No toca la caché:
    /// se puede llamar desde segundo plano (precarga) o desde el hilo principal (bajo demanda).
    static func loadNebuAnim(name: String) -> NebuAnim? {
        guard let p = PanelController.nebuGIFPath(name),
              let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil) else { return nil }
        let n = CGImageSourceGetCount(src)
        var frames: [CGImage] = []
        var delays: [Double] = []
        for i in 0..<n {
            guard let img = CGImageSourceCreateImageAtIndex(src, i, nil) else { continue }
            var d = 0.1
            if let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any],
               let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
                let u = (gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
                d = max(0.02, min(5.0, u))
            }
            frames.append(img)
            delays.append(d)
        }
        guard !frames.isEmpty else { return nil }
        var displayFrames = frames
        var stage: NebuPetStage? = nil
        if let built = PetStageBuilder.build(name: name, rawFrames: frames) {
            displayFrames = built.frames
            stage = built.stage
        }
        // Sin topes por animación: la escala de celda (0,64) es única y la caja canónica (120 pt)
        // recorta visualmente todas las variantes al mismo tamaño.
        if let st = stage {
            let cap = PanelController.nebuStageCap(name)
            if cap > 0 {
                let maxSide = max(st.size.width, st.size.height)
                if maxSide > cap { stage = st.scaled(by: cap / maxSide) }
            }
        }
        return NebuAnim(name: name, frames: displayFrames, delays: delays, stage: stage)
    }

    /// Carga (y cachea en el hilo principal) una animación de Nebu.
    func nebuAnim(_ name: String) -> NebuAnim? {
        if let a = nebuAnimCache[name] { return a }
        guard let a = PanelController.loadNebuAnim(name: name) else { return nil }
        nebuAnimCache[name] = a
        return a
    }

    /// Al arrancar solo se carga la animación de reposo actual; el resto se precarga en segundo plano
    /// (decodificación + análisis de hitbox) para no bloquear el hilo principal.
    func preloadNebuAnimations() {
        _ = nebuAnim(nebuEffortKey(nebuEffort))
        scheduleNebuPrefetch()
    }

    func scheduleNebuPrefetch() {
        var queue: [String] = []
        for st in nebuEffortStages {
            queue += [nebuEffortKey(st), nebuThinkingKey(st), nebuListoKey(st)]
        }
        queue += ["nebu_evo_default_minimal", "nebu_evo_minimal_low", "nebu_evo_low_medium",
                  "nebu_evo_medium_high", "nebu_evo_high_xhigh", "nebu_evo_xhigh_max", "nebu_evo_max_default",
                  "reaccion_mareado"]
        queue += ["nebu_copia_feliz", "nebu_copia_larga", "nebu_atrapa", "nebu_detective", "nebu_hambre",
                  "nebu_fiesta", "nebu_dormir", "nebu_cafe", "nebu_baila", "nebu_pijama",
                  "nebu_bateria_baja", "nebu_corre", "nebu_vuela", "nebu_rey", "nebu_mortal"]
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            func next() {
                guard let self = self, !queue.isEmpty else { return }
                let name = queue.removeFirst()
                if self.nebuAnimCache[name] != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { next() }
                    return
                }
                DispatchQueue.global(qos: .utility).async {
                    let anim = PanelController.loadNebuAnim(name: name)
                    DispatchQueue.main.async {
                        if let a = anim, self.nebuAnimCache[name] == nil { self.nebuAnimCache[name] = a }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { next() }
                    }
                }
            }
            next()
        }
    }

    func displayNebuFrame(_ img: CGImage) {
        nebuLayer?.contents = img
        let ns = NSImage(cgImage: img, size: NSSize(width: 68, height: 68))
        nebuMini?.image = ns
    }

    func stopNebuPlayback() {
        nebuPlayToken &+= 1
        nebuTimerWork?.cancel()
        nebuTimerWork = nil
        nebuOnFinish = nil
    }

    /// Reproduce una animación de Nebu frame a frame (control exacto de transiciones y encadenado).
    func playNebuAnim(_ name: String, loop: Bool, firstFrameOverride: CGImage? = nil, pop: Bool = true, onFinish: (() -> Void)? = nil) {
        guard let anim = nebuAnim(name) else {
            if let img = PanelController.loadNebuImage(name) { nebuLayer?.contents = img }
            return
        }
        applyPetStage(anim)
        stopNebuPlayback()
        let token = nebuPlayToken
        nebuCurrentAnim = name
        nebuDisplayedKey = name
        nebuFrameIndex = 0
        nebuLooping = loop
        nebuOnFinish = onFinish
        displayNebuFrame(firstFrameOverride ?? anim.frames[0])
        nebuLayer?.removeAnimation(forKey: "nebuPop")
        // La evolución y el reposo que la encadena no llevan "pop": el dibujo mantiene exactamente
        // su escala de principio a fin (sin encoger/crecer al cambiar de esfuerzo).
        if pop && !name.hasPrefix("nebu_evo_") {
            let p = CAKeyframeAnimation(keyPath: "transform.scale")
            p.values = [0.93, 1.0, 0.985, 1.0]
            p.keyTimes = [0, 0.55, 0.8, 1]
            p.duration = 0.20
            p.timingFunction = CAMediaTimingFunction(name: .easeOut)
            nebuLayer?.add(p, forKey: "nebuPop")
        }
        scheduleNebuFrame(token: token, anim: anim, index: 0)
    }

    func scheduleNebuFrame(token: Int, anim: NebuAnim, index: Int) {
        let delay = anim.delays[min(index, anim.delays.count - 1)]
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.nebuPlayToken == token else { return }
            var next = index + 1
            if next >= anim.frames.count {
                if self.nebuLooping {
                    next = 0
                } else {
                    let cb = self.nebuOnFinish
                    self.nebuOnFinish = nil
                    self.nebuTimerWork = nil
                    cb?()
                    return
                }
            }
            self.nebuFrameIndex = next
            self.displayNebuFrame(anim.frames[next])
            self.scheduleNebuFrame(token: token, anim: anim, index: next)
        }
        nebuTimerWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func showNebuLoop(for mode: String, force: Bool = false, pop: Bool = true) {
        let key = nebuLoopKey(for: mode)
        if !force && nebuLooping && nebuCurrentAnim == key { return }
        playNebuAnim(key, loop: true, pop: pop)
    }

    // MARK: - Clic en Nebu: cicla el nivel de esfuerzo (default → minimal → low → medium → high → xhigh → max → default)

    func nebuEffortLabel(_ stage: String) -> String {
        switch stage {
        case "default": return "Default"
        case "minimal": return "Minimal"
        case "low": return "Low"
        case "medium": return "Medium"
        case "high": return "High"
        case "xhigh": return "XHigh"
        case "max": return "Max"
        default: return stage
        }
    }

    /// ¿Nebu está tranquilo? (ni trabajando, ni listo, ni error, ni escuchando)
    func isNebuCalm() -> Bool {
        return nebuMode == "idle" && !VoiceManager.shared.isRecording && !agentBusy && !isTranscribing
            && !planPaused && !planInterrupted && dotKind != "done" && dotKind != "error" && dotKind != "question"
    }

    /// Clic en Nebu: avanza al siguiente nivel de esfuerzo (bucle) y lo guarda en la config del backend.
    @discardableResult
    func handleNebuClicked() -> Bool {
        guard nebuLayer != nil else { return true }
        // Un clic normal sobre Nebu sale del modo fiesta / reacción especial y vuelve al ciclo de esfuerzo.
        if nebuPartyMode { nebuStopPartyMode() }
        if nebuReactionKey != nil { clearNebuReaction() }
        let idx = nebuEffortStages.firstIndex(of: nebuEffort) ?? nebuEffortStages.count - 1
        let prevEffort = nebuEffort
        let next = nebuEffortStages[(idx + 1) % nebuEffortStages.count]
        nebuEffort = next
        Task { _ = await BackendClient.setConfig(["reasoning_effort": next]) }
        let canShow = !agentBusy && !isTranscribing && !planPaused && !planInterrupted && nebuMode != "thinking"
        if canShow {
            if dotKind == "done" || dotKind == "error" {
                dotKind = "idle"
                lastLine = "Nebu · en espera"
                doneIdleTimer?.invalidate(); doneIdleTimer = nil
            }
            let keepListening = nebuMode == "listening"
            nebuMode = keepListening ? "listening" : "idle"
            restorePanelAlpha()
            // Animación de evolución al cambiar de esfuerzo (p. ej. default→minimal, minimal→low…).
            // No se toca el texto ni el ancho de la píldora: la barrita queda completamente inmóvil;
            // la propia evolución es la señal visual del cambio de esfuerzo.
            playEvolution(from: prevEffort, to: next)
            refreshUI()
            dimWork?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.updateNebuDimming() }
            dimWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: w)
        } else {
            // trabajando: se guarda el esfuerzo para el siguiente paso; aviso breve si no pisa el estado ocupado
            nebuEvolving = false
            plog("esfuerzo cambiado a \(next) durante tarea")
        }
        return true
    }

    /// Clave de la animación de evolución entre dos esfuerzos consecutivos (incluye max→default).
    func nebuEvolutionKey(from: String, to: String) -> String? {
        let key = "nebu_evo_\(from)_\(to)"
        if let p = PanelController.nebuGIFPath(key), FileManager.default.fileExists(atPath: p) { return key }
        if from == "max" && to == "default", let p = PanelController.nebuGIFPath("nebu_evo_max_default"), FileManager.default.fileExists(atPath: p) {
            return "nebu_evo_max_default"
        }
        return nil
    }

    /// Reproduce la evolución (una vez) y al terminar vuelve al bucle de reposo del nuevo esfuerzo.
    func playEvolution(from: String, to: String) {
        clearNebuReaction()
        guard let key = nebuEvolutionKey(from: from, to: to) else {
            nebuEvolving = false
            resumeNebuAfterReaction()
            return
        }
        nebuEvolving = true
        playNebuAnim(key, loop: false) { [weak self] in
            guard let self = self, self.nebuEvolving else { return }
            self.nebuEvolving = false
            // Encadena con el reposo destino (o con música/fiesta si están activos) sin "pop".
            self.resumeNebuAfterReaction()
        }
    }

    func computeDesiredNebuMode() -> String {
        if VoiceManager.shared.isRecording { return "listening" }
        if agentBusy || isTranscribing || planPaused || planInterrupted { return "thinking" }
        if dotKind == "done" { return "done" }
        if dotKind == "error" { return "error" }
        return "idle"
    }

    func updateOrbAnimation() {
        guard nebuLayer != nil else { return }
        let desired = computeDesiredNebuMode()
        // Reacción temporal en curso: manda la reacción; si el estado real pasa a pensar/escuchar,
        // los bucles de música/fiesta se pausan para no ocultar el estado importante (luego vuelven).
        if nebuReactionKey != nil {
            nebuMode = desired
            if (nebuReactionTag == "music" || nebuReactionTag == "party") && desired != "idle" {
                clearNebuReaction()
            } else {
                return
            }
        }
        if desired == "idle" && !nebuEvolving {
            if nebuPartyMode {
                playNebuReaction("nebu_fiesta", duration: nil, loop: true, tag: "party")
                nebuMode = desired
                return
            }
            if nebuMusicPlaying {
                playNebuReaction("nebu_baila", duration: nil, loop: true, tag: "music")
                nebuMode = desired
                return
            }
        }
        if nebuEvolving {
            // La evolución manda mientras Nebu siga en reposo; si cambia de estado, se interrumpe.
            if desired == "idle" || desired == "listening" { return }
            nebuEvolving = false
            stopNebuPlayback()
        }
        if desired == nebuMode {
            // Mismo estado: si la animación no corresponde (p. ej. cambió el esfuerzo), se corrige.
            let want = nebuLoopKey(for: desired)
            if !nebuLooping || nebuCurrentAnim != want { showNebuLoop(for: desired, force: true) }
            return
        }
        let prev = nebuMode
        nebuMode = desired
        if prev == "" {
            showNebuLoop(for: desired, force: true)
            return
        }
        let prevLoop = nebuLoopKey(for: prev)
        let newLoop = nebuLoopKey(for: desired)
        if prevLoop == newLoop && nebuLooping && nebuCurrentAnim == newLoop { return }
        showNebuLoop(for: desired, force: true)
    }

    func refreshUI() {
        guard window != nil else { return }
        dot.stringValue = symbolForKind(voiceOverlayKind ?? dotKind)
        pillLabel.stringValue = pillDisplayText()
        var chatFollowBottom = false
        var chatPrevY: CGFloat = 0
        if isExpanded {
            let attr = NSMutableAttributedString()
            if !planSteps.isEmpty && planStatus != "cancelled" {
                let total = planSteps.count
                let done = planSteps.filter { $0.status == "done" || $0.status == "skipped" }.count
                var head = "📋 Plan · \(done)/\(total)"
                if planPaused { head += " · ⏸ pausado" }
                else if planInterrupted && planStatus != "done" && !agentBusy { head += " · ⏸ interrumpido (pulsa ▶ para reanudar)" }
                let hp = NSMutableParagraphStyle(); hp.paragraphSpacing = 2
                attr.append(NSAttributedString(string: head + "\n", attributes: [
                    .font: NSFont.systemFont(ofSize: 12.5, weight: .bold),
                    .foregroundColor: NSColor.white.withAlphaComponent(0.92), .paragraphStyle: hp, .shadow: textShadow(alpha: 0.78, blur: 3.2),
                ]))
                let pp = NSMutableParagraphStyle(); pp.paragraphSpacing = 1
                for (i, st) in planSteps.enumerated() {
                    let sym: String
                    let col: NSColor
                    switch st.status {
                    case "done": sym = "✓"; col = NSColor(calibratedRed: 0.55, green: 0.92, blue: 0.62, alpha: 0.95)
                    case "skipped": sym = "–"; col = NSColor.white.withAlphaComponent(0.45)
                    case "active": sym = "▶"; col = .white
                    default: sym = "○"; col = NSColor.white.withAlphaComponent(0.55)
                    }
                    attr.append(NSAttributedString(string: "  \(sym) \(i + 1). \(st.title)\n", attributes: [
                        .font: NSFont.systemFont(ofSize: 12, weight: st.status == "active" ? .semibold : .regular),
                        .foregroundColor: col, .paragraphStyle: pp, .shadow: textShadow(alpha: 0.78, blur: 3.0),
                    ]))
                }
                attr.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 6)]))
            }
            if messages.isEmpty && planSteps.isEmpty {
                attr.append(NSAttributedString(
                    string: "Escríbeme abajo o pulsa el micrófono para hablarme.\n",
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 12.5),
                        .foregroundColor: NSColor.white.withAlphaComponent(0.68),
                        .shadow: textShadow(alpha: 0.78, blur: 3.0),
                    ]
                ))
            }
            for m in messages {
                let prefix: String
                switch m.kind {
                case "voice": prefix = "🎤 "
                case "user": prefix = "Tú: "
                case "question": prefix = "❓ "
                case "error": prefix = "⚠️ "
                default: prefix = ""
                }
                let para = NSMutableParagraphStyle()
                para.paragraphSpacing = 8
                para.lineBreakMode = .byWordWrapping
                let color: NSColor
                switch m.kind {
                case "voice", "user": color = NSColor.white.withAlphaComponent(0.80)
                case "live": color = NSColor.white.withAlphaComponent(0.90)
                default: color = NSColor.white.withAlphaComponent(0.96)
                }
                let s = NSAttributedString(string: prefix + m.text + "\n", attributes: [
                    .font: NSFont.systemFont(ofSize: 12.5),
                    .foregroundColor: color,
                    .paragraphStyle: para,
                    .shadow: textShadow(alpha: 0.80, blur: 3.2),
                ])
                attr.append(s)
            }
            // Auto-scroll solo si el usuario ya estaba abajo (o si abrió el panel / acaba de enviar):
            // si subió a leer, conservamos su posición para no tirarlo al final en cada refresco.
            let clipBefore = scrollView.contentView
            let prevMaxY = max(0, textView.frame.height - clipBefore.bounds.height)
            chatPrevY = clipBefore.bounds.origin.y
            chatFollowBottom = chatScrollForceBottom || chatPrevY >= prevMaxY - 4.0
            textView.textStorage?.setAttributedString(attr)
            if handsFreeEnabled && VoiceManager.shared.isRecording && voiceOverlay == nil {
                statusLabel.stringValue = "Manos libres: habla con naturalidad; al hacer una pausa de 2 s se envía · clic en el micrófono para desactivar"
            } else if voiceOverlay != nil {
                statusLabel.stringValue = voiceStatusLine()
            } else if let ts = transientStatus {
                statusLabel.stringValue = "▸ " + ts
            } else if dotKind == "question" {
                statusLabel.stringValue = "Esperando tu respuesta…"
            } else if lookPending {
                statusLabel.stringValue = "📸 Captura lista: escribe tu pregunta y pulsa Enter (o habla)"
            } else if planPaused || (planInterrupted && !agentBusy) {
                statusLabel.stringValue = "Tarea pausada: pulsa ▶ en la píldora (o menú 🪂 → Reanudar) para continuar"
            } else if turboEnabled {
                statusLabel.stringValue = "⚡ Modo turbo: respuestas rápidas sin herramientas · clic en ⚡ para trabajar en serio"
            } else {
                statusLabel.stringValue = "Pulsa el micrófono para hablar (o mantén \(HOTKEY_LABEL))"
            }
        }
        refreshTalkButton()
        refreshSendButton()
        updateOrbAnimation()
        layoutViews()
        applyTurboUI()
        if isExpanded {
            applyChatScroll(followBottom: chatFollowBottom, keepY: chatPrevY)
            chatScrollForceBottom = false
        }
    }

    /// Mantiene el scroll del chat donde el usuario lo dejó (o abajo si estaba siguiendo la respuesta).
    func applyChatScroll(followBottom: Bool, keepY: CGFloat) {
        guard isExpanded, let sv = scrollView, let tv = textView else { return }
        let clip = sv.contentView
        if let lm = tv.layoutManager, let tc = tv.textContainer {
            lm.ensureLayout(for: tc)
            // Ajustar el alto del documento al texto recién puesto: sin esto el NSTextView puede
            // quedar con el alto anterior hasta el siguiente ciclo y el scroll no llegaría al final.
            let usedH = lm.usedRect(for: tc).height + tv.textContainerInset.height * 2
            let neededH = max(1, ceil(usedH))
            if abs(tv.frame.height - neededH) > 0.5 {
                tv.setFrameSize(NSSize(width: tv.frame.width, height: neededH))
            }
        }
        sv.layoutSubtreeIfNeeded()
        let docH = tv.frame.height
        let maxY = max(0, docH - clip.bounds.height)
        let y = followBottom ? maxY : min(max(0, keepY), maxY)
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y))
        sv.reflectScrolledClipView(clip)
    }

    // MARK: - Estado / mensajes

    func handleSay(text: String, kind: String) {
        let k = ["status", "info", "done", "question", "error"].contains(kind) ? kind : "info"
        let clipped = text.count > 20000 ? String(text.prefix(20000)) + "…" : text
        if k != "done" { doneIdleTimer?.invalidate(); doneIdleTimer = nil }
        if k == "status" {
            if let last = messages.last, last.kind == "live" { messages.removeLast() }
            hideSpeechNow()
            transientStatus = clipped
            lastLine = clipped
            dotKind = "status"
            idleTimer?.invalidate()
            idleTimer = Timer.scheduledTimer(withTimeInterval: 25, repeats: false) { [weak self] _ in
                guard let self = self, !self.isExpanded, self.dotKind == "status" else { return }
                self.dotKind = "idle"
                if self.lastLine == self.transientStatus { self.lastLine = "Nebu · en espera" }
                self.refreshUI()
            }
        } else {
            // Si había una respuesta en streaming, se reemplaza por el mensaje final (la tarjeta sigue escribiendo sin saltos).
            let hadLive = (messages.last?.kind == "live")
            if hadLive { messages.removeLast() }
            liveText = ""
            if !hadLive { hideSpeechNow() }
            // Dedupe: si el agente ya lo dijo por panel_say y el backend lo reenvía como respuesta final, no duplicar.
            let now = Date()
            if clipped == lastNonStatusText && now.timeIntervalSince(lastNonStatusAt) < 15 {
                if hadLive && !isExpanded { showSpeech(clipped, autoHide: true) }
                if k == "done" || k == "error" {
                    agentBusy = false
                    dotKind = k
                    lastLine = clipped
                    if k == "done" { transientStatus = nil }
                    FXOverlay.shared.endActivity()
                    maybeResumeHandsfree()
                    if k == "done" {
                        doneIdleTimer?.invalidate()
                        doneIdleTimer = Timer.scheduledTimer(withTimeInterval: 7.0, repeats: false) { [weak self] _ in
                            guard let self = self, self.dotKind == "done", !self.agentBusy else { return }
                            self.dotKind = "idle"
                            self.lastLine = "Nebu · en espera"
                            self.refreshUI()
                        }
                    }
                }
                refreshUI()
                return
            }
            lastNonStatusText = clipped
            lastNonStatusAt = now
            messages.append((clipped, k))
            if messages.count > 80 { messages.removeFirst(messages.count - 80) }
            if k == "done" || k == "info" { transientStatus = nil }
            lastLine = clipped
            dotKind = k
            if k == "done" || k == "error" {
                agentBusy = false
                FXOverlay.shared.endActivity()
            }
            if k == "done" {
                // Tras unos segundos mostrando "listo", Nebu vuelve a estar tranquilo (y se le puede hacer clic)
                doneIdleTimer?.invalidate()
                doneIdleTimer = Timer.scheduledTimer(withTimeInterval: 7.0, repeats: false) { [weak self] _ in
                    guard let self = self, self.dotKind == "done", !self.agentBusy else { return }
                    self.dotKind = "idle"
                    self.lastLine = "Nebu · en espera"
                    self.refreshUI()
                }
            }
            if k == "question" || k == "error" {
                collapseTimer?.invalidate()
                if !isExpanded { setExpanded(true) }
            } else if isExpanded {
                scheduleCollapse(seconds: 10)
            }
            // Tarjeta aparte con lo que Nebu quiere decir (solo con el panel colapsado: si el chat ya está
            // abierto, el mensaje se ve ahí y no hace falta tapar la pantalla con otra ventana).
            if isExpanded { hideSpeechNow() } else { showSpeech(clipped) }
            if k == "done" || k == "error" || k == "info" {
                maybeResumeHandsfree()
            }
        }
        refreshUI()
        if k == "done" || k == "error" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.updateNebuDimming() }
        }
    }

    /// Punto único de entrada para texto del usuario (escrito en el panel o dictado por voz).
    func handleUserInput(_ text: String, viaVoice: Bool, sessionID: String? = nil) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if !viaVoice && !dictationSavedText.isEmpty { dictationSavedText = "" }
        // Comandos locales del lugarcito: «guarda tu pieza» / «abre tu pieza».
        if let lugarLabel = handleLugarcitoTextCommand(t) {
            if VoiceManager.shared.isRecording {
                recordingCapTimer?.invalidate(); recordingCapTimer = nil
                stopVoiceTick()
                VoiceManager.shared.cancelRecording()
                recordingByToggle = false
                if handsFreeEnabled { handsFreeState = "waiting" }
                voiceOverlay = nil
                voiceOverlayKind = nil
                refreshTalkButton()
            }
            if isExpanded { setExpanded(false) }
            flashStatus(lugarLabel, seconds: 2.6)
            refreshUI()
            return
        }
        // Comandos locales de Nebu (nebu baila/corre/vuela/rey): solo animación local.
        // Nunca se envían al agente/OpenCode (antes provocaban un bucle de herramientas).
        if let localVerb = nebuHandleUserText(t) {
            if VoiceManager.shared.isRecording {
                recordingCapTimer?.invalidate(); recordingCapTimer = nil
                stopVoiceTick()
                VoiceManager.shared.cancelRecording()
                recordingByToggle = false
                if handsFreeEnabled { handsFreeState = "waiting" }
                voiceOverlay = nil
                voiceOverlayKind = nil
                refreshTalkButton()
            }
            let label: String
            switch localVerb {
            case "baila": label = "💃 ¡A bailar!"
            case "corre": label = "🏃 ¡A correr!"
            case "vuela": label = "🚀 ¡A volar!"
            case "rey": label = "👑 ¡Nebu rey!"
            default: label = "✨ ¡Hecho!"
            }
            if isExpanded { setExpanded(false) }
            flashStatus(label, seconds: 2.6)
            refreshUI()
            return
        }
        // Nuevo turno: la deduplicación de respuestas solo vale dentro del mismo turno (panel_say + respuesta final),
        // nunca contra una respuesta idéntica de un turno anterior.
        lastNonStatusText = ""
        if VoiceManager.shared.isRecording {
            // si escribes mientras el micrófono está abierto, ciérralo sin enviar lo grabado
            recordingCapTimer?.invalidate(); recordingCapTimer = nil
            stopVoiceTick()
            VoiceManager.shared.cancelRecording()
            recordingByToggle = false
            if handsFreeEnabled { handsFreeState = "waiting" }
            voiceOverlay = nil
            voiceOverlayKind = nil
            refreshTalkButton()
        }
        if windowPending {
            handleWindowInput(t, viaVoice: viaVoice)
            return
        }
        if lookPending {
            handleLookInput(t, viaVoice: viaVoice)
            return
        }
        let atts = pendingAttachments
        pendingAttachments = []
        if !atts.isEmpty { resetInputPlaceholder() }
        if !agentBusy {
            planSteps = []; planStatus = ""; planActiveIndex = 0; planPaused = false; planInterrupted = false
            doneIdleTimer?.invalidate(); doneIdleTimer = nil
        }
        messages.append((t, viaVoice ? "voice" : "user"))
        chatScrollForceBottom = true
        if messages.count > 80 { messages.removeFirst(messages.count - 80) }
        transientStatus = "Enviado"
        if voiceOverlay == nil {
            lastLine = (viaVoice ? "🎤 " : "Tú: ") + t
            dotKind = "status"
        }
        collapseTimer?.invalidate()
        refreshUI()

        if let forced = sessionID ?? testSessionOverride {
            // Pruebas: puente directo a una sesión concreta de OpenCode
            Task {
                do {
                    let sid = try await VoiceBridge.sendVoiceText(t, forcedSessionID: forced)
                    plog("mensaje enviado a sesión OpenCode \(sid)")
                } catch {
                    DispatchQueue.main.async { [weak self] in
                        self?.handleSay(text: "No pude enviar tu mensaje a OpenCode: \(error.localizedDescription)", kind: "error")
                    }
                }
            }
        } else {
            // Siempre al backend propio: elige motor (OpenCode headless $0 sin key, o API directa con key).
            // Si el agente ya está trabajando, el backend lo trata como instrucción adicional (steering).
            agentBusy = true
            restorePanelAlpha()
            FXOverlay.shared.beginActivity()
            transientStatus = "Enviado a Nebu…"
            refreshUI()
            Task {
                do {
                    try await BackendClient.sendChat(t, attachments: atts)
                    plog("chat enviado al backend")
                } catch {
                    DispatchQueue.main.async { [weak self] in
                        self?.handleSay(text: "No pude enviar tu mensaje: \(error.localizedDescription)", kind: "error")
                    }
                }
            }
        }
    }

    func handleVoiceTranscript(_ text: String, sessionID: String? = nil) {
        if voiceTestMode {
            lastVoiceTranscript = text
            flashStatus("🧪 Dictado de prueba capturado (\(text.count) caracteres)", seconds: 2.0)
            return
        }
        handleUserInput(text, viaVoice: true, sessionID: sessionID)
    }

    func scheduleCollapse(seconds: TimeInterval) {
        collapseTimer?.invalidate()
        guard isExpanded else { return }
        collapseTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            if self.window.isKeyWindow { return }
            if self.dotKind == "question" || self.dotKind == "error" { return }
            // No colapsar en medio de un arrastre (el ancla del panel expandido no es la de la mascota):
            // se reintenta un momento después, cuando el usuario haya soltado.
            if self.draggingPanel || self.nebuFleeing || LugarcitoController.shared.isGrabBusy {
                self.scheduleCollapse(seconds: 1.2)
                return
            }
            self.setExpanded(false)
        }
    }

    /// Ancho de la píldora colapsada según el texto y los botones visibles (idéntico al que se dibuja).
    func collapsedPillWidth(screenWidth: CGFloat) -> CGFloat {
        let text = pillDisplayText()
        let font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        let textW = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        let recording = VoiceManager.shared.isRecording
        let busy = agentBusy
        let pauseVisible = (busy || planPaused || (planInterrupted && !busy)) && !recording
        let micSize: CGFloat = 24
        let actionSize: CGFloat = 24
        let stopSize: CGFloat = 18
        var buttonsW: CGFloat = micSize + 4 + actionSize
        if busy { buttonsW += 4 + stopSize }
        if pauseVisible { buttonsW += 4 + stopSize }
        // Ancho del vidrio (sin el margen de hover); el contenedor añade PILL_HOVER_PAD a cada lado.
        let maxGlass = max(132, min(320, screenWidth - 8 - 2 * PILL_HOVER_PAD))
        let glassW = min(maxGlass, max(132, 14 + textW + 8 + buttonsW + 8))
        return glassW + 2 * PILL_HOVER_PAD
    }

    /// Altura fija del ancla (línea de suelo) al borde superior de la caja canónica de la mascota.
    func activeAnchorAbove() -> CGFloat { return CANONICAL_ABOVE }

    /// Altura del ancla al borde superior de la caja canónica (idéntica para todos los esfuerzos).
    func nebuIdleAbove() -> CGFloat { return CANONICAL_ABOVE }

    /// Geometría de la ventana colapsada = caja canónica fija de la mascota (120×120 pt) + píldora.
    /// La caja no depende de la animación activa: el mismo tamaño, el mismo suelo y la misma
    /// píldora para todas las variantes, estados y evoluciones. La píldora queda 8 pt bajo el suelo
    /// (solapa la franja inferior de la caja, que solo contiene partículas bajo el suelo y nunca
    /// captura clics). Las anclas deseadas (collapsedPetCX, collapsedGroundY) son el centro de la
    /// celda y su línea de suelo; solo se ajusta la colocación efectiva si la ventana no cabe en
    /// el área útil de la pantalla (sin mover las anclas deseadas).
    @discardableResult
    func recomputeCollapsedGeometry() -> Bool {
        guard !isExpanded, let win = window else { return false }
        if isDockedAtHome { return recomputeDockedPillGeometry() }
        let stageSize = CANONICAL_PET_SIZE
        let anchorX = PetStageBuilder.canonicalAnchorX
        let anchorBelow = CANONICAL_BELOW
        let probe = NSPoint(x: collapsedPetCX, y: collapsedGroundY)
        let vis = targetScreenForAnchor(probe)?.visibleFrame ?? (NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800))
        let petCX = collapsedPetCX
        let groundY = collapsedGroundY
        let orbLeft = petCX - anchorX
        let orbBottom = groundY - anchorBelow
        let orbTop = orbBottom + stageSize.height
        let winBottom = groundY - COLLAPSED_BAND_HEIGHT
        let pillW = collapsedPillWidth(screenWidth: vis.width)
        let pillMaxX = max(vis.minX, vis.maxX - pillW)
        let pillLeft = min(max(petCX - pillW / 2, vis.minX), pillMaxX)
        let minX = min(orbLeft, pillLeft)
        let maxX = max(orbLeft + stageSize.width, pillLeft + pillW)
        let raw = NSRect(x: minX, y: winBottom, width: max(1, maxX - minX), height: max(1, orbTop - winBottom))
        // Limitar la ventana al área útil de la pantalla (desplazamiento mínimo).
        var dx: CGFloat = 0
        if raw.maxX > vis.maxX { dx = vis.maxX - raw.maxX }
        if raw.minX + dx < vis.minX { dx = vis.minX - raw.minX }
        var dy: CGFloat = 0
        if raw.maxY > vis.maxY { dy = vis.maxY - raw.maxY }
        if raw.minY + dy < vis.minY { dy = vis.minY - raw.minY }
        let frame = raw.offsetBy(dx: dx, dy: dy)
        effectivePetCX = petCX + dx
        effectiveGroundY = groundY + dy
        collapsedOrbFrame = NSRect(x: orbLeft - minX, y: orbBottom - winBottom, width: stageSize.width, height: stageSize.height)
        collapsedPillFrame = NSRect(x: pillLeft - minX, y: 4, width: pillW, height: 30)
        let f = win.frame
        if abs(f.minX - frame.minX) > 0.01 || abs(f.minY - frame.minY) > 0.01 || abs(f.width - frame.width) > 0.01 || abs(f.height - frame.height) > 0.01 {
            win.setFrame(frame, display: true)
        }
        return true
    }

    /// Aplica el escenario de la animación actual: si está colapsado, la ventana se ajusta
    /// al arte visible + píldora manteniendo el ancla de la mascota (centro y línea de suelo).
    func applyPetStage(_ anim: NebuAnim) {
        activePetStage = anim.stage
        guard !isExpanded, window != nil else { return }
        layoutViews()
        updateHitRegion()
        if speechWindow?.isVisible == true { layoutSpeechCard() }
    }

    func setExpanded(_ expanded: Bool, focusInput: Bool = false) {
        if expanded == isExpanded {
            if expanded && focusInput { focusInputField() }
            return
        }
        hideActionsPanel()
        if expanded {
            hideSpeechNow()
            chatScrollForceBottom = true
            preExpandAnchor = (collapsedPetCX, collapsedGroundY)
            expandedDragged = false
            let size = EXPANDED_SIZE
            var frame: NSRect
            if let pf = pendingExpandedFrame {
                frame = clampedFrame(pf)
                pendingExpandedFrame = nil
            } else {
                frame = NSRect(x: effectivePetCX - size.width / 2, y: window.frame.maxY - size.height, width: size.width, height: size.height)
                frame = clampedFrame(frame)
            }
            isExpanded = true
            window.setFrame(frame, display: true)
        } else {
            let old = window.frame
            if isDockedAtHome {
                // Nebu sigue en su lugarcito: la píldora vuelve a su anclaje de píldora suelta.
                if let pc = pendingPillCenterAfterCollapse {
                    dockedPillCenter = pc
                    pendingPillCenterAfterCollapse = nil
                } else if expandedDragged {
                    dockedPillCenter = NSPoint(x: old.midX, y: old.minY + 28)
                }
                isExpanded = false
                preExpandAnchor = nil
                expandedDragged = false
            } else {
                if expandedDragged || preExpandAnchor == nil {
                    collapsedPetCX = old.midX
                    collapsedGroundY = old.maxY - activeAnchorAbove()
                } else if let pa = preExpandAnchor {
                    collapsedPetCX = pa.petCX
                    collapsedGroundY = pa.groundY
                }
                isExpanded = false
                preExpandAnchor = nil
                expandedDragged = false
            }
        }
        layoutViews()
        updateHitRegion()
        refreshUI()
        window.hasShadow = expanded
        window.invalidateShadow()
        if expanded {
            window.orderFrontRegardless()
            if focusInput { focusInputField() }
            updateNebuDimming()
            scheduleCollapse(seconds: 9)
        } else {
            collapseTimer?.invalidate()
            collapseTimer = nil
            if lookPending {
                lookPending = false
                lookImagePath = nil
                lookScreenInfo = nil
                resetInputPlaceholder()
            }
            // Colapsar el panel ya NO descarta una grabación en curso: el dictado sigue y se ve en la píldora.
            endConversation(discardRecording: false)
            window.makeFirstResponder(nil)
            window.resignKey()
            returnFocusIfNeeded()
            updateNebuDimming()
            // guardar el anclaje de la píldora si Nebu está anidado (p. ej. al colapsar desde el rincón)
            if isDockedAtHome { savePosition() }
        }
    }

    func resetInputPlaceholder() {
        let text: String
        if windowPending {
            let app = (windowInfo?["app"] as? String) ?? "la ventana"
            text = "Pregunta sobre \(app)… (Enter para enviar)"
        } else if lookPending {
            text = "Pregunta sobre tu pantalla… (Enter para enviar)"
        } else if !pendingAttachments.isEmpty {
            let names = pendingAttachments.compactMap { $0["name"] }
            let label = names.count <= 1 ? (names.first ?? "archivo") : "\(names[0]) +" + "\(names.count - 1)"
            text = "📎 \(label) · escribe qué hacer…"
        } else {
            text = "Escríbele a Nebu…"
        }
        inputField?.placeholderAttributedString = NSAttributedString(
            string: text,
            attributes: [.foregroundColor: NSColor.white.withAlphaComponent(0.72), .font: NSFont.systemFont(ofSize: 13.5, weight: .regular), .shadow: textShadow(alpha: 0.80, blur: 3.2)]
        )
    }

    func focusInputField() {
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            appBeforeFocus = front
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(inputField)
        collapseTimer?.invalidate()
    }

    func returnFocusIfNeeded() {
        if let app = appBeforeFocus, !app.isTerminated {
            _ = app.activate(options: [])
        }
        appBeforeFocus = nil
    }

    // MARK: - Campo de texto

    func controlTextDidChange(_ obj: Notification) {
        updateSendButton()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            sendFromInput()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            setExpanded(false)
            return true
        }
        return false
    }

    func updateSendButton() { refreshSendButton() }

    /// El botón de enviar se convierte en ⏹ (detener) mientras el agente trabaja.
    func refreshSendButton() {
        guard sendButton != nil else { return }
        if agentBusy {
            sendButton.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: "Detener")?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 23, weight: .medium))
            sendButton.contentTintColor = NSColor.systemPink
            sendButton.toolTip = "Detener la tarea en curso"
        } else {
            sendButton.image = NSImage(systemSymbolName: "arrow.up.circle.fill", accessibilityDescription: "Enviar")?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 21, weight: .medium))
            let hasText = !(inputField?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            sendButton.contentTintColor = hasText ? .white : NSColor.white.withAlphaComponent(0.3)
            sendButton.toolTip = "Enviar (Enter)"
        }
    }

    @objc func sendOrStopTapped() {
        if agentBusy {
            stopAgentTask()
        } else {
            sendFromInput()
        }
    }

    @objc func stopAgentTask() {
        guard agentBusy else { return }
        transientStatus = "Deteniendo…"
        refreshUI()
        Task { await BackendClient.cancel() }
        // si en 6 s no llega confirmación del backend, soltar el estado ocupado igualmente
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) { [weak self] in
            guard let self = self, self.agentBusy else { return }
            self.agentBusy = false
            FXOverlay.shared.endActivity()
            self.transientStatus = nil
            if self.dotKind == "status" { self.dotKind = "idle" }
            self.refreshUI()
            self.maybeResumeHandsfree()
        }
    }


    // MARK: - Tarjeta de lo que Nebu quiere decir (sin micrófono, volumen ni iconos)

    func buildSpeechWindow() {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 60),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        // Interactiva: se arrastra para moverla y un clic la oculta. No se activa como app ni roba foco.
        p.ignoresMouseEvents = false
        p.becomesKeyOnlyIfNeeded = true
        p.isMovable = false
        p.isReleasedWhenClosed = false
        p.title = "Nebu dice"
        p.appearance = NSAppearance(named: .aqua) // tarjeta clara tipo "platter" de Skydive
        p.alphaValue = SPEECH_CARD_ALPHA

        let root = SpeechCardView(frame: NSRect(x: 0, y: 0, width: 260, height: 60))
        root.wantsLayer = true
        root.toolTip = "Arrastra para mover · clic para ocultar"
        root.onTap = { [weak self] in self?.dismissSpeechByUser() }
        root.onDragStart = { [weak self] in self?.speechDragBegan() }
        root.onDragMove = { [weak self] in self?.speechDragMoved() }
        root.onDragEnd = { [weak self] in self?.speechDragEnded() }
        p.contentView = root
        speechView = root

        // vidrio claro tipo tarjeta/píldora de Apple (texto oscuro, legible sobre fondos claros y oscuros)
        let vis = makeClearGlass(corner: 22)
        vis.frame = root.bounds
        vis.autoresizingMask = [.width, .height]
        root.addSubview(vis)
        speechVisual = vis

        root.onScroll = { [weak self] dy in self?.speechScrollCard(by: dy) }

        // Recorte interior del texto: si el mensaje cabe entero (lo normal), el clip mide exactamente
        // lo que el texto; si no cupiera en la pantalla, el texto se desplaza dentro del clip.
        let clip = NSView(frame: .zero)
        clip.wantsLayer = true
        clip.layer?.masksToBounds = true
        root.addSubview(clip)
        speechClip = clip

        let lab = NSTextField(wrappingLabelWithString: "")
        lab.isEditable = false
        lab.isSelectable = false
        lab.isBezeled = false
        lab.drawsBackground = false
        lab.textColor = NSColor(calibratedWhite: 0.99, alpha: 1.0)
        lab.font = NSFont.systemFont(ofSize: 14.5, weight: .medium)
        lab.alignment = .left
        lab.maximumNumberOfLines = 0
        lab.lineBreakMode = .byWordWrapping
        clip.addSubview(lab)
        speechLabel = lab

        let more = NSTextField(labelWithString: "")
        more.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        more.textColor = NSColor(calibratedWhite: 0.96, alpha: 0.90)
        more.shadow = textShadow(alpha: 0.85, blur: 2.8)
        more.alignment = .center
        more.isHidden = true
        root.addSubview(more)
        speechMoreLabel = more
        speechWindow = p
    }

    /// Muestra lo que Nebu tiene que decir en una tarjeta clara aparte. El texto se revela rápido
    /// (la cola larga se completa en ~0,9 s) y, ya completo, queda unos 15 s de lectura antes de
    /// desvanecerse. La tarjeta se puede arrastrar para moverla y un clic la oculta al instante.
    func showSpeech(_ text: String, autoHide: Bool = true) {
        guard speechWindow != nil else { return }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        speechAnimToken &+= 1
        speechHideWork?.cancel(); speechHideWork = nil
        speechHideAt = nil
        speechWindow.alphaValue = SPEECH_CARD_ALPHA
        speechWindow.orderFrontRegardless()
        let tgt = Array(t)
        let shown = Array(speechDisplayed)
        // Continuar desde el prefijo ya escrito (así el streaming y la respuesta final empalman sin parpadeo)
        var k = 0
        while k < min(tgt.count, shown.count) && tgt[k] == shown[k] { k += 1 }
        if k < shown.count {
            speechShownCount = k
            speechDisplayed = String(shown.prefix(k))
        } else {
            speechShownCount = shown.count
        }
        if tgt != speechTargetChars { speechScrollY = 0 }
        speechTargetChars = tgt
        speechIsFinal = autoHide
        if speechShownCount >= tgt.count {
            speechShownCount = tgt.count
            speechDisplayed = t
            layoutSpeechCard()
            speechTimer?.invalidate(); speechTimer = nil
            if autoHide { scheduleSpeechHide(for: t) }
            return
        }
        if speechShownCount == 0 {
            speechShownCount = 1
            speechDisplayed = String(tgt.prefix(1))
            layoutSpeechCard()
        }
        if speechTimer == nil {
            let timer = Timer(timeInterval: 0.024, repeats: true) { [weak self] _ in self?.speechTick() }
            RunLoop.main.add(timer, forMode: .common)
            speechTimer = timer
        }
    }

    /// Revela el texto con efecto de máquina de escribir rápida: la cola pendiente se completa en
    /// ~0,5 s ideales (1 tick = 24 ms, ~18 ticks; en la práctica ~1 s con el layout de AppKit),
    /// así el tiempo de lectura de 15 s empieza enseguida.
    func speechTick() {
        let tgt = speechTargetChars
        if speechShownCount >= tgt.count {
            speechTimer?.invalidate(); speechTimer = nil
            if speechIsFinal { scheduleSpeechHide(for: speechDisplayed) }
            return
        }
        let remaining = tgt.count - speechShownCount
        let step = max(1, Int(ceil(Double(remaining) / 18.0)))
        speechShownCount = min(tgt.count, speechShownCount + step)
        speechDisplayed = String(tgt.prefix(speechShownCount))
        layoutSpeechCard()
        if speechShownCount >= tgt.count {
            speechTimer?.invalidate(); speechTimer = nil
            if speechIsFinal { scheduleSpeechHide(for: speechDisplayed) }
        }
    }

    /// Programa el ocultado automático: SPEECH_READ_SECONDS (15 s) desde que el texto está completo.
    /// Mientras se arrastra la tarjeta no se oculta; al soltarla se reinicia la cuenta.
    func scheduleSpeechHide(for text: String) {
        speechHideWork?.cancel(); speechHideWork = nil
        speechHideAt = nil
        guard speechIsFinal, !speechDragging, speechWindow?.isVisible == true else { return }
        let token = speechAnimToken
        speechHideAt = Date().addingTimeInterval(SPEECH_READ_SECONDS)
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.speechAnimToken == token, self.speechIsFinal, !self.speechDragging else { return }
            self.fadeOutSpeech(duration: 0.32)
        }
        speechHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + SPEECH_READ_SECONDS, execute: work)
    }

    func speechDragBegan() {
        speechDragging = true
        speechHideWork?.cancel(); speechHideWork = nil
        speechHideAt = nil
    }

    func speechDragMoved() {
        guard let sw = speechWindow else { return }
        speechUserTopLeft = NSPoint(x: sw.frame.minX, y: sw.frame.maxY)
    }

    func speechDragEnded() {
        speechDragging = false
        guard let sw = speechWindow else { return }
        let vis = (sw.screen ?? window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        var f = sw.frame
        f.origin.x = min(max(f.minX, vis.minX + 4), max(vis.minX + 4, vis.maxX - f.width - 4))
        f.origin.y = min(max(f.minY, vis.minY + 4), max(vis.minY + 4, vis.maxY - f.height - 4))
        if f != sw.frame { sw.setFrame(f, display: true) }
        speechUserTopLeft = NSPoint(x: f.minX, y: f.maxY)
        layoutSpeechCard()
        // Al soltar la tarjeta se regalan los 15 s completos de lectura (si el texto ya está completo).
        if speechIsFinal && speechShownCount >= speechTargetChars.count && !speechDisplayed.isEmpty {
            scheduleSpeechHide(for: speechDisplayed)
        }
    }

    func dismissSpeechByUser() {
        hideSpeechNow()
    }

    /// Limpia el texto/estado interno de la tarjeta y desvanece/oculta la ventana de forma segura
    /// (si entretanto llega otro mensaje, el token evita que el ocultado viejo lo tape).
    func fadeOutSpeech(duration: Double) {
        speechTimer?.invalidate(); speechTimer = nil
        speechHideWork?.cancel(); speechHideWork = nil
        speechHideAt = nil
        speechTargetChars = []
        speechShownCount = 0
        speechDisplayed = ""
        speechIsFinal = false
        speechDragging = false
        speechScrollY = 0
        speechMaxScroll = 0
        speechOverflow = false
        speechMoreLabel?.isHidden = true
        guard let sw = speechWindow, sw.isVisible else { return }
        speechAnimToken &+= 1
        let token = speechAnimToken
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            sw.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self = self, self.speechAnimToken == token, self.speechDisplayed.isEmpty else { return }
            sw.orderOut(nil)
            sw.alphaValue = SPEECH_CARD_ALPHA
        })
    }

    /// Mide el alto real que ocuparía el texto en una etiqueta envolvente como la de la tarjeta.
    /// No sirve `boundingRect(with:options:[.usesLineFragmentOrigin, .usesFontLeading])`: en macOS subestima
    /// ~8 % el alto de NSTextField y el texto se cortaba en la última línea; `sizeThatFits` coincide con lo pintado.
    func speechMeasureHeight(_ text: String, font: NSFont, width: CGFloat) -> CGFloat {
        if speechMeasureLabel == nil {
            let l = NSTextField(wrappingLabelWithString: "")
            l.maximumNumberOfLines = 0
            l.lineBreakMode = .byWordWrapping
            speechMeasureLabel = l
        }
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byWordWrapping
        speechMeasureLabel.font = font
        speechMeasureLabel.attributedStringValue = NSAttributedString(string: text.isEmpty ? " " : text,
                                                                      attributes: [.font: font, .paragraphStyle: para])
        speechMeasureLabel.preferredMaxLayoutWidth = width
        let fit = speechMeasureLabel.sizeThatFits(NSSize(width: width, height: .greatestFiniteMagnitude))
        return ceil(fit.height)
    }

    /// Elige (ancho máximo, tamaño de letra) para que el texto COMPLETO quepa a lo alto de la pantalla.
    /// Empieza por el diseño compacto de siempre (372 pt, 14,5); si el texto no cabe, ensancha la tarjeta
    /// y, solo como último recurso, reduce un poco la letra. Devuelve la última opción si ni así cupiera:
    /// en ese caso la tarjeta se desplaza por dentro (nunca se recorta el contenido).
    func speechLayoutOptions(fullText: String, maxTextH: CGFloat) -> (maxW: CGFloat, fontSize: CGFloat) {
        if fullText == speechChoiceText, abs(maxTextH - speechChoiceMaxTextH) < 0.5 {
            return (speechChoiceMaxW, speechChoiceFont)
        }
        let padX: CGFloat = 18
        let options: [(CGFloat, CGFloat)] = [(372, 14.5), (468, 14.5), (560, 14.5), (640, 14.5),
                                             (640, 13.5), (640, 12.5), (640, 12.0)]
        var chosen: (CGFloat, CGFloat) = (640, 12.0)
        for (mw, fs) in options {
            let font = NSFont.systemFont(ofSize: fs, weight: .medium)
            if speechMeasureHeight(fullText, font: font, width: mw - padX * 2) + 2 <= maxTextH {
                chosen = (mw, fs)
                break
            }
        }
        speechChoiceText = fullText
        speechChoiceMaxTextH = maxTextH
        speechChoiceMaxW = chosen.0
        speechChoiceFont = chosen.1
        return chosen
    }

    /// Calcula y aplica el tamaño de la tarjeta para el texto mostrado AHORA (la ventana crece con el texto).
    /// El alto ya NO tiene un tope fijo de 600 pt: se adapta al texto completo (hasta el alto útil de la
    /// pantalla) y, si el texto no cupiera ni ensanchando la tarjeta, se puede desplazar con la rueda/trackpad
    /// dentro de la tarjeta; nunca se corta una frase. Si el usuario la movió, respeta su esquina superior
    /// izquierda (siempre dentro de la pantalla).
    func layoutSpeechCard() {
        guard speechWindow != nil else { return }
        let shown = speechDisplayed
        let t = shown.isEmpty ? " " : shown
        let full = speechTargetChars.isEmpty ? t : String(speechTargetChars)
        let padX: CGFloat = 18, padY: CGFloat = 14, minW: CGFloat = 80
        let vis = (speechWindow.screen ?? window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let maxCardH = max(160, vis.height - 16)     // 8 pt de margen arriba y abajo dentro del área útil
        let maxTextH = max(80, maxCardH - padY * 2)
        let choice = speechLayoutOptions(fullText: full, maxTextH: maxTextH)
        let maxW = choice.maxW
        speechFontSize = choice.fontSize
        let font = NSFont.systemFont(ofSize: speechFontSize, weight: .medium)
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byWordWrapping
        let sh = NSShadow()
        sh.shadowColor = NSColor(calibratedWhite: 0.0, alpha: 0.88)
        sh.shadowBlurRadius = 4.5
        sh.shadowOffset = NSSize(width: 0, height: -1)
        let attr = NSAttributedString(string: t, attributes: [.font: font, .foregroundColor: NSColor(calibratedWhite: 0.99, alpha: 1.0), .paragraphStyle: para, .shadow: sh])
        let availW = maxW - padX * 2
        let singleRect = attr.boundingRect(with: NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude),
                                           options: [.usesLineFragmentOrigin, .usesFontLeading])
        let singleW = ceil(singleRect.width) + 4
        let w = min(maxW, max(minW, min(singleW, availW) + padX * 2 + 6))
        speechLabel.attributedStringValue = attr
        let fullTH = speechMeasureHeight(t, font: font, width: max(1, w - padX * 2)) + 2   // alto real de TODO el texto (sin recortar)
        let viewTH = min(fullTH, maxTextH)           // alto visible dentro de la tarjeta
        let fh = viewTH + padY * 2
        let overflow = fullTH > viewTH + 0.5
        speechTextH = fullTH
        speechViewH = viewTH
        speechOverflow = overflow
        speechMaxScroll = overflow ? max(0, fullTH - viewTH) : 0
        speechScrollY = min(max(speechScrollY, 0), speechMaxScroll)

        let pf = window.frame
        // Mientras se arrastra, el ancla es la posición real de la ventana (no la de un tick anterior):
        // si el texto sigue creciendo durante el arrastre, la tarjeta crece hacia abajo sin saltar.
        if speechDragging, let sw = speechWindow {
            speechUserTopLeft = NSPoint(x: sw.frame.minX, y: sw.frame.maxY)
        }
        var origin: NSPoint
        if let anchor = speechUserTopLeft {
            // Ancla = esquina superior izquierda elegida por el usuario; al crecer, la tarjeta baja desde ahí.
            let x = min(max(anchor.x, vis.minX + 4), max(vis.minX + 4, vis.maxX - w - 4))
            let top = min(max(anchor.y, vis.minY + fh + 4), vis.maxY - 4)
            origin = NSPoint(x: x, y: top - fh)
        } else {
            // Preferencias: debajo del panel, derecha, izquierda, arriba y, como último recurso,
            // esquinas de la pantalla. Cada candidato se ajusta al área útil y se elige el que
            // menos se aleja de su sitio ideal (sin saltar a una esquina lejana por un margen de 4 pt).
            let candidates: [NSPoint] = [
                NSPoint(x: pf.midX - w / 2, y: pf.minY - fh - 8),
                NSPoint(x: pf.maxX + 8, y: pf.maxY - fh),
                NSPoint(x: pf.minX - w - 8, y: pf.maxY - fh),
                NSPoint(x: pf.midX - w / 2, y: pf.maxY + 8),
                NSPoint(x: vis.maxX - w - 12, y: vis.maxY - fh - 12),
                NSPoint(x: vis.minX + 12, y: vis.maxY - fh - 12),
            ]
            let xHi = max(vis.minX + 4, vis.maxX - w - 4)
            let yHi = max(vis.minY + 4, vis.maxY - fh - 4)
            var best = NSPoint(x: min(max(candidates[0].x, vis.minX + 4), xHi), y: min(max(candidates[0].y, vis.minY + 4), yHi))
            var bestScore = CGFloat.greatestFiniteMagnitude
            for (i, c) in candidates.enumerated() {
                let cx = min(max(c.x, vis.minX + 4), xHi)
                let cy = min(max(c.y, vis.minY + 4), yHi)
                let off = abs(cx - c.x) + abs(cy - c.y)
                // Un candidato que cabe sin apenas ajuste gana a uno anterior que se sale de pantalla.
                let score = off + CGFloat(i) * 60
                if score < bestScore { bestScore = score; best = NSPoint(x: cx, y: cy) }
            }
            origin = best
        }

        // La ventana nunca se sale del área útil de la pantalla (el alto ya viene acotado a maxCardH).
        let yClamped = min(max(origin.y, vis.minY + 4), max(vis.minY + 4, vis.maxY - fh - 4))
        origin.y = yClamped
        speechWindow.setFrame(NSRect(origin: origin, size: NSSize(width: w, height: fh)), display: true)
        speechVisual?.cornerRadius = min(22, fh / 2)
        speechClip.frame = NSRect(x: padX, y: padY, width: max(1, w - padX * 2), height: viewTH)
        speechLabel.frame = NSRect(x: 0, y: viewTH - fullTH + speechScrollY, width: max(1, w - padX * 2), height: fullTH)
        if let more = speechMoreLabel {
            more.isHidden = !overflow
            more.frame = NSRect(x: padX, y: 1, width: w - padX * 2, height: 12)
            more.stringValue = speechScrollY >= speechMaxScroll - 0.5 ? "▴ desliza para volver" : "▾ desliza para leer"
        }
    }

    /// Desplaza el texto dentro de la tarjeta cuando no cupo entero en la pantalla.
    /// `dy` es el delta de la rueda/trackpad: positivo = hacia arriba (ver texto de más arriba).
    func speechScrollCard(by dy: CGFloat) {
        guard speechOverflow, speechMaxScroll > 0.5, let sw = speechWindow, sw.isVisible, !dy.isNaN else { return }
        let newY = min(max(speechScrollY - dy, 0), speechMaxScroll)
        guard abs(newY - speechScrollY) > 0.01 else { return }
        speechScrollY = newY
        layoutSpeechCard()
        // Al desplazarse, se renuevan los 15 s de lectura si el texto ya está completo.
        if speechIsFinal && speechShownCount >= speechTargetChars.count && !speechDisplayed.isEmpty {
            scheduleSpeechHide(for: speechDisplayed)
        }
    }

    func hideSpeechNow() {
        fadeOutSpeech(duration: 0.15)
    }

    /// Vuelve a colocar la tarjeta en su posición automática (junto al panel) y olvida la posición elegida.
    func resetSpeechPosition() {
        speechUserTopLeft = nil
        if speechWindow?.isVisible == true { layoutSpeechCard() }
    }

    /// Texto del agente en streaming: se escribe en vivo en la tarjeta (poco a poco) y en el historial, en orden.
    func handleLive(text: String, done: Bool) {
        if done {
            liveText = ""
            // No quitar aún el mensaje live ni ocultar la tarjeta: la respuesta final (panelSay) lo reemplazará
            // y continuará escribiéndose desde el mismo punto sin reiniciar el efecto de máquina de escribir.
            refreshUI()
            return
        }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        liveText = t
        if let last = messages.last, last.kind == "live" {
            messages[messages.count - 1] = (text, "live")
        } else {
            messages.append((text, "live"))
        }
        if !isExpanded { showSpeech(text, autoHide: false) }
        refreshUI()
    }

    @objc func sendFromInput() {
        let raw = inputField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if lookPending {
            let q = raw.isEmpty ? "Explícame qué hay en mi pantalla y señala lo importante." : raw
            inputField.stringValue = ""
            updateSendButton()
            collapseTimer?.invalidate()
            endConversation(discardRecording: true)
            handleLookInput(q, viaVoice: false)
            return
        }
        guard !raw.isEmpty else { return }
        inputField.stringValue = ""
        updateSendButton()
        collapseTimer?.invalidate()
        endConversation(discardRecording: true)
        handleUserInput(raw, viaVoice: false)
    }

    // MARK: - Ventana (foco)

    func windowDidBecomeKey(_ notification: Notification) {
        collapseTimer?.invalidate()
        if !nebuHoverAnimating { restorePanelAlpha() }
    }

    func windowDidResignKey(_ notification: Notification) {
        if isExpanded && dotKind != "question" && dotKind != "error" {
            scheduleCollapse(seconds: 1.8)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.1) { [weak self] in self?.updateNebuDimming() }
    }

    // MARK: - Ajustes: API key de OpenCode

    func showSimpleAlert(_ title: String, _ message: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = message
        a.addButton(withTitle: "OK")
        NSApp.activate()
        _ = a.runModal()
    }

    func syncFetchStatus(url: URL, bearer: String, timeout: TimeInterval = 10) -> Int? {
        let sem = DispatchSemaphore(value: 0)
        var status: Int?
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
        req.setValue("nebu-panel/0.5", forHTTPHeaderField: "User-Agent")
        let task = URLSession.shared.dataTask(with: req) { _, resp, _ in
            status = (resp as? HTTPURLResponse)?.statusCode
            sem.signal()
        }
        task.resume()
        _ = sem.wait(timeout: .now() + timeout + 2)
        return status
    }

    @objc func openSettings() {
        let cfg = NebuConfig.load()
        let existingKey = NebuConfig.apiKey()
        let currentPlan = (cfg["plan"] as? String) == "payg" ? "payg" : "go"
        let currentModel = ((cfg["model"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let modelShown = currentModel.isEmpty ? "muse-ember-1.1" : currentModel

        let alert = NSAlert()
        alert.messageText = "Nebu independiente · API de OpenCode"
        alert.informativeText = "Con tu API key personal, Nebu usa el modelo directo y funciona sin la app OpenCode. Consume tu cupo de Go o tu saldo. La key se guarda en el Llavero de macOS (servicio local.nebu.opencode), no en config.json.\n\nSin API key, Nebu envía tus mensajes a la sesión de OpenCode (requiere OpenCode abierto)."
        alert.addButton(withTitle: "Guardar")
        alert.addButton(withTitle: "Cancelar")

        let acc = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 212))
        let textW: CGFloat = 400

        func addLabel(_ s: String, _ y: CGFloat) {
            let l = NSTextField(labelWithString: s)
            l.font = NSFont.systemFont(ofSize: 12)
            l.frame = NSRect(x: 0, y: y, width: textW, height: 16)
            acc.addSubview(l)
        }

        addLabel("API key de OpenCode (oc_sk_…):", 190)
        let keyField = NSSecureTextField(frame: NSRect(x: 0, y: 164, width: textW, height: 24))
        keyField.placeholderString = existingKey.isEmpty ? "oc_sk_…  (Console → API keys → Create API key)" : "•••••••••••• (guardada; déjala vacía para conservar)"
        acc.addSubview(keyField)

        addLabel("Plan:", 138)
        let planPopup = NSPopUpButton(frame: NSRect(x: 0, y: 108, width: textW, height: 26), pullsDown: false)
        planPopup.addItems(withTitles: ["Go — usa tu cupo mensual (recomendado)", "Pago por uso — consume tu saldo"])
        planPopup.selectItem(at: currentPlan == "payg" ? 1 : 0)
        acc.addSubview(planPopup)

        addLabel("Modelo:", 82)
        let modelField = NSTextField(frame: NSRect(x: 0, y: 56, width: textW, height: 24))
        modelField.stringValue = modelShown
        acc.addSubview(modelField)

        let hint = NSTextField(labelWithString: "Plan Go: muse-ember-1.1 (Muse Ember 1.1, ve pantalla), deepseek-v4.1-flash, gpt-6-luna…")
        hint.font = NSFont.systemFont(ofSize: 10.5)
        hint.textColor = .secondaryLabelColor
        hint.frame = NSRect(x: 0, y: 36, width: textW, height: 14)
        acc.addSubview(hint)

        let removeCheck = NSButton(checkboxWithTitle: "Quitar la API key guardada (volver al modo OpenCode)", target: nil, action: nil)
        removeCheck.frame = NSRect(x: 0, y: 8, width: textW, height: 20)
        removeCheck.state = .off
        acc.addSubview(removeCheck)

        alert.accessoryView = acc
        NSApp.activate()
        let resp = alert.runModal()
        guard resp == .alertFirstButtonReturn else { return }

        let newKey = keyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let remove = removeCheck.state == .on
        let plan = planPopup.indexOfSelectedItem == 1 ? "payg" : "go"
        let model = modelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        var modelFinal = model.isEmpty ? "muse-ember-1.1" : model
        if plan == "go" {
            let lower = modelFinal.lowercased()
            if lower.contains("free") || lower.contains(" ") {
                showSimpleAlert("Ese modelo no sirve con el plan Go", "«\(modelFinal)» no es un ID de la API de Go (los terminados en -free son solo del modo OpenCode headless). Escribe por ejemplo: muse-ember-1.1 (Muse Ember 1.1, ve pantalla), deepseek-v4.1-flash o gpt-6-luna.")
                return
            }
            modelFinal = lower
        }

        let candidateKey = remove ? "" : (!newKey.isEmpty ? newKey : existingKey)
        if !remove && candidateKey.isEmpty {
            showSimpleAlert("Falta la API key", "Pega tu API key de OpenCode (Console → API keys → Create API key, permisos Models only). Si prefieres seguir con la sesión de OpenCode, pulsa Cancelar.")
            return
        }
        if !candidateKey.isEmpty && plan == "go" {
            guard let url = URL(string: "https://opencode.ai/inference/go/v1/usage") else { return }
            let status = syncFetchStatus(url: url, bearer: candidateKey)
            if status == 401 {
                showSimpleAlert("API key inválida (401)", "OpenCode rechazó la key. Cópiala de nuevo desde Console → API keys (empieza con oc_sk_).")
                return
            }
            if status == 403 {
                showSimpleAlert("Sin suscripción Go activa (403)", "Tu key es válida pero el workspace no tiene plan Go activo. Elige «Pago por uso» si tienes saldo, o revisa tu suscripción en OpenCode Console.")
                return
            }
            if status != 200 {
                showSimpleAlert("No se pudo validar la key", "OpenCode respondió \(status.map(String.init) ?? "sin respuesta"). Revisa tu conexión e intenta de nuevo.")
                return
            }
        }

        var next = cfg
        next["plan"] = plan
        next["model"] = modelFinal
        if remove {
            NebuConfig.deleteKeychainKey()
            next.removeValue(forKey: "apiKey")
        } else if !newKey.isEmpty {
            guard NebuConfig.setKeychainKey(newKey) else {
                showSimpleAlert("No se pudo guardar la API key en el Llavero", "Revisa que el Llavero esté disponible e intenta de nuevo.")
                return
            }
            next.removeValue(forKey: "apiKey")
        } else if let legacy = next["apiKey"] as? String, !legacy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Migración: la key antigua de config.json pasa al Llavero y se borra del archivo.
            guard NebuConfig.setKeychainKey(legacy.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                showSimpleAlert("No se pudo migrar la API key al Llavero", "Revisa que el Llavero esté disponible e intenta de nuevo.")
                return
            }
            next.removeValue(forKey: "apiKey")
        }

        do {
            try NebuConfig.save(next)
        } catch {
            showSimpleAlert("No se pudo guardar la configuración", error.localizedDescription)
            return
        }
        let effectiveKey = NebuConfig.apiKey()

        if effectiveKey.isEmpty {
            handleSay(text: "Listo: sin API key. Nebu usará la sesión de OpenCode.", kind: "info")
        } else {
            let planTxt = plan == "payg" ? "pago por uso" : "plan Go"
            handleSay(text: "Listo: API key guardada. Nebu ahora trabaja independiente con \(modelFinal) (\(planTxt)).", kind: "info")
        }
        window.orderFrontRegardless()
    }

    // MARK: - Estado exportado

    func hitMouseRootDebug() -> [Double] {
        guard let win = window else { return [] }
        let rp = win.convertPoint(fromScreen: NSEvent.mouseLocation)
        return [Double(rp.x), Double(rp.y)]
    }

    func actionsButtonScreenRect() -> [Double] {
        guard let b = actionsButton, let win = window, b.window === win, !b.isHidden, !isExpanded else { return [] }
        let r = win.convertToScreen(b.convert(b.bounds, to: nil))
        return [Double(r.minX), Double(r.minY), Double(r.width), Double(r.height)]
    }

    func stateDict() -> [String: Any] {
        let cfg = NebuConfig.load()
        var out: [String: Any] = [
            "ok": true,
            "pid": ProcessInfo.processInfo.processIdentifier,
            "collapsed": !isExpanded,
            "mic_permission": VoiceManager.shared.micPermission,
            "hotkey_ok": hotKeyOK,
            "recording": VoiceManager.shared.isRecording,
            "recording_starting": VoiceManager.shared.isStarting,
            "recording_by_toggle": recordingByToggle,
            "recording_elapsed": VoiceManager.shared.elapsedSeconds,
            "captured_seconds": VoiceManager.shared.capturedSeconds,
            "dictation_saved_len": dictationSavedText.count,
            "dictation_interrupted": !dictationSavedText.isEmpty,
            "last_voice_transcript": lastVoiceTranscript,
            "voice_test_mode": voiceTestMode,
            "recording_interruptions": VoiceManager.shared.interruptionsTotal,
            "recording_restarts": VoiceManager.shared.restartsTotal,
            "voice_chunks_done": VoiceManager.shared.chunkDone,
            "voice_chunks_total": VoiceManager.shared.chunkTotal,
            "swipe_mic_enabled": TrackpadMicGesture.shared.isEnabled,
            "swipe_mic_global": TrackpadMicGesture.shared.isGlobal,
            "swipe_mic_monitoring": TrackpadMicGesture.shared.monitoring,
            "swipe_mic_detections": TrackpadMicGesture.shared.detections,
            "swipe_mic_last": TrackpadMicGesture.shared.lastGesture,
            "hands_free": handsFreeEnabled,
            "hands_free_state": handsFreeState,
            "heard_voice": VoiceManager.shared.heardVoice,
            "plan_status": planStatus,
            "plan_index": planActiveIndex,
            "plan_total": planSteps.count,
            "plan_paused": planPaused,
            "plan_interrupted": planInterrupted,
            "plan_active": !planSteps.isEmpty && planStatus == "active",
            "look_pending": lookPending,
            "window_pending": windowPending,
            "window_info": windowInfo ?? [:],
            "pending_attachments": pendingAttachments.map { ["name": $0["name"] ?? "", "kind": $0["kind"] ?? "file"] },
            "routine_recording": routineRecording,
            "today_cost": todayCost,
            "today_tasks": todayTasks,
            "menu_title": statusItem?.button?.title ?? "",
            "menu_status": menuStatusText(),
            "nebu_mode": nebuMode,
            "nebu_displayed": nebuDisplayedKey,
            "nebu_effort": nebuEffort,
            "turbo": turboEnabled,
            "hit_ignores_mouse": window?.ignoresMouseEvents ?? false,
            "hit_hovering": hoveringPanelRegion,
            "hit_frame": window.map { ["x": $0.frame.origin.x, "y": $0.frame.origin.y, "w": $0.frame.width, "h": $0.frame.height] } ?? [:],
            "notice_visible": noticePanel?.isVisible ?? false,
            "hit_orb": orbContainer != nil ? [orbContainer.frame.origin.x, orbContainer.frame.origin.y, orbContainer.frame.width, orbContainer.frame.height] : [],
            "hit_pill": (pillGroup != nil && !pillGroup.isHidden) ? [Double(pillGroup.frame.origin.x), Double(pillGroup.frame.origin.y), Double(pillGroup.frame.width), Double(pillGroup.frame.height)] : [],
            "hit_bounds": visibleBoundsForPanel(),
            "hit_pet_cx": Double(effectivePetCX),
            "hit_ground_y": Double(effectiveGroundY),
            "hit_anchor_top": Double(window.frame.maxY),
            "nebu_evolving": nebuEvolving,
            "nebu_reaction": nebuReactionKey ?? "",
            "nebu_reaction_tag": nebuReactionTag ?? "",
            "nebu_party_mode": nebuPartyMode,
            "nebu_music": nebuMusicPlaying,
            "nebu_battery": nebuBatteryLevel,
            "nebu_low_battery": nebuLowBattery,
            "nebu_fleeing": nebuFleeing,
            "nebu_pomodoro": nebuReactionTag == "pomodoro",
            "actions_panel_visible": actionsPanel?.isVisible ?? false,
            "actions_panel_frame": actionsPanel?.isVisible == true ? [Double(actionsPanel!.frame.minX), Double(actionsPanel!.frame.minY), Double(actionsPanel!.frame.width), Double(actionsPanel!.frame.height)] : [],
            "actions_button_screen": actionsButtonScreenRect(),
            "hit_pet_sample": petSampleRootPoint().map { [Double($0.x), Double($0.y)] } ?? [],
            "hit_pet_hole": petHoleRootPoint().map { [Double($0.x), Double($0.y)] } ?? [],
            "hit_stage_anim": activePetStage?.anim ?? "",
            "hit_stage_px": ["w": CANONICAL_STAGE.mask.width, "h": CANONICAL_STAGE.mask.height],
            "hit_stage_scale": Double(activePetStage?.scale ?? 0),
            "hit_canonical_size": [Double(CANONICAL_PET_SIZE.width), Double(CANONICAL_PET_SIZE.height)],
            "hit_hidden": panelHiddenForShot,
            "hit_mouse_root": hitMouseRootDebug(),
            "nebu_pending": 0,
            "nebu_frame": nebuFrameIndex,
            "nebu_calm": isNebuCalm(),
            "look_hotkey_ok": lookHotKeyOK,
            "window_hotkey_ok": windowHotKeyOK,
            "toggle_hotkey_ok": toggleHotKeyOK,
            "pause_hotkey_ok": pauseHotKeyOK,
            "app_active": NSApp.isActive,
            "running_active": NSRunningApplication.current.isActive,
            "frontmost_pid": NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0,
            "self_pid": ProcessInfo.processInfo.processIdentifier,
            "window_key": window.isKeyWindow,
            "panel_alpha": Double(window.alphaValue),
            "speech_alpha": Double(speechWindow?.alphaValue ?? 0),
            "expanded_panel_alpha": Double(EXPANDED_PANEL_ALPHA),
            "speech_card_alpha": Double(SPEECH_CARD_ALPHA),
            "speech_visible": (speechWindow?.isVisible ?? false) && (speechWindow?.alphaValue ?? 1) > 0.05,
            "speech_shown": speechShownCount,
            "speech_len": speechTargetChars.count,
            "speech_frame": ["x": speechWindow?.frame.minX ?? 0, "y": speechWindow?.frame.minY ?? 0, "w": speechWindow?.frame.width ?? 0, "h": speechWindow?.frame.height ?? 0],
            "speech_text_h": Double(speechTextH),
            "speech_view_h": Double(speechViewH),
            "speech_overflow": speechOverflow,
            "speech_scroll_y": Double(speechScrollY),
            "speech_scroll_max": Double(speechMaxScroll),
            "speech_font_size": Double(speechFontSize),
            "speech_card_w": Double(speechWindow?.frame.width ?? 0),
            "chat_scroll_y": Double(scrollView?.contentView.bounds.origin.y ?? 0),
            "chat_scroll_max": Double(max(0, (textView?.frame.height ?? 0) - (scrollView?.contentView.bounds.height ?? 0))),
            "chat_doc_h": Double(textView?.frame.height ?? 0),
            "chat_visible_h": Double(scrollView?.contentView.bounds.height ?? 0),
            "speech_read_seconds": Double(SPEECH_READ_SECONDS),
            "speech_hide_in": speechHideAt.map { max(0.0, Double($0.timeIntervalSinceNow)) } ?? -1.0,
            "speech_user_moved": speechUserTopLeft != nil,
            "speech_anchor": speechUserTopLeft.map { [Double($0.x), Double($0.y)] } ?? [],
            "speech_dragging": speechDragging,
            "pause_button_visible": !(pillPauseButton?.isHidden ?? true),
            "agent_busy": agentBusy,
            "live": !liveText.isEmpty,
            "confirm_active": confirmCompletion != nil,
            "input_monitor": AXIsProcessTrusted(),
            "fx_active": FXOverlay.shared.active,
            "voice_overlay": voiceOverlay ?? "",
            "transcribing": isTranscribing,
            "last_line": lastLine,
            "dot_kind": voiceOverlayKind ?? dotKind,
            "messages_count": messages.count,
            "last_message": messages.last?.text ?? "",
            "visible": window.isVisible,
            "api_mode": NebuConfig.apiMode,
            "debug_endpoints": ProcessInfo.processInfo.environment["NEBU_DEBUG"] == "1",
            "api_plan": (cfg["plan"] as? String) ?? "go",
            "api_model": (cfg["model"] as? String) ?? "muse-ember-1.1",
            "key_focused": window.isKeyWindow && window.firstResponder === inputField,
            "docked_at_home": isDockedAtHome,
            "grab_busy": LugarcitoController.shared.isGrabBusy,
            "lugarcito": LugarcitoController.shared.stateDict(),
            "frame": ["x": window.frame.origin.x, "y": window.frame.origin.y, "w": window.frame.width, "h": window.frame.height],
        ]
        // Se agrega después del literal (un literal con muchísimas claves hacía fallar el runtime).
        out["pill_text"] = pillDisplayText()
        return out
    }

    // MARK: - Push-to-talk

    func setupHotKey() {
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        // UN solo manejador para todos los atajos: despacha según el EventHotKeyID real (antes cada callback
        // escuchaba cualquier atajo y el último instalado se comía los demás, p. ej. ⌥T abría la ventana).
        let callback: EventHandlerUPP = { (_, event, _) -> OSStatus in
            guard let event = event else { return noErr }
            let kind = GetEventKind(event)
            var hk = EventHotKeyID()
            let err = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard err == noErr else { return noErr }
            let id = hk.id
            DispatchQueue.main.async {
                let c = PanelController.shared
                switch id {
                case 1: // ⌥T: push-to-talk
                    if kind == UInt32(kEventHotKeyPressed) { c.pushToTalkDown() }
                    else if kind == UInt32(kEventHotKeyReleased) { c.pushToTalkUp() }
                case 2: // ⌥S: Mira mi pantalla
                    if kind == UInt32(kEventHotKeyPressed) { c.lookAtScreen() }
                case 3: // ⌥N: mostrar / ocultar Nebu
                    if kind == UInt32(kEventHotKeyPressed) { c.toggleVisibilityHotKey() }
                case 4: // ⌥P: pausar / reanudar
                    if kind == UInt32(kEventHotKeyPressed) { c.pauseHotKeyPressed() }
                case 5: // ⌥W: hablar de esta ventana
                    if kind == UInt32(kEventHotKeyPressed) { c.windowAtFront() }
                default: break
                }
            }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, specs.count, &specs, nil, &hotKeyHandler)
        let sig = OSType(0x534B4456)
        // ⌥T: hablar (push-to-talk). ⌥Space queda libre para ChatGPT.
        let hkID1 = EventHotKeyID(signature: sig, id: 1)
        let st = RegisterEventHotKey(UInt32(kVK_ANSI_T), UInt32(optionKey), hkID1, GetApplicationEventTarget(), 0, &hotKeyRef)
        hotKeyOK = (st == noErr)
        plog("hotkey \(HOTKEY_LABEL) registro status=\(st)")
        // ⌥S: Mira mi pantalla (solo lectura)
        let hkID2 = EventHotKeyID(signature: sig, id: 2)
        let st2 = RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(optionKey), hkID2, GetApplicationEventTarget(), 0, &lookHotKeyRef)
        lookHotKeyOK = (st2 == noErr)
        plog("hotkey \(LOOK_HOTKEY_LABEL) registro status=\(st2)")
        // ⌥N: mostrar / ocultar Nebu
        let hkID3 = EventHotKeyID(signature: sig, id: 3)
        toggleHotKeyOK = (RegisterEventHotKey(UInt32(kVK_ANSI_N), UInt32(optionKey), hkID3, GetApplicationEventTarget(), 0, &toggleHotKeyRef) == noErr)
        plog("hotkey ⌥N registro status=\(toggleHotKeyOK)")
        // ⌥P: pausar / reanudar tarea
        let hkID4 = EventHotKeyID(signature: sig, id: 4)
        pauseHotKeyOK = (RegisterEventHotKey(UInt32(kVK_ANSI_P), UInt32(optionKey), hkID4, GetApplicationEventTarget(), 0, &pauseHotKeyRef) == noErr)
        plog("hotkey ⌥P registro status=\(pauseHotKeyOK)")
        // ⌥W: hablar de esta ventana
        let hkID5 = EventHotKeyID(signature: sig, id: 5)
        windowHotKeyOK = (RegisterEventHotKey(UInt32(kVK_ANSI_W), UInt32(optionKey), hkID5, GetApplicationEventTarget(), 0, &windowHotKeyRef) == noErr)
        plog("hotkey \(WINDOW_HOTKEY_LABEL) registro status=\(windowHotKeyOK)")
    }

    @objc func activeAppChanged(_ note: Notification) {
        if isExpanded { scheduleCollapse(seconds: 1.6) }
        updateNebuDimming()
    }

    /// ¿Punto dentro de un rectángulo redondeado? (la píldora y el panel expandido tienen esquinas reales).
    func roundedRectHit(_ p: NSPoint, _ r: NSRect, radius: CGFloat) -> Bool {
        guard r.width > 0, r.height > 0, p.x >= r.minX, p.x <= r.maxX, p.y >= r.minY, p.y <= r.maxY else { return false }
        let rad = min(radius, min(r.width, r.height) / 2)
        let ix = min(max(p.x, r.minX + rad), r.maxX - rad)
        let iy = min(max(p.y, r.minY + rad), r.maxY - rad)
        let dx = p.x - ix, dy = p.y - iy
        return dx * dx + dy * dy <= rad * rad + 0.01
    }

    /// Hitbox de la mascota: huella canónica fija (unión de los cuerpos de todas las variantes),
    /// idéntica en todas las variantes, estados y evoluciones. Lo transparente fuera de ella pasa.
    func petHitContains(_ p: NSPoint) -> Bool {
        guard orbContainer != nil, !isDockedAtHome, !orbHiddenForGrab, !orbContainer.isHidden else { return false }
        return CANONICAL_STAGE.hit(rootPoint: p, in: orbContainer.frame)
    }

    func expandedHitContains(_ p: NSPoint) -> Bool {
        guard let root = window?.contentView else { return false }
        return roundedRectHit(p, root.bounds, radius: 28)
    }

    /// ¿El punto (coordenadas de la vista raíz) cae sobre algo visible de Nebu? Lo transparente deja pasar el clic.
    func collapsedHitContains(_ p: NSPoint) -> Bool {
        if petHitContains(p) { return true }
        if !isExpanded, let g = pillGroup, !g.isHidden, roundedRectHit(p, g.frame, radius: 15) { return true }
        return false
    }

    func petSampleRootPoint() -> NSPoint? {
        guard !isExpanded, orbContainer != nil else { return nil }
        return CANONICAL_STAGE.sampleRoot(in: orbContainer.frame)
    }

    func petHoleRootPoint() -> NSPoint? {
        guard !isExpanded, orbContainer != nil else { return nil }
        return CANONICAL_STAGE.holeRoot(in: orbContainer.frame)
    }

    func debugHit(atRootPoint p: NSPoint) -> [String: Any] {
        let inPet = !isExpanded && petHitContains(p)
        let inPill = !isExpanded && pillGroup != nil && !pillGroup.isHidden && roundedRectHit(p, pillGroup.frame, radius: 15)
        let inPanel = isExpanded && expandedHitContains(p)
        return ["ok": true, "in_pet": inPet, "in_pill": inPill, "in_panel": inPanel, "inside": inPet || inPill || inPanel]
    }

    func setupHitMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .leftMouseUp, .rightMouseUp, .otherMouseUp]
        let kick: () -> Void = { [weak self] in
            if Thread.isMainThread { self?.updateHitRegion() }
            else { DispatchQueue.main.async { self?.updateHitRegion() } }
        }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { _ in kick() }) {
            hitMonitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { ev in kick(); return ev }) {
            hitMonitors.append(l)
        }
    }

    /// Red de seguridad para arrastres del panel (píldora, ventana, tarjeta de voz) cuyo mouseUp
    /// se perdió: si el botón ya no está apretado y alguna bandera de arrastre sigue activa,
    /// se cierra a los ~0,25 s en vez de dejar el panel sordo. La llama el vigilante de Lugarcito (20 Hz).
    func inputWatchdogTick(buttonsDown: Bool, now: CFTimeInterval) {
        // La huida diagonal (0.55 s) usa draggingPanel sin botón apretado: si su reloj se detuviera,
        // se cancela aquí para no dejar el panel sordo.
        if nebuFleeing {
            if nebuFleeStartAt > 0, now - nebuFleeStartAt > 1.6 {
                plog("panel: huida demorada; la cancelo por vigilancia")
                nebuFleeTimer?.cancel(); nebuFleeTimer = nil
                nebuFleeing = false
                if draggingPanel { finishPanelDrag(); draggingPanel = false }
                updateHitRegion()
            }
            inputStuckSince = nil
            return
        }
        let busy = draggingPanel || (pillGroup?.pointerDown ?? false) || (speechView?.pointerDown ?? false) || (overlay?.pointerDown ?? false)
        if busy && !buttonsDown {
            if inputStuckSince == nil { inputStuckSince = now }
            if let t0 = inputStuckSince, now - t0 > 0.25 {
                inputStuckSince = nil
                plog("panel: mouseUp perdido; cierro arrastre pegado")
                // La píldora y la tarjeta llaman a su onDragEnd al cancelar; el overlay solo limpia banderas.
                overlay?.cancelStuckDrag()
                pillGroup?.cancelStuckDrag()
                speechView?.cancelStuckDrag()
                if draggingPanel {
                    finishPanelDrag()
                    draggingPanel = false
                }
                updateHitRegion()
            }
        } else {
            inputStuckSince = nil
        }
    }

    func updateHitRegion() {
        guard let win = window, !panelHiddenForShot, win.isVisible else { return }
        // Mientras se arrastra (ventana o mascota) no hace falta recalcular hover/hitbox en cada evento ni en el timer de 20 ms.
        if draggingPanel { return }
        if LugarcitoController.shared.isGrabBusy { return }
        let rp = win.convertPoint(fromScreen: NSEvent.mouseLocation)
        let inside = isExpanded ? expandedHitContains(rp) : collapsedHitContains(rp)
        if inside && !hoveringPanelRegion && !draggingPanel {
            hoveringPanelRegion = true
            panelHovered()
        } else if !inside && hoveringPanelRegion {
            hoveringPanelRegion = false
        }
        if draggingPanel || NSEvent.pressedMouseButtons != 0 { return }
        let shouldIgnore = !inside
        if win.ignoresMouseEvents != shouldIgnore { win.ignoresMouseEvents = shouldIgnore }
    }

    /// Alpha de la ventana principal cuando está activa: colapsada nítida (1,0); expandida más tenue.
    func activePanelAlpha() -> CGFloat { isExpanded ? EXPANDED_PANEL_ALPHA : 1.0 }

    func restorePanelAlpha() {
        dimWork?.cancel(); dimWork = nil
        hoverAnimTimer?.invalidate(); hoverAnimTimer = nil
        nebuHoverAnimating = false
        let target = activePanelAlpha()
        if window != nil, abs(window.alphaValue - target) > 0.005 { window.alphaValue = target }
    }

    func hoverAnimStep() {
        guard window != nil else { hoverAnimTimer?.invalidate(); hoverAnimTimer = nil; return }
        let t = min(1.0, max(0.0, (CACurrentMediaTime() - hoverStartAt) / hoverAnimDuration))
        let e = t * t * (3 - 2 * t) // ease in-out suave
        window.alphaValue = hoverStartAlpha + (hoverTargetAlpha - hoverStartAlpha) * CGFloat(e)
        if t >= 1.0 {
            hoverAnimTimer?.invalidate(); hoverAnimTimer = nil
            nebuHoverAnimating = false
            window.alphaValue = hoverTargetAlpha
        }
    }

    /// Al pasar el cursor por encima de Nebu, su ventana pasa al frente y se activa como si se hubiera clickeado.
    func panelHovered() {
        guard window != nil, !panelHiddenForShot else { return }
        if hoverAnimTimer != nil { return } // animación en curso: no reiniciar
        dimWork?.cancel(); dimWork = nil
        let targetAlpha = activePanelAlpha()
        let startAlpha = window.alphaValue
        let wasActive = NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier && startAlpha >= targetAlpha - 0.005
        if wasActive && window.isKeyWindow { return }
        nebuHoverAnimating = true
        // El foco/ventana se activa como si se hubiera clickeado
        NSApp.activate(ignoringOtherApps: true)
        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
        window.alphaValue = startAlpha
        if abs(startAlpha - targetAlpha) > 0.005 {
            // Activación visual gradual REAL (p. ej. 0.42 → 1.0 colapsada, o → 0.76 expandida) en 0.7 s
            hoverStartAlpha = startAlpha
            hoverTargetAlpha = targetAlpha
            hoverStartAt = CACurrentMediaTime()
            let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.hoverAnimStep() }
            RunLoop.main.add(timer, forMode: .common)
            hoverAnimTimer = timer
        } else {
            window.alphaValue = targetAlpha
            nebuHoverAnimating = false
        }
        // Nebu crece suavemente al activarse
        if let layer = nebuLayer {
            layer.removeAnimation(forKey: "nebuHover")
            let hover = CAKeyframeAnimation(keyPath: "transform.scale")
            hover.values = [0.92, 1.0, 0.985, 1.0]
            hover.keyTimes = [0, 0.55, 0.8, 1]
            hover.duration = 0.70
            hover.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(hover, forKey: "nebuHover")
        }
    }

    /// "Que no tape": si otra app está al frente y Nebu está colapsado sin trabajar, se atenúa para no molestar.
    func updateNebuDimming() {
        guard window != nil, !panelHiddenForShot, !nebuHoverAnimating, hoverAnimTimer == nil else { return }
        let other = NSWorkspace.shared.frontmostApplication?.processIdentifier != ProcessInfo.processInfo.processIdentifier
        // No se atenúa mientras graba o transcribe (el estado de grabación debe verse aunque Nebu esté en segundo plano)
        let dim = other && !agentBusy && !isTranscribing && !VoiceManager.shared.isRecording && voiceOverlay == nil && !isExpanded && window.isVisible
        let target: CGFloat = dim ? DIM_PILL_ALPHA : activePanelAlpha()
        if abs(window.alphaValue - target) > 0.01 {
            NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.55; ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); window.animator().alphaValue = target }
        }
    }

    func toggleVisibilityHotKey() {
        guard window != nil else { return }
        if window.isVisible {
            window.orderOut(nil)
            LugarcitoController.shared.setHiddenByUser(true)
            hideSpeechNow()
        } else {
            restorePanelAlpha()
            window.orderFrontRegardless()
            LugarcitoController.shared.setHiddenByUser(false)
        }
    }

    func pauseHotKeyPressed() {
        if agentBusy && !planPaused { pauseTaskFromUI() }
        else if planPaused || planInterrupted { resumeTaskFromUI() }
        else { flashStatus("Nada que pausar ahora", seconds: 1.6) }
    }

    // MARK: - Ocultar Nebu durante capturas de pantalla (para que no salga en la foto)
    func hideForShot() {
        if window.isVisible {
            panelHiddenForShot = true
            window.orderOut(nil)
        }
        LugarcitoController.shared.setHiddenForShot(true)
        hideSpeechNow()
        hideActionsPanel()
        FXOverlay.shared.hideNow()
        ConfettiOverlay.shared.hideNow()
        // Red de seguridad: si quien pidió la captura muere o se cuelga antes de /show-after-shot,
        // Nebu no puede quedarse invisible para siempre. Se restaura solo a los 12 s.
        shotHideSafetyWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.panelHiddenForShot else { return }
            plog("captura: show-after-shot no llegó; restauro visibilidad por seguridad")
            self.showAfterShot()
        }
        shotHideSafetyWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 12.0, execute: work)
    }
    func showAfterShot() {
        shotHideSafetyWork?.cancel(); shotHideSafetyWork = nil
        if panelHiddenForShot {
            panelHiddenForShot = false
            window.orderFrontRegardless()
            updateNebuDimming()
        }
        LugarcitoController.shared.setHiddenForShot(false)
    }

    func pushToTalkDown() {
        pttKeyDown = true
        if VoiceManager.shared.isRecording || isTranscribing { return }
        VoiceManager.shared.ensureMicPermission { [weak self] granted in
            guard let self = self else { return }
            if !granted {
                if self.pttKeyDown {
                    self.pttKeyDown = false
                    self.handleSay(text: "Falta permiso de Micrófono para Nebu. Actívalo en Ajustes → Privacidad y Seguridad → Micrófono.", kind: "error")
                }
                return
            }
            guard self.pttKeyDown, !VoiceManager.shared.isRecording, !self.isTranscribing else { return }
            self.voiceOverlay = "🎤 Preparando micrófono…"
            self.voiceOverlayKind = "recording"
            self.refreshUI()
            VoiceManager.shared.startRecordingResilient { [weak self] err in
                guard let self = self else { return }
                if let err = err {
                    self.stopVoiceTick()
                    self.voiceOverlay = nil
                    self.voiceOverlayKind = nil
                    if self.pttKeyDown { self.pttKeyDown = false }
                    self.handleSay(text: err, kind: "error")
                    return
                }
                // Si soltó el atajo antes de que el micrófono quedara listo, se descarta sin grabar.
                guard self.pttKeyDown else {
                    VoiceManager.shared.cancelRecording()
                    self.voiceOverlay = nil
                    self.voiceOverlayKind = nil
                    self.refreshTalkButton()
                    self.refreshUI()
                    return
                }
                self.recordingByToggle = false
                self.voiceOverlay = "🎤 Escuchando…"
                self.voiceOverlayKind = "recording"
                self.startVoiceTick()
                self.scheduleRecordingCap()
                self.refreshTalkButton()
                self.refreshUI()
            }
        }
    }

    func pushToTalkUp() {
        pttKeyDown = false
        guard VoiceManager.shared.isRecording else { return }
        finishRecordingAndSend()
    }

    // MARK: - Botón de hablar y modo manos libres

    /// Clic en el botón de hablar: con manos libres activo, lo desactiva.
    /// Si no, alterna: un clic abre el micrófono y se queda escuchando; otro clic lo cierra y envía.
    func refreshTalkButton() {
        guard talkButton != nil else { return }
        let recording = VoiceManager.shared.isRecording
        let symbol: String
        let tint: NSColor
        let tip: String
        if handsFreeEnabled {
            if recording {
                let hearing = handsFreeState == "hearing"
                symbol = hearing ? "mic.fill" : "waveform"
                tint = hearing ? NSColor.systemPink : NSColor.systemGreen
                tip = "Manos libres: habla y pausa para enviar · pulsa para desactivar"
            } else if isTranscribing {
                symbol = "ellipsis.circle"
                tint = NSColor.systemOrange
                tip = "Transcribiendo… pulsa para desactivar manos libres"
            } else {
                symbol = "waveform"
                tint = NSColor.systemGreen.withAlphaComponent(0.95)
                tip = "Manos libres activado · pulsa para desactivar"
            }
        } else {
            symbol = recording ? "stop.circle.fill" : "mic.fill"
            tint = recording ? NSColor.systemPink : .white
            tip = recording ? "Escuchando… pulsa para detener y enviar" : "Hablar: pulsa para que te escuche; otra vez para enviar"
        }
        let cfg = NSImage.SymbolConfiguration(pointSize: recording ? 22 : 17, weight: .medium)
        let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "Hablar")?.withSymbolConfiguration(cfg)
        talkButton.image = img
        talkButton.contentTintColor = tint
        talkButton.toolTip = tip
        // el botón de la píldora minimizada y el de la cabecera también son de hablar
        let smallCfg = NSImage.SymbolConfiguration(pointSize: recording ? 19 : 14, weight: .medium)
        let smallImg = NSImage(systemSymbolName: symbol, accessibilityDescription: "Hablar")?.withSymbolConfiguration(smallCfg)
        for b in [micButton, headerMicButton] {
            b?.image = smallImg
            b?.contentTintColor = tint
            b?.toolTip = tip
        }
    }

    @objc func talkButtonTapped() {
        if VoiceManager.shared.isStarting {
            // segundo toque mientras se prepara el micrófono: cancelar la espera
            VoiceManager.shared.cancelPendingStart()
            recordingCapTimer?.invalidate(); recordingCapTimer = nil
            stopVoiceTick()
            voiceOverlay = nil
            voiceOverlayKind = nil
            refreshTalkButton()
            refreshUI()
            return
        }
        if handsFreeEnabled {
            setHandsFree(false, announce: true)
            return
        }
        if isTranscribing {
            flashStatus("✍️ Transcribiendo el dictado… espera un momento", seconds: 2.0)
            refreshUI()
            return
        }
        if VoiceManager.shared.isRecording {
            finishRecordingAndSend()
        } else {
            startListening()
        }
    }

    @objc func toggleHandsFree() {
        setHandsFree(!handsFreeEnabled, announce: true)
    }

    func flashStatus(_ text: String, seconds: TimeInterval = 2.5) {
        transientStatus = text
        lastLine = text
        dotKind = "status"
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            guard let self = self, !self.isExpanded, self.dotKind == "status", !self.agentBusy else { return }
            if self.lastLine == text { self.lastLine = "Nebu · en espera" }
            self.transientStatus = nil
            self.dotKind = "idle"
            self.refreshUI()
        }
    }

    /// Activa/desactiva la escucha continua: detecta cuándo hablas, envía al callar y vuelve a escuchar tras la respuesta.
    func setHandsFree(_ on: Bool, announce: Bool = true) {
        if on == handsFreeEnabled {
            if on { maybeResumeHandsfree(delay: 0.05) }
            return
        }
        handsFreeEnabled = on
        UserDefaults.standard.set(on, forKey: "handsFree")
        if on {
            handsFreeState = "waiting"
            startHandsFreeTimer()
            if VoiceManager.shared.isRecording {
                // ya estaba grabando a mano: sigue la misma grabación en modo manos libres
                recordingByToggle = false
                voiceOverlay = nil
            } else if !isTranscribing && !agentBusy {
                maybeStartHandsfreeListening()
            }
            plog("manos libres ON")
            if announce && !agentBusy { flashStatus("Manos libres activado") }
        } else {
            handsFreeTimer?.invalidate(); handsFreeTimer = nil
            handsFreeState = "off"
            recordingCapTimer?.invalidate(); recordingCapTimer = nil
            if VoiceManager.shared.isRecording || VoiceManager.shared.isStarting { VoiceManager.shared.cancelRecording() }
            recordingByToggle = false
            stopVoiceTick()
            if voiceOverlayKind == "recording" || voiceOverlayKind == nil {
                voiceOverlay = nil
                voiceOverlayKind = nil
            }
            plog("manos libres OFF")
            if announce && !agentBusy { flashStatus("Manos libres desactivado") }
        }
        refreshTalkButton()
        refreshUI()
    }

    func startHandsFreeTimer() {
        handsFreeTimer?.invalidate()
        let t = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in self?.handsFreeTick() }
        RunLoop.main.add(t, forMode: .common)
        handsFreeTimer = t
    }

    /// Vigila la grabación continua: al detectar voz y luego ~1 s de silencio, cierra la frase y la envía.
    func handsFreeTick() {
        guard handsFreeEnabled else { return }
        let vm = VoiceManager.shared
        let now = CACurrentMediaTime()
        if vm.isRecording {
            guard !isTranscribing else { return }
            if vm.heardVoice {
                let silentFor = now - vm.lastVoiceAt
                let voicedFor = max(vm.lastVoiceAt, vm.firstVoiceAt) - vm.firstVoiceAt
                if handsFreeState != "hearing" { handsFreeState = "hearing"; refreshUI() }
                if silentFor >= hfSilence && voicedFor >= hfMinSpeech && (now - vm.recordingStartedAt) >= 0.7 {
                    handsFreeState = "sending"
                    finishRecordingAndSend(auto: true)
                }
            } else if handsFreeState != "waiting" {
                handsFreeState = "waiting"
                refreshUI()
            }
        } else if !isTranscribing && !agentBusy {
            // se cerró el micrófono sin enviar (error o tope): reabrir si sigue activo
            if handsFreeState != "waiting" { handsFreeState = "waiting"; refreshUI() }
            maybeStartHandsfreeListening()
        }
    }

    func maybeStartHandsfreeListening() {
        guard handsFreeEnabled, !agentBusy, !isTranscribing, !VoiceManager.shared.isRecording,
              let w = window, w.isVisible else { return }
        let now = CACurrentMediaTime()
        guard now - handsFreeLastStartAt > 0.8 else { return }
        handsFreeLastStartAt = now
        startListening(auto: true)
    }

    /// Tras una respuesta (o un error) vuelve a escuchar, si manos libres sigue activo.
    func maybeResumeHandsfree(delay: TimeInterval = 0.5) {
        guard handsFreeEnabled else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.maybeStartHandsfreeListening()
        }
    }

    func startListening(auto: Bool = false) {
        if VoiceManager.shared.isRecording || isTranscribing {
            if isTranscribing && !auto {
                flashStatus("✍️ Transcribiendo el dictado… espera un momento", seconds: 2.0)
                refreshUI()
            }
            return
        }
        VoiceManager.shared.ensureMicPermission { [weak self] granted in
            guard let self = self else { return }
            if !granted {
                if auto || self.handsFreeEnabled {
                    self.handsFreeEnabled = false
                    UserDefaults.standard.set(false, forKey: "handsFree")
                    self.handsFreeTimer?.invalidate(); self.handsFreeTimer = nil
                    self.handsFreeState = "off"
                }
                self.handleSay(text: "Falta permiso de Micrófono para Nebu. Actívalo en Ajustes → Privacidad y Seguridad → Micrófono.", kind: "error")
                return
            }
            guard !VoiceManager.shared.isRecording, !self.isTranscribing else { return }
            if !(auto || self.handsFreeEnabled) {
                self.voiceOverlay = "🎤 Preparando micrófono…"
                self.voiceOverlayKind = "recording"
                self.refreshUI()
            }
            VoiceManager.shared.startRecordingResilient { [weak self] err in
                guard let self = self else { return }
                if let err = err {
                    if auto || self.handsFreeEnabled {
                        self.handsFreeEnabled = false
                        UserDefaults.standard.set(false, forKey: "handsFree")
                        self.handsFreeTimer?.invalidate(); self.handsFreeTimer = nil
                        self.handsFreeState = "off"
                    }
                    self.stopVoiceTick()
                    self.voiceOverlay = nil
                    self.voiceOverlayKind = nil
                    self.refreshTalkButton()
                    self.handleSay(text: err, kind: "error")
                    return
                }
                let isHF = auto || self.handsFreeEnabled
                self.recordingByToggle = !isHF
                if isHF {
                    self.handsFreeState = "waiting"
                    self.voiceOverlay = nil
                } else {
                    self.voiceOverlay = "🎤 Escuchando…"
                    self.startVoiceTick()
                }
                self.voiceOverlayKind = "recording"
                self.scheduleRecordingCap()
                self.refreshTalkButton()
                self.refreshUI()
            }
        }
    }

    func finishRecordingAndSend(auto: Bool = false) {
        recordingCapTimer?.invalidate(); recordingCapTimer = nil
        stopVoiceTick()
        let inHandsFree = auto || handsFreeEnabled
        guard VoiceManager.shared.isRecording else {
            recordingByToggle = false
            refreshTalkButton()
            return
        }
        let ok = VoiceManager.shared.stopRecording()
        recordingByToggle = false
        refreshTalkButton()
        if !ok {
            voiceOverlay = nil
            voiceOverlayKind = nil
            if inHandsFree {
                handsFreeState = "waiting"
                refreshUI()
                maybeResumeHandsfree(delay: 0.3)
            } else if dictationSavedText.isEmpty {
                handleSay(text: "Muy corto: mantén \(HOTKEY_LABEL) o pulsa el micrófono y habla.", kind: "info")
            } else {
                handleSay(text: "Muy corto. Conservo lo que ya llevabas dictado (\(dictationSavedText.count) caracteres); vuelve a deslizar para continuar.", kind: "info")
            }
            return
        }
        transcribeAndFinish(prefix: dictationSavedText, inHandsFree: inHandsFree)
    }

    func joinDictation(prefix: String, text: String) -> String {
        let a = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        return a + "\n" + b
    }

    /// Transcribe lo recién grabado (con progreso por partes en dictados largos), conserva lo que ya
    /// estuviera dictado de una interrupción anterior y lo envía intacto.
    func transcribeAndFinish(prefix: String, inHandsFree: Bool) {
        voiceSessionToken &+= 1
        let token = voiceSessionToken
        voiceTranscribingToken = token
        isTranscribing = true
        voiceOverlay = "✍️ Transcribiendo…"
        voiceOverlayKind = "transcribing"
        if handsFreeEnabled { handsFreeState = "waiting" }
        refreshTalkButton()
        refreshUI()
        VoiceManager.shared.transcribe { [weak self] result in
            guard let self = self, self.voiceSessionToken == token else { return }
            self.voiceTranscribingToken = nil
            self.isTranscribing = false
            self.voiceOverlay = nil
            self.voiceOverlayKind = nil
            self.refreshTalkButton()
            switch result {
            case .success(let t):
                let full = self.joinDictation(prefix: prefix, text: t)
                self.dictationSavedText = ""
                self.lastVoiceTranscript = full
                self.handleVoiceTranscript(full)
            case .partial(let t, let okParts, let totalParts):
                let full = self.joinDictation(prefix: prefix, text: t)
                self.dictationSavedText = ""
                self.lastVoiceTranscript = full
                self.handleVoiceTranscript(full)
                self.flashStatus("✍️ Dictado largo: transcribí \(okParts) de \(totalParts) partes", seconds: 3.2)
            case .failure(let msg):
                if inHandsFree && msg.hasPrefix("No te entendí") {
                    self.refreshUI()
                    self.maybeResumeHandsfree(delay: 0.3)
                } else if !prefix.isEmpty {
                    self.dictationSavedText = prefix
                    self.handleSay(text: "No entendí este tramo. Conservo lo que ya llevabas dictado (\(prefix.count) caracteres); desliza de nuevo para continuar.", kind: "error")
                } else {
                    self.handleSay(text: msg, kind: msg.hasPrefix("No te entendí") ? "info" : "error")
                }
            }
        }
    }

    /// Solo manos libres: si pasan 3 min sin detectar voz, reinicia el micrófono (nunca corta una frase hablada).
    /// El dictado manual (gesto, botón, ⌥T) no tiene límite de tiempo: se graba todo lo que el usuario quiera decir.
    func scheduleRecordingCap() {
        recordingCapTimer?.invalidate(); recordingCapTimer = nil
        guard handsFreeEnabled else { return }
        recordingCapTimer = Timer.scheduledTimer(withTimeInterval: 180, repeats: false) { [weak self] _ in
            guard let self = self, self.handsFreeEnabled, VoiceManager.shared.isRecording else { return }
            if !VoiceManager.shared.heardVoice {
                VoiceManager.shared.cancelRecording()
                self.recordingByToggle = false
                self.voiceOverlay = nil
                self.voiceOverlayKind = nil
                self.handsFreeState = "waiting"
                self.refreshUI()
                self.maybeResumeHandsfree(delay: 0.2)
            } else {
                self.scheduleRecordingCap()
            }
        }
    }

    // MARK: - Dictado largo: estado visible, interrupciones y reanudación sin perder nada

    func recordingElapsedString() -> String {
        let e = max(0, Int(VoiceManager.shared.elapsedSeconds))
        return String(format: "%02d:%02d", e / 60, e % 60)
    }

    /// Texto de la píldora mientras se graba/transcribe (con cronómetro para que se note que sigue activo).
    func voiceOverlayText() -> String? {
        guard let ov = voiceOverlay else { return nil }
        if VoiceManager.shared.isRecording, voiceOverlayKind == "recording", ov.hasPrefix("🎤") {
            let cont = dictationSavedText.isEmpty ? "" : " (continúo)"
            return "🎤 Escuchando\(cont)… \(recordingElapsedString())"
        }
        return ov
    }

    /// Línea de estado del panel expandido para voz.
    func voiceStatusLine() -> String {
        if let ov = voiceOverlay, voiceOverlayKind == "recording", VoiceManager.shared.isRecording {
            let prefix = dictationSavedText.isEmpty ? "" : "Continúo lo que llevabas dictado · "
            let hint = recordingByToggle ? "Habla y pulsa el botón rojo para enviar" : "Suelta \(HOTKEY_LABEL) para enviar"
            return "\(prefix)Grabando \(recordingElapsedString()) · \(hint) · Whisper local"
        }
        if let ov = voiceOverlay {
            if voiceOverlayKind == "transcribing" {
                return ov.hasPrefix("✍️ Transcribiendo") ? "\(ov) · Whisper local (dictado largo)" : "\(ov) · Whisper local"
            }
            return ov
        }
        return ""
    }

    func startVoiceTick() {
        stopVoiceTick()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tickVoiceDisplay() }
        RunLoop.main.add(t, forMode: .common)
        voiceTickTimer = t
    }

    func stopVoiceTick() {
        voiceTickTimer?.invalidate()
        voiceTickTimer = nil
    }

    /// Actualiza solo los indicadores de voz (sin reconstruir el chat) para que el cronómetro corra.
    func tickVoiceDisplay() {
        guard window != nil else { return }
        dot.stringValue = symbolForKind(voiceOverlayKind ?? dotKind)
        pillLabel.stringValue = pillDisplayText()
        if isExpanded, voiceOverlay != nil { statusLabel.stringValue = voiceStatusLine() }
    }

    func setupVoiceCallbacks() {
        let vm = VoiceManager.shared
        vm.onAudioInterrupted = { [weak self] in self?.handleRecordingInterrupted() }
        vm.onAudioRecovered = { [weak self] in self?.handleRecordingRecovered() }
        vm.onTranscribeProgress = { [weak self] done, total in
            guard let self = self, self.isTranscribing, total > 1,
                  let tok = self.voiceTranscribingToken, tok == self.voiceSessionToken else { return }
            self.voiceOverlay = "✍️ Transcribiendo… \(done)/\(total)"
            self.voiceOverlayKind = "transcribing"
            self.startVoiceTick()
            self.tickVoiceDisplay()
        }
    }

    func handleRecordingRecovered() {
        // El motor se cayó un instante y se reinició solo: la grabación sigue y no se perdió audio.
        voiceRecoveredNoticeUntil = CACurrentMediaTime() + 2.5
        flashStatus("🎤 Micrófono reconectado — sigue grabando", seconds: 2.0)
        startVoiceTick()
    }

    /// El micrófono se detuvo solo (el motor no se pudo recuperar): avisar fuerte, conservar lo capturado y permitir continuar.
    func handleRecordingInterrupted() {
        recordingCapTimer?.invalidate(); recordingCapTimer = nil
        stopVoiceTick()
        recordingByToggle = false
        NSSound.beep()
        if !VoiceManager.shared.interruptedCapture {
            voiceOverlay = nil
            voiceOverlayKind = nil
            refreshTalkButton()
            refreshUI()
            handleSay(text: "⚠️ Micrófono interrumpido (sin audio capturado). Desliza ← de nuevo para intentar otra vez.", kind: "error")
            return
        }
        isTranscribing = true
        voiceOverlay = "✍️ Guardando lo dictado…"
        voiceOverlayKind = "transcribing"
        refreshTalkButton()
        refreshUI()
        let ok = VoiceManager.shared.finalizeInterruptedCapture()
        if !ok {
            isTranscribing = false
            voiceOverlay = nil
            voiceOverlayKind = nil
            refreshTalkButton()
            refreshUI()
            NSSound.beep()
            handleSay(text: "⚠️ Micrófono interrumpido. No alcancé a captar audio; desliza ← de nuevo para empezar.", kind: "error")
            return
        }
        transcribeInterrupted()
    }

    func transcribeInterrupted() {
        voiceSessionToken &+= 1
        let token = voiceSessionToken
        voiceTranscribingToken = token
        VoiceManager.shared.transcribe { [weak self] result in
            guard let self = self, self.voiceSessionToken == token else { return }
            self.voiceTranscribingToken = nil
            self.isTranscribing = false
            self.voiceOverlay = nil
            self.voiceOverlayKind = nil
            self.refreshTalkButton()
            switch result {
            case .success(let t), .partial(let t, _, _):
                self.dictationSavedText = self.joinDictation(prefix: self.dictationSavedText, text: t)
                self.lastVoiceTranscript = self.dictationSavedText
                NSSound.beep()
                self.handleSay(text: "⚠️ Micrófono interrumpido. Guardé lo que llevabas dictado (\(self.dictationSavedText.count) caracteres). Desliza ← de nuevo para continuar donde ibas; Esc para descartarlo.", kind: "error")
            case .failure(let msg):
                NSSound.beep()
                self.handleSay(text: "⚠️ Micrófono interrumpido y no pude transcribir lo capturado (\(msg)). El audio quedó en \(SKYDIVE_DIR)/voice/last-recording.wav.", kind: "error")
            }
        }
    }

    /// Descarta una grabación en curso y limpia temporizadores (al colapsar el panel o enviar texto).
    func endConversation(discardRecording: Bool = true) {
        recordingCapTimer?.invalidate(); recordingCapTimer = nil
        if discardRecording {
            stopVoiceTick()
            let pending = VoiceManager.shared.isStarting
            let wasRec = VoiceManager.shared.isRecording
            // cancelRecording también detiene un arranque en preparación (reintentos pendientes)
            VoiceManager.shared.cancelRecording()
            if wasRec || pending || voiceOverlayKind == "recording" {
                recordingByToggle = false
                voiceOverlay = nil
                voiceOverlayKind = nil
            }
        }
        refreshTalkButton()
        refreshUI()
    }

    func abortVoice() {
        pttKeyDown = false
        voiceSessionToken &+= 1
        voiceTranscribingToken = nil
        recordingCapTimer?.invalidate(); recordingCapTimer = nil
        stopVoiceTick()
        if VoiceManager.shared.isRecording || VoiceManager.shared.isStarting { VoiceManager.shared.cancelRecording() }
        recordingByToggle = false
        voiceOverlay = nil
        voiceOverlayKind = nil
        dictationSavedText = ""
        isTranscribing = false
        if handsFreeEnabled {
            handsFreeEnabled = false
            UserDefaults.standard.set(false, forKey: "handsFree")
            handsFreeTimer?.invalidate(); handsFreeTimer = nil
            handsFreeState = "off"
        }
        refreshTalkButton()
        refreshUI()
    }

    @objc func pillTaskStopTapped() {
        if agentBusy { stopAgentTask() }
    }

    // MARK: - Plan en vivo + pausa / reanudar

    func applyPlanState(_ j: [String: Any]) {
        if let p = j["plan"] as? [String: Any], let steps = p["steps"] as? [[String: Any]], !steps.isEmpty {
            planSteps = steps.map { (title: ($0["title"] as? String) ?? "", status: ($0["status"] as? String) ?? "pending") }
            planStatus = (p["status"] as? String) ?? "active"
            planActiveIndex = (p["active_index"] as? NSNumber)?.intValue ?? 0
        } else {
            planSteps = []
            planStatus = ""
            planActiveIndex = 0
        }
        planPaused = (j["paused"] as? Bool) ?? false
        planInterrupted = (j["interrupted"] as? Bool) ?? false
        if let b = j["busy"] as? Bool {
            if planInterrupted && !b && !planPaused { agentBusy = false }
            if !b && planPaused { planPaused = false }
            if !b && planInterrupted && planSteps.isEmpty { agentBusy = false }
        }
        refreshUI()
    }

    func pauseTaskFromUI() {
        guard agentBusy && !planPaused else { return }
        planPaused = true
        refreshUI()
        Task {
            let r = await BackendClient.pause()
            if r?["ok"] as? Bool != true {
                DispatchQueue.main.async { [weak self] in
                    self?.planPaused = false
                    self?.refreshUI()
                }
            }
        }
    }

    func resumeTaskFromUI() {
        let wasInterrupted = planInterrupted && !agentBusy
        if planPaused { planPaused = false }
        if wasInterrupted {
            planInterrupted = false
            agentBusy = true
            dotKind = "status"
            lastLine = "Reanudando tarea…"
            transientStatus = "Reanudando tarea…"
        }
        refreshUI()
        Task {
            let r = await BackendClient.resume()
            if r?["ok"] as? Bool == true {
                DispatchQueue.main.async { [weak self] in
                    self?.agentBusy = true
                    self?.refreshUI()
                }
            } else {
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    self.agentBusy = false
                    self.planInterrupted = wasInterrupted
                    self.planPaused = false
                    // si falló, refrescar estado real del backend
                    Task { await BackendClient.refreshPlanState() }
                    self.flashStatus("No hay tarea que reanudar")
                }
            }
        }
    }

    @objc func pillPauseTapped() {
        if planPaused || planInterrupted || !agentBusy {
            if planInterrupted || planPaused { resumeTaskFromUI() }
        } else if agentBusy {
            pauseTaskFromUI()
        }
    }

    @objc func menuPauseResume() {
        if planPaused || planInterrupted { resumeTaskFromUI() } else { pauseTaskFromUI() }
    }

    @objc func menuToggleVisibility() { toggleVisibilityHotKey() }

    // MARK: - Mira mi pantalla (⌥S): captura y pregunta en modo solo lectura

    func finishLookCapture(ok: Bool, path: String) {
        window.orderFrontRegardless()
        if ok, let q = pendingLookQuestion {
            pendingLookQuestion = nil
            lookPending = true
            lookImagePath = path
            handleLookInput(q, viaVoice: false)
            return
        }
        pendingLookQuestion = nil
        if !ok {
            lookPending = false
            lookImagePath = nil
            lookScreenInfo = nil
            resetInputPlaceholder()
            flashStatus("No pude capturar la pantalla (revisa Grabación de pantalla)")
            refreshUI()
            return
        }
        lookPending = true
        lookImagePath = path
        if !isExpanded {
            setExpanded(true, focusInput: true)
        } else {
            layoutViews()
            focusInputField()
        }
        resetInputPlaceholder()
        flashStatus("📸 Captura lista: pregunta qué quieres saber", seconds: 3.0)
        refreshUI()
        focusInputField()
    }

    func lookAtScreen() { lookAtScreen(autoQuestion: nil) }

    func lookAtScreen(autoQuestion: String?) {
        pendingLookQuestion = autoQuestion
        if VoiceManager.shared.isRecording || isTranscribing { abortVoice() }
        let ts = Int(Date().timeIntervalSince1970 * 1000)
        let path = SKYDIVE_DIR + "/state/look-\(ts).jpg"
        try? FileManager.default.createDirectory(atPath: SKYDIVE_DIR + "/state", withIntermediateDirectories: true)
        hideSpeechNow()
        FXOverlay.shared.hideNow()
        // ocultar el panel mientras se captura para que no salga en la foto
        window.orderOut(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { [weak self] in
            guard let self = self else { return }
            Task {
                // la captura la hace el backend (tiene permiso de Grabación de pantalla)
                let r = await BackendClient.captureLook()
                let ok = (r?["ok"] as? Bool) == true
                let path = (r?["path"] as? String) ?? ""
                let scr = r?["screen"] as? [String: Any]
                DispatchQueue.main.async {
                    if !ok || path.isEmpty {
                        self.finishLookCapture(ok: false, path: "")
                    } else {
                        self.lookScreenInfo = scr
                        self.finishLookCapture(ok: true, path: path)
                    }
                }
            }
        }
    }

    func handleLookInput(_ text: String, viaVoice: Bool) {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = q.isEmpty ? "Explícame qué hay en mi pantalla y señala lo importante." : q
        let img = lookImagePath ?? ""
        let scrInfo = lookScreenInfo
        lookPending = false
        lookImagePath = nil
        lookScreenInfo = nil
        lastNonStatusText = ""
        resetInputPlaceholder()
        messages.append(("📸 " + prompt, viaVoice ? "voice" : "user"))
        if messages.count > 80 { messages.removeFirst(messages.count - 80) }
        transientStatus = "Mirando tu pantalla…"
        lastLine = "👁️ Mirando tu pantalla…"
        dotKind = "status"
        collapseTimer?.invalidate()
        if img.isEmpty || !FileManager.default.fileExists(atPath: img) {
            handleSay(text: "No hay captura de pantalla para analizar. Pulsa \(LOOK_HOTKEY_LABEL) de nuevo.", kind: "error")
            return
        }
        agentBusy = true
        FXOverlay.shared.endActivity()
        refreshUI()
        Task {
            do {
                try await BackendClient.sendLook(prompt, imagePath: img, screen: scrInfo)
                plog("look enviado al backend")
            } catch {
                DispatchQueue.main.async { [weak self] in
                    self?.agentBusy = false
                    self?.handleSay(text: "No pude enviar la consulta de pantalla: \(error.localizedDescription)", kind: "error")
                }
            }
        }
    }

    @objc func menuLook() { lookAtScreen() }

    // MARK: - Hablar de esta ventana (⌥W): captura la ventana activa como contexto de solo lectura

    @objc func menuWindowContext() { windowAtFront(autoQuestion: nil) }

    func windowAtFront(autoQuestion: String? = nil) {
        if VoiceManager.shared.isRecording || isTranscribing { abortVoice() }
        pendingLookQuestion = nil
        FXOverlay.shared.hideNow()
        flashStatus("🪟 Mirando la ventana activa…", seconds: 4.0)
        Task {
            let r = await BackendClient.captureWindow()
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                guard let r = r, (r["ok"] as? Bool) == true, let path = r["path"] as? String, !path.isEmpty else {
                    let err = (r?["error"] as? String) ?? "No pude capturar la ventana activa."
                    self.flashStatus("🪟 " + err, seconds: 4.0)
                    if autoQuestion != nil { self.handleSay(text: err, kind: "error") }
                    return
                }
                self.windowPending = true
                self.lookPending = false
                self.lookImagePath = nil
                self.windowImagePath = path
                var info: [String: Any] = [:]
                for k in ["app", "title", "x", "y", "width", "height", "image_width", "image_height"] {
                    if let v = r[k] { info[k] = v }
                }
                self.windowInfo = info
                if !self.isExpanded { self.setExpanded(true, focusInput: true) } else { self.layoutViews(); self.focusInputField() }
                self.resetInputPlaceholder()
                let app = (info["app"] as? String) ?? "la ventana"
                self.flashStatus("🪟 \(app) lista: pregunta qué quieres saber", seconds: 3.0)
                self.refreshUI()
                self.focusInputField()
                if let q = autoQuestion { self.handleWindowInput(q, viaVoice: false) }
            }
        }
    }

    func handleWindowInput(_ text: String, viaVoice: Bool) {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = q.isEmpty ? "Explícame qué hay en esta ventana y señala lo importante." : q
        let img = windowImagePath ?? ""
        let info = windowInfo ?? [:]
        let app = (info["app"] as? String) ?? "la ventana"
        windowPending = false
        windowImagePath = nil
        windowInfo = nil
        lastNonStatusText = ""
        resetInputPlaceholder()
        messages.append(("🪟 " + prompt, viaVoice ? "voice" : "user"))
        if messages.count > 80 { messages.removeFirst(messages.count - 80) }
        transientStatus = "Mirando \(app)…"
        lastLine = "🪟 Mirando \(app)…"
        dotKind = "status"
        collapseTimer?.invalidate()
        if img.isEmpty || !FileManager.default.fileExists(atPath: img) {
            handleSay(text: "No hay captura de ventana para analizar. Pulsa \(WINDOW_HOTKEY_LABEL) de nuevo.", kind: "error")
            return
        }
        agentBusy = true
        FXOverlay.shared.endActivity()
        refreshUI()
        Task {
            do {
                try await BackendClient.sendWindowLook(prompt, imagePath: img, window: info)
                plog("ventana enviada al backend")
            } catch {
                DispatchQueue.main.async { [weak self] in
                    self?.agentBusy = false
                    self?.handleSay(text: "No pude enviar la consulta de ventana: \(error.localizedDescription)", kind: "error")
                }
            }
        }
    }

    // MARK: - Adjuntos: arrastrar archivos/imágenes o pegar captura

    func attachmentsDir() -> String {
        let d = SKYDIVE_DIR + "/state/attachments"
        try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        return d
    }

    func addPendingAttachment(path: String, name: String, kind: String) {
        var list = pendingAttachments
        list.removeAll { $0["path"] == path }
        list.append(["path": path, "name": name, "kind": kind])
        if list.count > 8 { list.removeFirst(list.count - 8) }
        pendingAttachments = list
        // adjuntar cancela los modos de captura pendientes
        lookPending = false; lookImagePath = nil
        windowPending = false; windowImagePath = nil; windowInfo = nil
        attachmentsDidChange()
    }

    func attachmentsDidChange() {
        if !isExpanded { setExpanded(true, focusInput: true) } else { layoutViews(); focusInputField() }
        resetInputPlaceholder()
        let names = pendingAttachments.compactMap { $0["name"] }
        let summary = names.count <= 2 ? names.joined(separator: ", ") : "\(names[0]), \(names[1]) +" + "\(names.count - 2)"
        flashStatus("📎 Adjunto: \(summary)", seconds: 3.0)
        refreshUI()
        focusInputField()
    }

    func handleDroppedFiles(_ urls: [URL]) {
        let dir = attachmentsDir()
        var added = 0
        for url in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { continue }
            let base = url.lastPathComponent.replacingOccurrences(of: "/", with: "_")
            let dest = dir + "/\(Int(Date().timeIntervalSince1970 * 1000))-\(base)"
            do {
                try FileManager.default.copyItem(at: url, to: URL(fileURLWithPath: dest))
                let ext = url.pathExtension.lowercased()
                let kind = ["png", "jpg", "jpeg", "gif", "webp", "bmp", "tif", "tiff", "heic"].contains(ext) ? "image" : "file"
                pendingAttachments.append(["path": dest, "name": url.lastPathComponent, "kind": kind])
                added += 1
            } catch { plog("no se pudo adjuntar \(url.path): \(error.localizedDescription)") }
        }
        guard added > 0 else { flashStatus("No se pudo adjuntar el archivo", seconds: 3.0); return }
        if pendingAttachments.count > 8 { pendingAttachments.removeFirst(pendingAttachments.count - 8) }
        lookPending = false; lookImagePath = nil
        windowPending = false; windowImagePath = nil; windowInfo = nil
        attachmentsDidChange()
    }

    func handleDroppedImage(_ img: NSImage) {
        guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else {
            flashStatus("No se pudo leer la imagen", seconds: 3.0); return
        }
        let dir = attachmentsDir()
        let name = "captura-\(Int(Date().timeIntervalSince1970 * 1000)).png"
        let dest = dir + "/" + name
        do { try png.write(to: URL(fileURLWithPath: dest)) } catch { flashStatus("No se pudo guardar la imagen", seconds: 3.0); return }
        addPendingAttachment(path: dest, name: name, kind: "image")
    }

    /// Si el portapapeles trae archivos o una imagen (captura), los adjunta. Devuelve false para dejar pegar texto normal.
    func handlePasteAttachmentFromClipboard() -> Bool {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            handleDroppedFiles(urls)
            return true
        }
        if let s = pb.string(forType: .string), !s.isEmpty { return false }
        if let img = NSImage(pasteboard: pb), img.size.width > 0, img.size.height > 0 {
            handleDroppedImage(img)
            return true
        }
        return false
    }

    // MARK: - Caja negra, deshacer y Centro de control

    func showJournalInPanel() {
        Task {
            let entries = await BackendClient.fetchJournal(limit: 14)
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                let df = DateFormatter(); df.dateFormat = "HH:mm:ss"
                var lines: [String] = ["🗒 Caja negra · últimas acciones"]
                if entries.isEmpty { lines.append("(todavía no hay acciones registradas)") }
                for e in entries {
                    let ts = Date(timeIntervalSince1970: ((e["ts"] as? NSNumber)?.doubleValue ?? 0) / 1000)
                    let ok = (e["ok"] as? Bool ?? true) ? "✓" : "✗"
                    let tool = e["tool"] as? String ?? "?"
                    let app = (e["app"] as? String) ?? ""
                    let sum = String((e["summary"] as? String ?? "").replacingOccurrences(of: "\n", with: " ").prefix(150))
                    lines.append("\(df.string(from: ts)) \(ok) \(tool)\(app.isEmpty ? "" : " [\(app)]"): \(sum)")
                }
                lines.append("Miniaturas antes/después: \(SKYDIVE_DIR)/journal/")
                self.messages.append((lines.joined(separator: "\n"), "info"))
                if self.messages.count > 80 { self.messages.removeFirst(self.messages.count - 80) }
                self.setExpanded(true)
                self.refreshUI()
            }
        }
    }

    @objc func menuJournal() { showJournalInPanel() }

    func undoFromMenu() {
        Task {
            let r = await BackendClient.undoLast()
            DispatchQueue.main.async { [weak self] in
                let ok = r?["ok"] as? Bool ?? false
                let msg = (r?["text"] as? String) ?? (r?["result"] as? String) ?? "No pude deshacer (¿backend apagado?)."
                self?.handleSay(text: msg, kind: ok ? "info" : "error")
            }
        }
    }

    @objc func menuUndo() { undoFromMenu() }


    // MARK: - Chips de ejemplos

    func exampleScreen() {
        lookAtScreen(autoQuestion: "Resume lo que hay en mi pantalla y señala lo más importante.")
    }
    func exampleDownloads() {
        handleUserInput("Ordena mi carpeta Descargas por tipo de archivo (crea carpetas si hace falta, no borres nada; usa move_file para que sea reversible) y dime qué hiciste.", viaVoice: false)
    }
    func exampleResearch() {
        setExpanded(true)
        inputField.stringValue = "Investiga y hazme un informe sobre "
        window.makeFirstResponder(inputField)
        inputField.currentEditor()?.moveToEndOfDocument(nil)
        updateSendButton()
    }

    // MARK: - Ventanas auxiliares: Historial, Caja negra, Memoria, Rutinas

    func makeAuxWindow(_ title: String, _ w: CGFloat, _ h: CGFloat) -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        p.title = title
        p.isFloatingPanel = true
        p.level = .floating
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        let v = FlippedView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        p.contentView = v
        if let vf = NSScreen.main?.visibleFrame { p.setFrameOrigin(NSPoint(x: vf.midX - w / 2, y: vf.midY - h / 2)) }
        return p
    }

    func textHeight(_ s: String, font: NSFont, width: CGFloat) -> CGFloat {
        let r = (s as NSString).boundingRect(with: NSSize(width: max(20, width), height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
        return ceil(r.height) + 2
    }

    func auxLabel(_ s: String, font: NSFont, color: NSColor = .labelColor) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: s)
        l.font = font
        l.textColor = color
        l.isSelectable = true
        l.isEditable = false
        l.isBezeled = false
        l.drawsBackground = false
        l.maximumNumberOfLines = 0
        l.lineBreakMode = .byWordWrapping
        return l
    }

    // ---- Historial de conversaciones navegable ----

    @objc func openHistoryWindow() {
        if historyWindow == nil {
            let W: CGFloat = 660, H: CGFloat = 570
            let p = makeAuxWindow("Historial · Nebu", W, H)
            let search = NSSearchField(frame: NSRect(x: 12, y: 10, width: W - 148, height: 26))
            search.placeholderString = "Buscar en tus conversaciones…"
            search.sendsSearchStringImmediately = true
            search.target = self
            search.action = #selector(historySearchChanged)
            p.contentView?.addSubview(search)
            historySearch = search
            let ref = ActionButton(title: "Refrescar", fontSize: 11.5, fg: .labelColor, bg: NSColor.controlBackgroundColor) { [weak self] in self?.reloadHistoryWindow() }
            ref.frame = NSRect(x: W - 126, y: 9, width: 114, height: 28)
            p.contentView?.addSubview(ref)
            let sv = NSScrollView(frame: NSRect(x: 12, y: 46, width: W - 24, height: H - 82))
            sv.hasVerticalScroller = true
            sv.autohidesScrollers = true
            sv.borderType = .noBorder
            sv.drawsBackground = false
            let doc = FlippedView(frame: NSRect(x: 0, y: 0, width: W - 24, height: H - 82))
            doc.wantsLayer = true
            sv.documentView = doc
            p.contentView?.addSubview(sv)
            let st = NSTextField(labelWithString: "")
            st.font = NSFont.systemFont(ofSize: 10.5)
            st.textColor = .secondaryLabelColor
            st.frame = NSRect(x: 14, y: H - 24, width: W - 28, height: 16)
            p.contentView?.addSubview(st)
            historyScroll = sv
            historyList = doc
            historyStatus = st
            historyWindow = p
        }
        historyWindow?.orderFrontRegardless()
        historyWindow?.makeKeyAndOrderFront(nil)
        reloadHistoryWindow()
    }

    func reloadHistoryWindow() {
        historyStatus?.stringValue = "Cargando conversaciones…"
        Task {
            let j = await BackendClient.getJSON("/conversations")
            let items = (j?["items"] as? [[String: Any]]) ?? []
            DispatchQueue.main.async { [weak self] in
                self?.historyConversations = items
                self?.renderHistory()
            }
        }
    }

    @objc func historySearchChanged() { renderHistory() }

    func renderHistory() {
        guard let doc = historyList, let sv = historyScroll else { return }
        doc.subviews.forEach { $0.removeFromSuperview() }
        let q = (historySearch?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let W = sv.contentSize.width
        let items = historyConversations.filter { c in
            if q.isEmpty { return true }
            let hay = ((c["title"] as? String) ?? "") + " " + ((c["preview"] as? String) ?? "")
            return hay.lowercased().contains(q)
        }
        let df = DateFormatter(); df.dateFormat = "d MMM, HH:mm"
        var y: CGFloat = 6
        if items.isEmpty {
            let l = auxLabel(q.isEmpty ? "Todavía no hay conversaciones guardadas.\nCuando hables con Nebu se guardarán aquí para poder abrirlas y continuar donde quedaste." : "Sin resultados para esa búsqueda.", font: NSFont.systemFont(ofSize: 12.5), color: .secondaryLabelColor)
            l.frame = NSRect(x: 14, y: y + 10, width: W - 28, height: 44)
            doc.addSubview(l)
            y += 66
        } else {
            for c in items {
                let id = (c["id"] as? String) ?? ""
                let title = (c["title"] as? String) ?? "Conversación"
                let preview = (c["preview"] as? String) ?? ""
                let count = (c["count"] as? NSNumber)?.intValue ?? 0
                let upd = (c["updated"] as? NSNumber)?.doubleValue ?? 0
                let isCurrent = (c["current"] as? Bool) ?? false
                let cardW = W - 12
                let textW = cardW - 184
                let hT = max(18, textHeight(title, font: NSFont.systemFont(ofSize: 12.8, weight: .semibold), width: textW))
                let hP = preview.isEmpty ? 0 : max(16, textHeight(preview, font: NSFont.systemFont(ofSize: 11.2), width: textW))
                let cardH = 10 + hT + 4 + (hP > 0 ? hP + 4 : 0) + 16 + 8
                let card = FlippedView(frame: NSRect(x: 6, y: y, width: cardW, height: cardH))
                card.wantsLayer = true
                card.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(isCurrent ? 0.075 : 0.045).cgColor
                card.layer?.cornerRadius = 10
                card.layer?.borderWidth = 1
                card.layer?.borderColor = (isCurrent ? NSColor.controlAccentColor.withAlphaComponent(0.45) : NSColor.separatorColor.withAlphaComponent(0.30)).cgColor
                doc.addSubview(card)
                let tl = auxLabel((isCurrent ? "● " : "") + title, font: NSFont.systemFont(ofSize: 12.8, weight: .semibold))
                tl.frame = NSRect(x: 12, y: 8, width: textW, height: hT)
                card.addSubview(tl)
                var cursorY = 8 + hT + 2
                if hP > 0 {
                    let pl = auxLabel(preview, font: NSFont.systemFont(ofSize: 11.2), color: .secondaryLabelColor)
                    pl.maximumNumberOfLines = 2
                    pl.lineBreakMode = .byTruncatingTail
                    pl.frame = NSRect(x: 12, y: cursorY, width: textW, height: hP)
                    card.addSubview(pl)
                    cursorY += hP + 2
                }
                let metaStr = "\(df.string(from: Date(timeIntervalSince1970: upd / 1000))) · \(count) mensaje\(count == 1 ? "" : "s")"
                let ml = auxLabel(metaStr, font: NSFont.systemFont(ofSize: 10), color: .tertiaryLabelColor)
                ml.frame = NSRect(x: 12, y: cardH - 16, width: 200, height: 12)
                card.addSubview(ml)
                let by = max(8, (cardH - 26) / 2)
                let open = ActionButton(title: "Abrir", fontSize: 11, fg: .white, bg: NSColor.controlAccentColor) { [weak self] in self?.openConversation(id) }
                open.frame = NSRect(x: cardW - 160, y: by, width: 70, height: 26)
                card.addSubview(open)
                let del = ActionButton(title: "Borrar", fontSize: 11, fg: .labelColor, bg: NSColor.controlBackgroundColor) { [weak self] in self?.deleteConversation(id) }
                del.frame = NSRect(x: cardW - 82, y: by, width: 70, height: 26)
                card.addSubview(del)
                y += cardH + 10
            }
        }
        historyStatus?.stringValue = "\(items.count) conversación\(items.count == 1 ? "" : "es") · se abren para seguir hablando con su contexto"
        doc.frame = NSRect(x: 0, y: 0, width: W, height: max(y + 8, sv.contentSize.height))
    }

    func openConversation(_ id: String) {
        Task {
            do {
                let j = try await BackendClient.postJSON("/conversations/load", ["id": id], timeout: 10)
                let msgs = (j["messages"] as? [[String: Any]]) ?? []
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    self.messages = msgs.compactMap { m in
                        let c = (m["content"] as? String) ?? ""
                        if c.isEmpty { return nil }
                        let r = (m["role"] as? String) ?? "assistant"
                        return (c, r == "user" ? "user" : "done")
                    }
                    self.planSteps = []; self.planStatus = ""; self.planPaused = false; self.planInterrupted = false
                    self.lastLine = self.messages.last(where: { $0.kind == "done" })?.text ?? "Nebu · en espera"
                    self.dotKind = "idle"
                    self.transientStatus = nil
                    self.historyWindow?.orderOut(nil)
                    if !self.isExpanded { self.setExpanded(true) }
                    self.window.orderFrontRegardless()
                    self.flashStatus("Conversación cargada ✓", seconds: 3.0)
                    self.refreshUI()
                }
            } catch {
                DispatchQueue.main.async { [weak self] in self?.historyStatus?.stringValue = "No se pudo abrir: \(error.localizedDescription)" }
            }
        }
    }

    func deleteConversation(_ id: String) {
        Task {
            _ = try? await BackendClient.postJSON("/conversations/delete", ["id": id])
            reloadHistoryWindow()
        }
    }

    // ---- Avisos accionables (notificaciones con botones) ----

    func showNotice(id: String, title: String, body: String, actions: [[String: String]], timeoutMs: Double) {
        noticeHideWork?.cancel(); noticeHideWork = nil
        noticePanel?.orderOut(nil)
        noticeID = id
        let W: CGFloat = 390, H: CGFloat = 132
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: W, height: H), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isReleasedWhenClosed = false
        p.title = "Nebu aviso"
        let root = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))
        root.wantsLayer = true
        p.contentView = root
        let vis = makeClearGlass(corner: 22)
        vis.tintColor = NSColor(calibratedWhite: 0.0, alpha: 0.10)
        vis.frame = root.bounds
        vis.autoresizingMask = [.width, .height]
        root.addSubview(vis)
        let tl = NSTextField(labelWithString: title)
        tl.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        tl.textColor = .white
        tl.frame = NSRect(x: 16, y: H - 30, width: W - 32, height: 18)
        root.addSubview(tl)
        let bl = NSTextField(wrappingLabelWithString: body)
        bl.font = NSFont.systemFont(ofSize: 11.3)
        bl.textColor = NSColor.white.withAlphaComponent(0.88)
        bl.maximumNumberOfLines = 3
        bl.lineBreakMode = .byTruncatingTail
        bl.frame = NSRect(x: 16, y: 48, width: W - 32, height: 50)
        root.addSubview(bl)
        var bx: CGFloat = 16
        let acts = actions.isEmpty ? [["id": "ok", "label": "Ok"]] : Array(actions.prefix(2))
        for (i, act) in acts.enumerated() {
            let aid = act["id"] ?? "ok"
            let label = act["label"] ?? "Ok"
            let bw = max(88, min(190, CGFloat(label.count) * 7.2 + 26))
            let b = ActionButton(title: label, fontSize: 11, fg: .white, bg: i == 0 ? NSColor.controlAccentColor : NSColor(white: 1, alpha: 0.13)) { [weak self] in self?.noticeChosen(aid) }
            b.frame = NSRect(x: bx, y: 12, width: bw, height: 26)
            root.addSubview(b)
            bx += bw + 8
        }
        if let vf = (NSScreen.main?.visibleFrame ?? NSScreen.main?.frame) {
            p.setFrameOrigin(NSPoint(x: vf.maxX - W - 16, y: vf.maxY - H - 12))
        }
        p.orderFrontRegardless()
        noticePanel = p
        let work = DispatchWorkItem { [weak self, weak p] in
            guard let self = self, self.noticeID == id else { return }
            p?.orderOut(nil)
        }
        noticeHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(1.5, timeoutMs / 1000.0), execute: work)
    }

    func noticeChosen(_ action: String) {
        let id = noticeID
        noticeHideWork?.cancel(); noticeHideWork = nil
        noticePanel?.orderOut(nil)
        guard !id.isEmpty else { return }
        Task { _ = try? await BackendClient.postJSON("/notice/action", ["id": id, "action": action]) }
    }

    @objc func openTelegramSetup() {
        let cfg = NebuConfig.load()
        let alert = NSAlert()
        alert.messageText = "Conectar Telegram"
        alert.informativeText = "Crea un bot con @BotFather y pega aquí su token. Si dejas el chat id vacío, el primer mensaje que le envíes al bot vinculará tu chat. Luego podrás hablarle a Nebu desde el móvil."
        alert.addButton(withTitle: "Guardar")
        alert.addButton(withTitle: "Cancelar")
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 380, height: 82))
        let tf = NSTextField(frame: NSRect(x: 0, y: 48, width: 380, height: 24))
        tf.placeholderString = "Token del bot (123456:ABC…)"
        tf.stringValue = (cfg["telegramToken"] as? String) ?? ""
        let cf = NSTextField(frame: NSRect(x: 0, y: 8, width: 380, height: 24))
        cf.placeholderString = "Chat id (opcional)"
        cf.stringValue = (cfg["telegramChatId"] as? String) ?? ""
        accessory.addSubview(tf)
        accessory.addSubview(cf)
        alert.accessoryView = accessory
        alert.window.initialFirstResponder = tf
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let token = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let chat = cf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            let r = await BackendClient.setConfig(["telegramToken": token, "telegramChatId": chat])
            DispatchQueue.main.async { [weak self] in
                self?.flashStatus((r?["ok"] as? Bool == true) ? "Telegram guardado · escribe a tu bot para probar" : "No se pudo guardar Telegram", seconds: 3.5)
                self?.refreshControlCenter()
            }
        }
    }

    // ---- Guía rápida ----

    @objc func openGuideWindow() {
        if guideWindow == nil {
            let W: CGFloat = 520, H: CGFloat = 560
            let p = makeAuxWindow("Guía rápida · Nebu", W, H)
            let sv = NSScrollView(frame: NSRect(x: 12, y: 12, width: W - 24, height: H - 24))
            sv.hasVerticalScroller = true
            sv.autohidesScrollers = true
            sv.borderType = .noBorder
            let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: W - 30, height: H - 24))
            tv.isEditable = false
            tv.drawsBackground = false
            tv.textColor = .labelColor
            tv.font = NSFont.systemFont(ofSize: 12.5)
            tv.textContainerInset = NSSize(width: 10, height: 10)
            tv.string = """
            Nebu — guía rápida

            HABLAR Y ESCRIBIR
            • Mantén ⌥T (o pulsa el micrófono) para dictar; Whisper local transcribe sin internet.
            • Escribe en el panel y pulsa Enter. Arrastra archivos o pega capturas (⌘V) para adjuntarlos.
            • ⌥S: Mira mi pantalla · ⌥W: Hablar de esta ventana.
            • ⌥N: mostrar/ocultar Nebu · ⌥P: pausar/reanudar · doble Esc: detener.

            MODOS
            • ⚡ Modo turbo: respuestas rápidas sin herramientas ni capturas. Se activa con el botón ⚡, en el Centro de control o diciendo «modo turbo» / «modo trabajar».
            • Modo solo lectura: observa, explica y anota sin actuar (Centro de control).

            ATAJOS DIRECTOS (sin esperar al modelo)
            • «abre mi carpeta de descargas» · «abre ChatGPT» · «¿qué hora es?»
            • «pregúntale a ChatGPT …» · «resume mi correo»
            • «sube/baja el volumen», «silencia», «pon/pausa la música», «siguiente canción»
            • «¿qué tengo hoy en el calendario?», «mis recordatorios»
            • «resume / traduce / guarda en notas el portapapeles»

            MEMORIA Y RUTINAS
            • Nebu guarda preferencias automáticamente y resume conversaciones; puedes editar, agrupar y borrar recuerdos en Memoria.
            • «todos los días a las 9 …» programa una rutina con notificación nativa.
            • Pide «graba una rutina» para guardar una secuencia de acciones y repetirla desde Rutinas.

            PRIVACIDAD
            • OpenCode y Nebu están protegidos: Nebu nunca hace clic ni escribe ahí.
            • Pide confirmación antes de enviar mensajes, correos, pagos o borrar datos.
            • Autodiagnóstico: ./scripts/self-test.sh o Centro de control → Salud de Nebu.
            """
            sv.documentView = tv
            p.contentView?.addSubview(sv)
            guideWindow = p
        }
        guideWindow?.orderFrontRegardless()
        guideWindow?.makeKeyAndOrderFront(nil)
    }

    // ---- Memoria ----
    @objc func openMemoryWindow() {
        if memoryWindow == nil {
            let W: CGFloat = 680, H: CGFloat = 590
            let p = makeAuxWindow("Memoria de Nebu", W, H)
            let f = NSTextField(frame: NSRect(x: 12, y: 10, width: W - 336, height: 26))
            f.placeholderString = "Nuevo recuerdo… (ej. Mi proyecto se llama X)"
            p.contentView?.addSubview(f)
            memoryField = f
            let add = ActionButton(title: "Añadir", fontSize: 11.5, fg: .white, bg: NSColor.controlAccentColor) { [weak self] in self?.memoryAddTapped() }
            add.frame = NSRect(x: W - 316, y: 9, width: 70, height: 28)
            p.contentView?.addSubview(add)
            let dedupe = ActionButton(title: "Limpiar duplicados", fontSize: 11.5, fg: .labelColor, bg: NSColor.controlBackgroundColor) { [weak self] in self?.memoryDedupeTapped() }
            dedupe.frame = NSRect(x: W - 238, y: 9, width: 138, height: 28)
            p.contentView?.addSubview(dedupe)
            let ref = ActionButton(title: "Refrescar", fontSize: 11.5, fg: .labelColor, bg: NSColor.controlBackgroundColor) { [weak self] in self?.reloadMemoryWindow() }
            ref.frame = NSRect(x: W - 92, y: 9, width: 80, height: 28)
            p.contentView?.addSubview(ref)
            let sv = NSScrollView(frame: NSRect(x: 12, y: 48, width: W - 24, height: H - 84))
            sv.hasVerticalScroller = true
            sv.autohidesScrollers = true
            sv.borderType = .noBorder
            sv.drawsBackground = false
            let doc = FlippedView(frame: NSRect(x: 0, y: 0, width: W - 24, height: H - 84))
            doc.wantsLayer = true
            sv.documentView = doc
            p.contentView?.addSubview(sv)
            memoryScroll = sv
            memoryList = doc
            let hint = NSTextField(labelWithString: "")
            hint.font = NSFont.systemFont(ofSize: 10.5)
            hint.textColor = .secondaryLabelColor
            hint.frame = NSRect(x: 14, y: H - 24, width: W - 28, height: 16)
            p.contentView?.addSubview(hint)
            memoryStatus = hint
            memoryWindow = p
        }
        memoryWindow?.orderFrontRegardless()
        memoryWindow?.makeKeyAndOrderFront(nil)
        reloadMemoryWindow()
    }

    func reloadMemoryWindow() {
        Task {
            let mj = await BackendClient.getJSON("/memory")
            let sj = await BackendClient.getJSON("/summaries")
            let gj = await BackendClient.getJSON("/memory/graph")
            let items = (mj?["items"] as? [[String: Any]]) ?? []
            let sums = (sj?["items"] as? [[String: Any]]) ?? []
            let conflicts = (mj?["conflicts"] as? [[String: Any]]) ?? []
            let gnodes = (gj?["nodes"] as? [[String: Any]]) ?? []
            let gedges = (gj?["edges"] as? [[String: Any]]) ?? []
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.memoryItemsCache = items
                self.memorySummariesCache = sums
                self.memoryConflictsCache = conflicts
                self.memoryGraphNodes = gnodes
                self.memoryGraphEdges = gedges
                self.memoryStatus?.stringValue = "\(items.count) recuerdo\(items.count == 1 ? "" : "s") · \(sums.count) resumen\(sums.count == 1 ? "" : "es") · \(gedges.count) conexiones\(conflicts.isEmpty ? "" : " · ⚠ \(conflicts.count) posible\(conflicts.count == 1 ? "" : "s") contradicción\(conflicts.count == 1 ? "" : "es")") · se guardan entre conversaciones"
                self.renderMemoryItems(items, sums, conflicts, gnodes, gedges)
            }
        }
    }

    func memoryCategoryInfo(_ raw: String) -> (title: String, color: NSColor, order: Int) {
        switch raw {
        case "preferencia": return ("Preferencias", NSColor.systemBlue, 0)
        case "proyecto": return ("Proyectos", NSColor.systemPurple, 1)
        case "persona": return ("Personas", NSColor.systemOrange, 2)
        case "rutina": return ("Rutinas", NSColor.systemGreen, 3)
        case "instalado": return ("Instalado", NSColor.systemTeal, 4)
        default: return ("Otros", .secondaryLabelColor, 5)
        }
    }

    func memorySourceLabel(_ src: String) -> String {
        switch src {
        case "auto": return "automático"
        case "tool": return "Nebu"
        case "resumen": return "resumen de conversación"
        case "manual": return "manual"
        default: return src
        }
    }

    func renderMemoryItems(_ items: [[String: Any]], _ summaries: [[String: Any]], _ conflicts: [[String: Any]] = [], _ graphNodes: [[String: Any]] = [], _ graphEdges: [[String: Any]] = []) {
        guard let doc = memoryList, let sv = memoryScroll else { return }
        doc.subviews.forEach { $0.removeFromSuperview() }
        let W = sv.contentSize.width
        let df = DateFormatter(); df.dateFormat = "d MMM, HH:mm"
        var y: CGFloat = 6
        if items.isEmpty && summaries.isEmpty {
            let l = auxLabel("Nebu todavía no tiene recuerdos guardados.\nAñade uno arriba o simplemente charla con Nebu: las preferencias, proyectos y personas importantes se guardarán solos.", font: NSFont.systemFont(ofSize: 12.5), color: .secondaryLabelColor)
            l.frame = NSRect(x: 14, y: y + 12, width: W - 28, height: 48)
            doc.addSubview(l)
            y += 76
        }
        if !conflicts.isEmpty {
            let head = auxLabel("⚠ Posibles contradicciones · \(conflicts.count)", font: NSFont.systemFont(ofSize: 12.3, weight: .semibold), color: .systemOrange)
            head.frame = NSRect(x: 10, y: y + 2, width: W - 20, height: 18)
            doc.addSubview(head)
            y += 24
            for c in conflicts.prefix(5) {
                let a = ((c["a"] as? [String: Any])?["text"] as? String) ?? ""
                let b = ((c["b"] as? [String: Any])?["text"] as? String) ?? ""
                let t = "«\(a.prefix(75))»\nvs «\(b.prefix(75))»"
                let h = max(32, textHeight(t, font: NSFont.systemFont(ofSize: 11.2), width: W - 44))
                let card = FlippedView(frame: NSRect(x: 6, y: y, width: W - 12, height: h + 12))
                card.wantsLayer = true
                card.layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.10).cgColor
                card.layer?.cornerRadius = 8
                card.layer?.borderWidth = 1
                card.layer?.borderColor = NSColor.systemOrange.withAlphaComponent(0.35).cgColor
                doc.addSubview(card)
                let l = auxLabel(t, font: NSFont.systemFont(ofSize: 11.2))
                l.frame = NSRect(x: 10, y: 5, width: W - 44, height: h)
                card.addSubview(l)
                y += h + 18
            }
            y += 4
        }
        // Agrupar por categoría
        var groups: [String: [[String: Any]]] = [:]
        for it in items {
            let cat = memoryCategoryInfo((it["category"] as? String) ?? "otro").title
            groups[cat, default: []].append(it)
        }
        let ordered = ["Preferencias", "Proyectos", "Personas", "Rutinas", "Instalado", "Otros"]
        for catTitle in ordered {
            guard let list = groups[catTitle], !list.isEmpty else { continue }
            let info = memoryCategoryInfo(list.first.map { ($0["category"] as? String) ?? "otro" } ?? "otro")
            let dot = NSView(frame: NSRect(x: 10, y: y + 5, width: 8, height: 8))
            dot.wantsLayer = true
            dot.layer?.backgroundColor = info.color.cgColor
            dot.layer?.cornerRadius = 4
            doc.addSubview(dot)
            let head = auxLabel("\(catTitle)  ·  \(list.count)", font: NSFont.systemFont(ofSize: 12.5, weight: .semibold), color: .labelColor)
            head.frame = NSRect(x: 24, y: y, width: W - 40, height: 18)
            doc.addSubview(head)
            y += 24
            for it in list {
                let id = (it["id"] as? String) ?? ""
                let text = (it["text"] as? String) ?? ""
                let src = (it["source"] as? String) ?? ((it["auto"] as? Bool == true) ? "auto" : "manual")
                let upd = (it["updated"] as? NSNumber)?.doubleValue ?? (it["created"] as? NSNumber)?.doubleValue ?? 0
                var metaParts = [memorySourceLabel(src)]
                if let st = it["sourceText"] as? String, !st.isEmpty, src == "resumen" { metaParts.append("de «\(st.prefix(42))»") }
                if upd > 0 { metaParts.append(df.string(from: Date(timeIntervalSince1970: upd / 1000))) }
                let metaTxt = metaParts.joined(separator: " · ")
                let cardW = W - 12
                let textW = cardW - 178
                let hText = max(18, textHeight(text, font: NSFont.systemFont(ofSize: 12.5), width: textW))
                let cardH = hText + 34
                let card = FlippedView(frame: NSRect(x: 6, y: y, width: cardW, height: cardH))
                card.wantsLayer = true
                card.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
                card.layer?.cornerRadius = 9
                card.layer?.borderWidth = 1
                card.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.30).cgColor
                doc.addSubview(card)
                let l = auxLabel(text, font: NSFont.systemFont(ofSize: 12.5))
                l.frame = NSRect(x: 12, y: 8, width: textW, height: hText)
                card.addSubview(l)
                let meta = auxLabel(metaTxt, font: NSFont.systemFont(ofSize: 10.2), color: .secondaryLabelColor)
                meta.frame = NSRect(x: 12, y: 8 + hText + 1, width: textW, height: 14)
                card.addSubview(meta)
                let by = max(8, (cardH - 24) / 2)
                let edit = ActionButton(title: "Editar", fontSize: 11, fg: .labelColor, bg: NSColor.controlBackgroundColor) { [weak self] in self?.memoryEdit(id) }
                edit.frame = NSRect(x: cardW - 156, y: by, width: 66, height: 24)
                card.addSubview(edit)
                let del = ActionButton(title: "Borrar", fontSize: 11, fg: .white, bg: NSColor.systemRed.withAlphaComponent(0.72)) { [weak self] in self?.memoryDelete(id) }
                del.frame = NSRect(x: cardW - 82, y: by, width: 68, height: 24)
                card.addSubview(del)
                y += cardH + 8
            }
            y += 6
        }
        // Resúmenes automáticos de conversaciones
        if !summaries.isEmpty {
            let head = auxLabel("Resúmenes de conversaciones  ·  \(summaries.count)", font: NSFont.systemFont(ofSize: 12.5, weight: .semibold))
            head.frame = NSRect(x: 10, y: y + 2, width: W - 20, height: 18)
            doc.addSubview(head)
            y += 26
            for sm in summaries.prefix(20) {
                let sid = (sm["id"] as? String) ?? ""
                let title = (sm["title"] as? String) ?? "Conversación"
                let summary = (sm["summary"] as? String) ?? ""
                let ts = (sm["ts"] as? NSNumber)?.doubleValue ?? 0
                let cardW = W - 12
                let textW = cardW - 90
                let hT = max(17, textHeight(title, font: NSFont.systemFont(ofSize: 12.3, weight: .semibold), width: textW))
                let hS = max(16, textHeight(summary, font: NSFont.systemFont(ofSize: 11.5), width: textW))
                let cardH = hT + hS + 28
                let card = FlippedView(frame: NSRect(x: 6, y: y, width: cardW, height: cardH))
                card.wantsLayer = true
                card.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.035).cgColor
                card.layer?.cornerRadius = 9
                card.layer?.borderWidth = 1
                card.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.25).cgColor
                doc.addSubview(card)
                let tl = auxLabel(title, font: NSFont.systemFont(ofSize: 12.3, weight: .semibold))
                tl.frame = NSRect(x: 12, y: 7, width: textW, height: hT)
                card.addSubview(tl)
                let sl = auxLabel(summary, font: NSFont.systemFont(ofSize: 11.5), color: .secondaryLabelColor)
                sl.frame = NSRect(x: 12, y: 7 + hT, width: textW, height: hS)
                card.addSubview(sl)
                let dtStr = ts > 0 ? df.string(from: Date(timeIntervalSince1970: ts / 1000)) : ""
                let meta = auxLabel(dtStr, font: NSFont.systemFont(ofSize: 10), color: .tertiaryLabelColor)
                meta.frame = NSRect(x: 12, y: cardH - 17, width: 180, height: 12)
                card.addSubview(meta)
                let del = ActionButton(title: "Borrar", fontSize: 10.5, fg: .secondaryLabelColor, bg: NSColor.clear) { [weak self] in self?.summaryDelete(sid) }
                del.frame = NSRect(x: cardW - 68, y: 6, width: 58, height: 22)
                card.addSubview(del)
                y += cardH + 8
            }
        }
        // Grafo de relaciones (nodos + aristas)
        if !graphNodes.isEmpty {
            let head = auxLabel("Grafo de relaciones  ·  \(graphNodes.count) nodos · \(graphEdges.count) conexiones", font: NSFont.systemFont(ofSize: 12.5, weight: .semibold))
            head.frame = NSRect(x: 10, y: y + 4, width: W - 20, height: 18)
            doc.addSubview(head)
            y += 28
            let gv = MemoryGraphView(frame: NSRect(x: 6, y: y, width: W - 12, height: 236))
            gv.nodes = graphNodes
            gv.edges = graphEdges
            doc.addSubview(gv)
            y += 244
        }
        doc.frame = NSRect(x: 0, y: 0, width: W, height: max(y + 8, sv.contentSize.height))
    }

    func memoryAddTapped() {
        let t = (memoryField?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        memoryField?.stringValue = ""
        Task {
            _ = try? await BackendClient.postJSON("/memory", ["text": t, "source": "manual"])
            reloadMemoryWindow()
        }
    }

    func memoryDedupeTapped() {
        Task {
            if let r = try? await BackendClient.postJSON("/memory/dedupe", [:]),
               let removed = r["removed"] as? NSNumber {
                DispatchQueue.main.async { [weak self] in
                    self?.flashStatus("🧠 Duplicados eliminados: \(removed.intValue)", seconds: 3.0)
                    self?.reloadMemoryWindow()
                }
            }
        }
    }

    func memoryEdit(_ id: String) {
        guard let it = memoryItemsCache.first(where: { ($0["id"] as? String) == id }) else { return }
        let alert = NSAlert()
        alert.messageText = "Editar recuerdo"
        alert.informativeText = "Corrige el texto o cambia su categoría."
        alert.addButton(withTitle: "Guardar")
        alert.addButton(withTitle: "Cancelar")
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 80))
        let tf = NSTextField(frame: NSRect(x: 0, y: 48, width: 340, height: 24))
        tf.stringValue = (it["text"] as? String) ?? ""
        let pop = NSPopUpButton(frame: NSRect(x: 0, y: 8, width: 180, height: 26), pullsDown: false)
        let cats = ["preferencia", "proyecto", "persona", "rutina", "instalado", "otro"]
        let labels = ["Preferencia", "Proyecto", "Persona", "Rutina", "Instalado", "Otro"]
        pop.addItems(withTitles: labels)
        let curCat = (it["category"] as? String) ?? "otro"
        if let idx = cats.firstIndex(of: curCat) { pop.selectItem(at: idx) }
        accessory.addSubview(tf)
        accessory.addSubview(pop)
        alert.accessoryView = accessory
        alert.window.initialFirstResponder = tf
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let newText = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newText.isEmpty else { return }
        let cat = cats[max(0, min(cats.count - 1, pop.indexOfSelectedItem))]
        Task {
            _ = try? await BackendClient.postJSON("/memory/update", ["id": id, "text": newText, "category": cat])
            DispatchQueue.main.async { [weak self] in self?.reloadMemoryWindow() }
        }
    }

    func memoryDelete(_ id: String) {
        Task {
            _ = try? await BackendClient.postJSON("/memory/delete", ["id": id])
            reloadMemoryWindow()
        }
    }

    func summaryDelete(_ id: String) {
        Task {
            _ = try? await BackendClient.postJSON("/summaries/delete", ["id": id])
            reloadMemoryWindow()
        }
    }

    // ---- Rutinas: tareas recientes, grabaciones (macros) y programación horaria ----

    @objc func openRoutinesWindow() {
        if routinesWindow == nil {
            let W: CGFloat = 680, H: CGFloat = 540
            let p = makeAuxWindow("Rutinas · Nebu", W, H)
            let hint = NSTextField(labelWithString: "Repite tareas o grabaciones · programa recordatorios con notificación.")
            hint.font = NSFont.systemFont(ofSize: 10.8)
            hint.textColor = .secondaryLabelColor
            hint.frame = NSRect(x: 12, y: 12, width: W - 300, height: 16)
            p.contentView?.addSubview(hint)
            routinesHintLabel = hint
            let rec = ActionButton(title: "⏺ Grabar rutina", fontSize: 11.5, fg: .white, bg: NSColor.controlAccentColor) { [weak self] in
                guard let self = self else { return }
                if self.routineRecording {
                    self.promptStopRoutineRecording()
                } else {
                    self.startRoutineRecording()
                }
            }
            rec.frame = NSRect(x: W - 292, y: 7, width: 154, height: 26)
            p.contentView?.addSubview(rec)
            routinesRecordButton = rec
            let ref = ActionButton(title: "Refrescar", fontSize: 11.5, fg: .labelColor, bg: NSColor.controlBackgroundColor) { [weak self] in self?.reloadRoutinesWindow() }
            ref.frame = NSRect(x: W - 130, y: 7, width: 118, height: 26)
            p.contentView?.addSubview(ref)
            let sv = NSScrollView(frame: NSRect(x: 12, y: 42, width: W - 24, height: H - 56))
            sv.hasVerticalScroller = true
            sv.autohidesScrollers = true
            sv.borderType = .bezelBorder
            let doc = FlippedView(frame: NSRect(x: 0, y: 0, width: W - 24, height: H - 56))
            doc.wantsLayer = true
            sv.documentView = doc
            p.contentView?.addSubview(sv)
            routinesScroll = sv
            routinesList = doc
            routinesWindow = p
        }
        updateRoutinesRecordButton()
        reloadRoutinesWindow()
        routinesWindow?.orderFrontRegardless()
        routinesWindow?.makeKeyAndOrderFront(nil)
    }

    func updateRoutinesRecordButton() {
        guard let b = routinesRecordButton else { return }
        b.title = routineRecording ? "⏹ Detener y guardar" : "⏺ Grabar rutina"
        b.layer?.backgroundColor = (routineRecording ? NSColor.systemRed : NSColor.controlAccentColor).cgColor
    }

    func reloadRoutinesWindow() {
        updateRoutinesRecordButton()
        Task {
            let j = await BackendClient.getJSON("/routines")
            let items = (j?["items"] as? [[String: Any]]) ?? []
            DispatchQueue.main.async { [weak self] in self?.renderRoutines(items) }
        }
    }

    func refreshRoutineRecordingState() {
        Task {
            guard let j = await BackendClient.getJSON("/routines/status"), let rec = j["recording"] as? Bool else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.routineRecording != rec else { return }
                self.routineRecording = rec
                self.updateRoutinesRecordButton()
                self.refreshUI()
            }
        }
    }

    func startRoutineRecording() {
        Task {
            do {
                _ = try await BackendClient.postJSON("/routines/record/start", [:])
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    self.routineRecording = true
                    self.routinesWindow?.orderOut(nil)
                    self.flashStatus("⏺ Grabando rutina… haz la tarea y luego Detener", seconds: 4.0)
                    self.updateRoutinesRecordButton()
                    self.refreshUI()
                }
            } catch {
                DispatchQueue.main.async { [weak self] in self?.flashStatus("No se pudo iniciar la grabación: \(error.localizedDescription)", seconds: 3.5) }
            }
        }
    }

    func askTextAlert(title: String, message: String, defaultValue: String, okTitle: String = "Guardar", cancelTitle: String = "Cancelar") -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: okTitle)
        alert.addButton(withTitle: cancelTitle)
        let tf = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        tf.stringValue = defaultValue
        alert.accessoryView = tf
        alert.window.initialFirstResponder = tf
        let r = alert.runModal()
        if r == .alertFirstButtonReturn { return tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
        return nil
    }

    func promptStopRoutineRecording() {
        let now = Date()
        let df = DateFormatter(); df.dateFormat = "HH:mm"
        let def = "Rutina \(df.string(from: now))"
        guard let name = askTextAlert(title: "Guardar rutina grabada", message: "Ponle un nombre para reconocerla en Rutinas. Se guardarán los clics, teclas, scroll y aperturas que hizo Nebu.", defaultValue: def, okTitle: "Guardar rutina", cancelTitle: "Seguir grabando") else { return }
        stopRoutineRecording(name: name)
    }

    func stopRoutineRecording(name: String) {
        Task {
            do {
                let j = try await BackendClient.postJSON("/routines/record/stop", ["name": name], timeout: 12)
                let item = j["item"] as? [String: Any]
                let title = (item?["title"] as? String) ?? (name.isEmpty ? "Rutina" : name)
                let n = (item?["steps"] as? [Any])?.count ?? 0
                DispatchQueue.main.async { [weak self] in
                    self?.routineRecording = false
                    self?.flashStatus("⏺ Rutina grabada: \(title) (\(n) pasos)", seconds: 4.0)
                    self?.updateRoutinesRecordButton()
                    self?.refreshUI()
                    self?.reloadRoutinesWindow()
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    self?.routineRecording = false
                    self?.flashStatus("⏺ " + error.localizedDescription, seconds: 4.0)
                    self?.updateRoutinesRecordButton()
                    self?.refreshUI()
                }
            }
        }
    }

    @objc func menuStartRecording() { startRoutineRecording() }
    @objc func menuStopRecording() { promptStopRoutineRecording() }

    func renderRoutines(_ items: [[String: Any]]) {
        guard let doc = routinesList, let sv = routinesScroll else { return }
        doc.subviews.forEach { $0.removeFromSuperview() }
        let W = sv.contentSize.width
        let font = NSFont.systemFont(ofSize: 12.5)
        var y: CGFloat = 8
        if items.isEmpty {
            let l = auxLabel("Aún no hay rutinas. Cuando Nebu termine una tarea aparecerá aquí para repetirla; también puedes grabar una secuencia de acciones con ⏺ Grabar rutina.", font: font, color: .secondaryLabelColor)
            l.frame = NSRect(x: 10, y: y, width: W - 20, height: 44)
            doc.addSubview(l)
            y += 54
        }
        for it in items {
            let id = (it["id"] as? String) ?? ""
            let text = (it["text"] as? String) ?? ""
            let isMacro = (it["kind"] as? String) == "macro"
            let runs = (it["runs"] as? NSNumber)?.intValue ?? 1
            let stepsN = (it["steps"] as? [Any])?.count ?? 0
            let sch = it["schedule"] as? [String: Any]
            let schLabel = (it["schedule_label"] as? String) ?? ""
            let macroName = (it["name"] as? String) ?? (it["title"] as? String) ?? "Rutina grabada"
            let titleText: String
            if isMacro { titleText = "⏺ " + macroName }
            else if runs > 1 { titleText = "\(text)  (×\(runs))" }
            else { titleText = text }
            var metaParts: [String] = []
            if isMacro { metaParts.append("Grabación · \(stepsN) pasos") }
            if !schLabel.isEmpty {
                if (sch?["enabled"] as? Bool) == false { metaParts.append("⏸ programada pausada") }
                else { metaParts.append(schLabel) }
            }
            let meta = metaParts.joined(separator: "  ·  ")
            let textW = W - 326
            let hTitle = max(18, textHeight(titleText, font: font, width: textW))
            let hMeta: CGFloat = meta.isEmpty ? 0 : 15
            let h = max(30, hTitle + hMeta)
            let l = auxLabel(titleText, font: font)
            l.frame = NSRect(x: 10, y: y, width: textW, height: hTitle)
            doc.addSubview(l)
            if !meta.isEmpty {
                let ml = auxLabel(meta, font: NSFont.systemFont(ofSize: 10.5), color: .secondaryLabelColor)
                ml.frame = NSRect(x: 10, y: y + hTitle, width: textW, height: 14)
                doc.addSubview(ml)
            }
            let by = y + max(0, (h - 24) / 2)
            let rep = ActionButton(title: "▶ Repetir", fontSize: 11, fg: .white, bg: NSColor.controlAccentColor) { [weak self] in self?.runRoutineItem(it) }
            rep.frame = NSRect(x: W - 140, y: by, width: 70, height: 24)
            doc.addSubview(rep)
            let schedTitle: String
            if sch != nil { schedTitle = "Cambiar hora" } else { schedTitle = "⏰ Programar" }
            let sched = ActionButton(title: schedTitle, fontSize: 11, fg: .labelColor, bg: NSColor.controlBackgroundColor) { [weak self] in self?.scheduleRoutineInteractive(it) }
            sched.frame = NSRect(x: W - 242, y: by, width: 96, height: 24)
            doc.addSubview(sched)
            if sch != nil {
                let rem = ActionButton(title: "Quitar hora", fontSize: 10.5, fg: .labelColor, bg: NSColor.controlBackgroundColor) { [weak self] in self?.unscheduleRoutine(id) }
                rem.frame = NSRect(x: W - 316, y: by, width: 68, height: 24)
                doc.addSubview(rem)
            }
            let del = ActionButton(title: "Borrar", fontSize: 11, fg: .labelColor, bg: NSColor.controlBackgroundColor) { [weak self] in self?.deleteRoutine(id) }
            del.frame = NSRect(x: W - 62, y: by, width: 54, height: 24)
            doc.addSubview(del)
            y += h + 12
        }
        doc.frame = NSRect(x: 0, y: 0, width: W, height: max(y + 8, sv.contentSize.height))
    }

    func runRoutineItem(_ it: [String: Any]) {
        routinesWindow?.orderOut(nil)
        let id = (it["id"] as? String) ?? ""
        let isMacro = (it["kind"] as? String) == "macro"
        let text = (it["text"] as? String) ?? ""
        if isMacro {
            if !isExpanded { setExpanded(true) }
            window.orderFrontRegardless()
            agentBusy = true
            restorePanelAlpha()
            FXOverlay.shared.beginActivity()
            transientStatus = "▶ Ejecutando rutina…"
            lastLine = "▶ Ejecutando rutina…"
            dotKind = "status"
            collapseTimer?.invalidate()
            refreshUI()
            Task {
                do {
                    _ = try await BackendClient.postJSON("/routines/run", ["id": id], timeout: 10)
                } catch {
                    DispatchQueue.main.async { [weak self] in
                        self?.agentBusy = false
                        self?.handleSay(text: "No pude ejecutar la rutina: \(error.localizedDescription)", kind: "error")
                    }
                }
            }
        } else {
            if !isExpanded { setExpanded(true) }
            handleUserInput(text, viaVoice: false)
            window.orderFrontRegardless()
        }
    }

    func scheduleRoutineInteractive(_ it: [String: Any]) {
        let id = (it["id"] as? String) ?? ""
        let sch = it["schedule"] as? [String: Any]
        let alert = NSAlert()
        alert.messageText = "Programar rutina"
        alert.informativeText = "Se ejecutará sola a esa hora con una notificación nativa. Hora local en formato 24 h (HH:MM) y días."
        alert.addButton(withTitle: "Programar")
        alert.addButton(withTitle: "Cancelar")
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 76))
        let tf = NSTextField(frame: NSRect(x: 0, y: 46, width: 300, height: 24))
        tf.stringValue = (sch?["time"] as? String) ?? "09:00"
        tf.placeholderString = "Hora HH:MM (ej. 09:00)"
        let pop = NSPopUpButton(frame: NSRect(x: 0, y: 8, width: 300, height: 26), pullsDown: false)
        pop.addItems(withTitles: ["Todos los días", "Lunes a viernes", "Fines de semana"])
        if let days = sch?["days"] as? [Int] {
            let key = days.sorted().map(String.init).joined(separator: ",")
            if key == "1,2,3,4,5" { pop.selectItem(at: 1) }
            else if key == "0,6" { pop.selectItem(at: 2) }
        }
        accessory.addSubview(tf)
        accessory.addSubview(pop)
        alert.accessoryView = accessory
        alert.window.initialFirstResponder = tf
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let time = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let days = ["daily", "weekdays", "weekends"][max(0, min(2, pop.indexOfSelectedItem))]
        Task {
            do {
                _ = try await BackendClient.postJSON("/routines/schedule", ["id": id, "time": time, "days": days])
                DispatchQueue.main.async { [weak self] in
                    self?.flashStatus("⏰ Rutina programada", seconds: 3.0)
                    self?.reloadRoutinesWindow()
                }
            } catch {
                DispatchQueue.main.async { [weak self] in self?.flashStatus("⏰ " + error.localizedDescription, seconds: 3.5) }
            }
        }
    }

    func unscheduleRoutine(_ id: String) {
        Task {
            _ = try? await BackendClient.postJSON("/routines/schedule", ["id": id, "clear": true])
            DispatchQueue.main.async { [weak self] in self?.reloadRoutinesWindow() }
        }
    }

    func deleteRoutine(_ id: String) {
        Task {
            _ = try? await BackendClient.postJSON("/routines/delete", ["id": id])
            reloadRoutinesWindow()
        }
    }

    // ---- Modo turbo / silencioso ----

    @objc func toggleTurbo() { setTurbo(!turboEnabled) }
    @objc func menuToggleTurbo() { setTurbo(!turboEnabled) }

    func setTurbo(_ on: Bool, persist: Bool = true) {
        turboEnabled = on
        if persist { Task { _ = await BackendClient.setConfig(["turbo": on]) } }
        applyTurboUI()
        flashStatus(on ? "⚡ Modo turbo activado · solo respuestas rápidas" : "Modo trabajar activado · herramientas y capturas disponibles", seconds: 3.0)
        refreshUI()
    }

    func applyTurboFromBackend(_ on: Bool) {
        turboEnabled = on
        applyTurboUI()
        refreshUI()
    }

    func applyTurboUI() {
        guard let b = turboButton else { return }
        let cfg = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        b.image = NSImage(systemSymbolName: turboEnabled ? "bolt.fill" : "bolt", accessibilityDescription: "Modo turbo")?.withSymbolConfiguration(cfg)
        if turboEnabled {
            b.contentTintColor = NSColor(srgbRed: 1.0, green: 0.80, blue: 0.22, alpha: 1)
            b.layer?.backgroundColor = NSColor(srgbRed: 1.0, green: 0.78, blue: 0.18, alpha: 0.20).cgColor
            b.layer?.cornerRadius = 14
            b.toolTip = "⚡ Modo turbo activado: solo respuestas rápidas sin herramientas ni capturas. Clic para trabajar en serio."
        } else {
            b.contentTintColor = NSColor.white.withAlphaComponent(0.55)
            b.layer?.backgroundColor = NSColor.clear.cgColor
            b.toolTip = "Activar modo turbo: solo respuestas rápidas (sin herramientas ni capturas)."
        }
        updateStatusItemUI()
    }

    // ---- Portapapeles inteligente ----

    @objc func openClipboardWindow() {
        if clipboardWindow == nil {
            let W: CGFloat = 680, H: CGFloat = 580
            let p = makeAuxWindow("Portapapeles · Nebu", W, H)
            let title = NSTextField(labelWithString: "Portapapeles inteligente")
            title.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
            title.frame = NSRect(x: 14, y: 12, width: 260, height: 20)
            p.contentView?.addSubview(title)
            let hint = NSTextField(labelWithString: "Historial de lo que copias · acciones rápidas sobre cada texto")
            hint.font = NSFont.systemFont(ofSize: 11)
            hint.textColor = .secondaryLabelColor
            hint.frame = NSRect(x: 14, y: 34, width: W - 250, height: 16)
            p.contentView?.addSubview(hint)
            let refresh = ActionButton(title: "Refrescar", fontSize: 11.5, fg: .labelColor, bg: NSColor.controlBackgroundColor) { [weak self] in self?.reloadClipboardWindow() }
            refresh.frame = NSRect(x: W - 216, y: 12, width: 96, height: 26)
            p.contentView?.addSubview(refresh)
            let clear = ActionButton(title: "Borrar todo", fontSize: 11.5, fg: .labelColor, bg: NSColor.controlBackgroundColor) { [weak self] in self?.clearClipboardHistory() }
            clear.frame = NSRect(x: W - 112, y: 12, width: 100, height: 26)
            p.contentView?.addSubview(clear)
            let sv = NSScrollView(frame: NSRect(x: 12, y: 56, width: W - 24, height: H - 88))
            sv.hasVerticalScroller = true
            sv.autohidesScrollers = true
            sv.borderType = .noBorder
            sv.drawsBackground = false
            let doc = FlippedView(frame: NSRect(x: 0, y: 0, width: W - 24, height: H - 88))
            doc.wantsLayer = true
            sv.documentView = doc
            p.contentView?.addSubview(sv)
            let st = NSTextField(labelWithString: "")
            st.font = NSFont.systemFont(ofSize: 10.5)
            st.textColor = .secondaryLabelColor
            st.frame = NSRect(x: 14, y: H - 26, width: W - 28, height: 16)
            p.contentView?.addSubview(st)
            clipboardScroll = sv
            clipboardList = doc
            clipboardStatus = st
            clipboardWindow = p
        }
        clipboardStatus?.stringValue = "Cargando…"
        clipboardWindow?.orderFrontRegardless()
        clipboardWindow?.makeKeyAndOrderFront(nil)
        reloadClipboardWindow()
    }

    func reloadClipboardWindow() {
        Task {
            let j = await BackendClient.getJSON("/clipboard")
            let items = (j?["items"] as? [[String: Any]]) ?? []
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.clipboardStatus?.stringValue = items.isEmpty ? "Sin textos todavía" : "\(items.count) texto\(items.count == 1 ? "" : "s") en el historial"
                self.renderClipboard(items)
            }
        }
    }

    func renderClipboard(_ items: [[String: Any]]) {
        guard let doc = clipboardList, let sv = clipboardScroll else { return }
        doc.subviews.forEach { $0.removeFromSuperview() }
        let W = sv.contentSize.width
        var y: CGFloat = 6
        if items.isEmpty {
            let l = auxLabel("Aún no hay textos en el portapapeles.\nCopia algo con ⌘C y aparecerá aquí para resumirlo, traducirlo o guardarlo en Notas.", font: NSFont.systemFont(ofSize: 12.5), color: .secondaryLabelColor)
            l.frame = NSRect(x: 14, y: y + 12, width: W - 28, height: 48)
            doc.addSubview(l)
            y += 72
        }
        let df = DateFormatter(); df.dateFormat = "HH:mm"
        for (idx, it) in items.enumerated() {
            let raw = (it["text"] as? String) ?? ""
            let ts = (it["ts"] as? NSNumber)?.doubleValue ?? 0
            let chars = (it["chars"] as? NSNumber)?.intValue ?? raw.count
            let cardW = W - 12
            let cardH: CGFloat = 128
            let card = FlippedView(frame: NSRect(x: 6, y: y, width: cardW, height: cardH))
            card.wantsLayer = true
            card.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.055).cgColor
            card.layer?.cornerRadius = 10
            card.layer?.borderWidth = 1
            card.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
            doc.addSubview(card)
            let meta = NSTextField(labelWithString: "\(df.string(from: Date(timeIntervalSince1970: ts / 1000))) · \(chars) caracteres")
            meta.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
            meta.textColor = .secondaryLabelColor
            meta.frame = NSRect(x: 12, y: 8, width: cardW - 24, height: 14)
            card.addSubview(meta)
            let preview = raw.count > 330 ? String(raw.prefix(330)) + "…" : raw
            let pv = auxLabel(preview, font: NSFont.systemFont(ofSize: 12.5))
            pv.maximumNumberOfLines = 3
            pv.lineBreakMode = .byTruncatingTail
            pv.frame = NSRect(x: 12, y: 26, width: cardW - 24, height: 56)
            card.addSubview(pv)
            let by: CGFloat = 92
            let copy = ActionButton(title: "Copiar", fontSize: 11, fg: .white, bg: NSColor.controlAccentColor) { [weak self] in self?.clipboardCopy(idx) }
            copy.frame = NSRect(x: 12, y: by, width: 68, height: 26)
            card.addSubview(copy)
            let sum = ActionButton(title: "Resumir", fontSize: 11, fg: .labelColor, bg: NSColor.controlBackgroundColor) { [weak self] in self?.clipboardRunAction("summarize", idx) }
            sum.frame = NSRect(x: 86, y: by, width: 76, height: 26)
            card.addSubview(sum)
            let tr = ActionButton(title: "Traducir", fontSize: 11, fg: .labelColor, bg: NSColor.controlBackgroundColor) { [weak self] in self?.clipboardRunAction("translate", idx) }
            tr.frame = NSRect(x: 168, y: by, width: 78, height: 26)
            card.addSubview(tr)
            let note = ActionButton(title: "Guardar en notas", fontSize: 11, fg: .labelColor, bg: NSColor.controlBackgroundColor) { [weak self] in self?.clipboardRunAction("save_note", idx) }
            note.frame = NSRect(x: 252, y: by, width: 124, height: 26)
            card.addSubview(note)
            let del = ActionButton(title: "Quitar", fontSize: 11, fg: .secondaryLabelColor, bg: NSColor.clear) { [weak self] in self?.clipboardDelete(idx) }
            del.frame = NSRect(x: cardW - 70, y: by, width: 58, height: 26)
            card.addSubview(del)
            y += cardH + 10
        }
        doc.frame = NSRect(x: 0, y: 0, width: W, height: max(y + 8, sv.contentSize.height))
    }

    func clipboardCopy(_ index: Int) {
        if clipboardWindow?.isKeyWindow == true { clipboardStatus?.stringValue = "Copiando…" }
        Task {
            do {
                _ = try await BackendClient.postJSON("/clipboard/copy", ["index": index])
                DispatchQueue.main.async { [weak self] in
                    self?.clipboardStatus?.stringValue = "Copiado al portapapeles ✓"
                    self?.flashStatus("📋 Copiado al portapapeles", seconds: 2.5)
                    self?.reloadClipboardWindow()
                }
            } catch {
                DispatchQueue.main.async { [weak self] in self?.clipboardStatus?.stringValue = "No se pudo copiar: \(error.localizedDescription)" }
            }
        }
    }

    func clipboardRunAction(_ action: String, _ index: Int) {
        let busyTxt = action == "summarize" ? "Resumiendo…" : (action == "translate" ? "Traduciendo…" : "Guardando en Notas…")
        clipboardStatus?.stringValue = busyTxt
        Task {
            do {
                let j = try await BackendClient.postJSON("/clipboard/action", ["action": action, "index": index], timeout: 35)
                let result = (j["result"] as? String) ?? "Listo."
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    self.clipboardWindow?.orderOut(nil)
                    if !self.isExpanded { self.setExpanded(true) }
                    self.window.orderFrontRegardless()
                    self.handleSay(text: result, kind: "done")
                }
            } catch {
                DispatchQueue.main.async { [weak self] in self?.clipboardStatus?.stringValue = "Error: \(error.localizedDescription)" }
            }
        }
    }

    func clipboardDelete(_ index: Int) {
        Task {
            _ = try? await BackendClient.postJSON("/clipboard/delete", ["index": index])
            DispatchQueue.main.async { [weak self] in self?.reloadClipboardWindow() }
        }
    }

    func clearClipboardHistory() {
        let alert = NSAlert()
        alert.messageText = "¿Borrar todo el historial del portapapeles?"
        alert.informativeText = "Se quitarán los textos guardados en la ventana de Portapapeles. El portapapeles actual no cambia."
        alert.addButton(withTitle: "Borrar todo")
        alert.addButton(withTitle: "Cancelar")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            _ = try? await BackendClient.postJSON("/clipboard/delete", ["all": true])
            DispatchQueue.main.async { [weak self] in self?.reloadClipboardWindow() }
        }
    }

    // ---- Barra de menú: estado, gasto del día y acciones rápidas ----

    func formatMoney(_ v: Double, decimals: Int = 2) -> String {
        return String(format: "$%.\(decimals)f", v)
    }

    func menuStatusText() -> String {
        if routineRecording { return agentBusy ? "Grabando rutina · trabajando…" : "Grabando rutina…" }
        if planPaused || planInterrupted { return "Pausado" }
        if turboEnabled { return agentBusy ? "Turbo · respondiendo…" : "Turbo · listo" }
        if agentBusy { return "Trabajando…" }
        return "En espera"
    }

    func refreshMenuStats() {
        Task {
            guard let st = await BackendClient.fetchStats() else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                if let t = st["today"] as? [String: Any] {
                    self.todayCost = (t["cost"] as? NSNumber)?.doubleValue ?? 0
                    self.todayTasks = (t["tasks"] as? NSNumber)?.intValue ?? 0
                }
                if let m = st["month"] as? [String: Any] {
                    self.monthCost = (m["cost"] as? NSNumber)?.doubleValue ?? 0
                }
                self.menuStatsLoaded = true
                self.updateStatusItemUI()
            }
        }
    }

    func updateStatusItemUI() {
        guard let item = statusItem, let b = item.button else { return }
        let costTxt: String
        if todayCost >= 0.01 { costTxt = String(format: "$%.2f", todayCost) }
        else if todayCost > 0 { costTxt = String(format: "$%.3f", todayCost) }
        else { costTxt = "$0.00" }
        b.title = " " + costTxt
        b.toolTip = "Nebu · \(menuStatusText()) · Hoy \(String(format: "$%.4f", todayCost)) (\(todayTasks) tarea\(todayTasks == 1 ? "" : "s"))"
        b.setAccessibilityLabel("Nebu: \(menuStatusText()), gasto de hoy \(costTxt)")
    }

    // ---- Caja negra con miniaturas ----
    @objc func openJournalWindow() {
        if journalWindow == nil {
            let W: CGFloat = 590, H: CGFloat = 580
            let p = makeAuxWindow("Caja negra · Nebu", W, H)
            let undo = ActionButton(title: "↶ Deshacer lo último", fontSize: 12, fg: .white, bg: NSColor.controlAccentColor) { [weak self] in self?.journalUndo() }
            undo.frame = NSRect(x: 12, y: 10, width: 156, height: 28)
            p.contentView?.addSubview(undo)
            let open = ActionButton(title: "Abrir carpeta", fontSize: 12, fg: .labelColor, bg: NSColor.controlBackgroundColor) { NSWorkspace.shared.open(URL(fileURLWithPath: SKYDIVE_DIR + "/journal")) }
            open.frame = NSRect(x: 176, y: 10, width: 110, height: 28)
            p.contentView?.addSubview(open)
            let ref = ActionButton(title: "Refrescar", fontSize: 12, fg: .labelColor, bg: NSColor.controlBackgroundColor) { [weak self] in self?.reloadJournalWindow() }
            ref.frame = NSRect(x: 294, y: 10, width: 88, height: 28)
            p.contentView?.addSubview(ref)
            let st = NSTextField(labelWithString: "")
            st.font = NSFont.systemFont(ofSize: 11)
            st.textColor = .secondaryLabelColor
            st.frame = NSRect(x: 392, y: 16, width: W - 404, height: 16)
            p.contentView?.addSubview(st)
            if let stv = p.contentView?.subviews.last as? NSTextField { _ = stv }
            // guardar status en una propiedad extra reutilizando title? Usamos accessibilityValue? Mejor añadir variable dinámica vía tag en journalWindow.
            let sv = NSScrollView(frame: NSRect(x: 12, y: 46, width: W - 24, height: H - 60))
            sv.hasVerticalScroller = true
            sv.autohidesScrollers = true
            sv.borderType = .bezelBorder
            let doc = FlippedView(frame: NSRect(x: 0, y: 0, width: W - 24, height: H - 60))
            doc.wantsLayer = true
            sv.documentView = doc
            p.contentView?.addSubview(sv)
            journalWindow = p
            journalDoc = doc
            journalScroll = sv
            journalStatus = st
        }
        reloadJournalWindow()
        journalWindow?.orderFrontRegardless()
        journalWindow?.makeKeyAndOrderFront(nil)
    }

    func reloadJournalWindow() {
        Task {
            let entries = await BackendClient.fetchJournal(limit: 20)
            DispatchQueue.main.async { [weak self] in self?.renderJournal(entries) }
        }
    }

    func journalUndo() {
        Task {
            let r = await BackendClient.undoLast()
            let ok = r?["ok"] as? Bool ?? false
            let msg = (r?["text"] as? String) ?? (r?["result"] as? String) ?? "No pude deshacer."
            DispatchQueue.main.async { [weak self] in
                self?.journalStatus?.stringValue = msg
                self?.reloadJournalWindow()
            }
        }
    }

    func renderJournal(_ entries: [[String: Any]]) {
        guard let doc = journalDoc, let sv = journalScroll else { return }
        doc.subviews.forEach { $0.removeFromSuperview() }
        let W = sv.contentSize.width
        let df = DateFormatter(); df.dateFormat = "HH:mm:ss"
        var y: CGFloat = 8
        if entries.isEmpty {
            let l = auxLabel("Todavía no hay acciones registradas.", font: NSFont.systemFont(ofSize: 12.5), color: .secondaryLabelColor)
            l.frame = NSRect(x: 10, y: y, width: W - 20, height: 22)
            doc.addSubview(l)
            y += 30
        }
        for e in entries {
            let ts = Date(timeIntervalSince1970: ((e["ts"] as? NSNumber)?.doubleValue ?? 0) / 1000)
            let ok = (e["ok"] as? Bool ?? true)
            let tool = (e["tool"] as? String) ?? "?"
            let app = (e["app"] as? String) ?? ""
            let summary = String((e["summary"] as? String ?? "").replacingOccurrences(of: "\n", with: " ").prefix(200))
            let head = "\(df.string(from: ts))  \(ok ? "✓" : "✗")  \(tool)\(app.isEmpty ? "" : " [\(app)]") — \(summary)"
            let font = NSFont.systemFont(ofSize: 12)
            let h = textHeight(head, font: font, width: W - 20)
            let l = auxLabel(head, font: font)
            l.frame = NSRect(x: 10, y: y, width: W - 20, height: h)
            doc.addSubview(l)
            y += h + 4
            let beforeRel = e["before"] as? String
            let afterRel = e["after"] as? String
            var anyThumb = false
            for (idx, rel) in [beforeRel, afterRel].enumerated() {
                guard let rel = rel, !rel.isEmpty, let img = NSImage(contentsOfFile: SKYDIVE_DIR + "/" + rel) else { continue }
                anyThumb = true
                let iv = NSImageView(frame: NSRect(x: 10 + CGFloat(idx) * 180, y: y, width: 170, height: 100))
                iv.imageScaling = .scaleProportionallyDown
                iv.image = img
                iv.wantsLayer = true
                iv.layer?.cornerRadius = 5
                iv.layer?.masksToBounds = true
                iv.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.15).cgColor
                doc.addSubview(iv)
                let cap = NSTextField(labelWithString: rel.contains("-before") ? "antes" : "después")
                cap.font = NSFont.systemFont(ofSize: 9.5)
                cap.textColor = .secondaryLabelColor
                cap.frame = NSRect(x: 10 + CGFloat(idx) * 180, y: y + 101, width: 170, height: 12)
                doc.addSubview(cap)
            }
            if anyThumb { y += 118 }
            let sep = NSBox(frame: NSRect(x: 6, y: y, width: W - 12, height: 1))
            sep.boxType = .separator
            doc.addSubview(sep)
            y += 8
        }
        doc.frame = NSRect(x: 0, y: 0, width: W, height: max(y + 8, sv.contentSize.height))
    }

    func buildControlCenterIfNeeded() {
        if ccWindow != nil { return }
        let W: CGFloat = 460, H: CGFloat = 700
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: W, height: H), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        p.title = "Centro de control · Nebu"
        p.isFloatingPanel = true
        p.level = .floating
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        let root = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))
        p.contentView = root

        func addLabel(_ s: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, bold: Bool = false, size: CGFloat = 12, color: NSColor = .labelColor) -> NSTextField {
            let l = NSTextField(wrappingLabelWithString: s)
            l.font = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
            l.textColor = color
            l.frame = NSRect(x: x, y: y, width: w, height: h)
            root.addSubview(l)
            return l
        }
        _ = addLabel("Gasto de API (estimado)", 16, H - 32, 300, 20, bold: true, size: 13)
        ccSpendLabel = addLabel("Cargando…", 16, H - 104, W - 32, 66, size: 12)
        ccModelLabel = addLabel("", 16, H - 124, W - 32, 16, size: 11, color: .secondaryLabelColor)

        _ = addLabel("Límite mensual (USD, 0 = sin límite):", 16, H - 158, 250, 18, size: 12)
        let bf = NSTextField(frame: NSRect(x: 272, y: H - 160, width: 84, height: 22))
        bf.placeholderString = "5"
        root.addSubview(bf)
        ccBudgetField = bf
        let saveB = NSButton(title: "Guardar", target: self, action: #selector(ccSaveBudget))
        saveB.bezelStyle = .rounded
        saveB.controlSize = .small
        saveB.frame = NSRect(x: 364, y: H - 161, width: 80, height: 24)
        root.addSubview(saveB)

        let sep = NSBox(frame: NSRect(x: 16, y: H - 176, width: W - 32, height: 1))
        sep.boxType = .separator
        root.addSubview(sep)

        _ = addLabel("Modo solo lectura", 16, H - 206, 220, 20, bold: true, size: 13)
        let sw = NSSwitch(frame: NSRect(x: W - 16 - 44, y: H - 208, width: 44, height: 24))
        sw.target = self
        sw.action = #selector(ccReadOnlyChanged(_:))
        root.addSubview(sw)
        ccReadSwitch = sw
        _ = addLabel("Observa, explica y anota; no hace clic, no escribe, no abre apps ni ejecuta shell.", 16, H - 240, W - 32, 30, size: 11, color: .secondaryLabelColor)

        _ = addLabel("Modo turbo", 16, H - 292, 220, 20, bold: true, size: 13)
        let tsw = NSSwitch(frame: NSRect(x: W - 16 - 44, y: H - 294, width: 44, height: 24))
        tsw.target = self
        tsw.action = #selector(ccTurboChanged(_:))
        root.addSubview(tsw)
        ccTurboSwitch = tsw
        _ = addLabel("Solo respuestas rápidas: sin herramientas, clics ni capturas. Desactívalo para trabajar en serio.", 16, H - 324, W - 32, 30, size: 11, color: .secondaryLabelColor)
        _ = addLabel("Permisos", 16, H - 356, 200, 18, bold: true, size: 12)
        ccPermLabel = addLabel("", 16, H - 400, W - 32, 42, size: 11)
        _ = addLabel("Apps que tocó", 16, H - 414, 200, 18, bold: true, size: 12)
        ccAppsLabel = addLabel("", 16, H - 454, W - 32, 36, size: 11)
        // Salud de Nebu: autodiagnóstico
        _ = addLabel("Salud de Nebu", 16, H - 490, 220, 20, bold: true, size: 13)
        let healthBtn = ActionButton(title: "Ejecutar autodiagnóstico", fontSize: 11.5, fg: .white, bg: NSColor.controlAccentColor) { [weak self] in self?.ccRunSelfTest() }
        healthBtn.frame = NSRect(x: W - 204, y: H - 492, width: 188, height: 26)
        root.addSubview(healthBtn)
        ccHealthLabel = addLabel("Pulsa «Ejecutar autodiagnóstico» para comprobar backend, permisos, atajos, apps, atajos directos, turbo, memoria, portapapeles, anotaciones y latencia.", 16, 32, W - 32, 172, size: 10.0, color: .secondaryLabelColor)
        ccMessageLabel = addLabel("", 16, 10, W - 32, 16, size: 10.5, color: .secondaryLabelColor)

        // centrar en la pantalla
        if let vf = (NSScreen.main?.visibleFrame) {
            p.setFrameOrigin(NSPoint(x: vf.midX - W / 2, y: vf.midY - H / 2))
        }
        ccWindow = p
    }

    func refreshControlCenter() {
        Task {
            let s = await BackendClient.fetchStats()
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                guard let s = s else { self.ccMessageLabel?.stringValue = "Backend no disponible."; return }
                let nd: (Any?) -> Double = { ($0 as? NSNumber)?.doubleValue ?? 0 }
                let today = s["today"] as? [String: Any] ?? [:]
                let month = s["month"] as? [String: Any] ?? [:]
                let last = s["last_task"] as? [String: Any]
                let fmt: (Double) -> String = { String(format: "$%.4f", $0) }
                var txt = "Hoy: \(fmt(nd(today["cost"]))) · \(Int(nd(today["in"]))) in / \(Int(nd(today["out"]))) out tokens · \(Int(nd(today["tasks"]))) tareas\n"
                txt += "Mes: \(fmt(nd(month["cost"]))) · \(Int(nd(month["in"]))) in / \(Int(nd(month["out"]))) out tokens · \(Int(nd(month["tasks"]))) tareas\n"
                txt += "Última tarea: " + (last != nil ? fmt(nd(last?["cost"])) : "—")
                self.ccSpendLabel?.stringValue = txt
                let localActive = (s["local_active"] as? Bool) ?? false
                let modelTxt = localActive ? "LOCAL sin internet: \(s["local_model"] as? String ?? "?")" : "\(s["model"] as? String ?? "?") (nube)"
                self.ccModelLabel?.stringValue = "Modelo: \(modelTxt) · razonamiento: \(s["reasoning_effort"] as? String ?? "?") · atajo \(LOOK_HOTKEY_LABEL): \(self.lookHotKeyOK ? "activo" : "no registrado")"
                self.ccBudgetField?.stringValue = String(format: "%g", nd(s["budget_usd"]))
                self.ccReadSwitch?.state = ((s["read_only"] as? Bool) ?? false) ? .on : .off
                if let t = s["turbo"] as? Bool, t != self.turboEnabled { self.turboEnabled = t; self.applyTurboUI() }
                self.ccTurboSwitch?.state = self.turboEnabled ? .on : .off
                let mic = VoiceManager.shared.micPermission
                let micTxt = mic == "authorized" ? "✅" : "❌ (\(mic))"
                let ax = AXIsProcessTrusted() ? "✅" : "❌"
                self.ccPermLabel?.stringValue = "Micrófono: \(micTxt) · Accesibilidad (doble Esc): \(ax) · Captura ⌥S: \(self.lookHotKeyOK ? "✅ atajo activo" : "❌ atajo no disponible")"
                let apps = (s["apps"] as? [[String: Any]] ?? []).prefix(6).map { "\($0["app"] as? String ?? "?") ×\((($0["count"] as? NSNumber)?.intValue ?? 0))" }
                self.ccAppsLabel?.stringValue = apps.isEmpty ? "Todavía no ha tocado ninguna app." : apps.joined(separator: " · ")
            }
        }
    }

    @objc func openControlCenter() {
        buildControlCenterIfNeeded()
        refreshControlCenter()
        ccMessageLabel?.stringValue = ""
        ccWindow?.orderFrontRegardless()
        ccWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func menuSelfTest() {
        openControlCenter()
        ccRunSelfTest()
    }

    @objc func ccRunSelfTest() {
        ccMessageLabel?.stringValue = "Ejecutando autodiagnóstico…"
        ccHealthLabel?.textColor = .secondaryLabelColor
        ccHealthLabel?.stringValue = "⏳ Comprobando backend, helper, permisos, atajos, apps, atajos directos, turbo, memoria, portapapeles, anotaciones y latencia…"
        Task {
            let r = await BackendClient.getJSON("/selftest", timeout: 65)
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                guard let r = r, let checks = r["checks"] as? [[String: Any]] else {
                    self.ccHealthLabel?.textColor = .systemOrange
                    self.ccHealthLabel?.stringValue = "✗ No pude ejecutar el autodiagnóstico (backend ocupado o sin respuesta)."
                    self.ccMessageLabel?.stringValue = "Autodiagnóstico fallido."
                    return
                }
                let passed = (r["passed"] as? NSNumber)?.intValue ?? 0
                let total = (r["total"] as? NSNumber)?.intValue ?? checks.count
                let ms = (r["ms"] as? NSNumber)?.intValue ?? 0
                var lines = ["\(passed == total ? "✅" : "⚠️") \(passed)/\(total) correctas · \(ms) ms"]
                for c in checks {
                    let ok = (c["ok"] as? Bool) ?? false
                    let name = (c["name"] as? String) ?? "?"
                    let detail = (c["detail"] as? String) ?? ""
                    lines.append("\(ok ? "✓" : "✗") \(name): \(detail)")
                }
                self.ccHealthLabel?.stringValue = lines.joined(separator: "\n")
                let okAll = (r["ok"] as? Bool) ?? false
                self.ccHealthLabel?.textColor = okAll ? .labelColor : .systemOrange
                self.ccMessageLabel?.stringValue = okAll ? "Salud de Nebu: todo en orden ✓ · ./scripts/self-test.sh" : "Salud de Nebu: revisa los puntos marcados con ✗."
            }
        }
    }

    @objc func ccSaveBudget() {
        let raw = (ccBudgetField?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let b = Double(raw), b >= 0 else {
            ccMessageLabel?.stringValue = "Límite inválido: escribe un número ≥ 0 (0 = sin límite)."
            return
        }
        ccMessageLabel?.stringValue = "Guardando límite…"
        Task {
            let r = await BackendClient.setConfig(["budget_usd": b])
            DispatchQueue.main.async { [weak self] in
                self?.ccMessageLabel?.stringValue = (r?["ok"] as? Bool == true) ? "Límite guardado." : "No se pudo guardar el límite."
                self?.refreshControlCenter()
            }
        }
    }

    @objc func ccTurboChanged(_ sender: NSSwitch) {
        let on = sender.state == .on
        setTurbo(on, persist: true)
        ccMessageLabel?.stringValue = on ? "Modo turbo activado: solo respuestas rápidas." : "Modo trabajar activado."
    }

    @objc func ccReadOnlyChanged(_ sender: NSSwitch) {
        let on = sender.state == .on
        ccMessageLabel?.stringValue = on ? "Modo solo lectura activado." : "Modo solo lectura desactivado."
        Task {
            let r = await BackendClient.setConfig(["read_only": on])
            DispatchQueue.main.async { [weak self] in
                if r?["ok"] as? Bool != true { self?.ccMessageLabel?.stringValue = "No se pudo cambiar el modo solo lectura." }
                self?.refreshControlCenter()
            }
        }
    }

    // MARK: - Entrada física: SOLO doble Esc detiene. El mouse y el teclado del usuario son libres y nunca detienen a Nebu.

    func setupInputMonitors() {
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] ev in
            if ev.keyCode == 53 { self?.registerEscape() }
            if let self = self, self.window?.isKeyWindow == true, self.isExpanded,
               ev.modifierFlags.contains(.command), ev.charactersIgnoringModifiers?.lowercased() == "v" {
                if self.handlePasteAttachmentFromClipboard() { return nil }
            }
            return ev
        }
        // Monitor global solo de teclado (para el doble Esc si Nebu tiene permiso de Accesibilidad).
        // A propósito NO se escucha el mouse: hacer clic en cualquier parte no pausa ni detiene la tarea.
        globalInputMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] ev in
            DispatchQueue.main.async { self?.observePhysicalEvent(ev) }
        }
    }

    /// Solo cuenta como físico el input HID real del usuario (no los eventos sintéticos de Nebu ni de AppleScript).
    func isPhysicalEvent(_ ev: NSEvent) -> Bool {
        guard let cg = ev.cgEvent else { return false }
        if cg.getIntegerValueField(.eventSourceUserData) == 0x44495645 { return false }
        return cg.getIntegerValueField(.eventSourceStateID) == 1
    }

    func observePhysicalEvent(_ ev: NSEvent) {
        guard ev.type == .keyDown, isPhysicalEvent(ev) else { return }
        if ev.keyCode == 53 { registerEscape() }
    }

    func registerEscape() {
        let now = CACurrentMediaTime()
        if now - lastEscAt <= 1.0 {
            lastEscAt = 0
            if agentBusy {
                stopAgentTask()
            } else if VoiceManager.shared.isRecording || isTranscribing || handsFreeEnabled {
                abortVoice()
            }
        } else {
            lastEscAt = now
        }
    }

    // MARK: - Confirmación con cuenta atrás (estilo Skydive: "Tab to send")

    func buildConfirmPanelIfNeeded() {
        if confirmPanel != nil { return }
        let p = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 92), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isReleasedWhenClosed = false
        p.title = "Nebu confirmar"
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 92))
        root.wantsLayer = true
        p.contentView = root
        let vis = makeClearGlass(corner: 22)
        vis.tintColor = NSColor(calibratedWhite: 0.0, alpha: 0.10)
        vis.frame = root.bounds
        vis.autoresizingMask = [.width, .height]
        root.addSubview(vis)

        let q = NSTextField(wrappingLabelWithString: "")
        q.isEditable = false; q.isSelectable = false; q.isBezeled = false; q.drawsBackground = false
        q.textColor = .white; q.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        q.maximumNumberOfLines = 0; q.lineBreakMode = .byWordWrapping
        root.addSubview(q); confirmQuestionLabel = q
        let det = NSTextField(wrappingLabelWithString: "")
        det.isEditable = false; det.isSelectable = false; det.isBezeled = false; det.drawsBackground = false
        det.textColor = NSColor.white.withAlphaComponent(0.88); det.font = NSFont.systemFont(ofSize: 11.5)
        det.maximumNumberOfLines = 0; det.lineBreakMode = .byWordWrapping
        root.addSubview(det); confirmDetailsLabel = det
        let sub = NSTextField(labelWithString: "")
        sub.isEditable = false; sub.isSelectable = false; sub.isBezeled = false; sub.drawsBackground = false
        sub.textColor = NSColor.white.withAlphaComponent(0.65); sub.font = NSFont.systemFont(ofSize: 11)
        root.addSubview(sub); confirmSubLabel = sub

        confirmOKButton = ClickButton(title: "Confirmar (Tab)", target: self, action: #selector(confirmOKTapped))
        confirmOKButton.bezelStyle = .rounded
        confirmOKButton.controlSize = .small
        confirmOKButton.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        root.addSubview(confirmOKButton)
        confirmCancelButton = ClickButton(title: "Cancelar (Esc)", target: self, action: #selector(confirmCancelTapped))
        confirmCancelButton.bezelStyle = .rounded
        confirmCancelButton.controlSize = .small
        confirmCancelButton.font = NSFont.systemFont(ofSize: 12)
        root.addSubview(confirmCancelButton)
        confirmPanel = p
    }

    func showConfirm(question: String, details: String = "", x: Double?, y: Double?, seconds: Double, completion: @escaping ([String: Any]) -> Void) {
        if confirmCompletion != nil { finishConfirm(approved: false, reason: "reemplazada") }
        buildConfirmPanelIfNeeded()
        confirmCompletion = completion
        confirmSeconds = max(3, min(30, Int(seconds.rounded())))
        confirmDeadline = Date().addingTimeInterval(Double(confirmSeconds))
        confirmQuestionLabel.stringValue = question
        let cleanDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)
        confirmDetailsLabel.stringValue = cleanDetails
        confirmDetailsLabel.isHidden = cleanDetails.isEmpty
        confirmSubLabel.stringValue = "Tiempo: \(confirmSeconds) s · Tab/Enter confirma · Esc cancela"
        let w: CGFloat = 360, padX: CGFloat = 14, padY: CGFloat = 12, btnH: CGFloat = 26
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let attr = NSAttributedString(string: question, attributes: [.font: font])
        let qr = attr.boundingRect(with: NSSize(width: w - padX * 2, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading])
        let qh = min(120, ceil(qr.height) + 2)
        var dh: CGFloat = 0
        if !cleanDetails.isEmpty {
            let df = NSFont.systemFont(ofSize: 11.5)
            var total: CGFloat = 0
            let lines = cleanDetails.components(separatedBy: "\n")
            for line in lines {
                let r = (line as NSString).boundingRect(with: NSSize(width: w - padX * 2, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: df])
                total += max(15, ceil(r.height))
            }
            dh = min(200, total + CGFloat(max(0, lines.count - 1)) * 2 + 2)
        }
        let h = padY + qh + (dh > 0 ? 4 + dh : 0) + 6 + 14 + 8 + btnH + padY
        if let root = confirmPanel.contentView {
            root.frame = NSRect(x: 0, y: 0, width: w, height: h)
            root.subviews.first?.frame = root.bounds
        }
        confirmQuestionLabel.frame = NSRect(x: padX, y: h - padY - qh, width: w - padX * 2, height: qh)
        let detY = h - padY - qh - 4 - dh
        confirmDetailsLabel.frame = NSRect(x: padX, y: detY, width: w - padX * 2, height: dh)
        confirmSubLabel.frame = NSRect(x: padX, y: detY - 6 - 14, width: w - padX * 2, height: 14)
        confirmOKButton.frame = NSRect(x: w - padX - 118, y: padY, width: 118, height: btnH)
        confirmCancelButton.frame = NSRect(x: w - padX - 118 - 8 - 106, y: padY, width: 106, height: btnH)

        let screenH = NSScreen.main?.frame.height ?? 800
        let vis = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        var origin: NSPoint
        if let sx = x, let sy = y {
            origin = NSPoint(x: sx - w / 2, y: screenH - sy + 16) // debajo del punto objetivo
        } else {
            origin = NSPoint(x: window.frame.midX - w / 2, y: window.frame.minY - h - 8)
        }
        origin.x = min(max(origin.x, vis.minX + 6), vis.maxX - w - 6)
        origin.y = min(max(origin.y, vis.minY + 6), vis.maxY - h - 6)
        confirmPanel.setFrame(NSRect(origin: origin, size: NSSize(width: w, height: h)), display: true)
        NSApp.activate()
        confirmPanel.makeKeyAndOrderFront(nil)
        confirmKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] ev in
            guard let self = self, self.confirmCompletion != nil else { return ev }
            if ev.keyCode == 48 || ev.keyCode == 36 { self.finishConfirm(approved: true, reason: "tecla"); return nil }
            if ev.keyCode == 53 { self.finishConfirm(approved: false, reason: "escape"); return nil }
            return ev
        }
        confirmTimer?.invalidate()
        confirmTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self = self, self.confirmCompletion != nil else { return }
            let left = max(0, Int(ceil(self.confirmDeadline.timeIntervalSinceNow)))
            self.confirmSubLabel.stringValue = "Tiempo: \(left) s · Tab/Enter confirma · Esc cancela"
            if left <= 0 { self.finishConfirm(approved: false, reason: "tiempo agotado") }
        }
    }

    @objc func confirmOKTapped() { finishConfirm(approved: true, reason: "confirmado") }
    @objc func confirmCancelTapped() { finishConfirm(approved: false, reason: "cancelado") }

    func finishConfirm(approved: Bool, reason: String) {
        confirmTimer?.invalidate(); confirmTimer = nil
        if let m = confirmKeyMonitor { NSEvent.removeMonitor(m); confirmKeyMonitor = nil }
        confirmPanel?.orderOut(nil)
        let cb = confirmCompletion
        confirmCompletion = nil
        cb?(["ok": true, "approved": approved, "reason": reason])
    }

    // MARK: - Posición

    /// Pantalla objetivo de un rectángulo (la de mayor intersección; si no toca ninguna, la más cercana).
    func targetScreen(for rect: NSRect) -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }
        var best = screens[0]
        var bestArea: CGFloat = -1
        for sc in screens {
            let inter = sc.frame.intersection(rect)
            let area = inter.isNull ? 0 : inter.width * inter.height
            if area > bestArea { bestArea = area; best = sc }
        }
        if bestArea <= 0 {
            let c = NSPoint(x: rect.midX, y: rect.midY)
            best = screens.min { a, b in
                let da = pow(a.frame.midX - c.x, 2) + pow(a.frame.midY - c.y, 2)
                let db = pow(b.frame.midX - c.x, 2) + pow(b.frame.midY - c.y, 2)
                return da < db
            } ?? best
        }
        return best
    }

    /// Mantiene la ventana dentro del área útil (sin menú ni Dock) sin saltos al cruzar entre pantallas:
    /// los límites son la unión de las áreas útiles de las pantallas que se solapan con la ventana.
    func clampedFrame(_ fr: NSRect) -> NSRect {
        let screens = NSScreen.screens
        guard let primary = targetScreen(for: fr)?.visibleFrame else { return fr }
        let f = fr
        var minX = primary.minX, maxX = primary.maxX
        var minY = primary.minY, maxY = primary.maxY
        for sc in screens {
            let v = sc.visibleFrame
            if v.minY < f.maxY && v.maxY > f.minY {
                minX = min(minX, v.minX)
                maxX = max(maxX, v.maxX)
            }
            if v.minX < f.maxX && v.maxX > f.minX {
                minY = min(minY, v.minY)
                maxY = max(maxY, v.maxY)
            }
        }
        var out = fr
        out.size.width = min(out.width, max(1, maxX - minX))
        out.size.height = min(out.height, max(1, maxY - minY))
        let hiX = max(minX, maxX - out.width)
        let hiY = max(minY, maxY - out.height)
        out.origin.x = min(max(out.minX, minX), hiX)
        out.origin.y = min(max(out.minY, minY), hiY)
        return out
    }

    func visibleBoundsForPanel() -> [String: Double] {
        let fr = window?.frame ?? .zero
        guard let vis = targetScreen(for: fr)?.visibleFrame else { return [:] }
        return ["min_x": Double(vis.minX), "max_x": Double(vis.maxX), "min_y": Double(vis.minY), "max_y": Double(vis.maxY)]
    }

    /// Pantalla objetivo para un ancla (centro de la mascota): la que contiene el punto en su área útil,
    /// luego en su frame (barra de menús/Dock), o la más cercana.
    func targetScreenForAnchor(_ p: NSPoint) -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }
        if let s = screens.first(where: { $0.visibleFrame.contains(p) }) { return s }
        if let s = screens.first(where: { $0.frame.contains(p) }) { return s }
        func dist2(_ r: NSRect, _ q: NSPoint) -> CGFloat {
            let dx = max(r.minX - q.x, max(0, q.x - r.maxX))
            let dy = max(r.minY - q.y, max(0, q.y - r.maxY))
            return dx * dx + dy * dy
        }
        return screens.min { dist2($0.visibleFrame, p) < dist2($1.visibleFrame, p) }
    }

    /// Deja las anclas deseadas en la posición efectiva actual. Si la caja canónica está pegada
    /// al techo, el ancla vertical se guarda de modo que la caja (idéntica para todos los
    /// esfuerzos) toque siempre el techo sin que la píldora se mueva al cambiar de esfuerzo.
    func canonicalizeCollapsedAnchors() {
        let vis = targetScreenForAnchor(NSPoint(x: effectivePetCX, y: effectiveGroundY))?.visibleFrame
        collapsedPetCX = effectivePetCX
        if let vis = vis, effectiveGroundY + activeAnchorAbove() >= vis.maxY - 0.6 {
            collapsedGroundY = vis.maxY - activeAnchorAbove()
        } else {
            collapsedGroundY = effectiveGroundY
        }
    }

    func initialPosition() {
        let ud = UserDefaults.standard
        let mainVis = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let above = activeAnchorAbove()
        var petCX = mainVis.midX
        var groundY = mainVis.maxY - above      // por defecto: caja canónica pegada al techo (debajo de la barra de menús)
        if ud.object(forKey: "panelPetX") != nil, ud.object(forKey: "panelGroundY") != nil {
            petCX = CGFloat(ud.double(forKey: "panelPetX"))
            groundY = CGFloat(ud.double(forKey: "panelGroundY"))
        } else if ud.object(forKey: "panelPetX") != nil, ud.object(forKey: "panelTopY") != nil {
            // v0.20–v0.21: ancla = centro X de la mascota + borde superior de la ventana.
            petCX = CGFloat(ud.double(forKey: "panelPetX"))
            groundY = CGFloat(ud.double(forKey: "panelTopY")) - above
        } else if ud.object(forKey: "panelTopY") != nil, ud.object(forKey: "panelX") != nil {
            petCX = CGFloat(ud.double(forKey: "panelX")) + 164
            groundY = CGFloat(ud.double(forKey: "panelTopY")) - above
        } else if ud.object(forKey: "panelX") != nil, ud.object(forKey: "panelY") != nil {
            // v0.19 y anteriores: origen inferior izquierdo con una ventana colapsada de 152 pt.
            petCX = CGFloat(ud.double(forKey: "panelX")) + 164
            groundY = CGFloat(ud.double(forKey: "panelY")) + LEGACY_COLLAPSED_HEIGHT - above
        }
        collapsedPetCX = petCX
        collapsedGroundY = groundY
        isExpanded = false
        layoutViews()      // recalcula la geometría compacta y aplica el frame
        canonicalizeCollapsedAnchors()
        layoutViews()
        updateHitRegion()
        if !wasDockedAtLaunch { savePosition() }
    }

    func savePosition() {
        let ud = UserDefaults.standard
        if isDockedAtHome {
            // Nebu está en su lugarcito: se guarda el anclaje de la píldora suelta y el estado,
            // sin pisar la última posición flotante de la mascota.
            ud.set(true, forKey: "lugarcitoDocked")
            ud.set(Double(dockedPillCenter.x), forKey: "lugarcitoPillX")
            ud.set(Double(dockedPillCenter.y), forKey: "lugarcitoPillY")
            if let db = LugarcitoController.shared.dockedBox {
                ud.set(Int(db.displayID), forKey: "lugarcitoDisplayID")
            }
            return
        }
        ud.set(false, forKey: "lugarcitoDocked")
        ud.set(Double(collapsedPetCX), forKey: "panelPetX")
        ud.set(Double(collapsedGroundY), forKey: "panelGroundY")
        if let win = window {
            ud.set(Double(win.frame.minX), forKey: "panelX")
            ud.set(Double(win.frame.minY), forKey: "panelY")
            ud.set(Double(effectiveGroundY + activeAnchorAbove()), forKey: "panelTopY")
        }
    }

    /// Inicio de arrastre: guarda el ancla efectiva (mascota o ventana expandida) para mover sin derivas.
    func beginPanelDrag() {
        guard let win = window else { return }
        if isExpanded {
            dragStartAnchor = (win.frame.midX, win.frame.maxY)
        } else if isDockedAtHome {
            dragStartAnchor = (win.frame.origin.x, win.frame.origin.y)
            let c = NSPoint(x: win.frame.midX, y: win.frame.midY)
            dragVisFrame = targetScreenForAnchor(c)?.visibleFrame ?? (win.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
            dragPillW = collapsedPillWidth(screenWidth: dragVisFrame.width)
        } else {
            dragStartAnchor = (effectivePetCX, effectiveGroundY)
            let probe = NSPoint(x: collapsedPetCX, y: collapsedGroundY)
            dragVisFrame = targetScreenForAnchor(probe)?.visibleFrame ?? (win.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
            dragPillW = collapsedPillWidth(screenWidth: dragVisFrame.width)
        }
    }

    /// Arrastre del panel: delta de pantalla desde el inicio. En colapsado mueve el ancla de la mascota
    /// (la mascota puede tocar cualquier borde; la píldora se desliza para seguir visible).
    func dragPanel(by delta: NSPoint) {
        guard let win = window else { return }
        if isDockedAtHome && !isExpanded {
            // Píldora suelta: se mueve solo ella, acotada al área útil de la pantalla bajo el arrastre
            // (así puede pasar de una pantalla a otra cuando hay varios monitores).
            let size = win.frame.size
            var o = NSPoint(x: dragStartAnchor.x + delta.x, y: dragStartAnchor.y + delta.y)
            let probe = NSPoint(x: o.x + size.width / 2, y: o.y + size.height / 2)
            let vis = targetScreenForAnchor(probe)?.visibleFrame ?? (dragVisFrame.width > 0 ? dragVisFrame : (win.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800))
            o.x = min(max(o.x, vis.minX), max(vis.minX, vis.maxX - size.width))
            o.y = min(max(o.y, vis.minY), max(vis.minY, vis.maxY - size.height))
            win.setFrameOrigin(o)
            return
        }
        if isExpanded {
            let size = win.frame.size
            let fr = clampedFrame(NSRect(x: dragStartAnchor.x - size.width / 2 + delta.x, y: dragStartAnchor.y - size.height + delta.y, width: size.width, height: size.height))
            win.setFrameOrigin(fr.origin)
            expandedDragged = true
        } else {
            // Ruta rápida de arrastre: misma geometría canónica que recomputeCollapsedGeometry, pero
            // con pantalla y ancho de píldora cacheados, sin medir fuentes ni re-maquetar subviews
            // en cada evento, y moviendo la ventana sin forzar display síncrono.
            let petCX = dragStartAnchor.x + delta.x
            let groundY = dragStartAnchor.y + delta.y
            let stageSize = CANONICAL_PET_SIZE
            let anchorX = PetStageBuilder.canonicalAnchorX
            let anchorBelow = CANONICAL_BELOW
            // Pantalla bajo el ancla deseada (permite cruzar a otro monitor); si no hay, la del inicio.
            let vis = targetScreenForAnchor(NSPoint(x: petCX, y: groundY))?.visibleFrame
                ?? (dragVisFrame.width > 0 ? dragVisFrame : (win.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800))
            let pillW: CGFloat = (dragPillW > 0 && abs(vis.width - dragVisFrame.width) < 0.5) ? dragPillW : collapsedPillWidth(screenWidth: vis.width)
            let orbLeft = petCX - anchorX
            let orbBottom = groundY - anchorBelow
            let orbTop = orbBottom + stageSize.height
            let winBottom = groundY - COLLAPSED_BAND_HEIGHT
            let pillMaxX = max(vis.minX, vis.maxX - pillW)
            let pillLeft = min(max(petCX - pillW / 2, vis.minX), pillMaxX)
            let minX = min(orbLeft, pillLeft)
            let maxX = max(orbLeft + stageSize.width, pillLeft + pillW)
            let raw = NSRect(x: minX, y: winBottom, width: max(1, maxX - minX), height: max(1, orbTop - winBottom))
            var dx: CGFloat = 0
            if raw.maxX > vis.maxX { dx = vis.maxX - raw.maxX }
            if raw.minX + dx < vis.minX { dx = vis.minX - raw.minX }
            var dy: CGFloat = 0
            if raw.maxY > vis.maxY { dy = vis.maxY - raw.maxY }
            if raw.minY + dy < vis.minY { dy = vis.minY - raw.minY }
            let frame = raw.offsetBy(dx: dx, dy: dy)
            effectivePetCX = petCX + dx
            effectiveGroundY = groundY + dy
            let orbF = NSRect(x: orbLeft - minX, y: orbBottom - winBottom, width: stageSize.width, height: stageSize.height)
            let pillF = NSRect(x: pillLeft - minX, y: 4, width: pillW, height: 30)
            if orbF != collapsedOrbFrame {
                collapsedOrbFrame = orbF
                orbContainer.frame = orbF
            }
            if pillF != collapsedPillFrame {
                collapsedPillFrame = pillF
                pillGroup.frame = pillF
                pillBack.frame = NSRect(x: PILL_HOVER_PAD, y: 0, width: max(1, pillF.width - 2 * PILL_HOVER_PAD), height: pillF.height)
            }
            let cur = win.frame
            if abs(cur.width - frame.width) < 0.01 && abs(cur.height - frame.height) < 0.01 {
                if abs(cur.minX - frame.minX) > 0.01 || abs(cur.minY - frame.minY) > 0.01 {
                    win.setFrameOrigin(frame.origin)
                }
            } else {
                win.setFrame(frame, display: false)
            }
        }
    }

    func finishPanelDrag() {
        // El arrastre termina AQUÍ: layoutViews debe recalcular la geometría final desde las anclas
        // (si no, quedaría el tamaño ancho de la unión durante el arrastre).
        draggingPanel = false
        guard let win = window else { return }
        if isDockedAtHome && !isExpanded {
            dockedPillCenter = NSPoint(x: win.frame.midX, y: win.frame.midY)
            if pillCenterBeforeZoom != nil { pillCenterBeforeZoom = dockedPillCenter }
            expandedDragged = false
            savePosition()
            updateHitRegion()
            return
        }
        var dragged = false
        if isExpanded, expandedDragged {
            dragged = true
            if isDockedAtHome {
                // El panel expandido se movió con Nebu anidado: la píldora suelta aparecerá
                // justo debajo de donde quedó el panel, sin tocar las anclas flotantes.
                let pc = NSPoint(x: win.frame.midX, y: win.frame.minY + 28)
                pendingPillCenterAfterCollapse = pc
                dockedPillCenter = pc
            } else {
                collapsedPetCX = win.frame.midX
                collapsedGroundY = win.frame.maxY - activeAnchorAbove()
            }
            preExpandAnchor = nil
        } else if !isExpanded {
            let d = hypot(effectivePetCX - dragStartAnchor.x, effectiveGroundY - dragStartAnchor.y)
            dragged = d > 16
            canonicalizeCollapsedAnchors()
            layoutViews()
        }
        savePosition()
        updateHitRegion()
        if dragged && !isDockedAtHome && !nebuFleeing && nebuReactionTag != "flee" {
            // Al soltar a Nebu tras arrastrarlo: salto mortal de celebración.
            playNebuReaction("nebu_mortal", duration: 0.96, loop: false, tag: "drag")
        }
    }

    @objc func screenParametersChanged(_ note: Notification) {
        guard let win = window else { return }
        LugarcitoController.shared.screenDidChange()
        if isExpanded {
            win.setFrame(clampedFrame(win.frame), display: true)
        } else if isDockedAtHome {
            layoutViews()
        } else {
            layoutViews()
            canonicalizeCollapsedAnchors()
            layoutViews()
        }
        updateHitRegion()
    }

    // MARK: - Botones de voz / menú

    func refreshVoiceIcons() {
        // El botón de micrófono es ahora el botón de HABLAR (igual que el de la fila de texto): alterna escuchar/enviar.
        refreshTalkButton()
    }

    @objc func collapseTapped() { setExpanded(false) }
    @objc func showPanel() { setExpanded(true, focusInput: true) }
    @objc func quitApp() { NSApp.terminate(nil) }

    func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let b = item.button {
            var icon: NSImage? = nil
            var iconPaths: [String] = []
            if let r = Bundle.main.resourcePath { iconPaths.append(r + "/nebu/nebu_menubar.png") }
            iconPaths.append(SKYDIVE_DIR + "/nebu/nebu_menubar.png")
            for p in iconPaths {
                if let img = NSImage(contentsOfFile: p) { img.size = NSSize(width: 18, height: 18); icon = img; break }
            }
            if icon == nil {
                icon = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "Nebu")
                icon?.isTemplate = true
            }
            b.image = icon
            b.imagePosition = .imageLeading
            b.imageScaling = .scaleProportionallyDown
            b.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        updateStatusItemUI()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let statusLine = "Nebu · " + menuStatusText()
        let header = NSMenuItem(title: statusLine, action: nil, keyEquivalent: "")
        header.attributedTitle = NSAttributedString(string: statusLine, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)])
        header.isEnabled = false
        menu.addItem(header)
        let costLine = "Hoy: \(formatMoney(todayCost, decimals: 4)) · \(todayTasks) tarea\(todayTasks == 1 ? "" : "s") · Mes: \(formatMoney(monthCost, decimals: 2))"
        let costItem = NSMenuItem(title: costLine, action: nil, keyEquivalent: "")
        costItem.attributedTitle = NSAttributedString(string: costLine, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular), .foregroundColor: NSColor.secondaryLabelColor])
        costItem.isEnabled = false
        menu.addItem(costItem)
        menu.addItem(.separator())
        let show = NSMenuItem(title: "Expandir panel", action: #selector(showPanel), keyEquivalent: "")
        show.target = self
        menu.addItem(show)
        let collapse = NSMenuItem(title: "Colapsar panel", action: #selector(collapseTapped), keyEquivalent: "")
        collapse.target = self
        menu.addItem(collapse)
        let actionsItem = NSMenuItem(title: "Emotes y acciones de Nebu…", action: #selector(toggleActionsPanel), keyEquivalent: "")
        actionsItem.target = self
        menu.addItem(actionsItem)
        let lugarItem = NSMenuItem(title: isDockedAtHome ? "Llamar a Nebu (salir del lugarcito)" : "Enviar a Nebu a su lugarcito", action: #selector(menuToggleLugarcito), keyEquivalent: "")
        lugarItem.target = self
        menu.addItem(lugarItem)
        if isDockedAtHome {
            let saveItem = NSMenuItem(title: "Guardar su pieza («guarda tu pieza»)", action: #selector(menuStorePiece), keyEquivalent: "")
            saveItem.target = self
            menu.addItem(saveItem)
        }
        let vis = NSMenuItem(title: "Mostrar / ocultar Nebu (⌥N)", action: #selector(menuToggleVisibility), keyEquivalent: "")
        vis.target = self
        menu.addItem(vis)
        let swipeItem = NSMenuItem(title: "Micrófono con deslizamiento ← (trackpad)", action: #selector(menuToggleSwipeMic), keyEquivalent: "")
        swipeItem.target = self
        swipeItem.state = TrackpadMicGesture.shared.isEnabled ? .on : .off
        menu.addItem(swipeItem)
        menu.addItem(.separator())
        let stop = NSMenuItem(title: agentBusy ? "Detener tarea en curso" : "Detener tarea (nada en curso)", action: #selector(stopAgentTask), keyEquivalent: "")
        stop.target = self
        stop.isEnabled = agentBusy
        menu.addItem(stop)
        let pTitle = (planPaused || planInterrupted) ? "Reanudar tarea (⌥P)" : "Pausar tarea (⌥P)"
        let pItem = NSMenuItem(title: pTitle, action: #selector(menuPauseResume), keyEquivalent: "")
        pItem.target = self
        pItem.isEnabled = agentBusy || planPaused || planInterrupted
        menu.addItem(pItem)
        let look = NSMenuItem(title: "Mira mi pantalla (\(LOOK_HOTKEY_LABEL))", action: #selector(menuLook), keyEquivalent: "")
        look.target = self
        menu.addItem(look)
        let winCtx = NSMenuItem(title: "Hablar de esta ventana (\(WINDOW_HOTKEY_LABEL))", action: #selector(menuWindowContext), keyEquivalent: "")
        winCtx.target = self
        menu.addItem(winCtx)
        let turboIt = NSMenuItem(title: "⚡ Modo turbo (solo respuestas rápidas)", action: #selector(menuToggleTurbo), keyEquivalent: "")
        turboIt.target = self
        turboIt.state = turboEnabled ? .on : .off
        menu.addItem(turboIt)
        if routineRecording {
            let stopRec = NSMenuItem(title: "⏹ Detener grabación y guardar…", action: #selector(menuStopRecording), keyEquivalent: "")
            stopRec.target = self
            menu.addItem(stopRec)
        } else {
            let startRec = NSMenuItem(title: "⏺ Grabar rutina", action: #selector(menuStartRecording), keyEquivalent: "")
            startRec.target = self
            menu.addItem(startRec)
        }
        let hf = NSMenuItem(title: handsFreeEnabled ? "Desactivar manos libres (escucha continua)" : "Activar manos libres (escucha continua)", action: #selector(toggleHandsFree), keyEquivalent: "")
        hf.target = self
        hf.state = handsFreeEnabled ? .on : .off
        menu.addItem(hf)
        menu.addItem(.separator())
        let hist = NSMenuItem(title: "Historial…", action: #selector(openHistoryWindow), keyEquivalent: "")
        hist.target = self
        menu.addItem(hist)
        let mem = NSMenuItem(title: "Memoria de Nebu…", action: #selector(openMemoryWindow), keyEquivalent: "")
        mem.target = self
        menu.addItem(mem)
        let rout = NSMenuItem(title: "Rutinas…", action: #selector(openRoutinesWindow), keyEquivalent: "")
        rout.target = self
        menu.addItem(rout)
        let clip = NSMenuItem(title: "Portapapeles…", action: #selector(openClipboardWindow), keyEquivalent: "")
        clip.target = self
        menu.addItem(clip)
        let journal = NSMenuItem(title: "Caja negra (¿qué hiciste?)…", action: #selector(openJournalWindow), keyEquivalent: "")
        journal.target = self
        menu.addItem(journal)
        let undo = NSMenuItem(title: "Deshacer lo último", action: #selector(menuUndo), keyEquivalent: "")
        undo.target = self
        menu.addItem(undo)
        let cc = NSMenuItem(title: "Centro de control…", action: #selector(openControlCenter), keyEquivalent: "")
        cc.target = self
        menu.addItem(cc)
        let st = NSMenuItem(title: "Salud de Nebu (autodiagnóstico)…", action: #selector(menuSelfTest), keyEquivalent: "")
        st.target = self
        menu.addItem(st)
        let guide = NSMenuItem(title: "Guía rápida de Nebu…", action: #selector(openGuideWindow), keyEquivalent: "")
        guide.target = self
        menu.addItem(guide)
        let tg = NSMenuItem(title: "Conectar Telegram…", action: #selector(openTelegramSetup), keyEquivalent: "")
        tg.target = self
        menu.addItem(tg)
        menu.addItem(.separator())
        let s = NSMenuItem(title: "Configurar API key y modelo…", action: #selector(openSettings), keyEquivalent: "")
        s.target = self
        menu.addItem(s)
        menu.addItem(.separator())
        let q = NSMenuItem(title: "Salir", action: #selector(quitApp), keyEquivalent: "q")
        q.target = self
        menu.addItem(q)
    }
}

// MARK: - Arranque

let app = NSApplication.shared
let controller = PanelController.shared
app.delegate = controller
app.run()
