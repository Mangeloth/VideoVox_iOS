import UIKit

/// Navegación sin barra visible (cada pantalla dibuja sus propios botones).
final class PlainNavigationController: UINavigationController, UIGestureRecognizerDelegate {
    override func viewDidLoad() {
        super.viewDidLoad()
        setNavigationBarHidden(true, animated: false)
        interactivePopGestureRecognizer?.delegate = self
    }
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { viewControllers.count > 1 }
    override var childForStatusBarStyle: UIViewController? { topViewController }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { topViewController?.supportedInterfaceOrientations ?? .allButUpsideDown }
}

// MARK: - iPhone: pestañas Videos · Nube · Ajustes

final class MainTabBarController: UITabBarController {
    let library = LibraryViewController()

    override func viewDidLoad() {
        super.viewDidLoad()
        let v = PlainNavigationController(rootViewController: library)
        v.tabBarItem = UITabBarItem(title: "Videos", image: Icons.video, tag: 0)
        let c = PlainNavigationController(rootViewController: CloudViewController())
        c.tabBarItem = UITabBarItem(title: "Nube", image: Icons.cloud, tag: 1)
        let s = PlainNavigationController(rootViewController: SettingsViewController())
        s.tabBarItem = UITabBarItem(title: "Ajustes", image: Icons.settings, tag: 2)
        viewControllers = [v, c, s]
        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme), name: Settings.changed, object: nil)
        applyTheme()
    }
    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func applyTheme() {
        let t = Theme.current
        tabBar.barStyle = t.dark ? .black : .default
        tabBar.isTranslucent = true
        tabBar.tintColor = Theme.accent
        tabBar.unselectedItemTintColor = t.fg3
        setNeedsStatusBarAppearanceUpdate()
    }

    override var childForStatusBarStyle: UIViewController? { selectedViewController }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }

    // MARK: Carrusel según la posición del equipo
    // Horizontal = carrusel de portadas; vertical = pantallas normales. Se revisa al girar, al volver de
    // otra pantalla (por ejemplo, al salir del reproductor) y al abrir la app.
    private var syncing = false
    private var syncGen = 0
    private var observing = false

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.syncOrientation() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        syncOrientation()
        guard !observing else { return }
        observing = true
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(turned), name: UIApplication.didBecomeActiveNotification, object: nil)
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        nc.addObserver(self, selector: #selector(turned), name: UIDevice.orientationDidChangeNotification, object: nil)
        nc.addObserver(self, selector: #selector(turned), name: VideoLibrary.changed, object: nil)
    }

    @objc private func turned() {
        for d in [0.1, 0.4, 1.0] { DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in self?.syncOrientation() } }
    }

    func syncOrientation() {
        guard UIDevice.current.userInterfaceIdiom == .phone, isViewLoaded, !syncing else { return }
        var chain: [UIViewController] = []
        var t = presentedViewController
        while let p = t { chain.append(p); t = p.presentedViewController }
        if let last = chain.last, last.isBeingPresented || last.isBeingDismissed {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.syncOrientation() }
            return
        }
        let size = UIScreen.main.bounds.size
        syncGen += 1
        let gen = syncGen
        let finish: () -> Void = { [weak self] in
            guard let self = self, self.syncing, self.syncGen == gen else { return }
            self.syncing = false
            DispatchQueue.main.async { self.syncOrientation() }
        }
        if size.width > size.height {
            // Solo si no hay otra pantalla encima (el reproductor, un menú…) y estás en «Videos», en su pantalla principal.
            guard chain.isEmpty, selectedIndex == 0, (selectedViewController as? UINavigationController)?.viewControllers.count == 1,
                  !VideoLibrary.shared.videos.isEmpty else { return }
            syncing = true
            present(library.makeFlow(), animated: true, completion: finish)
        } else if let flow = chain.first as? VideoFlowViewController, flow.presentedViewController == nil {
            syncing = true
            dismiss(animated: true, completion: finish)
        } else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { finish() }
    }
}

// MARK: - iPad: barra lateral + contenido

final class SidebarButton: UIControl {
    private let icon = UIImageView(), label = UILabel()
    var isOn = false { didSet { refresh() } }

    init(_ title: String, _ image: UIImage) {
        super.init(frame: .zero)
        icon.image = image
        icon.contentMode = .center
        label.text = title
        label.font = Fonts.body(16, .semibold)
        layer.cornerRadius = 12
        let row = UIStackView(arrangedSubviews: [icon, label])
        row.spacing = 12; row.alignment = .center
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 24),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 44)
        ])
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        let t = Theme.current
        backgroundColor = isOn ? Theme.accent : .clear
        let c = isOn ? UIColor(hex: 0x0B0B0D) : t.fg
        label.textColor = c; icon.tintColor = c
    }
}

final class IPadRootViewController: UIViewController {
    private let background = STGBackgroundView()
    private let sidebar = GlassView(cornerRadius: 0)
    private let content = UIView()
    private let logo = UILabel()
    private let list = UIStackView()
    private let library = LibraryViewController()
    private lazy var libraryNav = PlainNavigationController(rootViewController: library)
    private lazy var cloudNav = PlainNavigationController(rootViewController: CloudViewController())
    private lazy var settingsNav = PlainNavigationController(rootViewController: SettingsViewController())
    private var current: UIViewController?
    private var buttons: [SidebarButton] = []
    private var selected = 0

    override var preferredStatusBarStyle: UIStatusBarStyle { Theme.current.statusBar }
    override var childForStatusBarStyle: UIViewController? { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        background.frame = view.bounds
        background.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(background)
        // El fondo lo pone esta pantalla; las de adentro no dibujan el suyo.
        content.accessibilityIdentifier = "embedded"
        view.addSubview(content)
        view.addSubview(sidebar)
        logo.text = "VideoVox"
        logo.font = Fonts.title(26)
        list.axis = .vertical
        list.spacing = 4
        sidebar.contentView.addSubview(logo)
        sidebar.contentView.addSubview(list)
        library.showsPills = false
        NotificationCenter.default.addObserver(self, selector: #selector(rebuild), name: VideoLibrary.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme), name: Settings.changed, object: nil)
        rebuild()
        show(libraryNav)
    }
    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func applyTheme() {
        logo.textColor = Theme.current.fg
        buttons.forEach { $0.refresh() }
        setNeedsStatusBarAppearanceUpdate()
    }

    @objc private func rebuild() {
        list.arrangedSubviews.forEach { $0.removeFromSuperview() }
        buttons = []
        func add(_ title: String, _ img: UIImage, _ tag: Int, _ act: @escaping () -> Void) {
            let b = SidebarButton(title, img)
            b.isOn = tag == selected
            b.addAction { [weak self, weak b] in self?.selected = tag; act(); self?.buttons.forEach { $0.isOn = false }; b?.isOn = true }
            buttons.append(b)
            list.addArrangedSubview(b)
        }
        func header(_ s: String) {
            let l = UILabel(); l.text = s; l.font = Fonts.body(12, .semibold); l.textColor = Theme.current.fg3
            let w = UIView(); l.translatesAutoresizingMaskIntoConstraints = false; w.addSubview(l)
            NSLayoutConstraint.activate([l.leadingAnchor.constraint(equalTo: w.leadingAnchor, constant: 12), l.bottomAnchor.constraint(equalTo: w.bottomAnchor, constant: -4), w.heightAnchor.constraint(equalToConstant: 30)])
            list.addArrangedSubview(w)
        }
        header("BIBLIOTECA")
        add("Todo", Icons.video, 0) { [weak self] in self?.pickCategory(nil) }
        let kinds = VideoKind.allCases.filter { k in VideoLibrary.shared.videos.contains { $0.kind == k } }
        for (i, k) in kinds.enumerated() {
            add(k.title, Icons.chapters, 10 + i) { [weak self] in self?.pickCategory(k) }
        }
        add("Carrusel", Icons.carousel, 5) { [weak self] in
            guard let self = self else { return }
            self.show(self.libraryNav)
            self.library.openFlow()
        }
        header("MÁS")
        add("Nube", Icons.cloud, 6) { [weak self] in guard let self = self else { return }; self.show(self.cloudNav) }
        add("Ajustes", Icons.settings, 7) { [weak self] in guard let self = self else { return }; self.show(self.settingsNav) }
        applyTheme()
    }

    private func pickCategory(_ k: VideoKind?) {
        show(libraryNav)
        libraryNav.popToRootViewController(animated: false)
        library.category = k
    }

    private func show(_ vc: UIViewController) {
        guard current !== vc else { return }
        if let c = current { c.willMove(toParent: nil); c.view.removeFromSuperview(); c.removeFromParent() }
        addChild(vc)
        vc.view.frame = content.bounds
        vc.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        content.addSubview(vc.view)
        vc.didMove(toParent: self)
        current = vc
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds, safe = view.safeAreaInsets
        let sw: CGFloat = b.width > 900 ? 260 : 220
        sidebar.frame = CGRect(x: 0, y: 0, width: sw + safe.left, height: b.height)
        logo.frame = CGRect(x: safe.left + 22, y: safe.top + 20, width: sw - 30, height: 34)
        list.frame = CGRect(x: safe.left + 10, y: logo.frame.maxY + 10, width: sw - 20, height: list.systemLayoutSizeFitting(CGSize(width: sw - 20, height: 0)).height)
        content.frame = CGRect(x: sidebar.frame.maxX, y: 0, width: b.width - sidebar.frame.maxX, height: b.height)
    }
}
