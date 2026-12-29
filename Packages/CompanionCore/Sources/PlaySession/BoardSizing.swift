import Foundation

/// Wie breit das Brett in der Partie ist. Es wechselt nur zwischen festen Größen, sonst wäre es bei jeder Zeile Text eine andere.
public enum BoardSizing: Equatable, Sendable {
    /// Beim Spielen auf dem Bildschirm: immer die volle Breite.
    case playing
    /// Darunter steht etwas, das man mit dem Brett zusammen sehen soll, etwa was der Coach sagt.
    case sharing
    /// Mit echtem Brett hat man die Stellung schon vor sich, dann zählt die Überschrift.
    case atBoard
    /// Die Schlussstellung, so breit wie Überschrift und Knöpfe.
    case over

    /// `taken`: Höhe, die alles andere samt Abständen braucht, was ohne Rollen zu sehen sein soll.
    public func width(in viewport: CGSize, beside taken: CGFloat) -> CGFloat {
        let full = max(0, viewport.width - 8), room = viewport.height - taken
        switch self {
        case .playing: return full
        case .sharing: return room >= full ? full : full * 0.7
        case .atBoard: return min(full * 0.8, max(full * 0.5, room))
        case .over: return min(viewport.width - 32, max(full * 0.5, room))
        }
    }
}
