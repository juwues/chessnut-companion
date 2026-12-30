import ChessDomain
import PlaySession
import SwiftUI

/// Wählt das Aussehen der flachen Bretter. Auch was noch gesperrt ist, lässt sich groß ansehen.
struct BoardStyleView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Nur angesehen. Wer die Seite so verlässt, behält sein Brett.
    @State private var preview: BoardStyle?

    private static let placement = Placement(fen: "r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R") ?? .start

    private var shown: BoardStyle { preview ?? model.boardStyle }
    private var isLocked: Bool { shown.isInPackage && !model.package.isUnlocked }

    var body: some View {
        SettingsPage(title: "Brettdesign") {
            BoardView(placement: Self.placement, lastMove: ChessMove(uci: "f1c4"))
                .boardFrame()
                .environment(\.boardStyle, shown)
                .id(shown)
                .transition(.opacity)
                .animation(.fade, value: shown)
                .frame(maxWidth: 420)
                .frame(maxWidth: .infinity)
                // Platz für den Schatten, sonst schneidet ihn die Zeile ringsum ab.
                .padding(EdgeInsets(top: 20, leading: 24, bottom: 32, trailing: 24))
                .allowsHitTesting(false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Vorschau, \(shown.title)")
        } content: {
            Section {
                tiles.padding(.vertical, 8)
            } footer: {
                VStack(alignment: .leading, spacing: 12) {
                    SettingsNote(isLocked ? "Du siehst eine Vorschau. \(shown.title) gehört zum Zusatzpaket."
                        : "Gilt für jedes Brett auf dem Bildschirm, nur nicht im Film einer Partie.")
                    if isLocked { PackagePill(occasion: .boardStyle(shown)).font(.body).frame(maxWidth: .infinity) }
                }
                .padding(.top, 4)
            }
        }
        .sensoryFeedback(.selection, trigger: shown)
    }

    private var tiles: some View {
        // Bei sehr großer Schrift zwei je Reihe, sonst bräche „Mooreiche“ um.
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 4), spacing: 12) {
            ForEach(BoardStyle.allCases, id: \.self) { style in
                Button { choose(style) } label: {
                    let isLocked = style.isInPackage && !model.package.isUnlocked
                    BoardStyleTile(style: style, isSelected: style == model.boardStyle, isPreview: isLocked && style == preview, isLocked: isLocked)
                }
                    // Ohne eigenen Stil gälte ein Tipp der ganzen Zeile.
                    .buttonStyle(PressStyle())
            }
        }
    }

    private func choose(_ style: BoardStyle) {
        let isFree = !style.isInPackage || model.package.isUnlocked
        preview = isFree ? nil : style
        if isFree { model.settings.boardStyle = style }
    }
}

/// Eine Ecke des Bretts, darunter sein Name.
private struct BoardStyleTile: View {
    var style: BoardStyle
    var isSelected: Bool
    /// Gerade groß zu sehen, ohne dass es gilt.
    var isPreview: Bool
    var isLocked: Bool

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 8) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    GeometryReader { proxy in
                        let side = proxy.size.width - 12
                        // Vier mal vier Felder genügen, um das Material zu erkennen.
                        BoardSurface().frame(width: 2 * side, height: 2 * side).frame(width: side, height: side, alignment: .topLeading)
                            .clipShape(.rect(cornerRadius: 5)).boardFrame(rim: 6)
                    }
                }
                .environment(\.boardStyle, style)
                .padding(5)
                .overlay {
                    if isSelected || isPreview {
                        RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(isPreview ? Color.extra.opacity(0.75) : .active, lineWidth: isPreview ? 2 : 3)
                    }
                }
                .overlay(alignment: .bottomTrailing) { if isLocked { lock } }
                .frame(maxWidth: 96)
            Text(style.title).font(.footnote).lineLimit(typeSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isLocked ? "\(style.title), gesperrt" : style.title)
        .accessibilityValue(isPreview ? "Vorschau" : "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var lock: some View {
        Image(systemName: "lock.fill")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(Color.extra)
            .frame(width: 24, height: 24)
            .background(Color.extra.opacity(0.14), in: .circle)
            .background(Color.surface, in: .circle)
            .overlay { Circle().stroke(Color.surface, lineWidth: 2) }
    }
}

/// Öffnet das Fenster zum Zusatzpaket außerhalb der Partie. Dort steht auf der Pill die gesperrte Frage selbst.
struct PackagePill: View {
    var occasion: AppModel.PackageOccasion
    @Environment(AppModel.self) private var model

    var body: some View { SuggestionPill(text: "Zusatzpaket ansehen", isLocked: true) { model.packageOccasion = occasion } }
}
