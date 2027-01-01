import Foundation
import CoreGraphics

// MARK: - Escenario de la mascota (recorte exacto + hitbox por alfa + anclaje de celda)
//
// Las animaciones de Nebu viven en una rejilla lógica de 36×36 bloques. Los GIFs nuevos
// se exportan a 396×396 (bloques de 11 px): la mascota, sus efectos (bocadillos, corazones,
// chispas…) se dibujan en esa celda. Cada animación se recorta a la unión de sus píxeles
// visibles para que la ventana sea compacta, pero se guarda el punto de anclaje de la celda
// (centro horizontal y línea de suelo lógica, fila 32) para que el cuerpo de la mascota no
// se desplace cuando aparecen efectos asimétricos o más altos.
//
// Los GIFs antiguos (220×220, p. ej. reaccion_mareado) siguen funcionando en modo legacy:
// ancla = centro horizontal del recorte y borde inferior del recorte.

struct NebuHitMask {
    let width: Int
    let height: Int
    let cells: [UInt8]
    let sampleX: Int
    let sampleY: Int
    let holeX: Int?
    let holeY: Int?

    func containsPixel(_ x: Int, _ y: Int) -> Bool {
        guard x >= 0, y >= 0, x < width, y < height else { return false }
        return cells[y * width + x] != 0
    }

    /// u: 0…1 de izquierda a derecha · v: 0…1 de abajo a arriba (coordenadas AppKit).
    func contains(u: CGFloat, v: CGFloat) -> Bool {
        guard width > 0, height > 0 else { return false }
        let px = min(width - 1, max(0, Int(u * CGFloat(width))))
        let py = min(height - 1, max(0, Int((1 - v) * CGFloat(height))))
        return containsPixel(px, py)
    }
}

struct NebuPetStage {
    let anim: String
    let crop: CGRect          // píxeles del GIF original (origen arriba-izquierda)
    let scale: CGFloat        // puntos por píxel de origen (104/220)
    let size: CGSize          // tamaño del escenario en puntos (ya recortado)
    let mask: NebuHitMask
    /// Anclaje de la celda en puntos, relativo al recorte:
    /// anchorX = centro de la mascota desde el borde izquierdo; anchorAbove = distancia del ancla
    /// (línea de suelo) al borde superior; anchorBelow = distancia al borde inferior.
    let anchorX: CGFloat
    let anchorAbove: CGFloat
    let anchorBelow: CGFloat

    /// ¿El punto (coordenadas raíz, origen abajo-izquierda) toca la silueta visible?
    func hit(rootPoint p: CGPoint, in frame: CGRect) -> Bool {
        guard frame.width > 0, frame.height > 0, frame.contains(p) else { return false }
        let u = (p.x - frame.minX) / frame.width
        let v = (p.y - frame.minY) / frame.height
        return mask.contains(u: u, v: v)
    }

    private func rootPoint(pixelX x: CGFloat, pixelY y: CGFloat, in frame: CGRect) -> CGPoint {
        let u = x / CGFloat(mask.width)
        let v = 1 - (y / CGFloat(mask.height))
        return CGPoint(x: frame.minX + u * frame.width, y: frame.minY + v * frame.height)
    }

    /// Punto sólido y cómodo (centro del cuerpo) para clics y pruebas.
    func sampleRoot(in frame: CGRect) -> CGPoint {
        rootPoint(pixelX: CGFloat(mask.sampleX) + 0.5, pixelY: CGFloat(mask.sampleY) + 0.5, in: frame)
    }

    /// Punto transparente dentro de la caja del escenario (para probar que la hitbox es la silueta real).
    func holeRoot(in frame: CGRect) -> CGPoint? {
        guard let hx = mask.holeX, let hy = mask.holeY else { return nil }
        return rootPoint(pixelX: CGFloat(hx) + 0.5, pixelY: CGFloat(hy) + 0.5, in: frame)
    }

    /// Devuelve el mismo escenario escalado (para límites de tamaño por tipo de animación).
    func scaled(by f: CGFloat) -> NebuPetStage {
        NebuPetStage(anim: anim, crop: crop, scale: scale * f,
                     size: CGSize(width: size.width * f, height: size.height * f),
                     mask: mask, anchorX: anchorX * f, anchorAbove: anchorAbove * f, anchorBelow: anchorBelow * f)
    }
}

enum PetStageBuilder {
    static let artCanvas: CGFloat = 220   // referencia de escala heredada: 104 pt / 220 px
    static let artBox: CGFloat = 104
    /// Escala compacta global para las animaciones de celda 36×36 (antes 1.0 → celda de 187 pt;
    /// ahora 0.64 → celda de ~120 pt, mascota ~40 pt de ancho: discreta y proporcionada).
    static let compactCellFactor: CGFloat = 0.64
    static let alphaThreshold: UInt8 = 14
    static let cellCount = 36             // rejilla lógica 36×36 de las animaciones nuevas
    static let groundRow = 32             // fila lógica de la línea de suelo (0…35)
    static let dilateRadius = 2           // píxeles de margen (~1 pt) para agarrar rasgos finos

    // MARK: - Escenario canónico (celda 36×36 completa, misma caja y hitbox para todo)

    /// Escala de las animaciones de celda: puntos por píxel de origen (celda 396 px → 120 pt).
    static let cellPt: CGFloat = artBox / artCanvas * compactCellFactor
    static let cellRefPx: CGFloat = 396
    /// Caja fija de la mascota: 120×120 pt. Todas las variantes y estados (reposo, pensando,
    /// listo, evolución) se dibujan dentro de esta misma caja, a la misma escala y con el mismo
    /// punto de suelo; así la píldora y la hitbox nunca se mueven al cambiar de esfuerzo.
    static let canonicalSize = CGSize(width: ceil(cellRefPx * cellPt), height: ceil(cellRefPx * cellPt))
    static let canonicalAnchorX: CGFloat = 198 * cellPt          // centro de la celda (px 198)
    static let canonicalAnchorAbove: CGFloat = 352 * cellPt      // línea de suelo (fila 32)
    static let canonicalAnchorBelow: CGFloat = canonicalSize.height - canonicalAnchorAbove

    /// Huella de hitbox común: unión de los núcleos de las 7 mascotas de reposo en la celda 36×36.
    /// Es idéntica para todas las variantes, estados y evoluciones; lo transparente fuera de ella pasa.
    static let canonicalRows: [String] = [
        "....................................",
        "....................................",
        "....................................",
        "....................................",
        "....................................",
        "................###.................",
        "................####................",
        "................####................",
        ".....#........########..............",
        "....#........##......##.........#...",
        "...##............##.......##...#....",
        ".....#..........####......##..##....",
        "....#..##.....#.####.#....####..#...",
        "...#...###...##..##..##...######....",
        ".......####..##########..######.....",
        ".......#####..########..#####.......",
        ".......######.########.######.......",
        "...##..######.###############..##...",
        "..####.######################.####..",
        "..####.######################.####..",
        "..####..####################..####..",
        "..####...###################..####..",
        "...###..#####################.###...",
        "...#.....####################...#...",
        "..#....#######################...#..",
        "......#.######################......",
        ".....##########################.....",
        ".......########################.....",
        "......#....#############.######.....",
        ".....#.....############.......#.....",
        "............###########.............",
        ".............##########.............",
        ".............##########.............",
        "....................................",
        "....................................",
        "....................................",
    ]

    static let canonicalStage: NebuPetStage = {
        let block = 11
        let side = cellCount * block
        var cells = [UInt8](repeating: 0, count: side * side)
        for by in 0..<cellCount {
            let row = Array(canonicalRows[by])
            for bx in 0..<cellCount where row[bx] == "#" {
                let x0 = max(0, bx * block - dilateRadius), x1 = min(side, (bx + 1) * block + dilateRadius)
                let y0 = max(0, by * block - dilateRadius), y1 = min(side, (by + 1) * block + dilateRadius)
                for y in y0..<y1 {
                    for x in x0..<x1 { cells[y * side + x] = 1 }
                }
            }
        }
        let mask = NebuHitMask(width: side, height: side, cells: cells,
                               sampleX: 18 * block + block / 2, sampleY: 24 * block + block / 2,
                               holeX: 24 * block + block / 2, holeY: 29 * block + 5)
        return NebuPetStage(anim: "canonical", crop: .zero, scale: cellPt, size: canonicalSize, mask: mask,
                            anchorX: canonicalAnchorX, anchorAbove: canonicalAnchorAbove, anchorBelow: canonicalAnchorBelow)
    }()

    /// Posición de la capa de una animación dentro de la caja canónica: alinea su ancla
    /// (centro X de celda, línea de suelo) con la de la celda completa.
    static func layerRect(for stage: NebuPetStage) -> CGRect {
        CGRect(x: canonicalAnchorX - stage.anchorX,
               y: canonicalAnchorBelow - stage.anchorBelow,
               width: stage.size.width, height: stage.size.height)
    }

    /// Ancla dentro de la fuente: centro horizontal de la celda y línea de suelo lógica.
    static func isCellCanvas(_ w: Int, _ h: Int) -> Bool {
        return w == h && w >= 216 && w % cellCount == 0
    }

    static func build(name: String, rawFrames: [CGImage]) -> (frames: [CGImage], stage: NebuPetStage)? {
        guard let first = rawFrames.first else { return nil }
        let W = first.width, H = first.height
        guard W > 0, H > 0, rawFrames.allSatisfy({ $0.width == W && $0.height == H }) else { return nil }

        let cellMode = isCellCanvas(W, H)
        let block = cellMode ? W / cellCount : 1

        // 1) Unión de píxeles visibles (y caja de recorte) — a nivel de bloque en modo celda.
        let unionBlocks: [Bool]
        let bMinX: Int, bMinY: Int, bMaxX: Int, bMaxY: Int
        if cellMode {
            guard let blocks = cellUnionBlocks(rawFrames, block: block, grid: cellCount) else { return nil }
            unionBlocks = blocks
            var x0 = cellCount, y0 = cellCount, x1 = -1, y1 = -1
            for by in 0..<cellCount { for bx in 0..<cellCount where blocks[by * cellCount + bx] {
                if bx < x0 { x0 = bx }; if bx > x1 { x1 = bx }
                if by < y0 { y0 = by }; if by > y1 { y1 = by }
            } }
            guard x1 >= x0, y1 >= y0 else { return nil }
            bMinX = x0; bMinY = y0; bMaxX = x1; bMaxY = y1
        } else {
            // Modo legacy (GIFs 220×220): unión de alfa a resolución completa.
            guard let bb = fullAlphaBBox(rawFrames, W: W, H: H) else { return nil }
            bMinX = bb.0; bMinY = bb.1; bMaxX = bb.2; bMaxY = bb.3
            unionBlocks = []
        }

        let minX = bMinX * block, minY = bMinY * block
        let cw = (bMaxX - bMinX + 1) * block
        let ch = (bMaxY - bMinY + 1) * block
        let crop = CGRect(x: minX, y: minY, width: cw, height: ch)
        // El bitmap de CGContext tiene la fila 0 arriba y CGImage.cropping(to:) usa el mismo origen.
        let cropped = rawFrames.map { $0.cropping(to: crop) ?? $0 }

        // 2) Máscara de hitbox (silueta real + margen) y puntos de prueba.
        let mask: NebuHitMask
        if cellMode {
            let bw = bMaxX - bMinX + 1, bh = bMaxY - bMinY + 1
            var sub = [Bool](repeating: false, count: bw * bh)
            for by in 0..<bh { for bx in 0..<bw where unionBlocks[(bMinY + by) * cellCount + (bMinX + bx)] {
                sub[by * bw + bx] = true
            } }
            guard let m = blockMask(subBlocks: sub, bw: bw, bh: bh, block: block) else { return nil }
            mask = m
        } else {
            guard let m = legacyMask(rawFrames: rawFrames, W: W, H: H, crop: crop, cw: cw, ch: ch) else { return nil }
            mask = m
        }

        // 3) Tamaño en puntos y anclaje de celda.
        let baseScale = artBox / artCanvas
        let scale = cellMode ? baseScale * compactCellFactor : baseScale
        let stageW = ceil(CGFloat(cw) * scale)
        let stageH = ceil(CGFloat(ch) * scale)
        let anchorSrcX: CGFloat = cellMode ? CGFloat(W) / 2 : CGFloat(minX) + CGFloat(cw) / 2
        let anchorSrcY: CGFloat = cellMode ? CGFloat(groundRow * block) : CGFloat(minY + ch)
        let anchorX = min(max((anchorSrcX - CGFloat(minX)) * scale, 0), stageW)
        let anchorAbove = min(max((anchorSrcY - CGFloat(minY)) * scale, 0), stageH)
        let anchorBelow = stageH - anchorAbove

        let stage = NebuPetStage(anim: name, crop: crop, scale: scale,
                                 size: CGSize(width: stageW, height: stageH), mask: mask,
                                 anchorX: anchorX, anchorAbove: anchorAbove, anchorBelow: anchorBelow)
        return (cropped, stage)
    }

    // MARK: Modo celda (396×396, bloques de 11 px)

    /// Dibuja cada frame en 72×72 (2×2 por bloque lógico) y devuelve los bloques 36×36 con alfa.
    private static func cellUnionBlocks(_ frames: [CGImage], block: Int, grid: Int) -> [Bool]? {
        let side = grid * 2
        var blocks = [Bool](repeating: false, count: grid * grid)
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        var buf = [UInt8](repeating: 0, count: side * side * 4)
        for img in frames {
            buf.withUnsafeMutableBytes { raw in
                guard let base = raw.baseAddress,
                      let ctx = CGContext(data: base, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: cs, bitmapInfo: info) else { return }
                ctx.interpolationQuality = .none
                ctx.clear(CGRect(x: 0, y: 0, width: side, height: side))
                ctx.draw(img, in: CGRect(x: 0, y: 0, width: side, height: side))
            }
            buf.withUnsafeBufferPointer { p in
                guard let base = p.baseAddress else { return }
                for by in 0..<grid {
                    for bx in 0..<grid {
                        var a: UInt8 = 0
                        for dy in 0..<2 {
                            for dx in 0..<2 {
                                let v = base[((by * 2 + dy) * side + bx * 2 + dx) * 4 + 3]
                                if v > a { a = v }
                            }
                        }
                        if a > 32 { blocks[by * grid + bx] = true }
                    }
                }
            }
        }
        return blocks
    }

    /// Máscara a resolución de píxel del recorte: bloques visibles expandidos ~2 px (cuadrado)
    /// para dar ~1 pt de tolerancia al agarrar. sample/hole se eligen a nivel de bloque.
    private static func blockMask(subBlocks: [Bool], bw: Int, bh: Int, block: Int) -> NebuHitMask? {
        let cw = bw * block, ch = bh * block
        var cells = [UInt8](repeating: 0, count: cw * ch)
        let grow = dilateRadius
        cells.withUnsafeMutableBufferPointer { dst in
            guard let base = dst.baseAddress else { return }
            for by in 0..<bh {
                for bx in 0..<bw where subBlocks[by * bw + bx] {
                    let x0 = max(0, bx * block - grow), x1 = min(cw, bx * block + block + grow)
                    let y0 = max(0, by * block - grow), y1 = min(ch, by * block + block + grow)
                    for y in y0..<y1 {
                        let row = base + y * cw
                        for x in x0..<x1 { row[x] = 1 }
                    }
                }
            }
        }

        func blocksFullySolid(_ bx: Int, _ by: Int, _ rad: Int) -> Bool {
            let x0 = max(0, bx - rad), x1 = min(bw - 1, bx + rad)
            let y0 = max(0, by - rad), y1 = min(bh - 1, by + rad)
            for y in y0...y1 {
                for x in x0...x1 where !subBlocks[y * bw + x] { return false }
            }
            return true
        }
        func blocksFullyClear(_ bx: Int, _ by: Int, _ rad: Int) -> Bool {
            let x0 = bx - rad, x1 = bx + rad, y0 = by - rad, y1 = by + rad
            guard x0 >= 0, y0 >= 0, x1 < bw, y1 < bh else { return false }
            for y in y0...y1 {
                for x in x0...x1 where subBlocks[y * bw + x] { return false }
            }
            return true
        }

        // Punto de agarre: centro de un bloque sólido con buena vecindad, cerca del cuerpo.
        let tx = CGFloat(cw) / 2, ty = CGFloat(ch) * 0.55
        var sample: (Int, Int)? = nil
        for rad in [3, 2, 1, 0] {
            var bestD = CGFloat.greatestFiniteMagnitude
            var best: (Int, Int)? = nil
            for by in 0..<bh {
                for bx in 0..<bw where subBlocks[by * bw + bx] && blocksFullySolid(bx, by, rad) {
                    let px = bx * block + block / 2, py = by * block + block / 2
                    let dx = CGFloat(px) - tx, dy = CGFloat(py) - ty
                    let d = dx * dx + dy * dy
                    if d < bestD { bestD = d; best = (px, py) }
                }
            }
            if let b = best { sample = b; break }
        }
        guard let sp = sample else { return nil }

        // Hueco transparente dentro de la caja recortada: primero un bloque libre con vecindad limpia;
        // si no lo hay, cualquier píxel transparente con su entorno 3×3 despejado.
        var hole: (Int, Int)? = nil
        outer: for by in 0..<bh {
            for bx in 0..<bw where !subBlocks[by * bw + bx] && blocksFullyClear(bx, by, 1) {
                hole = (bx * block + block / 2, by * block + block / 2)
                break outer
            }
        }
        if hole == nil, cw >= 3, ch >= 3 {
            var found: (Int, Int)? = nil
            cells.withUnsafeBufferPointer { p in
                guard let base = p.baseAddress else { return }
                // Preferir un hueco algo alejado del borde del recorte (más cómodo para pruebas de cursor).
                for inset in [max(2, block * 2 / 3), 1] {
                    guard cw > inset * 2 + 2, ch > inset * 2 + 2 else { continue }
                    for y in inset..<(ch - inset) {
                        for x in inset..<(cw - inset) where base[y * cw + x] == 0 {
                            var clear = true
                            for dy in -1...1 {
                                for dx in -1...1 where base[(y + dy) * cw + (x + dx)] != 0 { clear = false; break }
                                if !clear { break }
                            }
                            if clear { found = (x, y); break }
                        }
                        if found != nil { break }
                    }
                    if found != nil { break }
                }
            }
            hole = found
        }

        return NebuHitMask(width: cw, height: ch, cells: cells,
                           sampleX: sp.0, sampleY: sp.1, holeX: hole?.0, holeY: hole?.1)
    }

    // MARK: Modo legacy (220×220)

    private static func fullAlphaBBox(_ frames: [CGImage], W: Int, H: Int) -> (Int, Int, Int, Int)? {
        var minX = W, minY = H, maxX = -1, maxY = -1
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        var buf = [UInt8](repeating: 0, count: W * H * 4)
        for img in frames {
            buf.withUnsafeMutableBytes { raw in
                guard let base = raw.baseAddress,
                      let ctx = CGContext(data: base, width: W, height: H, bitsPerComponent: 8,
                                          bytesPerRow: W * 4, space: cs, bitmapInfo: info) else { return }
                ctx.clear(CGRect(x: 0, y: 0, width: W, height: H))
                ctx.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H))
            }
            buf.withUnsafeBufferPointer { p in
                guard let base = p.baseAddress else { return }
                for y in 0..<H {
                    let row = y * W * 4
                    for x in 0..<W where base[row + x * 4 + 3] > alphaThreshold {
                        if x < minX { minX = x }; if x > maxX { maxX = x }
                        if y < minY { minY = y }; if y > maxY { maxY = y }
                    }
                }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        return (minX, minY, maxX, maxY)
    }

    private static func legacyMask(rawFrames: [CGImage], W: Int, H: Int, crop: CGRect, cw: Int, ch: Int) -> NebuHitMask? {
        var union = [UInt8](repeating: 0, count: W * H)
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        var buf = [UInt8](repeating: 0, count: W * H * 4)
        for img in rawFrames {
            buf.withUnsafeMutableBytes { raw in
                guard let base = raw.baseAddress,
                      let ctx = CGContext(data: base, width: W, height: H, bitsPerComponent: 8,
                                          bytesPerRow: W * 4, space: cs, bitmapInfo: info) else { return }
                ctx.clear(CGRect(x: 0, y: 0, width: W, height: H))
                ctx.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H))
            }
            buf.withUnsafeBufferPointer { p in
                guard let base = p.baseAddress else { return }
                for y in 0..<H {
                    let row = y * W * 4
                    for x in 0..<W where base[row + x * 4 + 3] > alphaThreshold {
                        union[y * W + x] = 1
                    }
                }
            }
        }
        let minX = Int(crop.minX), minY = Int(crop.minY)
        var cells = [UInt8](repeating: 0, count: cw * ch)
        let r = dilateRadius
        for y in 0..<H {
            for x in 0..<W where union[y * W + x] != 0 {
                let lx = x - minX, ly = y - minY
                for dy in -r...r {
                    let ny = ly + dy
                    guard ny >= 0, ny < ch else { continue }
                    for dx in -r...r {
                        if dx * dx + dy * dy > r * r + 1 { continue }
                        let nx = lx + dx
                        guard nx >= 0, nx < cw else { continue }
                        cells[ny * cw + nx] = 1
                    }
                }
            }
        }
        func isFullySolid(_ x: Int, _ y: Int, _ rad: Int) -> Bool {
            let x0 = max(0, x - rad), x1 = min(cw - 1, x + rad)
            let y0 = max(0, y - rad), y1 = min(ch - 1, y + rad)
            for yy in y0...y1 {
                for xx in x0...x1 where cells[yy * cw + xx] == 0 { return false }
            }
            return true
        }
        var sample: (Int, Int)? = nil
        let tx = CGFloat(cw) / 2, ty = CGFloat(ch) * 0.58
        let radii = [min(3, max(0, cw / 4)), min(2, max(0, cw / 4)), min(1, max(0, cw / 4)), 0]
        for rad in radii {
            var bestD = CGFloat.greatestFiniteMagnitude
            var best: (Int, Int)? = nil
            for y in 0..<ch {
                for x in 0..<cw where cells[y * cw + x] != 0 {
                    let dx = CGFloat(x) - tx, dy = CGFloat(y) - ty
                    let d = dx * dx + dy * dy
                    if d < bestD, isFullySolid(x, y, rad) { bestD = d; best = (x, y) }
                }
            }
            if let b = best { sample = b; break }
        }
        guard let sp = sample else { return nil }
        var hole: (Int, Int)? = nil
        if cw >= 3, ch >= 3 {
            outer: for y in 1..<(ch - 1) {
                for x in 1..<(cw - 1) where cells[y * cw + x] == 0 {
                    if !isFullySolid(x, y, 1) { hole = (x, y); break outer }
                }
            }
        }
        return NebuHitMask(width: cw, height: ch, cells: cells,
                           sampleX: sp.0, sampleY: sp.1, holeX: hole?.0, holeY: hole?.1)
    }
}
