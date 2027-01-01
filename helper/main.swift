import Foundation
import AppKit
import CoreGraphics
import ApplicationServices
import Darwin
import Vision

// skydive-helper — ojos y manos nativos de macOS para Skydive.
// Uso: skydive-helper <comando> '<json>'
// Salida: una línea JSON {"ok":true,...} o {"ok":false,"error":"..."}

// MARK: - Utilidades

func emit(_ obj: [String: Any]) {
    do {
        let data = try JSONSerialization.data(withJSONObject: obj, options: [])
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write(Data([0x0A]))
    } catch {
        FileHandle.standardOutput.write(Data("{\"ok\":false,\"error\":\"no se pudo serializar la respuesta\"}\n".utf8))
    }
}

func fail(_ msg: String) -> Never {
    emit(["ok": false, "error": msg])
    exit(1)
}

func dbl(_ a: [String: Any], _ k: String) -> Double? {
    if let n = a[k] as? NSNumber { return n.doubleValue }
    if let s = a[k] as? String { return Double(s) }
    return nil
}

func intv(_ a: [String: Any], _ k: String) -> Int? {
    if let n = a[k] as? NSNumber { return n.intValue }
    if let s = a[k] as? String { return Int(s) }
    return nil
}

func str(_ a: [String: Any], _ k: String) -> String? { a[k] as? String }

func requireDbl(_ a: [String: Any], _ k: String) -> Double {
    guard let v = dbl(a, k) else { fail("Falta el argumento numérico '\(k)'") }
    return v
}

func flagsFrom(_ a: [String: Any], _ k: String = "modifiers") -> CGEventFlags {
    var f: CGEventFlags = []
    guard let mods = a[k] as? [String] else { return f }
    for raw in mods {
        switch raw.lowercased() {
        case "cmd", "command", "meta": f.insert(.maskCommand)
        case "shift": f.insert(.maskShift)
        case "alt", "option", "opt": f.insert(.maskAlternate)
        case "ctrl", "control": f.insert(.maskControl)
        case "fn": f.insert(.maskSecondaryFn)
        case "capslock": f.insert(.maskAlphaShift)
        default: break
        }
    }
    return f
}

// MARK: - Permisos y pantallas

func permDict() -> [String: Any] {
    return [
        "accessibility": AXIsProcessTrusted(),
        "post_events": CGPreflightPostEventAccess(),
        "screen_recording": CGPreflightScreenCaptureAccess(),
        "listen_events": CGPreflightListenEventAccess()
    ]
}

func permWarning() -> String? {
    if CGPreflightPostEventAccess() { return nil }
    return "Falta permiso de Accesibilidad (Ajustes del Sistema → Privacidad y Seguridad → Accesibilidad): activa OpenCode. El evento puede no haberse entregado."
}

func screensPayload() -> [[String: Any]] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 16)
    var count: UInt32 = 0
    _ = CGGetActiveDisplayList(16, &ids, &count)
    let main = CGMainDisplayID()
    var out: [[String: Any]] = []
    for i in 0..<Int(count) {
        let id = ids[i]
        let b = CGDisplayBounds(id)
        let mode = CGDisplayCopyDisplayMode(id)
        let pxW = mode?.pixelWidth ?? Int(b.width)
        let pxH = mode?.pixelHeight ?? Int(b.height)
        out.append([
            "display_id": UInt32(id),
            "main": id == main,
            "origin_x": b.origin.x,
            "origin_y": b.origin.y,
            "width": b.width,
            "height": b.height,
            "pixel_width": pxW,
            "pixel_height": pxH,
            "rotation": CGDisplayRotation(id)
        ])
    }
    return out
}

func frontmostPayload() -> [String: Any] {
    if let app = NSWorkspace.shared.frontmostApplication {
        return [
            "name": app.localizedName ?? "",
            "bundle_id": app.bundleIdentifier ?? "",
            "pid": app.processIdentifier
        ]
    }
    return [:]
}

func windowsPayload(limit: Int) -> [[String: Any]] {
    var res: [[String: Any]] = []
    var bundleCache: [Int32: String] = [:]
    let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    guard let infos = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else { return res }
    for w in infos {
        let layer = (w[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
        if layer != 0 { continue }
        let alpha = (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
        if alpha <= 0.01 { continue }
        let owner = w[kCGWindowOwnerName as String] as? String ?? ""
        let title = w[kCGWindowName as String] as? String ?? ""
        let pid = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0
        let bounds = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
        let x = (bounds["X"] as? NSNumber)?.doubleValue ?? 0
        let y = (bounds["Y"] as? NSNumber)?.doubleValue ?? 0
        let ww = (bounds["Width"] as? NSNumber)?.doubleValue ?? 0
        let hh = (bounds["Height"] as? NSNumber)?.doubleValue ?? 0
        if ww < 40 || hh < 40 { continue }
        if bundleCache[pid] == nil {
            bundleCache[pid] = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
        }
        res.append([
            "app": owner,
            "bundle_id": bundleCache[pid] ?? "",
            "title": title,
            "pid": pid,
            "window_number": (w[kCGWindowNumber as String] as? NSNumber)?.intValue ?? 0,
            "x": x, "y": y, "width": ww, "height": hh
        ])
        if res.count >= limit { break }
    }
    return res
}

// MARK: - Ventanas / protección de la interfaz del usuario

struct WinInfo {
    let number: UInt32
    let pid: Int32
    let owner: String
    let bundle: String
    let title: String
    let x: Double
    let y: Double
    let w: Double
    let h: Double
    let layer: Int
    let alpha: Double

    func contains(_ p: CGPoint) -> Bool {
        return p.x >= x && p.x < x + w && p.y >= y && p.y < y + h
    }
}

/// Apps que Nebu NUNCA controla: la interfaz desde donde el usuario lo maneja (OpenCode), Nebu mismo y el driver de terceros.
func isProtectedWindow(owner: String, bundle: String) -> Bool {
    let o = owner.lowercased()
    let b = bundle.lowercased()
    if b == "ai.opencode.desktop" || b == "local.dive.panel" || b == "com.trycua.driver" { return true }
    if b.hasPrefix("local.dive") { return true }
    if o.contains("opencode") || o == "dive" || o == "cua driver" { return true }
    return false
}

/// Ventanas auxiliares que no son interfaz real (overlays del driver, Dock, etc.): se ignoran al buscar la ventana destino.
func isIgnoredOverlay(owner: String, bundle: String) -> Bool {
    let o = owner.lowercased()
    let b = bundle.lowercased()
    if b == "com.trycua.driver" || o == "cua driver" || o == "windowmanager" || o == "dock" || o == "control center" || o == "spotlight" || o == "notification center" { return true }
    return false
}

func allWindowInfos() -> [WinInfo] {
    var out: [WinInfo] = []
    var bundleCache: [Int32: String] = [:]
    guard let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return out }
    for w in infos {
        let layer = (w[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
        let alpha = (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
        let owner = w[kCGWindowOwnerName as String] as? String ?? ""
        let title = w[kCGWindowName as String] as? String ?? ""
        let pid = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0
        let num = UInt32((w[kCGWindowNumber as String] as? NSNumber)?.intValue ?? 0)
        let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
        let x = (b["X"] as? NSNumber)?.doubleValue ?? 0
        let y = (b["Y"] as? NSNumber)?.doubleValue ?? 0
        let ww = (b["Width"] as? NSNumber)?.doubleValue ?? 0
        let hh = (b["Height"] as? NSNumber)?.doubleValue ?? 0
        if bundleCache[pid] == nil {
            bundleCache[pid] = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
        }
        out.append(WinInfo(number: num, pid: pid, owner: owner, bundle: bundleCache[pid] ?? "", title: title,
                           x: x, y: y, w: ww, h: hh, layer: layer, alpha: alpha))
    }
    return out
}

/// Ventana de app visible en el punto (coordenadas de pantalla, origen arriba-izquierda).
/// Devuelve error si el punto cae sobre una app protegida (OpenCode / Nebu).
func hitTarget(at p: CGPoint) -> (win: WinInfo?, error: String?) {
    for w in allWindowInfos() {
        guard w.layer == 0, w.alpha > 0.01, w.w >= 20, w.h >= 20 else { continue }
        guard w.contains(p) else { continue }
        if isIgnoredOverlay(owner: w.owner, bundle: w.bundle) { continue }
        if isProtectedWindow(owner: w.owner, bundle: w.bundle) {
            return (nil, "Zona protegida: (\(Int(p.x)), \(Int(p.y))) está sobre la ventana de \(w.owner). Nebu no puede hacer clic ni escribir en la interfaz de OpenCode ni en la suya propia.")
        }
        return (w, nil)
    }
    return (nil, "No hay ninguna ventana de app en (\(Int(p.x)), \(Int(p.y))).")
}

func windowInfo(number: UInt32) -> WinInfo? {
    return allWindowInfos().first(where: { $0.number == number && $0.layer == 0 && $0.alpha > 0.01 })
}

// MARK: - App destino recordada (para escribir / pulsar teclas sin tocar al usuario)

let TARGET_STATE = "/tmp/dive-input-target.json"

func saveTarget(_ w: WinInfo) {
    let obj: [String: Any] = [
        "pid": Int(w.pid), "window_number": Int(w.number), "owner": w.owner, "bundle": w.bundle,
        "title": w.title, "updated": Date().timeIntervalSince1970,
    ]
    if let d = try? JSONSerialization.data(withJSONObject: obj) {
        try? d.write(to: URL(fileURLWithPath: TARGET_STATE), options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: TARGET_STATE)
    }
}

func saveTargetRaw(pid: Int32, owner: String, bundle: String, windowNumber: UInt32 = 0, title: String = "") {
    let obj: [String: Any] = [
        "pid": Int(pid), "window_number": Int(windowNumber), "owner": owner, "bundle": bundle,
        "title": title, "updated": Date().timeIntervalSince1970,
    ]
    if let d = try? JSONSerialization.data(withJSONObject: obj) {
        try? d.write(to: URL(fileURLWithPath: TARGET_STATE), options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: TARGET_STATE)
    }
}

let READ_ONLY_FLAG = NSHomeDirectory() + "/skydive/state/read-only"
func ensureNotReadOnly() {
    if FileManager.default.fileExists(atPath: READ_ONLY_FLAG) {
        fail("Modo solo lectura activo: Nebu no hace clic, no escribe ni pulsa teclas. Desactívalo en el Centro de control.")
    }
}

func loadTarget() -> [String: Any]? {
    guard let d = try? Data(contentsOf: URL(fileURLWithPath: TARGET_STATE)),
          let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
    if let ts = o["updated"] as? Double, Date().timeIntervalSince1970 - ts > 180 { return nil }
    return o
}

func appLabel(pid: Int32) -> (name: String, bundle: String) {
    if let app = NSRunningApplication(processIdentifier: pid) {
        return (app.localizedName ?? "", app.bundleIdentifier ?? "")
    }
    return ("", "")
}

func failProtected(_ name: String) -> Never {
    fail("La app destino es \(name), que está protegida: Nebu no hace clic, no escribe ni pulsa teclas en OpenCode ni en Nebu mismo. Trabaja en otra app.")
}

func resolveTargetPid(_ a: [String: Any]) -> (pid: Int32, label: String) {
    // 1) pid explícito
    if let n = a["pid"] as? NSNumber {
        let pid = n.int32Value
        guard NSRunningApplication(processIdentifier: pid) != nil else { fail("El pid \(pid) no está corriendo.") }
        let (name, bundle) = appLabel(pid: pid)
        if isProtectedWindow(owner: name, bundle: bundle) { failProtected(name.isEmpty ? bundle : name) }
        return (pid, name)
    }
    // 2) app / nombre / bundle explícito
    for key in ["app", "name", "bundle_id"] {
        if let raw = a[key] as? String, !raw.trimmingCharacters(in: .whitespaces).isEmpty {
            let rawL = raw.lowercased()
            let needle = rawL.replacingOccurrences(of: ".app", with: "").replacingOccurrences(of: "com.apple.", with: "")
            if isProtectedWindow(owner: needle, bundle: raw) { failProtected(raw) }
            // Puntúa apps reales; ignora procesos auxiliares (Dock Extra, Helpers, XPC como "Dock Extra (ChatGPT.app)").
            func appScore(_ app: NSRunningApplication) -> Int {
                if app.activationPolicy == .prohibited { return -1 }
                let nm = (app.localizedName ?? "").lowercased()
                let bd = (app.bundleIdentifier ?? "").lowercased()
                let exe = (app.executableURL?.lastPathComponent ?? "").lowercased()
                let path = app.executableURL?.path.lowercased() ?? ""
                if nm.hasPrefix("dock extra") || path.contains("/xpcservices/") || path.contains("/helpers/") { return -1 }
                if bd.contains("dock.external") || bd.contains("safariplatformsupport") || bd.contains("appkit.xpc") { return -1 }
                let rawNoApp = rawL.replacingOccurrences(of: ".app", with: "")
                var score = 0
                if nm == rawNoApp || nm == rawL || nm == needle { score = 100 }
                if bd == rawL || bd == needle { score = max(score, 98) }
                if exe == rawNoApp || exe == needle { score = max(score, 95) }
                if score == 0 {
                    if nm.hasPrefix(needle) && needle.count >= 3 { score = max(score, 70) }
                    if bd.contains(needle) { score = max(score, 60) }
                    if nm.contains(needle) { score = max(score, 50) }
                    if exe.contains(needle) { score = max(score, 40) }
                }
                if score > 0 && app.activationPolicy == .regular { score += 20 }
                if score > 0 && nm.contains("(") && nm.contains(".app") { score -= 60 }
                return score
            }
            let ranked = NSWorkspace.shared.runningApplications.map { (app: $0, score: appScore($0)) }.filter { $0.score > 0 }
            if let best = ranked.max(by: { $0.score < $1.score }) {
                let app = best.app
                let (name, bundle) = appLabel(pid: app.processIdentifier)
                if isProtectedWindow(owner: name, bundle: bundle) { failProtected(name) }
                return (app.processIdentifier, name)
            }
            fail("No encontré una app corriendo que coincida con '\(raw)'.")
        }
    }
    // 3) última app donde Nebu hizo clic / abrió (si sigue viva y es reciente)
    if let st = loadTarget(), let n = st["pid"] as? NSNumber {
        let pid = n.int32Value
        if NSRunningApplication(processIdentifier: pid) != nil {
            let (name, bundle) = appLabel(pid: pid)
            if isProtectedWindow(owner: name, bundle: bundle) { failProtected(name) }
            return (pid, name)
        }
    }
    // 4) app en primer plano, solo si NO es protegida
    if let app = NSWorkspace.shared.frontmostApplication {
        let pid = app.processIdentifier
        let (name, bundle) = appLabel(pid: pid)
        if isProtectedWindow(owner: name, bundle: bundle) {
            fail("La app en primer plano es \(name.isEmpty ? bundle : name), que está protegida: no escribo ni pulso teclas ahí. Primero haz clic en la ventana de la app destino (o usa open_app) y reintenta.")
        }
        return (pid, name)
    }
    fail("No hay app destino. Abre una app o haz clic en una ventana primero.")
}

// MARK: - Envío de eventos dirigidos a un proceso (sin mover el cursor del usuario)

typealias PostToPidFn = @convention(c) (pid_t, CGEvent) -> Void
typealias SetWinLocFn = @convention(c) (CGEvent, CGPoint) -> Void
typealias SetIntFieldFn = @convention(c) (CGEvent, UInt32, Int64) -> Void

let skyLoaded: Bool = {
    dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_GLOBAL) != nil
}()
func skySym<T>(_ name: String, _ type: T.Type) -> T? {
    _ = skyLoaded
    guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
    return unsafeBitCast(p, to: T.self)
}
let skyPost: PostToPidFn? = skySym("SLEventPostToPid", PostToPidFn.self)
let skySetWinLoc: SetWinLocFn? = skySym("CGEventSetWindowLocation", SetWinLocFn.self)
let skySetInt: SetIntFieldFn? = skySym("SLEventSetIntegerValueField", SetIntFieldFn.self)

let EVENT_TAG: Int64 = 0x44495645
func tagEvent(_ e: CGEvent) {
    e.setIntegerValueField(.eventSourceUserData, value: EVENT_TAG)
}

func gestureId() -> Int64 {
    return Int64(Date().timeIntervalSince1970 * 1_000_000) % 1_000_000_000
}

enum MouseButton {
    case left, right, middle
    var downType: CGEventType {
        switch self { case .left: return .leftMouseDown; case .right: return .rightMouseDown; case .middle: return .otherMouseDown }
    }
    var upType: CGEventType {
        switch self { case .left: return .leftMouseUp; case .right: return .rightMouseUp; case .middle: return .otherMouseUp }
    }
    var dragType: CGEventType {
        switch self { case .left: return .leftMouseDragged; case .right: return .rightMouseDragged; case .middle: return .otherMouseDragged }
    }
    var cgButton: CGMouseButton {
        switch self { case .left: return .left; case .right: return .right; case .middle: return .center }
    }
    var number: Int64 {
        switch self { case .left: return 0; case .right: return 1; case .middle: return 2 }
    }
    static func parse(_ s: String?) -> MouseButton {
        switch (s ?? "left").lowercased() {
        case "right", "derecho", "der": return .right
        case "middle", "center", "central", "medio": return .middle
        default: return .left
        }
    }
}

let offScreen = CGPoint(x: -1, y: -1)
let offLocal = CGPoint(x: -10000, y: -10000)

/// Publica un evento de mouse dirigido SOLO a la app destino (pid + ventana), con el mismo formato que un clic real.
/// No usa el tap HID global: el cursor del usuario no se mueve ni se oculta y el foco del usuario no cambia.
func postMouseEvent(_ pid: Int32, _ type: CGEventType, at pt: CGPoint, win: WinInfo, local: CGPoint,
                    button: MouseButton, clickState: Int64, phase: Int64, gesture: Int64,
                    flags: CGEventFlags, source: CGEventSource) {
    guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: pt, mouseButton: button.cgButton) else { return }
    e.flags = flags
    if let set = skySetInt {
        if phase != 0 { set(e, 0, phase) }
        if let loc = skySetWinLoc { loc(e, local) }
        set(e, 51, Int64(win.number))
        set(e, 91, Int64(win.number))
        set(e, 92, Int64(win.number))
        set(e, 1, clickState)
        set(e, 3, button.number)
        set(e, 7, 3)
        set(e, 58, gesture)
        set(e, 40, Int64(pid))
    } else {
        e.setIntegerValueField(.mouseEventClickState, value: clickState)
        e.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(win.number))
        e.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(win.number))
    }
    tagEvent(e)
    if let post = skyPost { post(pid, e) } else { e.postToPid(pid) }
}

func mouseLocal(_ pt: CGPoint, _ w: WinInfo) -> CGPoint {
    return CGPoint(x: pt.x - w.x, y: pt.y - w.y)
}

/// Clic de fondo en (x,y) sobre la ventana visible de una app NO protegida (sin tocar el cursor del usuario).
@discardableResult
func performBackgroundClick(at pt: CGPoint, button: MouseButton, count: Int, flags: CGEventFlags) -> (win: WinInfo?, err: String?) {
    let (maybeWin, err) = hitTarget(at: pt)
    guard let w = maybeWin else { return (nil, err ?? "Sin ventana destino.") }
    let pid = w.pid
    let source = CGEventSource(stateID: .hidSystemState)!
    let g = gestureId()
    let local = mouseLocal(pt, w)
    // 1) mover (interno de la app) 2) clic "primer" fuera de pantalla que Chromium/AppKit necesitan para aceptar el gesto 3) clic real
    postMouseEvent(pid, .mouseMoved, at: pt, win: w, local: local, button: .left, clickState: 0, phase: 2, gesture: g, flags: [], source: source)
    usleep(10000)
    postMouseEvent(pid, .leftMouseDown, at: offScreen, win: w, local: offLocal, button: .left, clickState: 1, phase: 1, gesture: g, flags: [], source: source)
    usleep(1000)
    postMouseEvent(pid, .leftMouseUp, at: offScreen, win: w, local: offLocal, button: .left, clickState: 1, phase: 2, gesture: g, flags: [], source: source)
    usleep(45000)
    for i in 1...count {
        let cs = Int64(i)
        postMouseEvent(pid, button.downType, at: pt, win: w, local: local, button: button, clickState: cs, phase: 3, gesture: g, flags: flags, source: source)
        usleep(30000)
        postMouseEvent(pid, button.upType, at: pt, win: w, local: local, button: button, clickState: cs, phase: 3, gesture: g, flags: flags, source: source)
        if i < count { usleep(55000) }
    }
    usleep(50000)
    saveTarget(w)
    return (w, nil)
}

/// Clic / doble clic / clic derecho en (x,y) sobre la ventana visible de una app NO protegida.
func doClick(_ a: [String: Any]) {
    ensureNotReadOnly()
    let pt = CGPoint(x: requireDbl(a, "x"), y: requireDbl(a, "y"))
    let button = MouseButton.parse(str(a, "button"))
    let count = max(1, min(3, intv(a, "count") ?? 1))
    let flags = flagsFrom(a)
    let (w, err) = performBackgroundClick(at: pt, button: button, count: count, flags: flags)
    guard let w = w else { fail(err ?? "Sin ventana destino.") }
    var res: [String: Any] = ["ok": true, "x": pt.x, "y": pt.y, "count": count, "button": "\(button)",
                              "target": ["app": w.owner, "bundle_id": w.bundle, "pid": Int(w.pid), "window_number": Int(w.number), "title": w.title],
                              "cursor_moved": false]
    if skyPost == nil { res["warning"] = "SkyLight no disponible; el evento se envió por CGEvent.postToPid (algunas apps pueden ignorarlo)." }
    emit(res)
}

func doDrag(_ a: [String: Any]) {
    ensureNotReadOnly()
    let sx = requireDbl(a, "from_x"), sy = requireDbl(a, "from_y")
    let ex = requireDbl(a, "to_x"), ey = requireDbl(a, "to_y")
    let button = MouseButton.parse(str(a, "button"))
    let flags = flagsFrom(a)
    let durMs = max(80.0, min(10000.0, dbl(a, "duration_ms") ?? 400.0))
    let steps = max(8, Int(durMs / 12.0))
    let start = CGPoint(x: sx, y: sy), end = CGPoint(x: ex, y: ey)
    let (maybeWin, err) = hitTarget(at: start)
    guard let w = maybeWin else { fail(err ?? "Sin ventana destino en el punto inicial.") }
    let pid = w.pid
    let source = CGEventSource(stateID: .hidSystemState)!
    let g = gestureId()
    postMouseEvent(pid, .mouseMoved, at: start, win: w, local: mouseLocal(start, w), button: .left, clickState: 0, phase: 2, gesture: g, flags: [], source: source)
    usleep(15000)
    postMouseEvent(pid, .leftMouseDown, at: offScreen, win: w, local: offLocal, button: .left, clickState: 1, phase: 1, gesture: g, flags: [], source: source)
    usleep(1000)
    postMouseEvent(pid, .leftMouseUp, at: offScreen, win: w, local: offLocal, button: .left, clickState: 1, phase: 2, gesture: g, flags: [], source: source)
    usleep(100000)
    postMouseEvent(pid, button.downType, at: start, win: w, local: mouseLocal(start, w), button: button, clickState: 1, phase: 3, gesture: g, flags: flags, source: source)
    usleep(40000)
    for i in 1...steps {
        let t = Double(i) / Double(steps)
        let p = CGPoint(x: sx + (ex - sx) * t, y: sy + (ey - sy) * t)
        postMouseEvent(pid, button.dragType, at: p, win: w, local: mouseLocal(p, w), button: button, clickState: 1, phase: 3, gesture: g, flags: flags, source: source)
        usleep(UInt32(durMs * 1000.0 / Double(steps)))
    }
    usleep(30000)
    postMouseEvent(pid, button.upType, at: end, win: w, local: mouseLocal(end, w), button: button, clickState: 1, phase: 3, gesture: g, flags: flags, source: source)
    usleep(120000)
    saveTarget(w)
    emit(["ok": true, "from": [sx, sy], "to": [ex, ey], "target": ["app": w.owner, "bundle_id": w.bundle, "pid": Int(pid), "window_number": Int(w.number)], "cursor_moved": false])
}

func doScroll(_ a: [String: Any]) {
    ensureNotReadOnly()
    let dy = Int32((dbl(a, "dy") ?? 0).rounded())
    let dx = Int32((dbl(a, "dx") ?? 0).rounded())
    if dy == 0 && dx == 0 { fail("Indica 'dy' (vertical) y/o 'dx' (horizontal) distintos de 0") }
    var w: WinInfo? = nil
    var pt = CGPoint(x: 0, y: 0)
    if let x = dbl(a, "x"), let y = dbl(a, "y") {
        pt = CGPoint(x: x, y: y)
        let (mw, err) = hitTarget(at: pt)
        guard let mw = mw else { fail(err ?? "Sin ventana destino en el punto.") }
        w = mw
    } else if let st = loadTarget(), let n = st["window_number"] as? NSNumber, let mw = windowInfo(number: UInt32(n.intValue)) {
        w = mw
        pt = CGPoint(x: mw.x + mw.w / 2, y: mw.y + mw.h / 2)
    } else {
        fail("Indica x,y o haz clic primero en la app destino para hacer scroll.")
    }
    guard let win = w else { fail("Ventana destino no disponible.") }
    let pid = win.pid
    guard let e = CGEvent(scrollWheelEvent2Source: CGEventSource(stateID: .hidSystemState)!, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0) else {
        fail("No se pudo crear el evento de scroll")
    }
    e.location = pt
    if let set = skySetInt {
        if let loc = skySetWinLoc { loc(e, mouseLocal(pt, win)) }
        set(e, 51, Int64(win.number)); set(e, 91, Int64(win.number)); set(e, 92, Int64(win.number))
        set(e, 58, gestureId()); set(e, 40, Int64(pid))
    }
    tagEvent(e)
    if let post = skyPost { post(pid, e) } else { e.postToPid(pid) }
    usleep(120000)
    saveTarget(win)
    emit(["ok": true, "dy": dy, "dx": dx, "target": ["app": win.owner, "bundle_id": win.bundle, "pid": Int(pid), "window_number": Int(win.number)], "cursor_moved": false])
}

// MARK: - Teclado dirigido a la app destino

let keyCodeMap: [String: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
    "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
    "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29,
    "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
    "return": 36, "enter": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44,
    "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, " ": 49, "`": 50,
    "delete": 51, "backspace": 51, "escape": 53, "esc": 53,
    "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101,
    "f10": 109, "f11": 103, "f12": 111,
    "home": 115, "pageup": 116, "forward_delete": 117, "delete_forward": 117,
    "end": 119, "pagedown": 121, "left": 123, "right": 124, "down": 125, "up": 126,
    "arrow_left": 123, "arrow_right": 124, "arrow_down": 125, "arrow_up": 126
]

func doKey(_ a: [String: Any]) {
    ensureNotReadOnly()
    guard let rawKey = str(a, "key"), !rawKey.isEmpty else { fail("Falta 'key' (ej: 'return', 'tab', 'c', 'f5')") }
    var name = rawKey.lowercased()
    var flags = flagsFrom(a)
    if rawKey.count == 1, let scalar = rawKey.unicodeScalars.first, CharacterSet.uppercaseLetters.contains(scalar) {
        name = rawKey.lowercased()
        flags.insert(.maskShift)
    }
    guard let code = keyCodeMap[name] else {
        fail("Tecla no reconocida: '\(rawKey)'. Usa nombres como return, tab, escape, backspace, delete, left, right, up, down, space, home, end, pageup, pagedown, f1..f12 o un carácter.")
    }
    let (pid, label) = resolveTargetPid(a)
    let source = CGEventSource(stateID: .hidSystemState)!
    guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
          let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else {
        fail("No se pudo crear el evento de teclado")
    }
    down.flags = flags; up.flags = flags
    tagEvent(down); tagEvent(up)
    if let post = skyPost { post(pid, down); usleep(22000); post(pid, up) } else { down.postToPid(pid); usleep(22000); up.postToPid(pid) }
    usleep(60000)
    emit(["ok": true, "key": name, "target": ["app": label, "pid": Int(pid)], "cursor_moved": false])
}

func doType(_ a: [String: Any]) {
    ensureNotReadOnly()
    guard let text = str(a, "text") else { fail("Falta 'text'") }
    if text.isEmpty { emit(["ok": true, "typed": 0]); return }
    let (pid, label) = resolveTargetPid(a)
    let source = CGEventSource(stateID: .hidSystemState)!
    let units = Array(text.utf16)
    var i = 0
    let chunkSize = 16
    var posted = 0
    while i < units.count {
        var n = min(chunkSize, units.count - i)
        if i + n < units.count {
            let last = units[i + n - 1]
            if last >= 0xD800 && last <= 0xDBFF { n += 1 }
        }
        let chunk = Array(units[i..<(i + n)])
        if let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true) {
            chunk.withUnsafeBufferPointer { buf in
                down.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: buf.baseAddress)
            }
            down.flags = []
            tagEvent(down)
            if let post = skyPost { post(pid, down) } else { down.postToPid(pid) }
        }
        if let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) {
            up.flags = []
            tagEvent(up)
            if let post = skyPost { post(pid, up) } else { up.postToPid(pid) }
        }
        posted += n
        i += n
        usleep(9000)
    }
    usleep(60000)
    emit(["ok": true, "typed_utf16_units": posted, "chars": text.count, "target": ["app": label, "pid": Int(pid)], "cursor_moved": false])
}

/// Compatibilidad: Nebu ya no mueve el cursor del sistema; el cursor visible es solo el overlay de Nebu.
func doMove(_ a: [String: Any]) {
    let pt = CGPoint(x: requireDbl(a, "x"), y: requireDbl(a, "y"))
    emit(["ok": true, "x": pt.x, "y": pt.y, "cursor_moved": false, "note": "Nebu no mueve el cursor del usuario."])
}

// MARK: - Accesibilidad (AX): leer elementos y pulsar por texto/rol sin tocar el cursor

let AX_REGISTRY = "/tmp/dive-ax-registry.json"
let AX_INTERESTING: Set<String> = [
    "AXButton", "AXLink", "AXTextField", "AXTextArea", "AXSearchField", "AXComboBox",
    "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuItem", "AXMenuButton",
    "AXSlider", "AXIncrementor", "AXDisclosureTriangle", "AXSwitch", "AXToggle"
]
let AX_TEXT_ROLES: Set<String> = ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox"]

func axAttr(_ el: AXUIElement, _ name: String) -> AnyObject? {
    var v: AnyObject?
    let r = AXUIElementCopyAttributeValue(el, name as CFString, &v)
    return r == .success ? v : nil
}
func axString(_ el: AXUIElement, _ name: String) -> String {
    guard let v = axAttr(el, name) else { return "" }
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return n.stringValue }
    return ""
}
func axBool(_ el: AXUIElement, _ name: String) -> Bool? {
    guard let v = axAttr(el, name) else { return nil }
    if let n = v as? NSNumber { return n.boolValue }
    return nil
}
func axChildren(_ el: AXUIElement) -> [AXUIElement] {
    if let arr = axAttr(el, "AXChildren") as? [AXUIElement] { return arr }
    return []
}
func axFrame(_ el: AXUIElement) -> (x: Double, y: Double, w: Double, h: Double)? {
    guard let pv = axAttr(el, "AXPosition"), let sv = axAttr(el, "AXSize") else { return nil }
    guard CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID() else { return nil }
    var p = CGPoint.zero
    var s = CGSize.zero
    if AXValueGetValue(pv as! AXValue, .cgPoint, &p), AXValueGetValue(sv as! AXValue, .cgSize, &s) {
        return (Double(p.x), Double(p.y), Double(s.width), Double(s.height))
    }
    return nil
}
func axActions(_ el: AXUIElement) -> [String] {
    var names: CFArray?
    if AXUIElementCopyActionNames(el, &names) == .success, let arr = names as? [String] { return arr }
    return []
}
func axLabelOf(_ el: AXUIElement, role: String) -> String {
    for key in ["AXTitle", "AXDescription", "AXPlaceholderValue", "AXIdentifier"] {
        let s = axString(el, key).trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.isEmpty { return s }
    }
    if role == "AXStaticText" || AX_TEXT_ROLES.contains(role) {
        let s = axString(el, "AXValue").trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.isEmpty { return s }
    }
    return ""
}
func axWindowRoots(_ appEl: AXUIElement) -> [AXUIElement] {
    if let wins = axAttr(appEl, "AXWindows") as? [AXUIElement], !wins.isEmpty { return wins }
    if let fw = axAttr(appEl, "AXFocusedWindow") {
        return [fw as! AXUIElement]
    }
    return []
}

struct AXEntry {
    let index: Int
    let path: [Int]
    let role: String
    let label: String
    let value: String
    let enabled: Bool
    let x: Double
    let y: Double
    let w: Double
    let h: Double
    let actions: [String]
}

func axScan(pid: Int32, maxNodes: Int = 500, maxEntries: Int = 90, query: String = "") -> (app: String, entries: [AXEntry], texts: [String]) {
    let appEl = AXUIElementCreateApplication(pid)
    // Electron/Chromium: activar el árbol de accesibilidad manual si hace falta
    AXUIElementSetAttributeValue(appEl, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    AXUIElementSetAttributeValue(appEl, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    let roots = axWindowRoots(appEl)
    let q = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    var entries: [AXEntry] = []
    var texts: [String] = []
    var seenTexts = Set<String>()
    var visited = 0
    var nextIndex = 0
    var winIdx = 0
    for root in roots {
        if winIdx >= 2 || visited >= maxNodes { break }
        let wi = winIdx
        winIdx += 1
        func walk(_ el: AXUIElement, _ path: [Int], _ depth: Int) {
            if visited >= maxNodes || entries.count >= maxEntries { return }
            visited += 1
            let role = axString(el, "AXRole")
            let enabled = axBool(el, "AXEnabled") ?? true
            let label = axLabelOf(el, role: role)
            let inputVal = AX_TEXT_ROLES.contains(role) || role == "AXStaticText" ? axString(el, "AXValue").trimmingCharacters(in: .whitespacesAndNewlines) : ""
            if role == "AXStaticText" {
                let s = inputVal.isEmpty ? label : inputVal
                if !s.isEmpty && s.count <= 260 && !seenTexts.contains(s) && texts.count < 90 {
                    seenTexts.insert(s)
                    texts.append(s)
                }
            }
            if AX_INTERESTING.contains(role), let f = axFrame(el), f.w > 0, f.h > 0 {
                if q.isEmpty || label.lowercased().contains(q) || inputVal.lowercased().contains(q) {
                    let acts = axActions(el)
                    let trunc = String(label.prefix(160))
                    let val = inputVal == label ? "" : String(inputVal.prefix(160))
                    entries.append(AXEntry(index: nextIndex, path: path, role: role, label: trunc, value: val,
                                           enabled: enabled, x: f.x, y: f.y, w: f.w, h: f.h, actions: acts))
                    nextIndex += 1
                }
            }
            if depth >= 14 { return }
            let kids = axChildren(el)
            for (i, k) in kids.enumerated() {
                if visited >= maxNodes || entries.count >= maxEntries { break }
                walk(k, path + [i], depth + 1)
            }
        }
        walk(root, [wi], 0)
    }
    let appName = NSRunningApplication(processIdentifier: pid)?.localizedName ?? ""
    return (appName, entries, texts)
}

func saveAXRegistry(pid: Int32, app: String, entries: [AXEntry]) {
    let obj: [String: Any] = [
        "pid": Int(pid), "app": app, "ts": Date().timeIntervalSince1970,
        "entries": entries.map { ["index": $0.index, "path": $0.path, "role": $0.role, "label": $0.label] as [String: Any] }
    ]
    if let d = try? JSONSerialization.data(withJSONObject: obj) {
        try? d.write(to: URL(fileURLWithPath: AX_REGISTRY), options: .atomic)
    }
}
func loadAXRegistry() -> [String: Any]? {
    guard let d = try? Data(contentsOf: URL(fileURLWithPath: AX_REGISTRY)),
          let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
    if let ts = o["ts"] as? Double, Date().timeIntervalSince1970 - ts > 180 { return nil }
    return o
}
func elementAtPath(pid: Int32, path: [Int]) -> AXUIElement? {
    let appEl = AXUIElementCreateApplication(pid)
    let wins = axWindowRoots(appEl)
    guard let first = path.first, first >= 0, first < wins.count else { return nil }
    var cur = wins[first]
    for idx in path.dropFirst() {
        let ch = axChildren(cur)
        guard idx >= 0, idx < ch.count else { return nil }
        cur = ch[idx]
    }
    return cur
}

func findAXElement(pid: Int32, label: String, role: String?) -> AXEntry? {
    let res = axScan(pid: pid, maxNodes: 1000, maxEntries: 200, query: "")
    let q = label.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    var best: AXEntry?
    var bestScore = 0
    for e in res.entries {
        if let r = role, !r.isEmpty, e.role.lowercased() != r.lowercased() { continue }
        let l = e.label.lowercased()
        let v = e.value.lowercased()
        var score = 0
        if l == q { score = 100 }
        else if l.contains(q) { score = 70 }
        else if l.count >= 3 && q.contains(l) { score = 45 }
        else if v.contains(q) { score = 30 }
        if score == 0 { continue }
        if e.enabled { score += 5 }
        if score > bestScore { bestScore = score; best = e }
    }
    return best
}

func doAxTree(_ a: [String: Any]) {
    let (pid, label) = resolveTargetPid(a)
    let maxNodes = max(60, min(1500, intv(a, "max_nodes") ?? 520))
    let query = str(a, "query") ?? ""
    let scan = axScan(pid: pid, maxNodes: maxNodes, maxEntries: 100, query: query)
    saveAXRegistry(pid: pid, app: scan.app, entries: scan.entries)
    var lines: [String] = []
    for e in scan.entries {
        var line = "[\(e.index)] \(e.role) \"\(e.label)\""
        if !e.value.isEmpty { line += " val=\"\(e.value)\"" }
        if !e.enabled { line += " (deshabilitado)" }
        if !e.actions.isEmpty { line += " {\(e.actions.joined(separator: ","))}" }
        line += " @\(Int(e.x)),\(Int(e.y)) \(Int(e.w))x\(Int(e.h))"
        lines.append(line)
    }
    let text = String(scan.texts.joined(separator: " · ").prefix(4000))
    var res: [String: Any] = ["ok": true, "app": scan.app, "pid": Int(pid), "target": label,
                              "count": scan.entries.count, "elements": lines, "text": text, "cursor_moved": false]
    if scan.entries.isEmpty { res["note"] = "La app no expone elementos accesibles (canvas/WebGL). Usa screenshot y click por coordenadas." }
    emit(res)
}

func doAxFind(_ a: [String: Any]) {
    let (pid, label) = resolveTargetPid(a)
    let query = (str(a, "text") ?? str(a, "label") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let role = str(a, "role")
    if query.isEmpty { fail("Indica text/label a buscar.") }
    let res = axScan(pid: pid, maxNodes: 1200, maxEntries: 240, query: "")
    let q = query.lowercased()
    var matches: [[String: Any]] = []
    for e in res.entries {
        if let r = role, !r.isEmpty, e.role.lowercased() != r.lowercased() { continue }
        if e.label.lowercased().contains(q) || e.value.lowercased().contains(q) {
            matches.append(["role": e.role, "label": e.label, "value": e.value, "enabled": e.enabled,
                            "x": e.x + e.w / 2, "y": e.y + e.h / 2, "w": e.w, "h": e.h])
            if matches.count >= 15 { break }
        }
    }
    let textHits = res.texts.filter { $0.lowercased().contains(q) }.count
    emit(["ok": true, "app": res.app, "pid": Int(pid), "target": label, "query": query,
          "count": matches.count, "text_hits": textHits, "matches": matches])
}

/// Describe qué hay exactamente en un punto de pantalla antes de hacer clic:
/// ventana destino, si cae en la barra de título y el elemento de accesibilidad bajo el punto.
func doProbePoint(_ a: [String: Any]) {
    let pt = CGPoint(x: requireDbl(a, "x"), y: requireDbl(a, "y"))
    let (maybeWin, err) = hitTarget(at: pt)
    guard let w = maybeWin else { fail(err ?? "Sin ventana destino en el punto.") }
    var res: [String: Any] = [
        "ok": true, "x": pt.x, "y": pt.y,
        "window": ["app": w.owner, "bundle_id": w.bundle, "pid": Int(w.pid), "window_number": Int(w.number),
                   "title": w.title, "x": w.x, "y": w.y, "width": w.w, "height": w.h],
        "local": ["x": pt.x - w.x, "y": pt.y - w.y],
        "in_titlebar": pt.y <= w.y + 32.0,
        "cursor_moved": false
    ]
    let sys = AXUIElementCreateSystemWide()
    var elRef: AXUIElement?
    if AXUIElementCopyElementAtPosition(sys, Float(pt.x), Float(pt.y), &elRef) == .success, let el = elRef {
        let role = axString(el, "AXRole")
        let subrole = axString(el, "AXSubrole")
        let title = axString(el, "AXTitle").trimmingCharacters(in: .whitespacesAndNewlines)
        let desc = axString(el, "AXDescription").trimmingCharacters(in: .whitespacesAndNewlines)
        let value = axString(el, "AXValue").trimmingCharacters(in: .whitespacesAndNewlines)
        let placeholder = axString(el, "AXPlaceholderValue").trimmingCharacters(in: .whitespacesAndNewlines)
        let help = axString(el, "AXHelp").trimmingCharacters(in: .whitespacesAndNewlines)
        var label = ""
        for cand in [title, desc, placeholder, value, help] where !cand.isEmpty { label = cand; break }
        var ed: [String: Any] = ["role": role, "subrole": subrole, "label": String(label.prefix(180)),
                                 "title": String(title.prefix(180)), "value": String(value.prefix(180)),
                                 "placeholder": String(placeholder.prefix(180)), "actions": axActions(el)]
        if let f = axFrame(el) { ed["frame"] = ["x": f.x, "y": f.y, "w": f.w, "h": f.h] }
        if label.isEmpty {
            var cur = el
            for _ in 0..<4 {
                guard let pv = axAttr(cur, "AXParent") else { break }
                let p = pv as! AXUIElement
                let t = axString(p, "AXTitle").trimmingCharacters(in: .whitespacesAndNewlines)
                let d = axString(p, "AXDescription").trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty || !d.isEmpty { ed["parent_label"] = String((!t.isEmpty ? t : d).prefix(180)); break }
                cur = p
            }
        }
        res["element"] = ed
        res["generic_element"] = (role == "AXWindow" || role == "AXGroup" || role == "AXApplication" || role == "AXUnknown")
    } else {
        res["element"] = NSNull()
        res["generic_element"] = true
    }
    emit(res)
}

func doClickElement(_ a: [String: Any]) {
    ensureNotReadOnly()
    var pid: Int32 = 0
    var el: AXUIElement?
    var info: (role: String, label: String) = ("", "")
    var win0: WinInfo?
    // 1) índice de la última llamada ax_tree
    if let n = a["index"] as? NSNumber, let reg = loadAXRegistry(),
       let rpid = reg["pid"] as? NSNumber, let entries = reg["entries"] as? [[String: Any]] {
        let idx = n.intValue
        if let e = entries.first(where: { ($0["index"] as? NSNumber)?.intValue == idx }) {
            pid = rpid.int32Value
            let (name, bundle) = appLabel(pid: pid)
            if isProtectedWindow(owner: name, bundle: bundle) { failProtected(name.isEmpty ? bundle : name) }
            if let path = e["path"] as? [Int], let element = elementAtPath(pid: pid, path: path) {
                let role = axString(element, "AXRole")
                let label = axLabelOf(element, role: role)
                let regRole = (e["role"] as? String) ?? ""
                let regLabel = (e["label"] as? String) ?? ""
                if role == regRole || (!label.isEmpty && label.lowercased() == regLabel.lowercased()) || regLabel.isEmpty {
                    el = element
                    info = (role, label.isEmpty ? regLabel : label)
                }
            }
        }
    }
    // 2) búsqueda por label/texto/rol
    if el == nil {
        let labelQuery = (str(a, "label") ?? str(a, "text") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if labelQuery.isEmpty && a["index"] != nil {
            fail("El elemento del índice ya no existe o la interfaz cambió. Vuelve a llamar ax_tree.")
        }
        if labelQuery.isEmpty { fail("Indica index (de ax_tree) o label/role a pulsar.") }
        if a["app"] != nil || a["name"] != nil || a["bundle_id"] != nil || a["pid"] != nil {
            (pid, _) = resolveTargetPid(a)
        } else if let reg = loadAXRegistry(), let rpid = reg["pid"] as? NSNumber {
            pid = rpid.int32Value
            let (name, bundle) = appLabel(pid: pid)
            if isProtectedWindow(owner: name, bundle: bundle) { failProtected(name.isEmpty ? bundle : name) }
        } else {
            (pid, _) = resolveTargetPid(a)
        }
        let (name, bundle) = appLabel(pid: pid)
        if isProtectedWindow(owner: name, bundle: bundle) { failProtected(name.isEmpty ? bundle : name) }
        guard let hit = findAXElement(pid: pid, label: labelQuery, role: str(a, "role")) else {
            fail("No encontré un elemento accesible que coincida con \"\(labelQuery)\" en \(name). Usa ax_tree para ver los elementos disponibles.")
        }
        guard let element = elementAtPath(pid: pid, path: hit.path) else {
            fail("No pude localizar el elemento \"\(labelQuery)\" en la interfaz actual.")
        }
        el = element
        info = (hit.role, hit.label)
    }
    guard let element = el else { fail("No pude localizar el elemento en la interfaz actual. Vuelve a llamar ax_tree.") }
    let role = info.role.isEmpty ? axString(element, "AXRole") : info.role
    let acts = axActions(element)
    var method = ""
    var ok = false
    if AX_TEXT_ROLES.contains(role) {
        let r = AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        if r == .success { method = "focus"; ok = true }
    } else if acts.contains("AXPress") {
        let r = AXUIElementPerformAction(element, kAXPressAction as CFString)
        if r == .success { method = "AXPress"; ok = true }
    } else if acts.contains("AXConfirm") {
        let r = AXUIElementPerformAction(element, "AXConfirm" as CFString)
        if r == .success { method = "AXConfirm"; ok = true }
    }
    if !ok {
        if let f = axFrame(element) {
            let pt = CGPoint(x: f.x + f.w / 2, y: f.y + f.h / 2)
            let (w, err) = performBackgroundClick(at: pt, button: .left, count: 1, flags: [])
            if let w = w { method = "background_click"; ok = true; win0 = w }
            else { fail("No pude pulsar \(role) \"\(info.label)\": \(err ?? "sin AXPress")") }
        } else {
            fail("El elemento \(role) \"\(info.label)\" no tiene AXPress ni posición en pantalla.")
        }
    }
    usleep(90000)
    let (name, bundle) = appLabel(pid: pid)
    if win0 == nil {
        win0 = allWindowInfos().first(where: { $0.pid == pid && $0.layer == 0 && $0.alpha > 0.01 })
    }
    saveTargetRaw(pid: pid, owner: name, bundle: bundle, windowNumber: win0?.number ?? 0, title: win0?.title ?? "")
    emit(["ok": true, "action": method, "element": ["role": role, "label": info.label, "actions": acts],
          "target": ["app": name, "bundle_id": bundle, "pid": Int(pid)], "cursor_moved": false])
}

// MARK: - OCR local (Vision), menús AX, traer al frente y firma de UI

func doOCR(_ a: [String: Any]) {
    // Multipantalla: si la región es una pantalla completa usamos -D <display> (1=principal, 2=secundaria…)
    let screens = screensPayload()
    let mainScreen = screens.first(where: { ($0["main"] as? Bool) == true }) ?? screens.first
    let mainW = Double(mainScreen?["width"] as? NSNumber ?? 1280)
    let mainH = Double(mainScreen?["height"] as? NSNumber ?? 800)
    let hasRegion = (a["x"] != nil || a["y"] != nil || a["w"] != nil || a["h"] != nil)
    var rx = dbl(a, "x") ?? (mainScreen?["origin_x"] as? NSNumber)?.doubleValue ?? 0
    var ry = dbl(a, "y") ?? (mainScreen?["origin_y"] as? NSNumber)?.doubleValue ?? 0
    var rw = max(20, dbl(a, "w") ?? mainW)
    var rh = max(20, dbl(a, "h") ?? mainH)
    var displayIndex: Int? = nil
    for (idx, sc) in screens.enumerated() {
        let sx = (sc["origin_x"] as? NSNumber)?.doubleValue ?? 0
        let sy = (sc["origin_y"] as? NSNumber)?.doubleValue ?? 0
        let sw = (sc["width"] as? NSNumber)?.doubleValue ?? 0
        let sh = (sc["height"] as? NSNumber)?.doubleValue ?? 0
        let sameRect = hasRegion && abs(rx - sx) <= 2 && abs(ry - sy) <= 2 && abs(rw - sw) <= 4 && abs(rh - sh) <= 4
        if sameRect || (!hasRegion && ((sc["main"] as? Bool) == true || idx == 0)) {
            rx = sx; ry = sy; rw = sw; rh = sh
            // main siempre primero en screensPayload; -D index+1 coincide con el orden (1=principal)
            displayIndex = idx + 1
            break
        }
    }
    let out = "/tmp/nebu-ocr-\(getpid()).png"
    var capArgs = ["-x", "-t", "png"]
    if let di = displayIndex {
        capArgs += ["-D", "\(di)"]
    } else if hasRegion {
        capArgs += ["-R", "\(Int(rx)),\(Int(ry)),\(Int(rw)),\(Int(rh))"]
    } else {
        capArgs += ["-D", "1"]
    }
    capArgs.append(out)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = capArgs
    do { try p.run(); p.waitUntilExit() } catch { fail("No pude capturar pantalla para OCR: \(error.localizedDescription)") }
    defer { try? FileManager.default.removeItem(atPath: out) }
    guard FileManager.default.fileExists(atPath: out),
          let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: out) as CFURL, nil),
          let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        fail("No pude leer la captura para OCR (¿falta permiso de Grabación de pantalla?).")
    }
    let req = VNRecognizeTextRequest()
    let accurate = (a["accurate"] as? Bool) ?? ((a["accurate"] as? NSNumber)?.boolValue ?? false)
    req.recognitionLevel = accurate ? .accurate : .fast
    req.usesLanguageCorrection = false
    req.recognitionLanguages = ["es-ES", "en-US"]
    let handler = VNImageRequestHandler(cgImage: cg, options: [:])
    do { try handler.perform([req]) } catch { fail("Vision OCR falló: \(error.localizedDescription)") }
    let minConf = Float(dbl(a, "min_conf") ?? 0.25)
    var items: [[String: Any]] = []
    for obs in (req.results ?? []) {
        guard let cand = obs.topCandidates(1).first, cand.confidence >= minConf else { continue }
        let bb = obs.boundingBox
        let x = rx + Double(bb.minX) * rw
        let y = ry + (1.0 - Double(bb.maxY)) * rh
        let w = Double(bb.width) * rw
        let h = Double(bb.height) * rh
        items.append(["text": cand.string, "confidence": Double(cand.confidence), "x": x, "y": y, "w": w, "h": h, "cx": x + w / 2, "cy": y + h / 2])
    }
    items.sort { a, b in
        let ay = a["y"] as! Double, by = b["y"] as! Double
        if abs(ay - by) > 6 { return ay < by }
        return (a["x"] as! Double) < (b["x"] as! Double)
    }
    emit(["ok": true, "region": ["x": rx, "y": ry, "w": rw, "h": rh], "count": items.count, "items": Array(items.prefix(150))])
}

func normMenu(_ s: String) -> String {
    return s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_CL"))
        .replacingOccurrences(of: "…", with: "").replacingOccurrences(of: "...", with: "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

func findMenuDescendant(_ parent: AXUIElement, want: String, depth: Int = 0) -> AXUIElement? {
    if depth > 4 { return nil }
    for ch in axChildren(parent) {
        let role = axString(ch, "AXRole")
        let t = normMenu(axString(ch, "AXTitle"))
        if (role == "AXMenuBarItem" || role == "AXMenuItem") && !t.isEmpty && (t == want || t.contains(want) || want.contains(t)) {
            return ch
        }
        if role == "AXMenu" || role == "AXMenuBar" {
            if let deep = findMenuDescendant(ch, want: want, depth: depth + 1) { return deep }
        }
    }
    return nil
}

func doAxMenu(_ a: [String: Any]) {
    ensureNotReadOnly()
    let (pid, label) = resolveTargetPid(a)
    var path: [String] = []
    if let arr = a["path"] as? [String] { path = arr }
    else if let s = str(a, "path") {
        path = s.components(separatedBy: CharacterSet(charactersIn: ">→")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    if path.isEmpty { fail("Indica path, ej. [\"Archivo\",\"Guardar\"] o \"Archivo > Guardar\".") }
    let appEl = AXUIElementCreateApplication(pid)
    guard let mbRaw = axAttr(appEl, "AXMenuBar") else { fail("La app \(label) no expone barra de menú accesible.") }
    var cur: AXUIElement?
    var base: AXUIElement = mbRaw as! AXUIElement
    for (i, rawComp) in path.enumerated() {
        let comp = normMenu(rawComp)
        if i > 0, let prev = cur {
            if let menu = axChildren(prev).first(where: { axString($0, "AXRole") == "AXMenu" }) { base = menu }
            else { base = prev }
        }
        guard let found = findMenuDescendant(base, want: comp) else {
            let avail = axChildren(base).prefix(15).map { axString($0, "AXTitle") }.filter { !$0.isEmpty }.joined(separator: ", ")
            fail("No encontré '\(rawComp)' en \(label). Disponibles: \(avail)")
        }
        cur = found
    }
    guard let item = cur else { fail("Menú no encontrado.") }
    let title = axString(item, "AXTitle")
    let r = AXUIElementPerformAction(item, kAXPressAction as CFString)
    if r != .success { fail("No pude pulsar el menú '\(title)' (AXPress error \(r.rawValue)).") }
    usleep(140000)
    let (name, bundle) = appLabel(pid: pid)
    let win = allWindowInfos().first(where: { $0.pid == pid && $0.layer == 0 && $0.alpha > 0.01 })
    saveTargetRaw(pid: pid, owner: name, bundle: bundle, windowNumber: win?.number ?? 0, title: win?.title ?? "")
    emit(["ok": true, "path": path, "action": "AXPress", "title": title,
          "target": ["app": name, "bundle_id": bundle, "pid": Int(pid)], "cursor_moved": false])
}

func doBringToFront(_ a: [String: Any]) {
    let (pid, label) = resolveTargetPid(a)
    guard let app = NSRunningApplication(processIdentifier: pid) else { fail("La app \(label) no está corriendo.") }
    let appEl = AXUIElementCreateApplication(pid)
    if let wins = axAttr(appEl, "AXWindows") as? [AXUIElement], let w = wins.first {
        AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementPerformAction(w, kAXRaiseAction as CFString)
    }
    _ = app.activate(options: [.activateAllWindows])
    usleep(180000)
    let (name, bundle) = appLabel(pid: pid)
    let win = allWindowInfos().first(where: { $0.pid == pid && $0.layer == 0 && $0.alpha > 0.01 })
    saveTargetRaw(pid: pid, owner: name, bundle: bundle, windowNumber: win?.number ?? 0, title: win?.title ?? "")
    var wd: [String: Any] = [:]
    if let w = win { wd = ["x": w.x, "y": w.y, "width": w.w, "height": w.h, "title": w.title, "window_number": Int(w.number)] }
    emit(["ok": true, "target": ["app": name, "bundle_id": bundle, "pid": Int(pid)], "window": wd, "cursor_moved": false])
}

func fnv1a(_ s: String) -> String {
    var h: UInt64 = 1469598103934665603
    for b in s.utf8 { h ^= UInt64(b); h = h &* 1099511628211 }
    return String(h, radix: 16)
}

/// Firma rápida del estado de la UI de una app (para verificar acciones y detectar atascos).
func doUiSig(_ a: [String: Any]) {
    var pid: Int32 = 0
    if a["app"] != nil || a["name"] != nil || a["bundle_id"] != nil || a["pid"] != nil {
        (pid, _) = resolveTargetPid(a)
    } else if let st = loadTarget(), let n = st["pid"] as? NSNumber, NSRunningApplication(processIdentifier: n.int32Value) != nil {
        pid = n.int32Value
    } else if let f = NSWorkspace.shared.frontmostApplication {
        pid = f.processIdentifier
    }
    if pid == 0 { fail("Sin app para ui_sig.") }
    let (name, bundle) = appLabel(pid: pid)
    let appEl = AXUIElementCreateApplication(pid)
    let roots = axWindowRoots(appEl)
    var parts: [String] = []
    var texts: [String] = []
    var nodes = 0
    var size = 0
    func walk(_ el: AXUIElement, _ depth: Int) {
        if nodes >= 240 || depth > 10 || size > 7000 { return }
        nodes += 1
        let role = axString(el, "AXRole")
        let title = axString(el, "AXTitle")
        var val = ""
        if AX_TEXT_ROLES.contains(role) || role == "AXStaticText" { val = axString(el, "AXValue") }
        if !title.isEmpty || !val.isEmpty {
            let item = "\(role)|\(title.prefix(80))|\(val.prefix(80))"
            parts.append(item); size += item.count
            if role == "AXStaticText" || AX_TEXT_ROLES.contains(role) {
                let t = val.isEmpty ? title : val
                if !t.isEmpty && texts.count < 24 { texts.append(String(t.prefix(90))) }
            }
        }
        if AX_INTERESTING.contains(role) || role == "AXStaticText", let f = axFrame(el) {
            parts.append("@\(Int(f.x)),\(Int(f.y)),\(Int(f.w)),\(Int(f.h))")
        }
        for k in axChildren(el) { if nodes >= 240 { break }; walk(k, depth + 1) }
    }
    for r in roots.prefix(2) { walk(r, 0) }
    let fw = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
    let win = allWindowInfos().first(where: { $0.pid == pid && $0.layer == 0 && $0.alpha > 0.01 })
    let meta = "\(bundle)|\(fw)|\(win?.title ?? "")|\(Int(win?.x ?? 0)),\(Int(win?.y ?? 0)),\(Int(win?.w ?? 0)),\(Int(win?.h ?? 0))"
    let sig = fnv1a(meta + "##" + parts.joined(separator: ";"))
    emit(["ok": true, "sig": sig, "app": name, "bundle_id": bundle, "pid": Int(pid), "nodes": nodes,
          "text": String(texts.joined(separator: " · ").prefix(280))])
}


// MARK: - OpenCode: enviar instrucciones directas al chat (capacidad dedicada)
//
// OpenCode (ai.opencode.desktop) sigue estando protegido para las herramientas genéricas
// (click/type_text/press_key/applescript). Este comando es la única vía para escribir en su
// chat: activa OpenCode, localiza el campo de mensaje por accesibilidad (AXManualAccessibility
// de Chromium), escribe el texto, pulsa Enter y verifica que el compositor quedó vacío.
// Si el usuario tenía un borrador sin enviar, lo guarda y lo restaura después de enviar.

let OPENCODE_BUNDLE = "ai.opencode.desktop"

func openCodeRunningApp() -> NSRunningApplication? {
    return NSRunningApplication.runningApplications(withBundleIdentifier: OPENCODE_BUNDLE).first
        ?? NSWorkspace.shared.runningApplications.first { ($0.bundleIdentifier ?? "").lowercased() == OPENCODE_BUNDLE }
}

func ocClean(_ s: String) -> String {
    return s.replacingOccurrences(of: "\u{200B}", with: "").replacingOccurrences(of: "\u{FEFF}", with: "")
}

func ocNorm(_ s: String) -> String {
    return ocClean(s).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
}

struct OCPrompt {
    let prompt: AXUIElement
    let windowTitle: String
    let value: String
    let frame: (x: Double, y: Double, w: Double, h: Double)?
}

func openCodeFindPrompt(pid: Int32, waitMs: Int = 0) -> OCPrompt? {
    let tries = max(1, waitMs / 70 + 2)
    for attempt in 0..<tries {
        let appEl = AXUIElementCreateApplication(pid)
        // Chromium/Electron construye el árbol AX de forma asíncrona al activarlo: forzarlo en cada intento
        // y dar un respiro inicial evita que la primera búsqueda no vea el compositor.
        AXUIElementSetAttributeValue(appEl, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(appEl, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        if attempt == 0 { usleep(40_000) }
        var best: (score: Int, prompt: AXUIElement, title: String, value: String, frame: (x: Double, y: Double, w: Double, h: Double)?)? = nil
        let wins = axWindowRoots(appEl)
        for w in wins {
            guard let wf = axFrame(w), wf.w >= 420, wf.h >= 260 else { continue }
            let wtitle = axString(w, "AXTitle")
            var candidates: [(el: AXUIElement, score: Int)] = []
            var visited = 0
            func walk(_ el: AXUIElement, _ depth: Int) {
                if visited > 1100 || depth > 40 { return }
                visited += 1
                let role = axString(el, "AXRole")
                if role == "AXTextArea" || role == "AXTextField" {
                    let desc = axString(el, "AXDescription").lowercased()
                    let ph = axString(el, "AXPlaceholderValue").lowercased()
                    let dom = axString(el, "AXDOMClassList").lowercased()
                    var score = 0
                    if desc == "prompt" { score += 100 }
                    else if desc.contains("prompt") || desc.contains("message") { score += 60 }
                    if ph.contains("seguimiento") || ph.contains("comandos") || ph.contains("contexto") || ph.contains("follow") || ph.contains("command") { score += 80 }
                    if dom.contains("prompt") || dom.contains("prosemirror") || dom.contains("editor") || dom.contains("lexical") { score += 25 }
                    if let f = axFrame(el), f.w >= 180, f.h >= 18, f.y > wf.y + wf.h * 0.45 { score += 30 }
                    if score >= 30 { candidates.append((el, score)) }
                }
                for k in axChildren(el) { walk(k, depth + 1) }
            }
            walk(w, 0)
            if let c = candidates.max(by: { $0.score < $1.score }) {
                let val = axString(c.el, "AXValue")
                let fr = axFrame(c.el)
                let total = c.score + (wf.w >= 800 ? 10 : 0)
                if best == nil || total > best!.score {
                    best = (total, c.el, wtitle, val, fr)
                }
            }
        }
        if let b = best {
            return OCPrompt(prompt: b.prompt, windowTitle: b.title, value: b.value, frame: b.frame)
        }
        if attempt + 1 < tries { usleep(70_000) }
    }
    return nil
}

func ocPromptFocused(appEl: AXUIElement, prompt: AXUIElement) -> Bool {
    if axBool(prompt, "AXFocused") == true { return true }
    if let v = axAttr(appEl, "AXFocusedUIElement") {
        let el = v as! AXUIElement
        if CFEqual(el, prompt) { return true }
        let role = axString(el, "AXRole")
        if role == "AXTextArea" { return true }
    }
    return false
}

func ocPostKey(_ pid: Int32, _ code: CGKeyCode, _ flags: CGEventFlags = []) {
    let source = CGEventSource(stateID: .hidSystemState)!
    guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
          let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else { return }
    down.flags = flags; up.flags = flags
    tagEvent(down); tagEvent(up)
    if let post = skyPost { post(pid, down); usleep(22000); post(pid, up) }
    else { down.postToPid(pid); usleep(22000); up.postToPid(pid) }
    usleep(38000)
}

func ocEnsureFocus(pid: Int32, appEl: AXUIElement, prompt: AXUIElement) -> Bool {
    // 0) Si el compositor ya tiene el foco, no gastar 100 ms en reafirmarlo.
    if ocPromptFocused(appEl: appEl, prompt: prompt) { return true }
    // 1) foco por accesibilidad (sondear cada 20 ms hasta 100 ms)
    AXUIElementSetAttributeValue(prompt, "AXFocused" as CFString, kCFBooleanTrue)
    for _ in 0..<5 {
        usleep(20_000)
        if ocPromptFocused(appEl: appEl, prompt: prompt) { return true }
    }
    // 2) acción AXPress (sondear cada 20 ms hasta 120 ms)
    _ = AXUIElementPerformAction(prompt, kAXPressAction as CFString)
    for _ in 0..<6 {
        usleep(20_000)
        if ocPromptFocused(appEl: appEl, prompt: prompt) { return true }
    }
    // 3) clic de fondo en el centro del campo (sin mover el cursor del usuario)
    guard let f = axFrame(prompt),
          let win = allWindowInfos().first(where: { $0.pid == pid && $0.layer == 0 && $0.w >= 300 && $0.h >= 200 }) else { return false }
    let pt = CGPoint(x: f.x + f.w * 0.5, y: f.y + min(f.h * 0.5, 18))
    let source = CGEventSource(stateID: .hidSystemState)!
    let g = gestureId()
    let local = mouseLocal(pt, win)
    postMouseEvent(pid, .mouseMoved, at: pt, win: win, local: local, button: .left, clickState: 0, phase: 2, gesture: g, flags: [], source: source)
    usleep(15000)
    postMouseEvent(pid, .leftMouseDown, at: offScreen, win: win, local: offLocal, button: .left, clickState: 1, phase: 1, gesture: g, flags: [], source: source)
    usleep(1000)
    postMouseEvent(pid, .leftMouseUp, at: offScreen, win: win, local: offLocal, button: .left, clickState: 1, phase: 2, gesture: g, flags: [], source: source)
    usleep(100000)
    postMouseEvent(pid, .leftMouseDown, at: pt, win: win, local: local, button: .left, clickState: 1, phase: 3, gesture: g, flags: [], source: source)
    usleep(30000)
    postMouseEvent(pid, .leftMouseUp, at: pt, win: win, local: local, button: .left, clickState: 1, phase: 3, gesture: g, flags: [], source: source)
    for _ in 0..<8 {
        usleep(25_000)
        if ocPromptFocused(appEl: appEl, prompt: prompt) { return true }
    }
    return false
}

func ocTypeTextChunk(_ pid: Int32, _ text: String) {
    let source = CGEventSource(stateID: .hidSystemState)!
    let paragraphs = text.components(separatedBy: "\n")
    for (pi, para) in paragraphs.enumerated() {
        if pi > 0 { ocPostKey(pid, 36, .maskShift) }   // Shift+Enter = salto de línea en el compositor
        let units = Array(para.utf16)
        var i = 0
        while i < units.count {
            var n = min(16, units.count - i)
            if i + n < units.count {
                let last = units[i + n - 1]
                if last >= 0xD800 && last <= 0xDBFF { n += 1 }
            }
            let chunk = Array(units[i..<(i + n)])
            if let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
               let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) {
                chunk.withUnsafeBufferPointer { buf in
                    down.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: buf.baseAddress)
                }
                down.flags = []
                up.flags = []
                tagEvent(down); tagEvent(up)
                if let post = skyPost { post(pid, down); post(pid, up) }
                else { down.postToPid(pid); up.postToPid(pid) }
            }
            i += n
            usleep(14000)
        }
    }
    usleep(80_000)
}

// Escribe textos largos por pipelines cortos y verifica tras cada uno que el
// compositor realmente contenga lo escrito. Causa del bug anterior: al tipear
// ~6.000 caracteres de una, ProseMirror perdia eventos despues de ~2.000
// unidades UTF-16 y el resto quedaba como saltos de linea vacios; la
// verificacion solo miraba el prefijo (24 car.) y lo dio por bueno.
// Devuelve true si todo el texto quedo en el compositor.
func ocSnapshotPasteboard(_ pb: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
    guard let items = pb.pasteboardItems else { return [] }
    return items.map { item in
        var d: [NSPasteboard.PasteboardType: Data] = [:]
        for t in item.types { if let data = item.data(forType: t) { d[t] = data } }
        return d
    }
}

func ocRestorePasteboard(_ pb: NSPasteboard, _ saved: [[NSPasteboard.PasteboardType: Data]]) {
    pb.clearContents()
    guard !saved.isEmpty else { return }
    let items: [NSPasteboardItem] = saved.map { dict in
        let it = NSPasteboardItem()
        for (t, data) in dict { it.setData(data, forType: t) }
        return it
    }
    pb.writeObjects(items)
}

func ocTypeTextVerified(_ pid: Int32, _ prompt: AXUIElement, _ text: String, base: String = "") -> Bool {
    // Pega el texto completo primero: un evento de pegado llega como UN solo
    // mensaje al editor y no tiene el problema de perdida por volumen.
    // Importante: se conserva TODO el portapapeles del usuario (texto, imágenes, RTF…) y se
    // restaura al terminar; antes quedaba sobrescrito con el prompt de Nebu.
    let pb = NSPasteboard.general
    let savedPB = ocSnapshotPasteboard(pb)
    pb.clearContents()
    let want = ocNorm(base.isEmpty ? text : base + text)
    let head = String(want.prefix(min(40, want.count)))
    if pb.setString(text, forType: .string) {
        ocPostKey(pid, 9, .maskCommand)   // Cmd+V
        // En vez de 450 ms fijos: sondear el valor real del compositor hasta 600 ms y seguir
        // apenas esté completo (mismo criterio estricto de texto completo, solo que antes).
        let deadline = Date().addingTimeInterval(0.6)
        while Date() < deadline {
            usleep(25_000)
            let got = ocNorm(ocCurrentValue(pid: pid, prompt: prompt))
            if !got.isEmpty && (got == want || got.contains(head)) && got.count >= want.count - 40 {
                ocRestorePasteboard(pb, savedPB)
                return true
            }
        }
        if !base.isEmpty {
            ocPostKey(pid, 0, .maskCommand); usleep(35_000); ocPostKey(pid, 51); usleep(45_000)
            // restaurar base tecleandola (borrador previo corto) y seguir por teclado
            ocTypeTextChunk(pid, base); usleep(70_000)
        }
    }
    ocRestorePasteboard(pb, savedPB)
    // Respaldo por teclado con verificacion por pipelines: si un pipeline no
    // queda confirmado, abortar en vez de seguir a ciegas.
    let unitsAll = Array(text.utf16)
    var offset = 0
    let pipe = 1200
    while offset < unitsAll.count {
        var end = min(offset + pipe, unitsAll.count)
        if end < unitsAll.count {
            let u = unitsAll[end - 1]
            if u >= 0xD800 && u <= 0xDBFF { end += 1 }
        }
        let slice = String(decoding: unitsAll[offset..<end], as: UTF16.self)
        ocTypeTextChunk(pid, slice)
        usleep(150_000)
        let got = ocNorm(ocCurrentValue(pid: pid, prompt: prompt))
        let expect = ocNorm(base + String(decoding: text.utf16.prefix(end), as: UTF16.self))
        if got.isEmpty || got.count < expect.count - 60 || !got.contains(String(expect.prefix(min(40, expect.count)))) {
            return false
        }
        offset = end
    }
    return true
}

func ocTypeText(_ pid: Int32, _ text: String) {
    ocTypeTextChunk(pid, text)
}

func ocCurrentValue(pid: Int32, prompt: AXUIElement) -> String {
    let direct = axString(prompt, "AXValue")
    if !direct.isEmpty && ocClean(direct).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        // puede ser el placeholder (zero-width); comprobar con una lectura fresca
        if let fresh = openCodeFindPrompt(pid: pid) { return fresh.value }
        return direct
    }
    return direct
}

func ocFindButton(pid: Int32, labels: [String]) -> AXUIElement? {
    let appEl = AXUIElementCreateApplication(pid)
    AXUIElementSetAttributeValue(appEl, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    var found: AXUIElement? = nil
    for w in axWindowRoots(appEl) {
        var visited = 0
        func walk(_ el: AXUIElement, _ depth: Int) {
            if found != nil || visited > 1100 || depth > 40 { return }
            visited += 1
            if axString(el, "AXRole") == "AXButton" {
                let hay = (axString(el, "AXDescription") + " " + axString(el, "AXTitle")).lowercased()
                if labels.contains(where: { hay.contains($0) }) && (axBool(el, "AXEnabled") ?? true) && (axBool(el, "AXFocused") ?? false) == false {
                    found = el; return
                }
            }
            for k in axChildren(el) { walk(k, depth + 1) }
        }
        walk(w, 0)
    }
    return found
}

func doOpenCodeSend(_ a: [String: Any]) {
    ensureNotReadOnly()
    let clearOnly = (a["clear_only"] as? Bool) == true
    let probeOnly = (a["probe"] as? Bool) == true
    let text = str(a, "text") ?? ""
    // probe y clear_only no necesitan texto (antes el guard exigía 'text' incluso para ellos).
    guard clearOnly || probeOnly || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        fail("Falta 'text' (mensaje no vacío).")
    }
    if !probeOnly, text.count > 30000 { fail("El mensaje es demasiado largo (máx. 30000 caracteres).") }
    let submit = (a["submit"] as? Bool) ?? true
    guard let app = openCodeRunningApp() else { fail("OpenCode no está abierto.") }
    let pid = app.processIdentifier
    // 1) Traer OpenCode al frente: activate directo, AXFrontmost y, si otra app no cede,
    //    respaldo con `open -b ai.opencode.desktop`. No se falla solo por el chequeo de foco:
    //    si el compositor se puede localizar/enfocar por AX, se intenta igualmente.
    let ocAppEl0 = AXUIElementCreateApplication(pid)
    var front = false
    app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
    AXUIElementSetAttributeValue(ocAppEl0, "AXFrontmost" as CFString, kCFBooleanTrue)
    for attempt in 0..<34 {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid || axBool(ocAppEl0, "AXFrontmost") == true {
            front = true; break
        }
        if attempt == 7 {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = ["-b", OPENCODE_BUNDLE]
            try? p.run()
            p.waitUntilExit()
            AXUIElementSetAttributeValue(ocAppEl0, "AXFrontmost" as CFString, kCFBooleanTrue)
        } else if attempt == 18 {
            AXUIElementSetAttributeValue(ocAppEl0, "AXFrontmost" as CFString, kCFBooleanTrue)
        }
        usleep(100_000)
    }
    if !front {
        // Último intento: abrir/activar por LaunchServices y esperar un poco más.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-b", OPENCODE_BUNDLE]
        try? p.run(); p.waitUntilExit()
        for _ in 0..<12 {
            usleep(100_000)
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid || axBool(ocAppEl0, "AXFrontmost") == true { front = true; break }
        }
    }
    // La espera fija de 320/450 ms se cambió por un margen corto: openCodeFindPrompt sondea
    // el árbol AX cada 70 ms hasta 1800 ms, así que si el compositor ya está listo no se espera de más.
    usleep(front ? 50_000 : 150_000)
    // 2) Localizar el compositor
    guard let found = openCodeFindPrompt(pid: pid, waitMs: 1800) else {
        fail("No encontré el campo de mensaje del chat de OpenCode (¿hay una sesión abierta y visible?).")
    }
    if (a["probe"] as? Bool) == true {
        let fr = found.frame.map { ["x": $0.x, "y": $0.y, "w": $0.w, "h": $0.h] } as? [String: Double] ?? [:]
        emit(["ok": true, "probe": true, "pid": Int(pid), "frontmost": NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1,
              "window": found.windowTitle, "value": ocClean(found.value), "frame": fr, "cursor_moved": false])
        return
    }
    let appEl = AXUIElementCreateApplication(pid)
    let draft = ocClean(found.value).trimmingCharacters(in: .whitespacesAndNewlines)
    // 3) Enfocar el compositor
    guard ocEnsureFocus(pid: pid, appEl: appEl, prompt: found.prompt) else {
        fail("No pude enfocar el campo de mensaje de OpenCode.")
    }
    if clearOnly {
        for _ in 0..<3 {
            ocPostKey(pid, 0, .maskCommand); usleep(90_000); ocPostKey(pid, 51); usleep(220_000)
            if ocNorm(ocCurrentValue(pid: pid, prompt: found.prompt)).isEmpty { break }
        }
        let after = ocNorm(ocCurrentValue(pid: pid, prompt: found.prompt))
        emit(["ok": true, "clear_only": true, "sent": false, "prompt_clean": after.isEmpty,
              "chars_before": ocNorm(found.value).count, "app": "OpenCode", "pid": Int(pid),
              "window": found.windowTitle, "cursor_moved": false])
        return
    }
    // 4) Reemplazar el contenido por el mensaje de Nebu. Si el compositor ya está vacío
    // (lo normal), no gastar Cmd+A + Backspace + 160 ms; solo se limpia si había borrador.
    if !draft.isEmpty {
        ocPostKey(pid, 0, .maskCommand)     // Cmd+A
        usleep(45_000)
        ocPostKey(pid, 51)                  // Backspace
        usleep(55_000)
    }
    // Escribir por pegado/verificado y comprobar el texto COMPLETO (antes solo
    // se miraba el prefijo de 24 caracteres: un texto largo truncado pasaba como bueno).
    let typedOk = ocTypeTextVerified(pid, found.prompt, text)
    let wantNorm = ocNorm(text)
    let head = String(wantNorm.prefix(min(40, wantNorm.count)))
    let tail = String(wantNorm.suffix(min(40, wantNorm.count)))
    var written = ocCurrentValue(pid: pid, prompt: found.prompt)
    var gotNorm = ocNorm(written)
    var complete = typedOk && !gotNorm.isEmpty && gotNorm.count >= wantNorm.count - 60
        && (head.isEmpty || gotNorm.contains(head)) && (tail.isEmpty || gotNorm.contains(tail))
    // La verificación ya se hizo full en ocTypeTextVerified; aquí solo se espera hasta 250 ms
    // por si el AX tarda un instante más en reflejar el último estado (antes: 160 ms fijos).
    let verifyDeadline = Date().addingTimeInterval(0.25)
    while !complete && typedOk && Date() < verifyDeadline {
        usleep(25_000)
        written = ocCurrentValue(pid: pid, prompt: found.prompt)
        gotNorm = ocNorm(written)
        complete = !gotNorm.isEmpty && gotNorm.count >= wantNorm.count - 60
            && (head.isEmpty || gotNorm.contains(head)) && (tail.isEmpty || gotNorm.contains(tail))
    }
    if !complete {
        // Si quedó algo distinto o incompleto, no enviamos a ciegas.
        let preview = String(ocClean(written).prefix(120))
        emit(["ok": false, "error": "No pude confirmar que el texto COMPLETO quedó escrito en OpenCode (esperados \(wantNorm.count) caracteres normalizados, hay \(gotNorm.count); campo contiene: \"\(preview)\"). No envié nada.", "draft_preserved": false, "pid": Int(pid)])
        exit(1)
    }
    if (a["test_only"] as? Bool) == true {
        // Prueba segura de escritura: escribe, verifica el texto en el compositor, lo borra y
        // restaura el borrador previo SIN pulsar Enter (no envía nada al chat).
        ocPostKey(pid, 0, .maskCommand); usleep(40_000); ocPostKey(pid, 51); usleep(50_000)
        let testClearDeadline = Date().addingTimeInterval(0.5)
        while Date() < testClearDeadline && !ocNorm(ocCurrentValue(pid: pid, prompt: found.prompt)).isEmpty { usleep(25_000) }
        if !draft.isEmpty {
            ocTypeText(pid, draft); usleep(80_000)
        }
        let after = ocNorm(ocCurrentValue(pid: pid, prompt: found.prompt))
        emit(["ok": true, "test_only": true, "typed_ok": true, "sent": false, "chars": text.count,
              "app": "OpenCode", "pid": Int(pid), "window": found.windowTitle, "frontmost": front,
              "draft_before": !draft.isEmpty, "prompt_clean": after.isEmpty, "cursor_moved": false])
        return
    }
    if !submit {
        emit(["ok": true, "typed_only": true, "sent": false, "chars": text.count, "app": "OpenCode", "pid": Int(pid), "window": found.windowTitle, "draft_before": !draft.isEmpty, "cursor_moved": false])
        return
    }
    // 5) Enviar con Enter y verificar que el compositor se vació (sondeo cada 30 ms en vez de 140 ms fijos)
    let sentKeyAt = Date()
    ocPostKey(pid, 36)
    var cleared = false
    var usedButton = false
    var triedButton = false
    let clearDeadline = Date().addingTimeInterval(2.2)
    while Date() < clearDeadline {
        usleep(30_000)
        let now = ocNorm(ocCurrentValue(pid: pid, prompt: found.prompt))
        if now.isEmpty { cleared = true; break }
        if !triedButton && Date().timeIntervalSince(sentKeyAt) >= 0.9 {
            triedButton = true
            // Alternativa: botón Enviar (cuando existe y no es Detener)
            if let b = ocFindButton(pid: pid, labels: ["enviar", "send"]) {
                _ = AXUIElementPerformAction(b, kAXPressAction as CFString)
                usedButton = true
            }
        }
    }
    if !cleared {
        emit(["ok": false, "error": "El mensaje quedó escrito en OpenCode pero no se envió (¿OpenCode está ocupado o bloqueó el envío?).", "sent": false, "pid": Int(pid)])
        exit(1)
    }
    // 6) Restaurar el borrador previo del usuario (si lo había), sin enviarlo
    var draftRestored = false
    if !draft.isEmpty {
        usleep(220_000)
        if let f2 = openCodeFindPrompt(pid: pid, waitMs: 900), ocEnsureFocus(pid: pid, appEl: appEl, prompt: f2.prompt) {
            ocPostKey(pid, 0, .maskCommand); usleep(55_000); ocPostKey(pid, 51); usleep(65_000)
            ocTypeText(pid, draft)
            usleep(130_000)
            let v = ocNorm(ocCurrentValue(pid: pid, prompt: f2.prompt))
            let dp = String(ocNorm(draft).prefix(min(20, ocNorm(draft).count)))
            draftRestored = !dp.isEmpty && v.contains(dp)
        }
    }
    var res: [String: Any] = ["ok": true, "sent": true, "submitted": true, "via": usedButton ? "button" : "enter",
                              "chars": text.count, "app": "OpenCode", "pid": Int(pid),
                              "window": found.windowTitle, "draft_before": !draft.isEmpty,
                              "draft_restored": draftRestored, "cursor_moved": false,
                              "text_preview": String(text.prefix(100))]
    if !draft.isEmpty && !draftRestored { res["warning"] = "Se envió el mensaje, pero no pude restaurar el borrador anterior del compositor." }
    emit(res)
}

// MARK: - Comandos

let argv = CommandLine.arguments
guard argv.count >= 2 else {
    fail("Uso: skydive-helper <comando> '<json>'. Comandos: status, context, screens, move, click, drag, scroll, type, key, request-permissions")
}
let command = argv[1].lowercased()
let argsJSON = argv.count >= 3 ? argv[2] : "{}"
var args: [String: Any] = [:]
if let data = argsJSON.data(using: .utf8),
   let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
    args = parsed
}

switch command {
case "status":
    emit([
        "ok": true,
        "permissions": permDict(),
        "screens": screensPayload(),
        "frontmost": frontmostPayload(),
        "os": ProcessInfo.processInfo.operatingSystemVersionString,
        "pid": ProcessInfo.processInfo.processIdentifier
    ])

case "screens":
    emit(["ok": true, "screens": screensPayload()])

case "resolve_app":
    let (rpid, rlabel) = resolveTargetPid(args)
    let (rname, rbundle) = appLabel(pid: rpid)
    emit(["ok": true, "pid": Int(rpid), "app": rname.isEmpty ? rlabel : rname, "bundle_id": rbundle])

case "context":
    let limit = max(1, min(60, intv(args, "limit") ?? 30))
    emit([
        "ok": true,
        "frontmost": frontmostPayload(),
        "windows": windowsPayload(limit: limit),
        "screens": screensPayload(),
        "permissions": permDict()
    ])

case "request-permissions":
    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(opts)
    _ = CGRequestPostEventAccess()
    _ = CGRequestScreenCaptureAccess()
    emit(["ok": true, "permissions": permDict()])

case "move":
    doMove(args)

case "click":
    doClick(args)

case "drag":
    doDrag(args)

case "scroll":
    doScroll(args)

case "type":
    doType(args)

case "key":
    doKey(args)

case "ax_tree":
    doAxTree(args)

case "ax_find":
    doAxFind(args)

case "click_element":
    doClickElement(args)

case "probe_point":
    doProbePoint(args)

case "ocr_screen":
    doOCR(args)

case "ax_menu":
    doAxMenu(args)

case "bring_to_front":
    doBringToFront(args)

case "ui_sig":
    doUiSig(args)

case "opencode_send":
    doOpenCodeSend(args)

default:
    fail("Comando desconocido: '\(command)'")
}
