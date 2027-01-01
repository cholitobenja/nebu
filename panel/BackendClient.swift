import Foundation

// MARK: - Configuración (API key de OpenCode)

enum NebuConfig {
    // La API key vive en el Llavero de macOS (nunca en config.json en texto plano).
    static let keychainService = "local.nebu.opencode"
    static var keychainAccount: String { NSUserName() }
    private static var kcCache: (value: String, at: TimeInterval) = ("", 0)

    static func keychainKey(force: Bool = false) -> String {
        if !force && Date().timeIntervalSince1970 - kcCache.at < 5 { return kcCache.value }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", keychainService, "-a", keychainAccount, "-w"]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        var v = ""
        do { try p.run(); p.waitUntilExit() } catch { return "" }
        if p.terminationStatus == 0, let d = try? pipe.fileHandleForReading.readToEnd(), let s = String(data: d, encoding: .utf8) {
            v = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        kcCache = (v, Date().timeIntervalSince1970)
        return v
    }
    @discardableResult
    static func setKeychainKey(_ key: String) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["add-generic-password", "-U", "-s", keychainService, "-a", keychainAccount, "-w", key]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run(); p.waitUntilExit() } catch { return false }
        kcCache = ("", 0)
        return p.terminationStatus == 0
    }
    static func deleteKeychainKey() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["delete-generic-password", "-s", keychainService, "-a", keychainAccount]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run(); p.waitUntilExit()
        kcCache = ("", 0)
    }

    static func load() -> [String: Any] {
        guard let data = FileManager.default.contents(atPath: CONFIG_PATH),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        return obj
    }
    static func save(_ cfg: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: cfg, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: URL(fileURLWithPath: CONFIG_PATH), options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: CONFIG_PATH)
    }
    static func apiKey() -> String {
        let kc = keychainKey()
        if !kc.isEmpty { return kc }
        // Compatibilidad legacy: key antigua en config.json (se migra al Llavero al guardar ajustes).
        let k = (load()["apiKey"] as? String) ?? ""
        return k.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static var apiMode: Bool { !apiKey().isEmpty }
    static let supportedLanguages = ["en", "es", "fr", "it", "pt", "de", "es-CL"]
    static func language() -> String {
        let l = (load()["language"] as? String) ?? "en"
        return supportedLanguages.contains(l) ? l : "en"
    }
}

// MARK: - Cliente del backend independiente (agent/server.mjs)

enum BackendClient {
    static func status() async -> [String: Any]? {
        guard let url = URL(string: BACKEND_URL + "/status") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 2)
        req.httpMethod = "GET"
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func launch() {
        let home = SKYDIVE_DIR.replacingOccurrences(of: "'", with: "'\\''")
        let dbg = ProcessInfo.processInfo.environment["NEBU_DEBUG"] == "1" ? " NEBU_DEBUG=1" : ""
        let script = "umask 077; nohup env NEBU_HOME='\(home)'\(dbg) '\(NODE_BIN)' '\(AGENT_SERVER)' >/tmp/skydive-agent.log 2>&1 &"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }

    static func ensureRunning() async -> Bool {
        if await status() != nil { return true }
        launch()
        for _ in 0..<25 {
            try? await Task.sleep(nanoseconds: 120_000_000)
            if await status() != nil { return true }
        }
        return false
    }

    static func sendChat(_ text: String, attachments: [[String: String]] = []) async throws {
        guard await ensureRunning() else {
            throw NSError(domain: "skydive", code: 10, userInfo: [NSLocalizedDescriptionKey: "No pude iniciar el motor de Nebu (revisa /tmp/skydive-agent.log)."])
        }
        guard let url = URL(string: BACKEND_URL + "/chat") else {
            throw NSError(domain: "skydive", code: 11, userInfo: [NSLocalizedDescriptionKey: "URL local inválida."])
        }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["text": text]
        if !attachments.isEmpty { body["attachments"] = attachments }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if code != 202 && code != 200 {
            let msg = (json["error"] as? String) ?? "HTTP \(code)"
            throw NSError(domain: "skydive", code: 12, userInfo: [NSLocalizedDescriptionKey: msg])
        }
    }

    static func cancel() async {
        guard let url = URL(string: BACKEND_URL + "/cancel") else { return }
        var req = URLRequest(url: url, timeoutInterval: 4)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data("{}".utf8)
        _ = try? await URLSession.shared.data(for: req)
    }

    static func getJSON(_ path: String, timeout: TimeInterval = 4) async -> [String: Any]? {
        guard let url = URL(string: BACKEND_URL + path) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "GET"
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let code = (resp as? HTTPURLResponse)?.statusCode, code == 200 else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func postJSON(_ path: String, _ body: [String: Any] = [:], timeout: TimeInterval = 8) async throws -> [String: Any] {
        guard await ensureRunning() else {
            throw NSError(domain: "skydive", code: 10, userInfo: [NSLocalizedDescriptionKey: "No pude iniciar el motor de Nebu (revisa /tmp/skydive-agent.log)."])
        }
        guard let url = URL(string: BACKEND_URL + path) else {
            throw NSError(domain: "skydive", code: 11, userInfo: [NSLocalizedDescriptionKey: "URL local inválida."])
        }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if code >= 400 || json["ok"] as? Bool == false {
            let msg = (json["error"] as? String) ?? "HTTP \(code)"
            throw NSError(domain: "skydive", code: 12, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return json
    }

    static func captureLook() async -> [String: Any]? {
        try? await postJSON("/capture-look", [:], timeout: 18)
    }

    static func sendLook(_ text: String, imagePath: String, screen: [String: Any]? = nil) async throws {
        var body: [String: Any] = ["text": text, "image_path": imagePath]
        if let sc = screen { body["screen"] = sc }
        _ = try await postJSON("/look", body, timeout: 8)
    }

    static func captureWindow() async -> [String: Any]? {
        try? await postJSON("/capture-window", [:], timeout: 22)
    }

    static func sendWindowLook(_ text: String, imagePath: String, window: [String: Any]) async throws {
        _ = try await postJSON("/look", ["text": text, "image_path": imagePath, "window": window], timeout: 8)
    }

    static func pause() async -> [String: Any]? {
        try? await postJSON("/pause", [:], timeout: 6)
    }

    static func resume() async -> [String: Any]? {
        try? await postJSON("/resume", [:], timeout: 6)
    }

    static func refreshPlanState() async {
        guard let j = await getJSON("/plan") else { return }
        DispatchQueue.main.async { PanelController.shared.applyPlanState(j) }
    }

    static func fetchStats() async -> [String: Any]? {
        await getJSON("/stats")
    }

    static func fetchJournal(limit: Int = 15) async -> [[String: Any]] {
        guard let j = await getJSON("/journal?limit=\(limit)") else { return [] }
        return (j["entries"] as? [[String: Any]]) ?? []
    }

    static func setConfig(_ body: [String: Any]) async -> [String: Any]? {
        try? await postJSON("/config", body, timeout: 8)
    }

    static func undoLast() async -> [String: Any]? {
        try? await postJSON("/undo", [:], timeout: 6)
    }
}

