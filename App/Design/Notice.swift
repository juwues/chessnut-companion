import SwiftUI

/// Kurze Rückmeldung am unteren Rand. Nur für Aktionen, denen man sonst nicht ansieht, dass sie angekommen sind,
/// etwa eine Wahl in einem Menü, das sich dabei schließt.
struct Notice: Equatable {
    fileprivate let id = UUID()
    var text: String
    /// Erklärt den Satz darüber. Damit bleibt der Hinweis länger stehen.
    var detail: String?
    var symbol: String
    /// Für den, der gegenüber am selben Gerät sitzt: am oberen Rand und zu ihm gedreht.
    var isForFarSide = false
}

extension View {
    /// Steht über der Leiste am unteren Rand, wenn es innerhalb von `safeAreaBar` angewandt wird, und geht von selbst wieder.
    /// `lift`: Höhe der Knöpfe, die ohne eigene Leiste ganz unten auf der Seite stehen. Er bleibt auch dort darüber.
    /// `farLift`: ebenso für den, der gegenüber sitzt.
    func notice(_ notice: Binding<Notice?>, lift: CGFloat = 0, farLift: CGFloat = 0) -> some View {
        modifier(NoticeModifier(notice: notice, lift: lift, farLift: farLift))
    }

    /// Fläche, auf der jeder Hinweis am unteren Rand liegt.
    func noticeSurface(bottom: CGFloat = 8) -> some View {
        floating(in: .rect(cornerRadius: 26, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, bottom)
    }
}

extension AnyTransition {
    static func notice(reduceMotion: Bool) -> AnyTransition { reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity) }
}

struct NoticeLabel: View {
    var notice: Notice

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 8) {
            // Bei sehr großer Schrift braucht der Text die ganze Breite.
            if !typeSize.isAccessibilitySize { Image(systemName: notice.symbol).foregroundStyle(Color.inkMuted).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) {
                // Klein genug für eine Zeile auf dem kleinsten iPhone, auch „Computer spielt jetzt Schwarz“.
                Text(notice.text).font(.subheadline.weight(.semibold))
                if let detail = notice.detail { Text(detail).font(.footnote).foregroundStyle(Color.inkMuted) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(minHeight: 48)
        // Die Leiste darunter bringt selbst schon Abstand mit.
        .noticeSurface(bottom: 4)
    }
}

private struct NoticeModifier: ViewModifier {
    @Binding var notice: Notice?
    var lift: CGFloat
    var farLift: CGFloat

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            // Darüber statt daneben: Der Inhalt rückt nicht für etwas, das gleich wieder geht.
            .overlay(alignment: .bottom) { label(isForFarSide: false).padding(.bottom, lift) }
            .overlay(alignment: .top) { label(isForFarSide: true).rotationEffect(.degrees(180)).padding(.top, farLift) }
            .task(id: notice?.id) {
                guard let notice else { return }
                // Das Menü schließt sich gerade, ohne Vorrang fiele VoiceOver sich selbst ins Wort.
                var message = AttributedString([notice.text, notice.detail].compactMap(\.self).joined(separator: ". "))
                message.accessibilitySpeechAnnouncementPriority = .high
                AccessibilityNotification.Announcement(message).post()
                guard (try? await Task.sleep(for: notice.detail == nil ? model.noticeLimit : model.noticeLimit * 2)) != nil else { return }
                self.notice = nil
            }
    }

    private func label(isForFarSide: Bool) -> some View {
        let shown = notice?.isForFarSide == isForFarSide ? notice : nil
        return ZStack {
            if let shown {
                NoticeLabel(notice: shown)
                    // Was er verdeckt, soll man nicht blind treffen. Ein Tipp räumt ihn weg.
                    .onTapGesture { notice = nil }
                    .transition(.notice(reduceMotion: reduceMotion))
            }
        }
        // Folgt gleich der nächste Hinweis, wechselt nur der Text.
        .animation(.page, value: shown == nil)
    }
}
