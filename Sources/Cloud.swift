import UIKit
import AVFoundation
import AuthenticationServices
import CommonCrypto
import Security

// MARK: - Videos en la nube: Dropbox, Google Drive, OneDrive y WebDAV (Nextcloud, discos en red…)
//
// Idea: VideoVox guarda solo la lista de tus videos en la nube. Al tocar uno se reproduce
// directo desde la nube (streaming). Si lo dejas «sin conexión», se descarga completo.

enum CloudKind: String, Codable, CaseIterable {
    case dropbox, gdrive, onedrive, webdav
    var title: String {
        switch self {
        case .dropbox: return "Dropbox"
        case .gdrive: return "Google Drive"
        case .onedrive: return "OneDrive"
        case .webdav: return "WebDAV"
        }
    }
    var usesOAuth: Bool { self != .webdav }
}

struct CloudAccount: Codable {
    var id: String
    var kind: CloudKind
    var label: String
    var rootId: String          // carpeta elegida (ruta en Dropbox/WebDAV, id en Drive/OneDrive)
    var rootName: String
    var serverURL: String?      // WebDAV
    var user: String?           // WebDAV
    var lastSync: Date?
    var count: Int = 0
}

/// Un video en la nube.
struct CloudFile: Codable {
    var account: String
    var fileId: String
    var path: String            // ruta relativa a la carpeta elegida
    var name: String
    var size: Int64
    var modified: Date?
    var videoId: String { "c:\(account):\(fileId)" }
    var ext: String { (name as NSString).pathExtension.lowercased() }
}

struct CloudEntry {
    let id: String
    let name: String
    let isFolder: Bool
    let size: Int64
    let modified: Date?
    let path: String
}

// MARK: Llavero (contraseñas y permisos de acceso)

enum Keychain {
    static func set(_ data: Data?, for key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "videovox.cloud", kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
        guard let d = data else { return }
        var add = q
        add[kSecValueData as String] = d
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
    static func get(_ key: String) -> Data? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "videovox.cloud",
                                kSecAttrAccount as String: key, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }
}

struct CloudSecret: Codable {
    var access: String?
    var refresh: String?
    var expiry: Date?
    var password: String?
}

// MARK: Claves de cada servicio (las registra el usuario, gratis)

enum CloudKeys {
    static var dropbox: String {
        get { UserDefaults.standard.string(forKey: "cloudKeyDropbox") ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "cloudKeyDropbox") }
    }
    static var google: String {
        get { UserDefaults.standard.string(forKey: "cloudKeyGoogle") ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "cloudKeyGoogle") }
    }
    static var microsoft: String {
        get { UserDefaults.standard.string(forKey: "cloudKeyMicrosoft") ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "cloudKeyMicrosoft") }
    }
    // Claves públicas de la app (no son contraseñas). Con ellas puestas, el usuario solo inicia sesión con su cuenta.
    // Vacías = todavía no se registra la app en ese servicio y se pide la clave en la pantalla de la nube.
    private static let builtin: [CloudKind: String] = [.dropbox: "", .gdrive: "", .onedrive: ""]

    /// La que pegó el usuario (vacía si usa la de la app).
    static func custom(_ k: CloudKind) -> String {
        switch k { case .dropbox: return dropbox; case .gdrive: return google; case .onedrive: return microsoft; case .webdav: return "" }
    }
    static func key(_ k: CloudKind) -> String {
        let c = custom(k)
        return c.isEmpty ? (builtin[k] ?? "") : c
    }
    /// Google pide como dirección de regreso el id del cliente al revés.
    static var googleScheme: String {
        let id = key(.gdrive).replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
        return "com.googleusercontent.apps." + id
    }
    static func redirect(_ k: CloudKind) -> String {
        switch k {
        case .dropbox: return "videovox://dropbox"
        case .gdrive: return googleScheme + ":/oauth2redirect"
        case .onedrive: return "videovox://onedrive"
        case .webdav: return ""
        }
    }
    static func scheme(_ k: CloudKind) -> String { k == .gdrive ? googleScheme : "videovox" }
}

// MARK: Red

enum CloudError: Error, LocalizedError {
    case auth, http(Int), parse, cancelled, message(String)
    var errorDescription: String? {
        switch self {
        case .auth: return "Hay que volver a iniciar sesión."
        case .http(let c): return c == 401 || c == 403 ? "El servicio rechazó el acceso (\(c))." : "El servidor respondió \(c)."
        case .parse: return "Respuesta inesperada del servicio."
        case .cancelled: return "Cancelado."
        case .message(let m): return m
        }
    }
}

enum Net {
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.httpAdditionalHeaders = ["User-Agent": "VideoVox/1.0 (iOS)"]
        return URLSession(configuration: c)
    }()

    static func form(_ params: [String: String]) -> Data {
        var c = URLComponents()
        c.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        let s = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B") ?? ""
        return Data(s.utf8)
    }

    static func data(_ r: URLRequest, completion: @escaping (Result<Data, Error>) -> Void) {
        session.dataTask(with: r) { d, resp, err in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if let e = err { completion(.failure(e)); return }
            guard (200..<300).contains(code) || code == 207 else { completion(.failure(CloudError.http(code))); return }
            completion(.success(d ?? Data()))
        }.resume()
    }

    static func json(_ r: URLRequest, completion: @escaping (Result<[String: Any], Error>) -> Void) {
        data(r) { res in
            switch res {
            case .failure(let e): completion(.failure(e))
            case .success(let d):
                if let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] { completion(.success(o)) }
                else { completion(.failure(CloudError.parse)) }
            }
        }
    }
}

private let isoDate: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
}()
private let isoDateNoFrac = ISO8601DateFormatter()
private func parseDate(_ s: String?) -> Date? { guard let s = s else { return nil }; return isoDate.date(from: s) ?? isoDateNoFrac.date(from: s) }

// MARK: Inicio de sesión (OAuth con PKCE, sin secretos dentro de la app)

final class CloudAuth: NSObject {
    static let shared = CloudAuth()
    private var session: AnyObject?

    private static func random(_ n: Int) -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<n).map { _ in chars[Int.random(in: 0..<chars.count)] })
    }
    private static func challenge(_ verifier: String) -> String {
        let data = Data(verifier.utf8)
        var hash = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { _ = CC_SHA256($0.baseAddress, CC_LONG(data.count), &hash) }
        return Data(hash).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func tokenURL(_ k: CloudKind) -> URL {
        switch k {
        case .dropbox: return URL(string: "https://api.dropboxapi.com/oauth2/token")!
        case .gdrive: return URL(string: "https://oauth2.googleapis.com/token")!
        default: return URL(string: "https://login.microsoftonline.com/consumers/oauth2/v2.0/token")!
        }
    }

    /// Abre la página del servicio para que el usuario dé permiso. Devuelve los permisos de acceso.
    func signIn(_ k: CloudKind, from vc: UIViewController, completion: @escaping (Result<CloudSecret, Error>) -> Void) {
        let key = CloudKeys.key(k)
        let verifier = CloudAuth.random(64)
        let redirect = CloudKeys.redirect(k)
        var c: URLComponents
        var q: [String: String] = ["client_id": key, "response_type": "code", "redirect_uri": redirect,
                                   "code_challenge": CloudAuth.challenge(verifier), "code_challenge_method": "S256"]
        switch k {
        case .dropbox:
            c = URLComponents(string: "https://www.dropbox.com/oauth2/authorize")!
            q["token_access_type"] = "offline"
        case .gdrive:
            c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
            q["scope"] = "https://www.googleapis.com/auth/drive.readonly"
            q["access_type"] = "offline"
            q["prompt"] = "consent"
        default:
            c = URLComponents(string: "https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize")!
            q["scope"] = "Files.Read User.Read offline_access"
        }
        c.queryItems = q.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = c.url else { completion(.failure(CloudError.parse)); return }
        let handler: (URL?, Error?) -> Void = { [weak self] cb, err in
            self?.session = nil
            guard let cb = cb, let code = URLComponents(url: cb, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value else {
                let msg = cb.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "error_description" || $0.name == "error" })?.value }
                DispatchQueue.main.async { completion(.failure(msg.map { CloudError.message($0) } ?? CloudError.cancelled)) }
                return
            }
            var r = URLRequest(url: CloudAuth.tokenURL(k))
            r.httpMethod = "POST"
            r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            var p = ["grant_type": "authorization_code", "code": code, "redirect_uri": redirect, "client_id": key, "code_verifier": verifier]
            if k == .onedrive { p["scope"] = "Files.Read User.Read offline_access" }
            r.httpBody = Net.form(p)
            Net.json(r) { res in
                DispatchQueue.main.async {
                    switch res {
                    case .failure(let e): completion(.failure(e))
                    case .success(let o):
                        guard let access = o["access_token"] as? String else { completion(.failure(CloudError.parse)); return }
                        let exp = (o["expires_in"] as? Double) ?? Double(o["expires_in"] as? Int ?? 3600)
                        completion(.success(CloudSecret(access: access, refresh: o["refresh_token"] as? String, expiry: Date().addingTimeInterval(exp - 60), password: nil)))
                    }
                }
            }
        }
        let s = ASWebAuthenticationSession(url: url, callbackURLScheme: CloudKeys.scheme(k), completionHandler: handler)
        if #available(iOS 13.0, *) {
            s.presentationContextProvider = self
            s.prefersEphemeralWebBrowserSession = false
        }
        session = s
        if !s.start() { completion(.failure(CloudError.message("No se pudo abrir el inicio de sesión."))) }
    }
}

@available(iOS 13.0, *)
extension CloudAuth: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.keyWindow ?? ASPresentationAnchor()
    }
}

// MARK: Cliente de cada servicio

final class CloudClient {
    let account: CloudAccount
    private var secret: CloudSecret
    private let lock = NSLock()

    init(_ a: CloudAccount) {
        account = a
        secret = CloudStore.shared.secret(a.id) ?? CloudSecret()
    }

    /// Permiso de acceso vigente (lo renueva si venció).
    func token(_ completion: @escaping (Result<String, Error>) -> Void) {
        lock.lock(); let s = secret; lock.unlock()
        if account.kind == .webdav { completion(.success("")); return }
        if let a = s.access, let e = s.expiry, e > Date() { completion(.success(a)); return }
        guard let refresh = s.refresh else { completion(.failure(CloudError.auth)); return }
        var r = URLRequest(url: CloudAuth.tokenURL(account.kind))
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var p = ["grant_type": "refresh_token", "refresh_token": refresh, "client_id": CloudKeys.key(account.kind)]
        if account.kind == .onedrive { p["scope"] = "Files.Read User.Read offline_access" }
        r.httpBody = Net.form(p)
        Net.json(r) { [weak self] res in
            guard let self = self else { return }
            switch res {
            case .failure(let e):
                if case CloudError.http(let c) = e, c == 400 || c == 401 { completion(.failure(CloudError.auth)) } else { completion(.failure(e)) }
            case .success(let o):
                guard let access = o["access_token"] as? String else { completion(.failure(CloudError.auth)); return }
                let exp = (o["expires_in"] as? Double) ?? Double(o["expires_in"] as? Int ?? 3600)
                self.lock.lock()
                self.secret.access = access
                self.secret.expiry = Date().addingTimeInterval(exp - 60)
                if let nr = o["refresh_token"] as? String { self.secret.refresh = nr }
                let copy = self.secret
                self.lock.unlock()
                CloudStore.shared.saveSecret(copy, for: self.account.id)
                completion(.success(access))
            }
        }
    }

    private func authorized(_ r: URLRequest, _ completion: @escaping (Result<URLRequest, Error>) -> Void) {
        var r = r
        if account.kind == .webdav {
            let user = account.user ?? "", pass = secret.password ?? ""
            r.setValue("Basic " + Data("\(user):\(pass)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
            completion(.success(r)); return
        }
        token { res in
            switch res {
            case .failure(let e): completion(.failure(e))
            case .success(let t): r.setValue("Bearer " + t, forHTTPHeaderField: "Authorization"); completion(.success(r))
            }
        }
    }

    private func json(_ r: URLRequest, _ completion: @escaping (Result<[String: Any], Error>) -> Void) {
        authorized(r) { res in
            switch res {
            case .failure(let e): completion(.failure(e))
            case .success(let r): Net.json(r, completion: completion)
            }
        }
    }

    /// Nombre de la cuenta (correo) para mostrarlo.
    func whoAmI(_ completion: @escaping (String?) -> Void) {
        var r: URLRequest
        switch account.kind {
        case .dropbox:
            r = URLRequest(url: URL(string: "https://api.dropboxapi.com/2/users/get_current_account")!)
            r.httpMethod = "POST"
        case .gdrive: r = URLRequest(url: URL(string: "https://www.googleapis.com/drive/v3/about?fields=user")!)
        case .onedrive: r = URLRequest(url: URL(string: "https://graph.microsoft.com/v1.0/me")!)
        case .webdav: completion(account.user); return
        }
        json(r) { res in
            guard case .success(let o) = res else { completion(nil); return }
            switch self.account.kind {
            case .dropbox: completion(o["email"] as? String)
            case .gdrive: completion((o["user"] as? [String: Any])?["emailAddress"] as? String)
            default: completion((o["userPrincipalName"] as? String) ?? (o["mail"] as? String))
            }
        }
    }

    /// Contenido de una carpeta. `folder` vacío = raíz.
    func list(_ folder: String, parentPath: String = "", completion: @escaping (Result<[CloudEntry], Error>) -> Void) {
        switch account.kind {
        case .dropbox: dropboxList(folder, recursive: false, completion: completion)
        case .gdrive: driveList(folder.isEmpty ? "root" : folder, parentPath: parentPath, token: nil, acc: [], completion: completion)
        case .onedrive:
            let base = folder.isEmpty ? "https://graph.microsoft.com/v1.0/me/drive/root/children" : "https://graph.microsoft.com/v1.0/me/drive/items/\(folder)/children"
            oneDriveList(URL(string: base + "?$top=500&$select=id,name,size,file,folder,lastModifiedDateTime")!, parentPath: parentPath, acc: [], completion: completion)
        case .webdav: webdavList(folder, completion: completion)
        }
    }

    // Dropbox
    private func dropboxList(_ path: String, recursive: Bool, completion: @escaping (Result<[CloudEntry], Error>) -> Void) {
        var r = URLRequest(url: URL(string: "https://api.dropboxapi.com/2/files/list_folder")!)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["path": path, "recursive": recursive, "limit": 2000])
        dropboxPage(r, root: path, acc: [], completion: completion)
    }
    private func dropboxPage(_ r: URLRequest, root: String, acc: [CloudEntry], completion: @escaping (Result<[CloudEntry], Error>) -> Void) {
        json(r) { res in
            switch res {
            case .failure(let e): completion(.failure(e))
            case .success(let o):
                var out = acc
                for e in (o["entries"] as? [[String: Any]]) ?? [] {
                    let tag = e[".tag"] as? String ?? ""
                    guard tag == "file" || tag == "folder", let name = e["name"] as? String else { continue }
                    let display = e["path_display"] as? String ?? name
                    var rel = display
                    if !root.isEmpty, display.lowercased().hasPrefix(root.lowercased()) { rel = String(display.dropFirst(root.count)) }
                    if rel.hasPrefix("/") { rel.removeFirst() }
                    out.append(CloudEntry(id: tag == "folder" ? display : (e["id"] as? String ?? display), name: name, isFolder: tag == "folder",
                                          size: (e["size"] as? NSNumber)?.int64Value ?? 0, modified: parseDate(e["server_modified"] as? String), path: rel))
                }
                if (o["has_more"] as? Bool) == true, let cursor = o["cursor"] as? String {
                    var n = URLRequest(url: URL(string: "https://api.dropboxapi.com/2/files/list_folder/continue")!)
                    n.httpMethod = "POST"
                    n.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    n.httpBody = try? JSONSerialization.data(withJSONObject: ["cursor": cursor])
                    self.dropboxPage(n, root: root, acc: out, completion: completion)
                } else { completion(.success(out)) }
            }
        }
    }

    // Google Drive
    private func driveList(_ id: String, parentPath: String, token: String?, acc: [CloudEntry], completion: @escaping (Result<[CloudEntry], Error>) -> Void) {
        var c = URLComponents(string: "https://www.googleapis.com/drive/v3/files")!
        var q = [URLQueryItem(name: "q", value: "'\(id)' in parents and trashed=false"),
                 URLQueryItem(name: "fields", value: "nextPageToken,files(id,name,mimeType,size,modifiedTime)"),
                 URLQueryItem(name: "pageSize", value: "1000")]
        if let t = token { q.append(URLQueryItem(name: "pageToken", value: t)) }
        c.queryItems = q
        json(URLRequest(url: c.url!)) { res in
            switch res {
            case .failure(let e): completion(.failure(e))
            case .success(let o):
                var out = acc
                for f in (o["files"] as? [[String: Any]]) ?? [] {
                    guard let fid = f["id"] as? String, let name = f["name"] as? String else { continue }
                    let folder = (f["mimeType"] as? String) == "application/vnd.google-apps.folder"
                    out.append(CloudEntry(id: fid, name: name, isFolder: folder, size: Int64(f["size"] as? String ?? "") ?? 0,
                                          modified: parseDate(f["modifiedTime"] as? String), path: parentPath.isEmpty ? name : parentPath + "/" + name))
                }
                if let next = o["nextPageToken"] as? String { self.driveList(id, parentPath: parentPath, token: next, acc: out, completion: completion) }
                else { completion(.success(out)) }
            }
        }
    }

    // OneDrive
    private func oneDriveList(_ url: URL, parentPath: String, acc: [CloudEntry], completion: @escaping (Result<[CloudEntry], Error>) -> Void) {
        json(URLRequest(url: url)) { res in
            switch res {
            case .failure(let e): completion(.failure(e))
            case .success(let o):
                var out = acc
                for f in (o["value"] as? [[String: Any]]) ?? [] {
                    guard let fid = f["id"] as? String, let name = f["name"] as? String else { continue }
                    out.append(CloudEntry(id: fid, name: name, isFolder: f["folder"] != nil, size: (f["size"] as? NSNumber)?.int64Value ?? 0,
                                          modified: parseDate(f["lastModifiedDateTime"] as? String), path: parentPath.isEmpty ? name : parentPath + "/" + name))
                }
                if let next = (o["@odata.nextLink"] as? String).flatMap(URL.init(string:)) { self.oneDriveList(next, parentPath: parentPath, acc: out, completion: completion) }
                else { completion(.success(out)) }
            }
        }
    }

    // WebDAV
    private var webdavBase: URL? { account.serverURL.flatMap(URL.init(string:)) }
    private func webdavURL(_ path: String) -> URL? {
        guard let base = webdavBase else { return nil }
        if path.hasPrefix("http") { return URL(string: path) }
        if path.hasPrefix("/") { return URL(string: path, relativeTo: base)?.absoluteURL }
        return base
    }
    private func webdavList(_ folder: String, completion: @escaping (Result<[CloudEntry], Error>) -> Void) {
        guard let url = webdavURL(folder) else { completion(.failure(CloudError.message("Dirección inválida."))); return }
        var r = URLRequest(url: url)
        r.httpMethod = "PROPFIND"
        r.setValue("1", forHTTPHeaderField: "Depth")
        r.setValue("application/xml", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data("<?xml version=\"1.0\"?><d:propfind xmlns:d=\"DAV:\"><d:prop><d:resourcetype/><d:getcontentlength/><d:getlastmodified/></d:prop></d:propfind>".utf8)
        authorized(r) { res in
            guard case .success(let req) = res else { completion(.failure(CloudError.auth)); return }
            Net.data(req) { res in
                switch res {
                case .failure(let e): completion(.failure(e))
                case .success(let d):
                    let items = WebDAVParser.parse(d)
                    let selfPath = url.path.removingPercentEncoding ?? url.path
                    let base = self.webdavBase?.path.removingPercentEncoding ?? ""
                    var out: [CloudEntry] = []
                    for i in items {
                        let p = i.href.hasPrefix("http") ? (URL(string: i.href)?.path ?? i.href) : i.href
                        let decoded = p.removingPercentEncoding ?? p
                        if decoded.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == selfPath.trimmingCharacters(in: CharacterSet(charactersIn: "/")) { continue }
                        let name = (decoded as NSString).lastPathComponent
                        var rel = decoded
                        if !base.isEmpty, rel.hasPrefix(base) { rel = String(rel.dropFirst(base.count)) }
                        rel = rel.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                        out.append(CloudEntry(id: p, name: name, isFolder: i.collection, size: i.size, modified: i.modified, path: rel))
                    }
                    completion(.success(out))
                }
            }
        }
    }

    /// Dirección para reproducir directo desde la nube (sin descargar todo), con los encabezados que pida el servicio.
    func streamSource(_ f: CloudFile, completion: @escaping (URL?, [String: String]) -> Void) {
        switch account.kind {
        case .dropbox:
            var r = URLRequest(url: URL(string: "https://api.dropboxapi.com/2/files/get_temporary_link")!)
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: ["path": f.fileId])
            json(r) { res in
                guard case .success(let o) = res, let l = (o["link"] as? String).flatMap(URL.init(string:)) else { completion(nil, [:]); return }
                completion(l, [:])
            }
        case .gdrive:
            token { res in
                guard case .success(let t) = res else { completion(nil, [:]); return }
                completion(URL(string: "https://www.googleapis.com/drive/v3/files/\(f.fileId)?alt=media"), ["Authorization": "Bearer " + t])
            }
        case .onedrive:
            let u = URL(string: "https://graph.microsoft.com/v1.0/me/drive/items/\(f.fileId)?select=id,@microsoft.graph.downloadUrl")!
            json(URLRequest(url: u)) { res in
                guard case .success(let o) = res, let l = (o["@microsoft.graph.downloadUrl"] as? String).flatMap(URL.init(string:)) else { completion(nil, [:]); return }
                completion(l, [:])
            }
        case .webdav:
            let user = account.user ?? "", pass = secret.password ?? ""
            completion(webdavURL(f.fileId), ["Authorization": "Basic " + Data("\(user):\(pass)".utf8).base64EncodedString()])
        }
    }

    /// Descarga (completa o solo el inicio con `range`) a un archivo local.
    func download(_ f: CloudFile, range: Int? = nil, to dest: URL, completion: @escaping (Bool) -> Void) {
        var r: URLRequest
        switch account.kind {
        case .dropbox:
            r = URLRequest(url: URL(string: "https://content.dropboxapi.com/2/files/download")!)
            r.httpMethod = "POST"
            let arg = (try? JSONSerialization.data(withJSONObject: ["path": f.fileId])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
            // Dropbox pide escapar lo que no sea ASCII en este encabezado.
            let escaped = arg.unicodeScalars.map { $0.isASCII ? String($0) : String(format: "\\u%04x", $0.value) }.joined()
            r.setValue(escaped, forHTTPHeaderField: "Dropbox-API-Arg")
        case .gdrive:
            r = URLRequest(url: URL(string: "https://www.googleapis.com/drive/v3/files/\(f.fileId)?alt=media")!)
        case .onedrive:
            r = URLRequest(url: URL(string: "https://graph.microsoft.com/v1.0/me/drive/items/\(f.fileId)/content")!)
        case .webdav:
            guard let u = webdavURL(f.fileId) else { completion(false); return }
            r = URLRequest(url: u)
        }
        r.timeoutInterval = range == nil ? 600 : 30
        if let n = range { r.setValue("bytes=0-\(n - 1)", forHTTPHeaderField: "Range") }
        authorized(r) { res in
            guard case .success(let req) = res else { completion(false); return }
            Net.session.downloadTask(with: req) { tmp, resp, _ in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                guard let tmp = tmp, (200..<300).contains(code) else { completion(false); return }
                try? FileManager.default.removeItem(at: dest)
                do { try FileManager.default.moveItem(at: tmp, to: dest); completion(true) } catch { completion(false) }
            }.resume()
        }
    }
}

/// Lectura mínima de la respuesta PROPFIND de WebDAV.
final class WebDAVParser: NSObject, XMLParserDelegate {
    struct Item { var href = ""; var collection = false; var size: Int64 = 0; var modified: Date? }
    private var items: [Item] = []
    private var cur: Item?
    private var text = ""
    private static let dateFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"; return f
    }()

    static func parse(_ d: Data) -> [Item] {
        let p = XMLParser(data: d)
        let h = WebDAVParser()
        p.delegate = h
        p.shouldProcessNamespaces = true
        p.parse()
        return h.items
    }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
        if name == "response" { cur = Item() }
        if name == "collection" { cur?.collection = true }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "href": cur?.href = t
        case "getcontentlength": cur?.size = Int64(t) ?? 0
        case "getlastmodified": cur?.modified = WebDAVParser.dateFmt.date(from: t)
        case "response": if let c = cur { items.append(c) }; cur = nil
        default: break
        }
        text = ""
    }
}

// MARK: Almacén: cuentas, lista de videos y descargas sin conexión

final class CloudStore {
    static let shared = CloudStore()
    static let changed = Notification.Name("VideoVoxCloudChanged")
    static let videoExtensions: Set<String> = ["mp4", "m4v", "mov", "3gp", "qt"]

    private(set) var accounts: [CloudAccount] = []
    private var index: [String: [CloudFile]] = [:]
    private let dir: URL, offlineDir: URL
    private let lock = NSLock()
    /// Mensaje de estado por cuenta mientras se sincroniza.
    private(set) var status: [String: String] = [:]
    private(set) var syncing = Set<String>()
    /// Descargas en curso: id del video → avance 0…1.
    private(set) var downloading: [String: Double] = [:]
    private var tasks: [String: URLSessionDownloadTask] = [:]
    private var observations: [String: NSKeyValueObservation] = [:]

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        dir = support.appendingPathComponent("Cloud", isDirectory: true)
        offlineDir = support.appendingPathComponent("CloudOffline", isDirectory: true)
        for d in [dir, offlineDir] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        // Lo sin conexión no se respalda en iCloud (se puede volver a bajar).
        var off = offlineDir
        var rv = URLResourceValues(); rv.isExcludedFromBackup = true
        try? off.setResourceValues(rv)
        if let d = try? Data(contentsOf: dir.appendingPathComponent("accounts.json")), let a = try? JSONDecoder().decode([CloudAccount].self, from: d) { accounts = a }
        for a in accounts {
            if let d = try? Data(contentsOf: indexURL(a.id)), let list = try? JSONDecoder().decode([CloudFile].self, from: d) { index[a.id] = list }
        }
    }

    private func post() { DispatchQueue.main.async { NotificationCenter.default.post(name: CloudStore.changed, object: nil) } }
    private func indexURL(_ id: String) -> URL { dir.appendingPathComponent("index-\(id).json") }

    // Cuentas
    func secret(_ id: String) -> CloudSecret? { Keychain.get("acc." + id).flatMap { try? JSONDecoder().decode(CloudSecret.self, from: $0) } }
    func saveSecret(_ s: CloudSecret, for id: String) { Keychain.set(try? JSONEncoder().encode(s), for: "acc." + id) }

    private func saveAccounts() {
        lock.lock(); let a = accounts; lock.unlock()
        if let d = try? JSONEncoder().encode(a) { try? d.write(to: dir.appendingPathComponent("accounts.json"), options: .atomic) }
        post()
    }

    func add(_ a: CloudAccount, secret: CloudSecret) {
        saveSecret(secret, for: a.id)
        lock.lock(); accounts.append(a); lock.unlock()
        saveAccounts()
    }

    func update(_ a: CloudAccount) {
        lock.lock(); if let i = accounts.firstIndex(where: { $0.id == a.id }) { accounts[i] = a }; lock.unlock()
        saveAccounts()
    }

    func account(_ id: String) -> CloudAccount? { lock.lock(); defer { lock.unlock() }; return accounts.first { $0.id == id } }

    func remove(_ id: String) {
        lock.lock()
        accounts.removeAll { $0.id == id }
        let files = index[id] ?? []
        index[id] = nil
        lock.unlock()
        for f in files { removeOffline(f) }
        try? FileManager.default.removeItem(at: indexURL(id))
        Keychain.set(nil, for: "acc." + id)
        saveAccounts()
        VideoLibrary.shared.reload()
    }

    func allFiles() -> [CloudFile] { lock.lock(); defer { lock.unlock() }; return index.values.flatMap { $0 } }

    // Sin conexión
    private func fileName(_ f: CloudFile) -> String {
        let safe = f.videoId.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
        return String(safe.suffix(120)) + "." + (f.ext.isEmpty ? "mp4" : f.ext)
    }
    func localURL(_ f: CloudFile) -> URL? {
        let off = offlineDir.appendingPathComponent(fileName(f))
        return FileManager.default.fileExists(atPath: off.path) ? off : nil
    }
    func removeOffline(_ f: CloudFile) {
        cancelDownload(f)
        try? FileManager.default.removeItem(at: offlineDir.appendingPathComponent(fileName(f)))
        post()
    }

    /// Espacio que ocupan los videos guardados sin conexión.
    func offlineUsage() -> (bytes: Int64, count: Int) {
        let items = (try? FileManager.default.contentsOfDirectory(at: offlineDir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        let files = items.filter { $0.pathExtension != "part" }
        let total = files.reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        return (total, files.count)
    }
    func removeAllOffline() {
        for f in allFiles() { removeOffline(f) }
    }

    /// Descarga completa para verla sin internet. `completion` recibe el archivo listo (o nil si falló).
    func download(_ f: CloudFile, completion: ((URL?) -> Void)? = nil) {
        if let u = localURL(f) { completion?(u); return }
        guard let acc = account(f.account) else { completion?(nil); return }
        let key = f.videoId
        lock.lock()
        if downloading[key] != nil { lock.unlock(); completion?(nil); return }
        downloading[key] = 0
        lock.unlock()
        post()
        let dest = offlineDir.appendingPathComponent(fileName(f))
        CloudClient(acc).streamSource(f) { [weak self] url, headers in
            guard let self = self else { return }
            guard let url = url else { self.finish(key, nil, completion); return }
            var r = URLRequest(url: url)
            r.timeoutInterval = 120
            for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
            let task = Net.session.downloadTask(with: r) { tmp, resp, _ in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                guard let tmp = tmp, (200..<300).contains(code) else { self.finish(key, nil, completion); return }
                try? FileManager.default.removeItem(at: dest)
                do { try FileManager.default.moveItem(at: tmp, to: dest); self.finish(key, dest, completion) }
                catch { self.finish(key, nil, completion) }
            }
            self.lock.lock()
            self.tasks[key] = task
            self.observations[key] = task.progress.observe(\.fractionCompleted) { [weak self] p, _ in
                guard let self = self else { return }
                self.lock.lock(); if self.downloading[key] != nil { self.downloading[key] = p.fractionCompleted }; self.lock.unlock()
                self.throttledPost()
            }
            self.lock.unlock()
            task.resume()
        }
    }

    private var lastPost = Date.distantPast
    private func throttledPost() {
        let now = Date()
        guard now.timeIntervalSince(lastPost) > 0.5 else { return }
        lastPost = now
        post()
    }

    private func finish(_ key: String, _ url: URL?, _ completion: ((URL?) -> Void)?) {
        lock.lock()
        downloading[key] = nil
        tasks[key] = nil
        observations[key] = nil
        lock.unlock()
        post()
        DispatchQueue.main.async { completion?(url) }
    }

    func cancelDownload(_ f: CloudFile) {
        lock.lock(); let t = tasks[f.videoId]; lock.unlock()
        t?.cancel()
    }

    func progress(_ f: CloudFile) -> Double? { lock.lock(); defer { lock.unlock() }; return downloading[f.videoId] }

    // Sincronización
    private func setStatus(_ id: String, _ s: String?) {
        lock.lock(); status[id] = s; lock.unlock()
        post()
    }

    func autoSync() {
        for a in accounts where Date().timeIntervalSince(a.lastSync ?? .distantPast) > 12 * 3600 { sync(a.id) }
    }

    func sync(_ id: String) {
        guard let acc = account(id), !syncing.contains(id) else { return }
        syncing.insert(id)
        setStatus(id, "Leyendo carpetas…")
        collect(CloudClient(acc), acc) { [weak self] res in
            guard let self = self else { return }
            self.syncing.remove(id)
            switch res {
            case .failure(let e):
                self.setStatus(id, "No se pudo sincronizar: " + ((e as? LocalizedError)?.errorDescription ?? e.localizedDescription))
            case .success(let entries):
                let videos = entries.filter { !$0.isFolder && CloudStore.videoExtensions.contains(($0.name as NSString).pathExtension.lowercased()) }
                let list = videos.map { CloudFile(account: id, fileId: $0.id, path: $0.path, name: $0.name, size: $0.size, modified: $0.modified) }
                self.lock.lock(); self.index[id] = list; self.lock.unlock()
                if let d = try? JSONEncoder().encode(list) { try? d.write(to: self.indexURL(id), options: .atomic) }
                var a = acc
                a.lastSync = Date(); a.count = list.count
                self.update(a)
                self.setStatus(id, nil)
                DispatchQueue.main.async { VideoLibrary.shared.reload() }
            }
        }
    }

    private func collect(_ client: CloudClient, _ acc: CloudAccount, completion: @escaping (Result<[CloudEntry], Error>) -> Void) {
        if acc.kind == .dropbox {
            client.listDropboxTree(acc.rootId, completion: completion)
            return
        }
        var all: [CloudEntry] = []
        var pending: [(String, String)] = [(acc.rootId, "")]
        var folders = 0
        func step() {
            guard !pending.isEmpty else { completion(.success(all)); return }
            let (folder, path) = pending.removeFirst()
            client.list(folder, parentPath: path) { res in
                switch res {
                case .failure(let e): completion(.failure(e))
                case .success(let items):
                    folders += 1
                    for i in items {
                        if i.isFolder { pending.append((i.id, i.path)) } else { all.append(i) }
                    }
                    self.setStatus(acc.id, "Leyendo carpetas… \(folders) · \(all.count) archivos")
                    step()
                }
            }
        }
        step()
    }
}

extension CloudClient {
    func listDropboxTree(_ root: String, completion: @escaping (Result<[CloudEntry], Error>) -> Void) {
        dropboxList(root, recursive: true, completion: completion)
    }
}
