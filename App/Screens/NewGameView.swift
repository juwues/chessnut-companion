import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

// Je Art der Partie ein Bildschirm: eine große Frage, darunter eine Liste mit allem, was meist so bleiben kann.

/// Gerüst aller drei Bildschirme, unten die Hauptaktion.
struct NewGameScreen<Content: View, Bar: View>: View {
    var title: String
    @ViewBuilder var content: Content
    @ViewBuilder var bar: Bar

    var body: some View {
        ScrollView { VStack(spacing: 16) { content }.padding(16) }
            .screen()
            .safeAreaBar(edge: .bottom) { VStack { bar }.padding(16).bottomBar() }
            // Die Tastatur gehört zum Eingabefeld. Sonst schöbe sie die Hauptaktion direkt darunter.
            .ignoresSafeArea(.keyboard)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// Die eine Frage, um die es auf dem Bildschirm geht.
struct NewGameQuestion<Content: View>: View {
    var text: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(text).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Startet die Partie. Steht auf dem Brett schon eine andere Stellung, kann es auch mit ihr weitergehen (P16).
private struct StartBar: View {
    var piece: Piece
    var hint: String
    /// Beide Knöpfe stehen da. Der Bildschirm macht dafür Platz.
    @Binding var offersPosition: Bool
    var start: () -> Void
    var useBoardPosition: () -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 8) {
            MainBar(piece: piece, title: offersPosition ? "Mit Grundstellung starten" : "Partie starten", subtitle: hint, action: start)
            if offersPosition {
                Button("Mit Brettstellung weiter", action: useBoardPosition).buttonStyle(.secondary).transition(.opacity)
            }
        }
        .onAppear {
            // Die Wahl steht schon da, wenn der Bildschirm kommt.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { offersPosition = model.offersBoardPosition }
        }
        .task(id: model.hub.livePlacement) {
            // Beim Aufbauen kommt der Knopf erst, wenn die Figuren ruhig stehen.
            if !offersPosition { try? await Task.sleep(for: .seconds(1)) }
            guard !Task.isCancelled else { return }
            withAnimation(.page) { offersPosition = model.offersBoardPosition }
        }
    }
}

// MARK: - Gegen Computer

struct ComputerGameView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var choice: OpponentChoice
    @State private var offersPosition = false
    @State private var isAskingForPosition = false
    /// Deine Farbe in dieser Partie, wenn sie auf der Stellung vom Brett beginnt.
    @State private var positionSide = Side.white

    init(settings: AppSettings) { _choice = State(initialValue: settings.opponentChoice) }

    var body: some View {
        @Bindable var settings = model.settings
        NewGameScreen(title: "Gegen Computer") {
            VStack(spacing: 12) {
                // Bei sehr großer Schrift oder zwei Knöpfen zählt der Platz für die Wörter.
                if !typeSize.isAccessibilitySize, !offersPosition { PieceTile(piece: Piece((side ?? .white).opposite, .knight), size: 44).transition(.opacity) }
                StrengthPicker(choice: $choice)
            }
            OptionList {
                BoardRow()
                ChoiceRow(title: "Deine Farbe", options: SideChoice.allCases, selection: $settings.side) { $0.title } menuTitle: {
                    $0 == .alternating ? "\($0.title), diesmal \(model.nextSide.title)" : $0.title
                }
                TimeControlRow(selection: $settings.timeControl)
                EngineRow(choice: $choice)
                ToggleRow(title: "Live-Coach", detail: Explanation.liveCoach, isOn: $settings.liveCoach)
            }
        } bar: {
            StartBar(piece: Piece(side ?? .white, .knight), hint: startHint, offersPosition: $offersPosition) { play(drawnSide) } useBoardPosition: {
                positionSide = drawnSide
                isAskingForPosition = true
            }
        }
        .sheet(isPresented: $isAskingForPosition) {
            BoardPositionSheet(ownSide: $positionSide) { play(positionSide, from: $0) }
        }
    }

    /// `nil`, wenn die Farbe erst beim Start gelost wird.
    private var side: Side? { model.settings.side.fixed(next: model.nextSide) }

    private var startHint: String { side.map { $0 == .white ? "Du beginnst mit Weiß" : "Dein Gegner beginnt" } ?? "Farbe wird gelost" }

    private var drawnSide: Side { side ?? (Bool.random() ? .white : .black) }

    private func play(_ side: Side, from position: ChessGame? = nil) {
        // Die Engine gilt nur für diese Partie, die Stärke auch für die nächste.
        model.settings.opponentChoice.wish = choice.wish
        model.startGame(choice.config, side: side, timeControl: model.settings.timeControl, from: position)
    }
}

// MARK: - Zu zweit

struct TwoPlayerGameView: View {
    @Environment(AppModel.self) private var model
    @State private var offersPosition = false
    @State private var isAskingForPosition = false

    var body: some View {
        @Bindable var settings = model.settings
        NewGameScreen(title: "Zu zweit") {
            // Zwei Startknöpfe nehmen den Platz des Bildes, damit die Liste darüber ohne Rollen zu sehen bleibt.
            DeviceChoice(usesTwoPhones: $settings.usesTwoPhones, showsPicture: !offersPosition)
            if settings.usesTwoPhones { twoPhones } else { onePhone }
        } bar: {
            if settings.usesTwoPhones {
                MainBar(piece: Piece(.white, .knight), title: "Einladen", subtitle: "Zeigt deinen QR-Code", symbol: "qrcode") { model.inviteNearby() }
                Button("Code scannen") { model.scanNearby() }.buttonStyle(.secondary)
            } else {
                StartBar(piece: Piece(.white, .knight), hint: "\(names?[.white] ?? "Weiß") beginnt", offersPosition: $offersPosition) { play() } useBoardPosition: { isAskingForPosition = true }
            }
        }
        // `StartBar` fehlt, wenn jeder sein Gerät hat. Beim Wechsel der Kachel soll deren Höhe trotzdem gleich bleiben.
        .onAppear { offersPosition = model.offersBoardPosition }
        .sheet(isPresented: $isAskingForPosition) { BoardPositionSheet(name: { names?[$0] ?? $0.title }) { play(from: $0) } }
    }

    @ViewBuilder private var onePhone: some View {
        @Bindable var settings = model.settings
        NewGameQuestion(text: "Wer spielt?") { players }
        OptionList {
            BoardRow()
            TimeControlRow(selection: $settings.timeControl)
            ChoiceRow(title: "Live-Coach", detail: Explanation.liveCoach, options: CoachAudience.allCases, selection: $settings.coachForTwo,
                      menuNote: "Meldungen sind für euch beide zu sehen") {
                $0.title(ownSide: settings.sideForTwo) { names?[$0] ?? $0.title }
            }
        }
    }

    /// Jeder hat sein eigenes iPhone vor sich, einer lädt ein, der andere scannt.
    @ViewBuilder private var twoPhones: some View {
        @Bindable var settings = model.settings
        NewGameQuestion(text: "Wie heißt du?") {
            NameField(prompt: "Dein Name", text: $settings.ownName, contentType: .givenName)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .outlined()
        }
        VStack(alignment: .leading, spacing: 8) {
            OptionList {
                BoardRow()
                ChoiceRow(title: "Deine Farbe", options: SideChoice.remote, selection: $settings.invitingSide, menuNote: "Gilt, wenn du einlädst") { $0.title }
            }
            Text("Coach und Tipps sind dabei aus, sonst hätte einer von euch einen Vorteil. Auswerten könnt ihr danach beide.")
                .font(.footnote)
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
        }
    }

    private func play(from position: ChessGame? = nil) {
        model.startGame(nil, side: model.settings.sideForTwo, names: names, timeControl: model.settings.timeControl, from: position)
    }

    private var names: PlayerNames? {
        let settings = model.settings
        return settings.sideForTwo == .white ? PlayerNames(white: settings.ownName, black: settings.partnerName)
            : PlayerNames(white: settings.partnerName, black: settings.ownName)
    }

    /// Weiß steht immer oben, getauscht werden die Namen.
    private var players: some View {
        VStack(spacing: 8) { ForEach(Side.allCases, id: \.self, content: field) }
            .overlay(alignment: .trailing) {
                Button { model.settings.sideForTwo = model.settings.sideForTwo.opposite } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .tinted(in: .circle)
                        // Der Knopf liegt auf der Kante beider Felder, durchscheinen soll sie nicht.
                        .background(Color.ground, in: .circle)
                }
                .buttonStyle(PressStyle())
                .padding(.trailing, 16)
                .accessibilityLabel("Farben tauschen")
                .sensoryFeedback(.selection, trigger: model.settings.sideForTwo)
            }
    }

    private func field(_ side: Side) -> some View {
        @Bindable var settings = model.settings
        let isOwn = side == settings.sideForTwo
        let prompt = isOwn ? "Dein Name" : "Dein Gegenüber"
        return HStack(spacing: 12) {
            PieceTile(piece: Piece(side, .king), size: 44)
            NameField(prompt: prompt, text: isOwn ? $settings.ownName : $settings.partnerName, contentType: isOwn ? .givenName : nil)
                .accessibilityLabel("\(prompt), \(side == .white ? "Weiß" : "Schwarz")")
        }
        .padding(.leading, 12)
        // Rechts liegt der Knopf zum Tauschen.
        .padding(.trailing, 72)
        .padding(.vertical, 10)
        .outlined()
    }
}

/// Sitzen beide vor einem Bildschirm oder jeder vor seinem? Im Bild ist jeder Rahmen ein Gerät.
private struct DeviceChoice: View {
    @Binding var usesTwoPhones: Bool
    var showsPicture: Bool

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            tile("Zusammen an diesem Gerät", usesTwo: false) { device { king(.black); king(.white) } }
            tile("Jeder am eigenen Gerät", usesTwo: true) {
                device { king(.white) }
                device { king(.black) }
            }
        }
        // Beide gleich hoch, auch wenn ein Text eine Zeile mehr braucht.
        .fixedSize(horizontal: false, vertical: true)
        .sensoryFeedback(.selection, trigger: usesTwoPhones)
    }

    private func tile(_ title: String, usesTwo: Bool, @ViewBuilder picture: () -> some View) -> some View {
        ChoiceTile(isSelected: usesTwoPhones == usesTwo) { usesTwoPhones = usesTwo } content: {
            VStack(spacing: 8) {
                // Bei sehr großer Schrift braucht der Text den Platz.
                if showsPicture, !typeSize.isAccessibilitySize { HStack(spacing: 8) { picture() }.accessibilityHidden(true) }
                Text(title).font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
        }
    }

    private func device(@ViewBuilder kings: () -> some View) -> some View {
        VStack(spacing: 2) { kings() }
            .frame(width: 34, height: 56)
            .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.inkMuted, lineWidth: 2) }
    }

    private func king(_ side: Side) -> some View { PieceTile(piece: Piece(side, .king), size: 22) }
}

private struct NameField: View {
    var prompt: String
    @Binding var text: String
    var contentType: UITextContentType?

    var body: some View {
        TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(Color.inkMuted))
            .textContentType(contentType)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .frame(minHeight: 44)
    }
}
