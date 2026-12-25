import UIKit
import AVFoundation
import AVKit
import MediaPlayer
import CoreImage

// MARK: - Barra de avance con marcas de capítulo y avance fino tipo iPod

final class ScrubberView: UIControl {
    var duration: Double = 0 { didSet { setNeedsLayout() } }
    var value: Double = 0 { didSet { if !isScrubbing { setNeedsLayout() } } }
    var chapterStarts: [Double] = [] { didSet { rebuildTicks() } }
    private(set) var isScrubbing = false
    private(set) var scrubValue: Double = 0
    private(set) var speedName = ""
    private(set) var rate: Double = 1
    var onScrub: ((Double) -> Void)?
    var onScrubEnd: ((Double) -> Void)?

    private let track = CALayer(), fill = CALayer(), knob = CALayer()
    private var ticks: [CALayer] = []
    private var lastX: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        track.backgroundColor = UIColor(white: 1, alpha: 0.3).cgColor
        fill.backgroundColor = Theme.accent.cgColor
        knob.backgroundColor = UIColor.white.cgColor
        knob.shadowOpacity = 0.4; knob.shadowRadius = 3; knob.shadowOffset = .zero
        for l in [track, fill, knob] { layer.addSublayer(l) }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func rebuildTicks() {
        ticks.forEach { $0.removeFromSuperlayer() }
        ticks = chapterStarts.dropFirst().map { _ in
            let l = CALayer(); l.backgroundColor = UIColor(white: 0, alpha: 0.7).cgColor; layer.addSublayer(l); return l
        }
        knob.removeFromSuperlayer(); layer.addSublayer(knob)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let h: CGFloat = isScrubbing ? 6 : 4
        let y = bounds.midY - h / 2
        track.frame = CGRect(x: 0, y: y, width: bounds.width, height: h)
        track.cornerRadius = h / 2
        let v = isScrubbing ? scrubValue : value
        let x = duration > 0 ? bounds.width * CGFloat(min(max(v / duration, 0), 1)) : 0
        fill.frame = CGRect(x: 0, y: y, width: x, height: h)
        fill.cornerRadius = h / 2
        let k: CGFloat = isScrubbing ? 18 : 12
        knob.frame = CGRect(x: x - k / 2, y: bounds.midY - k / 2, width: k, height: k)
        knob.cornerRadius = k / 2
        for (i, l) in ticks.enumerated() where duration > 0 {
            let tx = bounds.width * CGFloat(chapterStarts[i + 1] / duration)
            l.frame = CGRect(x: tx - 1, y: y, width: 2, height: h)
        }
        CATransaction.commit()
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard duration > 0 else { return false }
        isScrubbing = true
        lastX = touch.location(in: self).x
        // Tocar directo en la barra salta a ese punto.
        scrubValue = duration * Double(min(max(lastX / bounds.width, 0), 1))
        updateSpeed(0)
        onScrub?(scrubValue)
        setNeedsLayout()
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let p = touch.location(in: self)
        let below = max(0, abs(p.y - bounds.midY) - 20)
        updateSpeed(below)
        let dx = p.x - lastX
        lastX = p.x
        scrubValue = min(max(scrubValue + Double(dx / bounds.width) * duration * rate, 0), duration)
        onScrub?(scrubValue)
        setNeedsLayout()
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        isScrubbing = false
        onScrubEnd?(scrubValue)
        value = scrubValue
        setNeedsLayout()
    }
    override func cancelTracking(with event: UIEvent?) { endTracking(nil, with: event) }

    /// Como el iPod: entre más alejas el dedo de la barra, más fino avanza.
    private func updateSpeed(_ distance: CGFloat) {
        switch distance {
        case ..<40: speedName = "Velocidad alta"; rate = 1
        case ..<90: speedName = "Velocidad media"; rate = 0.5
        case ..<140: speedName = "Un cuarto de velocidad"; rate = 0.25
        default: speedName = "Avance fino"; rate = 0.08
        }
    }
}

/// Vista que muestra el video.
final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

// MARK: - Reproductor

final class PlayerViewController: UIViewController, AVRoutePickerViewDelegate {
    private let pb = Playback.shared
    private let videoView = PlayerLayerView()
    private let leftGlow = CAGradientLayer(), rightGlow = CAGradientLayer()
    private let controls = UIView()
    private let topShade = CAGradientLayer(), bottomShade = CAGradientLayer()
    private let doneButton = UIButton(type: .system)
    private let scrubber = ScrubberView()
    private let elapsed = UILabel(), remaining = UILabel()
    private let fitButton = roundButton(Icons.fill, size: 40, dark: true)
    private let chapterLabel = UILabel()
    private let ambientLabel = UILabel()
    private let hud = UIView()
    private let hudBlur = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let chaptersButton = iconButton(Icons.chapters, size: 44)
    private let subsButton = iconButton(Icons.subtitles, size: 44)
    private let backButton = iconButton(Icons.skip(false), size: 48)
    private let playButton = iconButton(Icons.pause(30), size: 56)
    private let fwdButton = iconButton(Icons.skip(true), size: 48)
    private let volume = MPVolumeView()
    private let routePicker = AVRoutePickerView()
    private let shareButton = iconButton(Icons.share, size: 40)
    private let speedLabel = UILabel()
    private let filmstrip = UIStackView()
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)
    private let tvPanel = UIView()
    private var chapterOverlay: ChapterOverlayView?
    private var hideTimer: Timer?
    private var fill = false
    private var videoOutput: AVPlayerItemVideoOutput?
    private var ambientTimer: Timer?
    private let ciContext = CIContext(options: [.workingColorSpace: NSNull()])
    private var filmGen: AVAssetImageGenerator?
    private var filmCenter: Double = -1000
    private var autoOpenedRemote = false
    /// true mientras se elige la tele y se espera su respuesta.
    private var choosingRoute = false
    private var routeCheck = 0
    private var pip: AVPictureInPictureController?

    static func present(_ v: Video, from: Double?, on vc: UIViewController, animated: Bool = true, completion: (() -> Void)? = nil) {
        let p = PlayerViewController()
        p.modalPresentationStyle = .fullScreen
        vc.present(p, animated: animated, completion: completion)
        Playback.shared.open(v, from: from) { ok in
            if !ok {
                p.dismiss(animated: true) { vc.toast("No se pudo abrir el video. Revisa tu conexión o la cuenta de la nube.") }
            }
        }
    }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    /// El video se ve en la posición del equipo (vertical u horizontal), sin forzar nada.
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }
    override var shouldAutorotate: Bool { true }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation {
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        switch UIDevice.current.orientation {
        case .landscapeLeft: return .landscapeRight        // el equipo y la interfaz se nombran al revés
        case .landscapeRight: return .landscapeLeft
        case .portraitUpsideDown where pad: return .portraitUpsideDown
        default: return .portrait
        }
    }

    @objc private func deviceRotated() {
        if UIDevice.current.orientation.isValidInterfaceOrientation { refreshOrientations() }
    }

    private func refreshOrientations() {
        if #available(iOS 16.0, *) {
            setNeedsUpdateOfSupportedInterfaceOrientations()
        } else {
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        filmCenter = -1000
        coordinator.animate(alongsideTransition: { _ in
            self.view.setNeedsLayout(); self.view.layoutIfNeeded()
        }) { _ in
            self.layoutGlows(); self.sampleAmbient()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        for g in [leftGlow, rightGlow] { g.opacity = 0; view.layer.addSublayer(g) }
        leftGlow.startPoint = CGPoint(x: 1, y: 0.5); leftGlow.endPoint = CGPoint(x: 0, y: 0.5)
        rightGlow.startPoint = CGPoint(x: 0, y: 0.5); rightGlow.endPoint = CGPoint(x: 1, y: 0.5)
        videoView.playerLayer.player = pb.player
        videoView.playerLayer.videoGravity = .resizeAspect
        view.addSubview(videoView)
        // Imagen en imagen: al salir de la app el video sigue en una ventanita (iPad, y iPhone con iOS 14 o más nuevo).
        if AVPictureInPictureController.isPictureInPictureSupported() {
            pip = AVPictureInPictureController(playerLayer: videoView.playerLayer)
            if #available(iOS 14.2, *) { pip?.canStartPictureInPictureAutomaticallyFromInline = true }
        }
        buildTVPanel()
        buildControls()
        spinner.startAnimating()
        view.addSubview(spinner)

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        let dbl = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        dbl.numberOfTapsRequired = 2
        tap.require(toFail: dbl)
        videoView.addGestureRecognizer(tap)
        videoView.addGestureRecognizer(dbl)

        NotificationCenter.default.addObserver(self, selector: #selector(stateChanged(_:)), name: Playback.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(tick), name: Playback.tick, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(routeChanged), name: Playback.routeChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(audioRouteChanged), name: AVAudioSession.routeChangeNotification, object: nil)
        scheduleHide()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        NotificationCenter.default.addObserver(self, selector: #selector(deviceRotated), name: UIDevice.orientationDidChangeNotification, object: nil)
        refreshOrientations()
        startAmbient()
        routeChanged()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        NotificationCenter.default.removeObserver(self, name: UIDevice.orientationDidChangeNotification, object: nil)
        ambientTimer?.invalidate()
        hideTimer?.invalidate()
    }

    // MARK: Armado

    private func buildControls() {
        controls.frame = view.bounds
        controls.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(controls)
        topShade.colors = [UIColor(white: 0, alpha: 0.65).cgColor, UIColor.clear.cgColor]
        bottomShade.colors = [UIColor.clear.cgColor, UIColor(white: 0, alpha: 0.65).cgColor]
        controls.layer.addSublayer(topShade); controls.layer.addSublayer(bottomShade)

        doneButton.setTitle("Listo", for: .normal)
        doneButton.titleLabel?.font = Fonts.body(15, .semibold)
        doneButton.setTitleColor(.white, for: .normal)
        doneButton.backgroundColor = UIColor(white: 0, alpha: 0.4)
        doneButton.layer.cornerRadius = 18
        doneButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        doneButton.addAction { [weak self] in self?.close() }
        for l in [elapsed, remaining] { l.font = Fonts.body(12, .semibold); l.textColor = .white }
        elapsed.textAlignment = .right
        chapterLabel.font = Fonts.body(12)
        chapterLabel.textColor = UIColor(white: 1, alpha: 0.8)
        ambientLabel.text = "  Modo ambiente  "
        ambientLabel.font = Fonts.body(11, .semibold)
        ambientLabel.textColor = UIColor(white: 1, alpha: 0.8)
        ambientLabel.backgroundColor = UIColor(white: 0, alpha: 0.4)
        ambientLabel.layer.cornerRadius = 8
        ambientLabel.clipsToBounds = true
        ambientLabel.isHidden = true
        fitButton.addAction { [weak self] in self?.toggleFill() }
        scrubber.onScrub = { [weak self] v in self?.scrubbing(v) }
        scrubber.onScrubEnd = { [weak self] v in self?.scrubEnded(v) }
        for v in [doneButton, elapsed, scrubber, remaining, fitButton, chapterLabel, ambientLabel] as [UIView] { controls.addSubview(v) }

        speedLabel.font = Fonts.body(13, .semibold)
        speedLabel.textColor = .white
        speedLabel.textAlignment = .center
        speedLabel.backgroundColor = UIColor(white: 0, alpha: 0.55)
        speedLabel.layer.cornerRadius = 14
        speedLabel.clipsToBounds = true
        speedLabel.isHidden = true
        filmstrip.spacing = 3
        filmstrip.distribution = .fillEqually
        filmstrip.isHidden = true
        filmstrip.backgroundColor = UIColor(white: 0, alpha: 0.6)
        filmstrip.layoutMargins = UIEdgeInsets(top: 3, left: 3, bottom: 3, right: 3)
        filmstrip.isLayoutMarginsRelativeArrangement = true
        filmstrip.layer.cornerRadius = 8
        for _ in 0..<9 {
            let i = UIImageView()
            i.contentMode = .scaleAspectFill; i.clipsToBounds = true; i.layer.cornerRadius = 4
            i.backgroundColor = UIColor(white: 1, alpha: 0.1)
            filmstrip.addArrangedSubview(i)
        }
        controls.addSubview(filmstrip); controls.addSubview(speedLabel)

        hud.layer.cornerRadius = 22
        hud.clipsToBounds = true
        hud.layer.borderWidth = 1 / UIScreen.main.scale
        hud.layer.borderColor = UIColor(white: 1, alpha: 0.2).cgColor
        hudBlur.frame = hud.bounds
        hudBlur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        hud.addSubview(hudBlur)
        for b in [chaptersButton, subsButton, backButton, playButton, fwdButton, shareButton] { b.tintColor = .white; b.useFrames() }
        chaptersButton.addAction { [weak self] in self?.showChapters() }
        subsButton.addAction { [weak self] in self?.showTracks() }
        backButton.addAction { [weak self] in self?.pb.skip(-15); self?.scheduleHide() }
        fwdButton.addAction { [weak self] in self?.pb.skip(15); self?.scheduleHide() }
        playButton.addAction { [weak self] in self?.pb.togglePlay(); self?.scheduleHide() }
        shareButton.addAction { [weak self] in
            guard let self = self, let v = self.pb.video else { return }
            self.pb.player.pause()
            Share.send(v, from: self, anchor: self.shareButton)
        }
        volume.showsRouteButton = false
        volume.tintColor = .white
        routePicker.tintColor = .white
        if #available(iOS 13.0, *) { routePicker.prioritizesVideoDevices = true } // que salgan primero Apple TV y teles
        routePicker.activeTintColor = Theme.accent
        routePicker.delegate = self
        for v in [chaptersButton, subsButton, backButton, playButton, fwdButton, volume, routePicker, shareButton] as [UIView] { hud.addSubview(v) }
        controls.addSubview(hud)
    }

    private func buildTVPanel() {
        tvPanel.isHidden = true
        tvPanel.backgroundColor = .black
        let icon = UIImageView(image: Icons.airplay)
        icon.tintColor = Theme.accent
        icon.contentMode = .scaleAspectFit
        let t = UILabel()
        t.text = "Se está viendo en la tele"
        t.font = Fonts.title(22); t.textColor = .white; t.textAlignment = .center
        let b = UIButton(type: .system)
        b.setTitle("  Abrir la rueda  ", for: .normal)
        b.titleLabel?.font = Fonts.body(16, .semibold)
        b.setTitleColor(UIColor(hex: 0x0B0B0D), for: .normal)
        b.backgroundColor = Theme.accent
        b.layer.cornerRadius = 22
        b.heightAnchor.constraint(equalToConstant: 44).isActive = true
        b.addAction { [weak self] in self?.openRemote() }
        let s = UIStackView(arrangedSubviews: [icon, t, b])
        s.axis = .vertical; s.spacing = 14; s.alignment = .center
        s.translatesAutoresizingMaskIntoConstraints = false
        icon.heightAnchor.constraint(equalToConstant: 56).isActive = true
        icon.widthAnchor.constraint(equalToConstant: 56).isActive = true
        tvPanel.addSubview(s)
        NSLayoutConstraint.activate([s.centerXAnchor.constraint(equalTo: tvPanel.centerXAnchor), s.centerYAnchor.constraint(equalTo: tvPanel.centerYAnchor)])
        view.addSubview(tvPanel)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds, safe = view.safeAreaInsets
        videoView.frame = b
        tvPanel.frame = b
        spinner.center = CGPoint(x: b.midX, y: b.midY)
        topShade.frame = CGRect(x: 0, y: 0, width: b.width, height: 120)
        bottomShade.frame = CGRect(x: 0, y: b.height - 150, width: b.width, height: 150)
        let left = max(safe.left, 16), right = max(safe.right, 16)
        let top = max(safe.top, 14)
        doneButton.frame = CGRect(x: left, y: top, width: 70, height: 36)
        fitButton.useFrames()
        fitButton.frame = CGRect(x: b.width - right - 40, y: top - 2, width: 40, height: 40)
        let portrait = b.height > b.width
        let hudTop = b.height - max(safe.bottom, 12) - 64 - 4
        // En vertical la barra de tiempo baja arriba de los controles (arriba no cabe junto a Listo).
        let sx = portrait ? left + 58 : doneButton.frame.maxX + 12 + 58
        let sw = portrait ? b.width - left - right - 116 : fitButton.frame.minX - 12 - 58 - sx
        let sy = portrait ? hudTop - 44 : top
        elapsed.frame = CGRect(x: sx - 58, y: sy, width: 52, height: 36)
        scrubber.frame = CGRect(x: sx, y: sy, width: max(sw, 40), height: 36)
        remaining.frame = CGRect(x: scrubber.frame.maxX + 6, y: sy, width: 58, height: 36)
        chapterLabel.frame = portrait ? CGRect(x: sx, y: sy - 20, width: max(sw, 40), height: 18)
                                      : CGRect(x: sx, y: top + 36, width: max(sw, 40), height: 18)
        let al = ambientLabel.intrinsicContentSize
        ambientLabel.frame = CGRect(x: b.width - right - al.width, y: top + 44, width: al.width, height: 20)
        speedLabel.frame = CGRect(x: b.midX - 110, y: top + 62, width: 220, height: 28)
        let fw = min(b.width - left - right, 640)
        filmstrip.frame = CGRect(x: b.midX - fw / 2, y: speedLabel.frame.maxY + 8, width: fw, height: fw / 9 * 9 / 16 + 6)

        let hw = min(b.width - left - right, 600), hh: CGFloat = 64
        hud.frame = CGRect(x: b.midX - hw / 2, y: b.height - max(safe.bottom, 12) - hh - 4, width: hw, height: hh)
        let cy = hh / 2
        chaptersButton.frame = CGRect(x: 12, y: cy - 22, width: 44, height: 44)
        subsButton.frame = CGRect(x: 58, y: cy - 22, width: 44, height: 44)
        let mid = hw * 0.42
        playButton.frame = CGRect(x: mid - 28, y: cy - 28, width: 56, height: 56)
        backButton.frame = CGRect(x: playButton.frame.minX - 56, y: cy - 24, width: 48, height: 48)
        fwdButton.frame = CGRect(x: playButton.frame.maxX + 8, y: cy - 24, width: 48, height: 48)
        shareButton.frame = CGRect(x: hw - 12 - 40, y: cy - 20, width: 40, height: 40)
        routePicker.frame = CGRect(x: shareButton.frame.minX - 42, y: cy - 20, width: 40, height: 40)
        let vx = fwdButton.frame.maxX + 12
        volume.frame = CGRect(x: vx, y: cy - 12, width: max(routePicker.frame.minX - 8 - vx, 0), height: 24)
        volume.isHidden = volume.frame.width < 50
        if volume.isHidden {
            // iPhone en vertical: sin volumen (están los botones del equipo), los tres controles se reparten el hueco.
            let lo: CGFloat = 104, slot = (routePicker.frame.minX - lo) / 3, bw = min(48, slot), pw = min(56, slot)
            backButton.frame = CGRect(x: lo + (slot - bw) / 2, y: cy - 24, width: bw, height: 48)
            playButton.frame = CGRect(x: lo + slot + (slot - pw) / 2, y: cy - 28, width: pw, height: 56)
            fwdButton.frame = CGRect(x: lo + 2 * slot + (slot - bw) / 2, y: cy - 24, width: bw, height: 48)
        }
        chapterOverlay?.frame = b
        layoutGlows()
    }

    private func layoutGlows() {
        let r = videoView.playerLayer.videoRect
        let b = view.bounds
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if barsAreVertical {
            // Franjas arriba y abajo (video ancho en pantalla vertical).
            leftGlow.startPoint = CGPoint(x: 0.5, y: 1); leftGlow.endPoint = CGPoint(x: 0.5, y: 0)
            rightGlow.startPoint = CGPoint(x: 0.5, y: 0); rightGlow.endPoint = CGPoint(x: 0.5, y: 1)
            leftGlow.frame = CGRect(x: 0, y: 0, width: b.width, height: max(r.minY + 30, 0))
            rightGlow.frame = CGRect(x: 0, y: min(r.maxY - 30, b.height), width: b.width, height: max(b.height - r.maxY + 30, 0))
        } else {
            leftGlow.startPoint = CGPoint(x: 1, y: 0.5); leftGlow.endPoint = CGPoint(x: 0, y: 0.5)
            rightGlow.startPoint = CGPoint(x: 0, y: 0.5); rightGlow.endPoint = CGPoint(x: 1, y: 0.5)
            leftGlow.frame = CGRect(x: 0, y: 0, width: max(r.minX + 30, 0), height: b.height)
            rightGlow.frame = CGRect(x: min(r.maxX - 30, b.width), y: 0, width: max(b.width - r.maxX + 30, 0), height: b.height)
        }
        CATransaction.commit()
    }

    /// true cuando las barras negras quedan arriba y abajo en lugar de a los lados.
    private var barsAreVertical: Bool {
        let r = videoView.playerLayer.videoRect
        return r.width > 0 && r.minY > 24 && r.minX < 24
    }

    // MARK: Estado

    @objc private func stateChanged(_ n: Notification) {
        if let err = n.object as? Error {
            spinner.stopAnimating()
            let al = UIAlertController(title: "No se puede reproducir", message: err.localizedDescription, preferredStyle: .alert)
            al.addAction(UIAlertAction(title: "Cerrar", style: .default) { _ in self.close() })
            present(al, animated: true)
            return
        }
        if pb.player.currentItem?.status == .readyToPlay { spinner.stopAnimating() }
        playButton.setImage(pb.isPlaying ? Icons.pause(30) : Icons.play(30), for: .normal)
        scrubber.duration = pb.duration
        scrubber.chapterStarts = pb.chapters.map { $0.start }
        attachVideoOutput()
        tick()
        view.setNeedsLayout()
    }

    @objc private func tick() {
        let t = pb.currentTime
        if !scrubber.isScrubbing {
            scrubber.value = t
            elapsed.text = formatTime(t)
            remaining.text = "−" + formatTime(max(pb.duration - t, 0))
        }
        if !pb.chapters.isEmpty {
            let i = Chapters.index(of: scrubber.isScrubbing ? scrubber.scrubValue : t, in: pb.chapters)
            chapterLabel.text = pb.realChapters ? "Capítulo \(i + 1) · \(pb.chapters[i].title)" : pb.chapters[i].title
        }
        if pb.player.currentItem?.status == .readyToPlay, pb.player.timeControlStatus != .waitingToPlayAtSpecifiedRate { spinner.stopAnimating() }
        else if pb.player.timeControlStatus == .waitingToPlayAtSpecifiedRate { spinner.startAnimating() }
    }

    @objc private func routeChanged() {
        let ext = pb.isExternal
        if ext { detachVideoOutput() }
        tvPanel.isHidden = !ext
        // La capa de video se queda en pantalla (tapada por el panel): si se oculta, iOS puede cortar el AirPlay.
        if ext {
            setAmbient(nil, nil)
            // Al mandar a la tele, el teléfono se vuelve el control con rueda.
            if !autoOpenedRemote && presentedViewController == nil && view.window != nil {
                autoOpenedRemote = true
                openRemote()
            }
        } else {
            autoOpenedRemote = false
            if Settings.shared.ambient, !airPlayRouteActive { startAmbient() }
        }
    }

    private func openRemote() {
        let r = AirPlayRemoteViewController()
        present(r, animated: true)
    }

    func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
        pb.player.allowsExternalPlayback = true
        hideTimer?.invalidate()
        // Con la toma de cuadros del modo ambiente conectada, iOS manda solo el audio a la tele. Se suelta antes de
        // elegir y no se vuelve a conectar (ver attachVideoOutput) hasta saber que el video se quedó en el teléfono.
        choosingRoute = true
        detachVideoOutput()
        pb.prepareForAirPlay { [weak self] msg in self?.toast(msg) }
    }

    func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) {
        routeCheck += 1
        checkRoute(routeCheck, step: 0)
    }

    /// Después de elegir: la tele tarda varios segundos en responder. Se le da tiempo antes de reintentar,
    /// porque cambiar el video a media conexión la reinicia.
    private func checkRoute(_ id: Int, step: Int) {
        let waits: [Double] = [3, 5, 8]
        guard step < waits.count else { showAirPlayReport(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + waits[step]) { [weak self] in
            guard let self = self, self.routeCheck == id, self.view.window != nil || self.presentedViewController != nil else { return }
            if self.pb.isExternal { self.choosingRoute = false; return }
            if !self.airPlayRouteActive {
                // No se eligió tele (o se regresó al teléfono).
                if step >= 1 { self.choosingRoute = false; self.startAmbient() } else { self.checkRoute(id, step: step + 1) }
                return
            }
            // Hay conexión con la tele pero solo de audio: un reintento con el video en un archivo propio de la app.
            if step == 1 { self.detachVideoOutput(); self.pb.retryExternal { [weak self] msg in self?.toast(msg) } }
            self.checkRoute(id, step: step + 1)
        }
    }

    private func showAirPlayReport() {
        let outs = AVAudioSession.sharedInstance().currentRoute.outputs.map { "\($0.portType.rawValue)" }.joined(separator: ", ")
        let msg = "Ruta: \(outs)\nVideo en la tele: no\nArchivo: \(pb.diagnosis)\nCopia de Fotos: \(pb.copyState)\nVersión \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")"
        let a = UIAlertController(title: "AirPlay sin video", message: msg + "\n\nTómale captura y mándasela a Claude.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default))
        if presentedViewController == nil { present(a, animated: true) }
    }

    private var airPlayRouteActive: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
    }

    @objc private func audioRouteChanged() {
        DispatchQueue.main.async {
            if self.airPlayRouteActive || self.pb.isExternal { self.detachVideoOutput(); self.setAmbient(nil, nil) }
            else if Settings.shared.ambient { self.startAmbient() }
        }
    }

    private func detachVideoOutput() {
        ambientTimer?.invalidate()
        if let o = videoOutput, let item = pb.player.currentItem, item.outputs.contains(o) { item.remove(o) }
        videoOutput = nil
    }

    // MARK: Controles

    @objc private func tapped() {
        if chapterOverlay != nil { return }
        setControls(hidden: controls.alpha > 0.5)
    }

    @objc private func doubleTapped(_ g: UITapGestureRecognizer) {
        let x = g.location(in: view).x
        pb.skip(x < view.bounds.midX ? -15 : 15)
        toast(x < view.bounds.midX ? "−15 s" : "+15 s")
    }

    private func setControls(hidden: Bool) {
        UIView.animate(withDuration: 0.25) { self.controls.alpha = hidden ? 0 : 1 }
        if !hidden { scheduleHide() }
    }

    private func scheduleHide() {
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
            guard let self = self, self.pb.isPlaying, !self.scrubber.isScrubbing, self.chapterOverlay == nil else { return }
            self.setControls(hidden: true)
        }
    }

    private func toggleFill() {
        fill.toggle()
        videoView.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        fitButton.setImage(fill ? Icons.fit : Icons.fill, for: .normal)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.layoutGlows(); self.sampleAmbient() }
        scheduleHide()
    }

    private func close() {
        pb.stop()
        dismiss(animated: true)
    }

    // Avance fino con tira de cuadros
    private func scrubbing(_ v: Double) {
        hideTimer?.invalidate()
        speedLabel.isHidden = false
        speedLabel.text = scrubber.speedName + " · " + formatTime(v)
        elapsed.text = formatTime(v)
        remaining.text = "−" + formatTime(max(pb.duration - v, 0))
        pb.seek(v)
        filmstrip.isHidden = false
        let spacing = max(1, 20 * scrubber.rate)
        if abs(v - filmCenter) > spacing * 2 { loadFilmstrip(around: v, spacing: spacing) }
        tick()
    }

    private func scrubEnded(_ v: Double) {
        pb.seek(v, precise: true)
        speedLabel.isHidden = true
        filmstrip.isHidden = true
        filmCenter = -1000
        filmGen?.cancelAllCGImageGeneration()
        scheduleHide()
    }

    private func loadFilmstrip(around t: Double, spacing: Double) {
        guard let asset = pb.asset else { return }
        filmCenter = t
        filmGen?.cancelAllCGImageGeneration()
        let g = AVAssetImageGenerator(asset: asset)
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 200, height: 200)
        let tol = CMTime(seconds: max(spacing / 2, 0.5), preferredTimescale: 600)
        g.requestedTimeToleranceBefore = tol; g.requestedTimeToleranceAfter = tol
        filmGen = g
        let times = (0..<9).map { i -> NSValue in
            NSValue(time: CMTime(seconds: min(max(t + Double(i - 4) * spacing, 0), max(pb.duration - 1, 0)), preferredTimescale: 600))
        }
        let views = filmstrip.arrangedSubviews.compactMap { $0 as? UIImageView }
        for (i, iv) in views.enumerated() {
            iv.layer.borderWidth = i == 4 ? 2 : 0
            iv.layer.borderColor = Theme.accent.cgColor
        }
        g.generateCGImagesAsynchronously(forTimes: times) { req, img, _, res, _ in
            guard res == .succeeded, let img = img, let i = times.firstIndex(where: { CMTimeCompare($0.timeValue, req) == 0 }) else { return }
            DispatchQueue.main.async { if i < views.count { views[i].image = UIImage(cgImage: img) } }
        }
    }

    // Capítulos y pistas
    private func showChapters() {
        hideTimer?.invalidate()
        let o = ChapterOverlayView(frame: view.bounds)
        o.onClose = { [weak self] in
            UIView.animate(withDuration: 0.2, animations: { o.alpha = 0 }) { _ in o.removeFromSuperview() }
            self?.chapterOverlay = nil
            self?.scheduleHide()
        }
        o.onPick = { [weak self] i in self?.pb.goToChapter(i); o.onClose?() }
        o.alpha = 0
        view.addSubview(o)
        chapterOverlay = o
        o.reload()
        UIView.animate(withDuration: 0.2) { o.alpha = 1 }
    }

    private func showTracks() {
        hideTimer?.invalidate()
        let a = UIAlertController(title: "Subtítulos y audio", message: nil, preferredStyle: .actionSheet)
        if let s = pb.options(.legible) {
            a.addAction(UIAlertAction(title: (s.selected == nil ? "✓ " : "") + "Sin subtítulos", style: .default) { [weak self] _ in self?.pb.select(nil, in: s.group) })
            for o in s.group.options {
                a.addAction(UIAlertAction(title: (o == s.selected ? "✓ " : "") + "Subtítulos: " + o.displayName, style: .default) { [weak self] _ in self?.pb.select(o, in: s.group) })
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

    // MARK: Modo ambiente: las franjas negras brillan con los colores del video

    private func attachVideoOutput() {
        guard Settings.shared.ambient, !choosingRoute, !pb.isExternal, !airPlayRouteActive, let item = pb.player.currentItem else { return }
        if let o = videoOutput, item.outputs.contains(o) { return }
        let o = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        item.add(o)
        videoOutput = o
    }

    private func startAmbient() {
        ambientTimer?.invalidate()
        guard Settings.shared.ambient else { setAmbient(nil, nil); return }
        attachVideoOutput()
        let every: TimeInterval = Settings.shared.lite ? 1.2 : 0.5
        ambientTimer = Timer.scheduledTimer(withTimeInterval: every, repeats: true) { [weak self] _ in self?.sampleAmbient() }
    }

    private func sampleAmbient() {
        let r = videoView.playerLayer.videoRect
        let vertical = barsAreVertical
        let bars = !fill && r.width > 0 && (r.minX > 24 || vertical)
        ambientLabel.isHidden = !bars || !Settings.shared.ambient
        guard bars, !pb.isExternal, let o = videoOutput, let item = pb.player.currentItem else { setAmbient(nil, nil); return }
        let t = item.currentTime()
        guard let buf = o.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: nil) else { return }
        let img = CIImage(cvPixelBuffer: buf)
        let e = img.extent
        if vertical {
            // CoreImage cuenta desde abajo: la franja de arriba del video está en maxY.
            let h = e.height / 6
            let top = average(img, CGRect(x: e.minX, y: e.maxY - h, width: e.width, height: h))
            let bottom = average(img, CGRect(x: e.minX, y: e.minY, width: e.width, height: h))
            setAmbient(top, bottom); return
        }
        let w = e.width / 6
        let l = average(img, CGRect(x: e.minX, y: e.minY, width: w, height: e.height))
        let rr = average(img, CGRect(x: e.maxX - w, y: e.minY, width: w, height: e.height))
        setAmbient(l, rr)
    }

    private func average(_ img: CIImage, _ rect: CGRect) -> UIColor? {
        guard let f = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: img, kCIInputExtentKey: CIVector(cgRect: rect)]), let out = f.outputImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        ciContext.render(out, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        // Se aviva un poco el color para que el brillo se note.
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return UIColor(hue: h, saturation: min(s * 1.4, 1), brightness: min(b * 1.3 + 0.05, 1), alpha: 1)
    }

    private func setAmbient(_ l: UIColor?, _ r: UIColor?) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(Settings.shared.lite ? 1.0 : 0.6)
        if let l = l, let r = r {
            leftGlow.colors = [l.withAlphaComponent(0.85).cgColor, l.withAlphaComponent(0.25).cgColor, UIColor.clear.cgColor]
            rightGlow.colors = [r.withAlphaComponent(0.85).cgColor, r.withAlphaComponent(0.25).cgColor, UIColor.clear.cgColor]
            leftGlow.opacity = 1; rightGlow.opacity = 1
        } else { leftGlow.opacity = 0; rightGlow.opacity = 0 }
        CATransaction.commit()
    }
}

// MARK: - Capítulos encima del video

final class ChapterOverlayView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    var onClose: (() -> Void)?
    var onPick: ((Int) -> Void)?
    private let pb = Playback.shared
    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let title = UILabel()
    private let closeButton = roundButton(Icons.close, size: 40, dark: true)
    private let layout = UICollectionViewFlowLayout()
    private lazy var grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private let side = UIStackView()
    private var thumbs: [Int: UIImage] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(blur)
        title.font = Fonts.title(22); title.textColor = .white
        addSubview(title)
        closeButton.useFrames()
        closeButton.addAction { [weak self] in self?.onClose?() }
        addSubview(closeButton)
        layout.minimumLineSpacing = 14; layout.minimumInteritemSpacing = 12
        grid.backgroundColor = .clear
        grid.dataSource = self; grid.delegate = self
        grid.register(ChapterCell.self, forCellWithReuseIdentifier: "c")
        addSubview(grid)
        side.axis = .vertical; side.spacing = 6
        addSubview(side)
    }
    required init?(coder: NSCoder) { fatalError() }

    func reload() {
        title.text = pb.realChapters ? "Capítulos" : "Partes"
        grid.reloadData()
        let cur = pb.chapterIndex
        DispatchQueue.main.async { [weak self] in
            guard let self = self, cur < self.pb.chapters.count else { return }
            self.layoutIfNeeded()
            self.grid.scrollToItem(at: IndexPath(item: cur, section: 0), at: .centeredVertically, animated: false)
        }
        buildSide()
        loadThumbs()
    }

    private func buildSide() {
        side.arrangedSubviews.forEach { $0.removeFromSuperview() }
        func header(_ s: String) { let l = UILabel(); l.text = s; l.font = Fonts.body(12, .semibold); l.textColor = UIColor(white: 1, alpha: 0.6); side.addArrangedSubview(l) }
        func option(_ s: String, on: Bool, _ act: @escaping () -> Void) {
            let b = PillButton(title: s, height: 34)
            b.isOn = on
            b.addAction { [weak self] in act(); self?.buildSide() }
            side.addArrangedSubview(b)
        }
        if let a = pb.options(.audible), a.group.options.count > 1 {
            header("AUDIO")
            for o in a.group.options { option(o.displayName, on: o == a.selected) { [weak self] in self?.pb.select(o, in: a.group) } }
        }
        if let s = pb.options(.legible) {
            header("SUBTÍTULOS")
            option("Sin subtítulos", on: s.selected == nil) { [weak self] in self?.pb.select(nil, in: s.group) }
            for o in s.group.options { option(o.displayName, on: o == s.selected) { [weak self] in self?.pb.select(o, in: s.group) } }
        }
        side.isHidden = side.arrangedSubviews.isEmpty
        setNeedsLayout()
    }

    private func loadThumbs() {
        guard let asset = pb.asset, pb.video?.isLocalMedia == true else { return }
        let list = pb.chapters
        let g = AVAssetImageGenerator(asset: asset)
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 320, height: 320)
        let times = list.map { NSValue(time: CMTime(seconds: $0.start + 3, preferredTimescale: 600)) }
        g.generateCGImagesAsynchronously(forTimes: times) { [weak self] req, img, _, res, _ in
            guard res == .succeeded, let img = img, let i = times.firstIndex(where: { CMTimeCompare($0.timeValue, req) == 0 }) else { return }
            DispatchQueue.main.async {
                self?.thumbs[i] = UIImage(cgImage: img)
                if let c = self?.grid.cellForItem(at: IndexPath(item: i, section: 0)) as? ChapterCell { c.image.image = UIImage(cgImage: img) }
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        blur.frame = bounds
        let safe = safeAreaInsets
        let l = max(safe.left, 20), r = max(safe.right, 20), t = max(safe.top, 16)
        title.frame = CGRect(x: l, y: t, width: 300, height: 40)
        closeButton.frame = CGRect(x: bounds.width - r - 40, y: t, width: 40, height: 40)
        let sideW: CGFloat = side.isHidden ? 0 : 200
        side.frame = CGRect(x: bounds.width - r - sideW, y: t + 56, width: sideW, height: side.systemLayoutSizeFitting(CGSize(width: sideW, height: 0)).height)
        grid.frame = CGRect(x: l, y: t + 52, width: bounds.width - l - r - (side.isHidden ? 0 : sideW + 20), height: bounds.height - t - 52)
        grid.contentInset.bottom = max(safe.bottom, 16)
        layout.invalidateLayout()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { pb.chapters.count }
    func collectionView(_ collectionView: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let c = collectionView.dequeueReusableCell(withReuseIdentifier: "c", for: ip) as! ChapterCell
        let ch = pb.chapters[ip.item]
        c.image.image = thumbs[ip.item]
        c.title.text = "\(ip.item + 1). \(ch.title)"
        c.time.text = formatTime(ch.start)
        c.image.layer.borderWidth = ip.item == pb.chapterIndex ? 2 : 0
        return c
    }
    func collectionView(_ collectionView: UICollectionView, layout l: UICollectionViewLayout, sizeForItemAt ip: IndexPath) -> CGSize {
        let w = collectionView.bounds.width
        let cols: CGFloat = w > 700 ? 4 : 3
        let cw = floor((w - (cols - 1) * 12) / cols)
        return CGSize(width: cw, height: cw * 9 / 16 + 40)
    }
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt ip: IndexPath) { onPick?(ip.item) }
}

final class ChapterCell: UICollectionViewCell {
    let image = UIImageView(), title = UILabel(), time = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        image.contentMode = .scaleAspectFill; image.clipsToBounds = true; image.layer.cornerRadius = 8
        image.backgroundColor = UIColor(white: 1, alpha: 0.1)
        image.layer.borderColor = Theme.accent.cgColor
        title.font = Fonts.body(13, .semibold); title.textColor = .white
        time.font = Fonts.body(11); time.textColor = UIColor(white: 1, alpha: 0.6)
        for v in [image, title, time] { contentView.addSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        let w = contentView.bounds.width
        image.frame = CGRect(x: 0, y: 0, width: w, height: w * 9 / 16)
        title.frame = CGRect(x: 0, y: image.frame.maxY + 4, width: w, height: 18)
        time.frame = CGRect(x: 0, y: title.frame.maxY, width: w, height: 16)
    }
}
