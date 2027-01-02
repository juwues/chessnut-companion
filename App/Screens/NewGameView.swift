import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

// Je Art der Partie ein Bildschirm: eine große Frage, darunter eine Liste mit allem, was meist so bleiben kann.

/// Gerüst dieser Bildschirme, unten die Hauptaktion.
struct NewGameScreen<Content: View, Bar: View>: View {
    var title: String
    @ViewBuilder var content: Content
    @ViewBuilder var bar: Bar

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                RoomyStack(height: proxy.size.height - 32) { content }.padding(16)
            }
            .environment(\.isRoomy, proxy.size.height > 620)
        }
        .screen()
        .safeAreaBar(edge: .bottom) { VStack { bar }.padding(16).bottomBar() }
        // Die Tastatur gehört zum Eingabefeld. Sonst schöbe sie die Hauptaktion direkt darunter.
        .ignoresSafeArea(.keyboard)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension EnvironmentValues {
    /// Auf großen iPhones ist Platz für größere Bilder.
    @Entry var isRoomy = false
}

/// Stapel über die Höhe des Bildschirms. Auf dem kleinsten iPhone stehen die Teile so eng wie nötig, auf größeren rücken sie auseinander.
/// Was dann noch frei ist, umgibt den Teil mit `TakesRest`. Ohne einen solchen bleibt es unten, damit beim Umschalten nichts verrutscht.
private struct RoomyStack: Layout {
    var height: CGFloat

    private static let spacing: ClosedRange<CGFloat> = 16...36

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: max(height, heights(subviews, proposal.width).reduce(0, +) + gaps(subviews) * Self.spacing.lowerBound))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = heights(subviews, bounds.width), gaps = gaps(subviews)
        let free = bounds.height - heights.reduce(0, +)
        let spacing = gaps > 0 ? min(max(free / gaps, Self.spacing.lowerBound), Self.spacing.upperBound) : 0
        let rest = max(0, free - gaps * spacing)
        var y = bounds.minY
        for (subview, height) in zip(subviews, heights) {
            let margin = subview[TakesRest.self] ? rest / 2 : 0
            subview.place(at: CGPoint(x: bounds.midX, y: y + margin), anchor: .top, proposal: ProposedViewSize(width: bounds.width, height: height))
            y += margin * 2 + height + spacing
        }
    }

    private func gaps(_ subviews: Subviews) -> CGFloat { CGFloat(max(0, subviews.count - 1)) }

    private func heights(_ subviews: Subviews, _ width: CGFloat?) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }
}

private struct TakesRest: LayoutValueKey { static let defaultValue = false }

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
                if !typeSize.isAccessibilitySize, !offersPosition { OpponentPiece(side: (side ?? .white).opposite).transition(.opacity) }
                StrengthPicker(choice: $choice)
            }
            .layoutValue(key: TakesRest.self, value: true)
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
            StartBar(piece: Piece(side ?? .white, .knight), hint: startHint, offersPosition: $offersPosition) { play(model.drawSide()) } useBoardPosition: {
                positionSide = model.drawSide()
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

    private func play(_ side: Side, from position: ChessGame? = nil) {
        // Die Engine gilt nur für diese Partie, die Stärke auch für die nächste.
        model.settings.opponentChoice.wish = choice.wish
        model.startGame(choice.config, side: side, timeControl: model.settings.timeControl, from: position)
    }
}

private struct OpponentPiece: View {
    var side: Side
    @Environment(\.isRoomy) private var isRoomy

    var body: some View { PieceTile(piece: Piece(side, .knight), size: isRoomy ? 80 : 44) }
}

// MARK: - Zu zweit

/// Wo der andere sitzt. Jeder Weg hat danach seinen eigenen Bildschirm, hier ist Platz, ihn zu erklären.
struct PlayTogetherView: View {
    var body: some View {
        ScrollView {
            NewGameQuestion(text: "Wo spielt ihr?") {
                VStack(spacing: 12) {
                    // Dieselben Zeichen wie in der Einführung.
                    WayRow("An diesem Gerät", "Ihr teilt euch den Bildschirm oder das Schachbrett.", .twoPlayer) { FieldMark(Image(systemName: "iphone")) }
                    WayRow("Jeder am eigenen Gerät", "Ihr seid im selben Raum und verbindet euch per QR-Code.", .twoDevices) { FieldMark(Image(systemName: "iphone"), count: 2, size: 17) }
                    WayRow("Online", "Gegen Freunde oder Unbekannte, mit kostenlosem Konto bei Lichess.", .online) { FieldMark(Image(systemName: GameKind.online.symbol)) }
                }
            }
            .padding(16)
        }
        .screen()
        .navigationTitle("Zu zweit")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Führt zu einer Art der Partie, mit einem Satz dazu.
private struct WayRow<Mark: View>: View {
    var title: String
    var detail: String
    var kind: GameKind
    var mark: Mark

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String, _ detail: String, _ kind: GameKind, @ViewBuilder mark: () -> Mark) {
        (self.title, self.detail, self.kind, self.mark) = (title, detail, kind, mark())
    }

    var body: some View {
        Button { model.path.append(.newGame(kind)) } label: {
            HStack(spacing: 12) {
                // Bei sehr großer Schrift zählt die Breite für die Wörter.
                if !typeSize.isAccessibilitySize { mark }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    // Wie in `RowLabel`: Lange Wörter trennt iOS erst bei sehr großer Schrift.
                    Text(detail).font(.subheadline).foregroundStyle(Color.inkMuted)
                        .typesettingLanguage(Locale.Language(identifier: "en"), isEnabled: !typeSize.isAccessibilitySize)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.inkMuted).accessibilityHidden(true)
            }
            .padding(16)
            .outlined()
        }
        .buttonStyle(PressStyle())
    }
}

/// Beide vor einem Bildschirm oder Brett.
struct TwoPlayerGameView: View {
    @Environment(AppModel.self) private var model
    @State private var offersPosition = false
    @State private var isAskingForPosition = false

    var body: some View {
        @Bindable var settings = model.settings
        NewGameScreen(title: "An diesem Gerät") {
            NewGameQuestion(text: "Wer spielt?") { players }
            OptionList {
                BoardRow()
                // Am echten Brett bleibt auf dem Bildschirm nichts zu drehen.
                if !model.isAtBoard {
                    ChoiceRow(title: "Ihr sitzt", options: Seating.allCases, selection: $settings.seating) { $0.title } menuTitle: { $0.explained(turnsBoard: settings.turnsBoard) }
                }
                TimeControlRow(selection: $settings.timeControl)
                ChoiceRow(title: "Live-Coach", detail: Explanation.liveCoach, options: CoachAudience.allCases, selection: $settings.coachForTwo,
                          menuNote: "Meldungen sind für euch beide zu sehen") {
                    $0.title(ownSide: settings.sideForTwo) { names?[$0] ?? $0.title }
                }
                HelpLimitRow()
            }
        } bar: {
            StartBar(piece: Piece(.white, .knight), hint: "\(names?[.white] ?? "Weiß") beginnt", offersPosition: $offersPosition) { play() } useBoardPosition: { isAskingForPosition = true }
        }
        .sheet(isPresented: $isAskingForPosition) { BoardPositionSheet(name: { names?[$0] ?? $0.title }) { play(from: $0) } }
    }

    private func play(from position: ChessGame? = nil) {
        model.startGame(nil, side: model.settings.sideForTwo, names: names, timeControl: model.settings.timeControl,
                        helpLimit: model.settings.helpLimit, from: position)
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
        .padding(.vertical, 6)
        .outlined()
    }
}

/// Jeder hat sein eigenes Gerät vor sich, einer lädt ein, der andere scannt.
struct TwoDevicesGameView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        NewGameScreen(title: "Jeder am eigenen Gerät") {
            NewGameQuestion(text: "Wie heißt du?") {
                NameField(prompt: "Dein Name", text: $settings.ownName, contentType: .givenName)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .outlined()
            }
            VStack(alignment: .leading, spacing: 8) {
                OptionList {
                    BoardRow()
                    ChoiceRow(title: "Deine Farbe", options: SideChoice.remote, selection: $settings.invitingSide) { $0.title }
                    ChoiceRow(title: "Hilfe von Jess", options: CoachAudience.allCases, selection: $settings.helpAtTwoPhones) { $0.invitationTitle }
                    if settings.helpAtTwoPhones != .nobody { HelpLimitRow() }
                }
                Text("Wer einlädt, entscheidet über Farbe und Hilfe.")
                    .font(.footnote)
                    .foregroundStyle(Color.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
            }
        } bar: {
            MainBar(piece: Piece(.white, .knight), title: "Einladen", subtitle: "Zeigt deinen QR-Code", symbol: "qrcode") { model.inviteNearby() }
            Button("Code scannen") { model.scanNearby() }.buttonStyle(.secondary)
        }
    }
}

/// Zu zweit, damit der Coach nicht für einen mitspielt.
private struct HelpLimitRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        ChoiceRow(title: "Hilfe pro Person", options: HelpText.limits, selection: $settings.helpLimit, menuNote: "Tipps und Meldungen getrennt",
                  valueTitle: HelpText.limit)
    }
}

struct NameField: View {
    var prompt: String
    @Binding var text: String
    var contentType: UITextContentType?

    var body: some View {
        TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(Color.inkMuted))
            .textContentType(contentType)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .frame(minHeight: 44)
            // Was nicht mehr passt, soll man beim Tippen merken und nicht erst an einem gekürzten Namen anderswo.
            .onChange(of: text, initial: true) { if text.count > PlayerNames.maxLength { text = String(text.prefix(PlayerNames.maxLength)) } }
    }
}
