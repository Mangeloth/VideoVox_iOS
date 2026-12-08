import UIKit
import AVFoundation

// MARK: - Carrusel de portadas (como Cover Flow del iPod, pero con video)

final class VideoFlowLayout: UICollectionViewFlowLayout {
    override init() {
        super.init()
        scrollDirection = .horizontal
        minimumLineSpacing = 0
    }
    required init?(coder: NSCoder) { fatalError() }

    override func prepare() {
        guard let cv = collectionView else { return }
        let h = cv.bounds.height
        let w = min(h * 0.62 * 16 / 9, cv.bounds.width * 0.5)
        itemSize = CGSize(width: w, height: w * 9 / 16 * 1.4)
        minimumLineSpacing = -w * 0.42
        let side = (cv.bounds.width - w) / 2
        sectionInset = UIEdgeInsets(top: 0, left: side, bottom: 0, right: side)
        minimumInteritemSpacing = h
        super.prepare()
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool { true }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        guard let cv = collectionView, let base = super.layoutAttributesForElements(in: rect.insetBy(dx: -itemSize.width * 2, dy: 0)) else { return nil }
        let mid = cv.contentOffset.x + cv.bounds.width / 2
        return base.map { a in
            let c = a.copy() as! UICollectionViewLayoutAttributes
            let d = (c.center.x - mid) / itemSize.width       // en anchos de portada
            let k = max(-1, min(1, d * 1.6))
            var t = CATransform3DIdentity
            t.m34 = -1 / 700
            t = CATransform3DTranslate(t, 0, 0, -abs(k) * 120)
            t = CATransform3DRotate(t, -k * .pi / 3, 0, 1, 0)
            // Los laterales se apilan como en el iPod.
            if abs(d) > 0.6 { t = CATransform3DTranslate(t, d > 0 ? itemSize.width * 0.12 : -itemSize.width * 0.12, 0, 0) }
            c.transform3D = t
            c.zIndex = 1000 - Int(abs(d) * 10)
            return c
        }
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        super.layoutAttributesForItem(at: indexPath)
    }

    override func targetContentOffset(forProposedContentOffset p: CGPoint, withScrollingVelocity velocity: CGPoint) -> CGPoint {
        let step = itemSize.width + minimumLineSpacing
        guard step > 0 else { return p }
        let i = (p.x / step).rounded()
        return CGPoint(x: i * step, y: p.y)
    }
}

final class FlowCell: UICollectionViewCell, UITableViewDataSource, UITableViewDelegate {
    let front = UIView()
    let thumb = ThumbView(radius: 6)
    let reflection = UIImageView()
    private let reflectionMask = CAGradientLayer()
    let previewBadge = UILabel()
    let back = UIView()
    private let backTitle = UILabel()
    private let table = UITableView(frame: .zero, style: .plain)
    let playButton = UIButton(type: .system)
    var chapters: [Chapter] = []
    var onChapter: ((Chapter) -> Void)?
    private(set) var flipped = false
    var previewLayer: AVPlayerLayer? {
        didSet {
            oldValue?.removeFromSuperlayer()
            if let p = previewLayer { p.frame = thumb.bounds; thumb.layer.insertSublayer(p, below: previewBadge.layer) }
            previewBadge.isHidden = previewLayer == nil
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.addSubview(front)
        front.addSubview(thumb)
        front.addSubview(reflection)
        thumb.layer.shadowOpacity = 0.6
        reflection.contentMode = .scaleAspectFill
        reflection.clipsToBounds = true
        reflection.transform = CGAffineTransform(scaleX: 1, y: -1)
        reflection.alpha = 0.25
        reflectionMask.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
        reflection.layer.mask = reflectionMask
        previewBadge.text = "  VISTA PREVIA  "
        previewBadge.font = Fonts.body(10, .bold)
        previewBadge.textColor = .white
        previewBadge.backgroundColor = UIColor(white: 0, alpha: 0.6)
        previewBadge.layer.cornerRadius = 6
        previewBadge.clipsToBounds = true
        previewBadge.isHidden = true
        thumb.addSubview(previewBadge)

        back.isHidden = true
        back.backgroundColor = UIColor(hex: 0x16161B, alpha: 0.96)
        back.layer.cornerRadius = 6
        back.layer.borderWidth = 1 / UIScreen.main.scale
        back.layer.borderColor = UIColor(white: 1, alpha: 0.2).cgColor
        back.clipsToBounds = true
        backTitle.font = Fonts.body(13, .bold)
        backTitle.textColor = .white
        table.backgroundColor = .clear
        table.separatorColor = UIColor(white: 1, alpha: 0.1)
        table.dataSource = self; table.delegate = self
        table.rowHeight = 30
        playButton.setTitle("Reproducir", for: .normal)
        playButton.titleLabel?.font = Fonts.body(13, .semibold)
        playButton.setTitleColor(UIColor(hex: 0x0B0B0D), for: .normal)
        playButton.backgroundColor = Theme.accent
        playButton.layer.cornerRadius = 14
        for v in [backTitle, table, playButton] as [UIView] { back.addSubview(v) }
        contentView.addSubview(back)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = contentView.bounds.width, h = w * 9 / 16
        front.frame = contentView.bounds
        thumb.frame = CGRect(x: 0, y: 0, width: w, height: h)
        reflection.frame = CGRect(x: 0, y: h + 3, width: w, height: contentView.bounds.height - h - 3)
        reflectionMask.frame = reflection.bounds
        previewBadge.frame = CGRect(x: 8, y: 8, width: previewBadge.intrinsicContentSize.width, height: 18)
        previewLayer?.frame = thumb.bounds
        back.frame = CGRect(x: 0, y: 0, width: w, height: h)
        backTitle.frame = CGRect(x: 10, y: 6, width: w - 110, height: 24)
        playButton.frame = CGRect(x: w - 98, y: 5, width: 90, height: 28)
        table.frame = CGRect(x: 0, y: 36, width: w, height: h - 36)
    }

    func configure(_ v: Video) {
        thumb.show(v)
        thumb.progress = v.progressFraction
        reflection.image = nil
        Thumbnails.shared.image(for: v) { [weak self] img in self?.reflection.image = img }
        backTitle.text = v.title
        if flipped { setFlipped(false, animated: false) }
        previewLayer = nil
    }

    func setFlipped(_ f: Bool, animated: Bool) {
        flipped = f
        let change = { self.front.isHidden = f; self.back.isHidden = !f }
        if animated {
            UIView.transition(with: contentView, duration: 0.45, options: f ? .transitionFlipFromRight : .transitionFlipFromLeft, animations: change)
        } else { change() }
        if f { table.reloadData() }
    }

    func showChapters(_ c: [Chapter]) { chapters = c; table.reloadData() }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { chapters.count }
    func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "c") ?? UITableViewCell(style: .value1, reuseIdentifier: "c")
        c.backgroundColor = .clear
        c.textLabel?.font = Fonts.body(12, .semibold); c.textLabel?.textColor = .white
        c.detailTextLabel?.font = Fonts.body(11); c.detailTextLabel?.textColor = UIColor(white: 1, alpha: 0.6)
        c.textLabel?.text = "\(ip.row + 1). \(chapters[ip.row].title)"
        c.detailTextLabel?.text = formatTime(chapters[ip.row].start)
        return c
    }
    func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        onChapter?(chapters[ip.row])
    }
}

final class VideoFlowViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private let videos: [Video]
    var onOpen: ((Video) -> Void)?
    private let background = STGBackgroundView()
    private let layout = VideoFlowLayout()
    private lazy var collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private let closeButton = roundButton(Icons.close, size: 40)
    private let titleLabel = UILabel(), subLabel = UILabel()
    private let preview = AVPlayer()
    private var previewLoop: NSObjectProtocol?
    private var current = -1

    init(videos: [Video]) {
        self.videos = videos
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        modalTransitionStyle = .crossDissolve
    }
    required init?(coder: NSCoder) { fatalError() }

    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .all }

    override func viewDidLoad() {
        super.viewDidLoad()
        background.frame = view.bounds
        background.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(background)
        preview.isMuted = true
        preview.allowsExternalPlayback = false
        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.decelerationRate = .fast
        collection.dataSource = self; collection.delegate = self
        collection.register(FlowCell.self, forCellWithReuseIdentifier: "f")
        collection.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:))))
        view.addSubview(collection)
        closeButton.useFrames()
        closeButton.addAction { [weak self] in self?.dismiss(animated: true) }
        view.addSubview(closeButton)
        titleLabel.font = Fonts.title(22); titleLabel.textAlignment = .center
        subLabel.font = Fonts.body(13); subLabel.textAlignment = .center
        view.addSubview(titleLabel); view.addSubview(subLabel)
        let t = Theme.current
        titleLabel.textColor = t.fg; subLabel.textColor = t.fg2
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        centerChanged(force: true)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopPreview()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds, safe = view.safeAreaInsets
        closeButton.frame = CGRect(x: max(safe.left, 16), y: max(safe.top, 12), width: 40, height: 40)
        let h = b.height - 140
        collection.frame = CGRect(x: 0, y: max(safe.top, 12) + 40, width: b.width, height: max(h - 20, 120))
        titleLabel.frame = CGRect(x: 20, y: b.height - max(safe.bottom, 10) - 58, width: b.width - 40, height: 28)
        subLabel.frame = CGRect(x: 20, y: titleLabel.frame.maxY + 2, width: b.width - 40, height: 18)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        let idx = max(current, 0)
        coordinator.animate(alongsideTransition: { _ in
            self.layout.invalidateLayout()
            if idx < self.videos.count { self.collection.scrollToItem(at: IndexPath(item: idx, section: 0), at: .centeredHorizontally, animated: false) }
        })
        // En iPhone, al regresar a vertical se cierra el carrusel.
        if UIDevice.current.userInterfaceIdiom == .phone, size.height > size.width, presentedViewController == nil {
            DispatchQueue.main.async { self.dismiss(animated: true) }
        }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { videos.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let c = collectionView.dequeueReusableCell(withReuseIdentifier: "f", for: ip) as! FlowCell
        let v = videos[ip.item]
        c.configure(v)
        c.playButton.removeTarget(nil, action: nil, for: .allEvents)
        c.playButton.addAction { [weak self] in self?.play(v, from: nil) }
        c.onChapter = { [weak self] ch in self?.play(v, from: ch.start) }
        if ip.item == current { attachPreview(to: c) }
        return c
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt ip: IndexPath) {
        if ip.item != current {
            collectionView.scrollToItem(at: ip, at: .centeredHorizontally, animated: true)
            return
        }
        guard let c = collectionView.cellForItem(at: ip) as? FlowCell else { return }
        // Tocar la del centro: zoom y a reproducir. (Si estaba volteada, regresa al frente.)
        if c.flipped { c.setFlipped(false, animated: true); return }
        zoomAndPlay(c, videos[ip.item])
    }

    /// Dejar presionada la del centro la voltea y muestra los capítulos.
    @objc private func longPressed(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let ip = collection.indexPathForItem(at: g.location(in: collection)), ip.item == current,
              let c = collection.cellForItem(at: ip) as? FlowCell else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        let v = videos[ip.item]
        if !c.flipped {
            VideoLibrary.shared.asset(for: v) { a in
                guard let a = a else { return }
                Chapters.load(a, duration: v.duration) { list, _ in c.showChapters(list) }
            }
            c.showChapters(Chapters.automatic(v.duration))
        }
        c.setFlipped(!c.flipped, animated: true)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { centerChanged(force: false) }

    /// La portada crece hasta llenar la pantalla (con la vista previa moviéndose) y arranca el video.
    private var zooming = false
    private func zoomAndPlay(_ c: FlowCell, _ v: Video) {
        guard !zooming else { return }
        zooming = true
        let start = c.thumb.convert(c.thumb.bounds, to: view)
        let zoom = PlayerLayerView(frame: start)
        zoom.backgroundColor = .black
        zoom.clipsToBounds = true
        zoom.layer.cornerRadius = 6
        let still = UIImageView(image: c.thumb.image.image)
        still.contentMode = .scaleAspectFill
        still.frame = zoom.bounds
        still.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        zoom.addSubview(still)
        if preview.currentItem != nil {
            zoom.playerLayer.player = preview
            zoom.playerLayer.videoGravity = .resizeAspectFill
            still.isHidden = true
        }
        view.addSubview(zoom)
        c.alpha = 0
        let b = view.bounds
        // Destino: 16:9 ajustado a la pantalla, como lo mostrará el reproductor.
        var end = b
        if b.width / b.height > 16.0 / 9 { end.size.width = b.height * 16 / 9 } else { end.size.height = b.width * 9 / 16 }
        end.origin = CGPoint(x: b.midX - end.width / 2, y: b.midY - end.height / 2)
        let dim = UIView(frame: b)
        dim.backgroundColor = .black
        dim.alpha = 0
        view.insertSubview(dim, belowSubview: zoom)
        UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.88, initialSpringVelocity: 0.4, options: [.curveEaseInOut], animations: {
            zoom.frame = end
            zoom.layer.cornerRadius = 0
            dim.alpha = 1
        }) { _ in
            PlayerViewController.present(v, from: nil, on: self, animated: false) {
                self.stopPreview()
                zoom.removeFromSuperview()
                dim.removeFromSuperview()
                c.alpha = 1
                self.zooming = false
            }
        }
    }

    private func centerChanged(force: Bool) {
        let mid = CGPoint(x: collection.contentOffset.x + collection.bounds.width / 2, y: collection.bounds.height / 2)
        guard let ip = collection.indexPathForItem(at: mid) ?? nearest(mid) else { return }
        guard force || ip.item != current else { return }
        if current >= 0, let old = collection.cellForItem(at: IndexPath(item: current, section: 0)) as? FlowCell {
            old.previewLayer = nil
            if old.flipped { old.setFlipped(false, animated: true) }
        }
        current = ip.item
        let v = videos[ip.item]
        titleLabel.text = v.title
        var s = v.subtitle
        if v.duration > 0 { s += " · " + formatTime(v.duration) }
        subLabel.text = s + " · toca para ver · deja presionado para los capítulos"
        startPreview(v)
        if let c = collection.cellForItem(at: ip) as? FlowCell { attachPreview(to: c) }
    }

    private func nearest(_ p: CGPoint) -> IndexPath? {
        collection.visibleCells.min { abs($0.center.x - p.x) < abs($1.center.x - p.x) }.flatMap { collection.indexPath(for: $0) }
    }

    // Vista previa muda del video del centro (solo lo que ya está en el equipo, para no gastar datos).
    private func startPreview(_ v: Video) {
        stopPreview()
        guard !Settings.shared.lite, v.isLocalMedia else { return }
        if v.fileURL == nil {
            // Galería: se pide el video a Fotos.
            VideoLibrary.shared.asset(for: v) { [weak self] a in
                guard let self = self, let a = a, self.current >= 0, self.current < self.videos.count, self.videos[self.current].id == v.id else { return }
                self.beginPreview(AVPlayerItem(asset: a), v)
            }
            return
        }
        beginPreview(AVPlayerItem(url: v.fileURL!), v)
    }

    private func beginPreview(_ item: AVPlayerItem, _ v: Video) {
        preview.replaceCurrentItem(with: item)
        let start = v.duration > 0 ? v.duration * 0.2 : 30
        preview.seek(to: CMTime(seconds: start, preferredTimescale: 600))
        previewLoop = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            self?.preview.seek(to: CMTime(seconds: start, preferredTimescale: 600)); self?.preview.play()
        }
        preview.play()
        if current >= 0, let c = collection.cellForItem(at: IndexPath(item: current, section: 0)) as? FlowCell { attachPreview(to: c) }
    }

    private func stopPreview() {
        preview.pause()
        preview.replaceCurrentItem(with: nil)
        if let o = previewLoop { NotificationCenter.default.removeObserver(o); previewLoop = nil }
    }

    private func attachPreview(to c: FlowCell) {
        guard preview.currentItem != nil else { c.previewLayer = nil; return }
        let l = AVPlayerLayer(player: preview)
        l.videoGravity = .resizeAspectFill
        c.previewLayer = l
    }

    private func play(_ v: Video, from: Double?) {
        if let c = collection.cellForItem(at: IndexPath(item: current, section: 0)) as? FlowCell, c.flipped { c.setFlipped(false, animated: false) }
        stopPreview()
        PlayerViewController.present(v, from: from, on: self)
    }
}
