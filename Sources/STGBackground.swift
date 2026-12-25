import UIKit

/// Las 7 paletas de la tira LED STG (4 paradas de color cada una).
enum STGPalette: String, CaseIterable {
    case fire = "FIRE", ice = "ICE", uv = "UV", ocean = "OCEAN", toxic = "TOXIC", sunset = "SUNSET", stage = "STAGE"

    var stops: [[CGFloat]] {
        switch self {
        case .fire: return [[0, 0, 0], [120, 0, 0], [255, 80, 0], [255, 220, 70]]
        case .ice: return [[0, 0, 28], [0, 45, 220], [0, 210, 255], [220, 250, 255]]
        case .uv: return [[18, 0, 70], [40, 0, 220], [130, 0, 255], [255, 70, 220]]
        case .ocean: return [[0, 8, 35], [0, 45, 180], [0, 180, 230], [0, 245, 210]]
        case .toxic: return [[0, 18, 0], [0, 150, 35], [120, 255, 0], [255, 235, 0]]
        case .sunset: return [[100, 0, 0], [255, 65, 0], [255, 0, 155], [150, 0, 255]]
        case .stage: return [[55, 60, 70], [170, 180, 195], [190, 235, 255], [255, 255, 255]]
        }
    }

    /// Color de la paleta para un valor entre 0 y 1.
    func color(_ value: CGFloat, alpha: CGFloat = 1) -> UIColor {
        let x = min(max(value, 0), 1) * 3
        let i = min(2, Int(x)), f = x - CGFloat(i)
        let a = stops[i], b = stops[i + 1]
        func mix(_ k: Int) -> CGFloat { (a[k] + (b[k] - a[k]) * f) / 255 }
        return UIColor(red: mix(0), green: mix(1), blue: mix(2), alpha: alpha)
    }
}

/// Las 8 animaciones de fondo (v2): formas libres en lugar de franjas de tira LED.
enum STGAnimation: String, CaseIterable {
    case aurora = "AURORA", nebula = "NEBULA", ondas = "ONDAS", cortina = "CORTINA"
    case orbitas = "ORBITAS", lava = "LAVA", prisma = "PRISMA", nucleo = "NUCLEO"

    var title: String {
        switch self {
        case .aurora: return "Aurora"
        case .nebula: return "Nebulosa"
        case .ondas: return "Ondas"
        case .cortina: return "Cortina"
        case .orbitas: return "Órbitas"
        case .lava: return "Lava"
        case .prisma: return "Prisma"
        case .nucleo: return "Núcleo"
        }
    }
}

/// Una forma del fondo en un cuadro de la animación.
private struct Sprite {
    enum Kind { case glow, dot, band, ring, plane, ray }
    var kind: Kind
    var center: CGPoint
    var size: CGSize
    var tone: CGFloat          // posición en la paleta (0…1)
    var tone2: CGFloat = 0
    var alpha: CGFloat = 1     // opacidad del color
    var opacity: CGFloat = 1   // opacidad de la capa
    var angle: CGFloat = 0     // radianes
    var skew: CGFloat = 0
    var offset: CGFloat = 0    // para rayos: distancia desde el centro
    var border: CGFloat = 0
}

/// Fondo animado a pantalla completa. Dibuja con capas nativas (degradados radiales y lineales), sin Metal,
/// para que también corra en iPhone 6 y iPad mini 2.
final class STGBackgroundView: UIView {
    private var pool: [CAGradientLayer] = []
    private let veil = CAGradientLayer()
    private let canvas = CALayer()
    private let cover = CALayer()           // imagen desenfocada (modo Portada)
    private var coverId: String?
    private var link: CADisplayLink?
    private let startTime = CACurrentMediaTime()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        cover.contentsGravity = .resizeAspectFill
        cover.masksToBounds = true
        layer.addSublayer(cover)
        layer.addSublayer(canvas)
        layer.addSublayer(veil)
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged), name: Settings.changed, object: nil)
        for n in [VideoLibrary.changed, WatchProgress.changed] { NotificationCenter.default.addObserver(self, selector: #selector(coverChanged), name: n, object: nil) }
        settingsChanged()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    deinit { link?.invalidate(); NotificationCenter.default.removeObserver(self) }

    /// En iPad, las pantallas dentro de la columna central no pintan su propio fondo:
    /// lo pone una sola vez la pantalla principal detrás de las tres columnas.
    private var embedded: Bool {
        var v = superview
        while let s = v { if s.accessibilityIdentifier == "embedded" { return true }; v = s.superview }
        return false
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { link?.invalidate(); link = nil } else { settingsChanged() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        canvas.frame = bounds
        veil.frame = bounds
        // Un poco más grande que la pantalla para que el movimiento no deje orillas.
        cover.bounds = bounds.insetBy(dx: -bounds.width * 0.12, dy: -bounds.height * 0.12)
        cover.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
        renderFrame()
    }

    @objc private func settingsChanged() {
        let s = Settings.shared, theme = Theme.current
        backgroundColor = theme.base
        let b = theme.base
        veil.colors = [b.withAlphaComponent(theme.dark ? 0.35 : 0.5).cgColor,
                       b.withAlphaComponent(theme.dark ? 0.10 : 0.2).cgColor,
                       b.withAlphaComponent(theme.dark ? 0.50 : 0.6).cgColor]
        let mode = s.backgroundMode
        if mode == .cover {
            veil.colors = [b.withAlphaComponent(theme.dark ? 0.55 : 0.6).cgColor,
                           b.withAlphaComponent(theme.dark ? 0.35 : 0.45).cgColor,
                           b.withAlphaComponent(theme.dark ? 0.75 : 0.75).cgColor]
        }
        veil.locations = [0, 0.45, 1]
        canvas.isHidden = mode != .animation
        cover.isHidden = mode != .cover
        if mode == .cover { coverChanged() }
        let hide = window != nil && embedded
        isHidden = hide
        let moving = mode == .animation || (mode == .cover && !s.lite)
        let animate = moving && window != nil && !hide
        if animate && link == nil {
            let l = CADisplayLink(target: self, selector: #selector(tick))
            l.add(to: .main, forMode: .common)
            link = l
        } else if !animate {
            link?.invalidate(); link = nil
        }
        link?.preferredFramesPerSecond = s.lite ? 20 : 30
        renderFrame()
    }

    @objc private func tick() { renderFrame() }

    /// Portada: el video más reciente que viste (o el último agregado), reducido y desenfocado.
    @objc private func coverChanged() {
        guard Settings.shared.backgroundMode == .cover else { return }
        let all = VideoLibrary.shared.videos
        let seen = all.filter { WatchProgress.shared.updated($0.id) > 0 }.max { WatchProgress.shared.updated($0.id) < WatchProgress.shared.updated($1.id) }
        guard let v = seen ?? all.first else { coverId = nil; setCover(nil); return }
        guard v.id != coverId else { return }
        coverId = v.id
        Thumbnails.shared.image(for: v) { [weak self] img in
            DispatchQueue.global(qos: .userInitiated).async {
                let blurred = img.flatMap { STGBackgroundView.blur($0) }
                DispatchQueue.main.async { if let self = self, self.coverId == v.id { self.setCover(blurred) } }
            }
        }
    }

    private func setCover(_ img: CGImage?) {
        let fade = CATransition()
        fade.type = .fade
        fade.duration = 0.8
        cover.add(fade, forKey: "fade")
        cover.contents = img
        // Sin portada, el fondo queda con el color del tema.
    }

    private static let blurContext = CIContext(options: [.workingColorSpace: NSNull()])

    static func blur(_ img: UIImage) -> CGImage? {
        let side: CGFloat = 96
        let r = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        let small = r.image { _ in img.draw(in: CGRect(x: 0, y: 0, width: side, height: side)) }
        guard let ci = CIImage(image: small) else { return nil }
        let clamped = ci.clampedToExtent()
        guard let f = CIFilter(name: "CIGaussianBlur", parameters: [kCIInputImageKey: clamped, kCIInputRadiusKey: 7]),
              let out = f.outputImage?.cropped(to: ci.extent) else { return nil }
        // Se aviva un poco el color para que no se vea lavado.
        let vivid = out.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.35])
        return blurContext.createCGImage(vivid, from: ci.extent)
    }

    private func renderFrame() {
        guard bounds.width > 0 else { return }
        let s = Settings.shared, theme = Theme.current
        if s.backgroundMode == .cover { renderCover(); return }
        if s.backgroundMode == .none { return }
        let sprites = STGBackgroundView.sprites(s.animation, t: (CACurrentMediaTime() - startTime) * 1000, lite: s.lite, size: bounds.size)
        let strength: CGFloat = 0.7 * (theme.dark ? 1 : 0.7)

        CATransaction.begin(); CATransaction.setDisableActions(true)
        while pool.count < sprites.count {
            let g = CAGradientLayer()
            canvas.addSublayer(g)
            pool.append(g)
        }
        for (i, g) in pool.enumerated() {
            guard i < sprites.count else { g.isHidden = true; continue }
            g.isHidden = false
            apply(sprites[i], to: g, palette: s.palette, strength: strength)
        }
        CATransaction.commit()
    }

    /// Portada: deriva lenta (quieta en modo ligero).
    private func renderCover() {
        let t = CACurrentMediaTime() - startTime
        let drift = CGFloat(Settings.shared.lite ? 0 : 1)
        let dx = CGFloat(sin(t / 11)) * bounds.width * 0.05 * drift
        let dy = CGFloat(cos(t / 13)) * bounds.height * 0.04 * drift
        CATransaction.begin(); CATransaction.setDisableActions(true)
        cover.setAffineTransform(CGAffineTransform(translationX: dx, y: dy).rotated(by: CGFloat(sin(t / 17)) * 0.03 * drift))
        cover.opacity = 0.75
        CATransaction.commit()
    }

    private func apply(_ sp: Sprite, to g: CAGradientLayer, palette: STGPalette, strength: CGFloat) {
        let c = palette.color(sp.tone, alpha: sp.alpha)
        let clear = palette.color(sp.tone, alpha: 0)
        g.transform = CATransform3DIdentity
        g.anchorPoint = sp.kind == .ray ? CGPoint(x: 0.5, y: 1) : CGPoint(x: 0.5, y: 0.5)
        g.bounds = CGRect(origin: .zero, size: sp.size)
        g.position = sp.center
        g.opacity = Float(min(max(sp.opacity * strength, 0), 1))
        g.borderWidth = 0
        g.cornerRadius = 0
        g.locations = nil
        switch sp.kind {
        case .glow:
            g.type = .radial
            g.colors = [c.cgColor, clear.cgColor]
            g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 1, y: 1)
        case .dot:
            g.type = .radial
            g.colors = [c.cgColor, clear.cgColor]
            g.locations = [0, 0.7]
            g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 1, y: 1)
        case .band:
            g.type = .radial
            g.colors = [palette.color(0.95, alpha: 0.9).cgColor, c.cgColor, clear.cgColor]
            g.locations = [0, 0.45, 1]
            g.startPoint = CGPoint(x: 0.5, y: 0.55); g.endPoint = CGPoint(x: 1, y: 1)
        case .ring:
            g.type = .axial
            g.colors = [UIColor.clear.cgColor, UIColor.clear.cgColor]
            g.borderWidth = sp.border
            g.borderColor = c.cgColor
            g.cornerRadius = sp.size.width / 2
        case .plane:
            g.type = .axial
            g.colors = [clear.cgColor, palette.color(sp.tone2, alpha: sp.alpha).cgColor]
            g.startPoint = CGPoint(x: 0, y: 0); g.endPoint = CGPoint(x: 1, y: 1)
            g.cornerRadius = sp.size.width * 0.16
        case .ray:
            g.type = .axial
            g.colors = [palette.color(0.95).cgColor, palette.color(0.5, alpha: 0.2).cgColor]
            g.startPoint = CGPoint(x: 0.5, y: 0); g.endPoint = CGPoint(x: 0.5, y: 1)
            g.cornerRadius = sp.size.width / 2
        }
        var tr = CATransform3DMakeRotation(sp.angle, 0, 0, 1)
        if sp.skew != 0 {
            var k = CATransform3DIdentity
            k.m21 = tan(sp.skew)
            tr = CATransform3DConcat(k, tr)
        }
        if sp.kind == .ray { tr = CATransform3DTranslate(tr, 0, -sp.offset, 0) }
        g.transform = tr
    }

    // MARK: - Las 8 animaciones

    private static func sprites(_ anim: STGAnimation, t: Double, lite: Bool, size: CGSize) -> [Sprite] {
        let W = size.width / 100, H = size.height / 100
        func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * W, y: y * H) }
        func sq(_ s: CGFloat) -> CGSize { CGSize(width: s * W, height: s * W) }
        func S(_ x: Double) -> CGFloat { CGFloat(sin(x)) }
        func C(_ x: Double) -> CGFloat { CGFloat(cos(x)) }
        func fr(_ x: Double) -> Double { x - floor(x) }
        func rnd(_ n: Double) -> Double { fr(sin(n * 91.345 + 7.13) * 43758.5453) }
        var out: [Sprite] = []

        switch anim {
        case .aurora:
            for k in 0..<5 {
                let d = Double(k)
                let s = (95 + 25 * S(t / 3100 + d * 1.7))
                out.append(Sprite(kind: .glow, center: P(50 + 38 * S(t / (5200 + d * 900) + d * 1.3), 50 + 36 * S(t / (6100 + d * 700) + d * 2.1)),
                                  size: sq(s), tone: 0.35 + 0.16 * CGFloat(k), alpha: 0.95))
            }
        case .nebula:
            out.append(Sprite(kind: .glow, center: P(30, 35), size: sq(120), tone: 0.35, alpha: 0.6))
            out.append(Sprite(kind: .glow, center: P(75, 75), size: sq(110), tone: 0.55, alpha: 0.5))
            for j in 0..<(lite ? 22 : 40) {
                let d = Double(j)
                let sp = 0.000035 + 0.00007 * rnd(d + 3)
                let y = 112 - CGFloat(fr(rnd(d) + t * sp)) * 124
                let s = CGFloat(1 + 2.6 * rnd(d + 7))
                out.append(Sprite(kind: .dot, center: P(CGFloat(rnd(d + 11)) * 100 + 3 * S(t / 1700 + d), y), size: sq(s),
                                  tone: CGFloat(0.75 + 0.25 * rnd(d + 5)), opacity: 0.35 + 0.65 * abs(S(t / 650 + d * 1.9))))
            }
        case .ondas:
            out.append(Sprite(kind: .glow, center: P(50, 60), size: sq(70), tone: 0.45, alpha: 0.8))
            let period: Double = 1400
            for k in 0..<6 {
                let age = CGFloat(fr(t / (period * 6) + Double(k) / 6))
                out.append(Sprite(kind: .ring, center: P(50, 60), size: sq(8 + age * 200), tone: 0.55 + 0.45 * (1 - age),
                                  opacity: pow(1 - age, 1.4), border: 1.5 + 3 * (1 - age)))
            }
        case .cortina:
            for k in 0..<5 {
                let d = Double(k)
                out.append(Sprite(kind: .band, center: P(10 + 20 * CGFloat(k) + 12 * S(t / 2300 + d * 1.4), 48 + 6 * S(t / 2900 + d)),
                                  size: CGSize(width: 30 * W, height: 135 * H), tone: 0.45 + 0.12 * CGFloat(k), alpha: 0.8,
                                  opacity: 0.55 + 0.35 * S(t / 1300 + d * 2), angle: 0.21 * S(t / 3100 + d), skew: 0.28 * S(t / 1900 + d * 0.7)))
            }
        case .orbitas:
            out.append(Sprite(kind: .glow, center: P(50, 50), size: sq(60), tone: 0.5, alpha: 0.85))
            for k in 0..<6 {
                let d = Double(k), dir: Double = k % 2 == 1 ? 1 : -1
                let rx = 16 + 7 * CGFloat(k), ry = rx * 1.25
                for g in 0..<(lite ? 3 : 5) {
                    let a = dir * t / (2000 + 450 * d) + d * 1.1 - dir * Double(g) * 0.11
                    let s = (5.5 - CGFloat(g) * 0.9)
                    out.append(Sprite(kind: .dot, center: CGPoint(x: (50 + rx * C(a)) * W, y: 50 * H + ry * S(a) * W), size: sq(s),
                                      tone: 1, opacity: 1 - CGFloat(g) * 0.2))
                }
            }
        case .lava:
            out.append(Sprite(kind: .glow, center: P(50, 108), size: CGSize(width: 150 * W, height: 80 * W), tone: 0.6, alpha: 0.9))
            for k in 0..<7 {
                let d = Double(k)
                let s = CGFloat(32 + 16 * rnd(d))
                let y = 118 - CGFloat(fr(t / (16000 + d * 2300) + rnd(d + 9))) * 136
                out.append(Sprite(kind: .glow, center: P(12 + CGFloat(k) * 12.5 + 9 * S(t / 2700 + d), y),
                                  size: CGSize(width: s * W, height: s * W * (1 + 0.15 * S(t / 900 + d))), tone: 0.45 + 0.08 * CGFloat(k), alpha: 0.95))
            }
        case .prisma:
            for k in 0..<6 {
                let d = Double(k), dir: Double = k % 2 == 1 ? 1 : -1
                let sc = (0.45 + 0.13 * CGFloat(k))
                out.append(Sprite(kind: .plane, center: P(50, 50), size: sq(75 * sc), tone: 0.35 + 0.1 * CGFloat(k), tone2: 0.55 + 0.08 * CGFloat(k),
                                  alpha: 0.6, angle: CGFloat((dir * t / (60 + 18 * d) + d * 30) * .pi / 180)))
            }
        case .nucleo:
            out.append(Sprite(kind: .glow, center: P(50, 50), size: sq(130), tone: 0.35, alpha: 0.5))
            out.append(Sprite(kind: .glow, center: P(50, 50), size: sq(55), tone: 0.7, alpha: 0.95))
            let rays = lite ? 20 : 32
            for k in 0..<rays {
                let d = Double(k)
                let sp = 0.5 + 0.5 * S(t / 170 + d * 0.9) * S(t / 530 + d * 0.4)
                let L = 8 + 24 * sp
                out.append(Sprite(kind: .ray, center: P(50, 50), size: CGSize(width: 1.6 * W, height: L * W), tone: 0.9,
                                  angle: CGFloat((d * 360 / Double(rays) + t / 120) * .pi / 180), offset: 15 * W))
            }
        }
        return out
    }
}

/// Contenedor cuyas pantallas internas no dibujan fondo propio (iPad).
class EmbeddedContentView: UIView {}
