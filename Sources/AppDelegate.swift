import UIKit

@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.backgroundColor = Theme.current.base
        w.tintColor = Theme.accent
        w.rootViewController = UIDevice.current.userInterfaceIdiom == .pad ? IPadRootViewController() : MainTabBarController()
        w.makeKeyAndVisible()
        window = w
        VideoLibrary.shared.reload()
        // La primera vez pide permiso para ver lo sincronizado con iTunes.
        VideoLibrary.shared.requestMediaAccess {
            VideoLibrary.shared.reload()
            VideoLibrary.shared.requestPhotosAccess { VideoLibrary.shared.reload() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { CloudStore.shared.autoSync() }
        return true
    }

    /// Videos que llegan por AirDrop o «Abrir en VideoVox».
    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        guard url.isFileURL else { return false }
        let inInbox = url.path.contains("/Inbox/")
        guard let dest = VideoLibrary.shared.importFile(url, move: inInbox) else {
            window?.rootViewController?.topMost.toast("No se pudo guardar el video recibido.")
            return false
        }
        window?.rootViewController?.topMost.toast("Recibido: \(VideoLibrary.cleanName(dest.lastPathComponent)). Está en «Mis videos».")
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) { Playback.shared.saveProgress() }
    func applicationWillTerminate(_ application: UIApplication) { Playback.shared.saveProgress() }
    func applicationWillEnterForeground(_ application: UIApplication) { VideoLibrary.shared.reload() }
}
