import UIKit

/// Base de todas las pantallas: fondo STG a pantalla completa (incluida la zona del notch) y una columna con scroll.
class BaseViewController: UIViewController {
    let background = STGBackgroundView()
    let scroll = UIScrollView()
    let stack = UIStackView()

    override var preferredStatusBarStyle: UIStatusBarStyle { Theme.current.statusBar }

    override func viewDidLoad() {
        super.viewDidLoad()
        background.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(background)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        scroll.backgroundColor = .clear
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            background.topAnchor.constraint(equalTo: view.topAnchor),
            background.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 640)
        ])
        // En pantallas angostas ocupa todo el ancho; en iPad se limita a 640 pt centrado.
        let fill = stack.widthAnchor.constraint(equalTo: view.safeAreaLayoutGuide.widthAnchor, constant: -40)
        fill.priority = UILayoutPriority(999)
        fill.isActive = true
        NotificationCenter.default.addObserver(self, selector: #selector(themeChanged), name: Settings.changed, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc func themeChanged() {
        setNeedsStatusBarAppearanceUpdate()
        applyTheme()
    }

    /// Las pantallas repintan aquí sus textos al cambiar el tema.
    func applyTheme() {}

    func makeTitle(_ text: String) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = Fonts.title(32)
        return l
    }

    func makeSection(_ text: String) -> UILabel {
        let l = UILabel()
        l.text = text.uppercased()
        l.font = Fonts.body(13, .semibold)
        return l
    }

    /// Cuadrícula de píldoras con `columns` columnas.
    func pillGrid(_ items: [UIView], columns: Int) -> UIView {
        let v = UIStackView()
        v.axis = .vertical; v.spacing = 8
        var i = 0
        while i < items.count {
            let row = UIStackView()
            row.axis = .horizontal; row.spacing = 8; row.distribution = .fillEqually
            for j in 0..<columns { row.addArrangedSubview(i + j < items.count ? items[i + j] : UIView()) }
            v.addArrangedSubview(row)
            i += columns
        }
        return v
    }

    /// Tarjeta de cristal que envuelve una vista.
    func glassCard(_ content: UIView, padding: UIEdgeInsets = UIEdgeInsets(top: 4, left: 14, bottom: 4, right: 14)) -> GlassView {
        let card = GlassView()
        content.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor, constant: padding.left),
            content.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor, constant: -padding.right),
            content.topAnchor.constraint(equalTo: card.contentView.topAnchor, constant: padding.top),
            content.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor, constant: -padding.bottom)
        ])
        return card
    }

    /// Fila con título, explicación y un interruptor.
    func toggleRow(_ title: String, _ subtitle: String, _ value: Bool, _ onChange: @escaping (Bool) -> Void) -> (UIView, UILabel, UILabel, UISwitch) {
        let t = UILabel(), st = UILabel()
        t.text = title; t.font = Fonts.body(16, .semibold); t.numberOfLines = 0
        st.text = subtitle; st.font = Fonts.body(12); st.numberOfLines = 0
        let texts = UIStackView(arrangedSubviews: [t, st])
        texts.axis = .vertical; texts.spacing = 2
        let sw = UISwitch()
        sw.isOn = value
        sw.onTintColor = Theme.accent
        sw.addAction(for: .valueChanged) { [weak sw] in onChange(sw?.isOn ?? false) }
        sw.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [texts, sw])
        row.axis = .horizontal; row.spacing = 12; row.alignment = .center
        row.isLayoutMarginsRelativeArrangement = true
        row.layoutMargins = UIEdgeInsets(top: 10, left: 0, bottom: 10, right: 0)
        return (row, t, st, sw)
    }

    /// Fila tocable con título y detalle, para menús.
    func menuRow(_ title: String, _ detail: String, action: @escaping () -> Void) -> (UIControl, UILabel, UILabel) {
        let c = UIControl()
        let t = UILabel(), d = UILabel(), chevron = UILabel()
        t.text = title; t.font = Fonts.body(16, .semibold)
        d.text = detail; d.font = Fonts.body(12); d.numberOfLines = 0
        chevron.text = "›"; chevron.font = Fonts.body(24)
        chevron.textColor = Theme.current.fg3
        let texts = UIStackView(arrangedSubviews: [t, d])
        texts.axis = .vertical; texts.spacing = 2
        let row = UIStackView(arrangedSubviews: [texts, chevron])
        row.spacing = 10; row.alignment = .center
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: c.leadingAnchor), row.trailingAnchor.constraint(equalTo: c.trailingAnchor),
            row.topAnchor.constraint(equalTo: c.topAnchor, constant: 12), row.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -12)
        ])
        c.addAction(action)
        return (c, t, d)
    }
}

// MARK: - Acciones con closures (iOS 12 no tiene UIAction)

private final class ClosureTarget: NSObject {
    let handler: () -> Void
    init(_ handler: @escaping () -> Void) { self.handler = handler }
    @objc func fire() { handler() }
}

private var closureTargetsKey: UInt8 = 0

extension UIControl {
    func addAction(for events: UIControl.Event = .touchUpInside, _ handler: @escaping () -> Void) {
        let target = ClosureTarget(handler)
        addTarget(target, action: #selector(ClosureTarget.fire), for: events)
        var list = objc_getAssociatedObject(self, &closureTargetsKey) as? [ClosureTarget] ?? []
        list.append(target)
        objc_setAssociatedObject(self, &closureTargetsKey, list, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
}

extension UIViewController {
    /// Aviso breve en la parte baja de la pantalla.
    func toast(_ text: String) {
        view.subviews.filter { $0.tag == 9191 }.forEach { $0.removeFromSuperview() }
        let box = UIView()
        box.tag = 9191
        box.backgroundColor = Theme.accent
        box.layer.cornerRadius = 16
        box.translatesAutoresizingMaskIntoConstraints = false
        let l = UILabel()
        l.text = text
        l.font = Fonts.body(14, .semibold)
        l.textColor = UIColor(hex: 0x0B0B0D)
        l.numberOfLines = 0
        l.textAlignment = .center
        l.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(l)
        view.addSubview(box)
        NSLayoutConstraint.activate([
            l.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
            l.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
            l.topAnchor.constraint(equalTo: box.topAnchor, constant: 7),
            l.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -7),
            box.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            box.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            box.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24)
        ])
        box.alpha = 0
        let wait = min(1.6 + Double(text.count) * 0.03, 4.5)
        UIView.animate(withDuration: 0.2, animations: { box.alpha = 1 }) { _ in
            UIView.animate(withDuration: 0.3, delay: wait, options: [], animations: { box.alpha = 0 }) { _ in box.removeFromSuperview() }
        }
    }

    /// El controlador de más arriba para presentar algo encima.
    var topMost: UIViewController {
        var v: UIViewController = self
        while let p = v.presentedViewController { v = p }
        return v
    }
}

func iconButton(_ image: UIImage, size: CGFloat = 44) -> UIButton {
    let b = UIButton(type: .system)
    b.setImage(image, for: .normal)
    b.translatesAutoresizingMaskIntoConstraints = false
    b.widthAnchor.constraint(equalToConstant: size).isActive = true
    b.heightAnchor.constraint(equalToConstant: size).isActive = true
    return b
}

/// Botón redondo de cristal con un ícono (para encima del video o del fondo).
func roundButton(_ image: UIImage, size: CGFloat = 44, dark: Bool = false) -> UIButton {
    let b = iconButton(image, size: size)
    b.layer.cornerRadius = size / 2
    b.backgroundColor = dark ? UIColor(white: 0, alpha: 0.4) : Theme.current.glass2
    b.layer.borderWidth = 1 / UIScreen.main.scale
    b.layer.borderColor = dark ? UIColor(white: 1, alpha: 0.2).cgColor : Theme.current.line.cgColor
    b.tintColor = dark ? .white : Theme.current.fg
    return b
}

// MARK: - Íconos (dibujados a mano: iOS 12 no tiene SF Symbols)

extension Icons {
    static func filled(size: CGFloat = 24, draw: (UIBezierPath) -> Void) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { _ in
            let p = UIBezierPath()
            UIContext.scale(size / 24)
            draw(p)
            UIColor.black.setFill()
            p.fill()
        }.withRenderingMode(.alwaysTemplate)
    }
    private static func tri(_ p: UIBezierPath, x: CGFloat, w: CGFloat, top: CGFloat = 5, bottom: CGFloat = 19) {
        let mid = (top + bottom) / 2
        p.move(to: CGPoint(x: x, y: top)); p.addLine(to: CGPoint(x: x + w, y: mid)); p.addLine(to: CGPoint(x: x, y: bottom)); p.close()
    }
    static func mirrored(_ img: UIImage) -> UIImage {
        UIGraphicsImageRenderer(size: img.size).image { ctx in
            ctx.cgContext.translateBy(x: img.size.width, y: 0); ctx.cgContext.scaleBy(x: -1, y: 1)
            img.draw(at: .zero)
        }.withRenderingMode(.alwaysTemplate)
    }

    static func play(_ size: CGFloat = 24) -> UIImage { filled(size: size) { p in
        p.move(to: CGPoint(x: 7, y: 4.5)); p.addLine(to: CGPoint(x: 19.5, y: 12)); p.addLine(to: CGPoint(x: 7, y: 19.5)); p.close()
    } }
    static func pause(_ size: CGFloat = 24) -> UIImage { filled(size: size) { p in
        p.append(UIBezierPath(roundedRect: CGRect(x: 6, y: 4.5, width: 4.2, height: 15), cornerRadius: 1.2))
        p.append(UIBezierPath(roundedRect: CGRect(x: 13.8, y: 4.5, width: 4.2, height: 15), cornerRadius: 1.2))
    } }
    static func playPause(_ size: CGFloat = 24) -> UIImage { filled(size: size) { p in
        tri(p, x: 2, w: 10, top: 6, bottom: 18)
        p.append(UIBezierPath(roundedRect: CGRect(x: 14, y: 6, width: 3, height: 12), cornerRadius: 0.8))
        p.append(UIBezierPath(roundedRect: CGRect(x: 19.5, y: 6, width: 3, height: 12), cornerRadius: 0.8))
    } }
    static func nextChapter(_ size: CGFloat = 24) -> UIImage { filled(size: size) { p in
        tri(p, x: 4, w: 12, top: 6, bottom: 18)
        p.append(UIBezierPath(roundedRect: CGRect(x: 17, y: 6, width: 2.6, height: 12), cornerRadius: 1))
    } }
    static func previousChapter(_ size: CGFloat = 24) -> UIImage { mirrored(nextChapter(size)) }

    /// Flecha circular con el número 15 (adelantar o regresar 15 s).
    static func skip(_ forward: Bool, size: CGFloat = 30) -> UIImage {
        let img = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { _ in
            UIContext.scale(size / 24)
            let p = UIBezierPath(arcCenter: CGPoint(x: 12, y: 12.5), radius: 8.5, startAngle: -.pi * 0.35, endAngle: -.pi * 0.62 + 2 * .pi, clockwise: true)
            p.lineWidth = 1.8; p.lineCapStyle = .round
            UIColor.black.setStroke(); p.stroke()
            let h = UIBezierPath()
            h.move(to: CGPoint(x: 8.2, y: 1.5)); h.addLine(to: CGPoint(x: 11.6, y: 4.2)); h.addLine(to: CGPoint(x: 8, y: 6.6))
            h.lineWidth = 1.8; h.lineCapStyle = .round; h.lineJoinStyle = .round; h.stroke()
            let s = NSAttributedString(string: "15", attributes: [.font: UIFont.systemFont(ofSize: 7.5, weight: .bold), .foregroundColor: UIColor.black])
            let sz = s.size()
            s.draw(at: CGPoint(x: 12 - sz.width / 2, y: 12.8 - sz.height / 2))
        }.withRenderingMode(.alwaysTemplate)
        return forward ? mirrored(img) : img
    }

    static var close: UIImage { image { p in
        p.move(to: CGPoint(x: 6, y: 6)); p.addLine(to: CGPoint(x: 18, y: 18))
        p.move(to: CGPoint(x: 18, y: 6)); p.addLine(to: CGPoint(x: 6, y: 18))
    } }
    static var chevronDown: UIImage { image { p in
        p.move(to: CGPoint(x: 6, y: 9)); p.addLine(to: CGPoint(x: 12, y: 15)); p.addLine(to: CGPoint(x: 18, y: 9))
    } }
    static var chevronLeft: UIImage { image { p in
        p.move(to: CGPoint(x: 15, y: 5)); p.addLine(to: CGPoint(x: 8, y: 12)); p.addLine(to: CGPoint(x: 15, y: 19))
    } }
    static var share: UIImage { image { p in
        p.move(to: CGPoint(x: 12, y: 14)); p.addLine(to: CGPoint(x: 12, y: 3))
        p.move(to: CGPoint(x: 8, y: 7)); p.addLine(to: CGPoint(x: 12, y: 3)); p.addLine(to: CGPoint(x: 16, y: 7))
        p.move(to: CGPoint(x: 7, y: 10)); p.addLine(to: CGPoint(x: 5, y: 10)); p.addLine(to: CGPoint(x: 5, y: 21))
        p.addLine(to: CGPoint(x: 19, y: 21)); p.addLine(to: CGPoint(x: 19, y: 10)); p.addLine(to: CGPoint(x: 17, y: 10))
    } }
    static var airplay: UIImage { image { p in
        p.move(to: CGPoint(x: 6, y: 17)); p.addLine(to: CGPoint(x: 4, y: 17)); p.addLine(to: CGPoint(x: 4, y: 5))
        p.addLine(to: CGPoint(x: 20, y: 5)); p.addLine(to: CGPoint(x: 20, y: 17)); p.addLine(to: CGPoint(x: 18, y: 17))
        p.move(to: CGPoint(x: 12, y: 15)); p.addLine(to: CGPoint(x: 17, y: 21)); p.addLine(to: CGPoint(x: 7, y: 21)); p.close()
    } }
    static var chapters: UIImage { image { p in
        for y in [6, 12, 18] as [CGFloat] {
            p.move(to: CGPoint(x: 9, y: y)); p.addLine(to: CGPoint(x: 20, y: y))
            p.append(UIBezierPath(ovalIn: CGRect(x: 3.5, y: y - 1.5, width: 3, height: 3)))
        }
    } }
    static var subtitles: UIImage { image { p in
        p.append(UIBezierPath(roundedRect: CGRect(x: 3, y: 5, width: 18, height: 14), cornerRadius: 3))
        p.move(to: CGPoint(x: 7, y: 13)); p.addLine(to: CGPoint(x: 11, y: 13))
        p.move(to: CGPoint(x: 13, y: 13)); p.addLine(to: CGPoint(x: 17, y: 13))
        p.move(to: CGPoint(x: 7, y: 16)); p.addLine(to: CGPoint(x: 14, y: 16))
    } }
    static var fit: UIImage { image { p in
        p.append(UIBezierPath(roundedRect: CGRect(x: 3, y: 6, width: 18, height: 12), cornerRadius: 2))
        p.move(to: CGPoint(x: 8, y: 10)); p.addLine(to: CGPoint(x: 8, y: 14))
        p.move(to: CGPoint(x: 16, y: 10)); p.addLine(to: CGPoint(x: 16, y: 14))
    } }
    static var fill: UIImage { image { p in
        p.move(to: CGPoint(x: 3, y: 9)); p.addLine(to: CGPoint(x: 3, y: 4)); p.addLine(to: CGPoint(x: 8, y: 4))
        p.move(to: CGPoint(x: 16, y: 4)); p.addLine(to: CGPoint(x: 21, y: 4)); p.addLine(to: CGPoint(x: 21, y: 9))
        p.move(to: CGPoint(x: 21, y: 15)); p.addLine(to: CGPoint(x: 21, y: 20)); p.addLine(to: CGPoint(x: 16, y: 20))
        p.move(to: CGPoint(x: 8, y: 20)); p.addLine(to: CGPoint(x: 3, y: 20)); p.addLine(to: CGPoint(x: 3, y: 15))
    } }
    static var cloud: UIImage { image { p in
        p.move(to: CGPoint(x: 7, y: 18))
        p.addArc(withCenter: CGPoint(x: 7, y: 14), radius: 4, startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true)
        p.addArc(withCenter: CGPoint(x: 12, y: 10), radius: 5, startAngle: .pi, endAngle: -0.15, clockwise: true)
        p.addArc(withCenter: CGPoint(x: 17.5, y: 14), radius: 4, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: true)
        p.close()
    } }
    static var download: UIImage { image { p in
        p.move(to: CGPoint(x: 12, y: 3)); p.addLine(to: CGPoint(x: 12, y: 15))
        p.move(to: CGPoint(x: 7, y: 10)); p.addLine(to: CGPoint(x: 12, y: 15)); p.addLine(to: CGPoint(x: 17, y: 10))
        p.move(to: CGPoint(x: 5, y: 20)); p.addLine(to: CGPoint(x: 19, y: 20))
    } }
    static var plus: UIImage { image { p in
        p.move(to: CGPoint(x: 12, y: 5)); p.addLine(to: CGPoint(x: 12, y: 19))
        p.move(to: CGPoint(x: 5, y: 12)); p.addLine(to: CGPoint(x: 19, y: 12))
    } }
    static var carousel: UIImage { image { p in
        p.append(UIBezierPath(roundedRect: CGRect(x: 8, y: 6, width: 8, height: 12), cornerRadius: 1.5))
        p.move(to: CGPoint(x: 3, y: 8)); p.addLine(to: CGPoint(x: 6, y: 9)); p.addLine(to: CGPoint(x: 6, y: 15)); p.addLine(to: CGPoint(x: 3, y: 16))
        p.move(to: CGPoint(x: 21, y: 8)); p.addLine(to: CGPoint(x: 18, y: 9)); p.addLine(to: CGPoint(x: 18, y: 15)); p.addLine(to: CGPoint(x: 21, y: 16))
    } }
    static var video: UIImage { image { p in
        p.append(UIBezierPath(roundedRect: CGRect(x: 3, y: 6, width: 13, height: 12), cornerRadius: 2))
        p.move(to: CGPoint(x: 16, y: 10)); p.addLine(to: CGPoint(x: 21, y: 7)); p.addLine(to: CGPoint(x: 21, y: 17)); p.addLine(to: CGPoint(x: 16, y: 14))
    } }
    static var wheel: UIImage { image { p in
        p.append(UIBezierPath(ovalIn: CGRect(x: 3, y: 3, width: 18, height: 18)))
        p.append(UIBezierPath(ovalIn: CGRect(x: 8.5, y: 8.5, width: 7, height: 7)))
    } }
    static var speaker: UIImage { image { p in
        p.move(to: CGPoint(x: 4, y: 9)); p.addLine(to: CGPoint(x: 8, y: 9)); p.addLine(to: CGPoint(x: 13, y: 5)); p.addLine(to: CGPoint(x: 13, y: 19))
        p.addLine(to: CGPoint(x: 8, y: 15)); p.addLine(to: CGPoint(x: 4, y: 15)); p.close()
        p.move(to: CGPoint(x: 16.5, y: 9)); p.addQuadCurve(to: CGPoint(x: 16.5, y: 15), controlPoint: CGPoint(x: 18.5, y: 12))
    } }
}
