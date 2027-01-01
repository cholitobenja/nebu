import AppKit
import Foundation
import Network

// MARK: - Servidor HTTP local

final class PanelHTTP {
    struct Request { let method: String; let path: String; let headers: [String: String]; let body: Data }

    private let queue = DispatchQueue(label: "skydive.panel.http")
    private var listener: NWListener?
    private static let headerEnd = Data("\r\n\r\n".utf8)
    private static let maxRequestBytes = 512 * 1024     // 512 KB por solicitud (el panel solo recibe JSON chico)
    private static let maxBodyBytes = 300 * 1024
    // Límite de tasa en memoria (la cola del listener es serial: no necesita lock).
    private var rateBuckets: [String: (start: TimeInterval, count: Int)] = [:]
    private var logRejectAt: TimeInterval = 0

    private func allowRate(_ name: String, limit: Int, window: TimeInterval) -> TimeInterval? {
        let now = Date().timeIntervalSince1970
        var b = rateBuckets[name] ?? (now, 0)
        if now - b.start >= window { b = (now, 0) }
        b.count += 1
        rateBuckets[name] = b
        if b.count > limit { return max(0.5, b.start + window - now) }
        return nil
    }

    private func clientKey(_ req: Request) -> String {
        // Todos los clientes legítimos vienen de loopback; se usa el Host normalizado como cubo.
        return (req.headers["host"] ?? "").lowercased()
    }

    private func logRejected(_ reason: String, _ req: Request) {
        let now = Date().timeIntervalSince1970
        if now - logRejectAt < 0.5 { return }   // evita inundar el log con ráfagas
        logRejectAt = now
        plog("http rechazado: \(reason) \(req.method) \(req.path)")
    }

    func start() {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: PANEL_PORT)!)
        do {
            let l = try NWListener(using: params)
            l.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
            l.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    plog("escuchando en 127.0.0.1:\(PANEL_PORT)")
                case .failed(let err):
                    plog("listener failed: \(err)")
                    DispatchQueue.main.async { NSApp.terminate(nil) }
                default:
                    break
                }
            }
            l.start(queue: queue)
            listener = l
        } catch {
            plog("no se pudo iniciar el listener: \(error)")
        }
    }

    private func accept(_ conn: NWConnection) {
        conn.start(queue: queue)
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self = self else { conn.cancel(); return }
            var buf = buffer
            if let data = data, !data.isEmpty { buf.append(data) }
            if let req = Self.parseRequest(buf) {
                if req.body.count > Self.maxBodyBytes {
                    self.sendJSON(["ok": false, "error": "cuerpo demasiado grande"], status: "413 Payload Too Large", on: conn)
                } else {
                    self.respond(req, on: conn)
                }
            } else if buf.count > Self.maxRequestBytes {
                self.sendJSON(["ok": false, "error": "solicitud demasiado grande"], status: "413 Payload Too Large", on: conn)
            } else if isComplete || error != nil {
                conn.cancel()
            } else {
                self.receive(conn, buffer: buf)
            }
        }
    }

    private static func parseRequest(_ data: Data) -> Request? {
        guard let range = data.range(of: headerEnd) else { return nil }
        let headData = data.subdata(in: 0..<range.lowerBound)
        guard let head = String(data: headData, encoding: .utf8) else { return nil }
        let lines = head.components(separatedBy: "\r\n")
        guard let first = lines.first else { return nil }
        let parts = first.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let method = String(parts[0]).uppercased()
        let path = String(parts[1]).components(separatedBy: "?")[0]
        var contentLength = 0
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            let kv = line.split(separator: ":", maxSplits: 1)
            if kv.count == 2 {
                let k = kv[0].trimmingCharacters(in: .whitespaces).lowercased()
                let v = kv[1].trimmingCharacters(in: .whitespaces)
                if headers[k] == nil { headers[k] = v }
                if k == "content-length" { contentLength = Int(v) ?? 0 }
            }
        }
        if contentLength < 0 || contentLength > maxRequestBytes { return nil }
        let bodyStart = range.upperBound
        if data.count - bodyStart < contentLength { return nil }
        let body = data.subdata(in: bodyStart..<(bodyStart + contentLength))
        return Request(method: method, path: path, headers: headers, body: body)
    }

    private func jsonBody(_ req: Request) -> [String: Any] {
        return ((try? JSONSerialization.jsonObject(with: req.body)) as? [String: Any]) ?? [:]
    }

    private func sendJSON(_ payload: [String: Any], status: String = "200 OK", on conn: NWConnection, extraHeaders: [String: String] = [:]) {
        let body = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
        var head = "HTTP/1.1 \(status)\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n"
        for (k, v) in extraHeaders { head += "\(k): \(v)\r\n" }
        head += "\r\n"
        var data = Data(head.utf8)
        data.append(body)
        conn.send(content: data, completion: .contentProcessed { _ in conn.cancel() })
    }

    /// Puerta de seguridad del HTTP local: solo clientes locales legítimos (sin navegador): Host loopback,
    /// sin Origin/Referer, JSON en cuerpos POST, tamaño acotado y límite de tasa. Corta CSRF y DNS-rebinding
    /// desde cualquier página web abierta en el navegador.
    private func securityGate(_ req: Request) -> (status: String, body: [String: Any], headers: [String: String])? {
        let host = (req.headers["host"] ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        let okHosts: Set<String> = ["127.0.0.1:\(PANEL_PORT)", "localhost:\(PANEL_PORT)"]
        guard okHosts.contains(host) else {
            logRejected("host", req)
            return ("403 Forbidden", ["ok": false, "error": "host no permitido"], [:])
        }
        if req.headers["origin"] != nil || req.headers["referer"] != nil {
            logRejected("origin", req)
            return ("403 Forbidden", ["ok": false, "error": "origen no permitido"], [:])
        }
        let sfs = (req.headers["sec-fetch-site"] ?? "").lowercased()
        if !sfs.isEmpty && sfs != "none" && sfs != "same-origin" {
            logRejected("fetch-site", req)
            return ("403 Forbidden", ["ok": false, "error": "origen no permitido"], [:])
        }
        if req.method != "GET" && req.method != "HEAD" && !req.body.isEmpty {
            let ct = (req.headers["content-type"] ?? "").lowercased()
            if !ct.hasPrefix("application/json") {
                logRejected("content-type", req)
                return ("415 Unsupported Media Type", ["ok": false, "error": "Content-Type debe ser application/json"], [:])
            }
        }
        // Endpoints de autoprueba/diagnóstico: apagados por defecto en builds públicas; solo con NEBU_DEBUG=1.
        let debugPath = req.path == "/voice/selftest" || req.path == "/mic/selftest" || req.path == "/lugarcito/selftest" || req.path == "/debug/hit"
        if debugPath && ProcessInfo.processInfo.environment["NEBU_DEBUG"] != "1" {
            logRejected("debug-off", req)
            return ("404 Not Found", ["ok": false, "error": "ruta desconocida"], [:])
        }
        let bucket: (String, Int, TimeInterval)
        switch req.path {
        case "/transcript": bucket = ("transcript", 20, 10)
        case "/voice/selftest", "/mic/selftest", "/lugarcito/selftest": bucket = ("selftest", 40, 10)
        case "/say": bucket = ("say", 120, 10)
        case "/live": bucket = ("live", 120, 10)
        default:
            bucket = (req.method == "GET" ? "read" : "write", req.method == "GET" ? 900 : 300, 10)
        }
        if let retry = allowRate(bucket.0, limit: bucket.1, window: bucket.2) {
            logRejected("rate-limit", req)
            let ra = Int(ceil(retry))
            return ("429 Too Many Requests", ["ok": false, "error": "demasiadas solicitudes; espera un momento", "retry_after": ra], ["Retry-After": String(ra)])
        }
        return nil
    }

    private func respond(_ req: Request, on conn: NWConnection) {
        if let gate = securityGate(req) {
            sendJSON(gate.body, status: gate.status, on: conn, extraHeaders: gate.headers)
            return
        }
        var status = "200 OK"
        var payload: [String: Any] = ["ok": true]
        let c = PanelController.shared

        // Streaming de texto en vivo y confirmación con cuenta atrás: respuestas asíncronas
        if req.method == "POST" && req.path == "/live" {
            let obj = jsonBody(req)
            guard let text = obj["text"] as? String, text.count <= 50_000 else {
                sendJSON(["ok": false, "error": "text inválido o demasiado largo"], status: "400 Bad Request", on: conn); return
            }
            let done = (obj["done"] as? Bool) ?? false
            DispatchQueue.main.async { c.handleLive(text: text, done: done) }
            sendJSON(["ok": true], on: conn)
            return
        }
        if req.method == "POST" && req.path == "/confirm" {
            let obj = jsonBody(req)
            let q = String(((obj["question"] as? String) ?? "¿Confirmas?").prefix(500))
            let details = String(((obj["details"] as? String) ?? "").prefix(2000))
            let secs = min(60, max(1, (obj["seconds"] as? NSNumber)?.doubleValue ?? 6))
            let x = (obj["x"] as? NSNumber)?.doubleValue
            let y = (obj["y"] as? NSNumber)?.doubleValue
            DispatchQueue.main.async { [weak self] in
                c.showConfirm(question: q, details: details, x: x, y: y, seconds: secs) { res in
                    self?.sendJSON(res, on: conn)
                }
            }
            return
        }

        // Efectos visuales: respuestas potencialmente asíncronas (esperan animaciones)
        if req.method == "POST" && req.path.hasPrefix("/fx/") {
            let obj = jsonBody(req)
            let path = req.path
            DispatchQueue.main.async { [weak self] in
                FXOverlay.shared.handle(path: path, body: obj) { result in
                    self?.sendJSON(result, on: conn)
                }
            }
            return
        }

        // Asegura que el backend esté arrancado (lo lanza el panel si hace falta) y devuelve su estado.
        if req.method == "POST" && req.path == "/backend/ensure" {
            Task { [weak self] in
                let ok = await BackendClient.ensureRunning()
                let st = await BackendClient.status()
                self?.sendJSON(["ok": ok, "status": st ?? [:]], on: conn)
            }
            return
        }

        if req.method == "GET" && req.path == "/health" {
            payload = ["ok": true, "pid": ProcessInfo.processInfo.processIdentifier, "app": "nebu-panel"]
        } else if req.method == "GET" && req.path == "/fx/pos" {
            payload = DispatchQueue.main.sync {
                let p = FXOverlay.shared.pointerPosition()
                return ["ok": true, "x": p.x, "y": p.y] as [String: Any]
            }
        } else if req.method == "GET" && req.path == "/state" {
            payload = DispatchQueue.main.sync { c.stateDict() }
        } else if req.method == "POST" && req.path == "/debug/hit" {
            let obj = jsonBody(req)
            let p = NSPoint(x: (obj["x"] as? NSNumber)?.doubleValue ?? 0, y: (obj["y"] as? NSNumber)?.doubleValue ?? 0)
            payload = DispatchQueue.main.sync { c.debugHit(atRootPoint: p) }
        } else if req.method == "POST" && req.path == "/plan" {
            let obj = jsonBody(req)
            DispatchQueue.main.sync { c.applyPlanState(obj) }
            payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/hide-for-shot" {
            DispatchQueue.main.sync { c.hideForShot() }
            payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/show-after-shot" {
            DispatchQueue.main.sync { c.showAfterShot() }
            payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/look/start" {
            DispatchQueue.main.async { c.lookAtScreen() }
            payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/window/start" {
            let obj = jsonBody(req)
            let q = String((((obj["question"] as? String) ?? "").prefix(4000)))
            DispatchQueue.main.async { c.windowAtFront(autoQuestion: q.isEmpty ? nil : q) }
            payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/attach" {
            let obj = jsonBody(req)
            let p = (obj["path"] as? String) ?? ""
            var isDir: ObjCBool = false
            let exists = !p.isEmpty && p.count <= 1024 && !p.contains("\0") && FileManager.default.fileExists(atPath: p, isDirectory: &isDir) && !isDir.boolValue
            let fsize = (try? FileManager.default.attributesOfItem(atPath: p)[.size] as? NSNumber)?.int64Value ?? 0
            if p.isEmpty || !exists {
                status = "400 Bad Request"; payload = ["ok": false, "error": "path inválido o no encontrado"]
            } else if fsize > 60 * 1024 * 1024 {
                status = "413 Payload Too Large"; payload = ["ok": false, "error": "archivo demasiado grande (máx. 60 MB)"]
            } else {
                DispatchQueue.main.async { c.handleDroppedFiles([URL(fileURLWithPath: p)]) }
                payload = ["ok": true]
            }
        } else if req.method == "POST" && req.path == "/paste" {
            let ok: Bool = DispatchQueue.main.sync { c.handlePasteAttachmentFromClipboard() }
            payload = ["ok": true, "attached": ok]
        } else if req.method == "POST" && req.path == "/nebu/click" {
            let res: [String: Any] = DispatchQueue.main.sync {
                let calm = c.isNebuCalm()
                c.handleNebuClicked()
                return ["ok": true, "calm": calm, "effort": c.nebuEffort, "displayed": c.nebuDisplayedKey, "mode": c.nebuMode]
            }
            payload = res
        } else if req.method == "POST" && req.path == "/control/start" {
            DispatchQueue.main.async { c.openControlCenter() }
            payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/open/history" {
            DispatchQueue.main.async { c.openHistoryWindow() }; payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/open/memory" {
            DispatchQueue.main.async { c.openMemoryWindow() }; payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/close/memory" {
            DispatchQueue.main.async { c.memoryWindow?.orderOut(nil) }; payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/health/run" {
            DispatchQueue.main.async { c.openControlCenter(); c.ccRunSelfTest() }; payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/close/history" {
            DispatchQueue.main.async { c.historyWindow?.orderOut(nil) }; payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/close/guide" {
            DispatchQueue.main.async { c.guideWindow?.orderOut(nil) }; payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/notice" {
            let obj = jsonBody(req)
            let nid = String((((obj["id"] as? String) ?? "n\(Int(Date().timeIntervalSince1970 * 1000))").prefix(64)))
            let title = String((((obj["title"] as? String) ?? "Nebu").prefix(120)))
            let body = String((((obj["body"] as? String) ?? "").prefix(2000)))
            let timeout = min(120_000, max(500, (obj["timeout_ms"] as? NSNumber)?.doubleValue ?? 9000))
            let actions = Array(((obj["actions"] as? [[String: Any]]) ?? []).prefix(6))
            let acts: [[String: String]] = actions.map {
                ["id": String((($0["id"] as? String) ?? "ok").prefix(32)), "label": String((($0["label"] as? String) ?? "Ok").prefix(48))]
            }
            DispatchQueue.main.async { c.showNotice(id: nid, title: title, body: body, actions: acts, timeoutMs: timeout) }
            payload = ["ok": true, "id": nid]
        } else if req.method == "POST" && req.path == "/open/routines" {
            DispatchQueue.main.async { c.openRoutinesWindow() }; payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/open/clipboard" {
            DispatchQueue.main.async { c.openClipboardWindow() }; payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/turbo" {
            let obj = jsonBody(req)
            if let on = obj["enabled"] as? Bool {
                DispatchQueue.main.async { c.applyTurboFromBackend(on) }
                payload = ["ok": true, "turbo": on]
            } else {
                payload = ["ok": true, "turbo": DispatchQueue.main.sync { c.turboEnabled }]
            }
        } else if req.method == "POST" && req.path == "/close/routines" {
            DispatchQueue.main.async { c.routinesWindow?.orderOut(nil) }; payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/close/clipboard" {
            DispatchQueue.main.async { c.clipboardWindow?.orderOut(nil) }; payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/open/journal" {
            DispatchQueue.main.async { c.openJournalWindow() }; payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/hover" {
            DispatchQueue.main.async { c.panelHovered() }; payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/expand" {
            DispatchQueue.main.async { c.setExpanded(true, focusInput: true) }; payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/collapse" {
            DispatchQueue.main.async { c.setExpanded(false) }; payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/control/close" {
            DispatchQueue.main.async { c.ccWindow?.orderOut(nil) }
            payload = ["ok": true]
        } else if req.method == "GET" && req.path == "/prefs" {
            payload = DispatchQueue.main.sync { ["ok": true, "hands_free": c.handsFreeEnabled] as [String: Any] }
        } else if req.method == "POST" && req.path == "/react" {
            let obj = jsonBody(req)
            let kind = String((((obj["kind"] as? String) ?? "").prefix(40)))
            if let t = obj["text"] as? String, t.count > 4000 {
                status = "413 Payload Too Large"; payload = ["ok": false, "error": "text demasiado largo"]
            } else if kind.isEmpty {
                status = "400 Bad Request"
                payload = ["ok": false, "error": "kind requerido"]
            } else {
                DispatchQueue.main.async { c.handleReactionEvent(kind, payload: obj) }
                payload = ["ok": true, "kind": kind]
            }
        } else if req.method == "POST" && req.path == "/speech/reset-position" {
            DispatchQueue.main.sync { c.resetSpeechPosition() }
            payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/speech/hide" {
            DispatchQueue.main.sync { c.hideSpeechNow() }
            payload = ["ok": true]
        } else if req.method == "POST" && req.path == "/say" {
            let obj = jsonBody(req)
            let text = (obj["text"] as? String) ?? ""
            let kindRaw = (obj["kind"] as? String) ?? "info"
            let kind = ["status", "info", "done", "question", "error"].contains(kindRaw) ? kindRaw : "info"
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                status = "400 Bad Request"
                payload = ["ok": false, "error": "text vacío"]
            } else if text.count > 100_000 {
                status = "413 Payload Too Large"
                payload = ["ok": false, "error": "text demasiado largo"]
            } else {
                DispatchQueue.main.sync { c.handleSay(text: text, kind: kind) }
                payload = ["ok": true]
            }
        } else if req.method == "POST" && req.path == "/prefs" {
            let obj = jsonBody(req)
            if let hf = obj["hands_free"] as? Bool {
                DispatchQueue.main.sync { c.setHandsFree(hf, announce: false) }
            }
            payload = ["ok": true, "hands_free": DispatchQueue.main.sync { c.handsFreeEnabled }]
        } else if req.method == "POST" && req.path == "/handsfree" {
            let obj = jsonBody(req)
            if let en = obj["enabled"] as? Bool {
                DispatchQueue.main.sync { c.setHandsFree(en, announce: false) }
                payload = ["ok": true, "enabled": DispatchQueue.main.sync { c.handsFreeEnabled }]
            } else if let sim = obj["simulate"] as? String, sim == "voice" {
                let silence = (obj["silence"] as? Double) ?? 1.2
                DispatchQueue.main.sync {
                    VoiceManager.shared.debugMarkSpeech(silence: silence)
                    c.handsFreeTick()
                }
                payload = ["ok": true, "simulated": "voice"]
            } else {
                status = "400 Bad Request"
                payload = ["ok": false, "error": "enabled (bool) o simulate:\"voice\" requerido"]
            }
        } else if req.method == "POST" && req.path == "/transcript" {
            let obj = jsonBody(req)
            let text = (obj["text"] as? String) ?? ""
            let sid = obj["session_id"] as? String
            let sidOK = sid == nil || (sid!.count <= 64 && sid!.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" })
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                status = "400 Bad Request"
                payload = ["ok": false, "error": "text vacío"]
            } else if text.count > 20_000 {
                status = "413 Payload Too Large"
                payload = ["ok": false, "error": "text demasiado largo (máx. 20.000 caracteres)"]
            } else if !sidOK {
                status = "400 Bad Request"
                payload = ["ok": false, "error": "session_id inválido"]
            } else {
                DispatchQueue.main.sync { c.handleVoiceTranscript(text, sessionID: sid) }
                payload = ["ok": true]
            }
        } else if req.method == "POST" && req.path == "/ptt" {
            let obj = jsonBody(req)
            if let down = obj["down"] as? Bool {
                DispatchQueue.main.async {
                    if down { c.pushToTalkDown() } else { c.pushToTalkUp() }
                }
                payload = ["ok": true, "down": down]
            } else {
                status = "400 Bad Request"
                payload = ["ok": false, "error": "down (bool) requerido"]
            }
        } else if req.method == "POST" && req.path == "/voice/selftest" {
            let obj = jsonBody(req)
            let out: [String: Any] = DispatchQueue.main.sync {
                var r: [String: Any] = ["ok": true]
                let vm = VoiceManager.shared
                if let b = obj["test_mode"] as? Bool { c.voiceTestMode = b; r["test_mode"] = b }
                if (obj["cancel_recording"] as? Bool) == true { c.abortVoice(); r["cancelled"] = true }
                if (obj["reset_voice_test"] as? Bool) == true { c.lastVoiceTranscript = ""; c.dictationSavedText = ""; r["reset"] = true }
                if let b = obj["suppress_live_input"] as? Bool { vm.debugSuppressLiveInput = b; r["suppress_live_input"] = b }
                if let path = obj["inject_wav"] as? String {
                    var isDir: ObjCBool = false
                    let wavOK = path.count <= 1024 && !path.contains("\0") && path.lowercased().hasSuffix(".wav")
                        && FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && !isDir.boolValue
                        && ((try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0) <= 30 * 1024 * 1024
                    if wavOK { r["inject"] = vm.debugInjectWAV(path) } else { r["inject"] = false; r["inject_error"] = "wav inválido (ruta .wav existente, máx. 30 MB)" }
                }
                if let n = obj["simulate_failures"] as? NSNumber { vm.debugSimulateFailures = max(0, n.intValue); r["simulate_failures"] = vm.debugSimulateFailures }
                if (obj["simulate_interruption"] as? Bool) == true { vm.debugSimulateInterruption(); r["simulated_interruption"] = true }
                if (obj["simulate_engine_restart"] as? Bool) == true { r["engine_restarted"] = vm.debugSimulateEngineRestart() }
                r["recording"] = vm.isRecording
                r["captured_seconds"] = vm.capturedSeconds
                return r
            }
            payload = out
        } else if req.method == "POST" && req.path == "/mic/selftest" {
            let obj = jsonBody(req)
            let out: [String: Any] = DispatchQueue.main.sync {
                var r: [String: Any] = ["ok": true]
                if let n = obj["simulate_failures"] as? NSNumber {
                    VoiceManager.shared.debugSimulateFailures = max(0, n.intValue)
                    r["simulate_failures"] = VoiceManager.shared.debugSimulateFailures
                }
                return r
            }
            payload = out
        } else if req.method == "GET" && req.path == "/mic/gesture" {
            payload = DispatchQueue.main.sync { TrackpadMicGesture.shared.statusDict() }
        } else if req.method == "POST" && req.path == "/mic/gesture" {
            let obj = jsonBody(req)
            let out: [String: Any] = DispatchQueue.main.sync {
                var r: [String: Any] = [:]
                if let on = obj["enabled"] as? Bool {
                    UserDefaults.standard.set(on, forKey: TrackpadMicGesture.enabledKey)
                    r["enabled"] = on
                }
                // v0.47: el gesto es siempre global; se acepta "global" por compatibilidad pero no cambia nada.
                if obj["global"] != nil { r["global"] = true }
                if let sim = obj["simulate"] as? String {
                    let dx = (obj["dx"] as? NSNumber)?.doubleValue ?? (sim == "left" ? -160.0 : (sim == "right" ? 160.0 : 0.0))
                    let dy = (obj["dy"] as? NSNumber)?.doubleValue ?? 0.0
                    r["simulated"] = TrackpadMicGesture.shared.simulateSwipe(dx: CGFloat(dx), dy: CGFloat(dy))
                }
                r["gesture"] = TrackpadMicGesture.shared.statusDict()
                return r
            }
            payload = out
        } else if req.method == "GET" && req.path == "/lugarcito" {
            payload = DispatchQueue.main.sync { LugarcitoController.shared.stateDict() }
        } else if req.method == "POST" && req.path == "/lugarcito/action" {
            let obj = jsonBody(req)
            let act = (obj["activity"] as? String) ?? ""
            let res: [String: Any] = DispatchQueue.main.sync {
                let ok = LugarcitoController.shared.manualActivity(act)
                var d = LugarcitoController.shared.stateDict()
                d["ok"] = true
                d["accepted"] = ok
                d["requested"] = act
                return d
            }
            payload = res
        } else if req.method == "POST" && req.path == "/lugarcito/lamp" {
            let obj = jsonBody(req)
            let on = (obj["on"] as? Bool) ?? false
            let res: [String: Any] = DispatchQueue.main.sync {
                let changed = LugarcitoController.shared.manualLamp(on: on)
                var d = LugarcitoController.shared.stateDict()
                d["changed"] = changed
                return d
            }
            payload = res
        } else if req.method == "POST" && req.path == "/lugarcito/weather" {
            let obj = jsonBody(req)
            let phase = obj["phase"] as? String
            let weather = obj["weather"] as? String
            let phases = Set(["dawn", "day", "dusk", "night"])
            let weathers = Set(["clear", "partly", "cloudy", "rain", "storm", "fog", "snow"])
            if (phase != nil && !phases.contains(phase!)) || (weather != nil && !weathers.contains(weather!)) {
                status = "400 Bad Request"; payload = ["ok": false, "error": "phase o weather inválido"]
                sendJSON(payload, status: status, on: conn); return
            }
            let auto = (obj["auto"] as? Bool) ?? (phase == nil && weather == nil)
            let res: [String: Any] = DispatchQueue.main.sync {
                let ok = LugarcitoController.shared.setWeatherOverride(phase: phase, weather: weather, auto: auto)
                var d = LugarcitoController.shared.stateDict()
                d["ok"] = true
                d["accepted"] = ok
                return d
            }
            payload = res
        } else if req.method == "POST" && req.path == "/lugarcito/selftest" {
            let obj = jsonBody(req)
            let res: [String: Any] = DispatchQueue.main.sync {
                let lc = LugarcitoController.shared
                if let b = obj["swallow_next_mouseup"] as? Bool { lc.debugSwallowNextMouseUp = b }
                if (obj["stop_held_timer"] as? Bool) == true { lc.debugStopHeldTimer() }
                var d = lc.stateDict()
                d["ok"] = true
                return d
            }
            payload = res
        } else if req.method == "POST" && req.path == "/lugarcito/store" {
            let res: [String: Any] = DispatchQueue.main.sync {
                let started = LugarcitoController.shared.storePiece()
                var d = LugarcitoController.shared.stateDict()
                d["started"] = started
                return d
            }
            payload = res
        } else if req.method == "POST" && req.path == "/lugarcito/restore" {
            let res: [String: Any] = DispatchQueue.main.sync {
                LugarcitoController.shared.unstoreIfNeeded()
                c.sendNebuHome()
                return LugarcitoController.shared.stateDict()
            }
            payload = res
        } else if req.method == "POST" && req.path == "/lugarcito/dock" {
            let res: [String: Any] = DispatchQueue.main.sync {
                c.sendNebuHome()
                return LugarcitoController.shared.stateDict()
            }
            payload = res
        } else if req.method == "POST" && req.path == "/lugarcito/call" {
            let res: [String: Any] = DispatchQueue.main.sync {
                c.callNebuHome()
                return LugarcitoController.shared.stateDict()
            }
            payload = res
        } else if req.method == "POST" && req.path == "/lugarcito/next" {
            let res: [String: Any] = DispatchQueue.main.sync {
                let next = LugarcitoController.shared.forceNextActivity()
                var d = LugarcitoController.shared.stateDict()
                d["next"] = next
                return d
            }
            payload = res
        } else {
            status = "404 Not Found"
            payload = ["ok": false, "error": "ruta desconocida"]
        }

        sendJSON(payload, status: status, on: conn)
    }
}

