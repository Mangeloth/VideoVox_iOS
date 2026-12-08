import UIKit

/// Superficie de cristal: desenfoque del fondo + tinte + borde fino.
/// En modo ligero no desenfoca (es lo más pesado para el iPhone 6 y el iPad mini 2) y usa un relleno translúcido.
class GlassView: UIView {
    let contentView = UIView()
    private let blur = UIVisualEffectView(effect: nil)
    private let tint = UIView()
    var cornerRadius: CGFloat = 18 { didSet { applyCorners() } }

    init(cornerRadius: CGFloat = 18) {
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)
        for v in [blur, tint, contentView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
            NSLayoutConstraint.activate([
                v.leadingAnchor.constraint(equalTo: leadingAnchor), v.trailingAnchor.constraint(equalTo: trailingAnchor),
                v.topAnchor.constraint(equalTo: topAnchor), v.bottomAnchor.constraint(equalTo: bottomAnchor)
            ])
        }
        tint.isUserInteractionEnabled = false
        blur.isUserInteractionEnabled = false
        clipsToBounds = true
        layer.borderWidth = 1 / UIScreen.main.scale
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: Settings.changed, object: nil)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }
    deinit { NotificationCenter.default.removeObserver(self) }

    private func applyCorners() { layer.cornerRadius = cornerRadius }

    @objc private func refresh() {
        let theme = Theme.current
        applyCorners()
        if Settings.shared.lite {
            blur.effect = nil
            tint.backgroundColor = theme.glassSolid
        } else {
            blur.effect = UIBlurEffect(style: theme.blurStyle)
            tint.backgroundColor = theme.glassTint
        }
        layer.borderColor = theme.line.cgColor
    }
}

/// Íconos dibujados a mano (iOS 12 no tiene SF Symbols).
enum Icons {
    static func image(size: CGFloat = 24, lineWidth: CGFloat = 2, draw: (UIBezierPath) -> Void) -> UIImage {
        let r = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return r.image { _ in
            let p = UIBezierPath()
            p.lineWidth = lineWidth
            p.lineCapStyle = .round
            p.lineJoinStyle = .round
            UIContext.scale(size / 24)
            draw(p)
            UIColor.black.setStroke()
            p.stroke()
        }.withRenderingMode(.alwaysTemplate)
    }

    static var home: UIImage {
        image { p in
            p.move(to: CGPoint(x: 3, y: 11)); p.addLine(to: CGPoint(x: 12, y: 4)); p.addLine(to: CGPoint(x: 21, y: 11))
            p.move(to: CGPoint(x: 5, y: 10)); p.addLine(to: CGPoint(x: 5, y: 20)); p.addLine(to: CGPoint(x: 19, y: 20)); p.addLine(to: CGPoint(x: 19, y: 10))
        }
    }
    static var library: UIImage {
        image { p in
            p.move(to: CGPoint(x: 4, y: 4)); p.addLine(to: CGPoint(x: 4, y: 20))
            p.move(to: CGPoint(x: 9, y: 4)); p.addLine(to: CGPoint(x: 9, y: 20))
            p.move(to: CGPoint(x: 14, y: 4.5)); p.addLine(to: CGPoint(x: 20, y: 19.5))
        }
    }
    static var settings: UIImage {
        image { p in
            p.move(to: CGPoint(x: 4, y: 7)); p.addLine(to: CGPoint(x: 13, y: 7))
            p.move(to: CGPoint(x: 19, y: 7)); p.addLine(to: CGPoint(x: 20, y: 7))
            p.move(to: CGPoint(x: 4, y: 17)); p.addLine(to: CGPoint(x: 7, y: 17))
            p.move(to: CGPoint(x: 13, y: 17)); p.addLine(to: CGPoint(x: 20, y: 17))
            p.append(UIBezierPath(ovalIn: CGRect(x: 14, y: 4, width: 4, height: 6)))
            p.append(UIBezierPath(ovalIn: CGRect(x: 8, y: 14, width: 4, height: 6)))
        }
    }
}

/// Pequeño ayudante para escalar el contexto de dibujo actual.
enum UIContext {
    static func scale(_ s: CGFloat) { UIGraphicsGetCurrentContext()?.scaleBy(x: s, y: s) }
}

/// Botón tipo píldora usado para opciones (paleta, animación, intensidad).
extension UIView {
    /// Para vistas acomodadas con `frame`: quita el modo de reglas automáticas y sus medidas fijas,
    /// que si no, mandan la vista a la esquina superior izquierda.
    func useFrames() {
        translatesAutoresizingMaskIntoConstraints = true
        NSLayoutConstraint.deactivate(constraints.filter { $0.firstItem === self && $0.secondItem == nil })
    }
}

final class PillButton: UIButton {
    var isOn = false { didSet { refresh() } }

    init(title: String, height: CGFloat = 36) {
        super.init(frame: .zero)
        setTitle(title, for: .normal)
        titleLabel?.font = Fonts.body(13, .semibold)
        layer.cornerRadius = height / 2
        contentEdgeInsets = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: height).isActive = true
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: Settings.changed, object: nil)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }
    deinit { NotificationCenter.default.removeObserver(self) }

    @objc func refresh() {
        let theme = Theme.current
        backgroundColor = isOn ? Theme.accent : theme.glass2
        setTitleColor(isOn ? UIColor(hex: 0x0B0B0D) : theme.fg, for: .normal)
    }
}
