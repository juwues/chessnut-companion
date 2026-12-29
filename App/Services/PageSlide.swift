import UIKit

/// iOS zeigt keinen Übergang, wenn eine Seite an die Stelle einer anderen tritt und der Weg dabei gleich lang bleibt,
/// etwa von „Neue Partie“ in die Partie. Hier kommt die neue Seite trotzdem von rechts herein, wie jede andere.
@MainActor
enum PageSlide {
    static func run() {
        guard let view = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first?.keyWindow?.rootViewController?.view else { return }
        let slide = CATransition()
        slide.duration = 0.35
        slide.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
        if UIAccessibility.isReduceMotionEnabled {
            slide.type = .fade
        } else {
            slide.type = .push
            slide.subtype = .fromRight
        }
        view.layer.add(slide, forKey: kCATransition)
    }
}
