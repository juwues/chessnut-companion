import PlaySession
import SwiftUI

/// Öffnet die Partie, ohne dass eine Seite hereinfährt: Die alte blendet aus, darunter liegt schon die neue und zeigt erst nur das Brett (`GameEntrance`).
@MainActor
enum PageCurtain {
    static func open(_ change: () -> Void) {
        let old = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.keyWindow.flatMap { window in
            window.snapshotView(afterScreenUpdates: false).map { (window, $0) }
        }
        if let (window, page) = old {
            // Fängt auch Tipps ab, die noch der alten Seite galten.
            window.addSubview(page)
            UIView.animate(withDuration: 0.18, delay: 0.06, options: .curveEaseIn) { page.alpha = 0 } completion: { _ in page.removeFromSuperview() }
        }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }
}

/// Bringt das Brett an seinen Platz in der Partie, von der Stelle auf der Startseite aus oder aus dem Nichts.
struct BoardArrival: ViewModifier {
    var hasArrived: Bool
    var way: GameEntrance.Way
    /// Wo das Brett auf der Startseite lag, in der Lage auf dem Bildschirm.
    var start: CGRect?
    var maxTableWidth: CGFloat

    @State private var place: CGRect?

    func body(content: Content) -> some View {
        content
            .scaleEffect(hasArrived ? 1 : scale)
            .offset(hasArrived ? .zero : offset)
            .animation(.smooth(duration: 0.5), value: hasArrived)
            .opacity(hasArrived || origin != nil ? 1 : 0)
            .animation(.easeOut(duration: 0.22), value: hasArrived)
            // Außen gemessen, also dort, wo es am Ende liegt.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place = $0 }
    }

    /// Erst wenn beide Stellen bekannt sind.
    private var origin: (start: CGRect, place: CGRect)? {
        guard way == .stays, let start, let place, place.width > 0 else { return nil }
        return (start, place)
    }

    private var scale: CGFloat {
        if let (start, place) = origin { return start.width / TurningBoard.tableWidth(beside: place.width, max: maxTableWidth) }
        return way == .still ? 1 : 0.95
    }

    private var offset: CGSize {
        if let (start, place) = origin { return CGSize(width: start.midX - place.midX, height: start.midY - place.midY) }
        return CGSize(width: 0, height: way == .still ? 0 : 26)
    }
}

/// Teil des Bildschirms, der mit dem Brett nichts zu tun hat. In den besonderen Momenten gehört ihm allein die Bühne.
struct Supporting: ViewModifier {
    var isShown: Bool
    /// Wartet, bis geht, was vorher dort war.
    var delay = 0.0

    func body(content: Content) -> some View {
        content.opacity(isShown ? 1 : 0).animation(isShown ? .easeOut(duration: 0.25).delay(delay) : .easeIn(duration: 0.12), value: isShown)
    }
}
