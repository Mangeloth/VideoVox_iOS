import UIKit
import MediaPlayer
import Photos

/// Ajustes: apariencia STG, reproducción y de dónde salen los videos.
final class SettingsViewController: BaseViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        rebuild()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        rebuild()
    }

    override func applyTheme() { rebuild() }

    private func label(_ text: String, _ font: UIFont, _ color: UIColor) -> UILabel {
        let l = UILabel(); l.text = text; l.font = font; l.textColor = color; l.numberOfLines = 0; return l
    }

    private func section(_ s: String) {
        let l = makeSection(s); l.textColor = Theme.current.fg2
        if let last = stack.arrangedSubviews.last { stack.setCustomSpacing(24, after: last) }
        stack.addArrangedSubview(l)
    }

    private func rebuild() {
        let t = Theme.current
        let s = Settings.shared
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let title = makeTitle("Ajustes"); title.textColor = t.fg
        stack.addArrangedSubview(title)

        // Apariencia
        section("Apariencia")
        let dark = PillButton(title: "Oscuro", height: 38), light = PillButton(title: "Claro", height: 38)
        dark.isOn = s.dark; light.isOn = !s.dark
        dark.addAction { Settings.shared.dark = true }
        light.addAction { Settings.shared.dark = false }
        stack.addArrangedSubview(pillGrid([dark, light], columns: 2))

        let col = UIStackView(); col.axis = .vertical
        let (r2, a2, b2, _) = toggleRow("Modo ligero", "Menos efectos para que el iPhone 6 y el iPad mini 2 vayan fluidos.", s.lite) { Settings.shared.lite = $0 }
        for l in [a2] { l.textColor = t.fg }
        for l in [b2] { l.textColor = t.fg2 }
        col.addArrangedSubview(r2)
        stack.addArrangedSubview(glassCard(col))

        stack.addArrangedSubview(label("Fondo", Fonts.body(13, .semibold), t.fg2))
        let modes = BackgroundMode.allCases.map { m -> UIView in
            let b = PillButton(title: m.title, height: 34)
            b.isOn = s.backgroundMode == m
            b.addAction { Settings.shared.backgroundMode = m }
            return b
        }
        stack.addArrangedSubview(pillGrid(modes, columns: 3))
        stack.addArrangedSubview(label(s.backgroundMode.detail, Fonts.body(12), t.fg3))
        if s.backgroundMode == .animation { animationOptions() }

        // Reproducción
        section("Reproducción")
        let pc = UIStackView(); pc.axis = .vertical
        let (p1, c1, d1, _) = toggleRow("Modo ambiente", "Cuando el video no llena la pantalla, las franjas de los lados brillan con sus colores.", s.ambient) { Settings.shared.ambient = $0 }
        let (p2, c2, d2, _) = toggleRow("Clic de la rueda", "El sonidito de iPod al girar la rueda del control de AirPlay.", s.wheelClick) { Settings.shared.wheelClick = $0 }
        let (p3, c3, d3, _) = toggleRow("Tocar un video lo reproduce", "Entra directo a la reproducción. La ficha (capítulos y datos) queda en el menú «…» del video.", s.tapPlays) { Settings.shared.tapPlays = $0 }
        for l in [c1, c2, c3] { l.textColor = t.fg }
        for l in [d1, d2, d3] { l.textColor = t.fg2 }
        pc.addArrangedSubview(p3); pc.addArrangedSubview(p1); pc.addArrangedSubview(p2)
        stack.addArrangedSubview(glassCard(pc))
        stack.addArrangedSubview(label("Para ver en la tele toca el botón de AirPlay en el reproductor. El teléfono se vuelve una rueda de iPod: gira para avanzar o regresar, arriba abres los capítulos, a los lados saltas de capítulo y abajo pausas.", Fonts.body(12), t.fg3))

        // Videos
        section("De dónde salen tus videos")
        let vc = UIStackView(); vc.axis = .vertical
        let auth = MPMediaLibrary.authorizationStatus()
        let itunesDetail: String
        switch auth {
        case .authorized: itunesDetail = "Permitido. Aparecen las películas, series y videos que sincronizas (no los que tienen protección de compra)."
        case .denied, .restricted: itunesDetail = "Sin permiso. Actívalo en Configuración › VideoVox › Contenido multimedia."
        default: itunesDetail = "Toca para permitir que VideoVox vea lo que sincronizas."
        }
        let (m1, x1, y1) = menuRow("iTunes / Finder", itunesDetail) { [weak self] in
            if MPMediaLibrary.authorizationStatus() == .notDetermined {
                VideoLibrary.shared.requestMediaAccess { VideoLibrary.shared.reload(); self?.rebuild() }
            } else if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
        }
        let ph = PHPhotoLibrary.authorizationStatus()
        let phDetail: String
        switch ph {
        case .authorized where true: phDetail = "Permitido. Los videos de la app Fotos aparecen en «Galería» (también los de iCloud)."
        case .denied, .restricted: phDetail = "Sin permiso. Actívalo en Configuración › VideoVox › Fotos."
        default: phDetail = "Toca para permitir que VideoVox muestre los videos de tu galería."
        }
        let (m5, x5, y5) = menuRow("Galería (Fotos)", phDetail) { [weak self] in
            if PHPhotoLibrary.authorizationStatus() == .notDetermined {
                VideoLibrary.shared.requestPhotosAccess { VideoLibrary.shared.reload(); self?.rebuild() }
            } else if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
        }
        let (m2, x2, y2) = menuRow("Agregar desde Archivos", "iCloud Drive, memorias USB o cualquier app de archivos.") { [weak self] in
            guard let self = self else { return }
            FilesImporter.shared.pick(from: self)
        }
        let (m3, x3, y3) = menuRow("Nube", "Dropbox, Google Drive, OneDrive y WebDAV.") { [weak self] in
            self?.tabBarController?.selectedIndex = 1
            if self?.tabBarController == nil { self?.navigationController?.pushViewController(CloudViewController(), animated: true) }
        }
        let (m4, x4, y4) = menuRow("Actualizar biblioteca", "Vuelve a buscar videos nuevos.") { [weak self] in
            VideoLibrary.shared.reload(); CloudStore.shared.autoSync(); self?.toast("Buscando videos…")
        }
        for l in [x5, x1, x2, x3, x4] { l.textColor = t.fg }
        for l in [y5, y1, y2, y3, y4] { l.textColor = t.fg2 }
        for r in [m5, m1, m2, m3, m4] { vc.addArrangedSubview(r) }
        stack.addArrangedSubview(glassCard(vc))
        stack.addArrangedSubview(label("AirDrop: desde otro iPhone, iPad o Mac comparte un video y elige VideoVox; queda en «Mis videos».\n\nCompartir archivos: en iTunes o Finder, con el equipo conectado, arrastra videos a VideoVox. Si los pones en carpetas llamadas Películas, Series, Conciertos o Podcasts, se acomodan solos.", Fonts.body(12), t.fg3))

        // Acerca de
        section("Acerca de")
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        stack.addArrangedSubview(label("VideoVox \(v) (\(b)) · Mike's Customs · STG\n\nFormatos: MP4, M4V y MOV con video H.264 o HEVC. En equipos sin chip para HEVC (iPhone 6, iPad mini 2) esos videos pueden ir lentos: conviene H.264.", Fonts.body(12), t.fg3))
    }

    /// Paleta y animación: solo cuando el fondo es «Animación».
    private func animationOptions() {
        let t = Theme.current, s = Settings.shared
        stack.addArrangedSubview(label("Colores", Fonts.body(13, .semibold), t.fg2))
        let pal = STGPalette.allCases.map { p -> UIView in
            let b = PillButton(title: p.rawValue.capitalized, height: 34)
            b.isOn = s.palette == p
            b.addAction { Settings.shared.palette = p }
            return b
        }
        stack.addArrangedSubview(pillGrid(pal, columns: 4))
        stack.addArrangedSubview(label("Animación", Fonts.body(13, .semibold), t.fg2))
        let anim = STGAnimation.allCases.map { a -> UIView in
            let b = PillButton(title: a.title, height: 34)
            b.isOn = s.animation == a
            b.addAction { Settings.shared.animation = a }
            return b
        }
        stack.addArrangedSubview(pillGrid(anim, columns: 4))
    }
}
