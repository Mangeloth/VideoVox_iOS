import UIKit
import AVFoundation
import MediaPlayer
import VideoToolbox
import Photos

// MARK: - Videos: de dónde vienen y qué son

enum VideoKind: String, CaseIterable {
    case gallery, movie, tv, music, podcast, home
    var title: String {
        switch self {
        case .gallery: return "Galería"
        case .movie: return "Películas"
        case .tv: return "Series"
        case .music: return "Música"
        case .podcast: return "Podcasts"
        case .home: return "Mis videos"
        }
    }
    /// Deduce el tipo por el nombre de la carpeta (para archivos propios y de la nube).
    static func guess(path: String) -> VideoKind {
        let p = path.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        if p.contains("pelicula") || p.contains("movie") || p.contains("cine") { return .movie }
        if p.contains("serie") || p.contains("/tv") || p.hasPrefix("tv") || p.contains("temporada") || p.contains("season") { return .tv }
        if p.contains("concierto") || p.contains("musica") || p.contains("music") || p.contains("videoclip") || p.contains("live") { return .music }
        if p.contains("podcast") { return .podcast }
        return .home
    }
}

enum VideoSource {
    case itunes(UInt64, URL)
    case local(URL)
    case cloud(CloudFile)
    case photos(String)
}

struct Video {
    let id: String
    var title: String
    var subtitle: String
    var kind: VideoKind
    var duration: Double
    var added: Date
    var source: VideoSource

    var cloudFile: CloudFile? { if case .cloud(let f) = source { return f }; return nil }
    var isCloud: Bool { cloudFile != nil }
    var isOffline: Bool { cloudFile.map { CloudStore.shared.localURL($0) != nil } ?? true }

    /// Nombre del origen para mostrarlo.
    var originName: String {
        switch source {
        case .itunes: return "Sincronizado con iTunes"
        case .local(let u): return u.path.contains("/Recibidos/") ? "Recibido por AirDrop" : "En este equipo"
        case .cloud(let f): return (CloudStore.shared.account(f.account)?.kind.title ?? "Nube") + (isOffline ? " · sin conexión" : " · en la nube")
        case .photos: return "Galería del equipo (Fotos)"
        }
    }

    /// Archivo en el equipo, si lo hay (para compartir o miniaturas).
    var fileURL: URL? {
        switch source {
        case .itunes(_, let u): return u
        case .local(let u): return u
        case .cloud(let f): return CloudStore.shared.localURL(f)
        case .photos: return nil
        }
    }

    /// El video se puede leer sin internet (para miniaturas de capítulos, tira de cuadros, etc.).
    var isLocalMedia: Bool {
        if case .photos = source { return true }
        return fileURL != nil
    }
}

// MARK: - Avance de cada video (dónde te quedaste, visto o no)

final class WatchProgress {
    static let shared = WatchProgress()
    static let changed = Notification.Name("VideoVoxProgressChanged")
    private let key = "watchProgress"
    private var data: [String: [String: Double]]

    enum State { case unseen, started(Double), seen }

    private init() { data = UserDefaults.standard.dictionary(forKey: key) as? [String: [String: Double]] ?? [:] }

    func position(_ id: String) -> Double { data[id]?["pos"] ?? 0 }
    func updated(_ id: String) -> Double { data[id]?["at"] ?? 0 }

    func state(_ id: String, duration: Double) -> State {
        guard let d = data[id] else { return .unseen }
        if (d["seen"] ?? 0) > 0 { return .seen }
        let pos = d["pos"] ?? 0, dur = max(duration, d["dur"] ?? 0)
        if pos > 5, dur > 0 { return .started(min(pos / dur, 1)) }
        return .unseen
    }

    func save(_ id: String, position: Double, duration: Double) {
        var d = data[id] ?? [:]
        let nearEnd = duration > 0 && position > duration * 0.95
        d["pos"] = nearEnd ? 0 : position
        d["dur"] = duration
        d["at"] = Date().timeIntervalSince1970
        if nearEnd { d["seen"] = 1 }
        data[id] = d
        store()
    }

    func markSeen(_ id: String, _ seen: Bool) {
        var d = data[id] ?? [:]
        d["seen"] = seen ? 1 : 0
        d["pos"] = 0
        d["at"] = Date().timeIntervalSince1970
        data[id] = d
        store()
    }

    private func store() {
        UserDefaults.standard.set(data, forKey: key)
        NotificationCenter.default.post(name: WatchProgress.changed, object: nil)
    }
}

// MARK: - Capítulos

struct Chapter {
    var title: String
    var start: Double
}

enum Chapters {
    /// Capítulos que trae el archivo. Si no trae, partes automáticas para poder saltar igual.
    static func load(_ asset: AVAsset, duration: Double, completion: @escaping ([Chapter], Bool) -> Void) {
        asset.loadValuesAsynchronously(forKeys: ["availableChapterLocales", "duration"]) {
            var out: [Chapter] = []
            let langs = Locale.preferredLanguages + ["es", "en"]
            for g in asset.chapterMetadataGroups(bestMatchingPreferredLanguages: langs) {
                let title = g.items.first(where: { $0.commonKey == .commonKeyTitle })?.stringValue ?? "Capítulo \(out.count + 1)"
                out.append(Chapter(title: title, start: g.timeRange.start.seconds))
            }
            var dur = duration
            if dur <= 0 { let d = asset.duration.seconds; dur = d.isFinite ? d : 0 }
            let real = out.count > 1
            if !real {
                out = automatic(dur)
            }
            DispatchQueue.main.async { completion(out, real) }
        }
    }

    static func automatic(_ duration: Double) -> [Chapter] {
        guard duration > 120 else { return [Chapter(title: "Inicio", start: 0)] }
        let n = max(2, min(12, Int(duration / 600) + 1))
        let step = duration / Double(n)
        return (0..<n).map { Chapter(title: "Parte \($0 + 1)", start: Double($0) * step) }
    }

    static func index(of time: Double, in list: [Chapter]) -> Int {
        var i = 0
        for (k, c) in list.enumerated() where c.start <= time + 0.5 { i = k }
        return i
    }
}

// MARK: - Biblioteca

final class VideoLibrary {
    static let shared = VideoLibrary()
    static let changed = Notification.Name("VideoVoxLibraryChanged")

    private(set) var videos: [Video] = []
    private var meta: [String: [String: Any]]
    private let metaKey = "videoMeta"
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    var received: URL { documents.appendingPathComponent("Recibidos", isDirectory: true) }
    static let fileExtensions: Set<String> = ["mp4", "m4v", "mov", "3gp", "qt"]

    private init() {
        meta = UserDefaults.standard.dictionary(forKey: metaKey) as? [String: [String: Any]] ?? [:]
    }

    func video(_ id: String) -> Video? { videos.first { $0.id == id } }

    func videos(of kind: VideoKind?) -> [Video] {
        guard let k = kind else { return videos }
        return videos.filter { $0.kind == k }
    }

    /// Empezados y sin terminar, el más reciente primero.
    var continueWatching: [Video] {
        videos.filter { if case .started = WatchProgress.shared.state($0.id, duration: $0.duration) { return true }; return false }
            .sorted { WatchProgress.shared.updated($0.id) > WatchProgress.shared.updated($1.id) }
    }

    func reload() {
        DispatchQueue.global(qos: .userInitiated).async {
            var list: [Video] = []
            list += self.itunesVideos()
            list += self.localVideos()
            list += self.cloudVideos()
            list += self.galleryVideos()
            list.sort { $0.added > $1.added }
            DispatchQueue.main.async {
                self.videos = list
                NotificationCenter.default.post(name: VideoLibrary.changed, object: nil)
                self.fillDurations()
            }
        }
    }

    // iTunes / Finder
    func requestMediaAccess(_ done: @escaping () -> Void) {
        if #available(iOS 9.3, *) {
            if MPMediaLibrary.authorizationStatus() == .notDetermined {
                MPMediaLibrary.requestAuthorization { _ in DispatchQueue.main.async { done() } }
                return
            }
        }
        done()
    }

    private func itunesVideos() -> [Video] {
        guard MPMediaLibrary.authorizationStatus() == .authorized else { return [] }
        let q = MPMediaQuery()
        q.addFilterPredicate(MPMediaPropertyPredicate(value: MPMediaType.anyVideo.rawValue, forProperty: MPMediaItemPropertyMediaType, comparisonType: .contains))
        var out: [Video] = []
        for item in q.items ?? [] {
            // Lo protegido (compras con DRM) o lo que está solo en la nube de Apple no se puede reproducir aquí.
            guard let url = item.assetURL, !item.hasProtectedAsset else { continue }
            let t = item.mediaType
            let kind: VideoKind = t.contains(.movie) ? .movie : t.contains(.tvShow) ? .tv : t.contains(.musicVideo) ? .music
                : t.contains(.videoPodcast) ? .podcast : .home
            var sub = item.artist ?? ""
            if kind == .tv {
                let show = item.albumTitle ?? ""
                let e = item.albumTrackNumber
                sub = show + (e > 0 ? " · Episodio \(e)" : "")
            } else if kind == .podcast { sub = item.podcastTitle ?? sub }
            else if let y = item.releaseDate.map({ Calendar.current.component(.year, from: $0) }) { sub = sub.isEmpty ? "\(y)" : sub + " · \(y)" }
            out.append(Video(id: "i:\(item.persistentID)", title: item.title ?? "Sin título", subtitle: sub, kind: kind,
                             duration: item.playbackDuration, added: item.dateAdded, source: .itunes(item.persistentID, url)))
        }
        return out
    }

    // Galería (app Fotos): lo grabado con la cámara, guardado de WhatsApp, etc.
    func requestPhotosAccess(_ done: @escaping () -> Void) {
        if PHPhotoLibrary.authorizationStatus() == .notDetermined {
            PHPhotoLibrary.requestAuthorization { _ in DispatchQueue.main.async { done() } }
            return
        }
        done()
    }

    private var photosObserverOn = false
    private func galleryVideos() -> [Video] {
        let st = PHPhotoLibrary.authorizationStatus()
        var ok = st == .authorized
        if #available(iOS 14, *) { ok = ok || st == .limited }
        guard ok else { return [] }
        if !photosObserverOn {
            photosObserverOn = true
            DispatchQueue.main.async { PHPhotoLibrary.shared().register(PhotosWatcher.shared) }
        }
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let res = PHAsset.fetchAssets(with: .video, options: opts)
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short
        df.locale = Locale(identifier: "es_MX")
        var out: [Video] = []
        res.enumerateObjects { a, _, _ in
            let date = a.creationDate ?? Date.distantPast
            var title = "Video del " + df.string(from: date)
            if let t = self.meta["p:" + a.localIdentifier]?["title"] as? String { title = t }
            let isSlowMo = a.mediaSubtypes.contains(.videoHighFrameRate)
            let sub = isSlowMo ? "Cámara lenta" : (a.mediaSubtypes.contains(.videoTimelapse) ? "Time-lapse" : "Galería")
            out.append(Video(id: "p:" + a.localIdentifier, title: title, subtitle: sub, kind: .gallery,
                             duration: a.duration, added: date, source: .photos(a.localIdentifier)))
        }
        return out
    }

    static func photoAsset(_ id: String) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
    }

    // Archivos propios (Finder/iTunes «Compartir archivos», AirDrop, app Archivos)
    private func localVideos() -> [Video] {
        try? FileManager.default.createDirectory(at: received, withIntermediateDirectories: true)
        guard let en = FileManager.default.enumerator(at: documents, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles]) else { return [] }
        var out: [Video] = []
        for case let u as URL in en {
            if u.lastPathComponent == "Inbox" { en.skipDescendants(); continue }
            guard VideoLibrary.fileExtensions.contains(u.pathExtension.lowercased()) else { continue }
            let rel = String(u.path.dropFirst(documents.path.count))
            let id = "f:" + rel
            let added = (try? u.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date.distantPast
            let folder = (rel as NSString).deletingLastPathComponent.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let m = meta[id]
            out.append(Video(id: id, title: (m?["title"] as? String) ?? VideoLibrary.cleanName(u.lastPathComponent),
                             subtitle: folder.isEmpty ? "Mis videos" : folder, kind: VideoKind.guess(path: rel),
                             duration: (m?["dur"] as? Double) ?? 0, added: added, source: .local(u)))
        }
        return out
    }

    private func cloudVideos() -> [Video] {
        CloudStore.shared.allFiles().map { f in
            let id = f.videoId
            let folder = (f.path as NSString).deletingLastPathComponent
            let acc = CloudStore.shared.account(f.account)?.kind.title ?? "Nube"
            return Video(id: id, title: (meta[id]?["title"] as? String) ?? VideoLibrary.cleanName(f.name),
                         subtitle: folder.isEmpty ? acc : folder, kind: VideoKind.guess(path: f.path),
                         duration: (meta[id]?["dur"] as? Double) ?? 0, added: f.modified ?? Date.distantPast, source: .cloud(f))
        }
    }

    static func cleanName(_ file: String) -> String {
        var s = (file as NSString).deletingPathExtension
        s = s.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: ".", with: " ")
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// Lee la duración (y título interno) de los archivos que aún no la tienen, sin bloquear la pantalla.
    private var filling = false
    private func fillDurations() {
        guard !filling else { return }
        let pending = videos.filter { $0.duration <= 0 && $0.fileURL != nil }
        guard !pending.isEmpty else { return }
        filling = true
        DispatchQueue.global(qos: .utility).async {
            for v in pending {
                guard let u = v.fileURL else { continue }
                let a = AVURLAsset(url: u)
                let d = a.duration.seconds
                var m = self.meta[v.id] ?? [:]
                if d.isFinite, d > 0 { m["dur"] = d }
                if let t = a.commonMetadata.first(where: { $0.commonKey == .commonKeyTitle })?.stringValue, !t.isEmpty { m["title"] = t }
                DispatchQueue.main.async { self.meta[v.id] = m }
            }
            DispatchQueue.main.async {
                UserDefaults.standard.set(self.meta, forKey: self.metaKey)
                self.filling = false
                self.reload()
            }
        }
    }

    func rememberDuration(_ id: String, _ d: Double) {
        guard d.isFinite, d > 0, (meta[id]?["dur"] as? Double ?? 0) <= 0 else { return }
        var m = meta[id] ?? [:]
        m["dur"] = d
        meta[id] = m
        UserDefaults.standard.set(meta, forKey: metaKey)
        if let i = videos.firstIndex(where: { $0.id == id }) { videos[i].duration = d }
    }

    // Reproducción: el archivo o la dirección para ver directo de la nube.
    func asset(for v: Video, completion: @escaping (AVAsset?) -> Void) {
        switch v.source {
        case .photos(let id):
            guard let pa = VideoLibrary.photoAsset(id) else { completion(nil); return }
            let o = PHVideoRequestOptions()
            o.isNetworkAccessAllowed = true          // si está en Fotos de iCloud, se baja
            o.deliveryMode = .highQualityFormat
            o.version = .current                     // con los recortes y ediciones que le hiciste
            PHImageManager.default().requestAVAsset(forVideo: pa, options: o) { a, _, _ in
                DispatchQueue.main.async { completion(a) }
            }
        case .itunes(_, let u), .local(let u): completion(AVURLAsset(url: u))
        case .cloud(let f):
            if let u = CloudStore.shared.localURL(f) { completion(AVURLAsset(url: u)); return }
            guard let acc = CloudStore.shared.account(f.account) else { completion(nil); return }
            CloudClient(acc).streamSource(f) { url, headers in
                DispatchQueue.main.async {
                    guard let url = url else { completion(nil); return }
                    let opts: [String: Any] = headers.isEmpty ? [:] : ["AVURLAssetHTTPHeaderFieldsKey": headers]
                    completion(AVURLAsset(url: url, options: opts))
                }
            }
        }
    }

    // Archivos recibidos (AirDrop, «Abrir en VideoVox», app Archivos)
    @discardableResult
    func importFile(_ url: URL, move: Bool) -> URL? {
        try? FileManager.default.createDirectory(at: received, withIntermediateDirectories: true)
        var dest = received.appendingPathComponent(url.lastPathComponent)
        var n = 2
        while FileManager.default.fileExists(atPath: dest.path) {
            let base = (url.lastPathComponent as NSString).deletingPathExtension
            dest = received.appendingPathComponent("\(base) \(n).\(url.pathExtension)")
            n += 1
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            if move { try FileManager.default.moveItem(at: url, to: dest) } else { try FileManager.default.copyItem(at: url, to: dest) }
        } catch { return nil }
        reload()
        return dest
    }

    func deleteLocal(_ v: Video) {
        guard case .local(let u) = v.source else { return }
        try? FileManager.default.removeItem(at: u)
        reload()
    }
}

// MARK: - Miniaturas

final class Thumbnails {
    static let shared = Thumbnails()
    private let cache = NSCache<NSString, UIImage>()
    private let dir: URL
    private let queue = DispatchQueue(label: "videovox.thumbs", qos: .utility)

    private init() {
        dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        cache.countLimit = 120
    }

    private func file(_ id: String) -> URL {
        let safe = id.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
        return dir.appendingPathComponent(String(safe.suffix(120)) + ".jpg")
    }

    /// Imagen del video. Para lo que está solo en la nube no se descarga nada: se usa un degradado.
    func image(for v: Video, completion: @escaping (UIImage?) -> Void) {
        let key = v.id as NSString
        if let img = cache.object(forKey: key) { completion(img); return }
        queue.async {
            var img = UIImage(contentsOfFile: self.file(v.id).path)
            if img == nil {
                if case .itunes(let pid, _) = v.source { img = Thumbnails.itunesArtwork(pid) }
                if case .photos(let id) = v.source { img = Thumbnails.photoThumb(id) }
                if img == nil, let u = v.fileURL {
                    let dur = v.duration > 0 ? v.duration : AVURLAsset(url: u).duration.seconds
                    img = Thumbnails.frame(AVURLAsset(url: u), at: dur.isFinite ? dur * 0.12 : 10, width: 480)
                }
                if let i = img, let d = i.jpegData(compressionQuality: 0.8) { try? d.write(to: self.file(v.id)) }
            }
            if let i = img { self.cache.setObject(i, forKey: key) }
            DispatchQueue.main.async { completion(img) }
        }
    }

    static func photoThumb(_ id: String) -> UIImage? {
        guard let a = VideoLibrary.photoAsset(id) else { return nil }
        let o = PHImageRequestOptions()
        o.isSynchronous = true
        o.deliveryMode = .highQualityFormat
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = true
        var out: UIImage?
        PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: 480, height: 480), contentMode: .aspectFill, options: o) { img, _ in out = img }
        return out
    }

    static func itunesArtwork(_ pid: UInt64) -> UIImage? {
        let q = MPMediaQuery()
        q.addFilterPredicate(MPMediaPropertyPredicate(value: NSNumber(value: pid), forProperty: MPMediaItemPropertyPersistentID))
        return q.items?.first?.artwork?.image(at: CGSize(width: 480, height: 270))
    }

    static func frame(_ asset: AVAsset, at t: Double, width: CGFloat) -> UIImage? {
        let g = AVAssetImageGenerator(asset: asset)
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: width, height: width)
        g.requestedTimeToleranceBefore = CMTime(seconds: 2, preferredTimescale: 600)
        g.requestedTimeToleranceAfter = CMTime(seconds: 2, preferredTimescale: 600)
        guard let cg = try? g.copyCGImage(at: CMTime(seconds: max(0, t), preferredTimescale: 600), actualTime: nil) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// Degradado propio de cada video (para los que aún no tienen imagen).
    static func placeholderColors(_ id: String) -> [CGColor] {
        var h: UInt32 = 2166136261
        for b in id.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        let palette = Settings.shared.palette
        let a = CGFloat(h % 100) / 100, b = CGFloat((h / 100) % 100) / 100
        return [palette.color(0.35 + a * 0.6).cgColor, UIColor(hex: 0x0B0B0D).cgColor, palette.color(b * 0.5).cgColor]
    }
}

// MARK: - Datos técnicos (audio, subtítulos, formato)

struct TechInfo {
    var codec: String = "—"
    var size: String = ""
    var isHEVC = false
    var audio: [String] = []
    var subtitles: [String] = []

    /// En equipos sin decodificador HEVC por hardware (iPhone 6, iPad mini 2) estos videos pueden ir lentos.
    var hevcWarning: Bool {
        guard isHEVC else { return false }
        if #available(iOS 11.0, *) { return !VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC) }
        return true
    }

    static func load(_ asset: AVAsset, completion: @escaping (TechInfo) -> Void) {
        asset.loadValuesAsynchronously(forKeys: ["tracks", "availableMediaCharacteristicsWithMediaSelectionOptions"]) {
            var t = TechInfo()
            if let v = asset.tracks(withMediaType: .video).first {
                let n = v.naturalSize.applying(v.preferredTransform)
                t.size = "\(Int(abs(n.width)))×\(Int(abs(n.height)))"
                if let f = v.formatDescriptions.first {
                    let sub = CMFormatDescriptionGetMediaSubType(f as! CMFormatDescription)
                    switch sub {
                    case kCMVideoCodecType_HEVC: t.codec = "HEVC (H.265)"; t.isHEVC = true
                    case kCMVideoCodecType_H264: t.codec = "H.264"
                    case kCMVideoCodecType_MPEG4Video: t.codec = "MPEG-4"
                    default: t.codec = "Otro"
                    }
                }
            }
            if let g = asset.mediaSelectionGroup(forMediaCharacteristic: .audible) { t.audio = g.options.map { $0.displayName } }
            if let g = asset.mediaSelectionGroup(forMediaCharacteristic: .legible) { t.subtitles = g.options.map { $0.displayName } }
            DispatchQueue.main.async { completion(t) }
        }
    }
}

func formatTime(_ s: Double) -> String {
    guard s.isFinite, s >= 0 else { return "–:––" }
    let x = Int(s.rounded(.down))
    let h = x / 3600, m = (x % 3600) / 60, sec = x % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}

/// Avisa cuando cambia la galería (videos nuevos o borrados).
final class PhotosWatcher: NSObject, PHPhotoLibraryChangeObserver {
    static let shared = PhotosWatcher()
    private var pending = false
    func photoLibraryDidChange(_ changeInstance: PHChange) {
        DispatchQueue.main.async {
            guard !self.pending else { return }
            self.pending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.pending = false; VideoLibrary.shared.reload() }
        }
    }
}
