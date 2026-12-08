import UIKit
import AVFoundation

/// Ficha de un video: portada, reanudar, capítulos y datos.
final class DetailViewController: BaseViewController {
    private var video: Video
    private let hero = ThumbView(radius: 0)
    private let heroShade = CAGradientLayer()
    private let back = roundButton(Icons.chevronLeft, size: 44, dark: true)
    private let shareButton = roundButton(Icons.share, size: 44, dark: true)
    private let spacer = UIView()
    private var heroHeight: NSLayoutConstraint!
    private var spacerHeight: NSLayoutConstraint!
    private var chapters: [Chapter] = []
    private var realChapters = false
    private var tech: TechInfo?
    private var asset: AVURLAsset?
    private var chapterThumbs: [Int: UIImage] = [:]

    init(video: Video) {
        self.video = video
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        scroll.contentInsetAdjustmentBehavior = .never
        hero.translatesAutoresizingMaskIntoConstraints = false
        hero.layer.addSublayer(heroShade)
        scroll.addSubview(hero)
        heroHeight = hero.heightAnchor.constraint(equalToConstant: 260)
        NSLayoutConstraint.activate([
            hero.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            hero.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hero.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            heroHeight
        ])
        spacerHeight = spacer.heightAnchor.constraint(equalToConstant: 240)
        spacerHeight.isActive = true
        for b in [back, shareButton] { view.addSubview(b) }
        NSLayoutConstraint.activate([
            back.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            back.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            shareButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            shareButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8)
        ])
        back.addAction { [weak self] in self?.navigationController?.popViewController(animated: true) }
        shareButton.addAction { [weak self] in
            guard let self = self else { return }
            Share.send(self.video, from: self, anchor: self.shareButton)
        }
        for n in [WatchProgress.changed, CloudStore.changed] {
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: n, object: nil)
        }
        loadAsset()
        rebuild()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        if let v = VideoLibrary.shared.video(video.id) { video = v }
        rebuild()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let w = view.bounds.width
        let h = min(w * 9 / 16 + view.safeAreaInsets.top, view.bounds.height * 0.55)
        if abs(heroHeight.constant - h) > 0.5 {
            heroHeight.constant = h
            spacerHeight.constant = max(h - 16 + 4, 0)
        }
        heroShade.frame = CGRect(x: 0, y: 0, width: w, height: h)
        let b = Theme.current.base
        heroShade.colors = [UIColor(white: 0, alpha: 0.35).cgColor, UIColor.clear.cgColor, b.withAlphaComponent(0.9).cgColor]
        heroShade.locations = [0, 0.35, 1]
    }

    override func applyTheme() { rebuild() }
    @objc private func refresh() { if view.window != nil { rebuild() } }

    private func loadAsset() {
        VideoLibrary.shared.asset(for: video) { [weak self] a in
            guard let self = self, let a = a else { return }
            self.asset = a
            Chapters.load(a, duration: self.video.duration) { [weak self] list, real in
                self?.chapters = list; self?.realChapters = real; self?.rebuild()
                self?.loadChapterThumbs()
            }
            TechInfo.load(a) { [weak self] t in self?.tech = t; self?.rebuild() }
        }
    }

    /// Miniaturas de cada capítulo (solo si el video ya está en el equipo, para no gastar datos).
    private func loadChapterThumbs() {
        guard video.fileURL != nil, let a = asset else { return }
        let list = chapters
        DispatchQueue.global(qos: .utility).async {
            for (i, c) in list.enumerated() {
                guard let img = Thumbnails.frame(a, at: c.start + 3, width: 240) else { continue }
                DispatchQueue.main.async { [weak self] in
                    self?.chapterThumbs[i] = img
                    if i == list.count - 1 || i % 4 == 3 { self?.rebuild() }
                }
            }
        }
    }

    private func label(_ text: String, _ font: UIFont, _ color: UIColor, lines: Int = 0) -> UILabel {
        let l = UILabel(); l.text = text; l.font = font; l.textColor = color; l.numberOfLines = lines; return l
    }

    private func bigButton(_ title: String, primary: Bool, icon: UIImage? = nil, _ action: @escaping () -> Void) -> UIButton {
        let t = Theme.current
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = Fonts.body(16, .semibold)
        b.backgroundColor = primary ? Theme.accent : t.glass2
        b.setTitleColor(primary ? UIColor(hex: 0x0B0B0D) : t.fg, for: .normal)
        b.tintColor = primary ? UIColor(hex: 0x0B0B0D) : t.fg
        if let i = icon { b.setImage(i, for: .normal); b.imageEdgeInsets = UIEdgeInsets(top: 0, left: -6, bottom: 0, right: 6) }
        b.layer.cornerRadius = 25
        b.heightAnchor.constraint(equalToConstant: 50).isActive = true
        b.addAction(action)
        return b
    }

    private func rebuild() {
        let t = Theme.current
        let v = video
        hero.show(v)
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        stack.addArrangedSubview(spacer)
        stack.addArrangedSubview(label(v.title, Fonts.title(26), t.fg))
        var sub = v.subtitle
        if v.duration > 0 { sub += " · " + formatTime(v.duration) }
        stack.addArrangedSubview(label(sub, Fonts.body(14), t.fg2))

        let pos = WatchProgress.shared.position(v.id)
        if pos > 5 {
            stack.addArrangedSubview(bigButton("Reanudar desde \(formatTime(pos))", primary: true, icon: Icons.play(18)) { [weak self] in self?.play(from: nil) })
            stack.addArrangedSubview(bigButton("Desde el inicio", primary: false) { [weak self] in self?.play(from: 0) })
        } else {
            stack.addArrangedSubview(bigButton("Reproducir", primary: true, icon: Icons.play(18)) { [weak self] in self?.play(from: 0) })
        }
        if let f = v.cloudFile {
            if let p = CloudStore.shared.progress(f) {
                stack.addArrangedSubview(bigButton("Descargando… \(Int(p * 100))% · tocar para cancelar", primary: false) { CloudStore.shared.cancelDownload(f) })
            } else if CloudStore.shared.localURL(f) != nil {
                stack.addArrangedSubview(bigButton("Guardado sin conexión · quitar", primary: false, icon: Icons.download) { CloudStore.shared.removeOffline(f) })
            } else {
                stack.addArrangedSubview(bigButton("Dejar sin conexión", primary: false, icon: Icons.download) { [weak self] in
                    CloudStore.shared.download(f) { url in if url != nil { self?.toast("Listo: ya lo puedes ver sin internet.") } }
                })
            }
        }
        let more = bigButton("Más opciones", primary: false) {}
        more.addAction { [weak self, weak more] in
            guard let self = self, let m = more else { return }
            VideoActions.menu(self.video, from: self, anchor: m)
        }
        stack.addArrangedSubview(more)

        if !chapters.isEmpty {
            stack.setCustomSpacing(22, after: more)
            stack.addArrangedSubview(label(realChapters ? "CAPÍTULOS" : "PARTES", Fonts.body(13, .semibold), t.fg2))
            let list = UIStackView()
            list.axis = .vertical
            for (i, c) in chapters.enumerated() {
                let row = UIControl()
                let thumb = UIImageView(image: chapterThumbs[i])
                thumb.backgroundColor = t.glass2
                thumb.contentMode = .scaleAspectFill
                thumb.clipsToBounds = true
                thumb.layer.cornerRadius = 5
                let n = label("\(i + 1)", Fonts.body(13, .semibold), t.fg3)
                n.textAlignment = .center
                let name = label(c.title, Fonts.body(15, .semibold), t.fg, lines: 1)
                let time = label(formatTime(c.start), Fonts.body(13), t.fg3)
                let h = UIStackView(arrangedSubviews: [n, thumb, name, time])
                h.spacing = 12; h.alignment = .center
                h.isUserInteractionEnabled = false
                h.translatesAutoresizingMaskIntoConstraints = false
                row.addSubview(h)
                NSLayoutConstraint.activate([
                    n.widthAnchor.constraint(equalToConstant: 20),
                    thumb.widthAnchor.constraint(equalToConstant: 64), thumb.heightAnchor.constraint(equalToConstant: 36),
                    h.leadingAnchor.constraint(equalTo: row.leadingAnchor), h.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                    h.topAnchor.constraint(equalTo: row.topAnchor, constant: 6), h.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -6)
                ])
                thumb.isHidden = video.fileURL == nil
                row.addAction { [weak self] in self?.play(from: c.start) }
                list.addArrangedSubview(row)
            }
            stack.addArrangedSubview(glassCard(list, padding: UIEdgeInsets(top: 6, left: 14, bottom: 6, right: 14)))
        }

        // Datos
        let info = UIStackView()
        info.axis = .vertical; info.spacing = 10
        func row(_ k: String, _ val: String) {
            let a = label(k, Fonts.body(14), t.fg2), b = label(val, Fonts.body(14, .semibold), t.fg)
            b.textAlignment = .right
            let h = UIStackView(arrangedSubviews: [a, b]); h.spacing = 12
            a.setContentHuggingPriority(.required, for: .horizontal)
            info.addArrangedSubview(h)
        }
        if let x = tech {
            row("Audio", x.audio.isEmpty ? "Una pista" : x.audio.joined(separator: ", "))
            row("Subtítulos", x.subtitles.isEmpty ? "No trae" : x.subtitles.joined(separator: ", "))
            row("Formato", x.codec + (x.size.isEmpty ? "" : " · " + x.size))
        }
        row("Origen", v.originName)
        if tech?.hevcWarning == true {
            info.addArrangedSubview(label("Este video está en HEVC. Este equipo no tiene chip para ese formato, así que puede verse lento o trabado. Si pasa, conviértelo a H.264 en la computadora.", Fonts.body(12), Theme.accent))
        }
        stack.setCustomSpacing(22, after: stack.arrangedSubviews.last!)
        stack.addArrangedSubview(glassCard(info, padding: UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)))
    }

    private func play(from: Double?) {
        PlayerViewController.present(video, from: from, on: self)
    }
}
