import UIKit
import AVFoundation
import AVKit
import MediaPlayer
import AudioToolbox

// MARK: - Rueda tipo iPod

/// Rueda táctil: girar el dedo avanza o regresa; los cuatro puntos y el centro son botones.
final class ClickWheelView: UIView {
    enum Zone { case menu, previous, next, playPause, center }
    var onRotate: ((_ notches: Int, _ degreesPerSecond: Double) -> Void)?
    var onRotateEnd: (() -> Void)?
    var onTap: ((Zone) -> Void)?

    private let ring = GlassView(cornerRadius: 10)
    let centerButton = UIView()
    let centerTop = UILabel(), centerBottom = UILabel()
    private let menuLabel = UILabel()
    private let prevIcon = UIImageView(image: Icons.previousChapter(26))
    private let nextIcon = UIImageView(image: Icons.nextChapter(26))
    private let playIcon = UIImageView(image: Icons.playPause(26))
    private var lastAngle: CGFloat = 0
    private var accumulated: CGFloat = 0
    private var rotating = false
    private var startZone: Zone?
    private var lastTime: CFTimeInterval = 0
    private let haptic = UISelectionFeedbackGenerator()
    private let notch: CGFloat = 15 * .pi / 180

    override init(frame: CGRect) {
        super.init(frame: frame)
        ring.isUserInteractionEnabled = false
        addSubview(ring)
        menuLabel.text = "CAPÍTULOS"
        menuLabel.font = Fonts.body(13, .bold)
        menuLabel.textAlignment = .center
        for v in [menuLabel, prevIcon, nextIcon, playIcon] as [UIView] { v.isUserInteractionEnabled = false; addSubview(v) }
        for i in [prevIcon, nextIcon, playIcon] { i.contentMode = .center }
        centerButton.isUserInteractionEnabled = false
        centerButton.layer.borderWidth = 1 / UIScreen.main.scale
        centerButton.layer.shadowOpacity = 0.35; centerButton.layer.shadowRadius = 10; centerButton.layer.shadowOffset = CGSize(width: 0, height: 4)
        centerTop.font = UIFont.systemFont(ofSize: 20, weight: .bold)
        centerTop.textColor = Theme.accent
        centerTop.textAlignment = .center
        centerTop.adjustsFontSizeToFitWidth = true
        centerBottom.font = Fonts.body(11)
        centerBottom.textAlignment = .center
        centerButton.addSubview(centerTop); centerButton.addSubview(centerBottom)
        addSubview(centerButton)
        applyTheme()
    }
    required init?(coder: NSCoder) { fatalError() }

    func applyTheme() {
        let t = Theme.current
        menuLabel.textColor = t.fg
        for i in [prevIcon, nextIcon, playIcon] { i.tintColor = t.fg }
        centerButton.backgroundColor = t.base
        centerButton.layer.borderColor = t.line.cgColor
        centerBottom.textColor = t.fg3
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let s = min(bounds.width, bounds.height)
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        ring.frame = CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s)
        ring.cornerRadius = s / 2
        let inner = s * 0.385
        centerButton.frame = CGRect(x: c.x - inner / 2, y: c.y - inner / 2, width: inner, height: inner)
        centerButton.layer.cornerRadius = inner / 2
        centerTop.frame = CGRect(x: 8, y: inner / 2 - 22, width: inner - 16, height: 26)
        centerBottom.frame = CGRect(x: 8, y: inner / 2 + 6, width: inner - 16, height: 16)
        let r = s * 0.36
        menuLabel.frame = CGRect(x: c.x - 60, y: c.y - r - 12, width: 120, height: 24)
        prevIcon.frame = CGRect(x: c.x - r - 20, y: c.y - 20, width: 40, height: 40)
        nextIcon.frame = CGRect(x: c.x + r - 20, y: c.y - 20, width: 40, height: 40)
        playIcon.frame = CGRect(x: c.x - 20, y: c.y + r - 20, width: 40, height: 40)
    }

    private func polar(_ p: CGPoint) -> (r: CGFloat, a: CGFloat) {
        let dx = p.x - bounds.midX, dy = p.y - bounds.midY
        return (sqrt(dx * dx + dy * dy), atan2(dy, dx))
    }

    private func zone(_ p: CGPoint) -> Zone? {
        let s = min(bounds.width, bounds.height)
        let (r, a) = polar(p)
        if r > s / 2 + 10 { return nil }
        if r < s * 0.385 / 2 { return .center }
        let deg = a * 180 / .pi   // 0 = derecha, 90 = abajo
        if deg > -135 && deg < -45 { return .menu }
        if deg >= -45 && deg <= 45 { return .next }
        if deg > 45 && deg < 135 { return .playPause }
        return .previous
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let p = touches.first?.location(in: self) else { return }
        startZone = zone(p)
        lastAngle = polar(p).a
        accumulated = 0
        rotating = false
        lastTime = CACurrentMediaTime()
        haptic.prepare()
        if startZone == .center { pressCenter(true) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let p = touches.first?.location(in: self), startZone != .center, startZone != nil else { return }
        let a = polar(p).a
        var d = a - lastAngle
        if d > .pi { d -= 2 * .pi }
        if d < -.pi { d += 2 * .pi }
        lastAngle = a
        accumulated += d
        if !rotating && abs(accumulated) > notch * 0.6 { rotating = true }
        guard rotating else { return }
        let n = Int(accumulated / notch)
        if n != 0 {
            let now = CACurrentMediaTime()
            let dt = max(now - lastTime, 0.001)
            lastTime = now
            let speed = Double(abs(CGFloat(n) * notch) * 180 / .pi) / dt
            accumulated -= CGFloat(n) * notch
            haptic.selectionChanged()
            if Settings.shared.wheelClick { AudioServicesPlaySystemSound(1104) }
            onRotate?(n, speed)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if startZone == .center { pressCenter(false) }
        if rotating { onRotateEnd?() }
        else if let z = startZone, let p = touches.first?.location(in: self), zone(p) == z {
            if Settings.shared.wheelClick { AudioServicesPlaySystemSound(1104) }
            onTap?(z)
        }
        rotating = false
        startZone = nil
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if startZone == .center { pressCenter(false) }
        if rotating { onRotateEnd?() }
        rotating = false; startZone = nil
    }

    private func pressCenter(_ down: Bool) {
        UIView.animate(withDuration: 0.12) { self.centerButton.transform = down ? CGAffineTransform(scaleX: 0.94, y: 0.94) : .identity }
    }
}

// MARK: - Control de AirPlay

/// Mientras el video se ve en la tele, el teléfono se vuelve un control con rueda de iPod.
final class AirPlayRemoteViewController: UIViewController {
    private let pb = Playback.shared
    private let background = STGBackgroundView()
    private let closeButton = roundButton(Icons.chevronDown, size: 44)
    private let routePill = UILabel()
    private let routePicker = AVRoutePickerView()
    private let poster = ThumbView(radius: 14)
    private let titleLabel = UILabel(), chapterLabel = UILabel()
    private let elapsed = UILabel(), total = UILabel()
    private let progressBack = UIView(), progressFill = UIView()
    private let wheel = ClickWheelView()
    private let hint = UILabel()
    private let volume = MPVolumeView()
    private let subsButton = PillButton(title: "Subtítulos", height: 44)
    private let stopButton = PillButton(title: "Dejar de enviar", height: 44)
    private var scrubTarget: Double?
    private var scrubReset: Timer?

    override var preferredStatusBarStyle: UIStatusBarStyle { Theme.current.statusBar }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait
    }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { .portrait }

    init() {
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        background.frame = view.bounds
        background.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(background)
        closeButton.useFrames()
        closeButton.addAction { [weak self] in self?.dismiss(animated: true) }
        routePill.font = Fonts.body(13, .bold)
        routePill.textColor = UIColor(hex: 0x0B0B0D)
        routePill.backgroundColor = Theme.accent
        routePill.textAlignment = .center
        routePill.layer.cornerRadius = 17
        routePill.clipsToBounds = true
        routePicker.activeTintColor = Theme.accent
        if #available(iOS 13.0, *) { routePicker.prioritizesVideoDevices = true } // que salgan primero Apple TV y teles
        titleLabel.font = Fonts.title(22)
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2
        chapterLabel.font = Fonts.body(13)
        chapterLabel.textAlignment = .center
        for l in [elapsed, total] { l.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium) }
        total.textAlignment = .right
        progressBack.layer.cornerRadius = 2
        progressFill.layer.cornerRadius = 2
        progressFill.backgroundColor = Theme.accent
        hint.text = "Gira el dedo sobre la rueda: rápido para saltar, lento para ir cuadro por cuadro."
        hint.font = Fonts.body(12)
        hint.numberOfLines = 0
        hint.textAlignment = .center
        volume.showsRouteButton = false
        subsButton.useFrames(); stopButton.useFrames()
        subsButton.addAction { [weak self] in self?.showTracks() }
        stopButton.addAction { [weak self] in
            self?.pb.stopExternal()
            self?.dismiss(animated: true)
        }
        wheel.onRotate = { [weak self] n, speed in self?.rotate(n, speed) }
        wheel.onRotateEnd = { [weak self] in self?.rotateEnded() }
        wheel.onTap = { [weak self] z in self?.tap(z) }
        for v in [closeButton, routePill, routePicker, poster, titleLabel, chapterLabel, elapsed, total, progressBack, progressFill, wheel, hint, volume, subsButton, stopButton] as [UIView] {
            view.addSubview(v)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: Playback.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: Playback.tick, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(routeChanged), name: Playback.routeChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme), name: Settings.changed, object: nil)
        applyTheme()
        refresh()
    }

    deinit { NotificationCenter.default.removeObserver(self); scrubReset?.invalidate() }

    @objc private func applyTheme() {
        let t = Theme.current
        titleLabel.textColor = t.fg
        chapterLabel.textColor = t.fg2
        elapsed.textColor = t.fg3; total.textColor = t.fg3
        hint.textColor = t.fg2
        progressBack.backgroundColor = t.track
        routePicker.tintColor = t.fg
        volume.tintColor = t.fg
        closeButton.backgroundColor = t.glass2; closeButton.tintColor = t.fg
        wheel.applyTheme()
        setNeedsStatusBarAppearanceUpdate()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds, safe = view.safeAreaInsets
        let w = min(b.width - 40, 420)
        let x0 = b.midX - w / 2
        var y = safe.top + 8
        closeButton.frame = CGRect(x: x0, y: y, width: 44, height: 44)
        routePicker.frame = CGRect(x: x0 + w - 44, y: y, width: 44, height: 44)
        let pw = min(routePill.intrinsicContentSize.width + 28, w - 110)
        routePill.frame = CGRect(x: b.midX - pw / 2, y: y + 5, width: pw, height: 34)
        y += 56
        // Todo lo de abajo se acomoda según el alto disponible (iPhone 6 hasta iPad).
        let bottomBlock: CGFloat = 44 + 14 + 30 + 12
        let avail = b.height - y - safe.bottom - 12 - bottomBlock
        let wheelSize = min(w * 0.78, max(avail * 0.52, 200), 340)
        let posterH = max(min(avail - wheelSize - 150, w * 9 / 16 * 0.85), 0)
        let posterW = posterH * 16 / 9
        poster.isHidden = posterH < 60
        poster.frame = CGRect(x: b.midX - posterW / 2, y: y, width: posterW, height: posterH)
        if !poster.isHidden { y += posterH + 12 }
        titleLabel.frame = CGRect(x: x0, y: y, width: w, height: 56)
        let th = titleLabel.sizeThatFits(CGSize(width: w, height: 60)).height
        titleLabel.frame.size.height = min(th, 56)
        y += titleLabel.frame.height + 2
        chapterLabel.frame = CGRect(x: x0, y: y, width: w, height: 18)
        y += 26
        elapsed.frame = CGRect(x: x0, y: y, width: 64, height: 16)
        total.frame = CGRect(x: x0 + w - 64, y: y, width: 64, height: 16)
        progressBack.frame = CGRect(x: x0 + 70, y: y + 6, width: w - 140, height: 4)
        layoutProgress()
        y += 26
        let wheelArea = b.height - safe.bottom - 12 - bottomBlock - y
        let ws = min(wheelSize, wheelArea - 40)
        wheel.frame = CGRect(x: b.midX - ws / 2, y: y + (wheelArea - 40 - ws) / 2, width: ws, height: ws)
        hint.frame = CGRect(x: x0, y: wheel.frame.maxY + 6, width: w, height: 32)
        let by = b.height - safe.bottom - 12 - 44
        volume.frame = CGRect(x: x0 + 8, y: by - 14 - 30, width: w - 16, height: 30)
        let half = (w - 10) / 2
        subsButton.frame = CGRect(x: x0, y: by, width: half, height: 44)
        stopButton.frame = CGRect(x: x0 + half + 10, y: by, width: half, height: 44)
    }

    private func layoutProgress() {
        let t = scrubTarget ?? pb.currentTime
        let f = pb.duration > 0 ? CGFloat(min(max(t / pb.duration, 0), 1)) : 0
        progressFill.frame = CGRect(x: progressBack.frame.minX, y: progressBack.frame.minY, width: progressBack.frame.width * f, height: 4)
    }

    @objc private func refresh() {
        guard let v = pb.video else { return }
        if titleLabel.text != v.title { titleLabel.text = v.title; poster.show(v); view.setNeedsLayout() }
        let t = scrubTarget ?? pb.currentTime
        elapsed.text = formatTime(t)
        total.text = formatTime(pb.duration)
        if !pb.chapters.isEmpty {
            let i = Chapters.index(of: t, in: pb.chapters)
            chapterLabel.text = "\(pb.realChapters ? "Capítulo" : "Parte") \(i + 1) · \(pb.chapters[i].title)"
        }
        if scrubTarget == nil {
            wheel.centerTop.text = pb.isPlaying ? "× 1" : "Pausa"
            wheel.centerBottom.text = pb.isExternal ? "en la tele" : "en este equipo"
        }
        let name = routeName()
        if routePill.text != name { routePill.text = name; view.setNeedsLayout() }
        layoutProgress()
    }

    private func routeName() -> String {
        let out = AVAudioSession.sharedInstance().currentRoute.outputs
        if let a = out.first(where: { $0.portType == .airPlay }) { return "En " + a.portName }
        return pb.isExternal ? "En la tele" : "Elige una tele arriba a la derecha"
    }

    @objc private func routeChanged() {
        refresh()
        // Si el video regresó al teléfono, la rueda ya no hace falta.
        if !pb.isExternal && presentingViewController is PlayerViewController {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { if !self.pb.isExternal { self.dismiss(animated: true) } }
        }
    }

    // Girar: lento = cuadro por cuadro, rápido = saltos grandes.
    private func rotate(_ n: Int, _ speed: Double) {
        guard pb.duration > 0 else { return }
        let step: Double
        let label: String
        switch speed {
        case ..<150: step = 1.0 / 24; label = "cuadro"
        case ..<350: step = 2; label = "lento"
        case ..<800: step = 10; label = "rápido"
        default: step = 30; label = "muy rápido"
        }
        let base = scrubTarget ?? pb.currentTime
        let target = min(max(base + Double(n) * step, 0), pb.duration)
        scrubTarget = target
        if step < 0.1, !pb.isExternal, !pb.isPlaying, let item = pb.player.currentItem, item.canStepForward {
            item.step(byCount: n)
        } else {
            pb.seek(target, precise: step < 1)
        }
        let diff = target - (pb.currentTime)
        wheel.centerTop.text = step < 0.1 ? (n > 0 ? "+\(n) cuadro" : "\(n) cuadro") : (diff >= 0 ? "+" : "−") + formatTime(abs(diff))
        wheel.centerBottom.text = label
        refresh()
        scrubReset?.invalidate()
    }

    private func rotateEnded() {
        if let t = scrubTarget { pb.seek(t, precise: true) }
        scrubReset?.invalidate()
        scrubReset = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in
            self?.scrubTarget = nil
            self?.refresh()
        }
    }

    private func tap(_ z: ClickWheelView.Zone) {
        switch z {
        case .menu: showChapters()
        case .previous: pb.previousChapter()
        case .next: pb.nextChapter()
        case .playPause, .center: pb.togglePlay()
        }
        refresh()
    }

    private func showChapters() {
        guard !pb.chapters.isEmpty else { return }
        let a = UIAlertController(title: pb.realChapters ? "Capítulos" : "Partes", message: nil, preferredStyle: .actionSheet)
        let cur = pb.chapterIndex
        for (i, c) in pb.chapters.enumerated() {
            a.addAction(UIAlertAction(title: (i == cur ? "▶︎ " : "") + "\(i + 1). \(c.title) · \(formatTime(c.start))", style: .default) { [weak self] _ in self?.pb.goToChapter(i) })
        }
        a.addAction(UIAlertAction(title: "Cerrar", style: .cancel))
        a.popoverPresentationController?.sourceView = wheel
        a.popoverPresentationController?.sourceRect = CGRect(x: wheel.bounds.midX - 40, y: 0, width: 80, height: 50)
        present(a, animated: true)
    }

    private func showTracks() {
        let a = UIAlertController(title: "Subtítulos y audio", message: nil, preferredStyle: .actionSheet)
        if let s = pb.options(.legible) {
            a.addAction(UIAlertAction(title: (s.selected == nil ? "✓ " : "") + "Sin subtítulos", style: .default) { [weak self] _ in self?.pb.select(nil, in: s.group) })
            for o in s.group.options {
                a.addAction(UIAlertAction(title: (o == s.selected ? "✓ " : "") + o.displayName, style: .default) { [weak self] _ in self?.pb.select(o, in: s.group) })
            }
        }
        if let s = pb.options(.audible), s.group.options.count > 1 {
            for o in s.group.options {
                a.addAction(UIAlertAction(title: (o == s.selected ? "✓ " : "") + "Audio: " + o.displayName, style: .default) { [weak self] _ in self?.pb.select(o, in: s.group) })
            }
        }
        if a.actions.isEmpty { toast("Este video no trae subtítulos ni otros idiomas."); return }
        a.addAction(UIAlertAction(title: "Cerrar", style: .cancel))
        a.popoverPresentationController?.sourceView = subsButton
        a.popoverPresentationController?.sourceRect = subsButton.bounds
        present(a, animated: true)
    }
}
