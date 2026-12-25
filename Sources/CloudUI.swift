import UIKit

// MARK: - Videos en la nube

final class CloudViewController: BaseViewController, UITextFieldDelegate {
    private var fields: [CloudKind: UITextField] = [:]
    private var openKeys = Set<CloudKind>()

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: CloudStore.changed, object: nil)
        rebuild()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        rebuild()
    }

    @objc private func changed() { if view.window != nil, !(fields.values.contains { $0.isFirstResponder }) { rebuild() } }
    override func applyTheme() { rebuild() }

    private func label(_ text: String, _ font: UIFont, _ color: UIColor, lines: Int = 0) -> UILabel {
        let l = UILabel(); l.text = text; l.font = font; l.textColor = color; l.numberOfLines = lines; return l
    }

    private func rebuild() {
        let theme = Theme.current
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        fields.removeAll()
        let title = label("Nube", Fonts.title(32), theme.fg, lines: 2)
        stack.addArrangedSubview(title)
        stack.addArrangedSubview(label("Conecta una carpeta con videos (MP4, M4V o MOV). Aparecen en tu biblioteca con una nube y se ven directo, sin descargarlos. Si quieres verlos sin internet, márcalos «Dejar sin conexión».", Fonts.body(13), theme.fg2))

        // Cuentas conectadas
        let store = CloudStore.shared
        if !store.accounts.isEmpty {
            let s = makeSection("Cuentas conectadas"); s.textColor = theme.fg2
            stack.setCustomSpacing(22, after: stack.arrangedSubviews.last!)
            stack.addArrangedSubview(s)
            for a in store.accounts { stack.addArrangedSubview(accountCard(a)) }
        }

        // Agregar
        let add = makeSection("Agregar cuenta"); add.textColor = theme.fg2
        stack.setCustomSpacing(22, after: stack.arrangedSubviews.last!)
        stack.addArrangedSubview(add)
        var pills: [UIView] = []
        for k in CloudKind.allCases {
            let p = PillButton(title: k.title, height: 40)
            p.addAction { [weak self] in self?.connect(k) }
            pills.append(p)
        }
        stack.addArrangedSubview(pillGrid(pills, columns: 2))
        stack.addArrangedSubview(label("WebDAV sirve para Nextcloud, ownCloud, discos en red (Synology, QNAP…), Box y otros: solo pide dirección, usuario y contraseña.", Fonts.body(12), theme.fg3))

        // Espacio
        let sp = makeSection("Espacio en el equipo"); sp.textColor = theme.fg2
        stack.setCustomSpacing(22, after: stack.arrangedSubviews.last!)
        stack.addArrangedSubview(sp)
        stack.addArrangedSubview(spaceCard())

        // Clave: solo aparece si el servicio elegido todavía no trae la suya.
        func shown(_ k: CloudKind) -> Bool { openKeys.contains(k) || !CloudKeys.custom(k).isEmpty }
        if CloudKind.allCases.contains(where: { $0.usesOAuth && shown($0) }) {
            let k = makeSection("Clave del servicio"); k.textColor = theme.fg2
            stack.setCustomSpacing(22, after: stack.arrangedSubviews.last!)
            stack.addArrangedSubview(k)
        }
        if shown(.dropbox) { stack.addArrangedSubview(keyCard(.dropbox, steps: [
            "Entra a dropbox.com/developers/apps › «Create app».",
            "Elige «Scoped access» y «Full Dropbox»; ponle cualquier nombre.",
            "Pestaña «Permissions»: marca files.metadata.read y files.content.read › «Submit».",
            "Pestaña «Settings», en «Redirect URIs» agrega:  videovox://dropbox",
            "Copia la «App key» y pégala aquí."
        ], link: "https://www.dropbox.com/developers/apps", placeholder: "App key")) }
        if shown(.gdrive) { stack.addArrangedSubview(keyCard(.gdrive, steps: [
            "Entra a console.cloud.google.com y crea un proyecto.",
            "Busca «Google Drive API» y dale «Habilitar».",
            "En «Google Auth Platform»: tipo «Externo», tu nombre y correo; en «Público» agrégate como usuario de prueba.",
            "En «Clientes» › «Crear cliente» › tipo «iOS», ID del paquete:  mx.mikescustoms.videovox",
            "Copia el «ID de cliente» y pégalo aquí.",
            "Importante: en «Público» toca «Publicar app». Si se queda «en prueba», Google te pide volver a entrar cada 7 días. Al iniciar sesión saldrá «app no verificada»: toca «Avanzado › Ir a VideoVox»; es normal para apps personales."
        ], link: "https://console.cloud.google.com/apis/library/drive.googleapis.com", placeholder: "Client ID (…apps.googleusercontent.com)")) }
        if shown(.onedrive) { stack.addArrangedSubview(keyCard(.onedrive, steps: [
            "Entra a portal.azure.com › «Registros de aplicaciones» › «Nuevo registro».",
            "Tipo de cuenta: «Solo cuentas personales de Microsoft».",
            "URI de redirección: plataforma «Cliente público/nativo (móvil y escritorio)» con  videovox://onedrive",
            "«Registrar» y copia el «Id. de aplicación (cliente)»; pégalo aquí."
        ], link: "https://portal.azure.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade", placeholder: "Application (client) ID")) }
    }

    // MARK: Tarjetas

    private func accountCard(_ a: CloudAccount) -> UIView {
        let theme = Theme.current
        let store = CloudStore.shared
        let head = label(a.kind.title, Fonts.body(16, .semibold), theme.fg, lines: 1)
        let who = label(a.label, Fonts.body(12), theme.fg2, lines: 1)
        let folder = label(a.rootName.isEmpty ? "Carpeta: aún no eliges (toca «Carpeta»)" : "Carpeta: \(a.rootName)", Fonts.body(13), theme.fg)
        var info = "\(a.count) videos"
        if let d = a.lastSync {
            let f = DateFormatter(); f.dateStyle = .short; f.timeStyle = .short
            info += " · revisada \(f.string(from: d))"
        }
        let infoLabel = label(info, Fonts.body(12), theme.fg3)
        let v = UIStackView(arrangedSubviews: [head, who, folder, infoLabel]); v.axis = .vertical; v.spacing = 3
        if let st = store.status[a.id] {
            let s = label(st, Fonts.body(12, .semibold), theme.accentText)
            v.addArrangedSubview(s)
        }
        let sync = PillButton(title: store.syncing.contains(a.id) ? "Revisando…" : "Sincronizar", height: 34)
        sync.isOn = true
        sync.addAction { [weak self] in
            guard !CloudStore.shared.syncing.contains(a.id) else { return }
            if a.rootName.isEmpty { self?.pickFolder(a); return }
            CloudStore.shared.sync(a.id)
        }
        let folderB = PillButton(title: "Carpeta", height: 34)
        folderB.addAction { [weak self] in self?.pickFolder(a) }
        let remove = PillButton(title: "Quitar", height: 34)
        remove.addAction { [weak self] in self?.confirmRemove(a) }
        let row = UIStackView(arrangedSubviews: [sync, folderB, remove]); row.spacing = 8; row.distribution = .fillEqually
        v.addArrangedSubview(row)
        v.setCustomSpacing(10, after: v.arrangedSubviews[v.arrangedSubviews.count - 2])
        return glassCard(v, padding: UIEdgeInsets(top: 12, left: 14, bottom: 12, right: 14))
    }

    private func spaceCard() -> UIView {
        let theme = Theme.current
        let u = CloudStore.shared.offlineUsage()
        let fmt = ByteCountFormatter(); fmt.countStyle = .file
        let a = label("Sin conexión: \(u.count) videos · \(fmt.string(fromByteCount: u.bytes))", Fonts.body(15, .semibold), theme.fg)
        let b = label("Lo que ves directo de la nube no ocupa espacio. Solo lo que marcas «Dejar sin conexión» se guarda en el equipo.", Fonts.body(12), theme.fg2)
        let v = UIStackView(arrangedSubviews: [a, b]); v.axis = .vertical; v.spacing = 4
        let n = CloudStore.shared.downloading.count
        if n > 0 { v.addArrangedSubview(label("Descargando \(n) video\(n == 1 ? "" : "s")…", Fonts.body(12, .semibold), theme.accentText)) }
        let clear = PillButton(title: "Borrar todo lo sin conexión", height: 36)
        clear.addAction { [weak self] in
            let al = UIAlertController(title: "¿Borrar las descargas?", message: "Los videos siguen en tu nube; solo se libera espacio en el equipo.", preferredStyle: .alert)
            al.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
            al.addAction(UIAlertAction(title: "Borrar", style: .destructive) { _ in CloudStore.shared.removeAllOffline(); self?.toast("Espacio liberado.") })
            self?.present(al, animated: true)
        }
        v.addArrangedSubview(clear)
        v.setCustomSpacing(10, after: b)
        return glassCard(v, padding: UIEdgeInsets(top: 12, left: 14, bottom: 12, right: 14))
    }

    private func keyCard(_ k: CloudKind, steps: [String], link: String, placeholder: String) -> UIView {
        let theme = Theme.current
        let has = !CloudKeys.key(k).isEmpty
        let head = UIControl()
        let t = label("\(k.title)  \(has ? "✓ clave lista" : "· falta clave")", Fonts.body(15, .semibold), theme.fg, lines: 1)
        let chev = label(openKeys.contains(k) ? "▾" : "▸", Fonts.body(15), theme.fg3, lines: 1)
        let hs = UIStackView(arrangedSubviews: [t, chev]); hs.isUserInteractionEnabled = false; hs.translatesAutoresizingMaskIntoConstraints = false
        head.addSubview(hs)
        NSLayoutConstraint.activate([hs.leadingAnchor.constraint(equalTo: head.leadingAnchor), hs.trailingAnchor.constraint(equalTo: head.trailingAnchor),
                                     hs.topAnchor.constraint(equalTo: head.topAnchor, constant: 4), hs.bottomAnchor.constraint(equalTo: head.bottomAnchor, constant: -4)])
        head.addAction { [weak self] in
            guard let s = self else { return }
            if s.openKeys.contains(k) { s.openKeys.remove(k) } else { s.openKeys.insert(k) }
            s.rebuild()
        }
        let v = UIStackView(arrangedSubviews: [head]); v.axis = .vertical; v.spacing = 8
        if openKeys.contains(k) || !has {
            for (i, s) in steps.enumerated() { v.addArrangedSubview(label("\(i + 1). \(s)", Fonts.body(12), theme.fg2)) }
            let f = UITextField()
            f.text = CloudKeys.custom(k)
            f.placeholder = placeholder
            f.font = UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
            f.autocapitalizationType = .none; f.autocorrectionType = .no; f.clearButtonMode = .whileEditing; f.returnKeyType = .done
            f.delegate = self
            f.textColor = theme.fg; f.backgroundColor = theme.glass2
            f.layer.cornerRadius = 9; f.layer.borderWidth = 1 / UIScreen.main.scale; f.layer.borderColor = theme.line.cgColor
            f.keyboardAppearance = theme.dark ? .dark : .light
            f.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 10)); f.leftViewMode = .always
            f.heightAnchor.constraint(equalToConstant: 38).isActive = true
            f.addAction(for: .editingChanged) { [weak f] in
                let text = f?.text ?? ""
                switch k { case .dropbox: CloudKeys.dropbox = text; case .gdrive: CloudKeys.google = text; case .onedrive: CloudKeys.microsoft = text; case .webdav: break }
            }
            fields[k] = f
            let open = UIButton(type: .system)
            open.setTitle("Abrir la página ›", for: .normal)
            open.titleLabel?.font = Fonts.body(13, .semibold)
            open.contentHorizontalAlignment = .left
            open.tintColor = theme.accentText
            open.addAction { if let u = URL(string: link) { UIApplication.shared.open(u) } }
            v.addArrangedSubview(f)
            v.addArrangedSubview(open)
        }
        return glassCard(v, padding: UIEdgeInsets(top: 10, left: 14, bottom: 8, right: 14))
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool { textField.resignFirstResponder(); rebuild(); return true }

    // MARK: Conectar

    private func connect(_ k: CloudKind) {
        if k == .webdav { connectWebDAV(); return }
        guard !CloudKeys.key(k).isEmpty else {
            openKeys.insert(k)
            rebuild()
            toast("\(k.title) pide registrar la app una vez. Los pasos están abajo.")
            return
        }
        CloudAuth.shared.signIn(k, from: self) { [weak self] res in
            guard let self = self else { return }
            switch res {
            case .failure(let e):
                if case CloudError.cancelled = e { return }
                self.toast("No se pudo conectar: " + ((e as? LocalizedError)?.errorDescription ?? e.localizedDescription))
            case .success(let secret):
                let acc = CloudAccount(id: UUID().uuidString, kind: k, label: k.title, rootId: "", rootName: "", serverURL: nil, user: nil, lastSync: nil, count: 0)
                CloudStore.shared.add(acc, secret: secret)
                CloudClient(acc).whoAmI { name in
                    guard let name = name else { return }
                    DispatchQueue.main.async {
                        if var a = CloudStore.shared.account(acc.id) { a.label = name; CloudStore.shared.update(a) }
                    }
                }
                self.pickFolder(acc)
            }
        }
    }

    private func connectWebDAV() {
        let a = UIAlertController(title: "WebDAV", message: "Dirección del servidor (en Nextcloud: Ajustes de Archivos › WebDAV), tu usuario y contraseña. En Nextcloud usa una «contraseña de aplicación».", preferredStyle: .alert)
        a.addTextField { $0.placeholder = "https://servidor/remote.php/dav/files/usuario/"; $0.keyboardType = .URL; $0.autocapitalizationType = .none; $0.autocorrectionType = .no }
        a.addTextField { $0.placeholder = "Usuario"; $0.autocapitalizationType = .none; $0.autocorrectionType = .no }
        a.addTextField { $0.placeholder = "Contraseña"; $0.isSecureTextEntry = true }
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        a.addAction(UIAlertAction(title: "Conectar", style: .default) { [weak self, weak a] _ in
            guard let self = self, let f = a?.textFields else { return }
            var url = (f[0].text ?? "").trimmingCharacters(in: .whitespaces)
            if !url.isEmpty, !url.hasPrefix("http") { url = "https://" + url }
            if !url.hasSuffix("/") { url += "/" }
            guard URL(string: url) != nil, !url.isEmpty else { self.toast("Esa dirección no es válida."); return }
            let user = f[1].text ?? ""
            let acc = CloudAccount(id: UUID().uuidString, kind: .webdav, label: "\(user) · \(URL(string: url)?.host ?? url)", rootId: "", rootName: "",
                                   serverURL: url, user: user, lastSync: nil, count: 0)
            CloudStore.shared.add(acc, secret: CloudSecret(access: nil, refresh: nil, expiry: nil, password: f[2].text ?? ""))
            CloudClient(acc).list("") { res in
                DispatchQueue.main.async {
                    switch res {
                    case .success: self.pickFolder(acc)
                    case .failure(let e):
                        CloudStore.shared.remove(acc.id)
                        self.toast("No se pudo entrar: " + ((e as? LocalizedError)?.errorDescription ?? e.localizedDescription))
                    }
                }
            }
        })
        present(a, animated: true)
    }

    private func pickFolder(_ a: CloudAccount) {
        let vc = CloudFolderPickerViewController(account: a, folderId: "", path: "", name: a.kind.title) { [weak self] id, name in
            guard let self = self, var acc = CloudStore.shared.account(a.id) else { return }
            acc.rootId = id
            acc.rootName = name
            CloudStore.shared.update(acc)
            self.navigationController?.popToViewController(self, animated: true)
            CloudStore.shared.sync(acc.id)
            self.toast("Leyendo la carpeta «\(name)». Los videos van apareciendo en tu biblioteca.")
        }
        navigationController?.pushViewController(vc, animated: true)
    }

    private func confirmRemove(_ a: CloudAccount) {
        let al = UIAlertController(title: "Quitar \(a.kind.title)", message: "Sus videos salen de tu biblioteca y se borran las descargas. En tu nube no se toca nada.", preferredStyle: .alert)
        al.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        al.addAction(UIAlertAction(title: "Quitar", style: .destructive) { _ in CloudStore.shared.remove(a.id) })
        present(al, animated: true)
    }
}

// MARK: - Elegir carpeta

final class CloudFolderPickerViewController: BaseViewController {
    private let account: CloudAccount
    private let folderId: String
    private let path: String
    private let name: String
    private let onPick: (String, String) -> Void
    private let status = UILabel()
    private let list = UIStackView()
    private var card: UIView?

    init(account: CloudAccount, folderId: String, path: String, name: String, onPick: @escaping (String, String) -> Void) {
        self.account = account; self.folderId = folderId; self.path = path; self.name = name; self.onPick = onPick
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let theme = Theme.current
        let backB = PillButton(title: "‹ Atrás", height: 36)
        backB.addAction { [weak self] in self?.navigationController?.popViewController(animated: true) }
        let backRow = UIStackView(arrangedSubviews: [backB, UIView()])
        stack.addArrangedSubview(backRow)
        let t = UILabel(); t.text = name; t.font = Fonts.title(26); t.numberOfLines = 2; t.textColor = theme.fg
        stack.addArrangedSubview(t)
        let hint = UILabel(); hint.font = Fonts.body(12); hint.numberOfLines = 0; hint.textColor = theme.fg2
        hint.text = "Entra a la carpeta donde guardas tus videos y toca «Usar esta carpeta». También se leen las subcarpetas. Tip: si las subcarpetas se llaman Películas, Series, Conciertos o Podcasts, VideoVox los acomoda solo."
        stack.addArrangedSubview(hint)
        let use = PillButton(title: "Usar esta carpeta", height: 42)
        use.isOn = true
        use.addAction { [weak self] in
            guard let s = self else { return }
            s.onPick(s.folderId, s.path.isEmpty ? "Toda la cuenta" : s.path)
        }
        stack.addArrangedSubview(use)
        status.font = Fonts.body(13); status.textColor = theme.fg3; status.numberOfLines = 0
        status.text = "Cargando…"
        stack.addArrangedSubview(status)
        list.axis = .vertical
        let c = glassCard(list)
        card = c
        stack.addArrangedSubview(c)
        load()
    }

    private func load() {
        CloudClient(account).list(folderId, parentPath: path) { [weak self] res in
            DispatchQueue.main.async { self?.show(res) }
        }
    }

    private func show(_ res: Result<[CloudEntry], Error>) {
        let theme = Theme.current
        switch res {
        case .failure(let e):
            status.text = "No se pudo abrir: " + ((e as? LocalizedError)?.errorDescription ?? e.localizedDescription)
        case .success(let items):
            let folders = items.filter { $0.isFolder }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            let vids = items.filter { !$0.isFolder && CloudStore.videoExtensions.contains(($0.name as NSString).pathExtension.lowercased()) }.count
            status.text = "\(folders.count) carpetas · \(vids) videos aquí mismo"
            card?.isHidden = folders.isEmpty
            for f in folders {
                let childPath = account.kind == .dropbox ? f.id : (path.isEmpty ? f.name : path + "/" + f.name)
                let (row, tl, dl) = menuRow(f.name, "") { [weak self] in
                    guard let s = self else { return }
                    let vc = CloudFolderPickerViewController(account: s.account, folderId: f.id, path: s.account.kind == .dropbox ? f.id : childPath,
                                                             name: f.name, onPick: s.onPick)
                    s.navigationController?.pushViewController(vc, animated: true)
                }
                tl.textColor = theme.fg; dl.isHidden = true
                list.addArrangedSubview(row)
            }
        }
    }
}
