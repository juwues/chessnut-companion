import UIKit

/// Die App ist hochkant gebaut. Nur die Partie darf sich drehen, was sie dort zeigt, steht in der Spezifikation unter P25.
@MainActor
enum ScreenOrientation {
    fileprivate static var allowed = UIInterfaceOrientationMask.portrait

    static func allowLandscape(_ isAllowed: Bool) {
        allowed = isAllowed ? .allButUpsideDown : .portrait
        scene?.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        if !isAllowed { turn(to: .portrait) }
    }

    /// Dreht die Anzeige, auch wenn die Ausrichtungssperre an ist oder das Telefon noch quer liegt.
    static func turn(to orientation: UIInterfaceOrientationMask) {
        scene?.requestGeometryUpdate(.iOS(interfaceOrientations: orientation))
    }

    private static var scene: UIWindowScene? { UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first }
}

/// SwiftUI kennt keine Ausrichtung je Bildschirm, deshalb fragt iOS hier nach.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        ScreenOrientation.allowed
    }
}
