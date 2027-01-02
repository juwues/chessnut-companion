import PlaySession
import SwiftUI

/// Jemand möchte mit dir spielen: eine Einladung von Lichess, oder der andere hat eure Partie an zwei Geräten wieder geöffnet.
struct BannerInvitation: Identifiable {
    var id: String
    var name: String
    var title: String
    var detail: String
    /// Was Antippen bewirkt.
    var hint: String
    var open: () -> Void
    /// Gesehen oder weggewischt.
    var close: () -> Void
}

extension View {
    /// Zeigt Einladungen am oberen Rand, auf jedem Bildschirm und ohne Erlaubnis für Mitteilungen.
    /// `isCovered`: Etwas liegt davor, dann warten sie.
    func invitationBanner(isCovered: Bool) -> some View { modifier(InvitationBanner(isCovered: isCovered)) }
}

/// Bedient sich wie eine Mitteilung von iOS: Antippen führt hin, Hochwischen schließt, nach kurzer Zeit geht sie von selbst.
/// Verpasst ist damit nichts, die Startseite nennt die Einladung weiter und bietet die Partie zum Weiterspielen an.
private struct InvitationBanner: ViewModifier {
    var isCovered: Bool

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var shown: BannerInvitation?
    @State private var pull: CGFloat = 0
    @GestureState private var isTouched = false

    private var isLandscape: Bool { verticalSizeClass == .compact }
    /// Die große Uhr verdeckt man nicht.
    private var hidesForClock: Bool { isLandscape && model.session?.servesAsClock(isAtBoard: model.isAtBoard) == true }
    private var due: BannerInvitation? { isCovered || hidesForClock ? nil : model.invitation }

    func body(content: Content) -> some View {
        content
            // Quer liegt sie über der Leiste neben dem Brett, nicht auf dem Brett.
            .overlay(alignment: isLandscape ? model.isAtBoard ? .topLeading : .topTrailing : .top) {
                ZStack {
                    if let shown {
                        InvitationLabel(name: shown.name, title: shown.title, detail: shown.detail)
                            .frame(maxWidth: isLandscape ? 350 : nil)
                            .offset(y: pull)
                            .gesture(touch(shown))
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityHint(shown.hint)
                            .accessibilityAction { open(shown) }
                            .accessibilityAction(named: "Ausblenden") { shown.close() }
                            .accessibilityAction(.escape) { shown.close() }
                            // Ganz aus dem Bild, `move` hielte schon unter der Uhrzeit an. Ohne Überblenden, sonst scheint die Kopfleiste durch.
                            .transition(reduceMotion ? .opacity : .offset(y: -200))
                    }
                }
                .animation(.page, value: shown?.id)
            }
            .onChange(of: isTouched) {
                // Losgelassen, ohne zu schließen, auch wenn iOS die Berührung abbricht: zurück an den Platz.
                if !isTouched, shown?.id == due?.id { withAnimation(.page) { pull = 0 } }
            }
            .task(id: due?.id) {
                if shown != nil, shown?.id != due?.id {
                    shown = nil
                    // Folgt gleich die nächste, geht erst die alte.
                    guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
                }
                guard let due else { return }
                // Fenster und Rückfragen legt iOS über alles, dahinter liefe die Zeit ungesehen ab.
                while UIApplication.shared.isPresentingWindow {
                    guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
                }
                pull = 0
                shown = due
                var message = AttributedString("\(due.title), \(due.detail)")
                message.accessibilitySpeechAnnouncementPriority = .high
                AccessibilityNotification.Announcement(message).post()
                // Mit VoiceOver dauert der Weg dorthin länger.
                guard (try? await Task.sleep(for: model.invitationLimit * (UIAccessibility.isVoiceOverRunning ? 3 : 1))) != nil else { return }
                // Unter dem Finger geht sie nicht weg.
                while isTouched {
                    guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
                }
                due.close()
            }
    }

    /// Folgt dem Finger nach oben. Nach unten gibt es nichts aufzuziehen.
    /// Tippen und Wischen in einer Geste: Neben `onTapGesture` zählte ein kurzer Wisch als Tippen und öffnete, was man loswerden wollte.
    private func touch(_ invitation: BannerInvitation) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouched) { _, touched, _ in touched = true }
            .onChanged { pull = min(0, $0.translation.height) }
            .onEnded { drag in
                let way = drag.translation
                if hypot(way.width, way.height) < 10 { return open(invitation) }
                if way.height < 0, drag.predictedEndTranslation.height < -24 { invitation.close() }
            }
    }

    /// Erst weg, dann die neue Seite: Der Seitenwechsel nähme den Banner sonst mit, auf beiden Seiten zugleich.
    private func open(_ invitation: BannerInvitation) {
        var cut = Transaction()
        cut.disablesAnimations = true
        withTransaction(cut) { shown = nil }
        Task {
            try? await Task.sleep(for: .milliseconds(40))
            invitation.open()
        }
    }
}

/// Fläche der Einladung. So niedrig, dass sie in der Partie nur die Kopfleiste verdeckt.
struct InvitationLabel: View {
    var name: String
    var title: String
    var detail: String

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            // Bei sehr großer Schrift braucht der Text die ganze Breite.
            if !typeSize.isAccessibilitySize {
                Text(name.prefix(1).uppercased())
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(Color.quiet, in: .circle)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.subheadline.weight(.semibold))
                // Sonst reichte die Fläche bei sehr großer Schrift weit über das Brett. Dort, wo man annimmt, steht es noch einmal.
                if !typeSize.isAccessibilitySize { Text(detail).font(.footnote).foregroundStyle(Color.inkMuted) }
            }
            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Color.ink)
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .padding(.vertical, 8)
        .floating(in: .rect(cornerRadius: 26, style: .continuous), tint: Color.surface.opacity(0.9))
        .frame(maxWidth: 520)
        .padding(.horizontal, 12)
    }
}

private extension UIApplication {
    /// Ein Sheet, eine Rückfrage oder das Teilen-Fenster ist offen.
    var isPresentingWindow: Bool {
        connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.contains { $0.presentedViewController != nil }
    }
}
