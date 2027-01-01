import AppKit
import QuartzCore

// MARK: - El lugarcito de Nebu (Rinconera Rincón)
//
// Una cajita acogedora en la esquina inferior derecha de cada pantalla, justo encima del Dock.
// Nebu puede ser agarrado con el mouse (click sostenido) y arrastrado hasta acá; al soltarlo
// dentro de la zona (con imán) se acomoda en el sillón con un rebote suave y queda anidado ahí.
// Cuando está en su lugarcito decide solito qué hacer: descansar, mirar tele, jugar a la Play,
// dormir, escuchar música, tomar once, comer algo o prender/apagar la luz.

// MARK: - Modelo de actividades

enum LugarcitoActivity: String {
    case fuera, descansar, tele, jugar, dormir, musica, once, snack, fiesta, vibecoding

    var nameES: String {
        switch self {
        case .fuera: return "fuera"
        case .descansar: return "descansando"
        case .tele: return "mirando tele"
        case .jugar: return "jugando a la Play"
        case .dormir: return "durmiendo"
        case .musica: return "escuchando música"
        case .once: return "tomando once"
        case .snack: return "picoteando algo"
        case .fiesta: return "de fiesta"
        case .vibecoding: return "vibecodeando"
        }
    }

    var animName: String {
        switch self {
        case .descansar: return "nebu_lugarcito_descanso"
        case .tele: return "nebu_lugarcito_tele"
        case .jugar: return "nebu_lugarcito_jugar"
        case .dormir: return "nebu_lugarcito_dormir"
        case .musica: return "nebu_lugarcito_baila"
        case .once: return "nebu_lugarcito_once"
        case .snack: return "nebu_lugarcito_comiendo"
        case .fiesta: return "nebu_lugarcito_fiesta"
        case .vibecoding: return "nebu_lugarcito_vibecoding"
        case .fuera: return ""
        }
    }

    var tvMode: LugarcitoTVMode {
        switch self {
        case .descansar: return .cozy
        case .tele: return .tele
        case .jugar: return .game
        case .dormir: return .off
        case .musica: return .music
        case .once: return .cozy
        case .snack: return .cozy
        case .fiesta: return .music
        case .vibecoding: return .code
        case .fuera: return .off
        }
    }

    var durationRange: ClosedRange<Double> {
        switch self {
        case .descansar: return 14...24
        case .tele: return 14...26
        case .jugar: return 18...32
        case .dormir: return 26...48
        case .musica: return 10...16
        case .once: return 8...13
        case .snack: return 7...11
        case .fiesta: return 8...12
        case .vibecoding: return 20...38
        case .fuera: return 1...1
        }
    }

    var isActive: Bool {
        switch self {
        case .tele, .jugar, .musica, .once, .snack, .fiesta, .vibecoding: return true
        default: return false
        }
    }
}

enum LugarcitoTVMode: String {
    case off, cozy, tele, game, music, code

    var frameCount: Int {
        switch self {
        case .off: return 0
        case .game, .tele: return 16
        case .music, .cozy, .code: return 12
        }
    }
    var frameDelay: Double {
        switch self {
        case .game: return 0.13
        case .tele: return 0.16
        case .music: return 0.11
        case .cozy: return 0.22
        case .code: return 0.14
        case .off: return 0.2
        }
    }
    var glowImageName: String? {
        switch self {
        case .cozy: return "tv_glow_warm.png"
        case .tele: return "tv_glow_cool.png"
        case .game: return "tv_glow_game.png"
        case .music: return "tv_glow_music.png"
        case .code: return "tv_glow_code.png"
        case .off: return nil
        }
    }
}

enum LugarcitoGrabSource {
    case panel
    case lugarcito(LugarcitoBox)
}

// MARK: - Carga de imágenes

enum LugarcitoAssets {
    static let sceneW: CGFloat = 210
    static let sceneH: CGFloat = 126
    static let scenePad: CGFloat = 8
    static let windowSize = CGSize(width: sceneW + scenePad * 2, height: sceneH + scenePad * 2)
    // Escena pixel-art nativa 210×126 px = 210×126 pt (1 px de arte = 1 pt = 2 px Retina).
    // Nebu se dibuja en una celda de 100 pt (sus píxeles son ~2,8 pt: más "gruesos" que la pieza).
    static let petStage: CGFloat = 100
    /// Centro de la celda de Nebu en coordenadas de la tarjeta (origen abajo-izquierda).
    /// y=60 lo deja sentado en el sofá: su cuerpo queda sobre el cojín y las patitas tras la primera fila.
    static let petCenterLocal = CGPoint(x: 100, y: 60)
    /// Animaciones v3 (pixel-art fino, celda 396×396 con bloques de 12/6 px escalados 2/3):
    /// se dibujan en una celda de 132 pt (1 pt = 3 px de celda) para que el bloque de 12 px
    /// mida 2.67 pt, casi lo mismo que los 2.78 pt de las animaciones clásicas, y para que
    /// los props extendidos (burbuja de comida, código, control remoto, MacBook) quepan enteros.
    static let petStageV3: CGFloat = 132
    static let petCenterV3 = CGPoint(x: 100, y: 62)
    static let v3AnimNames: Set<String> = [
        "nebu_lugarcito_descanso", "nebu_lugarcito_tele", "nebu_lugarcito_jugar",
        "nebu_lugarcito_dormir", "nebu_lugarcito_vibecoding", "nebu_lugarcito_comiendo",
        "nebu_lugarcito_once", "nebu_lugarcito_baila", "nebu_lugarcito_fiesta",
        "nebu_lugarcito_saludo", "nebu_lugarcito_prender", "nebu_lugarcito_apagar",
        "nebu_lugarcito_compu_tomar", "nebu_lugarcito_compu_dejar",
    ]
    static func petLayout(for name: String) -> (stage: CGFloat, center: CGPoint) {
        v3AnimNames.contains(name) ? (petStageV3, petCenterV3) : (petStage, petCenterLocal)
    }
    static let petHitLocal = CGRect(x: 68, y: 24, width: 64, height: 45)
    /// Pantalla de la tele (78×42 pt) — sus frames miden 156×84 px (0.5 pt/px, la mayor densidad).
    static let tvScreenLocal = CGRect(x: 119, y: 73, width: 78, height: 42)
    /// Ventana con la vista de Rancagua (40×32 pt/px).
    static let windowViewLocal = CGRect(x: 11, y: 79, width: 40, height: 32)
    /// MacBook cerrado descansando en el sofá (24×12 pt/px).
    static let laptopRestLocal = CGRect(x: 120, y: 25, width: 24, height: 12)
    static let dropMagnetMargin: CGFloat = 36
    // Agrandar la pieza: cursor en la esquina superior izquierda de la habitación
    static let zoomScale: CGFloat = 2.0          // 2× exacto (pixel-art nítido: 1 px de arte = 2 pt = 4 px Retina)
    static let zoomHotSize: CGFloat = 34         // cuadro caliente desde la esquina superior izquierda de la tarjeta
    static let zoomHotMargin: CGFloat = 4        // margen hacia afuera para acertar fácil
    static let zoomDwell: CFTimeInterval = 0.10  // tiempo mínimo con el cursor ahí antes de agrandar
    static let zoomLeaveGrace: CFTimeInterval = 0.18 // margen al sacar el cursor del cuadro agrandado
    static let zoomLeaveMargin: CGFloat = 14     // tolerancia alrededor del cuadro agrandado
    static let zoomCooldown: CFTimeInterval = 0.45 // pausa tras achicar para no re-agrandar por accidente

    static func fileURL(_ name: String) -> URL? {
        var paths: [String] = []
        if let r = Bundle.main.resourcePath { paths.append(r + "/nebu/lugarcito/" + name) }
        paths.append(SKYDIVE_DIR + "/nebu/lugarcito/" + name)
        for p in paths where FileManager.default.fileExists(atPath: p) {
            return URL(fileURLWithPath: p)
        }
        return nil
    }

    static func loadImage(_ name: String) -> CGImage? {
        guard let u = fileURL(name), let src = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    static func loadGIF(_ name: String) -> LugarcitoAnim? {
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
        return LugarcitoAnim(frames: frames, delays: delays)
    }
}

struct LugarcitoAnim {
    let frames: [CGImage]
    let delays: [Double]
    var total: Double { delays.reduce(0, +) }
}

// MARK: - Ventanas y vistas

final class LugarcitoPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Tarjeta ilustrada del lugarcito (pixel-art): ventana con clima, pared de ladrillos, tele grande,
/// sofá en dos capas (Nebu queda sentado entre el respaldo y la primera fila), MacBook, luces y FX.
final class LugarcitoCardView: NSView {
    let shadowLayer = CALayer()
    let cardLayer = CALayer()
    let windowViewLayer = CALayer()
    let windowRainLayer = CALayer()
    let roomLayer = CALayer()
    let lampGlowLayer = CALayer()
    let nightLayer = CALayer()
    let tvGlowLayer = CALayer()
    let tvScreenLayer = CALayer()
    let sofaBackLayer = CALayer()
    let petLayer = CALayer()
    let laptopLayer = CALayer()
    let sofaFrontLayer = CALayer()
    let hintLayer = CALayer()
    let zoomHintLayer = CALayer()
    let storeWhiteLayer = CALayer()
    let fxDotLayer = CALayer()
    let fxStarLayer = CALayer()
    private var zoomHintMode = -1

    var cardRect: CGRect { CGRect(x: LugarcitoAssets.scenePad, y: LugarcitoAssets.scenePad, width: LugarcitoAssets.sceneW, height: LugarcitoAssets.sceneH) }
    var cardCenter: CGPoint { CGPoint(x: cardRect.midX, y: cardRect.midY) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.backgroundColor = NSColor.clear.cgColor

        let card = cardRect
        shadowLayer.frame = card
        shadowLayer.backgroundColor = NSColor.black.withAlphaComponent(0.01).cgColor
        shadowLayer.shadowPath = CGPath(roundedRect: CGRect(origin: .zero, size: card.size), cornerWidth: 13, cornerHeight: 13, transform: nil)
        shadowLayer.shadowColor = NSColor.black.cgColor
        shadowLayer.shadowOpacity = 0.42
        shadowLayer.shadowRadius = 10
        shadowLayer.shadowOffset = CGSize(width: 0, height: -3)

        cardLayer.frame = card
        cardLayer.cornerRadius = 13
        cardLayer.masksToBounds = true
        cardLayer.backgroundColor = NSColor(calibratedRed: 0.04, green: 0.08, blue: 0.13, alpha: 1).cgColor

        layer?.addSublayer(shadowLayer)
        layer?.addSublayer(cardLayer)

        let b = cardLayer.bounds
        // capas de fondo (orden de atrás hacia adelante)
        windowViewLayer.frame = LugarcitoAssets.windowViewLocal
        windowRainLayer.frame = LugarcitoAssets.windowViewLocal
        for l in [windowViewLayer, windowRainLayer] {
            l.contentsGravity = .resize
            l.magnificationFilter = .nearest
            l.minificationFilter = .nearest
            l.masksToBounds = true
            cardLayer.addSublayer(l)
        }
        windowRainLayer.isHidden = true

        for l in [roomLayer, lampGlowLayer, nightLayer, tvGlowLayer] {
            l.frame = b
            l.contentsGravity = .resize
            l.masksToBounds = true
            if l === roomLayer {
                l.magnificationFilter = .nearest
                l.minificationFilter = .nearest
            }
            cardLayer.addSublayer(l)
        }
        nightLayer.opacity = 0
        nightLayer.isHidden = true
        lampGlowLayer.opacity = 1
        tvGlowLayer.opacity = 0
        tvGlowLayer.isHidden = true

        tvScreenLayer.frame = LugarcitoAssets.tvScreenLocal
        tvScreenLayer.cornerRadius = 1
        tvScreenLayer.contentsGravity = .resize
        tvScreenLayer.backgroundColor = NSColor.clear.cgColor
        tvScreenLayer.magnificationFilter = .nearest
        tvScreenLayer.minificationFilter = .nearest
        tvScreenLayer.masksToBounds = true
        tvScreenLayer.isHidden = true
        cardLayer.addSublayer(tvScreenLayer)

        sofaBackLayer.frame = b
        sofaBackLayer.contentsGravity = .resize
        sofaBackLayer.magnificationFilter = .nearest
        sofaBackLayer.minificationFilter = .nearest
        cardLayer.addSublayer(sofaBackLayer)

        petLayer.bounds = CGRect(x: 0, y: 0, width: LugarcitoAssets.petStage, height: LugarcitoAssets.petStage)
        petLayer.position = LugarcitoAssets.petCenterLocal
        petLayer.contentsGravity = .resize
        petLayer.magnificationFilter = .nearest
        petLayer.minificationFilter = .linear
        petLayer.isHidden = true
        petLayer.zPosition = 10
        petLayer.shadowColor = NSColor.black.cgColor
        petLayer.shadowOpacity = 0.32
        petLayer.shadowRadius = 4
        petLayer.shadowOffset = CGSize(width: 0, height: -2)
        cardLayer.addSublayer(petLayer)

        laptopLayer.frame = LugarcitoAssets.laptopRestLocal
        laptopLayer.contentsGravity = .resize
        laptopLayer.magnificationFilter = .nearest
        laptopLayer.minificationFilter = .nearest
        laptopLayer.masksToBounds = true
        laptopLayer.isHidden = true
        cardLayer.addSublayer(laptopLayer)

        sofaFrontLayer.frame = b
        sofaFrontLayer.contentsGravity = .resize
        sofaFrontLayer.magnificationFilter = .nearest
        sofaFrontLayer.minificationFilter = .nearest
        cardLayer.addSublayer(sofaFrontLayer)

        hintLayer.frame = b
        hintLayer.cornerRadius = 13
        hintLayer.borderColor = NSColor(calibratedRed: 0.94, green: 0.76, blue: 0.42, alpha: 1).cgColor
        hintLayer.borderWidth = 0
        hintLayer.opacity = 0
        hintLayer.zPosition = 20
        cardLayer.addSublayer(hintLayer)

        // lupita de la esquina superior izquierda: pista de que la pieza se puede agrandar
        zoomHintLayer.frame = CGRect(x: 4, y: LugarcitoAssets.sceneH - 4 - 16, width: 16, height: 16)
        zoomHintLayer.contentsGravity = .resize
        zoomHintLayer.magnificationFilter = .nearest
        zoomHintLayer.minificationFilter = .nearest
        zoomHintLayer.opacity = 0.62
        zoomHintLayer.zPosition = 24
        cardLayer.addSublayer(zoomHintLayer)

        // capa blanca para la animación «guarda tu pieza» (dentro de la tarjeta, se encoge con ella)
        storeWhiteLayer.frame = b
        storeWhiteLayer.backgroundColor = NSColor(calibratedWhite: 1.0, alpha: 1).cgColor
        storeWhiteLayer.opacity = 0
        storeWhiteLayer.isHidden = true
        storeWhiteLayer.zPosition = 30
        cardLayer.addSublayer(storeWhiteLayer)

        // puntito blanco y estrella de cuatro puntas (encima de la tarjeta, en la raíz de la vista)
        fxDotLayer.bounds = CGRect(x: 0, y: 0, width: 8, height: 8)
        fxDotLayer.position = cardCenter
        fxDotLayer.contentsGravity = .resize
        fxDotLayer.magnificationFilter = .nearest
        fxDotLayer.minificationFilter = .nearest
        fxDotLayer.isHidden = true
        fxDotLayer.zPosition = 40
        fxStarLayer.bounds = CGRect(x: 0, y: 0, width: 24, height: 24)
        fxStarLayer.position = cardCenter
        fxStarLayer.contentsGravity = .resize
        fxStarLayer.magnificationFilter = .nearest
        fxStarLayer.minificationFilter = .nearest
        fxStarLayer.isHidden = true
        fxStarLayer.zPosition = 41
        layer?.addSublayer(fxDotLayer)
        layer?.addSublayer(fxStarLayer)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func loadBase() {
        roomLayer.contents = LugarcitoAssets.loadImage("bg.png")
        lampGlowLayer.contents = LugarcitoAssets.loadImage("lamp_glow.png")
        nightLayer.contents = LugarcitoAssets.loadImage("night_dim.png")
        sofaBackLayer.contents = LugarcitoAssets.loadImage("sofa_back.png")
        sofaFrontLayer.contents = LugarcitoAssets.loadImage("sofa_front.png")
        laptopLayer.contents = LugarcitoAssets.loadImage("laptop_rest.png")
        windowViewLayer.contents = LugarcitoAssets.loadImage("window_day_clear.png")
        fxDotLayer.contents = LugarcitoAssets.loadImage("store_dot.png")
        fxStarLayer.contents = LugarcitoAssets.loadImage("store_star.png")
        zoomHintLayer.contents = LugarcitoAssets.loadImage("zoom_hint.png")
    }

    /// Lupita de la esquina: normal 0.62, resaltada 1.0 cuando el cursor está en la esquina, tenue cuando está agrandada.
    func setZoomHint(armed: Bool, zoomed: Bool) {
        let mode = zoomed ? 2 : (armed ? 1 : 0)
        guard mode != zoomHintMode else { return }
        zoomHintMode = mode
        zoomHintLayer.removeAnimation(forKey: "zoomHintPulse")
        CATransaction.begin(); CATransaction.setDisableActions(true)
        zoomHintLayer.opacity = zoomed ? 0.20 : (armed ? 1.0 : 0.62)
        let sc: CGFloat = armed ? 1.20 : 1.0
        zoomHintLayer.transform = CATransform3DMakeScale(sc, sc, 1)
        CATransaction.commit()
        if armed && !zoomed {
            let p = CABasicAnimation(keyPath: "transform.scale")
            p.fromValue = 0.9; p.toValue = 1.20
            p.duration = 0.18
            p.timingFunction = CAMediaTimingFunction(name: .easeOut)
            zoomHintLayer.add(p, forKey: "zoomHintPulse")
        }
    }

    func setWindowView(_ image: CGImage?, rain: CGImage?, rainVisible: Bool) {
        windowViewLayer.contents = image
        windowViewLayer.isHidden = (image == nil)
        windowRainLayer.contents = rain
        windowRainLayer.isHidden = !rainVisible || rain == nil
    }
    func setWindowRainImage(_ image: CGImage?) {
        guard let image = image else { return }
        windowRainLayer.contents = image
    }

    func setTVGlowImage(_ img: CGImage?) {
        tvGlowLayer.contents = img
        tvGlowLayer.isHidden = (img == nil)
    }
    func setTVScreenImage(_ img: CGImage?) {
        tvScreenLayer.contents = img
        tvScreenLayer.isHidden = (img == nil)
    }
    func setPetImage(_ img: CGImage?) {
        petLayer.contents = img
        petLayer.isHidden = (img == nil)
    }
    func setPetVisible(_ v: Bool) {
        petLayer.isHidden = !v || petLayer.contents == nil
    }
    /// Ajusta la celda de Nebu al tamaño/centro de la animación (v3: 132 pt; clásicas: 100 pt).
    func applyPetLayout(for name: String) {
        let lay = LugarcitoAssets.petLayout(for: name)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        petLayer.bounds = CGRect(x: 0, y: 0, width: lay.stage, height: lay.stage)
        petLayer.position = lay.center
        CATransaction.commit()
    }
    func setLaptopRestingVisible(_ v: Bool) {
        laptopLayer.isHidden = !v || laptopLayer.contents == nil
    }

    private func fade(_ layer: CALayer, to value: Float, duration: CFTimeInterval) {
        let old = layer.presentation()?.opacity ?? layer.opacity
        layer.opacity = value
        guard duration > 0, abs(old - value) > 0.001 else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = NSNumber(value: old)
        a.toValue = NSNumber(value: value)
        a.duration = duration
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(a, forKey: "lugarcitoFade")
    }

    func applyLamp(_ on: Bool, animated: Bool) {
        let d: CFTimeInterval = animated ? 0.38 : 0
        fade(lampGlowLayer, to: on ? 1 : 0, duration: d)
        fade(nightLayer, to: on ? 0 : 1, duration: d)
        if !animated { nightLayer.isHidden = on }
        DispatchQueue.main.asyncAfter(deadline: .now() + d + 0.05) { [weak self] in
            self?.nightLayer.isHidden = (self?.nightLayer.opacity ?? 0) < 0.01
        }
    }

    func applyTVGlow(opacity: Float, image: CGImage?, animated: Bool) {
        setTVGlowImage(image)
        let d: CFTimeInterval = animated ? 0.32 : 0
        fade(tvGlowLayer, to: opacity, duration: d)
        if image != nil, opacity > 0.01, !animated {
            tvGlowLayer.opacity = opacity
        }
    }

    func landingBounce() {
        let a = CAKeyframeAnimation(keyPath: "transform.scale")
        a.values = [1.16, 0.90, 1.06, 0.975, 1.0]
        a.keyTimes = [0, 0.36, 0.58, 0.8, 1]
        a.duration = 0.36
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        petLayer.add(a, forKey: "lugarcitoLanding")
    }

    func setHint(_ on: Bool) {
        if on {
            hintLayer.borderWidth = 4
            hintLayer.borderColor = NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.36, alpha: 1).cgColor
            hintLayer.backgroundColor = NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.45, alpha: 0.10).cgColor
            hintLayer.opacity = 1
            if hintLayer.animation(forKey: "hintPulse") == nil {
                let p = CABasicAnimation(keyPath: "opacity")
                p.fromValue = 0.62; p.toValue = 1.0
                p.duration = 0.5
                p.autoreverses = true
                p.repeatCount = .greatestFiniteMagnitude
                p.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                hintLayer.add(p, forKey: "hintPulse")
            }
            // `transform.scale` espera números (NSNumber); un NSValue(CATransform3D) aquí lanzaba
            // NSInvalidArgumentException al aplicar la animación (crash durante el arrastre).
            let cur = cardLayer.presentation()?.transform.m11 ?? cardLayer.transform.m11
            let from = (cur.isFinite && cur > 0.2) ? cur : 1.0
            cardLayer.removeAnimation(forKey: "hintScaleOff")
            cardLayer.removeAnimation(forKey: "hintScale")
            cardLayer.transform = CATransform3DMakeScale(1.02, 1.02, 1)
            if abs(from - 1.02) > 0.0005 {
                let s = CABasicAnimation(keyPath: "transform.scale")
                s.fromValue = NSNumber(value: Double(from))
                s.toValue = NSNumber(value: 1.02)
                s.duration = 0.22
                s.timingFunction = CAMediaTimingFunction(name: .easeOut)
                cardLayer.add(s, forKey: "hintScale")
            }
        } else {
            hintLayer.removeAnimation(forKey: "hintPulse")
            hintLayer.opacity = 0
            hintLayer.borderWidth = 0
            hintLayer.backgroundColor = NSColor.clear.cgColor
            let cur = cardLayer.presentation()?.transform.m11 ?? cardLayer.transform.m11
            let from = (cur.isFinite && cur > 0.2) ? cur : 1.0
            cardLayer.removeAnimation(forKey: "hintScale")
            cardLayer.removeAnimation(forKey: "hintScaleOff")
            cardLayer.transform = CATransform3DIdentity
            if abs(from - 1.0) > 0.0005 {
                let s = CABasicAnimation(keyPath: "transform.scale")
                s.fromValue = NSNumber(value: Double(from))
                s.toValue = NSNumber(value: 1.0)
                s.duration = 0.2
                s.timingFunction = CAMediaTimingFunction(name: .easeOut)
                cardLayer.add(s, forKey: "hintScaleOff")
            }
        }
    }

    // MARK: - Animación «guarda tu pieza» (foto por foto, sin animaciones implícitas)

    func resetStoreVisual() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cardLayer.removeAnimation(forKey: "hintScale")
        cardLayer.removeAnimation(forKey: "hintScaleOff")
        cardLayer.transform = CATransform3DIdentity
        cardLayer.isHidden = false
        shadowLayer.isHidden = false
        shadowLayer.opacity = 1
        storeWhiteLayer.opacity = 0
        storeWhiteLayer.isHidden = true
        fxDotLayer.isHidden = true
        fxDotLayer.opacity = 0
        fxDotLayer.transform = CATransform3DIdentity
        fxStarLayer.isHidden = true
        fxStarLayer.opacity = 0
        fxStarLayer.transform = CATransform3DIdentity
        CATransaction.commit()
    }

    func storeSetShrink(scale: CGFloat, white: CGFloat, shadow: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cardLayer.transform = CATransform3DMakeScale(max(0.0001, scale), max(0.0001, scale), 1)
        storeWhiteLayer.isHidden = white <= 0.001
        storeWhiteLayer.opacity = Float(max(0, min(1, white)))
        shadowLayer.opacity = Float(max(0, min(1, shadow)))
        CATransaction.commit()
    }

    func storeHideCard() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cardLayer.isHidden = true
        shadowLayer.isHidden = true
        CATransaction.commit()
    }

    func storeSetDot(scale: CGFloat, opacity: Float) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fxDotLayer.isHidden = opacity <= 0.001
        fxDotLayer.opacity = opacity
        fxDotLayer.transform = CATransform3DMakeScale(max(0.0001, scale), max(0.0001, scale), 1)
        CATransaction.commit()
    }

    func storeSetStar(scale: CGFloat, rotation: CGFloat, opacity: Float) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fxStarLayer.isHidden = opacity <= 0.001
        fxStarLayer.opacity = opacity
        var t = CATransform3DMakeRotation(rotation, 0, 0, 1)
        t = CATransform3DScale(t, max(0.0001, scale), max(0.0001, scale), 1)
        fxStarLayer.transform = t
        CATransaction.commit()
    }
}

/// Contenedor de la ventana del lugarcito (fondo transparente). Con la pieza agrandada,
/// el cursor de mano se registra sobre la zona visible de Nebu (la capa va escalada 2×).
final class LugarcitoRootView: NSView {
    weak var box: LugarcitoBox?
    override func resetCursorRects() {
        guard let b = box, b.isZoomed else { return }
        let s = b.zoomScale
        let pad = LugarcitoAssets.scenePad
        let h = LugarcitoAssets.petHitLocal
        addCursorRect(NSRect(x: pad * s + h.minX * s, y: pad * s + h.minY * s, width: h.width * s, height: h.height * s), cursor: .openHand)
    }
}

/// Vista raíz del lugarcito: solo recibe mouse cuando el puntero está sobre Nebu (anidado).
final class LugarcitoContentView: NSView {
    weak var box: LugarcitoBox?
    let cardView = LugarcitoCardView(frame: .zero)
    override var isFlipped: Bool { false }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        cardView.frame = bounds
        addSubview(cardView)
        cardView.loadBase()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        cardView.frame = bounds
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let box = box, LugarcitoController.shared.canInteract(with: box) else { return nil }
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        // punto en coordenadas de pantalla
        guard let win = window else { return nil }
        let screenPt = win.convertPoint(toScreen: convert(local, to: nil))
        return box.petHitScreenRect.contains(screenPt) ? self : nil
    }

    override func resetCursorRects() {
        // El cursor de mano abierta solo aparece sobre la silueta de Nebu.
        // Cuando la pieza está agrandada el contenido va con transformación de capa (2×): el cursor lo maneja el controlador.
        guard let b = box, !b.isZoomed else { return }
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        guard let box = box else { return }
        LugarcitoController.shared.pressBegan(at: NSEvent.mouseLocation, source: .lugarcito(box))
    }
    override func mouseDragged(with event: NSEvent) {
        LugarcitoController.shared.pressMoved(at: NSEvent.mouseLocation)
    }
    override func mouseUp(with event: NSEvent) {
        if LugarcitoController.shared.debugSwallowNextMouseUp {
            LugarcitoController.shared.debugSwallowNextMouseUp = false
            return
        }
        LugarcitoController.shared.pressEnded(at: NSEvent.mouseLocation)
    }
}

/// Cajita del lugarcito en una pantalla.
final class LugarcitoBox {
    let displayID: CGDirectDisplayID
    var screen: NSScreen
    let window: LugarcitoPanel
    /// Contenedor raíz de la ventana (fondo transparente). `content` es la pieza nativa 226×142 que se escala con su capa.
    let root: NSView
    let content: LugarcitoContentView

    /// Factor de escala actual de la pieza: 1 = normal, 2 = agrandada.
    private(set) var zoomScale: CGFloat = 1.0
    var isZoomed: Bool { zoomScale > 1.001 }

    /// Punto de anclaje de la transformación: esquina inferior derecha de la tarjeta dentro del contenido nativo (226×142).
    private static let zoomAnchor = CGPoint(
        x: (LugarcitoAssets.scenePad + LugarcitoAssets.sceneW) / (LugarcitoAssets.sceneW + LugarcitoAssets.scenePad * 2),
        y: LugarcitoAssets.scenePad / (LugarcitoAssets.sceneH + LugarcitoAssets.scenePad * 2)
    )

    init(screen: NSScreen) {
        self.screen = screen
        self.displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        let frame = LugarcitoBox.windowFrame(for: screen)
        let p = LugarcitoPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isMovable = false
        p.ignoresMouseEvents = true
        p.becomesKeyOnlyIfNeeded = true
        p.isReleasedWhenClosed = false
        p.title = "Lugarcito de Nebu"

        let root = LugarcitoRootView(frame: NSRect(origin: .zero, size: frame.size))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.clear.cgColor
        root.autoresizingMask = [.width, .height]

        let content = LugarcitoContentView(frame: NSRect(origin: .zero, size: LugarcitoAssets.windowSize))
        content.autoresizingMask = []          // tamaño nativo fijo: la escala la hace la capa
        root.addSubview(content)
        p.contentView = root

        self.window = p
        self.root = root
        self.content = content
        content.box = self
        root.box = self
        applyZoomGeometry(1.0, animated: false)
    }

    /// Tarjeta en su tamaño y anclaje normales: 8 pt del borde derecho útil y 6 pt sobre el Dock.
    static func baseCardFrame(for screen: NSScreen) -> NSRect {
        let vis = screen.visibleFrame
        return NSRect(x: vis.maxX - 8 - LugarcitoAssets.sceneW, y: vis.minY + 6, width: LugarcitoAssets.sceneW, height: LugarcitoAssets.sceneH)
    }

    /// Ventana (tarjeta + margen de sombra) para un factor de escala, siempre anclada por la esquina inferior derecha de la tarjeta.
    static func windowFrame(for screen: NSScreen, scale: CGFloat) -> NSRect {
        let base = baseCardFrame(for: screen)
        let pad = LugarcitoAssets.scenePad
        let w = (LugarcitoAssets.sceneW + pad * 2) * scale
        let h = (LugarcitoAssets.sceneH + pad * 2) * scale
        return NSRect(x: base.maxX - (LugarcitoAssets.sceneW + pad) * scale, y: base.minY - pad * scale, width: w, height: h)
    }

    static func windowFrame(for screen: NSScreen) -> NSRect {
        windowFrame(for: screen, scale: 1)
    }

    var cardView: LugarcitoCardView { content.cardView }

    /// Tarjeta normal en pantalla (geometría estable para el imán, las pruebas y el estado).
    var baseCardFrameScreen: NSRect { LugarcitoBox.baseCardFrame(for: screen) }
    var cardFrameScreen: NSRect { baseCardFrameScreen }
    /// Tarjeta tal como se ve ahora en pantalla (agrandada si está en zoom).
    var visualCardFrameScreen: NSRect {
        let base = baseCardFrameScreen
        let s = zoomScale
        return NSRect(x: base.maxX - base.width * s, y: base.minY, width: base.width * s, height: base.height * s)
    }
    var petCenterScreen: NSPoint {
        let c = cardFrameScreen
        return NSPoint(x: c.minX + LugarcitoAssets.petCenterLocal.x, y: c.minY + LugarcitoAssets.petCenterLocal.y)
    }
    /// Zona de agarre de Nebu tal como se ve en pantalla (se duplica cuando la pieza está agrandada).
    var petHitScreenRect: NSRect {
        let c = visualCardFrameScreen
        let s = zoomScale
        return NSRect(x: c.minX + LugarcitoAssets.petHitLocal.minX * s, y: c.minY + LugarcitoAssets.petHitLocal.minY * s,
                      width: LugarcitoAssets.petHitLocal.width * s, height: LugarcitoAssets.petHitLocal.height * s)
    }
    /// Esquina superior izquierda de la habitación (cuadro caliente para agrandarla con el cursor).
    var zoomHotRect: NSRect {
        let c = cardFrameScreen
        let hs = LugarcitoAssets.zoomHotSize
        let m = LugarcitoAssets.zoomHotMargin
        return NSRect(x: c.minX - m, y: c.maxY - hs, width: hs + m, height: hs + m)
    }
    var dropZone: NSRect { cardFrameScreen.insetBy(dx: -LugarcitoAssets.dropMagnetMargin, dy: -LugarcitoAssets.dropMagnetMargin) }

    /// Aplica la escala de la pieza (1 → normal, 2 → agrandada). El cambio de tamaño es instantáneo en la ventana
    /// (transparente alrededor) y el contenido crece/encoge con animación de capa anclado en la esquina inferior derecha.
    func applyZoomGeometry(_ s: CGFloat, animated: Bool, completion: (() -> Void)? = nil) {
        let zoomed = s > 1.001
        zoomScale = s
        let pad = LugarcitoAssets.scenePad
        let nf = LugarcitoBox.windowFrame(for: screen, scale: s)
        guard let layer = content.layer else {
            if window.frame != nf { window.setFrame(nf, display: true) }
            completion?()
            return
        }
        layer.removeAnimation(forKey: "lugarcitoZoom")
        window.invalidateCursorRects(for: root)
        window.invalidateCursorRects(for: content)
        let oldT = layer.presentation()?.transform ?? layer.transform
        let anchor = LugarcitoBox.zoomAnchor
        let target = zoomed ? CATransform3DMakeScale(s, s, 1) : CATransform3DIdentity

        if zoomed {
            // ventana grande de inmediato; el contenido crece desde la esquina inferior derecha
            if window.frame != nf { window.setFrame(nf, display: true) }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            layer.anchorPoint = anchor
            layer.position = CGPoint(x: nf.width - pad * s, y: pad * s)
            layer.transform = target
            CATransaction.commit()
            if animated {
                let a = CABasicAnimation(keyPath: "transform")
                a.fromValue = NSValue(caTransform3D: oldT)
                a.toValue = NSValue(caTransform3D: target)
                a.duration = 0.24
                a.timingFunction = CAMediaTimingFunction(name: .easeOut)
                layer.add(a, forKey: "lugarcitoZoom")
            }
            completion?()
        } else {
            // achicar: el contenido se encoge anclado abajo-derecha; al terminar la ventana vuelve a su tamaño normal
            let bigS = max(1, oldT.m11)
            let bigFrame = LugarcitoBox.windowFrame(for: screen, scale: bigS)
            let bigPos = CGPoint(x: bigFrame.width - pad * bigS, y: pad * bigS)
            let finish: () -> Void = { [weak self] in
                guard let self = self else { completion?(); return }
                guard !self.isZoomed else { completion?(); return }
                let normalFrame = LugarcitoBox.windowFrame(for: self.screen, scale: 1)
                if self.window.frame != normalFrame { self.window.setFrame(normalFrame, display: true) }
                CATransaction.begin(); CATransaction.setDisableActions(true)
                layer.anchorPoint = anchor
                layer.position = CGPoint(x: normalFrame.width - pad, y: pad)
                layer.transform = CATransform3DIdentity
                CATransaction.commit()
                self.content.needsLayout = true
                completion?()
            }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            layer.anchorPoint = anchor
            layer.position = bigPos
            layer.transform = target
            CATransaction.commit()
            if animated {
                let a = CABasicAnimation(keyPath: "transform")
                a.fromValue = NSValue(caTransform3D: oldT)
                a.toValue = NSValue(caTransform3D: CATransform3DIdentity)
                a.duration = 0.18
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                layer.add(a, forKey: "lugarcitoZoom")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.19, execute: finish)
            } else {
                finish()
            }
        }
    }

    func reposition() {
        applyZoomGeometry(zoomScale, animated: false)
    }
}

// MARK: - Overlay de Nebu agarrado (sigue al cursor)

final class HeldPetView: NSView {
    let shadowLayer = CALayer()
    let petLayer = CALayer()
    override var isFlipped: Bool { false }
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        shadowLayer.bounds = CGRect(x: 0, y: 0, width: 104, height: 38)
        shadowLayer.position = CGPoint(x: frameRect.midX, y: frameRect.midY - 42)
        shadowLayer.contents = LugarcitoAssets.loadImage("held_shadow.png")
        shadowLayer.contentsGravity = .resize
        layer?.addSublayer(shadowLayer)
        petLayer.bounds = CGRect(x: 0, y: 0, width: 122, height: 122)
        petLayer.position = CGPoint(x: frameRect.midX, y: frameRect.midY)
        petLayer.contentsGravity = .resize
        petLayer.magnificationFilter = .nearest
        petLayer.minificationFilter = .linear
        layer?.addSublayer(petLayer)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func setImage(_ img: CGImage?) { petLayer.contents = img }
    func setTilt(angle: CGFloat, scale: CGFloat) {
        var t = CATransform3DIdentity
        t = CATransform3DRotate(t, angle, 0, 0, 1)
        t = CATransform3DScale(t, scale, scale, 1)
        petLayer.transform = t
    }
}

// MARK: - Controlador del lugarcito

final class LugarcitoController {
    static let shared = LugarcitoController()

    private(set) var boxes: [LugarcitoBox] = []
    private(set) var dockedBox: LugarcitoBox?
    private(set) var isDocked = false
    private(set) var lampOn = true
    private(set) var activity: LugarcitoActivity = .fuera
    private(set) var tvMode: LugarcitoTVMode = .off
    private(set) var oneShotActive = false
    private(set) var pendingActivity: LugarcitoActivity?
    private(set) var petAnimName = ""
    private(set) var history: [String] = []
    private(set) var decisionCount = 0
    private(set) var lastTransition = ""
    private var autoDeadline: Date?
    private var setupDone = false

    private var hiddenByShot = false
    private var hiddenByUser = false

    // MacBook / vibecoding
    private var laptopInUse = false

    // agrandar la pieza con el cursor en la esquina superior izquierda
    private(set) var zoomed = false
    private(set) var zoomBox: LugarcitoBox?
    private var zoomHoverSince: CFTimeInterval?
    private var zoomLeaveSince: CFTimeInterval?
    private var zoomCooldownUntil: CFTimeInterval = 0

    // ventana con el clima/hora de Rancagua
    private(set) var outsidePhase = "day"
    private(set) var outsideWeather = "clear"
    private(set) var outsideTemp: Double?
    private(set) var outsideFetched = false
    private(set) var outsideUpdatedAt: Date?
    private var sunriseMin: Int?
    private var sunsetMin: Int?
    private var weatherOverridePhase: String?
    private var weatherOverrideWeather: String?
    private var weatherTimer: Timer?
    private var windowImages: [String: CGImage] = [:]
    private var windowFxFrames: [String: [CGImage]] = [:]
    private var rainAcc = 0.0
    private var rainFrame = 0
    private var lastRainApplied = -1

    // «guarda tu pieza» (animación foto por foto)
    private(set) var storing = false
    private(set) var stored = false
    private(set) var storePhase = ""
    private(set) var storeFrames = 0
    private var storeStart: CFTimeInterval = 0
    private var storeTimer: Timer?
    private var storeBox: LugarcitoBox?

    // grab state
    private var pressSource: LugarcitoGrabSource?
    private var pressDownPoint: NSPoint = .zero
    private var pressHoldWork: DispatchWorkItem?
    private(set) var heldActive = false
    private(set) var settling = false
    /// Solo pruebas: simula que el mouseUp se perdió (el botón se suelta pero el evento no llega a la vista).
    var debugSwallowNextMouseUp = false
    private var heldSource: LugarcitoGrabSource?
    private var heldCenter: NSPoint = .zero
    private var heldTarget: NSPoint = .zero
    private var heldTimer: DispatchSourceTimer?
    private var lastStoreTickAt: CFTimeInterval = 0
    private var inputNoButtonSince: CFTimeInterval?
    private var heldAnim: LugarcitoAnim?
    private var heldFrameIndex = 0
    private var heldFrameAcc = 0.0
    private var heldStartAt: CFTimeInterval = 0
    private var lastHeldTick: CFTimeInterval = 0
    private var hintBox: LugarcitoBox?
    private var heldWindow: LugarcitoPanel?
    private var heldView: HeldPetView?
    private let heldWindowSize = CGSize(width: 180, height: 180)

    // settling
    private var settleFrom: NSPoint = .zero
    private var settleTo: NSPoint = .zero
    private var settleStart: CFTimeInterval = 0
    private var settleDuration: CFTimeInterval = 0.3
    private var settleEaseInOut = true
    private var settleCompletion: (() -> Void)?

    // animations
    private var animCache: [String: LugarcitoAnim] = [:]
    private var tvFrameCache: [LugarcitoTVMode: [CGImage]] = [:]
    private var tvGlowImages: [String: CGImage] = [:]
    private var petAcc = 0.0
    private var petFrameIndex = 0
    private var petLooping = true
    private var petAnim: LugarcitoAnim?
    private var petToken = 0
    private var tvAcc = 0.0
    private var tvFrameIndex = 0
    private var uiTimer: Timer?
    private var ignoreTimer: Timer?
    private var lastTick: CFTimeInterval = 0
    private var decisionWork: DispatchWorkItem?
    private var transitionToken = 0
    private var hoverBox: LugarcitoBox?
    private var lastIgnoresUpdate: CFTimeInterval = 0

    private init() {
        if UserDefaults.standard.object(forKey: "lugarcitoLampOn") != nil {
            lampOn = UserDefaults.standard.bool(forKey: "lugarcitoLampOn")
        }
        if UserDefaults.standard.object(forKey: "lugarcitoStored") != nil {
            stored = UserDefaults.standard.bool(forKey: "lugarcitoStored")
        }
        if stored { storePhase = "guardada" }
        // fase inicial según la hora local en Chile (se refina al consultar Rancagua)
        outsidePhase = LugarcitoController.fallbackPhase()
        outsideWeather = "clear"
    }

    static let outsidePhases = ["dawn", "day", "dusk", "night"]
    static let outsideWeathers = ["clear", "partly", "cloudy", "rain", "storm", "fog", "snow"]

    static func chileCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Santiago") ?? TimeZone(identifier: "America/Santiago") ?? .current
        return cal
    }

    static func fallbackPhase() -> String {
        let comps = chileCalendar().dateComponents([.hour], from: Date())
        let h = comps.hour ?? 12
        if h >= 6 && h < 8 { return "dawn" }
        if h >= 8 && h < 19 { return "day" }
        if h >= 19 && h < 21 { return "dusk" }
        return "night"
    }

    // MARK: Setup

    func setup() {
        guard !setupDone else { return }
        setupDone = true
        createBoxesForScreens()
        // ventana del overlay agarrado
        let w = LugarcitoPanel(contentRect: NSRect(origin: .zero, size: heldWindowSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isFloatingPanel = true
        w.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.hidesOnDeactivate = false
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.isMovable = false
        w.ignoresMouseEvents = true
        w.becomesKeyOnlyIfNeeded = true
        w.isReleasedWhenClosed = false
        w.title = "Nebu agarrado"
        let hv = HeldPetView(frame: NSRect(origin: .zero, size: heldWindowSize))
        w.contentView = hv
        heldWindow = w
        heldView = hv
        applyLampVisual(lampOn: true, animated: false, onlyBox: nil)
        applyWindowVisual()
        syncBoxVisibility()
        lastTick = CACurrentMediaTime()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.refreshWeather() }
        let wt = Timer(timeInterval: 900, repeats: true) { [weak self] _ in self?.refreshWeather() }
        RunLoop.main.add(wt, forMode: .common)
        weatherTimer = wt
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.uiTick() }
        RunLoop.main.add(t, forMode: .common)
        uiTimer = t
        let it = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.updateIgnoresAndHover() }
        RunLoop.main.add(it, forMode: .common)
        ignoreTimer = it
        // Precarga en segundo plano de las animaciones propias
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            DispatchQueue.global(qos: .utility).async {
                let names = ["nebu_lugarcito_descanso", "nebu_lugarcito_tele", "nebu_lugarcito_jugar",
                             "nebu_lugarcito_dormir", "nebu_lugarcito_comiendo",
                             "nebu_lugarcito_once", "nebu_lugarcito_baila", "nebu_lugarcito_fiesta",
                             "nebu_lugarcito_agarrado", "nebu_lugarcito_apagar", "nebu_lugarcito_prender",
                             "nebu_lugarcito_saludo", "nebu_lugarcito_compu_tomar", "nebu_lugarcito_vibecoding",
                             "nebu_lugarcito_compu_dejar", "nebu_pijama"]
                for n in names {
                    let a = LugarcitoAssets.loadGIF(n)
                    DispatchQueue.main.async { if let a = a, self?.animCache[n] == nil { self?.animCache[n] = a } }
                }
            }
        }
    }

    // MARK: Cajas por pantalla

    private func createBoxesForScreens() {
        for sc in NSScreen.screens {
            let b = LugarcitoBox(screen: sc)
            boxes.append(b)
        }
        if boxes.isEmpty, let sc = NSScreen.main {
            boxes.append(LugarcitoBox(screen: sc))
        }
    }

    func screenDidChange() {
        guard setupDone else { return }
        if zoomed { forceUnzoom() }
        let screens = NSScreen.screens
        var newBoxes: [LugarcitoBox] = []
        var used: Set<CGDirectDisplayID> = []
        for sc in screens {
            let id = (sc.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            if let existing = boxes.first(where: { $0.displayID == id }) {
                existing.screen = sc
                existing.reposition()
                newBoxes.append(existing)
                used.insert(id)
            } else {
                let nb = LugarcitoBox(screen: sc)
                nb.window.orderFrontRegardless()
                newBoxes.append(nb)
                used.insert(nb.displayID)
            }
        }
        for old in boxes where !used.contains(old.displayID) {
            old.window.orderOut(nil)
        }
        let removedDocked = dockedBox != nil && !used.contains(dockedBox!.displayID)
        boxes = newBoxes
        if removedDocked {
            // la pantalla donde vivía Nebu desapareció: se muda al lugarcito de la pantalla principal
            let mainID = (NSScreen.main?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? boxes.first?.displayID ?? 0
            if let nb = boxes.first(where: { $0.displayID == mainID }) ?? boxes.first {
                dockedBox = nb
                PanelController.shared.dockDisplayDidChange(to: nb.displayID)
                showPetInBox(nb, landing: false)
            }
        } else if let db = dockedBox {
            // refrescar imagen de la mascota en su caja tras mover
            db.cardView.setPetVisible(true)
        }
        // las cajas nuevas necesitan el estado visual actual
        applyLampVisual(lampOn: isDocked ? lampOn : true, animated: false, onlyBox: nil)
        if isDocked {
            for b in boxes where b !== dockedBox {
                b.cardView.setPetVisible(false)
                b.cardView.setTVScreenImage(nil)
                b.cardView.applyTVGlow(opacity: 0, image: nil, animated: false)
            }
            if let db = dockedBox {
                refreshTVVisual(animated: false)
                _ = db
            }
        }
        syncBoxVisibility()
    }

    func box(for screen: NSScreen?) -> LugarcitoBox? {
        guard let sc = screen else { return boxes.first }
        let id = (sc.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        return boxes.first(where: { $0.displayID == id }) ?? boxes.first
    }

    func box(withDisplayID id: CGDirectDisplayID) -> LugarcitoBox? {
        boxes.first(where: { $0.displayID == id })
    }

    var primaryBox: LugarcitoBox? { box(for: NSScreen.main ?? NSScreen.screens.first) }

    func box(containing point: NSPoint) -> LugarcitoBox? {
        if let sc = NSScreen.screens.first(where: { $0.frame.contains(point) }) { return box(for: sc) }
        return primaryBox ?? boxes.first
    }

    // MARK: Visibilidad

    func setHiddenForShot(_ hidden: Bool) {
        hiddenByShot = hidden
        if hidden { forceUnzoom() }
        syncBoxVisibility()
    }
    func setHiddenByUser(_ hidden: Bool) {
        hiddenByUser = hidden
        if hidden { forceUnzoom() }
        syncBoxVisibility()
    }

    private func syncBoxVisibility() {
        let show = !hiddenByShot && !hiddenByUser && !stored
        for b in boxes {
            if show {
                if !b.window.isVisible { b.window.orderFrontRegardless() }
            } else {
                b.window.orderOut(nil)
            }
        }
        if let hw = heldWindow {
            if show && (heldActive || settling) && !storing { hw.orderFrontRegardless() } else { hw.orderOut(nil) }
        }
    }

    // MARK: Interacción / mouse

    var isPressing: Bool { pressSource != nil }
    var isGrabBusy: Bool { isPressing || heldActive || settling }
    var grabStateName: String {
        if settling { return "settling" }
        if heldActive { return "held" }
        if isPressing { return "pressing" }
        return "idle"
    }

    func canInteract(with box: LugarcitoBox) -> Bool {
        isDocked && dockedBox === box && !isGrabBusy && !storing && !stored && !hiddenByShot && !hiddenByUser && !PanelController.shared.isExpanded
    }

    // MARK: Agrandar la pieza (cursor en la esquina superior izquierda)

    private func canZoomNow() -> Bool {
        guard isDocked, dockedBox != nil, !isGrabBusy, !storing, !stored, !hiddenByShot, !hiddenByUser else { return false }
        let pc = PanelController.shared
        return !pc.isExpanded && !pc.draggingPanel
    }

    private func setZoomed(_ on: Bool, box: LugarcitoBox? = nil, animated: Bool = true) {
        if on {
            guard !zoomed, let b = box ?? dockedBox, canZoomNow(), dockedBox === b else { return }
            zoomed = true
            zoomBox = b
            zoomHoverSince = nil
            zoomLeaveSince = nil
            b.applyZoomGeometry(LugarcitoAssets.zoomScale, animated: animated)
            b.cardView.setZoomHint(armed: false, zoomed: true)
            PanelController.shared.lugarcitoZoomDidChange(true, box: b)
            plog("lugarcito: pieza agrandada ×\(Int(LugarcitoAssets.zoomScale))")
        } else {
            guard zoomed else { return }
            zoomed = false
            zoomLeaveSince = nil
            zoomHoverSince = nil
            zoomCooldownUntil = CACurrentMediaTime() + LugarcitoAssets.zoomCooldown
            let b = zoomBox
            zoomBox = nil
            b?.applyZoomGeometry(1.0, animated: animated)
            b?.cardView.setZoomHint(armed: false, zoomed: false)
            PanelController.shared.lugarcitoZoomDidChange(false, box: b)
            plog("lugarcito: pieza normal")
        }
    }

    /// Vuelve la pieza a su tamaño normal de inmediato (al agarrar, guardar, ocultar o cambiar de pantalla).
    private func forceUnzoom() {
        zoomHoverSince = nil
        zoomLeaveSince = nil
        if zoomed {
            zoomed = false
            zoomCooldownUntil = CACurrentMediaTime() + LugarcitoAssets.zoomCooldown
            let b = zoomBox
            zoomBox = nil
            b?.applyZoomGeometry(1.0, animated: false)
            b?.cardView.setZoomHint(armed: false, zoomed: false)
            PanelController.shared.lugarcitoZoomDidChange(false, box: b)
        }
        for b in boxes where b.isZoomed {
            b.applyZoomGeometry(1.0, animated: false)
            b.cardView.setZoomHint(armed: false, zoomed: false)
        }
    }

    /// Timer liviano: decide si la ventanita del lugarcito recibe mouse (solo sobre Nebu) y actualiza el cursor.
    private func updateIgnoresAndHover() {
        guard setupDone else { return }
        inputWatchdogTick()
        let now = CACurrentMediaTime()
        let mouse = NSEvent.mouseLocation
        if isGrabBusy || storing || stored || hiddenByShot || hiddenByUser {
            if zoomed { forceUnzoom() }
            zoomHoverSince = nil
            for b in boxes where !b.window.ignoresMouseEvents { b.window.ignoresMouseEvents = true }
            for b in boxes { b.cardView.setZoomHint(armed: false, zoomed: false) }
            return
        }
        // --- agrandar / achicar con el cursor en la esquina superior izquierda de la habitación
        let zoomAllowed = canZoomNow()
        if zoomed {
            if let zb = zoomBox, zoomAllowed, zb === dockedBox {
                let inside = zb.visualCardFrameScreen.insetBy(dx: -LugarcitoAssets.zoomLeaveMargin, dy: -LugarcitoAssets.zoomLeaveMargin).contains(mouse)
                if inside {
                    zoomLeaveSince = nil
                } else if NSEvent.pressedMouseButtons == 0 {
                    if zoomLeaveSince == nil { zoomLeaveSince = now }
                    else if now - (zoomLeaveSince ?? now) >= LugarcitoAssets.zoomLeaveGrace { setZoomed(false) }
                }
                zb.cardView.setZoomHint(armed: false, zoomed: true)
            } else {
                forceUnzoom()
            }
        } else if zoomAllowed, let b = dockedBox {
            let hot = b.zoomHotRect.contains(mouse)
            if hot && NSEvent.pressedMouseButtons == 0 && now >= zoomCooldownUntil {
                if zoomHoverSince == nil { zoomHoverSince = now }
                b.cardView.setZoomHint(armed: true, zoomed: false)
                if now - (zoomHoverSince ?? now) >= LugarcitoAssets.zoomDwell {
                    setZoomed(true, box: b)
                }
            } else {
                zoomHoverSince = nil
                b.cardView.setZoomHint(armed: false, zoomed: false)
            }
        } else {
            zoomHoverSince = nil
            for b in boxes { b.cardView.setZoomHint(armed: false, zoomed: false) }
        }

        var newHover: LugarcitoBox?
        for b in boxes {
            var over = false
            if canInteract(with: b) {
                over = b.petHitScreenRect.insetBy(dx: 3, dy: 3).contains(mouse)
            }
            if over { newHover = b }
            let shouldIgnore = !over
            if b.window.ignoresMouseEvents != shouldIgnore {
                b.window.ignoresMouseEvents = shouldIgnore
                if !shouldIgnore {
                    b.window.invalidateCursorRects(for: b.content)
                    b.window.invalidateCursorRects(for: b.root)
                }
            }
        }
        if newHover !== hoverBox {
            hoverBox = newHover
            if let b = newHover {
                NSCursor.openHand.set()
                let s = CABasicAnimation(keyPath: "transform.scale")
                s.fromValue = 1.0; s.toValue = 1.035
                s.duration = 0.15; s.timingFunction = CAMediaTimingFunction(name: .easeOut)
                b.cardView.petLayer.transform = CATransform3DMakeScale(1.035, 1.035, 1)
                b.cardView.petLayer.add(s, forKey: "petHover")
            } else if hoverBox != nil {
                if !isGrabBusy { NSCursor.arrow.set() }
            }
            // sacar el hover de todas las cajas que no son la nueva
            for b in boxes where b !== newHover {
                if b.cardView.petLayer.animation(forKey: "petHover") != nil || !CATransform3DIsIdentity(b.cardView.petLayer.transform) {
                    b.cardView.petLayer.removeAnimation(forKey: "petHover")
                    b.cardView.petLayer.transform = CATransform3DIdentity
                }
            }
        }
        _ = now
    }

    func pressBegan(at p: NSPoint, source: LugarcitoGrabSource) {
        // `stored` (pieza guardada) solo bloquea a la mascota anidada en la pieza, que está oculta.
        // La mascota flotante del panel se sigue tocando aunque la pieza esté guardada: un clic corto
        // debe ciclar el esfuerzo (nebuHandlePetClick) y un click sostenido debe poder agarrarla.
        var blocked = isGrabBusy || storing || hiddenByShot || hiddenByUser
        if case .lugarcito = source { blocked = blocked || stored }
        guard !blocked else { return }
        cancelPressHold()
        pressSource = source
        pressDownPoint = p
        heldSource = source
        let work = DispatchWorkItem { [weak self] in self?.holdElapsed() }
        pressHoldWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.19, execute: work)
    }

    private func cancelPressHold() {
        pressHoldWork?.cancel()
        pressHoldWork = nil
    }

    private func holdElapsed() {
        guard let src = pressSource, !heldActive, !settling else { return }
        if NSEvent.pressedMouseButtons == 0 { pressEnded(at: NSEvent.mouseLocation); return }
        beginHeld(at: NSEvent.mouseLocation, source: src)
    }

    func pressMoved(at p: NSPoint) {
        guard let src = pressSource, !heldActive, !settling else { return }
        let d = hypot(p.x - pressDownPoint.x, p.y - pressDownPoint.y)
        if d >= 3.0 {
            if NSEvent.pressedMouseButtons == 0 { pressEnded(at: p); return }
            cancelPressHold()
            beginHeld(at: p, source: src)
        }
    }

    func pressEnded(at p: NSPoint) {
        cancelPressHold()
        if settling { return }
        if heldActive {
            guard let src = heldSource else { finishHeldCleanup(); return }
            let cursor = NSEvent.mouseLocation
            let box = dropBoxForRelease(cursor: cursor, center: heldCenter)
            setHintBox(nil)
            if let b = box {
                let dest = b.petCenterScreen
                settle(to: dest, duration: 0.30, easeInOut: false) { [weak self] in
                    self?.finishSettleInto(box: b, source: src)
                }
            } else {
                switch src {
                case .panel:
                    let dest = PanelController.shared.petOrbCenterScreen() ?? heldCenter
                    settle(to: dest, duration: 0.34, easeInOut: true) { [weak self] in
                        self?.finishReturnToPanel()
                    }
                case .lugarcito:
                    // Soltado fuera del lugarcito: Nebu aparece donde lo soltó el usuario (cursor),
                    // no donde quedó su overlay por el retraso elástico del arrastre.
                    let releaseCenter = clampCenterToScreens(NSPoint(x: cursor.x, y: cursor.y + 12))
                    settle(to: releaseCenter, duration: 0.18, easeInOut: true) { [weak self] in
                        self?.finishUndockAt(releaseCenter)
                    }
                }
            }
            return
        }
        if let src = pressSource {
            pressSource = nil
            // click corto: comportamiento normal
            switch src {
            case .panel:
                PanelController.shared.handlePetClickFromOverlay()
            case .lugarcito:
                handleDockedPetClick()
            }
            if let hb = hoverBox { hb.window.invalidateCursorRects(for: hb.content) }
        }
    }

    private func beginHeld(at point: NSPoint, source: LugarcitoGrabSource) {
        cancelPressHold()
        let wasZoomed = zoomed
        if zoomed { forceUnzoom() }
        pressSource = nil
        heldSource = source
        hoverBox = nil
        for b in boxes {
            b.cardView.petLayer.removeAnimation(forKey: "petHover")
            if b.cardView.petLayer.isHidden { b.cardView.petLayer.transform = CATransform3DIdentity }
        }
        let start: NSPoint
        switch source {
        case .panel:
            PanelController.shared.hidePetForGrab()
            start = PanelController.shared.petOrbCenterScreen() ?? NSPoint(x: point.x, y: point.y + 12)
        case .lugarcito(let box):
            start = wasZoomed ? clampCenterToScreens(NSPoint(x: point.x, y: point.y + 12)) : box.petCenterScreen
            cancelAutoForGrab()
            box.cardView.setPetVisible(false)
            // la pieza queda sola mientras Nebu está en la mano
            applyTV(.off, animated: false)
            applyLampVisual(lampOn: lampOn, animated: false, onlyBox: nil)
        }
        heldActive = true
        settling = false
        heldCenter = start
        heldTarget = clampCenterToScreens(NSPoint(x: point.x, y: point.y + 12))
        heldStartAt = CACurrentMediaTime()
        lastHeldTick = heldStartAt
        heldAnim = anim(named: "nebu_lugarcito_agarrado")
        heldFrameIndex = 0
        heldFrameAcc = 0
        heldView?.setImage(heldAnim?.frames.first)
        heldView?.setTilt(angle: 0, scale: 1.08)
        if let hw = heldWindow {
            hw.setFrameOrigin(NSPoint(x: heldCenter.x - heldWindowSize.width / 2, y: heldCenter.y - heldWindowSize.height / 2))
            if !hiddenByShot && !hiddenByUser { hw.orderFrontRegardless() }
        }
        // micro rebote de "lo levanté"
        if let pl = heldView?.petLayer {
            let k = CAKeyframeAnimation(keyPath: "transform.scale")
            k.values = [0.94, 1.14, 1.08]
            k.keyTimes = [0, 0.6, 1]
            k.duration = 0.2
            k.timingFunction = CAMediaTimingFunction(name: .easeOut)
            pl.add(k, forKey: "grabPop")
        }
        setHintBox(nil)
        startHeldTimer()
        NSCursor.closedHand.set()
        plog("lugarcito: agarrado (\(heldSourceName))")
    }

    private var heldSourceName: String {
        if case .lugarcito = heldSource { return "lugarcito" }
        return "panel"
    }

    /// Reloj de 60 fps del agarre y del asentamiento. Usa un DispatchSourceTimer en la cola principal
    /// (no un Foundation Timer en RunLoop): un Timer creado dentro de `mouseDragged` podía quedar
    /// "válido" pero sin dispararse más, congelando el arrastre y dejando `settling` trabado para siempre.
    /// Solo pruebas: detiene el reloj de 60 fps sin tocar el estado, para comprobar el vigilante.
    func debugStopHeldTimer() { stopHeldTimer() }

    private func startHeldTimer() {
        guard heldTimer == nil else { return }
        let t = DispatchSource.makeTimerSource(flags: [], queue: .main)
        t.schedule(deadline: .now() + .milliseconds(1), repeating: .milliseconds(16), leeway: .milliseconds(2))
        t.setEventHandler { [weak self] in self?.heldTick() }
        t.resume()
        heldTimer = t
    }
    private func stopHeldTimer() {
        if let t = heldTimer {
            t.setEventHandler {}
            t.cancel()
        }
        heldTimer = nil
    }

    /// Red de seguridad (se llama desde el vigilante de 20 Hz): si el reloj de 60 fps se detiene,
    /// empuja la animación; si el botón ya se soltó pero el mouseUp se perdió, suelta a Nebu;
    /// y si un asentamiento se pasa de tiempo, lo completa. Nunca deja el agarre pegado.
    private func inputWatchdogTick() {
        let now = CACurrentMediaTime()
        if heldActive || settling {
            if now - lastHeldTick > 0.09 { heldTick() }
            if settling, now - settleStart > settleDuration + 0.6 {
                plog("lugarcito: asentamiento demorado; lo completo por vigilancia")
                finishSettle()
            }
        }
        let buttonsDown = NSEvent.pressedMouseButtons != 0
        if pressSource != nil || heldActive || settling {
            if buttonsDown {
                inputNoButtonSince = nil
            } else {
                if inputNoButtonSince == nil { inputNoButtonSince = now }
                if let t0 = inputNoButtonSince, now - t0 > 0.18, !settling {
                    inputNoButtonSince = nil
                    plog("lugarcito: mouseUp perdido; suelto a Nebu por vigilancia (estado \(grabStateName))")
                    pressEnded(at: NSEvent.mouseLocation)
                }
            }
        } else {
            inputNoButtonSince = nil
        }
        PanelController.shared.inputWatchdogTick(buttonsDown: buttonsDown, now: now)
    }

    private func heldTick() {
        let now = CACurrentMediaTime()
        let dt = max(0.001, min(0.05, now - lastHeldTick))
        lastHeldTick = now
        if settling {
            let k = min(1.0, max(0.0, (now - settleStart) / settleDuration))
            let e: CGFloat
            if settleEaseInOut {
                e = k < 0.5 ? 2 * k * k : 1 - pow(-2 * k + 2, 2) / 2
            } else {
                e = 1 - pow(1 - k, 3)
            }
            heldCenter = NSPoint(x: settleFrom.x + (settleTo.x - settleFrom.x) * e,
                                 y: settleFrom.y + (settleTo.y - settleFrom.y) * e)
            heldView?.setTilt(angle: 0, scale: 1.08)
            applyHeldWindowOrigin()
            advanceHeldAnim(dt: dt)
            if k >= 1 { finishSettle() }
            return
        }
        guard heldActive else { return }
        let cursor = NSEvent.mouseLocation
        var target = NSPoint(x: cursor.x, y: cursor.y + 12)
        // zona de imán / resaltado
        let near = nearestBoxInZone(cursor: cursor, center: heldCenter, target: target)
        if let b = near {
            let seat = b.petCenterScreen
            let pull: CGFloat = 0.22
            target.x += (seat.x - target.x) * pull
            target.y += (seat.y - target.y) * pull
            setHintBox(b)
        } else {
            setHintBox(nil)
        }
        heldTarget = clampCenterToScreens(target)
        let k = 1 - exp(-15.0 * dt)
        heldCenter.x += (heldTarget.x - heldCenter.x) * k
        heldCenter.y += (heldTarget.y - heldCenter.y) * k
        // inclinación elástica según el retraso horizontal
        let lag = heldTarget.x - heldCenter.x
        let angle = max(-0.13, min(0.13, -lag * 0.007))
        heldView?.setTilt(angle: angle, scale: 1.08)
        applyHeldWindowOrigin()
        advanceHeldAnim(dt: dt)
        NSCursor.closedHand.set()
    }

    private func applyHeldWindowOrigin() {
        heldWindow?.setFrameOrigin(NSPoint(x: heldCenter.x - heldWindowSize.width / 2, y: heldCenter.y - heldWindowSize.height / 2))
    }

    private func advanceHeldAnim(dt: Double) {
        guard let anim = heldAnim, !anim.frames.isEmpty else { return }
        heldFrameAcc += dt
        var changed = false
        var guardCount = 0
        while heldFrameAcc >= anim.delays[min(heldFrameIndex, anim.delays.count - 1)] && guardCount < 4 {
            heldFrameAcc -= anim.delays[min(heldFrameIndex, anim.delays.count - 1)]
            heldFrameIndex = (heldFrameIndex + 1) % anim.frames.count
            changed = true
            guardCount += 1
        }
        if changed { heldView?.setImage(anim.frames[heldFrameIndex]) }
    }

    private func settle(to target: NSPoint, duration: CFTimeInterval, easeInOut: Bool, completion: @escaping () -> Void) {
        heldActive = false
        settling = true
        settleFrom = heldCenter
        settleTo = target
        settleStart = CACurrentMediaTime()
        settleDuration = duration
        settleEaseInOut = easeInOut
        settleCompletion = completion
        stopHeldTimer()
        startHeldTimer()
        NSCursor.closedHand.set()
    }

    private func finishSettle() {
        settling = false
        let cb = settleCompletion
        settleCompletion = nil
        cb?()
    }

    private func hideHeldOverlay() {
        stopHeldTimer()
        heldActive = false
        settling = false
        heldWindow?.orderOut(nil)
        heldView?.setImage(nil)
        heldAnim = nil
        setHintBox(nil)
        hoverBox = nil
        for b in boxes where !b.cardView.petLayer.isHidden {
            b.cardView.petLayer.transform = CATransform3DIdentity
        }
    }

    private func finishHeldCleanup() {
        hideHeldOverlay()
        heldSource = nil
        pressSource = nil
        NSCursor.arrow.set()
        // Si el agarre quedó sin origen claro pero Nebu sigue anclado, devolver su mascota a la caja.
        if isDocked, dockedBox != nil { restoreDockedPetAfterFailedGrab() }
        PanelController.shared.petGrabDidEnd()
    }

    private func finishSettleInto(box: LugarcitoBox, source: LugarcitoGrabSource) {
        hideHeldOverlay()
        heldSource = nil
        NSCursor.openHand.set()
        switch source {
        case .panel:
            PanelController.shared.dockToLugarcito(box)
        case .lugarcito:
            PanelController.shared.switchDockedBox(to: box)
        }
        PanelController.shared.petGrabDidEnd()
    }

    private func finishReturnToPanel() {
        hideHeldOverlay()
        heldSource = nil
        NSCursor.arrow.set()
        PanelController.shared.returnPetAfterGrabFailed()
        PanelController.shared.petGrabDidEnd()
    }

    private func finishUndockAt(_ center: NSPoint) {
        hideHeldOverlay()
        heldSource = nil
        NSCursor.arrow.set()
        PanelController.shared.undockAtPetCenter(center)
        PanelController.shared.petGrabDidEnd()
    }

    private func nearestBoxInZone(cursor: NSPoint, center: NSPoint, target: NSPoint) -> LugarcitoBox? {
        guard !hiddenByShot, !hiddenByUser else { return nil }
        var best: (LugarcitoBox, CGFloat)?
        for b in boxes {
            guard b.window.isVisible else { continue }
            let zone = b.dropZone
            if zone.contains(cursor) || zone.contains(center) || zone.contains(target) {
                let seat = b.petCenterScreen
                let d = hypot(center.x - seat.x, center.y - seat.y)
                if best == nil || d < best!.1 { best = (b, d) }
            }
        }
        return best?.0
    }

    private func dropBoxForRelease(cursor: NSPoint, center: NSPoint) -> LugarcitoBox? {
        nearestBoxInZone(cursor: cursor, center: center, target: heldTarget)
    }

    private func setHintBox(_ b: LugarcitoBox?) {
        guard hintBox !== b else { return }
        let old = hintBox
        hintBox = b
        old?.cardView.setHint(false)
        b?.cardView.setHint(true)
    }

    private func clampCenterToScreens(_ p: NSPoint) -> NSPoint {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return p }
        // Pantalla más cercana al punto (por su frame) y luego centro acotado a su ÁREA ÚTIL
        // (visibleFrame: fuera de barra de menús y Dock).
        var best = screens[0]
        var bestD = CGFloat.greatestFiniteMagnitude
        for sc in screens {
            let f = sc.frame
            let dx = max(f.minX - p.x, max(0, p.x - f.maxX))
            let dy = max(f.minY - p.y, max(0, p.y - f.maxY))
            let d = dx * dx + dy * dy
            if d < bestD { bestD = d; best = sc }
        }
        let vis = best.visibleFrame
        let m: CGFloat = 22
        let loX = vis.minX + m, hiX = vis.maxX - m
        let loY = vis.minY + m, hiY = vis.maxY - m
        return NSPoint(x: loX <= hiX ? min(max(p.x, loX), hiX) : vis.midX,
                       y: loY <= hiY ? min(max(p.y, loY), hiY) : vis.midY)
    }

    // MARK: Click en Nebu anidado

    private func handleDockedPetClick() {
        guard isDocked else { return }
        if zoomed { forceUnzoom() }
        playGreeting()
        if let b = dockedBox { PanelController.shared.openFromLugarcito(b) }
    }

    private func playGreeting() {
        guard isDocked else { return }
        decisionWork?.cancel(); decisionWork = nil
        transitionToken &+= 1
        let token = transitionToken
        oneShotActive = true
        pendingActivity = activity
        playPetAnim("nebu_lugarcito_saludo", loop: false) { [weak self] in
            guard let self = self, self.transitionToken == token else { return }
            self.oneShotActive = false
            self.pendingActivity = nil
            let act = self.activity
            if act != .fuera {
                self.playActivityAnim(act)
                self.scheduleAuto(after: Double.random(in: act.durationRange))
            }
        }
    }

    // MARK: Anclaje / desanclaje (los llama PanelController)

    /// Elige la cajita para anidar (por display guardado, o la de la pantalla principal).
    func boxForRestore(displayID: CGDirectDisplayID?) -> LugarcitoBox? {
        if let id = displayID, let b = box(withDisplayID: id) { return b }
        return primaryBox ?? boxes.first
    }

    func showPetInBox(_ requestedBox: LugarcitoBox, landing: Bool) {
        guard setupDone || !boxes.isEmpty else { return }
        // Si la caja pedida ya no existe (p. ej. se desconectó esa pantalla mientras se arrastraba),
        // se usa una caja vigente en vez de reinsertar una ventana fantasma fuera de pantalla.
        guard let box = boxes.first(where: { $0 === requestedBox })
            ?? boxes.first(where: { $0 === dockedBox })
            ?? primaryBox ?? boxes.first else { return }
        if zoomed { forceUnzoom() }
        if stored { unstoreIfNeeded() }
        if dockedBox !== box {
            // ocultar la mascota en cualquier otra caja
            for b in boxes where b !== box { b.cardView.setPetVisible(false) }
        }
        dockedBox = box
        isDocked = true
        storing = false
        storeTimer?.invalidate(); storeTimer = nil
        storeBox = nil
        storePhase = ""
        laptopInUse = false
        decisionWork?.cancel(); decisionWork = nil
        transitionToken &+= 1
        oneShotActive = false
        pendingActivity = nil
        // visuales de todas las cajas: solo la anidada tiene tele y laptop; la luz sigue el estado
        for b in boxes {
            b.cardView.applyLamp(b === box ? lampOn : true, animated: false)
            b.cardView.resetStoreVisual()
            b.cardView.setLaptopRestingVisible(false)
            if b !== box {
                b.cardView.setPetVisible(false)
                b.cardView.setTVScreenImage(nil)
                b.cardView.applyTVGlow(opacity: 0, image: nil, animated: false)
            }
        }
        box.cardView.resetStoreVisual()
        box.cardView.setPetVisible(true)
        box.cardView.petLayer.transform = CATransform3DIdentity
        box.cardView.layer?.removeAllAnimations()
        tvMode = .off
        activity = .descansar
        applyWindowVisual()
        applyTV(.cozy, animated: false)
        playActivityAnim(.descansar)
        updateLaptopRestingVisibility()
        scheduleAuto(after: Double.random(in: 7.0...11.0))
        if landing { box.cardView.landingBounce() }
        syncBoxVisibility()
        plog("lugarcito: Nebu anidado en \(box.displayID) (aterrizaje=\(landing))")
    }

    /// Vuelve a dejar la mascota donde estaba (si se suelta fuera de la zona viniendo del panel).
    func restoreDockedPetAfterFailedGrab() {
        guard isDocked, let b = dockedBox else { return }
        b.cardView.setPetVisible(true)
        // reanudar la actividad que tenía
        if activity != .fuera {
            applyTV(activity.tvMode, animated: false)
            playActivityAnim(activity)
            scheduleAuto(after: Double.random(in: activity.durationRange))
        }
    }

    /// Se desancla (Nebu salió volando al escritorio).
    func clearDockedState() {
        if zoomed { forceUnzoom() }
        cancelDecision()
        transitionToken &+= 1
        oneShotActive = false
        pendingActivity = nil
        isDocked = false
        dockedBox = nil
        activity = .fuera
        tvMode = .off
        laptopInUse = false
        petAnim = nil
        petAnimName = ""
        for b in boxes {
            b.cardView.resetStoreVisual()
            b.cardView.setPetVisible(false)
            b.cardView.setLaptopRestingVisible(false)
            b.cardView.setTVScreenImage(nil)
            b.cardView.applyTVGlow(opacity: 0, image: nil, animated: false)
            b.cardView.applyLamp(true, animated: false)
        }
        syncBoxVisibility()
        plog("lugarcito: Nebu salió del lugarcito")
    }

    /// Nebu quedó agarrado desde la caja: detener cerebro/animación sin desanclar aún.
    private func cancelAutoForGrab() {
        cancelDecision()
        transitionToken &+= 1
        oneShotActive = false
        pendingActivity = nil
        petAnim = nil
        for b in boxes { b.cardView.setLaptopRestingVisible(false) }
    }

    // MARK: Luz

    private func persistLamp() {
        UserDefaults.standard.set(lampOn, forKey: "lugarcitoLampOn")
    }

    private func applyLampVisual(lampOn on: Bool, animated: Bool, onlyBox: LugarcitoBox?) {
        let list = onlyBox.map { [$0] } ?? boxes
        for b in list {
            b.cardView.applyLamp(on, animated: animated)
        }
    }

    private func setLampState(_ on: Bool, animated: Bool) {
        lampOn = on
        persistLamp()
        let list = boxes
        for b in list {
            // las cajas vacías siempre se ven iluminadas; la anidada respeta el estado
            let showOn = (isDocked && b === dockedBox) ? on : true
            b.cardView.applyLamp(showOn, animated: animated)
        }
        refreshTVGlow(animated: animated)
    }

    private func refreshTVGlow(animated: Bool) {
        guard isDocked, let box = dockedBox else { return }
        guard tvMode != .off, let name = tvMode.glowImageName else {
            box.cardView.applyTVGlow(opacity: 0, image: nil, animated: animated)
            return
        }
        let img = tvGlowImage(named: name)
        let base: Float = lampOn ? 1.0 : 1.0
        let op: Float
        switch tvMode {
        case .game: op = lampOn ? 0.72 : 1.0
        case .tele: op = lampOn ? 0.56 : 0.95
        case .music: op = lampOn ? 0.62 : 0.95
        case .cozy: op = lampOn ? 0.5 : 0.9
        case .code: op = lampOn ? 0.66 : 0.96
        case .off: op = 0
        }
        box.cardView.applyTVGlow(opacity: op * base, image: img, animated: animated)
    }

    private func tvGlowImage(named name: String) -> CGImage? {
        if let cached = tvGlowImages[name] { return cached }
        guard let img = LugarcitoAssets.loadImage(name) else { return nil }
        tvGlowImages[name] = img
        return img
    }

    // MARK: Tele

    private func tvFrames(mode: LugarcitoTVMode) -> [CGImage] {
        if let c = tvFrameCache[mode] { return c }
        guard mode != .off else { tvFrameCache[mode] = []; return [] }
        var out: [CGImage] = []
        for i in 0..<mode.frameCount {
            let name = String(format: "tv_%@_%02d.png", mode.rawValue, i)
            if let img = LugarcitoAssets.loadImage(name) { out.append(img) }
        }
        tvFrameCache[mode] = out
        return out
    }

    private func tvImageForCurrentFrame() -> CGImage? {
        let frames = tvFrames(mode: tvMode)
        guard !frames.isEmpty else { return nil }
        return frames[min(tvFrameIndex, frames.count - 1)]
    }

    private func applyTV(_ mode: LugarcitoTVMode, animated: Bool) {
        tvMode = mode
        tvFrameIndex = 0
        tvAcc = 0
        guard isDocked, let box = dockedBox else {
            for b in boxes {
                b.cardView.setTVScreenImage(nil)
                b.cardView.applyTVGlow(opacity: 0, image: nil, animated: false)
            }
            return
        }
        if mode == .off {
            box.cardView.setTVScreenImage(nil)
            box.cardView.applyTVGlow(opacity: 0, image: nil, animated: animated)
            return
        }
        let frames = tvFrames(mode: mode)
        box.cardView.setTVScreenImage(frames.first)
        refreshTVGlow(animated: animated)
    }

    private func refreshTVVisual(animated: Bool) {
        guard isDocked, let box = dockedBox else { return }
        if tvMode == .off {
            box.cardView.setTVScreenImage(nil)
            box.cardView.applyTVGlow(opacity: 0, image: nil, animated: animated)
        } else {
            box.cardView.setTVScreenImage(tvImageForCurrentFrame())
            refreshTVGlow(animated: animated)
        }
    }

    // MARK: Animaciones de Nebu

    private func anim(named name: String) -> LugarcitoAnim? {
        if let a = animCache[name] { return a }
        guard let a = LugarcitoAssets.loadGIF(name) else { return nil }
        animCache[name] = a
        return a
    }

    private func playPetAnim(_ name: String, loop: Bool, onFinish: (() -> Void)? = nil) {
        petToken &+= 1
        let token = petToken
        guard let a = anim(named: name), let box = dockedBox else {
            petAnim = nil; petAnimName = name
            onFinish?()
            return
        }
        petAnim = a
        petAnimName = name
        petLooping = loop
        petFrameIndex = 0
        petAcc = 0
        box.cardView.applyPetLayout(for: name)
        box.cardView.setPetVisible(true)
        box.cardView.setPetImage(a.frames.first)
        // closure de fin de animación: se guarda asociado al token
        petOnFinish = (token: token, cb: loop ? nil : onFinish)
    }
    private var petOnFinish: (token: Int, cb: (() -> Void)?)?

    private func advancePetAnim(dt: Double) {
        guard let a = petAnim, !a.frames.isEmpty, let box = dockedBox else { return }
        if box.cardView.petLayer.isHidden { return }
        petAcc += dt
        var changed = false
        var guardCount = 0
        while guardCount < 5 {
            let idx = min(petFrameIndex, a.delays.count - 1)
            let d = a.delays[idx]
            if petAcc < d { break }
            petAcc -= d
            if petFrameIndex + 1 >= a.frames.count {
                if petLooping {
                    petFrameIndex = 0
                } else {
                    petAcc = 0
                    let cb = petOnFinish?.cb
                    petOnFinish = nil
                    petAnim = nil
                    cb?()
                    return
                }
            } else {
                petFrameIndex += 1
            }
            changed = true
            guardCount += 1
        }
        if changed { box.cardView.setPetImage(a.frames[min(petFrameIndex, a.frames.count - 1)]) }
    }

    private func playActivityAnim(_ act: LugarcitoActivity) {
        let name = act.animName
        guard !name.isEmpty else { return }
        playPetAnim(name, loop: true)
    }

    private func playPetOneShot(_ name: String, completion: @escaping () -> Void) {
        playPetAnim(name, loop: false, onFinish: completion)
    }

    // MARK: Cerebro autónomo

    private func cancelDecision() {
        decisionWork?.cancel(); decisionWork = nil
        autoDeadline = nil
    }

    private func scheduleAuto(after delay: Double) {
        cancelDecision()
        autoDeadline = Date().addingTimeInterval(delay)
        let work = DispatchWorkItem { [weak self] in self?.runAutoDecision() }
        decisionWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func chooseNextActivity() -> LugarcitoActivity {
        let pc = PanelController.shared
        if pc.nebuPartyMode && Double.random(in: 0..<1) < 0.65 { return .fiesta }
        let hour = Calendar.current.component(.hour, from: Date())
        let isNight = hour >= 22 || hour < 7
        let idle = Date().timeIntervalSince(pc.nebuLastActivity)
        let quietUser = idle > 75
        var weights: [(LugarcitoActivity, Double)] = [
            (.descansar, 24 + (isNight ? 6 : 0) + (quietUser ? 5 : 0)),
            (.tele, 20 + (quietUser ? 3 : 0)),
            (.jugar, 17 + (isNight ? 2 : 5) - (pc.agentBusy ? 8 : 0)),
            (.musica, 10),
            (.vibecoding, 13 + (isNight ? 2 : 5) + (pc.agentBusy ? 6 : 0)),
            (.once, 8 + (quietUser ? 3 : 0)),
            (.snack, 6),
            (.dormir, (isNight ? 22 : 5) + (idle > 240 ? 14 : 0) + (idle > 600 ? 12 : 0) + (pc.nebuLowBattery ? 16 : 0)),
        ]
        if pc.agentBusy {
            // mientras el usuario trabaja, Nebu se queda tranquilo en su rincón
            weights = weights.map { (a, w) in
                switch a {
                case .jugar, .fiesta, .snack: return (a, w * 0.35)
                case .descansar, .tele, .once: return (a, w * 1.1)
                default: return (a, w)
                }
            }
        }
        let current = activity
        let last = history.last ?? ""
        let prev = history.count >= 2 ? history[history.count - 2] : ""
        weights = weights.map { (a, w) in
            var ww = w
            if a == current { ww *= 0.22 }
            if a.rawValue == last { ww *= 0.5 }
            if a.rawValue == prev { ww *= 0.65 }
            if a == .fiesta { ww = 0.6 }
            return (a, max(0.01, ww))
        }
        let total = weights.reduce(0.0) { $0 + $1.1 }
        var r = Double.random(in: 0..<total)
        for (a, w) in weights {
            r -= w
            if r <= 0 { return a }
        }
        return .descansar
    }

    private func targetLamp(for target: LugarcitoActivity) -> Bool {
        let hour = Calendar.current.component(.hour, from: Date())
        let isNight = hour >= 22 || hour < 7
        let rand = Double.random(in: 0..<1)
        switch target {
        case .dormir:
            return false
        case .jugar:
            if lampOn { return rand < 0.45 ? false : true }   // a veces apaga la luz para jugar con el brillo de la tele
            return false
        case .fiesta:
            return true
        case .musica, .once:
            if lampOn { return true }
            return rand < 0.55
        case .tele:
            if lampOn { return true }
            return rand < 0.45
        case .vibecoding:
            if lampOn { return true }
            return rand < 0.5
        case .snack:
            return lampOn
        case .descansar:
            if lampOn { return true }
            if isNight { return false }
            return rand < 0.3
        case .fuera:
            return true
        }
    }

    private func runAutoDecision() {
        guard isDocked, !oneShotActive, !isGrabBusy else { return }
        decisionCount += 1
        let next = chooseNextActivity()
        beginActivity(next, manual: false)
    }

    func forceNextActivity() -> String {
        guard isDocked, !oneShotActive, !isGrabBusy else { return activity.rawValue }
        decisionCount += 1
        let next = chooseNextActivity()
        beginActivity(next, manual: true)
        return next.rawValue
    }

    private func beginActivity(_ target: LugarcitoActivity, manual: Bool) {
        guard isDocked, let box = dockedBox, !storing, !stored else { return }
        cancelDecision()
        hoverBox = nil
        transitionToken &+= 1
        let token = transitionToken
        let prev = activity
        let wantLamp = targetLamp(for: target)
        let needLight = wantLamp != lampOn
        let leavingVibe = (prev == .vibecoding && target != .vibecoding)
        let enteringVibe = (target == .vibecoding && (prev != .vibecoding || !laptopInUse))
        history.append(target.rawValue)
        if history.count > 8 { history.removeFirst(history.count - 8) }
        lastTransition = "\(prev.rawValue) -> \(target.rawValue)" + (needLight ? " (luz \(wantLamp ? "on" : "off"))" : "") + (enteringVibe ? " + compu" : "") + (leavingVibe ? " - compu" : "")
        plog("lugarcito: actividad \(target.rawValue)\(needLight ? " · luz \(wantLamp ? "on" : "off")" : "")\(enteringVibe ? " · agarra compu" : "")\(leavingVibe ? " · guarda compu" : "")")
        oneShotActive = true
        pendingActivity = target
        _ = box

        let finishFinal: () -> Void = { [weak self] in
            guard let self = self, self.transitionToken == token else { return }
            if enteringVibe {
                self.laptopInUse = true
                self.updateLaptopRestingVisibility()
                self.playPetOneShot("nebu_lugarcito_compu_tomar") { [weak self] in
                    guard let self = self, self.transitionToken == token else { return }
                    self.oneShotActive = false
                    self.pendingActivity = nil
                    self.activity = target
                    self.playActivityAnim(target)
                    self.scheduleAuto(after: Double.random(in: target.durationRange))
                }
            } else {
                if target != .vibecoding { self.laptopInUse = false }
                self.oneShotActive = false
                self.pendingActivity = nil
                self.activity = target
                self.updateLaptopRestingVisibility()
                self.playActivityAnim(target)
                self.scheduleAuto(after: Double.random(in: target.durationRange))
            }
        }

        let runLightAndFinal: () -> Void = { [weak self] in
            guard let self = self, self.transitionToken == token else { return }
            if needLight {
                let lightAnim = wantLamp ? "nebu_lugarcito_prender" : "nebu_lugarcito_apagar"
                self.playPetOneShot(lightAnim) { [weak self] in
                    guard let self = self, self.transitionToken == token else { return }
                    finishFinal()
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.50) { [weak self] in
                    guard let self = self, self.transitionToken == token else { return }
                    self.setLampState(wantLamp, animated: true)
                    self.applyTV(target.tvMode, animated: true)
                }
            } else {
                self.applyTV(target.tvMode, animated: true)
                finishFinal()
            }
        }

        if leavingVibe {
            // primero cierra y deja el MacBook; después sigue con la luz/actividad destino
            playPetOneShot("nebu_lugarcito_compu_dejar") { [weak self] in
                guard let self = self, self.transitionToken == token else { return }
                self.laptopInUse = false
                self.updateLaptopRestingVisibility()
                runLightAndFinal()
            }
        } else {
            runLightAndFinal()
        }
    }

    /// Reacción manual (panel de emotes / HTTP /react) mostrada en el lugarcito cuando Nebu está anidado.
    func playExternalReaction(key: String, duration: TimeInterval) {
        guard isDocked, !isGrabBusy, !oneShotActive, !storing, !stored, key.hasPrefix("nebu_") else { return }
        // Las reacciones que tienen versión propia de la pieza (v3) se muestran con ese dibujo;
        // las demás (copias, detective, etc.) conservan su animación clásica.
        let roomKey: String
        switch key {
        case "nebu_hambre": roomKey = "nebu_lugarcito_comiendo"
        case "nebu_cafe": roomKey = "nebu_lugarcito_once"
        case "nebu_baila": roomKey = "nebu_lugarcito_baila"
        case "nebu_fiesta": roomKey = "nebu_lugarcito_fiesta"
        case "nebu_dormir", "nebu_pijama": roomKey = "nebu_lugarcito_dormir"
        default: roomKey = key
        }
        guard anim(named: roomKey) != nil else { return }
        cancelDecision()
        transitionToken &+= 1
        let token = transitionToken
        let resume = activity == .fuera ? .descansar : activity
        oneShotActive = true
        pendingActivity = resume
        playPetAnim(roomKey, loop: true)
        let d = max(0.4, min(15.0, duration))
        lastTransition = "reacción \(key) en lugarcito (\(resume.rawValue))"
        DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in
            guard let self = self, self.transitionToken == token else { return }
            self.oneShotActive = false
            self.pendingActivity = nil
            self.playActivityAnim(resume)
            self.scheduleAuto(after: Double.random(in: resume.durationRange))
        }
    }

    /// Actividad manual (pruebas / menú / acciones). `nil` si no corresponde.
    @discardableResult
    func manualActivity(_ raw: String) -> Bool {
        guard isDocked, !isGrabBusy, !oneShotActive, !storing, !stored else { return false }
        let key = raw.lowercased()
        if key == "apagar_luz" || key == "luz_off" { return manualLamp(on: false) }
        if key == "prender_luz" || key == "luz_on" { return manualLamp(on: true) }
        guard let act = LugarcitoActivity(rawValue: key), act != .fuera else { return false }
        beginActivity(act, manual: true)
        return true
    }

    /// Juega la animación de apagar/prender luz y cambia la luz real, sin cambiar la actividad de fondo.
    @discardableResult
    func manualLamp(on targetOn: Bool) -> Bool {
        guard isDocked, !isGrabBusy, !oneShotActive, !storing, !stored else { return false }
        // Si la luz ya está como se pide, no tocar nada: antes se cancelaba la decisión automática
        // (autoDeadline) y se devolvía false, dejando a Nebu sin su siguiente actividad espontánea.
        if targetOn == lampOn { return false }
        cancelDecision()
        transitionToken &+= 1
        let token = transitionToken
        let resume = activity == .fuera ? .descansar : activity
        oneShotActive = true
        pendingActivity = resume
        lastTransition = "luz \(lampOn ? "on" : "off") -> \(targetOn ? "on" : "off") (\(resume.rawValue))"
        plog("lugarcito: luz manual -> \(targetOn ? "on" : "off")")
        let lightAnim = targetOn ? "nebu_lugarcito_prender" : "nebu_lugarcito_apagar"
        playPetOneShot(lightAnim) { [weak self] in
            guard let self = self, self.transitionToken == token else { return }
            self.oneShotActive = false
            self.pendingActivity = nil
            self.playActivityAnim(resume)
            self.scheduleAuto(after: Double.random(in: resume.durationRange))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.50) { [weak self] in
            guard let self = self, self.transitionToken == token else { return }
            self.setLampState(targetOn, animated: true)
        }
        return true
    }

    // MARK: Tick de animación

    private func uiTick() {
        let now = CACurrentMediaTime()
        let dt = max(0.001, min(0.12, now - lastTick))
        lastTick = now
        if storing, now - lastStoreTickAt > 0.2 { storeTick() }
        // la lluvia/nieve de la ventana se anima siempre (también con la pieza vacía)
        advanceWindowRain(dt: dt)
        guard isDocked, let box = dockedBox, !isGrabBusy, !storing, !stored else { return }
        advancePetAnim(dt: dt)
        // tele
        if tvMode != .off {
            let frames = tvFrames(mode: tvMode)
            if frames.count > 1 {
                tvAcc += dt
                var changed = false
                var guardCount = 0
                while tvAcc >= tvMode.frameDelay && guardCount < 3 {
                    tvAcc -= tvMode.frameDelay
                    tvFrameIndex = (tvFrameIndex + 1) % frames.count
                    changed = true
                    guardCount += 1
                }
                if changed { box.cardView.setTVScreenImage(frames[tvFrameIndex]) }
            } else if frames.count == 1 {
                box.cardView.setTVScreenImage(frames[0])
            }
        }
    }

    // MARK: - Clima y ventana de Rancagua

    func refreshWeather() {
        if weatherOverridePhase != nil || weatherOverrideWeather != nil { return }
        let urlStr = "https://api.open-meteo.com/v1/forecast?latitude=-34.1708&longitude=-70.7444&current=temperature_2m,weather_code,is_day&daily=sunrise,sunset&timezone=America%2FSantiago&forecast_days=1"
        guard let url = URL(string: urlStr) else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            guard let data = data,
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
            DispatchQueue.main.async { self?.applyWeather(obj) }
        }.resume()
    }

    private func applyWeather(_ obj: [String: Any]) {
        guard weatherOverridePhase == nil, weatherOverrideWeather == nil else { return }
        guard let cur = obj["current"] as? [String: Any] else { return }
        let code = (cur["weather_code"] as? NSNumber)?.intValue ?? 0
        let temp = (cur["temperature_2m"] as? NSNumber)?.doubleValue
        if let daily = obj["daily"] as? [String: Any] {
            if let rises = daily["sunrise"] as? [String], let r = rises.first, let m = parseHM(r) { sunriseMin = m }
            if let sets = daily["sunset"] as? [String], let s = sets.first, let m = parseHM(s) { sunsetMin = m }
        }
        outsideWeather = LugarcitoController.weatherFromCode(code)
        outsidePhase = currentOutsidePhase()
        outsideTemp = temp
        outsideFetched = true
        outsideUpdatedAt = Date()
        applyWindowVisual()
        let tstr = temp.map { String(format: "%.0f°C", $0) } ?? "?"
        plog("lugarcito: Rancagua \(outsidePhase) · \(outsideWeather) · \(tstr)")
    }

    private func parseHM(_ s: String) -> Int? {
        guard let t = s.firstIndex(of: "T") else { return nil }
        let hm = s[s.index(after: t)...].prefix(5).split(separator: ":")
        guard hm.count == 2, let h = Int(hm[0]), let m = Int(hm[1]) else { return nil }
        return h * 60 + m
    }

    private func currentOutsidePhase() -> String {
        let comps = LugarcitoController.chileCalendar().dateComponents([.hour, .minute], from: Date())
        let now = (comps.hour ?? 12) * 60 + (comps.minute ?? 0)
        let rise = sunriseMin ?? (7 * 60 + 15)
        let set = sunsetMin ?? (20 * 60 + 30)
        if now < rise - 35 { return "night" }
        if now < rise + 45 { return "dawn" }
        if now < set - 45 { return "day" }
        if now < set + 35 { return "dusk" }
        return "night"
    }

    static func weatherFromCode(_ code: Int) -> String {
        switch code {
        case 0: return "clear"
        case 1, 2: return "partly"
        case 3: return "cloudy"
        case 45, 48: return "fog"
        case 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82: return "rain"
        case 71, 73, 75, 77, 85, 86: return "snow"
        case 95, 96, 99: return "storm"
        default: return code >= 95 ? "storm" : (code >= 51 ? "rain" : (code >= 45 ? "fog" : "cloudy"))
        }
    }

    private func windowViewImage(phase: String, weather: String) -> CGImage? {
        let key = "\(phase)_\(weather)"
        if let c = windowImages[key] { return c }
        var img = LugarcitoAssets.loadImage("window_\(phase)_\(weather).png")
        if img == nil { img = LugarcitoAssets.loadImage("window_day_clear.png") }
        if let img = img { windowImages[key] = img }
        return img
    }

    private func windowFxFrames(kind: String) -> [CGImage] {
        if let c = windowFxFrames[kind] { return c }
        var out: [CGImage] = []
        for i in 0..<4 {
            if let img = LugarcitoAssets.loadImage("window_\(kind)_\(i).png") { out.append(img) }
        }
        windowFxFrames[kind] = out
        return out
    }

    var effectiveOutsidePhase: String { weatherOverridePhase ?? outsidePhase }
    var effectiveOutsideWeather: String { weatherOverrideWeather ?? outsideWeather }

    private func currentFxKind() -> String? {
        let w = effectiveOutsideWeather
        if w == "snow" { return "snow" }
        if w == "rain" || w == "storm" { return "rain" }
        return nil
    }

    func applyWindowVisual() {
        let img = windowViewImage(phase: effectiveOutsidePhase, weather: effectiveOutsideWeather)
        let frames = currentFxKind().map { windowFxFrames(kind: $0) } ?? []
        let rainImg: CGImage? = frames.isEmpty ? nil : frames[rainFrame % frames.count]
        for b in boxes {
            b.cardView.setWindowView(img, rain: rainImg, rainVisible: !frames.isEmpty)
        }
        lastRainApplied = rainFrame
    }

    private func advanceWindowRain(dt: Double) {
        guard !storing, let kind = currentFxKind() else { return }
        let frames = windowFxFrames(kind: kind)
        guard !frames.isEmpty else { return }
        rainAcc += dt
        if rainAcc >= 0.13 {
            while rainAcc >= 0.13 { rainAcc -= 0.13; rainFrame = (rainFrame + 1) % frames.count }
            if rainFrame != lastRainApplied {
                lastRainApplied = rainFrame
                let img = frames[rainFrame % frames.count]
                for b in boxes { b.cardView.setWindowRainImage(img) }
            }
        }
    }

    @discardableResult
    func setWeatherOverride(phase: String?, weather: String?, auto: Bool) -> Bool {
        if auto {
            weatherOverridePhase = nil
            weatherOverrideWeather = nil
            applyWindowVisual()
            refreshWeather()
            return true
        }
        if let p = phase {
            guard LugarcitoController.outsidePhases.contains(p) else { return false }
        }
        if let w = weather {
            guard LugarcitoController.outsideWeathers.contains(w) else { return false }
        }
        if let p = phase { weatherOverridePhase = p }
        if let w = weather { weatherOverrideWeather = w }
        applyWindowVisual()
        plog("lugarcito: ventana manual \(effectiveOutsidePhase) · \(effectiveOutsideWeather)")
        return true
    }

    // MARK: - «Guarda tu pieza»: la pieza se encoge → puntito blanco → estrella de 4 puntas → desaparece

    @discardableResult
    func storePiece() -> Bool {
        guard isDocked, !storing, !stored, !isGrabBusy, let box = dockedBox else { return false }
        if zoomed { forceUnzoom() }
        cancelDecision()
        transitionToken &+= 1
        oneShotActive = true
        pendingActivity = nil
        storing = true
        storePhase = "anticipacion"
        storeFrames = 0
        storeStart = CACurrentMediaTime()
        lastStoreTickAt = storeStart
        storeBox = box
        setHintBox(nil)
        hoverBox = nil
        for b in boxes {
            b.cardView.setHint(false)
            b.window.ignoresMouseEvents = true
        }
        box.cardView.resetStoreVisual()
        plog("lugarcito: guarda tu pieza (inicio)")
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.storeTick() }
        RunLoop.main.add(t, forMode: .common)
        storeTimer = t
        storeTick()
        return true
    }

    private func storeTick() {
        guard storing, let box = storeBox else { storeTimer?.invalidate(); storeTimer = nil; return }
        lastStoreTickAt = CACurrentMediaTime()
        let card = box.cardView
        let t = CACurrentMediaTime() - storeStart
        storeFrames += 1
        if t < 0.16 {
            let p = CGFloat(max(0, t / 0.16))
            let e = 1 - pow(1 - p, 2)
            card.storeSetShrink(scale: 1 - 0.035 * e, white: 0, shadow: 1 - 0.15 * e)
            storePhase = "anticipacion"
        } else if t < 0.90 {
            let p = CGFloat((t - 0.16) / 0.74)
            let e = pow(p, 2.2)
            let s = 0.965 + (0.012 - 0.965) * e
            let q = max(0, min(1, (p - 0.58) / 0.40))
            let w = q * q * (3 - 2 * q)
            card.storeSetShrink(scale: s, white: w, shadow: 1 - min(1, p * 2.0))
            storePhase = w > 0.82 ? "punto" : "encogiendo"
        } else if t < 1.14 {
            card.storeHideCard()
            storePhase = "punto"
            let p = CGFloat((t - 0.90) / 0.24)
            let s = 1.0 + 0.16 * sin(p * .pi)
            card.storeSetDot(scale: s, opacity: 1)
            card.storeSetStar(scale: 0.1, rotation: 0, opacity: 0)
        } else if t < 1.42 {
            let p = CGFloat((t - 1.14) / 0.28)
            let k = 1 - pow(1 - p, 3)
            let st = 0.22 + 0.78 * k + 0.16 * sin(k * .pi)
            card.storeSetDot(scale: max(0.05, 1 - 0.55 * min(1, p * 2.0)), opacity: Float(max(0, 1 - p * 2.6)))
            card.storeSetStar(scale: st, rotation: -0.10 * (1 - p), opacity: Float(min(1, p * 2.2)))
            storePhase = "estrella"
        } else if t < 1.72 {
            let p = CGFloat((t - 1.42) / 0.30)
            card.storeSetDot(scale: 0.1, opacity: 0)
            card.storeSetStar(scale: 1 + 0.045 * sin(p * .pi), rotation: 0.07 * sin(p * .pi * 2), opacity: 1)
            storePhase = "estrella"
        } else if t < 2.08 {
            let p = CGFloat((t - 1.72) / 0.36)
            let e = 1 - pow(1 - p, 2)
            let k = max(0, min(1, p))
            let fade = 1 - k * k * (3 - 2 * k)
            card.storeSetStar(scale: 1 + 0.45 * e, rotation: 0.25 * e, opacity: Float(fade))
            storePhase = "desvaneciendo"
        } else {
            storePhase = "guardada"
            finishStore()
        }
    }

    private func finishStore() {
        storeTimer?.invalidate(); storeTimer = nil
        if zoomed { forceUnzoom() }
        guard storing else { return }
        storing = false
        storeBox = nil
        stored = true
        storePhase = "guardada"
        UserDefaults.standard.set(true, forKey: "lugarcitoStored")
        cancelDecision()
        transitionToken &+= 1
        oneShotActive = false
        pendingActivity = nil
        isDocked = false
        dockedBox = nil
        activity = .fuera
        tvMode = .off
        laptopInUse = false
        petAnim = nil
        petAnimName = ""
        for b in boxes {
            b.cardView.resetStoreVisual()
            b.cardView.setPetVisible(false)
            b.cardView.setTVScreenImage(nil)
            b.cardView.applyTVGlow(opacity: 0, image: nil, animated: false)
            b.cardView.setLaptopRestingVisible(false)
        }
        syncBoxVisibility()
        plog("lugarcito: pieza guardada")
        PanelController.shared.finishStorePiece()
    }

    /// Vuelve a mostrar la pieza si estaba guardada (la usa el menú/HTTP al enviar a Nebu de nuevo).
    func unstoreIfNeeded() {
        guard stored, !storing else { return }
        stored = false
        storePhase = ""
        UserDefaults.standard.set(false, forKey: "lugarcitoStored")
        applyWindowVisual()
        applyLampVisual(lampOn: true, animated: false, onlyBox: nil)
        syncBoxVisibility()
        plog("lugarcito: pieza visible de nuevo")
    }

    private func updateLaptopRestingVisibility() {
        let show = isDocked && !storing && !stored && !laptopInUse
        for b in boxes {
            b.cardView.setLaptopRestingVisible(show && b === dockedBox)
        }
    }

    // MARK: Estado para pruebas / depuración

    func stateDict() -> [String: Any] {
        var boxArr: [[String: Any]] = []
        for b in boxes {
            let cf = b.cardFrameScreen
            let hit = b.petHitScreenRect
            let zone = b.dropZone
            let seat = b.petCenterScreen
            boxArr.append([
                "display_id": Int(b.displayID),
                "screen_frame": [Double(b.screen.frame.minX), Double(b.screen.frame.minY), Double(b.screen.frame.width), Double(b.screen.frame.height)],
                "card_frame": [Double(cf.minX), Double(cf.minY), Double(cf.width), Double(cf.height)],
                "pet_hit": [Double(hit.minX), Double(hit.minY), Double(hit.width), Double(hit.height)],
                "drop_zone": [Double(zone.minX), Double(zone.minY), Double(zone.width), Double(zone.height)],
                "seat": [Double(seat.x), Double(seat.y)],
                "visible": b.window.isVisible,
                "ignores_mouse": b.window.ignoresMouseEvents,
                "docked": b === dockedBox,
                "zoomed": b.isZoomed,
                "zoom_scale": Double(b.zoomScale),
                "visual_card_frame": { () -> [Double] in let v = b.visualCardFrameScreen; return [Double(v.minX), Double(v.minY), Double(v.width), Double(v.height)] }(),
                "zoom_hot": { () -> [Double] in let z = b.zoomHotRect; return [Double(z.minX), Double(z.minY), Double(z.width), Double(z.height)] }(),
            ])
        }
        let now = CACurrentMediaTime()
        _ = now
        return [
            "ok": true,
            "docked": isDocked,
            "docked_display": dockedBox.map { Int($0.displayID) } ?? 0,
            "activity": activity.rawValue,
            "activity_name": activity.nameES,
            "pending_activity": pendingActivity?.rawValue ?? "",
            "one_shot": oneShotActive,
            "lamp_on": lampOn,
            "tv_mode": tvMode.rawValue,
            "pet_anim": petAnimName,
            "history": history,
            "decisions": decisionCount,
            "last_transition": lastTransition,
            "auto_in": autoDeadline.map { max(0, $0.timeIntervalSinceNow) } ?? -1,
            "grab_state": grabStateName,
            "grab_busy": isGrabBusy,
            "held_timer_running": heldTimer != nil,
            "held_center": [Double(heldCenter.x), Double(heldCenter.y)],
            "held_target": [Double(heldTarget.x), Double(heldTarget.y)],
            "drop_hint": hintBox != nil,
            "drop_hint_display": hintBox.map { Int($0.displayID) } ?? 0,
            "held_source": heldSourceName,
            "hidden_shot": hiddenByShot,
            "hidden_user": hiddenByUser,
            "laptop_resting": isDocked && !storing && !stored && !laptopInUse,
            "storing": storing,
            "stored": stored,
            "store_phase": storePhase,
            "store_frames": storeFrames,
            "outside_phase": effectiveOutsidePhase,
            "outside_weather": effectiveOutsideWeather,
            "outside_temp": outsideTemp ?? -999.0,
            "outside_fetched": outsideFetched,
            "outside_updated_at": outsideUpdatedAt?.timeIntervalSince1970 ?? 0,
            "weather_override_phase": weatherOverridePhase ?? "",
            "weather_override_weather": weatherOverrideWeather ?? "",
            "window_rect": [Double(LugarcitoAssets.windowViewLocal.minX), Double(LugarcitoAssets.windowViewLocal.minY), Double(LugarcitoAssets.windowViewLocal.width), Double(LugarcitoAssets.windowViewLocal.height)],
            "tv_rect": [Double(LugarcitoAssets.tvScreenLocal.minX), Double(LugarcitoAssets.tvScreenLocal.minY), Double(LugarcitoAssets.tvScreenLocal.width), Double(LugarcitoAssets.tvScreenLocal.height)],
            "pet_center": [Double(LugarcitoAssets.petCenterLocal.x), Double(LugarcitoAssets.petCenterLocal.y)],
            "zoomed": zoomed,
            "zoom_scale": Double(dockedBox?.zoomScale ?? 1.0),
            "zoom_block": { () -> String in
                var r: [String] = []
                if !isDocked { r.append("nodock") }
                if isGrabBusy { r.append("grab") }
                if storing { r.append("storing") }
                if stored { r.append("stored") }
                if hiddenByShot { r.append("shot") }
                if hiddenByUser { r.append("hidden") }
                if PanelController.shared.isExpanded { r.append("expanded") }
                if PanelController.shared.draggingPanel { r.append("dragging") }
                return r.joined(separator: ",")
            }(),
            "zoom_hover": zoomHoverSince != nil,
            "zoom_cooldown": Double(max(0, zoomCooldownUntil - now)),
            "zoom_pressed": Int(NSEvent.pressedMouseButtons),
            "boxes": boxArr,
        ]
    }
}
