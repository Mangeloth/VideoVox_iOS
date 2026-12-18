import UIKit

// MARK: - Miniatura de un video con barra de avance

final class ThumbView: UIView {
    let image = UIImageView()
    private let placeholder = CAGradientLayer()
    private let barBack = UIView(), bar = UIView()
    private var token = ""
    var progress: Double? { didSet { setNeedsLayout() } }

    init(radius: CGFloat = 8) {
        super.init(frame: .zero)
        clipsToBounds = true
        layer.cornerRadius = radius
        placeholder.startPoint = CGPoint(x: 0, y: 0); placeholder.endPoint = CGPoint(x: 1, y: 1)
        layer.addSublayer(placeholder)
        image.contentMode = .scaleAspectFill
        image.clipsToBounds = true
        addSubview(image)
        barBack.backgroundColor = UIColor(white: 0, alpha: 0.45)
        bar.backgroundColor = Theme.accent
        addSubview(barBack); addSubview(bar)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        placeholder.frame = bounds
        image.frame = bounds
        let h: CGFloat = 3
        if let p = progress {
            barBack.isHidden = false; bar.isHidden = false
            barBack.frame = CGRect(x: 0, y: bounds.height - h, width: bounds.width, height: h)
            bar.frame = CGRect(x: 0, y: bounds.height - h, width: bounds.width * CGFloat(min(max(p, 0.02), 1)), height: h)
        } else { barBack.isHidden = true; bar.isHidden = true }
    }

    func show(_ v: Video) {
        token = v.id
        image.image = nil
        placeholder.colors = Thumbnails.placeholderColors(v.id)
        Thumbnails.shared.image(for: v) { [weak self] img in
            guard let self = self, self.token == v.id else { return }
            self.image.image = img
        }
    }
}

/// Punto azul: lleno = sin ver, medio = empezado.
final class SeenDot: UIView {
    private let half = CALayer()
    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
        layer.cornerRadius = 5
        layer.borderWidth = 1.5
        layer.borderColor = UIColor(hex: 0x3D8BFF).cgColor
        clipsToBounds = true
        half.backgroundColor = UIColor(hex: 0x3D8BFF).cgColor
        layer.addSublayer(half)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 10).isActive = true
        heightAnchor.constraint(equalToConstant: 10).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(_ s: WatchProgress.State) {
        switch s {
        case .seen: isHidden = true
        case .unseen: isHidden = false; half.frame = CGRect(x: 0, y: 0, width: 10, height: 10)
        case .started: isHidden = false; half.frame = CGRect(x: 0, y: 0, width: 5, height: 10)
        }
    }
}

extension Video {
    var progressState: WatchProgress.State { WatchProgress.shared.state(id, duration: duration) }
    var progressFraction: Double? { if case .started(let f) = progressState { return f }; return nil }
    var remainingText: String {
        guard duration > 0 else { return "" }
        let left = duration - WatchProgress.shared.position(id)
        let m = Int(left / 60)
        return m >= 60 ? "Quedan \(m / 60) h \(m % 60) min" : "Quedan \(max(m, 1)) min"
    }
}

// MARK: - Celdas

final class VideoRowCell: UICollectionViewCell {
    let thumb = ThumbView(radius: 8)
    let title = UILabel(), subtitle = UILabel(), duration = UILabel()
    let dot = SeenDot()
    let cloud = UIImageView(image: Icons.cloud)
    let status = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        title.font = Fonts.body(15, .semibold)
        subtitle.font = Fonts.body(12)
        duration.font = Fonts.body(12)
        status.font = Fonts.body(11, .semibold)
        status.textColor = Theme.accent
        let texts = UIStackView(arrangedSubviews: [title, subtitle, duration])
        texts.axis = .vertical; texts.spacing = 2
        let marks = UIStackView(arrangedSubviews: [dot, cloud, status])
        marks.axis = .vertical; marks.alignment = .center; marks.spacing = 8
        cloud.contentMode = .scaleAspectFit
        cloud.widthAnchor.constraint(equalToConstant: 18).isActive = true
        cloud.heightAnchor.constraint(equalToConstant: 18).isActive = true
        let row = UIStackView(arrangedSubviews: [thumb, texts, marks])
        row.spacing = 12; row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        thumb.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            thumb.widthAnchor.constraint(equalToConstant: 112), thumb.heightAnchor.constraint(equalToConstant: 63),
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            row.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(_ v: Video) {
        let t = Theme.current
        title.text = v.title; title.textColor = t.fg
        subtitle.text = v.subtitle; subtitle.textColor = t.fg2
        duration.text = v.duration > 0 ? formatTime(v.duration) : "–"
        duration.textColor = t.fg3
        thumb.show(v)
        thumb.progress = v.progressFraction
        dot.set(v.progressState)
        cloud.tintColor = t.fg3
        if let f = v.cloudFile {
            if let p = CloudStore.shared.progress(f) { cloud.isHidden = true; status.isHidden = false; status.text = "\(Int(p * 100))%" }
            else { status.isHidden = true; cloud.isHidden = v.isOffline }
        } else { cloud.isHidden = true; status.isHidden = true }
    }
}

final class VideoCardCell: UICollectionViewCell {
    let thumb = ThumbView(radius: 10)
    let title = UILabel(), subtitle = UILabel()
    let dot = SeenDot()

    override init(frame: CGRect) {
        super.init(frame: frame)
        title.font = Fonts.body(14, .semibold)
        subtitle.font = Fonts.body(12)
        for v in [thumb, title, subtitle, dot] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview(v) }
        NSLayoutConstraint.activate([
            thumb.topAnchor.constraint(equalTo: contentView.topAnchor),
            thumb.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            thumb.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            thumb.heightAnchor.constraint(equalTo: thumb.widthAnchor, multiplier: 9.0 / 16),
            dot.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            dot.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            title.topAnchor.constraint(equalTo: thumb.bottomAnchor, constant: 8),
            title.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
            title.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            subtitle.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            subtitle.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(_ v: Video, continueMode: Bool = false) {
        let t = Theme.current
        title.text = v.title; title.textColor = t.fg
        subtitle.textColor = t.fg2
        if continueMode { subtitle.text = v.remainingText; dot.isHidden = true }
        else {
            var s = v.subtitle
            if v.duration > 0 { s += " · " + formatTime(v.duration) }
            if v.isCloud && !v.isOffline { s += " · nube" }
            subtitle.text = s
            dot.set(v.progressState)
        }
        thumb.show(v)
        thumb.progress = v.progressFraction
    }
}

/// Fila horizontal de «Seguir viendo».
final class ContinueRowCell: UICollectionViewCell, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private var items: [Video] = []
    var onPick: ((Video) -> Void)?
    var cardWidth: CGFloat = 220
    private let layout = UICollectionViewFlowLayout()
    private lazy var list = UICollectionView(frame: .zero, collectionViewLayout: layout)

    override init(frame: CGRect) {
        super.init(frame: frame)
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 12
        list.backgroundColor = .clear
        list.showsHorizontalScrollIndicator = false
        list.dataSource = self; list.delegate = self
        list.register(VideoCardCell.self, forCellWithReuseIdentifier: "c")
        list.frame = contentView.bounds
        list.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        list.clipsToBounds = false
        contentView.addSubview(list)
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ v: [Video], inset: CGFloat) {
        items = v
        layout.sectionInset = UIEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
        list.reloadData()
    }
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { items.count }
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let c = collectionView.dequeueReusableCell(withReuseIdentifier: "c", for: indexPath) as! VideoCardCell
        c.configure(items[indexPath.item], continueMode: true)
        return c
    }
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        CGSize(width: cardWidth, height: bounds.height)
    }
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) { onPick?(items[indexPath.item]) }
}

final class SectionLabelCell: UICollectionViewCell {
    let label = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = Fonts.body(13, .semibold)
        label.frame = contentView.bounds
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        label.numberOfLines = 0
        contentView.addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// Encabezado: título, botones y píldoras de categorías.
final class TopCell: UICollectionViewCell {
    let title = UILabel()
    let flowButton = roundButton(Icons.carousel, size: 40)
    let addButton = roundButton(Icons.plus, size: 40)
    let pills = UIScrollView()
    private let pillStack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        title.text = "Videos"
        title.font = Fonts.title(32)
        pillStack.spacing = 8
        pillStack.translatesAutoresizingMaskIntoConstraints = false
        pills.showsHorizontalScrollIndicator = false
        pills.translatesAutoresizingMaskIntoConstraints = false
        pills.addSubview(pillStack)
        let top = UIStackView(arrangedSubviews: [title, UIView(), flowButton, addButton])
        top.spacing = 10; top.alignment = .center
        top.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(top); contentView.addSubview(pills)
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: contentView.topAnchor),
            top.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            top.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            pills.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 12),
            pills.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            pills.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            pills.heightAnchor.constraint(equalToConstant: 34),
            pillStack.topAnchor.constraint(equalTo: pills.topAnchor),
            pillStack.bottomAnchor.constraint(equalTo: pills.bottomAnchor),
            pillStack.leadingAnchor.constraint(equalTo: pills.leadingAnchor),
            pillStack.trailingAnchor.constraint(equalTo: pills.trailingAnchor),
            pillStack.heightAnchor.constraint(equalTo: pills.heightAnchor)
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func setCategories(_ list: [VideoKind?], current: VideoKind?, pick: @escaping (VideoKind?) -> Void) {
        title.textColor = Theme.current.fg
        for b in [flowButton, addButton] { b.backgroundColor = Theme.current.glass2; b.tintColor = Theme.current.fg }
        pillStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for k in list {
            let p = PillButton(title: k?.title ?? "Todo", height: 34)
            p.isOn = k == current
            p.addAction { pick(k) }
            pillStack.addArrangedSubview(p)
        }
    }
}

// MARK: - Biblioteca

final class LibraryViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    let background = STGBackgroundView()
    private let layout = UICollectionViewFlowLayout()
    private lazy var collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private let nowBar = NowPlayingBar()
    var category: VideoKind? { didSet { reload() } }
    /// En iPad las categorías están en la barra lateral.
    var showsPills = true
    private var items: [Video] = []
    private var continueItems: [Video] = []
    private var kinds: [VideoKind] = []

    override var preferredStatusBarStyle: UIStatusBarStyle { Theme.current.statusBar }

    private var wide: Bool { collection.bounds.width >= 680 }
    private var sideInset: CGFloat { wide ? 28 : 20 }

    override func viewDidLoad() {
        super.viewDidLoad()
        background.frame = view.bounds
        background.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(background)
        collection.backgroundColor = .clear
        collection.alwaysBounceVertical = true
        collection.dataSource = self; collection.delegate = self
        collection.register(TopCell.self, forCellWithReuseIdentifier: "top")
        collection.register(ContinueRowCell.self, forCellWithReuseIdentifier: "cont")
        collection.register(SectionLabelCell.self, forCellWithReuseIdentifier: "label")
        collection.register(VideoRowCell.self, forCellWithReuseIdentifier: "row")
        collection.register(VideoCardCell.self, forCellWithReuseIdentifier: "card")
        collection.frame = view.bounds
        collection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(collection)
        nowBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(nowBar)
        NSLayoutConstraint.activate([
            nowBar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            nowBar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            nowBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10),
            nowBar.heightAnchor.constraint(equalToConstant: 60)
        ])
        nowBar.onOpen = { [weak self] in self?.openNowPlaying() }
        let long = UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:)))
        collection.addGestureRecognizer(long)
        for n in [VideoLibrary.changed, WatchProgress.changed, CloudStore.changed, Settings.changed] {
            NotificationCenter.default.addObserver(self, selector: #selector(reloadSoon), name: n, object: nil)
        }
        for n in [Playback.changed, Playback.routeChanged] {
            NotificationCenter.default.addObserver(self, selector: #selector(updateNowBar), name: n, object: nil)
        }
        reload()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        reload()
        updateNowBar()
    }

    private var pending = false
    @objc private func reloadSoon() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.pending = false; self.reload(); self.setNeedsStatusBarAppearanceUpdate() }
    }

    func reload() {
        guard isViewLoaded else { return }
        let lib = VideoLibrary.shared
        kinds = VideoKind.allCases.filter { k in lib.videos.contains { $0.kind == k } }
        if let c = category, !kinds.contains(c) && !lib.videos.isEmpty { category = nil; return }
        items = lib.videos(of: category)
        continueItems = category == nil ? Array(lib.continueWatching.prefix(10)) : []
        collection.reloadData()
    }

    @objc private func updateNowBar() {
        let p = Playback.shared
        let show = p.video != nil && p.isExternal && presentedViewController == nil
        nowBar.isHidden = !show
        if let v = p.video { nowBar.set(v) }
        collection.contentInset.bottom = show ? 80 : 0
    }

    private func openNowPlaying() {
        present(AirPlayRemoteViewController(), animated: true)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { _ in self.layout.invalidateLayout(); self.collection.reloadData() })
        // Como el iPod: al girar el iPhone aparece el carrusel de portadas.
        if UIDevice.current.userInterfaceIdiom == .phone, size.width > size.height, presentedViewController == nil,
           view.window != nil, navigationController?.topViewController === self, !VideoLibrary.shared.videos.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.openFlow() }
        }
    }

    func openFlow() {
        guard presentedViewController == nil else { return }
        let f = VideoFlowViewController(videos: items.isEmpty ? VideoLibrary.shared.videos : items)
        f.onOpen = { [weak self] v in self?.openDetail(v) }
        present(f, animated: true)
    }

    /// Tocar un video: se reproduce directo (donde te quedaste). La ficha se abre desde el menú «…» o,
    /// si lo prefieres, apagando «Tocar un video lo reproduce» en Ajustes.
    func openDetail(_ v: Video) {
        if Settings.shared.tapPlays {
            PlayerViewController.present(v, from: nil, on: self)
        } else {
            navigationController?.pushViewController(DetailViewController(video: v), animated: true)
        }
    }

    // Secciones: 0 encabezado, 1 seguir viendo, 2 lista
    func numberOfSections(in collectionView: UICollectionView) -> Int { 3 }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        switch section {
        case 0: return 1
        case 1: return continueItems.isEmpty ? 0 : 2
        default: return items.isEmpty ? 1 : items.count + 1
        }
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let t = Theme.current
        if ip.section == 0 {
            let c = collectionView.dequeueReusableCell(withReuseIdentifier: "top", for: ip) as! TopCell
            c.pills.isHidden = !showsPills
            c.title.text = category?.title ?? "Videos"
            let cats: [VideoKind?] = kinds.count > 1 ? [nil] + kinds.map { Optional($0) } : []
            c.setCategories(cats, current: category) { [weak self] k in self?.category = k }
            c.flowButton.removeTarget(nil, action: nil, for: .allEvents)
            c.addButton.removeTarget(nil, action: nil, for: .allEvents)
            c.flowButton.addAction { [weak self] in self?.openFlow() }
            c.addButton.addAction { [weak self, weak c] in if let b = c?.addButton { self?.addMenu(from: b) } }
            return c
        }
        if ip.section == 1 {
            if ip.item == 0 {
                let c = collectionView.dequeueReusableCell(withReuseIdentifier: "label", for: ip) as! SectionLabelCell
                c.label.text = "SEGUIR VIENDO"; c.label.textColor = t.fg2; c.label.font = Fonts.body(13, .semibold)
                return c
            }
            let c = collectionView.dequeueReusableCell(withReuseIdentifier: "cont", for: ip) as! ContinueRowCell
            c.cardWidth = wide ? 340 : 220
            c.set(continueItems, inset: sideInset)
            c.onPick = { [weak self] v in self?.openDetail(v) }
            return c
        }
        if ip.item == 0 {
            let c = collectionView.dequeueReusableCell(withReuseIdentifier: "label", for: ip) as! SectionLabelCell
            if items.isEmpty {
                c.label.font = Fonts.body(14)
                c.label.textColor = t.fg2
                c.label.text = "Aún no hay videos.\n\nPuedes agregarlos así:\n• Los de tu galería (app Fotos) aparecen solos si das permiso.\n• Sincroniza películas, series o videos musicales desde iTunes o Finder.\n• Arrastra archivos MP4, M4V o MOV a VideoVox en «Compartir archivos» de iTunes/Finder.\n• Mándalos por AirDrop y elige VideoVox.\n• Toca + para traerlos de la app Archivos.\n• Conecta tu Dropbox, Google Drive, OneDrive o WebDAV en la pestaña Nube."
            } else {
                c.label.font = Fonts.body(13, .semibold)
                c.label.textColor = t.fg2
                c.label.text = category == nil ? "AGREGADOS RECIENTEMENTE" : "\(items.count) VIDEOS"
            }
            return c
        }
        let v = items[ip.item - 1]
        if wide {
            let c = collectionView.dequeueReusableCell(withReuseIdentifier: "card", for: ip) as! VideoCardCell
            c.configure(v)
            return c
        }
        let c = collectionView.dequeueReusableCell(withReuseIdentifier: "row", for: ip) as! VideoRowCell
        c.configure(v)
        return c
    }

    func collectionView(_ collectionView: UICollectionView, layout l: UICollectionViewLayout, sizeForItemAt ip: IndexPath) -> CGSize {
        let w = collectionView.bounds.width - sideInset * 2
        switch ip.section {
        case 0: return CGSize(width: w, height: showsPills && kinds.count > 1 ? 92 : 48)
        case 1: return ip.item == 0 ? CGSize(width: w, height: 22) : CGSize(width: collectionView.bounds.width, height: (wide ? 340 : 220) * 9 / 16 + 52)
        default:
            if ip.item == 0 { return CGSize(width: w, height: items.isEmpty ? 300 : 22) }
            if wide {
                let cols: CGFloat = collectionView.bounds.width > 1000 ? 4 : 3
                let cw = floor((w - (cols - 1) * 16) / cols)
                return CGSize(width: cw, height: cw * 9 / 16 + 52)
            }
            return CGSize(width: w, height: 78)
        }
    }

    func collectionView(_ collectionView: UICollectionView, layout l: UICollectionViewLayout, insetForSectionAt section: Int) -> UIEdgeInsets {
        switch section {
        case 0: return UIEdgeInsets(top: 12, left: sideInset, bottom: 14, right: sideInset)
        case 1: return continueItems.isEmpty ? .zero : UIEdgeInsets(top: 0, left: 0, bottom: 20, right: 0)
        default: return UIEdgeInsets(top: 0, left: sideInset, bottom: 24, right: sideInset)
        }
    }
    func collectionView(_ collectionView: UICollectionView, layout l: UICollectionViewLayout, minimumLineSpacingForSectionAt section: Int) -> CGFloat {
        section == 2 && wide ? 20 : 8
    }
    func collectionView(_ collectionView: UICollectionView, layout l: UICollectionViewLayout, minimumInteritemSpacingForSectionAt section: Int) -> CGFloat { 16 }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt ip: IndexPath) {
        guard ip.section == 2, ip.item > 0, ip.item - 1 < items.count else { return }
        openDetail(items[ip.item - 1])
    }

    // Opciones al dejar presionado un video
    @objc private func longPress(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let ip = collection.indexPathForItem(at: g.location(in: collection)),
              ip.section == 2, ip.item > 0, ip.item - 1 < items.count, let cell = collection.cellForItem(at: ip) else { return }
        VideoActions.menu(items[ip.item - 1], from: self, anchor: cell)
    }

    private func addMenu(from anchor: UIView) {
        let a = UIAlertController(title: "Agregar videos", message: nil, preferredStyle: .actionSheet)
        a.addAction(UIAlertAction(title: "Desde la app Archivos", style: .default) { _ in FilesImporter.shared.pick(from: self) })
        a.addAction(UIAlertAction(title: "Desde mi nube", style: .default) { _ in self.tabBarController?.selectedIndex = 1 })
        a.addAction(UIAlertAction(title: "Por AirDrop o iTunes (cómo)", style: .default) { _ in
            let info = UIAlertController(title: "Otras formas", message: "AirDrop: desde otro iPhone, iPad o Mac comparte el video y elige VideoVox.\n\niTunes/Finder: sincroniza tus películas y series, o arrastra archivos a VideoVox en «Compartir archivos».", preferredStyle: .alert)
            info.addAction(UIAlertAction(title: "Entendido", style: .default))
            self.present(info, animated: true)
        })
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        a.popoverPresentationController?.sourceView = anchor
        a.popoverPresentationController?.sourceRect = anchor.bounds
        present(a, animated: true)
    }
}

/// Acciones de un video (menú al dejar presionado y botón «más» del detalle).
enum VideoActions {
    static func menu(_ v: Video, from vc: UIViewController, anchor: UIView) {
        let a = UIAlertController(title: v.title, message: nil, preferredStyle: .actionSheet)
        if case .seen = v.progressState {
            a.addAction(UIAlertAction(title: "Marcar como no visto", style: .default) { _ in WatchProgress.shared.markSeen(v.id, false) })
        } else {
            a.addAction(UIAlertAction(title: "Marcar como visto", style: .default) { _ in WatchProgress.shared.markSeen(v.id, true) })
        }
        if !(vc is DetailViewController) {
            a.addAction(UIAlertAction(title: "Ver ficha", style: .default) { _ in
                vc.navigationController?.pushViewController(DetailViewController(video: v), animated: true)
            })
        }
        a.addAction(UIAlertAction(title: "Enviar por AirDrop…", style: .default) { _ in Share.send(v, from: vc, anchor: anchor) })
        if let f = v.cloudFile {
            if CloudStore.shared.localURL(f) != nil {
                a.addAction(UIAlertAction(title: "Quitar de sin conexión", style: .destructive) { _ in CloudStore.shared.removeOffline(f) })
            } else if CloudStore.shared.progress(f) != nil {
                a.addAction(UIAlertAction(title: "Cancelar descarga", style: .destructive) { _ in CloudStore.shared.cancelDownload(f) })
            } else {
                a.addAction(UIAlertAction(title: "Dejar sin conexión", style: .default) { _ in CloudStore.shared.download(f) })
            }
        }
        if case .local = v.source {
            a.addAction(UIAlertAction(title: "Borrar del equipo", style: .destructive) { _ in
                let c = UIAlertController(title: "¿Borrar «\(v.title)»?", message: "Se elimina el archivo de este equipo.", preferredStyle: .alert)
                c.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
                c.addAction(UIAlertAction(title: "Borrar", style: .destructive) { _ in
                    VideoLibrary.shared.deleteLocal(v)
                    if vc is DetailViewController { vc.navigationController?.popViewController(animated: true) }
                })
                vc.present(c, animated: true)
            })
        }
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        a.popoverPresentationController?.sourceView = anchor
        a.popoverPresentationController?.sourceRect = anchor.bounds
        vc.present(a, animated: true)
    }
}

/// Barra que aparece mientras un video se ve en la tele: abre la rueda.
final class NowPlayingBar: GlassView {
    private let thumb = ThumbView(radius: 6)
    private let title = UILabel(), sub = UILabel()
    var onOpen: (() -> Void)?

    init() {
        super.init(cornerRadius: 18)
        isHidden = true
        title.font = Fonts.body(14, .semibold)
        sub.font = Fonts.body(12, .semibold)
        sub.text = "En la tele · toca para abrir la rueda"
        sub.textColor = Theme.accent
        let texts = UIStackView(arrangedSubviews: [title, sub])
        texts.axis = .vertical; texts.spacing = 2
        let wheel = UIImageView(image: Icons.wheel)
        wheel.tintColor = Theme.accent
        let row = UIStackView(arrangedSubviews: [thumb, texts, wheel])
        row.spacing = 10; row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        thumb.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        NSLayoutConstraint.activate([
            thumb.widthAnchor.constraint(equalToConstant: 64), thumb.heightAnchor.constraint(equalToConstant: 36),
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            row.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func tap() { onOpen?() }
    func set(_ v: Video) { title.text = v.title; title.textColor = Theme.current.fg; thumb.show(v) }
}
