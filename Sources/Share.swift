import UIKit
import AVFoundation
import MobileCoreServices
import Photos

/// Enviar un video por AirDrop (o a cualquier app) y recibir videos de la app Archivos.
enum Share {
    /// Deja el video listo como archivo y abre la hoja de compartir (AirDrop aparece arriba).
    static func send(_ v: Video, from vc: UIViewController, anchor: UIView) {
        switch v.source {
        case .photos(let id):
            // De la galería se saca una copia tal cual (sin recomprimir) para mandarla.
            guard let pa = VideoLibrary.photoAsset(id) else { vc.toast("Este video ya no está en la galería."); return }
            let o = PHVideoRequestOptions()
            o.isNetworkAccessAllowed = true
            o.version = .current
            let wait = UIAlertController(title: "Preparando el video…", message: "Si está en Fotos de iCloud primero se descarga.", preferredStyle: .alert)
            var session: AVAssetExportSession?
            var cancelled = false
            wait.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in cancelled = true; session?.cancelExport() })
            vc.present(wait, animated: true)
            PHImageManager.default().requestExportSession(forVideo: pa, options: o, exportPreset: AVAssetExportPresetPassthrough) { ex, _ in
                DispatchQueue.main.async {
                    guard let ex = ex, !cancelled else { wait.dismiss(animated: true) { if !cancelled { vc.toast("No se pudo preparar el video.") } }; return }
                    session = ex
                    let res = PHAssetResource.assetResources(for: pa).first { $0.type == .video || $0.type == .fullSizeVideo }
                    let name = ((res?.originalFilename ?? v.title) as NSString).deletingPathExtension
                    let out = FileManager.default.temporaryDirectory.appendingPathComponent(name + ".mov")
                    try? FileManager.default.removeItem(at: out)
                    ex.outputURL = out
                    ex.outputFileType = .mov
                    ex.exportAsynchronously {
                        DispatchQueue.main.async {
                            wait.dismiss(animated: true) {
                                if ex.status == .completed { present([out], from: vc, anchor: anchor) }
                                else if ex.status != .cancelled { vc.toast("No se pudo preparar el video.") }
                            }
                        }
                    }
                }
            }
        case .local(let u):
            present([u], from: vc, anchor: anchor)
        case .cloud(let f):
            if let u = CloudStore.shared.localURL(f) { present([u], from: vc, anchor: anchor); return }
            let al = UIAlertController(title: "Primero hay que bajarlo",
                                       message: "Este video está en la nube. Para mandarlo por AirDrop se descarga completo y queda guardado sin conexión.", preferredStyle: .alert)
            al.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
            al.addAction(UIAlertAction(title: "Descargar y enviar", style: .default) { _ in
                vc.toast("Descargando «\(v.title)»…")
                CloudStore.shared.download(f) { url in
                    guard let url = url else { vc.toast("No se pudo descargar."); return }
                    present([url], from: vc.topMost, anchor: anchor)
                }
            })
            vc.present(al, animated: true)
        case .itunes(_, let u):
            // Lo sincronizado con iTunes no es un archivo suelto: se copia tal cual (sin recomprimir) a un archivo temporal.
            let asset = AVURLAsset(url: u)
            guard let ex = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else { vc.toast("Este video no se puede exportar."); return }
            let safe = v.title.components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|")).joined(separator: " ")
            let out = FileManager.default.temporaryDirectory.appendingPathComponent(safe + ".m4v")
            try? FileManager.default.removeItem(at: out)
            ex.outputURL = out
            ex.outputFileType = ex.supportedFileTypes.contains(.m4v) ? .m4v : .mov
            let wait = UIAlertController(title: "Preparando el video…", message: "Unos segundos, se copia sin perder calidad.", preferredStyle: .alert)
            wait.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in ex.cancelExport() })
            vc.present(wait, animated: true)
            ex.exportAsynchronously {
                DispatchQueue.main.async {
                    wait.dismiss(animated: true) {
                        if ex.status == .completed { present([out], from: vc, anchor: anchor) }
                        else if ex.status != .cancelled { vc.toast("No se pudo preparar el video.") }
                    }
                }
            }
        }
    }

    private static func present(_ items: [Any], from vc: UIViewController, anchor: UIView) {
        let a = UIActivityViewController(activityItems: items, applicationActivities: nil)
        a.popoverPresentationController?.sourceView = anchor
        a.popoverPresentationController?.sourceRect = anchor.bounds
        vc.present(a, animated: true)
    }
}

/// Elegir videos desde la app Archivos (iCloud Drive, USB, etc.) y copiarlos a VideoVox.
final class FilesImporter: NSObject, UIDocumentPickerDelegate {
    static let shared = FilesImporter()
    private weak var host: UIViewController?

    func pick(from vc: UIViewController) {
        host = vc
        let p = UIDocumentPickerViewController(documentTypes: [kUTTypeMovie as String], in: .import)
        p.allowsMultipleSelection = true
        p.delegate = self
        vc.present(p, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let n = urls.compactMap { VideoLibrary.shared.importFile($0, move: true) }.count
        host?.toast(n == 1 ? "Video agregado." : "\(n) videos agregados.")
    }
}
