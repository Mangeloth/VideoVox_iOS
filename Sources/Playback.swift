import UIKit
import AVFoundation
import MediaPlayer
import Photos

/// Reproducción compartida: la usan el reproductor en pantalla y el control de AirPlay con rueda.
final class Playback: NSObject {
    static let shared = Playback()
    static let changed = Notification.Name("VideoVoxPlaybackChanged")
    static let routeChanged = Notification.Name("VideoVoxRouteChanged")
    static let tick = Notification.Name("VideoVoxPlaybackTick")

    let player = AVPlayer()
    private(set) var video: Video?
    private(set) var asset: AVAsset?
    private(set) var chapters: [Chapter] = []
    private(set) var realChapters = false
    private(set) var duration: Double = 0
    private var timeObserver: Any?
    private var statusObs: NSKeyValueObservation?
    private var externalObs: NSKeyValueObservation?
    private var rateObs: NSKeyValueObservation?
    private var lastSave = Date.distantPast
    private var endObserver: NSObjectProtocol?

    var isPlaying: Bool { player.rate != 0 }
    var currentTime: Double { let t = player.currentTime().seconds; return t.isFinite ? t : 0 }
    /// true cuando el video se está viendo en la tele (AirPlay).
    var isExternal: Bool { player.isExternalPlaybackActive }
    var chapterIndex: Int { Chapters.index(of: currentTime, in: chapters) }

    private override init() {
        super.init()
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        // «Video de larga duración»: así iOS ofrece las teles y Apple TV como destino del video, no solo bocinas.
        if #available(iOS 13.0, *) {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo, options: [])
        } else {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] _ in
            self?.onTick()
        }
        externalObs = player.observe(\.isExternalPlaybackActive, options: [.new]) { _, _ in
            DispatchQueue.main.async { NotificationCenter.default.post(name: Playback.routeChanged, object: nil) }
        }
        rateObs = player.observe(\.rate, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.updateNowPlaying()
                NotificationCenter.default.post(name: Playback.changed, object: nil)
            }
        }
        setupRemoteCommands()
    }

    /// Abre un video. `from` nil = donde te quedaste.
    func open(_ v: Video, from: Double? = nil, completion: @escaping (Bool) -> Void) {
        saveProgress()
        VideoLibrary.shared.asset(for: v) { [weak self] asset in
            guard let self = self, let asset = asset else { completion(false); return }
            try? AVAudioSession.sharedInstance().setActive(true)
            self.video = v
            self.asset = asset
            self.airplayCopyFor = nil
            self.copyState = "sin copia"
            self.duration = v.duration
            self.chapters = Chapters.automatic(v.duration)
            self.realChapters = false
            let item = self.makeItem(asset, for: v)
            self.player.replaceCurrentItem(with: item)
            let start = from ?? WatchProgress.shared.position(v.id)
            if start > 1 { self.player.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
            Chapters.load(asset, duration: v.duration) { [weak self] list, real in
                guard let self = self, self.video?.id == v.id else { return }
                self.chapters = list
                self.realChapters = real
                NotificationCenter.default.post(name: Playback.changed, object: nil)
            }
            self.player.play()
            self.updateNowPlaying()
            self.loadArtwork(v)
            NotificationCenter.default.post(name: Playback.changed, object: nil)
            completion(true)
        }
    }

    /// Crea el elemento de reproducción y engancha sus avisos (estado, fin del video).
    private func makeItem(_ asset: AVAsset, for v: Video) -> AVPlayerItem {
            let item = AVPlayerItem(asset: asset)
            self.statusObs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if it.status == .readyToPlay {
                        let d = it.duration.seconds
                        if d.isFinite, d > 0, abs(d - self.duration) > 1 {
                            self.duration = d
                            VideoLibrary.shared.rememberDuration(v.id, d)
                            if !self.realChapters { self.chapters = Chapters.automatic(d) }
                        }
                        self.updateNowPlaying()
                        NotificationCenter.default.post(name: Playback.changed, object: nil)
                    } else if it.status == .failed {
                        NotificationCenter.default.post(name: Playback.changed, object: it.error)
                    }
                }
            }
            if let e = self.endObserver { NotificationCenter.default.removeObserver(e) }
            self.endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                guard let self = self, let v = self.video else { return }
                WatchProgress.shared.markSeen(v.id, true)
                NotificationCenter.default.post(name: Playback.changed, object: nil)
            }
        return item
    }

    // MARK: Fotos → tele
    // La tele le pide el archivo al teléfono. Si el video de Fotos no es un archivo simple (cámara lenta, editado) o la tele
    // no lo pudo abrir, se hace una copia temporal dentro de la app y se cambia a ella.
    private var airplayCopyFor: String?
    var copyState = "sin copia"

    func prepareForAirPlay(force: Bool = false, status: @escaping (String) -> Void) {
        guard let v = video else { return }
        guard case .photos(let id) = v.source else { copyState = "no es de Fotos"; return }
        // Un video normal de Fotos ya es un archivo y la tele lo puede pedir tal cual. Los de cámara lenta o editados
        // no lo son (iOS los arma al vuelo) y necesitan la copia desde el principio.
        if !force, asset is AVURLAsset { copyState = "directo, sin copia"; return }
        guard airplayCopyFor != v.id, let pa = VideoLibrary.photoAsset(id) else { return }
        let res = PHAssetResource.assetResources(for: pa)
        guard let r = res.first(where: { $0.type == .fullSizeVideo }) ?? res.first(where: { $0.type == .video }) else { return }
        airplayCopyFor = v.id
        copyState = "copiando"
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("airplay")
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let ext = (r.originalFilename as NSString).pathExtension
        let dest = dir.appendingPathComponent("video." + (ext.isEmpty ? "mov" : ext))
        let o = PHAssetResourceRequestOptions()
        o.isNetworkAccessAllowed = true
        status("Preparando el video para la tele…")
        PHAssetResourceManager.default().writeData(for: r, toFile: dest, options: o) { [weak self] err in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard err == nil, self.video?.id == v.id else { self.copyState = "falló: \(err?.localizedDescription ?? "otro video")"; self.airplayCopyFor = nil; try? FileManager.default.removeItem(at: dest); return }
                let t = self.player.currentTime()
                let wasPlaying = self.player.rate > 0 || self.player.timeControlStatus != .paused
                let asset = AVURLAsset(url: dest)
                self.asset = asset
                self.player.replaceCurrentItem(with: self.makeItem(asset, for: v))
                self.player.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero) { _ in if wasPlaying { self.player.play() } }
                self.copyState = "lista"
                status("Listo para la tele")
            }
        }
    }

    /// Texto corto para saber qué ve iOS (se muestra si el video no llega a la tele).
    var diagnosis: String {
        let it = player.currentItem
        let kind = it.map { String(describing: type(of: $0.asset)) } ?? "sin video"
        return "\(kind), salidas \(it?.outputs.count ?? 0), permite \(player.allowsExternalPlayback ? "sí" : "no")"
    }

    /// Segundo intento cuando la tele se conectó solo como audio.
    func retryExternal(status: @escaping (String) -> Void) {
        if case .photos? = video?.source, airplayCopyFor != video?.id { prepareForAirPlay(force: true, status: status) }
        else { kickExternalVideo() }
    }

    /// Reinicia el envío a la tele: sin tomas de cuadros y con un elemento nuevo en el mismo segundo.
    func kickExternalVideo() {
        guard let v = video, let a = asset else { return }
        let t = player.currentTime()
        let playing = player.timeControlStatus != .paused
        player.allowsExternalPlayback = false
        player.allowsExternalPlayback = true
        player.replaceCurrentItem(with: makeItem(a, for: v))
        player.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in if playing { self?.player.play() } }
    }

    func togglePlay() { isPlaying ? player.pause() : player.play() }

    func seek(_ t: Double, precise: Bool = false) {
        let x = min(max(t, 0), max(duration - 0.5, 0))
        let tol = precise ? CMTime.zero : CMTime(seconds: 0.5, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: x, preferredTimescale: 600), toleranceBefore: tol, toleranceAfter: tol)
        updateNowPlaying(at: x)
    }

    func skip(_ s: Double) { seek(currentTime + s, precise: true) }

    func goToChapter(_ i: Int) {
        guard !chapters.isEmpty else { return }
        seek(chapters[min(max(i, 0), chapters.count - 1)].start, precise: true)
    }
    func nextChapter() { goToChapter(chapterIndex + 1) }
    /// Como en el iPod: si ya avanzaste un poco, regresa al inicio del capítulo; si no, al anterior.
    func previousChapter() {
        let i = chapterIndex
        if i < chapters.count, currentTime - chapters[i].start > 3 { goToChapter(i) } else { goToChapter(i - 1) }
    }

    /// Detiene y guarda. Si se está viendo en la tele, sigue sonando allá a menos que `force`.
    func stop(force: Bool = false) {
        saveProgress()
        if isExternal && !force { return }
        player.pause()
        player.replaceCurrentItem(with: nil)
        video = nil
        asset = nil
        chapters = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        NotificationCenter.default.post(name: Playback.changed, object: nil)
    }

    /// Regresa el video del Apple TV a este equipo.
    func stopExternal() {
        player.allowsExternalPlayback = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.player.allowsExternalPlayback = true }
    }

    func saveProgress() {
        guard let v = video, duration > 0 else { return }
        WatchProgress.shared.save(v.id, position: currentTime, duration: duration)
    }

    private func onTick() {
        guard video != nil else { return }
        if Date().timeIntervalSince(lastSave) > 5 { lastSave = Date(); saveProgress() }
        NotificationCenter.default.post(name: Playback.tick, object: nil)
    }

    // Pistas de audio y subtítulos
    func options(_ c: AVMediaCharacteristic) -> (group: AVMediaSelectionGroup, selected: AVMediaSelectionOption?)? {
        guard let item = player.currentItem, let g = item.asset.mediaSelectionGroup(forMediaCharacteristic: c) else { return nil }
        let sel: AVMediaSelectionOption?
        if #available(iOS 9.0, *) { sel = item.currentMediaSelection.selectedMediaOption(in: g) } else { sel = nil }
        return (g, sel)
    }
    func select(_ o: AVMediaSelectionOption?, in g: AVMediaSelectionGroup) {
        player.currentItem?.select(o, in: g)
    }

    // Pantalla de bloqueo y Centro de control (útil mientras se ve en la tele)
    private var artwork: MPMediaItemArtwork?
    private func loadArtwork(_ v: Video) {
        artwork = nil
        Thumbnails.shared.image(for: v) { [weak self] img in
            guard let self = self, let img = img, self.video?.id == v.id else { return }
            self.artwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            self.updateNowPlaying()
        }
    }
    private func updateNowPlaying(at t: Double? = nil) {
        guard let v = video else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: v.title,
            MPMediaItemPropertyArtist: v.subtitle,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: t ?? currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: player.rate,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue
        ]
        if let a = artwork { info[MPMediaItemPropertyArtwork] = a }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in self?.player.play(); return .success }
        c.pauseCommand.addTarget { [weak self] _ in self?.player.pause(); return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in self?.togglePlay(); return .success }
        c.skipForwardCommand.preferredIntervals = [15]
        c.skipBackwardCommand.preferredIntervals = [15]
        c.skipForwardCommand.addTarget { [weak self] _ in self?.skip(15); return .success }
        c.skipBackwardCommand.addTarget { [weak self] _ in self?.skip(-15); return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(e.positionTime, precise: true); return .success
        }
    }
}
