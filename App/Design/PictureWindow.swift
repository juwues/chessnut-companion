import ChessDomain
import SwiftUI

// Fenster, das etwas zeigt und erklärt: oben ein Bild auf Filz, darunter der Text. Die Einführung füllt damit den Bildschirm, eine einzelne Karte ist so hoch wie ihr Inhalt.

extension View {
    /// Schwebt über dem Bildschirm, die App dahinter bleibt abgedunkelt zu sehen. Eigene Ebene statt Systemfenster: Ein Sheet sähe aus, als ließe es sich nach unten wegziehen.
    ///
    /// An der Wurzel verwenden, sonst liegt die Kopfleiste darüber. Was dahinter liegt, muss dort mit `accessibilityHidden` verschwinden.
    func pictureWindow(isPresented: Binding<Bool>, fillsScreen: Bool = false, @ViewBuilder content: () -> some View) -> some View {
        overlay {
            ZStack {
                if isPresented.wrappedValue { PictureWindow(fillsScreen: fillsScreen, close: { isPresented.wrappedValue = false }, content: content()) }
            }
            .animation(.page, value: isPresented.wrappedValue)
        }
    }
}

private struct PictureWindow<Content: View>: View {
    var fillsScreen: Bool
    var close: () -> Void
    var content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Passt zu den Knöpfen im Fenster: deren Ecken plus der Abstand zum Rand.
        let shape = RoundedRectangle(cornerRadius: 36, style: .continuous)
        // Um eine einzelne Karte bleibt mehr vom Bildschirm zu sehen. Dessen Hauptaktion darf ihr keine Konkurrenz machen.
        Color.black.opacity(fillsScreen ? 0.4 : 0.6).ignoresSafeArea().accessibilityHidden(true).zIndex(0).transition(.opacity)
        content
            .background(Color.ground)
            .foregroundStyle(Color.ink)
            .clipShape(shape)
            .background { shape.fill(Color.ground).shadow(color: .black.opacity(0.4), radius: 28, y: 12) }
            // Im Dunkeln trägt der Schatten nicht, dort hält die Kante das Fenster vom Hintergrund ab.
            .overlay { shape.strokeBorder(.white.opacity(0.22)).allowsHitTesting(false) }
            .frame(maxWidth: fillsScreen ? 520 : 440, maxHeight: 840)
            // Schmaler als der Rand der Bildschirme dahinter, sonst schauten deren Knöpfe seitlich hervor.
            .padding(12)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape, close)
            // Sonst bliebe VoiceOver auf dem Bildschirm dahinter stehen.
            .onAppear { AccessibilityNotification.ScreenChanged().post() }
            .compositingGroup()
            // Sonst rutscht die Abdunklung beim Ausblenden über das Fenster.
            .zIndex(1)
            // Geht schneller, als es kommt: Sonst stehen beim Ausblenden zwei Texte übereinander.
            .transition(.asymmetric(insertion: appearance, removal: appearance.animation(.easeIn(duration: 0.18))))
    }

    private var appearance: AnyTransition { reduceMotion ? .opacity : .opacity.animation(.easeOut(duration: 0.12)).combined(with: .scale(scale: 0.96)) }
}

/// Zweigeteilte Seite: oben das Bild auf Filz, darunter Titel und Inhalt. Rollt erst, wenn der Inhalt nicht passt.
/// Das Bild ist Zierde, seine Aussage steht im Text.
struct PicturePage<Picture: View, Content: View>: View {
    var title: String
    var text: String?
    var pictureHeight: CGFloat
    @ViewBuilder var picture: Picture
    /// Meist `FeatureRow`.
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            picture
                .frame(maxWidth: .infinity)
                .frame(height: pictureHeight)
                .background(.felt, ignoresSafeAreaEdges: [])
                .dynamicTypeSize(.large)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                explanation
                // Zeigt kurz den Balken, sonst sieht die Seite bei großer Schrift zu Ende aus.
                ScrollView { explanation }.scrollIndicatorsFlash(onAppear: true)
            }
        }
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 20) {
            WindowMessage(title, text)
            VStack(alignment: .leading, spacing: 16) { content }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 440, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(20)
    }
}

/// Was etwas kann, in einer Zeile: vorn ein Brettfeld mit Zeichen (`FieldMark`) oder Figur (`PieceTile` in 44), daneben worum es geht und ein Satz dazu.
struct FeatureRow<Mark: View>: View {
    var title: String
    var text: String
    /// Leise hinter dem Titel, zum Beispiel „Optional“.
    var note: String?
    @ViewBuilder var mark: Mark

    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String, _ text: String, note: String? = nil, @ViewBuilder mark: () -> Mark) {
        self.title = title
        self.text = text
        self.note = note
        self.mark = mark()
    }

    var body: some View {
        // Bei sehr großer Schrift gehört die ganze Breite den Wörtern.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            mark.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).fontWeight(.semibold)
                    if let note { Text(note).foregroundStyle(Color.inkMuted) }
                }
                Text(text).foregroundStyle(Color.inkMuted)
            }
            .font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }
}

extension FeatureRow where Mark == FieldMark {
    init(_ title: String, _ text: String, note: String? = nil, symbol: String) {
        self.init(title, text, note: note) { FieldMark(symbol: symbol) }
    }
}

/// Ein Brettfeld mit einem weißen Zeichen, passend zu `PieceTile`. Ohne Zeichen leuchtet darauf die LED, auf Wunsch unter einer Figur.
struct FieldMark: View {
    var symbol: String?
    var piece: Piece?

    var body: some View {
        ZStack {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white).shadow(color: .black.opacity(0.25), radius: 1, y: 1)
            } else {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(RadialGradient(colors: [BoardView.ledCore, BoardView.led], center: .center, startRadius: 0, endRadius: 24))
                if let piece { Image(piece.imageName).resizable().scaledToFit().frame(width: 36, height: 36) }
            }
        }
        .frame(width: 44, height: 44)
        .boardSquare(12)
        .accessibilityHidden(true)
    }
}

/// Deckender Grund für die Knöpfe unten im Fenster. Darüber läuft rollender Text weich aus, bei sehr großer Schrift über eine ganze Zeile.
struct FooterGround: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let fade: CGFloat = typeSize.isAccessibilitySize ? 40 : 16
        VStack(spacing: 0) {
            LinearGradient(colors: [.ground.opacity(0), .ground], startPoint: .top, endPoint: .bottom).frame(height: fade)
            Color.ground
        }
        .padding(.top, -fade)
        .allowsHitTesting(false)
    }
}
