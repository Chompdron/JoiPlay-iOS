import CRenPlayBridge
import SwiftUI

@main
struct JoiPlayApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState.shared

    var body: some Scene {
        WindowGroup {
            LauncherView()
                .environmentObject(appState)
                .onOpenURL { appState.importItems([$0]) }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// SDL pide la ventana al delegado al crear la suya.
    @objc var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        renplay_install_sdl_scene_bridge()
        return true
    }

    /// Un juego puede fijar el giro de la pantalla mientras está abierto.
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        switch renplay_get_preferred_orientation() {
        case 1: return .landscapeLeft
        case 2: return .landscapeRight
        case 3: return [.portrait, .portraitUpsideDown]
        case 4: return .landscape
        default: return .allButUpsideDown
        }
    }
}
