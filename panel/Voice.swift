import Foundation
import AVFoundation
import AppKit

// MARK: - Voz (micrófono + Whisper + say + puente a OpenCode)

enum VoiceResult {
    case success(String)
    /// Dictado largo troceado: texto de las partes que sí se transcribieron, partes OK y total de partes.
    case partial(String, Int, Int)
    case failure(String)
}

final class VoiceManager {
    static let shared = VoiceManager()

    private var whisperBin: String { SKYDIVE_DIR + "/voice/whisper.cpp/build/bin/whisper-cli" }
    private var whisperModel: String { SKYDIVE_DIR + "/models/ggml-large-v3-turbo-q5_0.bin" }
    private var wavPath: String { SKYDIVE_DIR + "/voice/last-recording.wav" }

    private var engine: AVAudioEngine?
    private(set) var isRecording = false
    private var pcm = Data()
    private var recSampleRate: Double = 0
    private let pcmLock = NSLock()

    // VAD local (energía) para el modo manos libres: detecta voz y silencio
    private(set) var heardVoice = false
    private(set) var lastVoiceAt: CFTimeInterval = 0
    private(set) var firstVoiceAt: CFTimeInterval = 0
    private(set) var recordingStartedAt: CFTimeInterval = 0
    private var noiseFloor: Float = 0

    // Vigilancia del micrófono (motor detenido / sin buffers) y recuperación sin perder lo capturado
    private var engineObservers: [NSObjectProtocol] = []
    private var stallTimer: Timer?
    private var lastBufferAt: CFTimeInterval = 0
    private var bufferCount = 0
    private var recovering = false
    private(set) var interruptedCapture = false
    private(set) var interruptionsTotal = 0
    private(set) var restartsTotal = 0
    static let stallSeconds: CFTimeInterval = 2.2
    /// Se llama en el hilo principal si el micrófono se cortó y no se pudo recuperar (el audio capturado queda para finalizar).
    var onAudioInterrupted: (() -> Void)?
    /// Se llama en el hilo principal si el motor se reinició solo tras un glitch (la grabación sigue).
    var onAudioRecovered: (() -> Void)?
    /// Progreso de transcripción por partes (partes listas, total).
    var onTranscribeProgress: ((Int, Int) -> Void)?
    /// Solo pruebas: ignora el audio real del micrófono mientras se inyecta audio sintético.
    var debugSuppressLiveInput = false

    // Para pruebas / estado
    private(set) var chunkTotal = 0
    private(set) var chunkDone = 0

    var elapsedSeconds: Double { isRecording ? max(0, CACurrentMediaTime() - recordingStartedAt) : 0 }
    var capturedSeconds: Double {
        pcmLock.lock(); defer { pcmLock.unlock() }
        return recSampleRate > 0 ? Double(pcm.count / 2) / recSampleRate : 0
    }

    // MARK: micrófono

    var micPermission: String {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return "authorized"
        case .denied: return "denied"
        case .restricted: return "restricted"
        case .notDetermined: return "notDetermined"
        @unknown default: return "unknown"
        }
    }

    func ensureMicPermission(_ completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async { completion(granted) }
            }
        default:
            completion(false)
        }
    }

    // MARK: Inicio resiliente del micrófono
    //
    // AVAudioEngine en macOS puede fallar al arrancar con el error transitorio 'what' (2003329396,
    // "PerformCommand kAUStartIO") cuando el mainMixer queda a 44.1 kHz mientras el hardware está a
    // 48 kHz, o cuando el dispositivo de entrada acaba de cambiar / está ocupado un instante.
    // Solución: conectar input → mainMixer con el formato real del micrófono (y silenciar la mezcla
    // para no acoplar la voz a los parlantes) + reintentos con motores nuevos, sin bloquear la interfaz.
    private(set) var isStarting = false
    private var startAttempt = 0
    private var startCompletion: ((String?) -> Void)?
    private var startRetryWork: DispatchWorkItem?
    /// Solo pruebas: simula que los primeros N intentos de arranque fallan (para probar el reintento).
    var debugSimulateFailures = 0

    /// Arranca el micrófono con reintentos. `completion` se llama en el hilo principal con nil si quedó
    /// grabando o con el mensaje de error tras agotar ~4.5 s de intentos.
    func startRecordingResilient(completion: @escaping (String?) -> Void) {
        cancelPendingStart()
        if isRecording { completion(nil); return }
        isStarting = true
        startCompletion = completion
        startAttempt = 0
        scheduleStartAttempt()
    }

    private func scheduleStartAttempt() {
        startRetryWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.isStarting else { return }
            let err = self.startRecording()
            if err == nil {
                self.isStarting = false
                self.startRetryWork = nil
                let cb = self.startCompletion
                self.startCompletion = nil
                cb?(nil)
                return
            }
            self.startAttempt += 1
            let delays: [TimeInterval] = [0.12, 0.25, 0.4, 0.6, 0.8, 1.0, 1.2]
            if self.startAttempt <= delays.count {
                let w = DispatchWorkItem { [weak self] in self?.scheduleStartAttempt() }
                self.startRetryWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + delays[self.startAttempt - 1], execute: w)
            } else {
                self.isStarting = false
                self.startRetryWork = nil
                let cb = self.startCompletion
                self.startCompletion = nil
                cb?(err)
            }
        }
        startRetryWork = work
        DispatchQueue.main.async(execute: work)
    }

    /// Cancela un arranque en preparación (sus reintentos pendientes). No toca una grabación ya iniciada.
    func cancelPendingStart() {
        startRetryWork?.cancel()
        startRetryWork = nil
        startAttempt = 0
        isStarting = false
        startCompletion = nil
    }

    /// Un intento de arranque (síncrono, unos pocos ms–300 ms). Devuelve nil si quedó grabando o un mensaje de error.
    func startRecording() -> String? {
        if isRecording { return nil }
        if debugSimulateFailures > 0 {
            debugSimulateFailures -= 1
            return "No pude encender el micrófono. Reintenta en un momento."
        }
        let err = attachEngine(resetPCM: true)
        if err != nil { return err }
        isRecording = true
        startStallWatchdog()
        return nil
    }

    /// Crea un AVAudioEngine nuevo sobre el micrófono y lo arranca. Con `resetPCM: false` continúa
    /// escribiendo en el mismo buffer (reinicio tras un glitch, sin perder lo ya capturado).
    private func attachEngine(resetPCM: Bool) -> String? {
        recovering = true
        defer { recovering = false }
        stopEngineOnly()
        let e = AVAudioEngine()
        let input = e.inputNode
        var fmt = input.inputFormat(forBus: 0)
        if fmt.sampleRate == 0 || fmt.channelCount == 0 { fmt = input.outputFormat(forBus: 0) }
        guard fmt.sampleRate > 0, fmt.channelCount > 0 else {
            return "No se encontró un micrófono disponible."
        }
        recSampleRate = fmt.sampleRate
        if resetPCM {
            heardVoice = false
            lastVoiceAt = 0
            firstVoiceAt = 0
            noiseFloor = 0
            recordingStartedAt = CACurrentMediaTime()
            bufferCount = 0
            pcmLock.lock(); pcm = Data(); pcmLock.unlock()
            interruptedCapture = false
            chunkDone = 0
            chunkTotal = 0
        }
        // Conectar la entrada al mezclador con el formato real del micrófono deja el grafo a la
        // frecuencia del hardware (evita el desajuste 44.1/48 kHz que hacía fallar el arranque).
        // El volumen del mezclador queda en 0 para no reproducir el micrófono por los parlantes.
        e.connect(input, to: e.mainMixerNode, format: fmt)
        e.mainMixerNode.outputVolume = 0
        input.installTap(onBus: 0, bufferSize: 2048, format: fmt) { [weak self] buffer, _ in
            self?.tapReceived(buffer)
        }
        do {
            e.prepare()
            try e.start()
        } catch {
            input.removeTap(onBus: 0)
            e.stop()
            let ns = error as NSError
            plog("mic: arranque falló (\(ns.domain) \(ns.code)): \(error.localizedDescription)")
            return "No pude encender el micrófono. Reintenta en un momento."
        }
        engine = e
        lastBufferAt = CACurrentMediaTime()
        let obs = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: .main) { [weak self] _ in
            self?.handleAudioGlitch(reason: "cambió la configuración de audio")
        }
        engineObservers.append(obs)
        return nil
    }

    private func stopEngineOnly() {
        for o in engineObservers { NotificationCenter.default.removeObserver(o) }
        engineObservers.removeAll()
        if let e = engine {
            e.inputNode.removeTap(onBus: 0)
            e.stop()
        }
        engine = nil
    }

    private func startStallWatchdog() {
        stopStallWatchdog()
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in self?.watchdogTick() }
        RunLoop.main.add(t, forMode: .common)
        stallTimer = t
    }

    private func stopStallWatchdog() {
        stallTimer?.invalidate()
        stallTimer = nil
    }

    private func watchdogTick() {
        guard isRecording, !recovering else { return }
        let now = CACurrentMediaTime()
        if lastBufferAt > 0, now - lastBufferAt > VoiceManager.stallSeconds {
            handleAudioGlitch(reason: "el micrófono dejó de entregar audio")
        }
    }

    /// Reinicia el motor (mismas posiciones, mismo buffer PCM). Devuelve true si quedó andando.
    @discardableResult
    private func restartEngineForRecovery(attempts: Int = 3) -> Bool {
        guard !recovering else { return false }
        var ok = false
        for attempt in 0..<max(1, attempts) {
            if attempt > 0 { usleep(140_000) }
            if attachEngine(resetPCM: false) == nil { ok = true; break }
        }
        if ok {
            restartsTotal += 1
            lastBufferAt = CACurrentMediaTime()
        }
        return ok
    }

    private func handleAudioGlitch(reason: String) {
        guard isRecording, !recovering else { return }
        plog("mic: glitch (\(reason)); reiniciando motor…")
        let ok = restartEngineForRecovery()
        if ok {
            plog("mic: motor reiniciado sin perder audio (reinicios=\(restartsTotal), capturado \(String(format: "%.1f", capturedSeconds)) s)")
            DispatchQueue.main.async { [weak self] in self?.onAudioRecovered?() }
        } else {
            unrecoverableInterruption(reason: reason)
        }
    }

    private func unrecoverableInterruption(reason: String) {
        guard isRecording else { return }
        plog("mic: interrupción no recuperable (\(reason)); conservo \(String(format: "%.1f", capturedSeconds)) s de audio")
        stopEngineOnly()
        stopStallWatchdog()
        isRecording = false
        interruptedCapture = true
        interruptionsTotal += 1
        DispatchQueue.main.async { [weak self] in self?.onAudioInterrupted?() }
    }

    /// Solo pruebas: fuerza una interrupción no recuperable (como si se desconectara el micrófono).
    func debugSimulateInterruption() {
        guard isRecording, !recovering else { return }
        unrecoverableInterruption(reason: "simulada")
    }

    /// Solo pruebas: reinicia el motor en caliente como en un glitch recuperable.
    @discardableResult
    func debugSimulateEngineRestart() -> Bool {
        guard isRecording, !recovering else { return false }
        let ok = restartEngineForRecovery()
        if !ok { unrecoverableInterruption(reason: "reinicio simulado falló") }
        return ok
    }

    /// Procesa un buffer del micrófono: convierte a PCM 16 bits, calcula energía (VAD) y lo acumula.
    private func tapReceived(_ buffer: AVAudioPCMBuffer) {
        lastBufferAt = CACurrentMediaTime()
        bufferCount += 1
        if debugSuppressLiveInput { return }
        guard let ch = buffer.floatChannelData?[0] else { return }
        let frames = Int(buffer.frameLength)
        if frames == 0 { return }
        var samples = [Int16](repeating: 0, count: frames)
        var sumSq: Float = 0
        for i in 0..<frames {
            let raw = ch[i]
            sumSq += raw * raw
            let v = max(-1.0, min(1.0, raw))
            samples[i] = Int16(v * 32767.0)
        }
        let rms = sqrt(sumSq / Float(max(1, frames)))
        // piso de ruido adaptativo: el umbral sube un poco en ambientes ruidosos (máx. 0.06)
        if noiseFloor == 0 { noiseFloor = min(rms, 0.03) }
        let threshold = max(0.018, min(0.06, noiseFloor * 3.0))
        if rms > threshold {
            let now = CACurrentMediaTime()
            if !heardVoice { firstVoiceAt = now }
            heardVoice = true
            lastVoiceAt = now
        } else {
            noiseFloor = noiseFloor * 0.995 + rms * 0.005
        }
        let d = samples.withUnsafeBytes { Data($0) }
        pcmLock.lock()
        pcm.append(d)
        pcmLock.unlock()
    }

    /// Solo pruebas: simula que el usuario acaba de hablar y luego calló, para probar el fin de frase.
    func debugMarkSpeech(silence: CFTimeInterval = 1.2) {
        let now = CACurrentMediaTime()
        heardVoice = true
        lastVoiceAt = now - silence
        firstVoiceAt = lastVoiceAt - 0.5   // 0.5 s de voz antes del silencio
        recordingStartedAt = min(recordingStartedAt, now - 1.0)
    }

    // MARK: Detener / finalizar

    static func buildWAV(_ data: Data, sampleRate srDouble: Double) -> Data {
        var wav = Data()
        func le32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { wav.append(contentsOf: $0) } }
        func le16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { wav.append(contentsOf: $0) } }
        let dataSize = UInt32(data.count)
        let sr = UInt32(srDouble)
        wav.append("RIFF".data(using: .ascii)!)
        le32(36 + dataSize)
        wav.append("WAVE".data(using: .ascii)!)
        wav.append("fmt ".data(using: .ascii)!)
        le32(16); le16(1); le16(1); le32(sr); le32(sr * 2); le16(2); le16(16)
        wav.append("data".data(using: .ascii)!)
        le32(dataSize)
        wav.append(data)
        return wav
    }

    private func writeCapturedWAV() -> Bool {
        pcmLock.lock(); let data = pcm; let sr = recSampleRate; pcmLock.unlock()
        let frames = data.count / 2
        guard sr > 0, Double(frames) >= sr * 0.25, !data.isEmpty else { return false }
        let wav = VoiceManager.buildWAV(data, sampleRate: sr)
        do {
            try wav.write(to: URL(fileURLWithPath: wavPath), options: .atomic)
            return true
        } catch {
            plog("no se pudo escribir el wav: \(error)")
            return false
        }
    }

    /// Detiene la grabación, escribe el WAV y devuelve true si hubo audio suficiente.
    func stopRecording() -> Bool {
        cancelPendingStart()
        stopStallWatchdog()
        guard isRecording else { return false }
        stopEngineOnly()
        isRecording = false
        interruptedCapture = false
        return writeCapturedWAV()
    }

    /// Finaliza una captura que se cortó por una interrupción no recuperable (conserva el audio capturado).
    func finalizeInterruptedCapture() -> Bool {
        guard interruptedCapture else { return false }
        interruptedCapture = false
        stopStallWatchdog()
        stopEngineOnly()
        isRecording = false
        return writeCapturedWAV()
    }

    /// Detiene la grabación descartando el audio (sin transcribir).
    func cancelRecording() {
        cancelPendingStart()
        stopStallWatchdog()
        if isRecording || engine != nil {
            stopEngineOnly()
            isRecording = false
        }
        interruptedCapture = false
        pcmLock.lock(); pcm = Data(); pcmLock.unlock()
    }

    // MARK: Solo pruebas (inyección de audio)

    /// Inyecta un WAV PCM 16 bits mono (a la misma frecuencia de muestreo de la grabación) como si el
    /// micrófono lo hubiera captado. Permite probar dictados largos e interrupciones sin hablar.
    @discardableResult
    func debugInjectWAV(_ path: String) -> [String: Any] {
        guard isRecording else { return ["ok": false, "error": "no está grabando"] }
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return ["ok": false, "error": "no se pudo leer \(path)"] }
        guard d.count > 44, d.prefix(4) == Data("RIFF".utf8) else { return ["ok": false, "error": "no es un WAV"] }
        var pos = 12
        var channels = 0, rate = 0, bits = 0
        var pcmStart = -1, pcmLen = 0
        while pos + 8 <= d.count {
            let id = d.subdata(in: pos..<pos+4)
            let sz = Int(d[pos+4]) | (Int(d[pos+5]) << 8) | (Int(d[pos+6]) << 16) | (Int(d[pos+7]) << 24)
            if id == Data("fmt ".utf8), pos + 24 <= d.count {
                channels = Int(d[pos+10]) | (Int(d[pos+11]) << 8)
                rate = Int(d[pos+12]) | (Int(d[pos+13]) << 8) | (Int(d[pos+14]) << 16) | (Int(d[pos+15]) << 24)
                bits = Int(d[pos+22]) | (Int(d[pos+23]) << 8)
            } else if id == Data("data".utf8) {
                pcmStart = pos + 8
                pcmLen = min(sz, d.count - pcmStart)
                break
            }
            pos += 8 + sz + (sz & 1)
        }
        guard pcmStart >= 0, pcmLen > 0 else { return ["ok": false, "error": "WAV sin datos"] }
        guard channels == 1, bits == 16 else { return ["ok": false, "error": "WAV debe ser PCM 16-bit mono (ch=\(channels) bits=\(bits))"] }
        guard recSampleRate > 0, abs(Double(rate) - recSampleRate) < 1 else { return ["ok": false, "error": "frecuencia \(rate) != \(recSampleRate)"] }
        let chunk = d.subdata(in: pcmStart..<pcmStart+pcmLen)
        pcmLock.lock(); pcm.append(chunk); pcmLock.unlock()
        let now = CACurrentMediaTime()
        if !heardVoice { heardVoice = true; firstVoiceAt = now }
        lastVoiceAt = now
        lastBufferAt = now
        return ["ok": true, "frames": pcmLen / 2, "seconds": Double(pcmLen / 2) / recSampleRate, "total_seconds": capturedSeconds]
    }

    // MARK: Whisper local (por partes para dictados largos)

    static let chileanPrompt = "Conversación informal en español de Chile: sabí, sabís, cachái, cachai, al tiro, altiro, po, poh, fome, bacán, caleta, harto, pal gato, qué lata, filo, pololo, polola, pega, carrete, carretear, once, lucas, tinca, cuático, brígido, charcha, condoro, chamullo, cahuín, weón, huevón, guagua, micro, taco, trámite, ¿sabí?, ¿cachái?, ¿te fijái?."
    // Troceado para dictados largos: cada parte debe caber en UNA ventana de 30 s de Whisper.
    // (Antes se hacían partes de 60 s; al abarcar 2 ventanas, Whisper saltaba frases en los bordes
    // o alucinaba texto en pausas. Partes de ≤ 28,5 s cortadas en silencios reales no pierden nada.)
    static let chunkTargetSeconds: Double = 24.5
    static let chunkMinSeconds: Double = 12
    static let chunkMaxSeconds: Double = 28.5
    static let chunkPauseSeconds: Double = 0.18

    /// Parte el PCM (Int16 mono) en trozos de 12–28,5 s cortando en el centro de pausas reales
    /// (silencios ≥ 0,18 s, con umbral adaptado al ruido de fondo) cerca de los 24,5 s.
    static func chunkRanges(data: Data, sampleRate sr: Double) -> [Range<Int>] {
        let totalFrames = data.count / 2
        guard totalFrames > 0, sr > 0 else { return [] }
        let maxF = Int(sr * chunkMaxSeconds)
        let minF = Int(sr * chunkMinSeconds)
        let tgtF = Int(sr * chunkTargetSeconds)
        let win = max(1, Int(sr * 0.02))               // ventanas de 20 ms para medir energía
        if totalFrames <= maxF { return [0..<data.count] }

        // 1) Energía (RMS) por ventana de 20 ms
        let windows = totalFrames / win
        var energies: [Double] = []
        energies.reserveCapacity(windows)
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let p = raw.bindMemory(to: Int16.self)
            for w in 0..<windows {
                let base = w * win
                var sum = 0.0
                for i in 0..<win { let v = Double(p[base + i]); sum += v * v }
                energies.append(sqrt(sum / Double(win)))
            }
        }
        // 2) Umbral de silencio adaptado al ruido de fondo (percentil 10)
        let sorted = energies.sorted()
        let p10 = sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, sorted.count / 10)]
        let thr = max(180.0, min(900.0, p10 * 2.5 + 60.0))
        // 3) Rachas de silencio (unidas si hay un hueco < 50 ms)
        var runs: [(Int, Int)] = []   // en ventanas [a, b)
        var i = 0
        while i < windows {
            if energies[i] < thr {
                var j = i + 1
                while j < windows && energies[j] < thr { j += 1 }
                if let last = runs.last, Double(i - last.1) * Double(win) / sr < 0.05 {
                    runs[runs.count - 1].1 = j
                } else {
                    runs.append((i, j))
                }
                i = j
            } else { i += 1 }
        }
        let pauses: [(Int, Int)] = runs.compactMap { (a, b) in
            let frames = (b - a) * win
            guard Double(frames) / sr >= chunkPauseSeconds else { return nil }
            let mid = (a * win + b * win) / 2
            return (mid, frames)
        }

        // 4) Cortar en la pausa más cercana a 24,5 s (desempate: la pausa más larga) dentro de 12–28,5 s
        var ranges: [Range<Int>] = []
        var start = 0
        var guardCount = 0
        while start < totalFrames && guardCount < 10000 {
            guardCount += 1
            let remaining = totalFrames - start
            if remaining <= maxF {
                ranges.append((start * 2)..<(totalFrames * 2))
                break
            }
            let lo = start + minF
            let hi = min(start + maxF, totalFrames)
            var bestCut = -1
            var bestScore = Double.infinity
            var bestPause = -1
            for (mid, dur) in pauses where mid >= lo && mid <= hi {
                let score = abs(Double(mid - (start + tgtF))) / sr
                if score < bestScore - 0.0001 || (abs(score - bestScore) <= 0.0001 && dur > bestPause) {
                    bestScore = score; bestCut = mid; bestPause = dur
                }
            }
            if bestCut <= start { bestCut = min(start + tgtF, hi) }
            ranges.append((start * 2)..<(bestCut * 2))
            start = bestCut
        }
        return ranges
    }

    private static func runWhisper(bin: String, model: String, wav: String, timeout: TimeInterval) -> (text: String, ok: Bool) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        // Idioma de Whisper según config.language (inglés por defecto en builds públicas; es-CL conserva la pista chilena).
        var args = ["-m", model, "-f", wav]
        switch NebuConfig.language() {
        case "es-CL": args += ["-l", "es", "--prompt", chileanPrompt]
        case "es": args += ["-l", "es"]
        case "en": args += ["-l", "en"]
        case "fr": args += ["-l", "fr"]
        case "it": args += ["-l", "it"]
        case "pt": args += ["-l", "pt"]
        case "de": args += ["-l", "de"]
        default: args += ["-l", "auto"]
        }
        args += ["-nt", "-np"]
        p.arguments = args
        let outPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return ("", false) }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        var outData = Data()
        let readDone = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            readDone.signal()
        }
        p.waitUntilExit()
        killer.cancel()
        readDone.wait()
        let out = String(data: outData, encoding: .utf8) ?? ""
        var text = out.trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.replacingOccurrences(of: "[BLANK_AUDIO]", with: "")
        text = text.replacingOccurrences(of: "\n", with: " ")
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return (text, p.terminationStatus == 0 && !text.isEmpty)
    }

    func transcribe(completion: @escaping (VoiceResult) -> Void) {
        let bin = whisperBin, model = whisperModel
        guard FileManager.default.isExecutableFile(atPath: bin) else {
            completion(.failure("No está instalado whisper-cli en \(bin)")); return
        }
        guard FileManager.default.fileExists(atPath: model) else {
            completion(.failure("Falta el modelo de Whisper en \(model)")); return
        }
        pcmLock.lock(); let data = pcm; let rate = recSampleRate; pcmLock.unlock()
        guard rate > 0, data.count >= 2 else { completion(.failure("No te entendí (no se detectó voz).")); return }
        let ranges = VoiceManager.chunkRanges(data: data, sampleRate: rate)
        guard !ranges.isEmpty else { completion(.failure("No te entendí (no se detectó voz).")); return }
        let total = ranges.count
        let totalDuration = Double(data.count / 2) / rate
        DispatchQueue.main.async {
            self.chunkTotal = total; self.chunkDone = 0
            if total > 1 { self.onTranscribeProgress?(0, total) }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let dir = NSTemporaryDirectory() + "nebu-whisper-" + UUID().uuidString
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(atPath: dir) }
            var parts: [String] = []
            var failed = 0
            for (idx, r) in ranges.enumerated() {
                DispatchQueue.main.async { self.chunkDone = idx + 1; if total > 1 { self.onTranscribeProgress?(idx + 1, total) } }
                let chunk = data.subdata(in: r)
                let cwav = dir + String(format: "/part-%03d.wav", idx)
                do { try VoiceManager.buildWAV(chunk, sampleRate: rate).write(to: URL(fileURLWithPath: cwav)) } catch { failed += 1; continue }
                // Tiempo máximo generoso por parte (nunca el viejo tope fijo de 90 s para todo el dictado).
                let timeout = max(180.0, totalDuration * 1.5 + 60.0)
                var text = ""
                var ok = false
                for attempt in 0..<2 {
                    let res = VoiceManager.runWhisper(bin: bin, model: model, wav: cwav, timeout: timeout)
                    if res.ok { text = res.text; ok = true; break }
                    if res.text.isEmpty == false { text = res.text; ok = true; break }
                    if attempt == 0 { usleep(350_000) }
                }
                if ok && !text.isEmpty { parts.append(text) } else { failed += 1; plog("whisper: parte \(idx + 1)/\(total) falló") }
            }
            let joined = parts.joined(separator: " ").replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                if joined.isEmpty {
                    completion(.failure("No te entendí (no se detectó voz)."))
                } else if failed > 0 {
                    completion(.partial(joined, total - failed, total))
                } else {
                    completion(.success(joined))
                }
            }
        }
    }

}

// MARK: - Puente con la sesión de OpenCode (modo sin API key)

enum VoiceBridge {
    struct Service { let url: String; let password: String }

    static func service() throws -> Service {
        let path = NSHomeDirectory() + "/.local/state/opencode/service.json"
        guard let data = FileManager.default.contents(atPath: path),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let url = obj["url"] as? String, let password = obj["password"] as? String else {
            throw NSError(domain: "skydive", code: 1, userInfo: [NSLocalizedDescriptionKey: "No encuentro OpenCode abierto. Abre la app OpenCode y reintenta, o configura tu API key en ⚙."])
        }
        return Service(url: url, password: password)
    }

    static func request(_ svc: Service, method: String, path: String, body: [String: Any]? = nil) async throws -> (Int, Any) {
        guard let url = URL(string: svc.url + path) else {
            throw NSError(domain: "skydive", code: 2, userInfo: [NSLocalizedDescriptionKey: "URL local inválida."])
        }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = method
        let token = Data(("opencode:" + svc.password).utf8).base64EncodedString()
        req.setValue("Basic " + token, forHTTPHeaderField: "Authorization")
        if let body = body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) ?? [:]
        return (code, json)
    }

    /// Envía el texto a la sesión activa de Nebu en el repo (NEBU_HOME, por defecto ~/nebu; o la crea) y devuelve su id.
    static func sendVoiceText(_ text: String, forcedSessionID: String? = nil) async throws -> String {
        let svc = try service()
        let dir = SKYDIVE_DIR
        var sid = forcedSessionID

        if sid == nil {
            let enc = dir.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? dir
            let (code, json) = try await request(svc, method: "GET", path: "/api/session?directory=\(enc)&limit=40")
            guard code == 200, let dict = json as? [String: Any], let items = dict["data"] as? [[String: Any]] else {
                throw NSError(domain: "skydive", code: 3, userInfo: [NSLocalizedDescriptionKey: "OpenCode respondió \(code) al listar sesiones."])
            }
            struct Cand { let id: String; let viewed: Double?; let updated: Double; let title: String }
            var cands: [Cand] = []
            for s in items {
                guard let id = s["id"] as? String else { continue }
                if s["parentID"] is String { continue }
                let loc = s["location"] as? [String: Any]
                let sdir = (loc?["directory"] as? String) ?? (s["directory"] as? String) ?? ""
                if sdir != dir { continue }
                if (s["agent"] as? String ?? "") != "skydive" { continue }
                let t = s["time"] as? [String: Any] ?? [:]
                let viewed = (t["viewed"] as? NSNumber)?.doubleValue
                let updated = (t["updated"] as? NSNumber)?.doubleValue ?? 0
                cands.append(Cand(id: id, viewed: viewed, updated: updated, title: s["title"] as? String ?? ""))
            }
            let viewedCands = cands.filter { $0.viewed != nil }
            let pool = viewedCands.isEmpty ? cands : viewedCands
            if let best = pool.max(by: { a, b in
                if let av = a.viewed, let bv = b.viewed { return av < bv }
                return a.updated < b.updated
            }) {
                sid = best.id
                plog("sesión destino: \(best.id) (\(best.title))")
            } else {
                let (cc, cj) = try await request(svc, method: "POST", path: "/api/session", body: [
                    "title": "Nebu",
                    "location": ["directory": dir],
                    "agent": "skydive",
                    "model": ["providerID": "opencode", "id": "muse-ember-1.1-free"],
                ])
                guard (cc == 200 || cc == 201), let cdata = (cj as? [String: Any])?["data"] as? [String: Any], let cid = cdata["id"] as? String else {
                    throw NSError(domain: "skydive", code: 4, userInfo: [NSLocalizedDescriptionKey: "No pude crear una sesión en OpenCode (HTTP \(cc))."])
                }
                sid = cid
                plog("sesión nueva creada: \(cid)")
            }
        }

        let (pc, pj) = try await request(svc, method: "POST", path: "/api/session/\(sid!)/prompt", body: [
            "text": text,
            "delivery": "queue",
        ])
        guard pc == 200 || pc == 201 || pc == 202 else {
            let msg = ((pj as? [String: Any])?["message"] as? String) ?? "HTTP \(pc)"
            throw NSError(domain: "skydive", code: 5, userInfo: [NSLocalizedDescriptionKey: "OpenCode rechazó el mensaje: \(msg)"])
        }
        return sid!
    }
}

